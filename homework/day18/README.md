# Day 18 – Code app part 1: the FMH Technician app

**Solution:** Facilities Maintenance Hub (FMH-Dev) · **Date:** 2026-11-21 · **Stack:** Vite 8 + React 19 + TypeScript, `@microsoft/power-apps` 1.6.0 (SDK), `@microsoft/power-apps-cli` 1.4.2 (`pa`), `@microsoft/power-apps-vite` (dev-server plugin)

```
browser: apps.powerapps.com/play/.../a/local  (Power Apps host: sign-in, connections, consent)
   │  loads http://localhost:5173 (Vite + powerApps() plugin, serves power.config.json)
   ▼
FMH Technician (React)
   ├─ Fmh_workordersService / Fmh_assetsService / Fmh_inspectionsService ─► Dataverse (user's own security)
   ├─ Fmh_AssignTechnicianService ─► bound custom API fmh_AssignTechnician (plug-in)
   ├─ Office365UsersService ─► MyProfile_V2, Manager_V2
   ├─ FMH_RequestPartsService ─► cloud flow "FMH - Request Parts" (Power Apps V2 trigger) ─► note on the work order
   ├─ FMHVendorPricingService ─► custom connector (host = fmh_VendorApiBaseUrl, resolved in the connector)
   └─ MicrosoftCopilotStudioService ─► ExecuteCopilotAsyncV2 ─► Maintenance Assistant (Day 17)
```

## Deliverables

| Homework item | Where |
|---|---|
| Code app repo, generated folder included | `fmh-technician/`: `src/generated/` (typed models and services), `.power/schemas/` (connector and table schemas + `dataSourcesInfo.ts`), app code in `src/*.tsx`, `src/metadata.ts` |
| `power.config.json` | `power.config.json` (copy) and `fmh-technician/power.config.json` |
| Screen recordings of each feature working locally | `recordings/` (made by me with Xbox Game Bar / Snipping Tool) |
| Flow definition | `flow/request-parts.clientdata.json`, Dataverse workflow `c3328794-7de5-f111-84e8-6045bd07a47f` |
| This README | `README.md` |

Run it: `cd fmh-technician`, `npm install`, `npx pa auth login`, then `npx pa app run` (or `npm run dev`). Open the **Local Play** URL it prints.

## Tasks and evidence

| # | Task | Result |
|---|---|---|
| 1 | Scaffold Vite React app, `pa app init` against FMH-Dev, run locally | `npm create vite@latest -- --template react-ts`, then `pa app init --environment-id ba0894ab-… --display-name "FMH Technician"`, which wrote `power.config.json`. `appId` stays `null` until the first `pa app push` (Day 19). `pa app run` starts Vite and prints the Local Play URL. |
| 2 | Dataverse data sources; My Work Orders with server-side filter, sort and paging; choice labels via formatted values; no system columns on create | `pa app add data-source --connector dataverse --table fmh_workorder` (also `fmh_asset` and `fmh_inspection`; **one table per call**). The list sends `$filter` (owner = me via `getContext().user.systemUserId`, open only, priority), `$orderby` and `Prefer: odata.maxpagesize=5`, then pages with the returned **skip token**, with `count: true` for the total (26). Labels come from the `…@OData.Community.Display.V1.FormattedValue` annotations. Create sends only name, description, priority, due date and asset. |
| 3 | `getMetadata` once per session; localized labels; hide fields the user can't update | `Fmh_workordersService.getMetadata({ schema: { columns: 'all' } })`. The result is cached in a module promise and `sessionStorage`; the UI shows "metadata fetched 1×" on first load and **0×** after a refresh. Labels come from `DisplayName.UserLocalizedLabel`. Inputs appear only where `IsValidForUpdate && !IsSecured`; 14 columns are hidden. |
| 4 | `find-dataverse-api` → `add dataverse-api` → Reassign button | Found `fmh_AssignTechnician (Action) Bound to: mscrm.fmh_workorder, SkillTag?: Edm.String`. The generated `Fmh_AssignTechnicianService.fmh_AssignTechnician(id, SkillTag)` is wired to **Reassign**. It **succeeded** on a North work order, and **failed correctly** on root-BU work orders ("No active technician with skill 'HVAC' in this business unit."). |
| 5 | Office 365 Users: technician's manager | `pa connector list` → `pa connection create --connector shared_office365users --use-sso` → `pa app add data-source --connector shared_office365users`. The card calls `MyProfile_V2` and then `Manager_V2(id)`. My account has no manager in Entra ID (Graph `/me/manager` returns 404), so the card says so. |
| 6 | Request Parts flow with a Power Apps trigger: `list-flows`, `add flow`; solution-aware requirement | The Day 10 flow didn't exist, and `pa app list-flows` returned **"No flows found."** I built **FMH - Request Parts** *inside the FacilitiesMaintenanceHub solution*: a Power Apps (V2) trigger with WorkOrderId, PartSku, Quantity and Notes, Dataverse *Add a new row* (a note on the work order), then *Respond to a Power App or flow*. After that it was listed, and `pa app add flow --flow-id <workflow id>` generated `FMH_RequestPartsService.Run()`. A run from the app created the note "Parts request: GRA-319131 x 2 — Requested from the FMH Technician code app by …". |
| 7 | Maintenance Assistant through `shared_microsoftcopilotstudio`, `ExecuteCopilotAsyncV2` chat panel | `pa connection create --connector shared_microsoftcopilotstudio --use-sso` → `pa app add data-source`. The chat panel calls `ExecuteCopilotAsyncV2('fmh_maintenanceassistant_yFjAy4', { message }, conversationId)`. FMH-Dev has no Copilot Credits, so the agent can't produce a real answer (same wall as Day 17). |
| 8 | Reference `fmh_VendorApiBaseUrl` with `@envvar:`; `power.config.json` stores the reference, not the value | See the next section: the CLI only accepts `@envvar:` for **tabular** datasets and tables. `power.config.json` contains no host value (grep for `azurewebsites` finds 0 matches). |

