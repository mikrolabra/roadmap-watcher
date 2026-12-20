# Roadmap Watcher

Keeping up with the [Microsoft Copilot Roadmap](https://www.microsoft.com/microsoft-365/roadmap) (formerly the Microsoft AI at Work Roadmap) and [Azure Updates](https://azure.microsoft.com/updates) is a chore for IT admins and product owners. Roadmap Watcher is a Teams agent, built in Copilot Studio, that does it for them. Each user picks the products or product packs they care about, and the agent sends a ranked digest card on the schedule they choose. Each item reaches a user only once.

Every digest is grouped into three sections:

| Section | What goes in it |
| --- | --- |
| **Critical** | Security issues, items that need admin action, and retirements within the user's critical window |
| **Deprecation** | Retirements later than the critical window |
| **New feature** | Everything else |

Roadmap data comes from Microsoft's public Release Communications endpoint (`https://www.microsoft.com/releasecommunications/mcp`). It needs no sign-in and receives no customer data. User preferences and the roadmap cache are stored in Dataverse.

> This is a sample, not a supported product. The classification is keyword- and AI-based and can be wrong. Always check the linked roadmap item before acting on it.

## Screenshots

| Digest card in Teams | Settings card (`/mysettings`) |
| --- | --- |
| <img src="docs/images/digest-card.png" alt="Roadmap digest card in Teams listing six new features, each with its products, status and GA date" width="400"> | <img src="docs/images/settings-card.png" alt="My digest settings card with pack checkboxes, product pickers, frequency, look-ahead and critical window" width="400"> |

The **Roadmap Watcher Admin** app manages the catalog: packs, products and their aliases, and classification rules.

![Active Packs view in the Roadmap Watcher Admin app](docs/images/admin-packs.png)

![Active Products view with display names, aliases, source and item count](docs/images/admin-products.png)

## Commands

Generative orchestration is off. A Command Router topic catches every message, parses the slash command with Power Fx and redirects to the matching topic, so commands behave the same way every time. Each command topic calls one workflow.

| Command | Example | What it does |
| --- | --- | --- |
| `/mysettings` | `/mysettings` | Opens a settings card: packs, products, schedule, look-ahead, critical window, pause |
| `/help` | `/help` | Lists the commands |
| `/products [text]` | `/products teams` | Lists catalog products, filtered by text |
| `/packs` | `/packs` | Lists product packs and their codes |
| `/add <names>` | `/add teams, security` | Follows products or packs |
| `/remove <names \| all>` | `/remove purview` | Stops following products or packs |
| `/mysubs` | `/mysubs` | Shows what you follow |
| `/lookahead <1-24>` | `/lookahead 6` | How many months ahead the digest looks |
| `/critical <1-24>` | `/critical 3` | Retirements within this many months count as Critical |
| `/frequency daily \| weekly <day> \| monthly` | `/frequency weekly fri` | Sets the digest schedule |
| `/pause`, `/resume` | `/pause` | Stops or restarts digests without losing subscriptions |
| `/digest` | `/digest` | Sends the digest now |
| `/details <id>` | `/details 570439` | Fetches the full roadmap item or Azure update live |

The slash is optional (`help` works too). Teams reserves `/settings`, so use `/mysettings`. More in the [user guide](docs/user-guide.md).

## Workflows

All 19 are Copilot Studio workflows. Users need no Dataverse access: every workflow runs under one service connection and identifies the user by their Entra object ID.

| Workflow | Trigger | What it does |
| --- | --- | --- |
| **AIT Roadmap Watch - Harvest** | Daily, 06:00 UTC | Pages through Microsoft Copilot Roadmap items modified since the last watermark and upserts them into Dataverse. Keyword rules set the Security, Action required and Retirement flags. Hits on Action required and Retirement go through an AI prompt (`ait_VerifyRetirement`) that confirms or clears them. The watermark only moves forward after a successful run. |
| **AIT Roadmap Watch - Harvest Azure** | Daily, 06:00 UTC | Does the same for Azure Updates. Turned off by `ait_HarvestAzure = no`. |
| **AIT Roadmap Watch - Catalog Refresh** | Weekly, Monday 05:00 UTC | Reads product facets from the roadmap and adds new product names to the catalog. |
| **AIT Roadmap Watch - Digest** | Daily, 07:00 UTC | Finds every active subscriber whose digest is due and calls Send Digest for each. |
| **AIT Roadmap Watch - Send Digest** | Child workflow, called by Digest | Expands packs into products and selects unsent items within the look-ahead window. Ranks them Critical, then Deprecation, then New feature, and posts an Adaptive Card as the agent in the user's Teams chat. Records each sent item so it is never sent twice. |
| **Command workflows** (14) | Called by the agent | One per command topic. Each reads or writes Dataverse and returns text or card JSON to the topic. |

## What's in this repository

| Path | Contents |
| --- | --- |
| [`solution/src/`](solution/src) | The unpacked unmanaged solution **AIT Roadmap Watch**: the agent and its topics, 19 workflows, 8 tables, the admin app, 2 security roles, the AI prompt, 2 connection references and 12 environment variables |
| [`seed/`](seed) | Reference data as JSON (27 packs, 154 products, 208 pack-to-product links, 34 classification rules), a script that builds the Configuration Migration data file from it, and a PowerShell loader |
| [`schema/`](schema) | The table and choice definitions the loader reads, and its Dataverse helper module |
| [`docs/`](docs) | [Admin guide](docs/admin-guide.md) and [user guide](docs/user-guide.md) |

Ready-to-import files are attached to each [release](../../releases): the managed and unmanaged solution ZIPs and the reference data file.

## Install

The [admin guide](docs/admin-guide.md) has every step. In short:

1. **Check the prerequisites:**
   - an environment with Dataverse;
   - Copilot Studio capacity (Copilot Credits);
   - a service account with a licence that includes Teams;
   - AI prompts allowed;
   - no data policy that blocks HTTP with Dataverse and Teams;
   - outbound HTTPS to `www.microsoft.com`.
2. **Import the solution** (`AITRoadmapWatch_managed.zip`) and bind `ait_Dataverse` and `ait_Teams` to connections owned by the service account.
3. **Import the reference data** (`AITRoadmapWatch_data.zip`) with the Configuration Migration Tool (`pac tool cmt`), or run `seed/load-seed.ps1`. Dataverse rows don't travel inside a solution.
4. **Give admins the AIT Roadmap Watch Admin role.** End users need no role.
5. **Review the environment variables, then turn on the workflows** in this order: Catalog Refresh, Harvest, Harvest Azure, Send Digest, Digest, and the command workflows.
6. **Publish the agent** to the Teams and Microsoft 365 Copilot channel, and allow it in the Teams admin center.

Commercial cloud only. The agent speaks English only.

## Cost

Every workflow step costs 0.13 Copilot Credits, and AI prompt checks are charged on top. The credits come from the environment, whichever account runs the workflow. Rough figures from a test environment: harvests 150–200 credits a day, Catalog Refresh 150 a week, and about 34 per 25-item digest. When the environment runs out of credits, new workflow runs are blocked. See [section 7 of the admin guide](docs/admin-guide.md#7-licensing-and-cost).

## Licence

[MIT](LICENSE)
