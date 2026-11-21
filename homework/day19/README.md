# Day 19 — Code app part 2: publish, telemetry, CSP, performance, monitoring

FMH Technician (`C:\Users\mainm\homework\day-18\fmh-technician`) — Power Apps **code app**, appId `d0c962a5-f7fe-432b-8873-c279c17a8a9c`, in solution **FacilitiesMaintenanceHub**, environment **FMH-Dev**.

| # | Task | Result | Evidence |
|---|---|---|---|
| 1 | `pa app push --solution-id`, share to Technician group | ✅ code app (`canvasapptype` 4) in the solution; shared **CanView** to Entra group *FMH Technicians* | `groupid.txt` |
| 2 | App Insights SDK + `setConfig({ logger: { logMetric } })` | ✅ `src/telemetry.ts` → pageView, `sessionLoadSummary` event, `timeToAppInteractive` metric, one dependency per `networkRequest` | `queries.kql` #1–4 |
| 3 | CSP violation → fix `connect-src` → reporting endpoint | ✅ | `screenshots/task3-*` |
| 4 | Power Platform Monitor | ✅ (no data yet — see below) | `screenshots/task4-*` |
| 5 | Performance pass, before/after | ✅ 8 → 3 calls, 151 → 48 KB | `perf-before-after.md`, `screenshots/task5-*` |
| 6 | Export Dataverse + flows to App Insights; Failed-requests alert for P1 Notifier | ✅ Managed Environment on, Power Automate export *Connected*, alert + email action group | `alert.ps1`, `queries.kql` #6, `screenshots/task6-*` |
| 7 | Service-principal push + share to SP with edit | ✅ last modified by **FMH Code App Deployer (ServicePrincipal)** | `task7-sp-push-evidence.txt`, `sp-push.ps1` |

---

## Task 3 — Content Security Policy

* Code apps run under an environment CSP whose **default `connect-src` is `'none'`**. Our App Insights SDK calls `fetch`/XHR directly, so every send was refused:
  `Fetch API cannot load https://js.monitor.azure.com/scripts/b/ai.config.1.cfg.json. Refused to connect because it violates the document's Content Security Policy.` (`task3-csp-error-before.png`)
* The SDK's own Dataverse/connector calls were **not** affected — they go to the Power Apps host by `postMessage`, and the host makes the HTTP call.
* Fix (PPAC → Environments → FMH-Dev → Settings → Product → Privacy + Security → Content security policy → **App (code)**): *Use default connect-src* **Off**, sources
  `https://eastus-8.in.applicationinsights.azure.com` (ingestion host from the connection string) and `https://js.monitor.azure.com` (the SDK downloads its config there — found by scanning the built bundle). `task3-csp-connect-src-fixed.png`
