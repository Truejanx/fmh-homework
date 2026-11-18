# FMH - how each downstream consumer should listen to Dataverse

**Decision:** ERP → **Service Bus queue** · BI → **Event Hubs** (telemetry) · Mobile push → **business event + Power Automate** · Audit archive → **Event Hubs with Capture**. Webhooks are kept for the one case only they can serve: a synchronous call that must answer before the save completes.

## The options at a glance
| | Webhook | Service Bus | Event Hubs | Power Automate trigger | Business event |
|---|---|---|---|---|---|
| Sync step possible | **Yes** (only one) | No - async only (*"Only asynchronous steps are supported for service bus plug-in"*, tested Day 14) | No - async only | No | Raised in the pipeline; subscribers run after |
| Delivery if the listener is down | Dataverse retries the async job, then fails | **Message waits in the queue** (TTL 7 days, retries, dead-letter) | Retained 1-90 days; readers replay from an offset | Flow retries per its policy | Depends on the subscriber (flow / Service Bus) |
| Throughput | One HTTP call per event | High | **Very high** (millions/sec, partitioned) | Low-medium, per-flow limits | Same as the subscriber |
| Readers | One URL | One receiver per message (queue); many with topics (Standard tier) | **Many independent readers** (consumer groups) | One flow per subscription | Any number of subscribers |
| Effort | Small: just an HTTPS endpoint | Small: queue + consumer | Medium: hub + consumer/stream processor | Lowest (no code) | Contract defined once (custom API); consumers pick their channel |

## ERP - **Service Bus queue** (`fmh-workorders`)
- ERP needs *every* work-order change, *exactly once*, even when the ERP is down for maintenance. A queue holds messages until the ERP's consumer reads them; failures are retried and end up in the dead-letter queue instead of being lost.
- Async step on Work Order Create/Update (filtering attributes, so only meaningful changes are sent). The consumer is a Function (`QueueConsumer`) that maps the RemoteExecutionContext to the ERP's format.
- Not a webhook: the ERP being offline would make every delivery fail. Not Event Hubs: ERP wants commands per record, not a stream.
- If a second system later needs the same messages, move to a **topic** with one subscription each (Standard tier).

## BI - **Event Hubs** (`fmh-telemetry`) for sensor readings
- Sensor Readings are high-volume, append-only telemetry (elastic table). Event Hubs is built for that stream, and several readers (dashboards, anomaly detection, Fabric/Stream Analytics) can each read it at their own pace through consumer groups.
- Async step on Sensor Reading Create (tested Day 14: 3 creates → 3 incoming messages).
- For *relational* BI on work orders, technicians and buildings, events are the wrong tool: use **Azure Synapse Link / Link to Microsoft Fabric**, which keeps a full, queryable copy without writing integration code.

## Mobile push - **business event `fmh_WorkOrderEscalated` + Power Automate**
- Push is needed only for the few events a technician must act on (P1 / SLA breach), and it should go out within seconds. The business event already exists and is raised both by the `RaiseEscalationEvent` plug-in and the nightly `SlaSweep` Function, so the push reacts to *the business fact*, not to column changes.
- A flow on "When an action is performed" (already in the solution as `OnWorkOrderEscalated`) sends the notification through the Notifications / Teams connector - no code, easy for the business to change the message.
- Low volume makes per-flow limits irrelevant. If push grew to thousands per minute, route the same business event to Service Bus and a Function using Azure Notification Hubs.

## Audit archive - **Event Hubs with Capture** (Standard tier)
- The archive needs an immutable, ordered, long-term copy of every change. Event Hubs Capture writes the stream to Blob/Data Lake as Avro files automatically - no consumer code, cheap storage, replayable.
- Basic tier (used for today's test) has no Capture; production would use Standard.
- Check first whether Dataverse **auditing + long-term retention** already meets the compliance requirement; if it does, nothing needs to be built.

## Where webhooks fit
Only when an external service must **answer during the save** - e.g. a vendor credit check that can block a P1 work order. It runs inside the pipeline's timing but **not** its transaction (Day 13: the Function's write survived the rollback), must reply within the timeout, and fails the save when the service is down. So: rare, fast, and never for fire-and-forget notifications.
