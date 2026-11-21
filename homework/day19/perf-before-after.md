# Day 19 Task 5 - before / after (networkRequest metrics → App Insights `AppDependencies`, query #4 in queries.kql)

Scenario: open the app in a fresh private window, then click 4 work orders.
Both builds are production `vite build` bundles (minified, no StrictMode double-effects - that only happens under `pa app run`).

| Call | Before (`index-B6BBo0sj.js`, 19:34Z) | After (`index-COMz_GoS.js`, 23:04Z) | Change |
|---|---|---|---|
| `GET fmh_workorders` (list page) | 1× · 217 ms · **6.7 KB** | 1× · 321 ms · **6.2 KB** | `$select` drops `_fmh_asset_value` (+ its annotations), adds `fmh_description`,`createdon` |
| `GET fmh_workorders(id)` (Detail) | **4×** (1 per click) · 1,288 ms · 2.4 KB | **0×** | Detail uses the list row; no GET after Reassign either |
| `GET v1.0/me` (MyProfile_V2) | 1× · 386 ms | **0×** | objectId comes from `getContext()` |
| `GET <user>/manager` (Manager_V2) | 1× · 366 ms | 1× · 1,059 ms (404) → **0× on reload** | result cached in sessionStorage |
| `GET EntityDefinitions(fmh_workorder)` (cold session) | 1× · 534 ms · **141.3 KB** (`columns:'all'`) | 1× · 405 ms · **41.8 KB** (11 columns) | once per session in both builds |
| **Calls, cold session + 4 clicks** | **8** | **3** | −63 % |
| **Bytes, cold session + 4 clicks** | **~151 KB** | **~48 KB** | −68 % |
| **Calls per extra click** | 1 | 0 | |
| **Calls on a warm reload** (same session) | 3 (list, me, manager) | 1 (list) | |
| Sum of request time, cold | ~2,790 ms | ~1,785 ms | −36 % |

Notes
- Durations are single samples from one user and swing ±2× between runs (the 404 manager lookup took 375 ms in one run and 1,059 ms in the next). **Call count and bytes** are the reliable wins; time follows them.
- "Before" run's metadata was already cached in that window, so the 141 KB cold-session figure comes from the 23:01 run of the first "after" build (same `columns:'all'` code).
- timeToAppInteractive: 973 ms (before) → 545 ms (after, 23:01 run). Not a controlled comparison - one sample each.
