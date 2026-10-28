# FMH Requirements (Day 1)

## Users
- Dispatchers: 8 (office staff, assign and track work orders)
- Technicians: 40 (field staff, phones only)
- Integration accounts: 3 (ERP sync, nightly sweep, vendor API)
- Two business units: North and South (Day 2 uses this for security)

## Data volumes
- 50 million sensor readings per year (about 137,000 per day)
- 25 buildings, 3,000 assets
- 15,000 work orders per year
- 2,000 parts in the catalog

## Integrations
- ERP is the system of record for parts. FMH only mirrors them.
- Vendor pricing is looked up live. It is NEVER copied into Dataverse.
- Sensors stream readings into FMH.
- Email notification to the dispatcher when a P1 work order is created.

## SLAs
- P1: assigned within 1 hour, resolved within 4 hours
- P2: resolved within 24 hours
- Nightly overdue sweep finishes before 6 AM

