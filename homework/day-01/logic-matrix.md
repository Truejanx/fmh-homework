# FMH Logic Placement Matrix (Day 1)

| # | Rule | Where it runs | Why | Deterministic? |
|---|---|---|---|---|
| 1 | P1 requires an Asset | Plug-in (PreValidation) | Must hold for every caller, including the Web API | Yes |
| 2 | Work order number format | Plug-in (PreOperation) | Number must be stamped as the record is saved | Yes |
| 3 | Email dispatcher on P1 | Cloud flow | A follow-up after the save; the order is fine if the email fails | Yes |
| 4 | Nightly SLA sweep | Azure Function (timer) | Started by a clock; a big job outside the save | Yes |
| 5 | Red banner when overdue | Client script | Display for the person on the form, not enforcement | Yes |
| 6 | Closed work orders read-only | Client script (plug-in to truly enforce) | The form locks fields; only a plug-in blocks the back door | Yes |
| 7 | Warn about open work orders on an asset | Client script | A heads-up message on screen; nothing to enforce | Yes |
| 8 | Create 3 inspections when work starts | Plug-in (PostOperation) | If the inspections fail, the work order is wrong, so it stays in the transaction | Yes |
| 9 | Assign least-loaded technician | Plug-in behind a custom API | Quick, lives inside Dataverse, callable from form, flow and app | Yes |
| 10 | Sync parts from the ERP | External .NET program (ErpSync) | Data arrives from outside; nothing inside Dataverse triggers it | Yes |
| 11 | Answer "what's overdue in Building C?" | Agent | Started by a plain-English question | No |
| 12 | Draft a work order from plain English | Agent drafts, flow saves | AI understands loose language; saving must stay in auditable code | Draft: No. Save: Yes |

## What the agent may decide
It can read a plain-English request and draft a work order, because a person or a rule checks the draft before anything is saved.

## What must stay in code
Enforcing rules (P1 needs an Asset), numbering work orders, creating inspections, assigning technicians and saving records must stay in code. A wrong answer here would change real data, and code does the same thing every time and leaves a record of what it did.
