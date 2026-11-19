# Day 15 - Data synchronization: alternate keys, Upsert, change tracking

| Task | Script / code | Evidence |
|---|---|---|
| 1. Alternate keys on Part | `Task1-Keys.ps1` | `task1-keys.txt` |
| 2. ErpSync (.NET, UpsertRequest x ExecuteMultiple) | `FMH.ErpSync/Program.cs`, data from `make_parts_csv.py` -> `erp_parts.csv` | `load-first.log`, `load-second.log` |
| 3. Upsert over the Web API | `Task3-WebApiUpsert.ps1` | `task3-webapi.txt` |
| 4. Change tracking (.NET) | `Task4-EnableChangeTracking.ps1`, `dotnet run -- changes` | `task4-initial.txt`, `task4-delta.txt`, token in `sync-token.txt` |
| 5. Change tracking (Web API) | `Task5-WebApiDelta.ps1` | `task5-initial.txt`, `task5-delta.txt`, link in `delta-link.txt` |

## 1. Alternate keys
- `fmh_ErpPartNumberKey` on **ERP Part Number**, and `fmh_VendorSkuKey` on **Vendor + Vendor SKU** (a two-column key).
- Creating a key queues a system job that builds a unique index on the table. Both went **Pending -> Active** in about 80 seconds, on an empty table.
- Once the key is Active, the key is no longer linked to its job (`AsyncJob` is empty).

## 2. ErpSync results
- 2,000 rows were sent in batches of 100, which is 20 ExecuteMultiple calls. Settings: `ContinueOnError = true` and `ReturnResponses = true`, so we get `UpsertResponse.RecordCreated` back for every row.

| Load | Created | Updated | Failed | Time |
|---|---|---|---|---|
| First (empty table) | **2,000** | 0 | 0 | 60.9 s |
| Second (same CSV) | 0 | **2,000** | 0 | 84.9 s |

- In the second load every row has the **same GUID** as in the first, so there are no duplicates.
- The code never looks up an ID. It just does this:
  ```csharp
  new Entity("fmh_part", "fmh_erppartnumber", "P-10045") { ["fmh_name"] = ... }
  ```

## 3. Web API results (`task3-webapi.txt`)

| Call | Result |
|---|---|
| `PATCH fmh_parts(fmh_erppartnumber='P-10045')` x9 existing + 1 new (P-20000), `Prefer: return=representation` | 9 x **200** updated, 1 x **201** created |
| Same PATCH + `If-None-Match: *` on P-10045, which exists | **412** "A record with matching key values already exists". The row was not overwritten. |
| Same PATCH + `If-None-Match: *` on P-20001, which doesn't exist | **404**, so it was *not* created (see below) |
| `POST fmh_parts` with the key in the body (true create-only), sent twice | First call **201**. Second call **412** `0x80060892`: *Entity Key Vendor + Vendor SKU violated*, so the two-column key works too |
| PATCH + `If-Match: *` (update-only) on P-29999, which doesn't exist | **404**, nothing was created |

**What I found:** on an **alternate-key URL**, `If-None-Match: *` only *guards* against overwriting. It returns 412 if the row exists and 404 if it doesn't. To create-only by key, POST with the key column in the body, and the key index will reject a duplicate.

## 4 + 5. Change tracking
- Change tracking was turned on for Part using the Web API: GET the EntityMetadata, set `ChangeTrackingEnabled = true`, PUT it back with `MSCRM.MergeLabels`, then publish.
- First call with no token: returned all **2,002** rows plus a token, `3144281!11/19/2026 17:00:32`. That became the baseline.
- In the maker portal grid, the user edited 5 names (added " v2") and deleted 1 row.

| | .NET `RetrieveEntityChangesRequest` | Web API `Prefer: odata.track-changes` + `$deltatoken` |
|---|---|---|
| Updated | 5 x `NewOrUpdatedItem`: P-10334, P-10489, P-10585, P-10973, P-11702 | the same 5 rows, as normal entities |
| Deleted | 1 x `RemovedOrDeletedItem` id `0888d134-...` | 1 x `$deletedEntity` id `0888d134-...`, `reason=deleted` |
| Token | `DataToken` in the response, saved to `sync-token.txt` | `@odata.deltaLink`, saved to `delta-link.txt` |

- A delete returns **only the ID**. The ERP number, P-11678, was found from our own log (`load-first.log`).
- A real sync must keep its own **ID-to-key map** so it can tell the ERP which part was removed.

## Why Upsert + alternate key beats retrieve-then-create
1. **One call instead of two.** Retrieve-then-create needs a lookup per row, so 2,000 rows means 4,000 calls. With Upsert, the 2,000 rows went in 20 calls.
2. **No race condition.** Between "it doesn't exist" and "create it", another process, or a retry of the same job, can create the row, and you end up with duplicates. With Upsert, the decision and the write are a single operation, and the unique index prevents a second copy.
3. **Idempotent.** Re-running the same file is safe. Our second load changed nothing structurally: 2,000 updates and the same GUIDs. A failed job can simply be run again.
4. **The source system's ID is the key.** The ERP never needs to know Dataverse GUIDs.

## What happens if the key index is still pending
- Until the key is **Active**, Dataverse can't use it:
  - Upsert or retrieve **by that key** fails with an error saying the key isn't active yet. This comes from the docs; I didn't test it here, because our keys were Active before the first load.
  - Uniqueness isn't enforced yet.
- If existing rows hold **duplicate values**, the index job fails and the key status becomes **Failed**. Clean up the duplicates, then reactivate the key:
  - **Make:** Table > **Keys** > **Reactivate**
  - **SDK:** `ReactivateEntityKeyRequest`
- So always **wait for Active before the first sync**, as `Task1-Keys.ps1` does by polling `EntityKeyIndexStatus`. On a big table the job can take a long time.

## Lessons
- Alternate key = the external ID. Upsert = "create or update by that ID" in one call. `RecordCreated` (SDK), or 201 vs 200 (Web API), tells you which one happened.
- The conditional headers, used with PATCH:
  - `If-None-Match: *` blocks the update.
  - `If-Match: *` blocks the create.
- A change tracking token is a bookmark. Save it after every pull, and the next pull returns only what changed.
- A delete in the delta is only an ID, so keep a map back to the external key.
- Change tracking has to be enabled on the table first. It's off by default.
