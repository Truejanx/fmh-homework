# Day 17 – Agents: Copilot Studio, Microsoft Foundry and MCP

**Solution:** Facilities Maintenance Hub (FMH-Dev) · **Date:** 2026-11-20 · **Budget rule:** free only. Anything that needed Copilot Credits or a paid model deployment was built and configured, and the billing wall is captured as evidence.

```
             Teams / M365 / SDK client (Task 4, delegated user token)
                              │  CopilotStudio.Copilots.Invoke
                              ▼
            ┌──────── Maintenance Assistant (Copilot Studio, published) ────────┐
            │ tools: Get part price (custom connector) · Dataverse MCP Server    │
            │        Work IQ MCP (people, files, mail, calendar, sites, teams)   │
            │ knowledge: search all websites                                     │
            │ connected agent: Parts Forecaster (Foundry, Activity protocol)     │
            └──────────┬───────────────────────────────┬────────────────────────┘
                       │ MCP (user)                    │ Activity protocol
                       ▼                               ▼
     https://fmhdevcliff26.crm.dynamics.com/api/mcp ◄── Parts Forecaster (Foundry prompt agent,
                       ▲                                 MCP tool, Entra agent identity)
                       │ MCP (allow-listed client: my PowerShell client, Task 2)
```

## Deliverables

| Homework item | File / location |
|---|---|
| Agent export in the solution | Agent `fmh_maintenanceassistant_yFjAy4` (bot `076eb16b-…`) is a component of **FacilitiesMaintenanceHub** (component type 10226 bot + 10227 bot components) |
| MCP client session transcript | `task2-mcp-transcript.md` (client: `Mcp-Client.ps1`; tool list: `task2-mcp-tools.json`) |
| Foundry agent configuration | `foundry/parts-forecaster.agent.json` |
| REST call that enabled Activity | `foundry/rest-calls.md` (PATCH `…/agents/parts-forecaster?api-version=v1`) |
| Client library source and output | `FMH.AgentClient/Program.cs`, `task4-output-building-c.txt` |
| DLP before/after (needed to publish) | `dlp/fmh-dev-policy-after.json` |
| Screenshots (Tasks 1, 3, 5) | `screenshots/` (14 files, named by task) |
| README with the decision table | this file |

## Tasks and evidence

