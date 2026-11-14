<img width="447" height="52" alt="image" src="https://github.com/user-attachments/assets/b2fe12cc-775c-411f-93dd-21decfeca302" />
<img width="759" height="484" alt="image" src="https://github.com/user-attachments/assets/03106472-b549-497c-ab90-1446268b08f9" />
<img width="173" height="37" alt="image" src="https://github.com/user-attachments/assets/a64419c8-d34d-48f3-b4b9-ddd1bcce4609" />
<img width="1449" height="149" alt="image" src="https://github.com/user-attachments/assets/4f98dc39-1118-4014-9efb-9ad9eff081b1" />
                                                 ||
<img width="821" height="710" alt="image" src="https://github.com/user-attachments/assets/fbfa9dc6-d579-4a8c-a512-569e7e34e144" />
<img width="1090" height="257" alt="image" src="https://github.com/user-attachments/assets/3988e7b8-2008-48d7-b0d3-db88d7bf8402" />
<img width="401" height="73" alt="image" src="https://github.com/user-attachments/assets/c8555bf4-ecdb-4e72-9ec0-1627da5285c8" />
<img width="1337" height="498" alt="image" src="https://github.com/user-attachments/assets/c4b9c504-af4f-4fa5-8bf3-cc53ac7ea5af" />
<img width="1253" height="827" alt="Screenshot 2026-11-14 114443" src="https://github.com/user-attachments/assets/508b0a6f-3c2f-4381-95c4-4664f6b1d193" />
<img width="1331" height="70" alt="image" src="https://github.com/user-attachments/assets/14f94caa-709f-4884-871d-819ccf8eb402" />
# Day 8 — Dataverse plug-ins (FMH.Plugins)

Project: Facilities Maintenance Hub (FMH). Environment: FMH-Dev (unmanaged). Assembly: `FMH.Plugins` (.NET Framework 4.6.2, `net462`, strong-named, sandbox/isolatable).

## 1. What is in this folder

| Path | What it is |
|---|---|
| `FMH.Plugins/` | Source: `FmhNames.cs` (logical-name constants), the four plug-in classes, `PluginBase.cs` (template, unchanged) |
| `evidence/` | Screenshots (environment name visible) |
| `FMH_x_y_z_w.zip` | Latest unmanaged solution export [FILL IN version] |

`bin`, `obj` not committed. `Plugin1.cs` (the template example) removed / left unregistered.

## 2. The four pipeline stages

| Stage | Number | Inside the database transaction? | Sync / async | What it is used for |
|---|---|---|---|---|
| PreValidation | 10 | No (runs before it starts) | Sync | Cheap checks that reject a request before any work is done |
| PreOperation | 20 | Yes | Sync | Change the row (`Target`) before it is saved |
| MainOperation | 30 | Yes | Sync | The platform's own save. Not used for normal plug-in steps [CHECK: confirm in the guide] |
| PostOperation | 40 | Sync: yes. Async: no (runs later from the system job queue) | Sync or async | Work that needs the saved row: create related rows, notes, side effects |

Why the pre-image is not available on Create: a pre-image is a snapshot of the row **before** the change. On Create there is no row before, so there is nothing to snapshot. The post-image is available on Create.

## 3. The four plug-ins

| Class | Message / table | Stage | Mode | Filtering / images | Job |
|---|---|---|---|---|---|
| `ValidateWorkOrderCreate` | Create / `fmh_workorder` | PreValidation (10) | Sync | none | Block a P1 Work Order with no Asset: "A P1 work order must have an Asset." |
| `PrepareWorkOrderCreate` | Create / `fmh_workorder` | PreOperation (20) | Sync | none | Set `fmh_number` (`WO-yyyyMM-nnnn`) and, for P1 with no due date, set `fmh_duedate` = now + SLA hours from environment variable `fmh_SlaHoursP1` (fallback 4) |
| `CreateInspectionsOnStart` | Update / `fmh_workorder` | PostOperation (40) | Sync | filtering `fmh_status`; pre-image `pre` (`fmh_status`, `fmh_asset`) | When Status goes New (1) to In Progress (2), create 3 Inspection rows |
| `WriteAuditNoteAsync` | Update / `fmh_workorder` | PostOperation (40) | **Async** | filtering `fmh_status`; post-image `post` (`fmh_status`, `fmh_priority`) | Add a "Status change" Note on the Work Order |

