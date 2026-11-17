# Day 12 - Task 3 notes: Power Platform managed identity for plug-ins

## What was built
| Piece | Value |
|---|---|
| User-assigned managed identity | `id-fmh-plugins` (rg-fmh-dev, eastus) - client ID `9f9bbdad-2afa-4547-bd27-98a867b39c05` |
| Key Vault | `kv-fmh-dev-3dba0` - access policy: identity may **get** secrets only. Secret `VendorApiKey` (dummy, 39 chars) |
| Signing certificate | Self-signed code-signing cert `CN=FMH-Plugins-MI-Dev`, thumbprint `FE657D96…3AE7`, non-exportable key in CurrentUser\My. Public part: `FMH-Plugins-MI-Dev.cer` |
| Plug-in | `FMH.Plugins.GetVendorKey` - `IManagedIdentityService.AcquireToken(["https://vault.azure.net/.default"])`, then GET the secret. Assembly Authenticode-signed with signtool and pushed with `pac plugin push` |
| Trigger | Custom API `fmh_TestVendorKey` (unbound action) - outputs KeyFound / KeyLength / KeyPreview (masked) / Message |
| Dataverse record | `managedidentities(752520ab-…)`: applicationid = identity client ID, credentialsource 2, subjectscope 1, **version 2**; bound to the FMH.Plugins assembly |
| Federated credential (v2) | Issuer `https://login.microsoftonline.com/adbe50e1-…/v2.0`, audience `api://AzureADTokenExchange`, subject below |

```
/eid1/c/pub/t/4VC-raMK_kKU4HBToHwGvw/a/qzXoWDkuqUa3l6zM5mM0Rw/n/plugin/e/ba0894ab-0a84-ecb0-8cfc-5ade5bec6914/h/f53ecd3d…5cc9
 |     |   |  encoded tenant ID       | fixed (Microsoft)     |         | environment ID                        | SHA-256 of the .cer
 |     |   tenant                     app                     component=plug-in                               (self-signed / dev format;
 v2 format, public cloud                                                                                       production uses /i/{issuerHash}/s/{subjectHash})
```

## How the token flow works
1. Plug-in calls `AcquireToken(scope)`.
2. Dataverse builds a signed assertion whose subject = tenant + environment + the certificate that signed this assembly.
3. Entra ID finds a federated credential on `id-fmh-plugins` with that exact issuer/subject/audience, and issues a token **for the managed identity**.
4. Key Vault checks its access policy for that identity -> HTTP 200.

Result: `task3-output.txt` - token in ~0.7 s, Key Vault 200, KeyFound = True, no secret stored anywhere in Dataverse.

## Why secure configuration strings are no longer the right home for secrets
- **The secret still exists and still has to be handled by people.** Someone pastes it into the step registration; it lives in the
  `sdkmessageprocessingstepsecureconfig` table, is copied per environment, and has to be rotated by hand in every environment.
- **Rotation breaks things.** Rotate the vendor key in one place and every step that holds the old copy fails until someone edits it.
- **Wide blast radius.** System administrators can read secure config; it travels with backups and environment copies.
- **No audit or central control.** Key Vault gives access policies/RBAC per identity, logging of every read, expiry, versioning and soft-delete.
- **Managed identity removes the secret from the plug-in entirely.** The plug-in proves *who it is* (signed assembly + environment) instead of
  *what it knows*. Nothing to leak, nothing to rotate in Dataverse - rotate the key in Key Vault once and every environment picks it up.
- The trust is narrow: only an assembly signed with this certificate, in this environment, in this tenant can get the token.
