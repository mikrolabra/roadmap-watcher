# Roadmap Watcher: admin guide

For the Power Platform and Teams admins who install and run the agent. Users read [user-guide.md](user-guide.md).

Roadmap Watcher is the solution **AIT Roadmap Watch** (publisher Advanced AI Tools). Every day at 06:00 UTC it harvests the [Microsoft 365 roadmap](https://www.microsoft.com/microsoft-365/roadmap) and [Azure Updates](https://azure.microsoft.com/updates) into Dataverse. At 07:00 UTC it sends each subscriber whose digest is due a card in Teams, from the agent **Roadmap Watcher**.

## 1. What gets installed

| Component | Name |
| --- | --- |
| Agent (Copilot Studio) | Roadmap Watcher |
| Model-driven app | Roadmap Watcher Admin |
| Security roles | AIT Roadmap Watch Admin, AIT Roadmap Watch Service |
| Scheduled workflows | AIT Roadmap Watch - Harvest, - Harvest Azure, - Catalog Refresh, - Digest, and the child workflow - Send Digest |
| Command workflows | One per command topic (14), called by the agent |
| AI prompt | ait_VerifyRetirement |
| Connection references | ait_Dataverse (Microsoft Dataverse), ait_Teams (Microsoft Teams) |
| Environment variables | 12, see section 5 |
| Reference data (separate import) | 27 packs, 154 products, 208 pack-to-product links, 34 classification rules |

All 19 workflows are Copilot Studio workflows. The roadmap data comes from Microsoft's public Release Communications service at `https://www.microsoft.com/releasecommunications/mcp`. It needs no sign-in and receives no customer data.

## 2. Before you install

| Check | Where |
| --- | --- |
| An environment **with a Dataverse database**, in the tenant where your Teams users are. A new environment is fine. | Power Platform admin center → Environments |
| You are **System Administrator** in that environment | Environment → Settings → Users + permissions → Users |
| **Copilot Studio capacity** (Copilot Credits) for the environment. Every workflow run uses it, the scheduled harvests and digests included (see section 7). | Power Platform admin center → Licensing → Copilot Studio |
| A **service account** (a normal user account, not a person's) with a licence that includes **Microsoft Teams**. It owns the Dataverse and Teams connections that every workflow runs under. | Microsoft 365 admin center → Users |
| AI prompts allowed in the environment. If they are not, set `ait_AiVerification` to `false` after the install. | Environment → Settings → Features |
| No data policy blocks **HTTP** together with **Microsoft Dataverse** and **Microsoft Teams** in this environment | Power Platform admin center → Security → Data and privacy → Data policies |
| Outbound HTTPS to `www.microsoft.com` is allowed | Your network team |
| A **Teams admin** for step 4.8 | |

Commercial cloud only. GCC, GCC High, DoD and China tenants are not supported. The agent speaks English only.

## 3. Install

Download these files from the [latest release](../../releases/latest):

| File | Use |
| --- | --- |
| `AITRoadmapWatch_managed.zip` | The solution for normal use. Upgrades cleanly and can be removed in one step |
| `AITRoadmapWatch_unmanaged.zip` | The same solution, if you want to change it |
| `AITRoadmapWatch_data.zip` | The reference data: packs, products and classification rules |

You can also build the solution and the data file from this repository (section 3.3).

### 3.1 Import the solution

**Power Apps:** <https://make.powerapps.com> → select the environment (top right) → **Solutions** → **Import solution** → **Browse** → pick the ZIP → **Next**. On the **Connections** page, choose or create a Dataverse connection and a Teams connection signed in as the **service account** → **Import**. The import takes a few minutes.

**Power Platform CLI** ([pac](https://learn.microsoft.com/power-platform/developer/cli/introduction)):

```powershell
pac auth create --environment https://<your-org>.crm.dynamics.com
pac org who                      # check that this is the right environment
pac solution import --path AITRoadmapWatch_managed.zip --publish-changes
```

When you import with `pac`, bind the connection references afterwards (section 4.1).

### 3.2 Import the reference data

Dataverse rows don't travel inside a solution, so import them after the solution. Without the classification rules no item is ever flagged Critical, and without packs `/packs` is empty. Pick one way:

**A. Configuration Migration Tool** (Windows): run `pac tool cmt`, choose **Import data** → **Continue**, sign in to the environment, select `AITRoadmapWatch_data.zip` → **Import data**.

**B. PowerShell 7** (any OS, needs `pac` and the Azure CLI signed in to the environment):

```powershell
pac org who                         # the script writes only to this environment
az login
pwsh ./seed/load-seed.ps1 -WhatIf   # shows what would change
pwsh ./seed/load-seed.ps1
```

Both ways match rows by their keys (product name, pack code, rule flag and phrase), so running them again never creates duplicates. They overwrite the seeded columns (names, display names, aliases, descriptions, rule fields) and add missing pack links. They never remove your rows or links, and never change **Active**.

### 3.3 Build from source (optional)

```powershell
pac solution pack --zipfile out/AITRoadmapWatch.zip --folder solution/src --packagetype Unmanaged
pwsh ./seed/build-seed-data.ps1     # writes out/AITRoadmapWatch_data.zip
```

`solution/src` is the unpacked unmanaged solution. To get a managed solution, import the unmanaged one into a development environment and export it as managed.

## 4. Post-install checklist

Do these steps in order, signed in as the **service account** unless a step says otherwise.

### 4.1 Connections

Skip this if you chose the connections during the import (section 3.1).

1. Go to <https://make.powerapps.com> and select the environment (top right).
2. **Solutions** → **AIT Roadmap Watch** → **Connection references** (in Objects).
3. Open **ait_Dataverse** → **Connection** → **+ New connection** → Microsoft Dataverse → **Create** → sign in as the service account → pick it → **Save**.
4. Open **ait_Teams** and do the same with **Microsoft Teams**.

Every workflow runs under these two connections. Users of the agent never need their own Dataverse access.

### 4.2 Roles

In Power Platform admin center → environment → **Settings → Users + permissions → Users**:

1. Select each admin who will use Roadmap Watcher Admin → **Manage security roles** → tick **AIT Roadmap Watch Admin** → **Save**.
2. If the service account is not System Administrator, give it **AIT Roadmap Watch Service** too.

Users of the agent need no role.

### 4.3 Settings

**Solutions** → **AIT Roadmap Watch** → **Environment variables**. Review at least `ait_MaxProductsPerUser`, `ait_DeliveryHourUtc` and `ait_HarvestAzure` (section 5). To change one, open it, set **Current value** (not Default value) and **Save**.

### 4.4 Turn on the workflows

Open the solution's **Objects** and find the AIT Roadmap Watch workflows. Order matters:

1. **AIT Roadmap Watch - Catalog Refresh.** Run it once and it builds the product catalog, including Azure products not in the reference data.
2. **AIT Roadmap Watch - Harvest.** Run it once and it loads the last 90 days of Microsoft 365 roadmap items.
3. **AIT Roadmap Watch - Harvest Azure.** The same for Azure Updates. Skip it if you set `ait_HarvestAzure` to `no`.
4. Wait until **Roadmap Watcher Admin → Operations → Run logs** shows a **Succeeded** row for each harvest (usually 5–20 minutes).
5. **AIT Roadmap Watch - Send Digest**, then **AIT Roadmap Watch - Digest**. Digest runs daily at 07:00 UTC. For another hour, edit its schedule trigger and set `ait_DeliveryHourUtc` to the same hour.
6. Check that the 14 command workflows are **On**. Turn on any that are off.

If you open and publish a workflow in the workflow designer, check its connections afterwards. They must stay on the `ait_Dataverse` and `ait_Teams` connection references, not on end-user credentials. Otherwise every Teams user is asked to sign in to Dataverse, and runs with their own permissions.

### 4.5 Publish the agent

1. Go to <https://copilotstudio.microsoft.com> and select the environment.
2. **Agents** → **Roadmap Watcher**.
3. **Settings** → **Security** → **Authentication**: keep **Authenticate with Microsoft** → **Save**.
4. Select **Publish** → **Publish**. Wait for "Published".

### 4.6 Teams channel

1. In the agent: **Channels** → **Teams and Microsoft 365 Copilot** → **Add channel**.
2. **Availability options** → **Show to everyone in my org** → **Submit for admin approval**. (Or **Download .zip** to upload the app yourself in the Teams admin center.)

### 4.7 Cost guard

Power Platform admin center → **Licensing** → **Copilot Studio**. Watch the environment's consumption. Per-agent limits don't stop workflow runs, so cap spending through the environment's Copilot Credit allocation. Section 7 has the estimate.

### 4.8 Approve in Teams (Teams admin)

1. Go to <https://admin.teams.microsoft.com> → **Teams apps** → **Manage apps**.
2. Search **Roadmap Watcher** → open it → **Publish** (if submitted) and set it to **Allowed**.
3. Optional but recommended: **Teams apps** → **Setup policies** → the policy of your target users (or **Global**) → **Installed apps** → **Add apps** → Roadmap Watcher → **Save**.

Step 3 matters: a digest can only be posted to a user who has the app installed. Until then, the Digest run log shows "User not found" for that user. Setup policies can take up to 24 hours to apply.

### 4.9 Smoke test

As a normal user in Teams:

| Type | Expected |
| --- | --- |
| (open the agent) | Welcome message |
| `help` | The command list |
| `/packs` | 27 packs with product counts |
| `/add security` | "Added: pack security …" |
| `/digest` | A digest card, or "no new items" |
| `/mysettings` | The settings card |

## 5. Settings (environment variables)

| Variable | Default | Meaning |
| --- | --- | --- |
| `ait_MaxProductsPerUser` | 0 | Most products one user may follow, packs counted as their products. 0 = no limit |
| `ait_DeliveryHourUtc` | 7 | Hour (UTC) of delivery times shown to users. Keep it equal to the Digest workflow's trigger hour |
| `ait_DefaultLookaheadMonths` | 3 | Look-ahead of new users |
| `ait_DefaultCriticalWindowMonths` | 6 | Critical window of new users |
| `ait_MaxItemsPerDigest` | 25 | Items per digest card |
| `ait_BackfillDays` | 30 | History a new subscription receives |
| `ait_SendEmptyDigest` | no | Default for new users: send a "no new items" card when there is nothing new |
| `ait_HarvestAzure` | yes | Harvest Azure Updates and keep the Azure catalog current (`yes` / `no`) |
| `ait_AiVerification` | yes | AI check of keyword hits before an item is flagged Critical or Deprecation |
| `ait_MaxAiChecksPerRun` | 50 | Most AI checks per harvest; a cost guard |
| `ait_CloudInstance` | Worldwide (Standard Multi-Tenant) | Roadmap cloud filter. Leave as is |
| `ait_McpServerUrl` | `https://www.microsoft.com/releasecommunications/mcp` | Data source. Leave as is |

Workflows read the settings at the start of each run, so a change applies to the next run.

## 6. Day-to-day administration

Open **Roadmap Watcher Admin** (make.powerapps.com → Apps).

| Task | Where |
| --- | --- |
| Add or change a pack | Catalog → Packs. The **Code** is what users type (`/add <code>`); one lowercase word, hyphens allowed. Add products on the **Products** tab |
| Hide a product or pack | Set **Active** to No. Don't delete: subscriptions point to it |
| Give a product a short name | Catalog → Products → **Aliases**, comma-separated (e.g. `teams, msteams`) |
| Tune classification | Catalog → Classification rules: phrases per flag (Security, Action required, Retirement) and field |
| Correct a wrong flag | Operations → Roadmap items → open the item → change the flags |
| See who follows what | Users → Subscribers (tabs Subscriptions and Sent items) |
| Check the runs | Operations → Run logs; view **Failed runs** shows only failures, the **Error** tab says why |

New Microsoft 365 product names appear in the catalog automatically (Catalog Refresh, weekly). Add them to a pack yourself. New Azure products join their category pack automatically.

## 7. Licensing and cost

Every workflow step costs 0.13 Copilot Credits, and AI prompt checks are charged on top. The credits come from the environment's capacity, whichever account runs the workflow. Rough figures from a test environment:

| Activity | Approximate Copilot Credits |
| --- | --- |
| Harvest and Harvest Azure | 150–200 a day together; more on days with many roadmap changes |
| Catalog Refresh | 150 a week |
| One 25-item digest | 34 per user per digest |
| A command in Teams | The agent's reply plus the workflow it calls; `/digest` costs about as much as a scheduled digest |

When the environment has no credits left, new workflow runs are blocked: scheduled harvests and digests stop, and so do commands. Check rates against the current Copilot Studio licensing guide.

## 8. Upgrades

1. Import the new solution version the same way (section 3.1). With the managed solution, choose **Upgrade**. Your data and environment variable values stay.
2. Import the reference data again only if the release notes say it changed. Your own rows and links are kept (section 3.2).
3. In Copilot Studio, open the agent and select **Publish** again.
4. Read the release notes for any new environment variable or workflow to turn on.

## 9. Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| A workflow will not turn on | A connection reference has no connection | Section 4.1 |
| Teams users get a "Connect to continue" Dataverse card | A workflow was published in the designer with end-user credentials | Switch its connections back to the solution's connection references (section 4.4) |
| Harvest fails at the HTTP step | Data policy or network blocks the call | Allow HTTP in the environment's data policy; allow `www.microsoft.com` |
| Run log: "User not found" | The user has not installed the app | Section 4.8 step 3, or ask the user to open the agent once |
| The agent is not in Teams | Not published, or not approved | Sections 4.5 and 4.8 |
| Harvest says "AI check failed" | AI prompts off, or no credits | Turn on AI prompts, or set `ait_AiVerification` to `false` |
| Nothing runs, commands get no answer | The environment has no Copilot Credits left, or a workflow is off | Licensing → Copilot Studio; section 4.4 |
| Packs are empty after install | The reference data was not imported | Section 3.2 |

## 10. Uninstall

Power Apps → **Solutions** → **AIT Roadmap Watch** → **Delete**. For the managed solution this removes the agent, the workflows, the app and **all Roadmap Watcher tables and their data**. Remove the app from Teams in the Teams admin center.