* **Reporting endpoint**: `https://func-fmh-dev-l2m83.azurewebsites.net/api/cspreport` — a new anonymous `CspReport` function (`day-13/FMH.Functions/CspReport.cs`) that accepts both the legacy `report-uri` and Reporting-API formats and logs each violation as an App Insights trace (`queries.kql` #5).
* After the fix the request showed **`(blocked:other)`** in one browser — that's an **ad/privacy blocker**, not CSP (CSP shows `(blocked:csp)`). In a private window: `track` → **200** (`task3-track-200-after.png`).

## Task 4 — Monitor vs App Insights

Monitor → Power Apps → **Code apps** shows *Time to interactive (P75), Recent app launches, App open success rate, Data requests success rate, Data requests latency* — but **Items: 0** today (`task4-monitor-code-apps-empty.png`). Monitor aggregates platform telemetry in a batch (*Last refreshed* column); a few launches by one user on the same day haven't surfaced yet.

| | **Power Platform Monitor** | **Application Insights (our SDK)** |
|---|---|---|
| Who collects | The Power Apps **player/host** (platform side) | **Our code** in the app bundle |
| Setup | None | SDK + connection string + CSP `connect-src` + `setConfig({logger})` |
| Latency | Batch — hours | Minutes (events landed 2–3 min after metrics from the same batch) |
| Sees startup failures | **Yes** — the host knows the app failed to open | **No** — if the bundle fails to load, a script is blocked, or the host errors before `initTelemetry()` runs, our code never runs, so nothing is sent |
| Blocked by CSP / ad blockers | No | **Yes** — both happened today |
| Detail | Fixed KPIs per app (P75 TTI, open success rate, data-request success/latency) | Anything we send: per-call dependencies, custom events, KQL, alerts, joins with Dataverse/flow export |
| Users | All users, aggregated | Only sessions where telemetry got out |

**Why a startup failure shows in Monitor but not App Insights:** the App Insights SDK lives *inside* the app. "App open failed" means our JavaScript either never loaded or died before `initTelemetry()`, so it had no chance to send anything. Monitor's numbers come from the player that hosts the app, which is still running and records the failed open.

## Task 5 — Performance

See `perf-before-after.md`. Changes: `$select` exactly the columns shown (dropped `_fmh_asset_value`, added `fmh_description`,`createdon`) so the **Detail panel GET per click and the GET after Reassign disappear**; `MyProfile_V2` removed (objectId from `getContext()`), Manager_V2 cached per session; metadata `columns:'all'` (141 KB) → 11 columns (42 KB). **Cold session + 4 clicks: 8 calls / ~151 KB → 3 calls / ~48 KB; per click 1 → 0.** Both builds were production `vite build`s; the dev server (`pa app run`) additionally double-runs effects under React StrictMode.

## Task 6 — Export + alert

* Data export to App Insights is **Managed Environments only** — FMH-Dev was *Basic*; the user enabled Managed Environments (now *Standard*).
* PPAC → Manage → **Data export → App Insights** → package **FMH-Dev telemetry** (Power Automate: runs, triggers, actions) → `appi-fmh-dev` → *Connected*. One data type per package (radio buttons) → separate package for *Dataverse diagnostics and performance*. Data arrives within **24 h**.
* Flow runs land in `requests` with `customDimensions.resourceProvider = 'Cloud Flow'`, `signalCategory = 'Cloud flow runs'`, `resourceId` = flow ID.
* Alert **Failed requests - P1 Notifier** (`fmh-failed-requests-p1-notifier`): scope `appi-fmh-dev`, every 15 min / 15-min window, `Count > 0`, sev 2, action group `ag-fmh-dev-email` (email). Query = `queries.kql` #6. 15-minute frequency is the cheapest (~$0.50/month, prorated); deleted after the evidence with `alert.ps1 -Remove`.

## Task 7 — Service principal

* App registration **FMH Code App Deployer** → SP (enterprise app object ID `2f6e6b19-…`) → 7-day secret stored only in Key Vault → application user in FMH-Dev.
* `pa app share --principal <enterprise-app object ID> --access edit` (as the maker) — **"Environment-level permissions alone don't grant permission to update an existing app."**
* `sp-push.ps1` sets `PA_CLI_USE_SP_AUTH=true`, `PA_CLI_SP_CLIENT_ID`, `PA_CLI_SP_CLIENT_SECRET`, `PA_CLI_SP_TENANT_ID` for its own process only (no fallback to the cached user login), masks the secret, clears them after.
* Result: `lastModifiedBy = FMH Code App Deployer (ServicePrincipal)`, owner unchanged.

## Findings

1. **`pa app share` can't share to a group** (`InvalidPrincipalObject: The principal object is null`); it accepts users and SP object IDs. Groups work through the PowerApps `modifyPermissions` API with `type: Group`.
2. **`networkRequest` metric uses `status`, not `statusCode`** at runtime (raw keys `url,method,status,duration,responseSize`) although `Metrics.types.d.ts` declares `statusCode`. The SDK relays the host's JSON unchanged — code defensively.
3. Code-app CSP default **`connect-src 'none'`**; the App Insights web SDK needs the ingestion host **and `js.monitor.azure.com`** (config sync).
4. `(blocked:other)` = browser extension/tracking prevention; `(blocked:csp)` = CSP. Client-side telemetry silently loses users with blockers — Monitor doesn't.
5. App Insights tables ingest at different speeds: `AppEvents`/`AppPageViews` arrived ~2–3 min after `AppMetrics`/`AppDependencies` from the same HTTP batch. Wait ≥5 min before declaring data missing.
6. The single biggest payload was **metadata** (`getMetadata({schema:{columns:'all'}})` = 141 KB) — bigger than 20 list pages. Ask only for the columns you label.
7. **SP push 403 at `environments/checkAccess`** even with an app user holding System Administrator + an edit share. It succeeded only after `pac admin application register` (Power Platform management application). That registration is tenant-wide, so it was **unregistered immediately after** the push. In a real pipeline, decide this with the tenant admin.
8. Data export to App Insights requires a **Managed Environment**, the tenant Power Platform admin role, and takes up to 24 h; one data type per export package.
9. `customDimensions.resourceId` for a flow = Dataverse `workflow.resourceid` (the flow ID in the Power Automate URL), **not** `workflowid`.
10. Monitor → Power Apps has a dedicated **Code apps** tab with code-app-specific KPIs (data request success rate/latency) — but it's batch-refreshed and empty on day one.

## Cleanup (end of guide)

* Delete alert + action group now-ish: `.\alert.ps1 -Remove`.
* Delete app registration *FMH Code App Deployer* + app user `# FMH Code App Deployer`; KV secret expires 2026-11-28.
* Delete Entra group *FMH Technicians*; remove PPAC data-export packages; consider whether FMH-Dev stays a Managed Environment.
* `CspReport` function lives in `func-fmh-dev-l2m83` (goes with rg-fmh-dev).