| # | Task | Result | Evidence |
|---|---|---|---|
| 1 | Maintenance Assistant with three tools, "Let other agents connect", publish | **Published** 2026-11-20 20:54 UTC after a DLP fix (see finding 1). Tools: **Get part price** (ConnectorTool, FMH Vendor Pricing OAuth), **Microsoft Dataverse MCP Server** (McpTool), plus **Work IQ** (McpTool), which the new agent experience adds by default (`"WorkIqAddedByDefault": true` in the bot configuration). The Day 10 **Create Work Order** agent flow no longer exists in FMH-Dev (no workflow of that name), so it is **not attached**. It can't run without credits anyway; rebuild it on a day with credits. "Let other agents connect to and use this one": not shown in the new Settings dialog's evidence and not visible in the bot configuration, so it's **unverified**. | screenshots, `dlp/` |
| 2 | Allow a non-Copilot-Studio MCP client, describe the schema, run a read query, attempt a delete, show RLS | **Done.** PPAC → Dataverse MCP: GA + Preview on; allowed client `fmh_day17azpowershell` (app 1950a258…) added. Schema via `describe('tables/fmh_workorder')`; two read queries; delete refused without approval, then succeeded on a throwaway sensor reading after approval. RLS shown through role privileges (no second sign-in). | `task2-*.md/json/png` |
| 3 | Foundry prompt agent "Parts Forecaster" with Dataverse MCP, Activity enabled via REST, connected to Maintenance Assistant | Agent created (`parts-forecaster:1`, Entra agent identity `c20c6094-…`); Activity enabled by REST PATCH (protocols: `activity`, `responses`); project connection `dataverse-mcp` (RemoteTool, agent-identity token). **Model deployment not created** (free-only), so the agent is configured but can't answer. **Connected** to Maintenance Assistant through Connected agents → Add → Microsoft Foundry: connection on the *Azure AI Foundry Agent Service* connector (Microsoft Entra ID user login, project endpoint), Agent ID `parts-forecaster`. Stored as bot component kind **`FoundryAgentTool`**; republished 2026-11-20 21:16 UTC. | `foundry/`, screenshots |
| 4 | Agents SDK client, interactive sign-in, "List overdue P1s in Building C" | **Ran end to end.** Interactive MSAL sign-in → token for the Power Platform API → Direct-to-Engine conversation with the *published* agent. The agent answered with the platform's credit wall: *"This environment is out of credits."* Auth, scope, environment and schema name were all accepted; only billing stopped the reply. | `FMH.AgentClient/`, `task4-output-building-c.txt` |
| 5 | Dispatcher app agent feed (Power Apps MCP Server tool, Dataverse trigger, Add to feed) | **2 of 3.** **Power Apps MCP Server** tool added (McpTool on the *Microsoft Power Apps* connector `shared_powertools`; DLP move needed) and the agent republished 21:49 UTC. **Added to feed** in the model-driven app `fmh_Dispatcher` (app designer → Agents → Agent feed). **Dataverse trigger: not available.** The new Copilot Studio agent experience has no Triggers UI: not in Build, ⋯ menu, Settings or Hooks, and the classic designer URL doesn't open for this agent. So the feed shows *"Needs setup to generate tasks – needs required connections before it can detect activity"*. Even with the trigger, running it needs Copilot Credits. Feed items would land in the Dataverse tables `agentfeeditem` / `agenttask`. | screenshots |
| 6 | Work IQ paragraph | Below | |

### Task 4 output

```
Agent : fmh_maintenanceassistant_yFjAy4 (environment ba0894ab-…, published)
Agent : You need credits to continue. … This environment is out of credits. Contact your admin to add more credits.

You   : List overdue P1s in Building C
Agent : You need credits to continue. … This environment is out of credits. …
```

Even with credits, the honest answer would be "none". FMH has **Building 1** and **Building 2**, and no Building C. The MCP transcript (Read 2) shows the open P1s per building, and 12 of them have no building at all.

### Why a service principal would force Direct Line

The Copilot Studio client library talks **Direct-to-Engine** (`api.powerplatform.com`) and needs the **delegated** permission `CopilotStudio.Copilots.Invoke`. That permission has no application-permission equivalent. An app-only token from a service principal (client credentials) carries no user and no delegated scope, so the engine rejects it.

A daemon, a back-end job or any other caller without a signed-in user has to use the **Direct Line** channel instead: the Bot Framework Direct Line API with the agent's web-channel secret, exchanged for a conversation token. The agent then can't rely on Entra user authentication. You would set it to *No authentication* or *Manual authentication*, and that in turn needs the DLP connector "Chat without Microsoft Entra ID authentication" or "Direct Line channels" to be allowed.

The trade-off: with Direct Line you lose the user's identity. There is no per-user Dataverse security and no SSO, and you have to protect the secret.

## Decision table: Copilot Studio vs Foundry prompt agent vs Foundry hosted agent

| | **Copilot Studio agent** | **Foundry prompt agent** | **Foundry hosted agent** |
|---|---|---|---|
| What you build | Low-code agent: instructions, tools (connectors, flows, MCP), knowledge, topics | A definition: model + instructions + tools (MCP, OpenAPI, search, code interpreter) | Your own code (Agent Framework, LangGraph, custom) in a container, run by Foundry Agent Service |
| Who builds it | Makers or developers in Power Platform | Pro developers / AI engineers | Pro developers |
| Model choice | Managed ("Auto" or a picked model) | Any deployed model in the project | Any; the code calls whatever it wants |
| Channels | Teams, M365 Copilot, web, Direct Line, SDK, other agents | Responses API; Activity protocol to reach Copilot Studio/M365 | Same endpoints as prompt agents, plus whatever your code exposes |
| Governance | Power Platform DLP, environments, solutions/ALM, Copilot credits | Azure RBAC, Entra agent identity, Azure billing per token | Azure RBAC, agent identity, container image supply chain |
| Bills via | Copilot Credits | Azure model consumption | Azure model consumption + compute |

