---
name: check-items
description: Check every equipped item of a PoE2 build with headless Path of Building — what each item gives, which mods would be most valuable in each slot, and which slots have the biggest upgrade potential — then recommend what to upgrade first. Use when the user asks what gear to upgrade, which item is weakest, or what mods to look for.
argument-hint: "[build name or path to .xml] [damage|defence|balanced]"
---

# Check items

Works for any build in `builds/` (see `/update-build`). Paths are relative to the project root.

Arguments: `$ARGUMENTS`

## 1. Pick the build and focus

- Build: a name → `builds/<name>.xml`; a path → that file; nothing → the most recently changed
  `builds/*.xml` that isn't `*.prev.xml` or `*.test.xml`. Say which one. If `builds/` is empty, ask
  the user to run `/update-build` first.
- Focus: `damage`, `defence` or `balanced` (default) from the arguments or the user's words
  ("I die a lot" → defence). Focus decides how damage vs. effective HP is weighted.
- If the main skill looks wrong or config is at defaults, say so (see `/update-build` step 3):
  the numbers depend on them.

## 2. Run

From `pob\src`:
`..\runtime\luajit.exe ..\..\tools\pob_items.lua ..\..\builds\<name>.xml focus=<focus>`
(takes a few seconds; `top=N` shows more mods per slot.)

Output per slot, sorted by upgrade potential:
- what the item's mods give now (item vs. the same base without mods), its mods and requirements;
- **upgrade potential**: a rough "good rare" for this slot (the 6 most valuable kinds of mods at
  mid roll on the same base) compared with the equipped item. It ignores prefix/suffix limits and
  which mods can roll together, so read it as "how much this slot can matter", not as an exact item;
- the most valuable mods for the slot, from the trade site's mod list;
- a warning for uncapped resistances.
Score: 10 points ≈ +1% of the build's weighted damage/EHP.

## 3. Judge and report

PoB only scores what it models. Before recommending:
- **Uniques**: they may carry effects PoB values at 0 (movement speed, granted skills, utility). Name
  what would be lost before suggesting a rare instead.
- **Resistances**: if any is uncapped, the cheapest fix comes first (often a ring, belt, boots
  or helmet with resistances), even when damage slots show more potential.
- **Attributes / requirements**: replacing an item that gives Str/Dex/Int can make other gear or gems
  unusable. Check the build's attributes vs. requirements.
- **Weapons**: base damage matters as much as mods; compare weapon bases, not only mods.
- **Defence lost**: a damage upgrade on armour pieces that drops lots of evasion/armour/ES is a
  trade-off; say it.

Report short:
1. Build, main skill, DPS, EHP, warnings (one or two lines).
2. **Upgrade order**: the 3 slots to upgrade first, with why, and the 3–5 mods to look for in each
   (with the value they'd add).
3. Slots that are fine as they are.
4. Offer next steps: `/search-item <slot>` to find concrete items on trade within a budget.
