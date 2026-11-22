# Day 20 — Pipelines, Build Tools CI/CD, Prod release and smoke test

Solution **FacilitiesMaintenanceHub** · FMH-Dev → FMH-Test → FMH-Prod · Azure DevOps `dev.azure.com/cliffbradshaw/PL400-ALM` · IDs in `names.json`

| # | Task | Result | Evidence |
|---|---|---|---|
| 1 | Power Platform pipeline Dev → Test → Prod, **PreDeployment Step Required** on Prod + approval flow | ✅ custom host **FMH-Pipelines**; Prod run held at *Executing Pre-step* until approved, then deployed | `pipeline-setup.ps1`, `screenshots/task1-predeploy-approval-flow.png`, `task1-prod-deploy-approval.log` |
| 2 | Deploy v1.2 to Test via UI, then `pac pipeline deploy` | ✅ UI → **1.2.0.2**; CLI → **1.2.0.3** | `screenshots/task2-*`, `task2-pac-pipeline-deploy.log` |
| 3 | `build.yml`: Tool Installer → Who Am I → Export (unmanaged+managed) → Unpack to src/ → commit → Checker | ✅ run **#39**; commit `d9da4ac9` by *FMH build pipeline*; Checker **0/0/15 → 0/0/10** | `ado/fmh/pipelines/build.yml`, `logs/build39-*`, `checker-before/` |
| 4 | `release.yml`: Tool Installer → Pack (managed) → Import with deployment settings (async) → Publish | ✅ run **#44** (and #45); #40–#43 failed — see findings 6–9 | `ado/fmh/pipelines/release.yml`, `ado/fmh/settings/*.json`, `logs/release4*` |
| 5 | Full release to FMH-Prod + smoke test | ✅ except the agent (tenant Copilot credits exhausted) | table below, `screenshots/task5-*`, recording |
| 6 | Practice assessment + gap list | ⏳ the user takes it | — |

## Pipeline design

* **Custom host** (`FMH-Pipelines`, free Developer env, *Power Platform Pipelines* app) — required because *"personal pipelines can't be extended"*; the gated extension lives in the **Deployment Pipeline Configuration** app.
* Stages: **Deploy to Test** (FMH-Test) → **Deploy to Prod** (FMH-Prod, previous = Test, `predeploymentsteprequired = true`). Targets must be **Managed Environments** (FMH-Test, FMH-Prod enabled).
* Approval flow **FMH - Prod pre-deployment approval** (host): Dataverse *When an action is performed* (Catalog *Microsoft Dataverse Common*, Category *Power Platform Pipelines*, Action **OnPreDeploymentStarted**) → *Start and wait for an approval* → Condition → *Perform an unbound action* **UpdatePreDeploymentStepStatus** (`StageRunId` from trigger inputs, `PreDeploymentStepStatus` **20** = complete / **30** = reject, `Comments`).
* CLI: `pac org select --environment <HOST>` then
  `pac pipeline deploy --environment <DEV environment ID> --solutionName FacilitiesMaintenanceHub --stageId <stage> --currentVersion 1.2.0.2 --newVersion 1.2.0.3 --wait`

## Smoke test — FMH-Prod, 2026-11-22 04:07–04:18 UTC (WO-202611-0001 *SMOKE-PROD-1*, P1)

| Component | Result | How verified |
|---|---|---|
| Code app | ✅ opens and creates the WO (after enabling code apps in Prod) | recording |
| Plug-ins | ✅ `ValidateWorkOrderCreate` blocked P1 without asset (*"A P1 work order must have an Asset"*); `PrepareWorkOrderCreate` numbered it | screenshot, WO number |
| Webhook → Azure Function | ✅ `WEBHOOK-SMOKE-PROD-1` receipts at 04:07:09/10 | Dataverse + App Insights traces |
| Service Bus | ✅ `PublishP1ToServiceBus` async succeeded; `QueueConsumer` received both messages 04:07:34 | asyncoperations + App Insights |
| Cloud flow P1 Notifier (+ child flow) | ✅ run 04:17:58 **Succeeded** (first run failed: no Building seed data) | Flow API run + actions |
| Custom connector (FMH Vendor Pricing, OAuth) | ✅ `Get_part_price` OK | same run |
| Copilot Studio agent | ⚠️ not verifiable — **tenant Copilot Studio credits exhausted** (Dev and Prod); agent is deployed and published in Prod | screenshot of the error |

## Findings (exam-relevant)

