# Day 16 – Custom connectors over an Azure Function

**Solution:** Facilities Maintenance Hub (FMH-Dev) · **Date:** 2026-11-19

The Vendor Pricing API is an Azure Function on Flex Consumption (`func-fmh-pricing-ljf6u`). Power Platform reaches it through a custom connector that is protected by Entra ID. The connector is shaped by OpenAPI extensions, policy templates and C# custom code, and the P1 Notifier flow and a canvas test app both use it.

```
Flow / canvas app
   │  connection (OAuth, user sign-in)        ← connection reference fmh_FMHVendorPricing (flow)
   ▼
Connector runtime (APIM)
   ├─ request policies:  Set header x-fmh-client · Route GetPartPrice → /v2/prices/{sku}
   ├─ script.csx:        cents → decimal, snake_case → camelCase (GetPartPrice only)
   └─ response policy:   Set property currency=USD   (skipped when the script handles the op – see findings)
   ▼
Easy Auth (v2 issuer, audience api://a80f…, allowed client apps)  →  Function code CallerAuth (Entra principal OR x-api-key)
   ▼
GET /api/prices/{sku} · GET /api/v2/prices/{sku} · GET /api/vendors · GET /api/swagger.json
```

## Deliverables

| Homework item | File |
|---|---|
| Exported connector, OAuth (final) | `export/oauth/apiDefinition.swagger.json`, `apiProperties.json`, `script.csx`, `icon.png` |
| Exported connector, API-key variant | `export/apikey/…` |
| Function source | `FMH.VendorPricing/` (`PricingFunctions.cs`, `Program.cs`, `host.json`, `.csproj`) |
| Flow run with the transformed payload | `task7-flow-run.txt` |
| This README | `README.md` |

## Tasks and evidence

| # | Task | Result | Evidence |
|---|---|---|---|
| 1 | GetPartPrice `GET /prices/{sku}`, ListVendors, OpenAPI 2.0 | Deployed (.NET 10 isolated). The Swagger is hand-written and served by its own function. | `FMH.VendorPricing/`, `connector/apiDefinition.swagger.json` |
| 2a | Create from an OpenAPI file | **Kept.** This is the production connector, created with `pac connector create`. | `connector/`, `Create-Connectors.ps1` |
| 2b | Create from Azure Service (preview) | **Blocked.** It needs Functions runtime **~1** plus the App Service "API definition" setting. Flex Consumption runs ~4 only. | `task2-from-azure-blocked.png` |
| 2c | Create from blank, one action | Worked. ListVendors was built from a sample request and response, with an `x-api-key` header. Deleted afterwards. | `connector-blank/apiDefinition.swagger.json` |
| 2d | Import from GitHub | Option noted. It imports a Certified or Custom connector from a branch of microsoft/PowerPlatformConnectors. | `task2-import-from-github.png` |
| 3 | Entra ID (Easy Auth) with an OAuth 2.0 connector, plus an API-key variant | 8/8 auth tests passed. The OAuth connector test returned `caller: entra:<user>`. | `task3-auth-tests.txt`, `task3-oauth-connector-test.png` |
| 4 | `x-ms-summary`, `x-ms-visibility`, dynamic values on vendorId, environment-variable host | ListVendors is `internal` and feeds the vendorId dropdown. Host = `@environmentVariables("fmh_VendorApiBaseUrl")`. | `connector/apiDefinition.swagger.json`, `Task4-EnvVar.ps1` |
| 5 | Policies: set header, route to v2, set property | All three are live in the runtime. | `task5-6-connector-test.txt`, `task5-policy-vs-code.txt` |
| 6 | C# custom code | `unit_price_cents: 32772` becomes `unitPrice: 327.72`, and the fields are renamed. ListVendors passes through. | `connector/script.csx`, `ScriptCheck/` (compile check) |
| 7 | Connector in the P1 Notifier flow and a canvas screen, in the solution | The flow run succeeded and the notification includes "Part GRA-319131: 327.72 USD (Grainger)". The canvas app **FMH Pricing Test** is published in the solution. | `task7-flow-run.txt`, `p1-notifier-before/after.json` |

Transformed payload from the flow run:

```json
{ "sku": "GRA-319131", "vendorId": "V01", "vendorName": "Grainger", "unitPrice": 327.72, "currency": "USD",
  "inStock": true, "leadTimeDays": 4, "apiVersion": "v2", "client": "fmh-power-platform",
  "caller": "entra:<signed-in user>", "transformedBy": "script.csx" }
```

Each field shows which layer did its job:
- `apiVersion: v2` and `leadTimeDays` mean the route policy worked.
- `client` means the set-header policy worked.
- `unitPrice` and the camelCase names mean the script worked.
- `caller: entra:` means Easy Auth validated the OAuth token.

## Policy templates vs custom code

