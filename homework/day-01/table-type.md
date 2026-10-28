# Table types and screens (Day 1, Task 4)

## Table types
| Table | Type | Why |
|---|---|---|
| Building, Asset, Work Order, Inspection, Technician, Part | Standard | Need the full feature set: relationships, business rules, rollups, row security, auditing |
| Sensor Reading | Elastic | 50 million rows a year is too much for a standard table. Elastic gives up rollups, business rules and many-to-many relationships |
| Vendor Price | Connector | Prices are read live and never stored in Dataverse. A virtual table would also avoid copying, but it gives up row security and auditing |

## Screens
| Screen | Surface | Why |
|---|---|---|
| Dispatcher's work order form | Model-driven form | Dataverse builds it from the tables; scripts and commands attach to it |
| Technician's phone app | Code app | Purpose-built, phone-friendly screens for field staff |
| Building Health (open work orders per building) | Generative page | A read-only summary page described in plain English, quick to create |
| SLA countdown in the Due Date field | PCF | Replaces one field with a custom live display |
| Asset photo gallery | PCF (React dataset) | A custom view of a list of assets with photo capture |
| "What's overdue in Building C?" | Agent | Started by a plain-English question |
