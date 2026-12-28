> [!NOTE]
> Edits of this mod file are not permitted.
> You may submit a bug report via the Github Repo, however, the prefered method is through our discord this allows us to easily ask questions sould I need more evidence https://discord.gg/aDTTXAhE2m

<ins>**NX Productions**</ins> (ModHub v1.0.0.0 · Latest v1.0.0.3)

A production management mod for Farming Simulator 25: an overview of every production facility with automatic management, plus stock, profitability, animal and logistics tools in one place.

**Mod Reviews:**

- Review 1: https://www.youtube.com/watch?v=Ba8uZ0xkE9I Thank you Welsh Sim Farmer
- Review 2: https://www.youtube.com/watch?v=txaAkGMpJU4 Thank you Gilgamoth
- Review 3: https://youtu.be/xiBMkSjElYc?si=cDdK42Rq-VnMmoz2 Thank you WolfieFarming

**Mod Review Updates:**

- v1.0.0.1 Wolfie Farming: https://youtu.be/gUEfjehgG_Y?si=A5YyOTaA7vMqetXR

**Usage:**

Open the in-game menu (ESC) and select the **Productions Manager** tab, or press **Right Shift + P**. Use the sub-tabs along the top to switch pages; the buttons along the bottom change with each page. **Right Shift + H** shows or hides the problem HUD. Both keys can be changed in the game's controls.

<ins>**Key Features**</ins>

**Productions**

- Inputs: every production with each input's stored amount and capacity

- Outputs: one row per product with internal storage, contents already sitting in your pallets, and an estimated output per month (pallets where a pallet size is known, otherwise litres)

- Recipes: each recipe with its ingredients and status (Active / Active (!) missing inputs / Inactive)

- Finances: monthly revenue, running costs and net profit per production, valued at the best price any selling station pays (and which station that is). Output auto-delivered to another building is shown in its own "Distributed" column instead of being counted as income

- Logistics: Supply Duration, Cycles/Mo, Output Mode, Destination and Status for every recipe, with buttons to change the output mode, activate/deactivate a recipe and open its schedule

- Production Schedules: choose the months each recipe runs; productions outside their months are paused and resumed automatically. The month list marks each output's best selling month(s)

- Processing Type: See if the production supports Serial (S) or Parallel (P) processing. When the production supports Parallel processing, for every tick the server does, every active recipe advances. When the production only supports serial processing, for every tick the server does, only ONE recipe advances in turn.

- CSV Export: Export all production data for external analysis

**Insights (v1.0.0.2)**

- Stock: everything your farm owns in silos, productions, animal pens, vehicles, pallets, bales and object storage, valued at today's best price and at its best month. Open Details for where it is stored, every sell point, a month-by-month price table and which recipes earn more than selling it raw

- Price Alerts: get notified when a product reaches its best month to sell

- Profitability: every recipe from your productions, productions for sale on the map and production buildings in the shop, compared by cost, value and profit per 1000 L and per month, with payback time. Filter by owned / for sale / shop and sort per month or per 1000 L

- Animals: every animal group with age, health, value and advice (keep producing, grow to N months, sell now, restore health), plus pen supplies, feed costs and output per month

- Network: the rules for Productions Logistics (below)

- This Month: a list of what needs doing now - price alerts, best-month sales, bales left on fields, full trailers, low animal food/water/straw, low production inputs and nearly full outputs

**Productions Logistics (v1.0.0.2, optional - off by default)**

- A demand-driven supply network between your productions, animal pens and silos, run every in-game hour

- Per product rules on the Network tab: game default, hold, supply the farm, store in a silo, sell now, sell in the best month, or supply and sell the surplus. Keep a reserve in the building

- Inputs can be blocked, given a priority (low / normal / high) and a fill target

- Nearest source first, farm-wide or within a set radius; automatic feed, straw and water; transport cost per 1000 L per km; this month's activity per building

**New in v1.0.0.3**

- Buy inputs: buy a recipe's missing inputs from the Logistics or Network tab. A quote shows every product, the markup, the delivery fee and the total before you pay

- Take out pallets: move stored output into a pallet at the building's pallet area (Network tab). Blocked pallet areas are reported as a notification and on the This Month list

- Problem HUD: an optional on-screen list of what needs attention, staying until it is fixed. Position, size, number of lines and severity are adjustable

- Mute alerts: per building (Logistics or Network tab) or per task (This Month tab); a filter shows muted tasks so they can be unmuted

- Schedules by hour: set start and end hours as well as months (overnight windows work). Schedules are now saved with the savegame and synchronized in multiplayer; existing schedules are migrated automatically

- Production speed: 50-300%, with running costs scaled so each cycle costs the same

- Logistics: when stock is short, share it most-urgent-first, in equal shares, or by demand

- Help tab: a short guide to every page

- Multiplayer: host-wide settings can only be changed by admins; rules, schedules, purchases and recipe changes need the farm's production permission. Notifications now reach every farm's players, and auto-management works for every farm and on dedicated servers

- 12 languages: English, German, French, Spanish, Italian, Polish, Czech, Russian, Brazilian Portuguese, Portuguese, Dutch and Turkish

- Fixes: switched-off schedule months no longer come back after a reload; recipes with identical names no longer get mixed up

**Settings Menu**

Access settings via ESC → Settings → Game Settings. The mod adds these sections:

- Productions Manager: auto-management, hide inactive productions, notifications and their thresholds and duration

- Productions Insights (personal to each player): animal supply warning level, full trailer size, free water, price basis (current or best month) and the processing advice threshold

- Productions Logistics: network on/off, supply range, include animal pens and silos, default fill target, transport cost, automatic water and its price, how short stock is shared

- Productions: HUD (personal): problem HUD on/off, position, size, lines and which problems it shows

- Productions: Purchasing: markup, delivery fee per order and per 1000 L, and how full a purchase fills each input

- Productions: Gameplay (off by default): water has no sale value, grape and olive yield multipliers, horse / pig / beef cattle value multipliers, production speed

Productions Manager, Purchasing, Logistics and Gameplay settings are controlled by the host (only admins can change them) and synchronized to every player in multiplayer; players joining a game receive the host's settings.

<ins>**Automatic Productions:**</ins>

**Automatically manages your production facilities:**

- Enabled: Productions activate when inputs are available and deactivate when outputs reach the high output threshold

- Disabled: Manual control only (default)

Productions outside their scheduled months are never restarted by auto-management.

**Languages:** English, German and French.
