<img width="1062" height="686" alt="image" src="https://github.com/user-attachments/assets/5109c8e8-6d82-422b-a429-7c9927f2142e" />
<img width="784" height="980" alt="image" src="https://github.com/user-attachments/assets/a17fb458-a1f5-426b-b13b-79ecb036b1ee" />
<img width="857" height="421" alt="image" src="https://github.com/user-attachments/assets/99ce6200-7315-4a91-bfc5-c1bb9c959092" />
<img width="818" height="449" alt="image" src="https://github.com/user-attachments/assets/a70a4ec0-73c9-4c5a-8201-c3f27be6a76e" />
<img width="871" height="198" alt="image" src="https://github.com/user-attachments/assets/91570b9c-e1e7-44d3-9b27-10c6d11d5ec2" />
<img width="965" height="404" alt="image" src="https://github.com/user-attachments/assets/67e42101-bc07-409f-a593-89c91fa8967a" />
<img width="926" height="582" alt="image" src="https://github.com/user-attachments/assets/9bb3999b-76ba-4127-a570-43220231dc22" />
<img width="682" height="259" alt="image" src="https://github.com/user-attachments/assets/41111a9e-f425-487d-aded-b1375156d98e" />
<img width="670" height="250" alt="image" src="https://github.com/user-attachments/assets/1c579629-c3e7-4c99-8e6b-403b91be552a" />
<img width="662" height="251" alt="image" src="https://github.com/user-attachments/assets/a7fb492c-bb43-4b88-a731-42279886c456" />
<img width="1367" height="910" alt="image" src="https://github.com/user-attachments/assets/da62035e-9616-4e3b-bc1c-a84a1f831a1c" />
# Day 7 — AssetGallery (React dataset PCF), packaging, canvas test

Project: Facilities Maintenance Hub (FMH). Environments: FMH-Dev (unmanaged), FMH-Test (managed).

## 1. What is in this folder

| Path | What it is |
|---|---|
| `AssetGallery/` | React (virtual) dataset PCF: card gallery with paging, selection, Take Photo |
| `SlaCountdown/` | Day 6 field PCF (StandardControl), packaged here too |
| `FmhPcf/` | Solution packaging project (`.cdsproj`) that references both controls |
| `releases/FmhPcf_managed.zip` | Production-mode managed build (8,202 bytes) |
| `releases/FmhPcf_unmanaged.zip` | Production-mode unmanaged build |
| `evidence/` | Screenshots and the phone video (see section 4) |

`node_modules`, `out`, `bin`, `obj` are not committed. Unused template file `HelloWorld.tsx` removed.

## 2. What AssetGallery does

- Shows the Assets related to a Building as cards, inside the Building form (modern grid, Web / Mobile / Tablet).
- Paging: `pageSize` input property (default 8). Previous / Next buttons follow `paging.hasPreviousPage` / `hasNextPage` from the host.
- Selection: click a card to toggle; "N selected" counter. Uses `getSelectedRecordIds` / `setSelectedRecordIds`.
- Take Photo: shown only when the user has Write privilege on Asset (`hasEntityPrivilege`) AND exactly one card is selected. Calls `context.device.captureImage`, then `context.webAPI.updateRecord("fmh_asset", id, { fmh_photo: base64 })`.
- Manifest `<feature-usage>`: `Device.captureImage` (required), `Utility`, `WebAPI`.
- Platform libraries: React 16.14.0, Fluent 9.46.2 (host supplies them, so the bundle stays small).

## 3. How it was built and packaged

```
# per control (dev loop)
npm install
npm start watch            # test harness at localhost:8181
pac pcf push --publisher-prefix fmh

# packaging project
cd FmhPcf
pac solution init --publisher-name FMH --publisher-prefix fmh
pac solution add-reference --path ..\AssetGallery
pac solution add-reference --path ..\SlaCountdown

# managed, production mode
dotnet build -c Release -p:PcfBuildMode=production --no-incremental
# unmanaged, production mode
dotnet build -c Release -p:PcfBuildMode=production -p:SolutionPackageType=Unmanaged --no-incremental
```

`msbuild` was not installed on this machine; `dotnet build` (SDK 10.0.300) works for the `.cdsproj`.

Import order for other environments: `FmhPcf` first (controls), then FacilitiesMaintenanceHub (form that uses them).

## 4. Evidence checklist

- [ ] Building form showing the gallery with a card "Selected" and "1 selected"
- [ ] Paging with page size 2 (page 1: Previous greyed; last page: Next greyed)
- [ ] Desktop browser Take Photo error: `Required method 'Device.captureImage' not supported on this device. Error code: PlatformErrorCodes.OperationIsNotSupportedOnThisDevice`
- [ ] Phone screen recording: select card, Take Photo, "Photo saved."
- [ ] Asset record on desktop showing the saved Photo
- [ ] Solutions list in Dev (FmhPcf, Managed = No) and in Test (FmhPcf, Managed = Yes)
- [ ] Solution layers for `fmh_FMH.AssetGallery` in Dev: single "Unmanaged layer"
- [ ] Canvas: SlaCountdown green, amber, red + label showing Breached / On time
- [ ] Canvas: AssetGallery "Error loading control" with banner `hasEntityPrivilege: Method not implemented.`