### Task 8: what `@envvar:` really does in pa CLI 1.4.2

- `@envvar:<schema name>` is accepted only for `--dataset` and `--table` of **tabular** connectors, such as SharePoint (site URL), SQL (database) and Excel. At add time the CLI resolves the variable's current value to read the table schema. It then writes **only the name** to `power.config.json`:
  `"dataSets": { "<resolved>": { "datasetOverride": { "environmentVariableName": "fmh_X" }, "dataSources": { "t": { "tableNameOverride": { "environmentVariableName": "fmh_Y" } } } } }`.
  At runtime and after solution import, the host reads the variable in the target environment. That's how one build points at a different site or database per environment.
- `fmh_VendorApiBaseUrl` is a **host name** used by a non-tabular custom connector. The CLI refuses it: `--dataset … cannot be used with --as action`, and with `--as table` it says *Connector 'FMH Vendor Pricing' does not support tabular data sources.*
- The variable still drives the app. The connector's OpenAPI host is `@environmentVariables("fmh_VendorApiBaseUrl")` (Day 16), so it's resolved when the **connector** is saved or imported. The code app only references the connector (`connectionReferences."11c18921-…"`), and the **Price** button returns 327.72 USD from Grainger. Neither the value nor the URL is in `power.config.json`.

## What code apps don't support, and when FMH would go back to a model-driven app

From the Microsoft Learn code apps overview (updated 2026-09-23), code apps:
1. **aren't supported in Power Apps for Windows**;
2. **don't support Power BI data integration** (the `PowerBIIntegration` function), though a code app can still be embedded in a report through the Power Apps visual;
3. **don't support SharePoint forms integration**;

and also don't support Power Platform **Git integration** or **Secure Implicit Connections**, and the SAS IP binding and firewall setting doesn't apply to them. End users need **Power Apps Premium**, or pay-as-you-go, an App Pass, or a Dynamics license with Power Apps rights.

**The FMH requirement that pushes back to model-driven:** the **Dispatcher** experience. On Day 17 the dispatcher's agent feed was configured in the model-driven Dispatcher app (Agent feed, "Add to feed"). That's a model-driven app-shell feature, and so are the dispatcher's views, dashboards, business process flows and Power BI tiles. A code app gets none of these for free. A dispatcher board built as a code app would mean hand-building every grid, chart and form that the model-driven app generates from metadata. Code apps fit focused, opinionated task UIs like the Technician app. Configurable, data-dense back-office work stays model-driven.

## Findings and gotchas

1. **One Dataverse table per `add data-source` call**: "Adding multiple Dataverse tables in one invocation is not supported yet."
2. **Choice labels aren't in the generated `…name` properties.** The model declares `fmh_priorityname` / `fmh_statusname`, but they come back empty. The SDK sends `Prefer: odata.include-annotations=*`, so the labels arrive as `fmh_priority@OData.Community.Display.V1.FormattedValue`. The same works for lookups (technician, business unit).
3. **Generated create types include system columns.** `create(record: Omit<Fmh_workordersBase,'fmh_workorderid'>)` still marks `statecode` as required. I send a narrow `Pick<>` of user columns and cast. Dataverse fills `statecode`, `ownerid`, `createdon` and the others itself.
4. **SDK errors aren't always `Error` objects.** A failed custom API returns the raw Dataverse JSON, including the plug-in trace, as `error`. Parse `error.message` before showing it.
5. **The API definition and the plug-in disagree.** `SkillTag` is optional in the custom API (`SkillTag?`), but the plug-in throws "SkillTag is required." It also matches technicians by **the work order's owning business unit**, so root-BU work orders never find the North technicians. That's scoping working as designed.
6. **New data sources need a dev-server restart.** The Vite plugin serves `power.config.json` to the host. After `pa app add …` while the app was running, calls failed with "Connection reference not found: new_5ffmh_…" until I restarted `pa app run` and reopened the Local Play URL.
7. **Two flow IDs.** `pa app list-flows` shows the Power Automate flow ID (`3f9f0900-…`), but `pa app add flow --flow-id` accepted the **Dataverse workflow ID** (`c3328794-…`). `power.config.json` stores `workflowEntityId`.
8. **Only solution-aware flows with a Power Apps trigger are listed.** Before the flow existed in the solution, `list-flows` was empty, even though the environment has other active flows (P1 Notifier, Assign Technician (manual), …).
9. **The autonumber produced a duplicate.** Two test work orders were both created as **WO-202611-0015** in the same second. Don't use `fmh_number` as a unique key.
10. **The `pa` CLI is the npm package `@microsoft/power-apps-cli`**, not `pac code`. pac 2.14 still has `pac code`, but it recommends the npm CLI.

## Cleanup

Deleted at the end of the day: test work orders WO-202611-0012, 0013, 0014 and the two 0015s, their 5 WEBHOOK sensor readings, and the 2 "Parts request" test notes (on two other work orders). Reassignments made while testing on North work orders were left as they are. Kept: the flow **FMH - Request Parts** (in the solution, used again on Day 19), and connections *FMH Technician - O365 Users* and *FMH Technician - Copilot Studio*.
