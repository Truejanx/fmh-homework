# Day 13 - Azure Functions for long-running and scheduled work

## What was built
| Piece | Detail |
|---|---|
| Function App | `func-fmh-dev-l2m83` - Flex Consumption (FC1), Linux, **.NET 10 isolated** (.NET 8 reached end of support on 9 Nov 2026), rg-fmh-dev / eastus |
| Identity | **System-assigned managed identity** (app ID `2d19727e-6896-4709-805c-a4897e823f09`) -> Dataverse **application user** `func-fmh-dev-l2m83`, root BU, role **FMH Integration** |
| Dataverse auth in code | `DefaultAzureCredential` -> token provider -> one singleton `ServiceClient`. No secret, certificate or connection string for Dataverse anywhere |
| Telemetry | Application Insights `appi-fmh-dev` (workspace-based, OpenTelemetry exporter), Log Analytics capped at 0.1 GB/day |
| New column | `fmh_escalated` (Yes/No) on Work Order, in the FacilitiesMaintenanceHub solution |
| `SlaSweep` | Timer `0 0 2 * * *` (02:00 UTC daily) |
| `WorkOrderWebhook` | HTTP POST, `AuthorizationLevel.Function` (function key) |

Source: `FMH.Functions/` (Program.cs, SlaSweep.cs, WorkOrderWebhook.cs). Infra: `Task1-Azure.ps1`.

## Task 2 - SlaSweep
- Query: `fmh_duedate < now` AND (status != Closed OR null) AND (escalated = false OR null), paged 250 at a time with the paging cookie.
- **All pages are read before anything is updated** - updating rows that the filter depends on while paging would shift later pages and skip rows.
- Per work order, one `ExecuteTransaction`: `Update fmh_escalated = true` + `fmh_WorkOrderEscalated` (WorkOrderId, Priority, Reason) - never one without the other.
- Retries: `[ExponentialBackoffRetry(3, 10 s, 2 min)]` on the function, plus `ServiceClient.MaxRetryCount = 5` for 429 / Retry-After. Safe because the sweep is **idempotent** (escalated rows are filtered out); a failing row is logged and picked up the next night.
- Result (manual run 2026-11-18 21:18 UTC): **7 escalated, 0 failed, 1 page, 5.6 s**, every row "Modified By = func-fmh-dev-l2m83". App Insights query and output: `task2-appinsights-slasweep.txt`.

## Task 3 - WorkOrderWebhook
Deserializes the body with `DataContractJsonSerializer(typeof(RemoteExecutionContext))`, logs message / stage / mode / depth / correlation ID / initiating user and the Target's columns, and writes a receipt (`WEBHOOK-<name>` Sensor Reading) through its own connection. Logs: `task3-appinsights-webhook.txt`.

## Task 4 - the transaction boundary
On Work Order Create, synchronous PostOperation: rank 1 = webhook (service endpoint, WebhookKey auth), rank 2 = `RollbackTest` plug-in that throws for names starting `ROLLBACK-TEST`.

| | Work Order | Function's receipt |
|---|---|---|
| `D13-CONTROL 162125` | created (204) | exists |
| `ROLLBACK-TEST 162125` | **400 - rolled back, 0 rows** | **still exists** |

Evidence: `task4-rollback-evidence.txt`. Bonus evidence in the webhook log: the rolled-back work order had been given number **WO-202611-0013** by the PreOperation plug-in; the next work order was given **WO-202611-0013 again** - the numbering ran *inside* the transaction and rolled back, the Function's write ran *outside* it and did not. The Function was even told about a record ID that never came to exist.

**Rule:** only work done through the pipeline's own `IOrganizationService` is in the transaction. Anything an outside service does - even writing back to the same Dataverse - is committed the moment it happens. A synchronous webhook is in the pipeline's *timing*, not in its *transaction*. Downstream side effects belong on asynchronous steps (or Service Bus), which only fire after the commit.

## Task 5 - which FMH workloads moved to Functions, and why
| Workload | Where | Needs the Dataverse transaction? | Why |
|---|---|---|---|
| SLA sweep (escalate past-due work orders) | **Function (timer)** | No | Time-based, no record event to hang a plug-in on; unbounded row count could exceed the 2-minute sandbox limit. Each row gets its own small transaction (ExecuteTransaction) instead. |
| Outbound notification to external systems (webhook receiver, later ERP / queue consumers) | **Function (HTTP / Service Bus trigger)** | No - and it can't be in it | External systems can't take part in a Dataverse rollback (Task 4). Should run after commit (async step / Service Bus) so they never act on a row that doesn't exist. |
| Calling the vendor API with the Key Vault key | Plug-in with managed identity today; **Function** if it gets slow | No | Pure outbound call; if the vendor is slow it would hold a sync transaction open and risk the 2-minute limit. |
| Number + SLA due date on create (`PrepareWorkOrderCreate`) | **Stays a plug-in** (PreOperation) | Yes | Must be on the row when it is saved, and must roll back with it (shown above: the number was reused). |
| Block P1 without an Asset (`ValidateWorkOrderCreate`) | **Stays a plug-in** (PreValidation) | Yes | Has to be able to stop the save; a Function can't veto a transaction. |
| Create 3 Inspections when work starts (`CreateInspectionsOnStart`) | **Stays a plug-in** (sync PostOperation) | Yes | The inspections must exist if and only if the status change commits. |
| Assign technician (`fmh_AssignTechnician` custom API) | **Stays a custom API plug-in** | Yes | Quick, reads and writes Dataverse only, caller wants an answer now; can still be run as a background operation (Day 12). |
| Audit note on status change (`WriteAuditNoteAsync`) | Stays an async plug-in | No | Already outside the transaction (async) and short; a Function would add infrastructure for no gain. |
| Raise `fmh_WorkOrderEscalated` on P1 (`RaiseEscalationEvent`) | Stays a plug-in | Yes | The event should only exist if the priority change commits; subscribers (flows, later Service Bus) run after commit. |

**Decision rule:** keep it in a plug-in when it must *succeed or fail together with the save* and finishes well inside 2 minutes; move it to a Function when it is scheduled, long-running, talks to systems that can't roll back, or needs to scale independently.