## 5. Release vs Debug (size comparison)

| Build | Zip size | `AssetGallery/bundle.js` | `SlaCountdown/bundle.js` |
|---|---|---|---|
| `dotnet build -c Release` (label only) | 11,145 bytes | 16,667 | 6,157 |
| `dotnet build -c Debug` | 11,146 bytes | 16,667 | 6,157 |
| Release + `-p:PcfBuildMode=production` (managed) | 8,202 bytes | 5,194 | 2,254 |

Findings:
- The Release/Debug configuration label alone did not change the bundles. The Release zip still contained a development build: `bundle.js` starts with "ATTENTION: The "eval" devtool has been used (maybe by default in mode: "development")".
- Setting `PcfBuildMode=production` shrank the bundles by about 69% (AssetGallery) and 63% (SlaCountdown), and the whole zip by about 26% (zips are already compressed). Production mode also split out `bundle.js.LICENSE.txt` files.
- `solution.xml` shows `<Managed>1</Managed>` for the Release build. Managed vs unmanaged is a separate setting (`SolutionPackageType`).

## 6. Which APIs work where

| API / feature | Model-driven | Canvas | Power Pages |
|---|---|---|---|
| Basic props (bound / input / output), DOM, timers (SlaCountdown) | Works | Works (green / amber confirmed; red: [FILL IN]) | Not tested |
| Dataset (`context.parameters.assets`) | Works | Not reached (control crashed first) | Not tested |
| `context.utils.hasEntityPrivilege` | Works | Fails: "Method not implemented" | Not tested |
| `context.device.captureImage` | Phone: works. Desktop browser: `OperationIsNotSupportedOnThisDevice` | Not reached | Not tested |
| `context.webAPI.updateRecord` | Works (photo saved) | Not reached | Not tested |
| `context.utils.getEntityMetadata` | Works | Not reached | Not tested |

Why: the host decides which parts of `context` exist. A control that calls a missing method without checking crashes. Microsoft's `uses-feature` reference page lists `<feature-usage>` as "Available for: Model-driven apps", and states `required="true"` makes the component fail to load if the host lacks the feature.
Power Pages was not tested in this lab. [FILL IN if you check Microsoft Learn.]

## 7. StandardControl vs ReactControl (why the `init` signatures differ)

- StandardControl: `init(context, notifyOutputChanged, state, container)`. The host hands you an empty `div` (`container`) and you draw into it yourself with DOM code. `updateView` returns nothing. (SlaCountdown.)
- ReactControl (virtual): `init(context, notifyOutputChanged, state)` has no container. You do not draw; `updateView` returns a React element and the host renders it. That is also why React and Fluent can be platform libraries shared by the host instead of being bundled. (AssetGallery.)

## 8. Problems hit and how they were fixed

- Harness "Apply" button never loaded the CSV dataset (cause not found) -> tested in the real Dev environment instead.
- `pac pcf push` failed on ESLint rules (`prefer-includes`, `promise/always-return`) -> used `includes`, rewrote promise chains as async/await. (`npm start watch` does not run lint.)
- Import failed with Fluent 9.68.0 ("not supported by the platform") -> pinned manifest to 9.46.2. The "no active transaction" error was misleading. (`package.json` may still say 9.68.0: [FILL IN: match it to 9.46.2].)
- Gallery reverted to the default grid after ticking Mobile / Tablet -> in the grid's Components list, make sure Asset Gallery owns Web, Mobile and Tablet and Read Only Grid owns none; then Save and publish.
- Windows "Keep both" copies (`_1` files) and the template `HelloWorld.tsx` still building -> `Copy-Item -Force`, then check file sizes.
- `PowerAppsTools_fmh` (the temporary solution from `pac pcf push`) never appeared in the Dev Solutions list.
- `msbuild` not recognized -> `dotnet build`.
- Warning MSB3231 / MSB3061 during rebuild (locked `SolutionPackager.log` held by a leftover .NET Host process): build still succeeded; harmless.

## 9. Not confirmed / open

- Unmanaged zip: confirm `<Managed>0</Managed>` in its `solution.xml` and "Managed: No" in the Dev Solutions list.
- Canvas red (breached) case and the label formula `If(SlaCountdown1.isBreached, "Breached", "On time")`.
- Whether the grid's "Maximum number of rows" setting interacts with `pageSize`.
- Power Pages behavior.