| FMH scenario | Choice | Why |
|---|---|---|
| **A. Technicians and dispatchers ask about work orders and part prices in Teams, and create work orders** | **Copilot Studio** (Maintenance Assistant) | It runs where users already are (Teams/M365), reuses the existing custom connector, agent flow and Dataverse MCP with *their* security role, and stays under the same DLP and solution ALM as the rest of FMH. No code. |
| **B. Forecast parts demand from 90 days of work-order history** | **Foundry prompt agent** (Parts Forecaster) | It's a pure reasoning task over data: pick the model, tune the instructions, evaluate in Foundry, read Dataverse through MCP. No custom code is needed. It's exposed to Copilot Studio as a connected agent through the Activity protocol, so users never leave Teams. |
| **C. A predictive-maintenance agent that reads sensor readings from Service Bus/Event Hubs, runs a Python anomaly model and opens P1 work orders unattended** | **Foundry hosted agent** | It needs custom code and libraries (an ML model), long-running and event-driven execution, and no chat user. That rules out a prompt-only definition and a Copilot Studio conversation. The container runs with a managed/agent identity that has a Dataverse application user. |

## Task 6: Work IQ

Work IQ is the intelligence layer behind Microsoft 365 Copilot, and Copilot Studio exposes it as a tool. It has three layers:
- **Data:** the user's work signals in Microsoft Graph, such as mail, calendar, files, SharePoint sites, Teams chats and meetings, and people.
- **Memory:** what it learns about the user and their working patterns: preferences, relationships and ongoing work.
- **Inference:** reasoning over that data and memory to answer, summarise and act. In Maintenance Assistant, the Work IQ tool shows up as the capabilities *people, files, mail, calendar, sites and teams*.

Authorization is strictly **per user**. Every call runs with the signed-in user's delegated identity, so it only returns content that this user can already open. M365 permissions, sensitivity labels and Purview policies apply, and no shared service account sees everything. That's also why it can't serve an app-only or Direct Line caller.

**Where it fits FMH:** Dataverse (through the Dataverse MCP server) stays the system of record for work orders, assets and parts. Work IQ adds the *unstructured context around them*. A dispatcher could ask "what did the Building 1 manager email about the chiller this week, and is there an open work order for it?", or "find a slot in tomorrow's calendar to meet the HVAC vendor about WO-0008." It needs a Microsoft 365 Copilot license per user, and FMH-Dev has none, so it's configured here but not exercised.

## Findings and gotchas

