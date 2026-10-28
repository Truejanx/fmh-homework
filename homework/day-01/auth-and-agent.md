# Agent platform and auth model (Day 1, Task 5)

## Copilot Studio vs Foundry
- Maintenance Assistant: **Copilot Studio**. It is low-code and plugs straight into the flows, the custom connector and Dataverse without writing agent code.
- Parts Forecaster (later): **Foundry**. It needs a custom model and code-level control.

## Who is signed in for each piece
| Piece | Runs as | Why |
|---|---|---|
| Technician in the code app | Signed-in user | Their own row security must apply |
| Dispatcher in the model-driven app and form scripts | Signed-in user | Same reason |
| Agent answering a technician's question | Signed-in user | A technician must not see South data through the agent |
| ERP sync program | Application user | No person is present; uses the FMH Integration role |
| P1 Notifier flow (service principal connection) | Application user | Must keep working when its owner is signed out |
| Nightly SLA sweep (Azure Function) | Managed identity | Azure holds the credential, so no secret is stored |
| Plug-in fetching the vendor API key from Key Vault | Managed identity | No secret in plug-in configuration |
