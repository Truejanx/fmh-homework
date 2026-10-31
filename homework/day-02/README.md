# Day 2 README: data model, out-of-the-box logic and security

## Status
| Task | Status |
|---|---|
| 1. Six standard tables, lookups, Priority and Status choices | Done |
| 2. Sensor Reading as an elastic table | Done |
| 3. Business rule (P1 requires Asset) | Done, active |
| 3. Days Open calculated column | Done |
| 3. Open Work Orders rollup on Asset | TODO: confirm saved |
| 3. Auditing on Work Order | TODO |
| 4. Roles: FMH Dispatcher | Done |
| 4. Roles: FMH Technician, FMH Integration | TODO: confirm grids saved |
| 4. Business units, owner teams, access team template, field security | TODO |
| 5. Application user with FMH Integration | Done |
| 6. Data policy and error screenshot | TODO |
| North/South visibility test log | Pending: no second test user available |

## What disappeared on the elastic table (Sensor Reading)
- No rollup columns, no business rules and no many-to-many relationships (checked against the designer: TODO).
- A lookup from Sensor Reading to Asset was refused with "Cascade link type must be No Cascade." The New column screen has no cascade setting, so I created the relationship from the Asset side (One-to-many) with every behavior set to Cascade None.

**The five access levels and why roles are cumulative.**
The levels are None, User, Business Unit, Parent: Child Business Unit and Organization, from smallest to largest. A person's access is everything all of their roles allow added together, so a second role can only add access, never remove it.

**Owner teams versus access teams.**
An owner team is a standing group that owns records and gives its role to every member. An access team is a one-off pass for a single record, made from a template, so someone outside the owner's business unit can work on that one record.

**Why the application user can't ship in a solution, but its role can.**
The application user is tied to one app registration in one tenant, so it has to be created again in every environment. The role is a normal solution component, so it moves with the package and gets assigned to the new user.

**How a data policy can break a component.**
A flow can't mix connectors from different groups. If a policy puts Dataverse in Business and blocks another connector, a flow that uses both fails to save, or stops running.