Notes on the design:
- Choice values are compared by number (P1 = 1, New = 1, In Progress = 2), not by label. Logical names are lowercase.
- Plug-ins keep no changing state in class fields (the async plug-in only keeps a read-only setting from the step).
- `PrepareWorkOrderCreate` reads the environment variable with a SYSTEM-user service (`CreateOrganizationService(null)`). The Inspections and Notes are created as the user running the plug-in.
- Numbering = highest this month + 1. This can duplicate if two Work Orders are created at the same moment. A Dataverse autonumber column is the safe alternative. [Mention as a known limit.]
- Day 4 link: the form script `FMH.WorkOrder.onSave` can cancel the save in the browser (P1 with no technician) before any plug-in runs.

## 4. Evidence checklist

- [ ] PRT tree: assembly, four classes, four steps, `pre` and `post` images (stage, mode, filtering attributes visible)
- [ ] Blocked save: "A P1 work order must have an Asset."
- [ ] Saved P1 Work Order: Number `WO-…` and the due date / SLA pill
- [ ] Inspections list: before (empty) and after (Inspection 1, 2, 3 of 3)
- [ ] Timeline showing the "Status change" note
- [ ] System Jobs: the deliberate failure ("Audit note plug-in failed on purpose (config = fail)") and the earlier Notes-not-enabled failure (`0x80040205`)
- [ ] Trace log: three entries (Prepare, CreateInspections, and the async one) showing Message, Stage, Depth, UserId, InitiatingUserId, CorrelationId
- [ ] Solution component list: 1 assembly + 4 steps

## 5. Sync vs async, what I observed

| | Sync (`CreateInspectionsOnStart`) | Async (`WriteAuditNoteAsync`) |
|---|---|---|
| Runs | Inside the save | After the save, from the system job queue (waited about 4 to 5 s before starting) |
| If it fails | The whole save is rolled back; user sees the error | The Work Order is already saved; no error on the form |
| Where to find the error | On the form (`InvalidPluginExecutionException` text shows cleanly) | Settings → System Jobs → Details → Message and plug-in trace |

Two async failures seen:
1. Real: `0x80040205` "Creating Entity with an invalid parent. Entity: Annotation, ReferencingAttribute:objectid" — the Work Order table was not enabled for Notes. Fixed by enabling attachments/notes in the table's advanced options.
2. Deliberate: Unsecure Configuration = `fail` threw `InvalidPluginExecutionException`; the System Job Message shows exactly my text.

An async plug-in cannot enforce a rule (the save has already happened). That is why the P1 Asset rule is a sync PreValidation plug-in.

## 6. Problems hit and how they were fixed

- Template csproj targeted `net48`; changed to `net462` to match the guide.
- Web API test returned `Xrm is not defined`: I was on the make.powerapps.com editor tab. Use the running app tab (crm.dynamics.com).
- Trace log empty: logging was not set to **All** (set in Plug-in Registration Tool → Settings → Logging). Microsoft's own plug-in traces also appear (e.g. `FormPredictAgentPlugin`); filter with `startswith(typename,'FMH.Plugins')`.
- Trace URL appended to `main.aspx` gave an invalid-parameter error; the Web API address must start right after the org domain.
- P1 save said "This form can't be saved due to a custom setting": that was my own Day 4 `OnSave` script cancelling a P1 with no Assigned Technician (expected behaviour).
- Timeline said "not enabled for Notes, Activities or Posts": the table's Notes (attachments) option was off.
- Updating the assembly in PRT with the plug-in classes **unticked** removed their step registrations. Fix: keep every class that has steps ticked; re-registered the four steps and re-added them to the solution.
- Times in System Jobs look 5 hours ahead: Dataverse stores UTC and my personal time zone setting displays UTC. Not a bug.