| | Policy templates | Custom code (`script.csx`) |
|---|---|---|
| What it is | Configuration: pick a template and fill in its parameters | C# (.NET Standard 2.0) class `Script : ScriptBase` with `ExecuteAsync()` |
| Good for | Common, declarative changes: set a header or query value, route or rewrite a URL, set host, set or convert a property, array/object conversions | Logic that templates can't express: computing values, reshaping a whole payload, conditional branching, merging calls |
| Scope | Per connector, optionally limited to specific operations; request or response section | Only the operations it handles; the rest pass straight through |
| Limits | Only the fixed set of templates | 5-second execution limit, about 1 MB script, allowed namespaces only, one script per connector, no external packages |
| Debugging | Hard; you can only observe the results | Code Logs tab in the test pane, `Context.Logger` |
| Exam rule of thumb | "Change a header, path or host with no code" → **policy** | "Transform or compute the payload" → **custom code** |

They run together. **Request** policies run *before* the script, so the script sees the added header and the rewritten path. On Day 16 I found that **response** policies were *not* applied to an operation handled by custom code. See the findings below.

## Why re-save the connector after changing an environment variable

`@environmentVariables("fmh_VendorApiBaseUrl")` in the host is **resolved when the connector is saved or imported**, not on each call. The resolved host is baked into the connector's runtime definition, which is the copy APIM uses.

If you change the environment variable's value later, existing connections keep calling the old host until the connector is **saved again**, which re-resolves the variable. Solution import into another environment counts as a save, so you set the value there before or during import and it resolves correctly.

That's why the environment-variable approach suits ALM, with a different value per environment set at deployment. It is not a live runtime switch.

## Findings and gotchas

1. **`pac connector update` doesn't push policy changes to the runtime.** It updated the Dataverse connector row, but the runtime copy kept the old route path. I polled for 4 minutes and nothing changed. `pac connector create` pushed everything, and so did saving in the UI ("Update connector"). Script changes *did* go live with `update`.
2. **The route policy's "New path" is relative to `basePath`.** With basePath `/api`, `/api/v2/prices/{sku}` became `/api/api/v2/…` (404). The correct value is `/v2/prices/{sku}`.
3. **Response policies were skipped when custom code handled the operation.** With the script active, `currency` stayed null. On a test connector without code, Set property worked. The script now applies the `USD` default itself.
4. **A blind base64 decode of OperationId corrupts GetPartPrice.** Microsoft's sample decodes `Context.OperationId` when it looks like base64 (a known regional issue). `"GetPartPrice"` is 12 characters, all in the base64 alphabet, so it "decodes" into junk and the script skips the transform. The fix is to accept a decoded value only if it matches a real operation ID.
5. **Deleted connectors are soft-deleted in the runtime.** The runtime name comes from the display name, so a recreated connector with the same name was rejected. The API-key variant became "FMH Vendor Pricing ApiKey".
6. **"Create from Azure Service" only works with Functions runtime ~1.** Modern Functions (~4, Flex Consumption) can't use it. You either import the OpenAPI definition or use API Management → Export to Power Platform.
7. **Connectors created outside a solution aren't solution-aware.** The blank connector, created from the Custom connectors page, existed only in the Power Apps API and not in Dataverse's `connector` table. Create connectors *inside* the solution if they need to travel.
8. **The canvas app vs the flow:** the flow uses connection reference `fmh_FMHVendorPricing`, but the canvas app links to the connection directly.
9. **The runtime's `scriptOperations` comes back empty** for both connectors, yet the script still runs for GetPartPrice. Don't rely on that field to check whether code is active.
10. **Easy Auth strips forged `X-MS-CLIENT-PRINCIPAL-*` headers.** Test 2 (forged header, no token) returned 401. Because of that, the code can trust the header when it's present.
11. **Flex Consumption allows one app per plan.**
12. **The Functions OpenAPI extension is stale**: last released in 2023, targets net6/7, and doesn't support the ASP.NET Core integration model. That's why the Swagger is hand-written.
13. **Mistake I made:** I overwrote the environment variable's current value without reading it first. The variable dated from 6 November and had the default value `https://example.invalid/api`. Any earlier current value couldn't be recovered, but I checked that no flow or connector used it. `Task4-EnvVar.ps1` now logs the previous value before changing it.

## Resources created (cleanup at the end of the guide)

| Resource | Where | Cost |
|---|---|---|
| Function app `func-fmh-pricing-ljf6u`, plan `asp-fmh-pricing`, storage container `deploy-pricing` | rg-fmh-dev | Flex Consumption: pay per execution, about $0 at this volume |
| Key Vault secrets `PricingApiKey`, `PricingConnectorClientSecret` (90 days) | kv-fmh-dev-3dba0 | Negligible |
| App registrations "FMH Vendor Pricing API", "FMH Vendor Pricing Connector" | Entra ID | Free; delete at the end |
| Connectors "FMH Vendor Pricing" (OAuth), "FMH Vendor Pricing ApiKey"; connection reference `fmh_FMHVendorPricing` | FMH-Dev solution | Included |
| Connection "Day16 script test" (API-key connector) | FMH-Dev | Delete at the end |
| Canvas app "FMH Pricing Test" | FMH-Dev solution | Included |

Already cleaned up: the throwaway PolicyTest connector and its connection, the "FMH Pricing Blank" connector, and test work order WO-202611-0012.