1. **DLP blocked publishing, and agent channels count as connectors.** FMH-Dev Policy had *Microsoft Dataverse* in **Business**. The Dataverse MCP tool used that connection, while Work IQ MCP, "Knowledge source with public websites", "Chat without Microsoft Entra ID authentication", the Teams + M365 channel, Direct Line and Skills were all **Non-business**. The Publish button read "Publishing is blocked by your organization's data loss prevention policy." The fix was to move those connectors into Business in the environment-scoped policy (`dlp/fmh-dev-policy-after.json`, now 9 Business connectors). Custom connectors were unaffected: the policy's custom-connector pattern `*` is **Ignore**.
2. **Changing a DLP policy is a governance change.** My automation was not allowed to make it. A human admin made it in PPAC, which is the right control point.
3. **The draft agent wasn't in the `bot` table until it was published.** Before publishing, `bots` returned 0 rows. Afterwards it appeared (schema name `fmh_maintenanceassistant_yFjAy4`, publisher prefix `fmh_`) and was already in FacilitiesMaintenanceHub. The Work IQ components keep a `fmh_draft_…` schema prefix.
4. **The Allowed MCP Clients list is a Dataverse table** (`allowedmcpclient`), so rows are solution components and the unique name needs the publisher prefix (`fmh_…`), otherwise: "Export key attribute uniquename … must start with a valid customization prefix".
5. **An unlisted client gets HTTP 403**: "The application '1950a258-…' is not authorized to access MCP." The GA (`/api/mcp`) and Preview (`/api/mcp_preview`) servers have separate switches.
6. **Delete approval has two layers.** The tool is annotated `destructiveHint: true`, so the *client* must ask the user. The *server* also requires `hasUserApproved: true`; with false it returns "User approval is required to delete the record."
7. **`search("work order")` didn't find the custom table**, but `describe('tables/fmh_workorder')` worked. Name custom tables explicitly in agent instructions.
8. **Dataverse MCP from non-Copilot-Studio clients is metered in Copilot Credits** (since 15 December 2025). The calls still ran in FMH-Dev, which has no billing plan, so nothing was charged.
9. **Foundry data plane needs the Foundry User / Azure AI User role.** Subscription Owner alone got 403 on `/agents`.
10. **Foundry doesn't validate the model at create time.** The agent was created pointing at a deployment that doesn't exist; it would fail only at run time.
11. **Every Foundry agent gets an Entra agent identity** (from an AgentIdentityBlueprint app registration that Foundry creates). The endpoint defaults to the `responses` protocol only. `activity` must be added with PATCH (`application/merge-patch+json`), and the PATCH *replaces* the protocol and authorization lists, so you resend everything you want to keep.
12. **For the Foundry agent to reach Dataverse MCP as itself**, its agent identity would also need an Allowed MCP Clients row and a Dataverse application user. Both are documented here and not done, because the agent can't run without a model.
13. **Every new tool can re-trigger DLP.** Adding the Power Apps MCP Server (*Microsoft Power Apps* connector) and the Foundry connected agent (*Azure AI Foundry Agent Service*) each brought a Non-business connector into an agent that already used Business ones. Review showed "Data policy conflict – a recent data policy change blocks a component this agent uses". The fix was the same: move them to Business. In total, 9 connectors were moved for this one agent.
14. **Hooks ≠ triggers.** *Hooks (preview)* run a workflow at a point in the agent's own conversation loop (for example Start, pre-loop), so they fire when someone chats. A *trigger* starts the agent from an outside event, such as a new P1 row in Dataverse, with no chat at all. The agent feed needs a trigger.
15. **Adding a tool doesn't change the live agent until you publish.** The Power Apps MCP tool was saved at 21:31, but the published version (21:16) didn't have it until the next Publish at 21:49.
16. **The Day 10 agent flow was gone.** The Copilot Studio "Add a tool" search on the All tab shows only public catalog connectors. Agent flows live on the **Workflows** tab.

## Resources created (cleanup at the end of the guide)

| Resource | Where | Cost |
|---|---|---|
| Foundry account `fmh-foundry-c5hgi`, project `fmh-agents`, connection `dataverse-mcp`, agent `parts-forecaster` | rg-fmh-dev | $0 (no model deployment) |
| Role assignment Foundry User (me → project) | Azure RBAC | Free |
| App registration "FMH Copilot Studio Client" (`ce85f844-…`) + 2 AgentIdentityBlueprint registrations | Entra ID | Free; delete at the end |
| Maintenance Assistant agent | FMH-Dev solution | Copilot Credits only when used (none available) |
| Allowed MCP clients: GitHub Copilot App, `fmh_day17azpowershell`; PPAC MCP GA + Preview toggles | FMH-Dev | Disable at the end |
| FMH-Dev Policy: 9 connectors moved to Business (7 Copilot Studio/MCP + Microsoft Power Apps + Azure AI Foundry Agent Service) | Tenant DLP (FMH-Dev only) | Free; keep, or revert at the end |
