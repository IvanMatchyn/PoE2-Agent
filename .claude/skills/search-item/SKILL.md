---
name: search-item
description: Search the official PoE2 trade site for items that beat the user's equipped item in one slot (dagger, bow, body armour, helmet, gloves, boots, ring, amulet, belt, shield, focus ...), within the price they can pay, and rank the listings with headless Path of Building by the real damage/defence change for their build. Use when the user wants to buy an upgrade or asks what to buy for a slot.
argument-hint: "<item or slot: dagger | body armour | ring ...> [max price + currency] [build name] [damage|defence|balanced]"
---

# Search trade for an upgrade

Works for any build in `builds/` and any slot. Paths are relative to the project root.

Arguments: `$ARGUMENTS`

## 1. Work out what to search

- **Build**: a name in the arguments → `builds/<name>.xml`; otherwise the most recently changed
  `builds/*.xml` that isn't `*.prev.xml` / `*.test.xml`. Say which. None → ask for `/update-build`.
- **Slot** from the item word. PoB slot names: `Weapon 1`, `Weapon 2` (off-hand: shield, focus,
  quiver, second weapon), `Helmet`, `Body Armour`, `Gloves`, `Boots`, `Amulet`, `Ring 1`, `Ring 2`, `Belt`.
  - Weapon words (dagger, bow, sword, staff, wand, quarterstaff ...) → the weapon slot holding that
    type. If both hands hold one (dual wield), search the weaker one (lower value in `/check-items`)
    or ask which.
  - "ring" → the weaker ring, or ask.
  - The search uses the category of the item **currently equipped** in that slot (a dagger slot
    searches daggers). If the user wants a different item type there, say this tool can't switch
    types yet.
  - Empty slot → still works: the search looks for items with the mods that help most.
- **Focus**: damage / defence / balanced (default), from the user's words.
- **League**: the character's league, from `builds/_api/<name>.json` (`.character.league`) if present,
  otherwise ask. Check the exact name against
  `curl -s -A "poe2-agent-pob-headless/1.0" https://www.pathofexile.com/api/trade2/data/leagues`.

## 2. Ask for the budget (always)

If the arguments don't give a maximum price, ask the user with AskUserQuestion before searching:
"What's the most you can pay for this <slot>, and in which currency?" Offer a few typical amounts
for the character's level and an "other" answer; currencies: Exalted Orb (`exalted`),
Divine Orb (`divine`), Chaos Orb (`chaos`). Only listings priced **in that currency** match, so mention
that and offer a second search in another currency if results are thin.

## 3. Build the search

From `pob\src`:
`..\runtime\luajit.exe ..\..\tools\pob_trade.lua query ..\..\builds\<name>.xml "<slot>" price=<max> currency=<id> focus=<focus> out=..\..\builds\_reports\<name>-<slot>-query.json`

It weighs every mod the trade site knows for this item category against the build and searches for
listings with **at least 3 of the 20 most valuable mods** (`min=`, `mods=`), within the budget,
equippable at the character's level (`maxlevel=`), **most expensive first** (`sort=asc` for bargains).
(Logged-out searches can't use the trade site's weighted sums, so PoB does the ranking in step 5.)

## 4. Search and fetch (official API, no login)

From the project root:
`bash tools/trade_fetch.sh "<league>" builds/_reports/<name>-<slot>-query.json builds/_reports/trade-<slot> 2`

- One search + up to 2–3 fetches of 10 listings per run. **Rate limits** (logged out): about 5 searches
  per 10 s, 15 per minute, 30 per 5 minutes; going over locks the IP out for minutes. The script prints
  the rate state: if a counter is close to its limit, wait before searching again (tell the user)
  instead of retrying. Never loop searches.
- `SEARCH ERROR ... too complex` → lower `mods=`; 0 results → lower `min=` to 2, raise the budget, or
  try another currency (ask the user first if it changes their budget).

## 5. Rank the listings with PoB

From `pob\src`:
`..\runtime\luajit.exe ..\..\tools\pob_trade.lua eval ..\..\builds\<name>.xml "<slot>" ..\..\builds\_reports\trade-<slot>\fetch1.json ..\..\builds\_reports\trade-<slot>\fetch2.json focus=<focus> top=10`

Each listing is put into the build in place of the equipped item and the whole build is recalculated:
score (> 0 = better than now), DPS % and EHP change, life/ES/evasion/armour, resistances, attributes,
and `⚠ needs more Str/Dex/Int` if the build couldn't equip it.

## 6. Report

1. Build, slot, equipped item, budget, how many listings were checked, and the trade-site link
   printed by `trade_fetch.sh` (the user can open it to see/buy).
2. The **3–5 best upgrades** in a table: price, DPS %, EHP, key changes (resistances!), and warnings
   (requirements not met, defence lost, resistances dropping below cap).
3. One clear pick ("best for the money") and why.
4. How to buy: open the trade link or copy the whisper message printed for the listing into the
   game chat. Prices and availability change fast; listings may be gone.
5. If nothing beats the equipped item: say so and suggest a higher budget, another currency,
   or `/check-items` to find a slot where money does more.

Don't buy, message sellers or log in on the user's behalf.
