# Day 14 - Publish and consume Dataverse events

## Endpoints and steps (all in the FacilitiesMaintenanceHub solution)
| Endpoint | Type / contract | Auth | Step | Mode |
|---|---|---|---|---|
| FMH WorkOrderWebhook | Webhook (8) -> Function `WorkOrderWebhook` | WebhookKey (function key) | Work Order **Create**, PostOperation | **Sync** |
| FMH Service Bus fmh-workorders | Queue (PRT "Queue" = PersistentQueue, 6), JSON | SAS, rule `dataverse-send` (**Send only**) | Work Order **Update**, filtering `fmh_status`, PostOperation | Async |
| FMH Event Hub fmh-telemetry | Event Hub (7), JSON | SAS, rule `dataverse-send` (**Send only**) | Sensor Reading **Create**, PostOperation | Async |
| (plug-in) PublishP1ToServiceBus | posts to the Service Bus endpoint from code | - | Work Order Create + Update of `fmh_priority`, unsecure config = endpoint ID | Async |

Azure: `sb-fmh-dev-98rvt` (Basic) queue `fmh-workorders`; `evhns-fmh-dev-98rvt` (Basic) hub `fmh-telemetry`. The Function reads the queue with a separate **Listen-only** rule (`func-listen`). Setup: `Task0-Azure.ps1`, `Task1-5-Register.ps1` (log: `registration-log.txt`).

## Task 2 - making the Service Bus step synchronous
Rejected by Dataverse:
> Only asynchronous steps are supported for service bus plug-in.

Same for Event Hubs. **Only webhooks support synchronous steps** - a queue has no reply to wait for, so Dataverse won't hold the transaction open for it.

## Results (`Test-Events.ps1` -> `test-events.txt`, evidence in `verify-events.txt`)
| Action | What happened |
|---|---|
| Create P1 work order WO-202611-0012 | Webhook logged the context (sync, stage 40); PublishP1ToServiceBus posted it -> QueueConsumer: `Create ... fmh_priority=1` |
| Create P3 work order WO-202611-0013 | Webhook logged it; PublishP1ToServiceBus ran (job Succeeded) but **published nothing** |
| WO-202611-0013 status New -> In Progress | Service Bus step -> QueueConsumer: `Update ... changed: fmh_status=2` |
| 3 Sensor Readings | Event Hub step x3 (+2 more from the webhook Function's own receipt rows) = **5 incoming messages** on the hub |
All 8 async system jobs: Succeeded.

## Code
- `FMH.Functions/QueueConsumer.cs` - Service Bus trigger, `DataContractJsonSerializer` -> `RemoteExecutionContext`, one log line per message. If it throws, Service Bus redelivers (max 5) then dead-letters.
- `FMH.Plugins/PublishP1ToServiceBus.cs` - endpoint ID from the **unsecure** configuration (it isn't a secret; the SAS key lives on the endpoint record), `IServiceEndpointNotificationService.Execute(new EntityReference("serviceendpoint", id), context)` only when Priority = P1.

## Lessons
- **Only webhooks can be synchronous.** Service Bus and Event Hubs steps are async-only.
- A **step** on an endpoint publishes every matching event; a **plug-in** calling the notification service lets you decide (P1 only) before publishing.
- Writes made by a consumer can fire more events (the webhook's receipt rows reached Event Hubs) - watch for loops and noise.
- Send-only keys for Dataverse, listen-only for consumers: a leaked key can't be used for the other direction.
- Recommendation for each FMH consumer: `recommendation.md`.