1. **Export failed: "custom connector requires the custom connector to be added to a dataverse solution"** although it *was* in the solution — the connection reference's **`customconnectorid` lookup was empty**. Fixed by binding `CustomConnectorId@odata.bind` → connector record.
2. **Pipelines bump the build number on every deployment** (1.2.0.0 in Dev → deployed 1.2.0.1, 1.2.0.2 …) and write it back to Dev.
3. **Secret-type environment variables accept only a Key Vault path** (`/subscriptions/…/vaults/…/secrets/…`) — a URL in that field fails import with *"not a valid secret reference format"*.
4. **`pac pipeline deploy`**: the **active profile must point at the host**; `--environment` is the **source Dev environment ID** (a URL gives *"Unable to find deployment environment"*). `--newVersion` versions the *next* source export; the stage deployed the current version.
5. **Solution Checker**: 5 × `web-remove-console` fixed in `commands.js`/`workorder.js`; 6 × connector `HostNameNotValid` kept on purpose (`host = @environmentVariables("fmh_VendorApiBaseUrl")`).
6. **SPN import identity needs `prvWriteServiceEndpoint`** (service endpoints in the solution) → System Customizer isn't enough → System Administrator.
7. **Secret env vars are validated at import** — the importing identity needs **Key Vault Secrets User** on the referenced secret.
8. **A service principal can't bind user-owned OAuth connections** (`ConnectionAuthorizationFailed`; every connection here has `allowSharing=False`, even after sharing). Pattern used: the SPN release supplies **environment-variable values**; connection references are bound once in the target by the connection owner (`bind-prod-connections.ps1`) and keep their binding on later imports. Kept both files: `prod.deploymentsettings.json` (SPN) and `prod.deploymentsettings.user-run.json` (full mapping).
9. **Custom connector in a new environment** needs (a) its **per-environment redirect URI** added to the Entra app (`…/redirect/new-5ffmh-20vendor-20pricing-<env suffix>`), and (b) the **OAuth client secret** set again — secrets never travel in a solution. The connector's `ConnectorId` suffix also differs per environment.
10. **Environment settings aren't in the solution**: code apps had to be enabled in Prod (and took effect only after a while), CSP, Managed Environment, Copilot capacity, plug-in trace logging.
11. **Service-endpoint secrets** (webhook key, Service Bus SAS) don't travel — set per environment (`set-endpoint-keys.ps1`).
12. **Plug-in managed identity**: the federated credential subject contains the **environment ID** → added `fmh-plugins-prod` on `id-fmh-plugins`.
13. **Step state drift**: `RollbackTest` was disabled in Dev but arrived **enabled** in Prod — disabled it in Prod.
14. **Seed data**: a new environment has no assets/buildings → plug-in validation and the child flow failed until reference data was created. Add a data-seeding step to the release.
15. **Triggers matter for smoke tests**: P1 Notifier fires on **priority modified to P1**, not on create.
16. Double-clicking *Create* produced two work orders with the **same number** — the numbering plug-in isn't concurrency-safe.

## Homework files

* `ado/fmh/pipelines/build.yml`, `ado/fmh/pipelines/release.yml`
* run logs: `logs/build39-*.log`, `logs/release40-*.log` … `release44-*.log`, `task1-prod-deploy-approval.log`, `task2-pac-pipeline-deploy.log`
* Checker before: `checker-before/` (15 medium); after: build #39 log (10 medium)
* deployment settings (no secrets — Key Vault *reference* only): `ado/fmh/settings/prod.deploymentsettings.json`
* smoke-test recording: user's screen recording
* practice assessment + gap list: pending

## Cleanup (end of guide)

* Remove `System Administrator` from `# FMH Code App Deployer` in FMH-Dev/FMH-Prod, then delete the app users and the *FMH Code App Deployer* app registration (secret expires 2026-11-28).
* Remove the SP's **Key Vault Secrets User** assignment on `kv-fmh-cliff26/secrets/vendor-api-key`; unshare the 7 FMH-Prod connections.
* Azure DevOps: delete service connections *FMH-Dev SPN* / *FMH-Prod SPN* (and pipelines FMH-build/FMH-release if not kept).
* Federated credential `fmh-plugins-prod` (goes with rg-fmh-dev).
* Environments FMH-Prod and FMH-Pipelines (free Developer envs) — delete when done; redirect URI for the Prod connector can be removed from the *FMH Vendor Pricing Connector* app.
