# FMH architecture (Day 1)

```mermaid
flowchart LR
  subgraph PP["Power Platform"]
    MDA["Dispatcher model-driven app"]
    CA["Technician code app"]
    DV[("Dataverse tables")]
    PL["Plug-ins and custom API"]
    CF["Cloud flows"]
    AG["Maintenance Assistant agent"]
    CC["Vendor Pricing custom connector"]
  end
  subgraph AZ["Azure"]
    FN1["Function: nightly SLA sweep"]
    FN2["Function: webhook receiver"]
    SB["Service Bus queue"]
    EH["Event Hub"]
    KV["Key Vault"]
  end
  subgraph EX["External systems"]
    ERP["ERP: parts catalog"]
    SEN["Sensors"]
    VEN["Vendor pricing API"]
  end
  MDA --> DV
  CA --> DV
  PL --- DV
  DV --> CF
  AG --> DV
  AG --> CC
  CC -->|"live price lookup"| VEN
  FN1 -->|"managed identity"| DV
  DV -->|"webhook"| FN2
  DV -->|"async event"| SB
  DV -->|"sensor events"| EH
  PL -->|"managed identity"| KV
  ERP -->|"Upsert sync"| DV
  SEN -->|"readings"| DV
```
