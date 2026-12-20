# Roadmap Watcher: user guide

Roadmap Watcher is an agent in Microsoft Teams. It sends you a digest of the Microsoft 365 roadmap items and Azure updates for the products you follow, on the schedule you choose. Each item reaches you once.

## Getting started

1. In Teams, open **Apps**, search for **Roadmap Watcher** and select **Add** (your admin may have added it for you already).
2. Open the chat with the agent. It greets you and creates your settings: a weekly digest on Monday, looking 3 months ahead.
3. Type `/mysettings` and pick packs or products on the card, then select **Save**. Or type `/packs` to see the packs and `/add security, teams` to follow some.
4. Your first digest arrives the next morning. Type `/digest` to get one now.

The slash is optional: `help` works as well as `/help`. Teams keeps `/settings` for itself, so use `/mysettings` or `settings` without the slash.

## The digest

The digest is one card with three sections, in this order:

| Section | What goes in it |
| --- | --- |
| **Critical** | Security issues, items that need action, and retirements within your critical window (`/critical`) |
| **Deprecation** | Retirements later than your critical window |
| **New feature** | Everything else |

All sections only show items due within your look-ahead period (`/lookahead`), plus items that are rolling out now. Each item shows its title with a link, its products and dates, and for Critical and Deprecation items the reason. Azure items start with "Azure ·". **Manage digest** on the card opens your settings card. A card holds up to 25 items (your admin can change this); the rest come in the next digest.

When you follow a new product, you also receive its items from the last 30 days.

## Commands

| Command | Example | What it does |
| --- | --- | --- |
| `/mysettings` (also `settings`) | `/mysettings` | Opens your settings card: packs, products, schedule, look-ahead, critical window, empty digests, pause |
| `/help` (also `/?`) | `/help` | Lists the commands |
| `/products [text]` | `/products teams` | Lists products, filtered by text. `/products azure` lists the Azure products |
| `/packs` | `/packs` | Lists the product packs and their codes |
| `/add <names>` (also `/subscribe`, `/sub`) | `/add teams, security` | Follow products or packs. Separate several with commas |
| `/remove <names>` (also `/unsubscribe`, `/unsub`) | `/remove purview` | Stop following products or packs |
| `/remove all` | `/remove all` | Stop following everything |
| `/mysubs` (also `/subscriptions`) | `/mysubs` | Shows what you follow |
| `/lookahead <1-24>` | `/lookahead 6` | How many months ahead the digest looks |
| `/critical <1-24>` | `/critical 3` | Retirements within this many months count as Critical |
| `/frequency daily` | `/frequency daily` | A digest every day |
| `/frequency weekly <day>` (also `/freq`) | `/frequency weekly fri` | A digest every week on that day |
| `/frequency monthly` | `/frequency monthly` | A digest on the first of each month |
| `/pause`, `/resume` | `/pause` | Stop or restart digests. You keep your subscriptions |
| `/digest` | `/digest` | Sends your digest now |
| `/details <id>` (also `/detail`) | `/details 570439`, `/details azure-567933` | Shows the full roadmap item or Azure update |

## How names are matched

For `/add` and `/remove`, each name is matched in this order:

1. a pack code, such as `security` or `az-compute`;
2. an exact product name, display name or alias, such as `teams`;
3. the one product whose name contains the text.

When several products match, the agent shows buttons to choose from. When nothing matches, it suggests `/products <text>`.

A product that you follow through a pack can only be removed by removing the pack. Your admin may limit how many products one person can follow; packs count as the products they contain. If an `/add` would go over the limit, nothing is added and the reply says so.

## Good to know

- Delivery is in the morning (UTC). The exact hour is set by your admin; `/mysettings` shows your next digest time.
- If nothing new comes up, you get no card, unless you switch on **Send a digest even when there are no new items** in `/mysettings`.
- The Microsoft 365 roadmap has few Power Platform and Dynamics 365 items, so the `erp`, `crm` and `powerplatform` packs are quiet. Microsoft publishes most of that content in its release plans.
- The agent speaks English.
