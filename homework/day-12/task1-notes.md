# Day 12 - Task 1 notes: background operations

## Results
| Path | Caller | Start call | Outcome |
|---|---|---|---|
| Web API, no Prefer header | Me (delegated, Az PowerShell) | 200 + result after 1.8 s | Synchronous |
| Web API, `Prefer: respond-async` | Me (delegated) | 202 Accepted, empty body, `Location` header, 0.68 s | Ready/Waiting (0) -> Completed (3)/Succeeded (30) in ~2 s |
| .NET `ExecuteBackgroundOperation` | App user (S2S certificate) | Returns `BackgroundOperationId` + `Location` in ~0.25 s | Succeeded (30) in ~4 s, after the role fixes below |

Traces: `task1-webapi-trace.txt`, `task1-dotnet-trace.txt`.

## What the backgroundoperation row looks like
- State: 0 Ready -> 1 Locked -> 3 Completed. Status: 0 Waiting For Resources, 20 In Progress, 30 Succeeded, 31 Failed.
- `inputparameters` / `outputparameters` are JSON arrays of `{Key, Value}`.
- `runas` = the user who started it - the worker runs **as the caller**.
- `retrycount`: a failing job retries (3 times here, ~2 min apart) before status 31 and `errormessage` are set.

## Finding: the caller needs extra privileges for the background path
The same app user ran `fmh_AssignTechnician` **synchronously** with no problem, but the background version failed until the
FMH Integration role got these (all Organization level):

| Privilege | Why | How it showed up |
|---|---|---|
| Create Background Operation | Create the ticket row | Execute threw immediately |
| Read Background Operation | Poll it | - |
| Write Background Operation | Worker updates the row as the caller | Stuck at "Waiting For Resources", no error, forever |
| Read Custom API | Worker rebuilds the request from the API definition | Failed (31) after 3 retries |
| Read Solution | Custom API metadata lookup | Failed (31) after 3 retries |
| Read Plug-in Type / Plug-in Assembly / Sdk Message | Added together to avoid more 7-minute retry cycles (exact need not isolated) | - |

Lesson: a background operation re-executes the request later, from metadata, as the caller - so the caller needs read
access to that metadata as well as to the data. Delegated calls by a System Administrator hide this.

## Why a background operation does not escape the 2-minute timeout
`respond-async` only changes who waits: the client gets 202 and leaves instead of holding the HTTP connection open.
The work itself is the same request running the same plug-in in the same sandbox, so the plug-in is still killed at
2 minutes. Long work belongs outside the plug-in - e.g. an Azure Function (Day 13) - and a background operation is
for decoupling the caller, not for making slow plug-ins legal.
