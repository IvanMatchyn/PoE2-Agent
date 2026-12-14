---
name: check-gems
description: Check the skill gems and support gems of a PoE2 build with headless Path of Building — what each socketed support gives, what a higher gem level or quality adds, and which compatible support gems would add the most when swapped in or added — then recommend how to improve each skill's setup. Use when the user asks about their supports, gem links, which support to use, or how to improve a skill's gems.
argument-hint: "[build name or path to .xml] [skill name or group number] [damage|defence|balanced]"
---

# Check gems

Works for any build in `builds/` (see `/update-build`). Paths are relative to the project root.

Arguments: `$ARGUMENTS`

## 1. Pick the build, skills and focus

- Build: a name → `builds/<name>.xml`; a path → that file; nothing → the most recently changed
  `builds/*.xml` that isn't `*.prev.xml` or `*.test.xml`. Say which one. If `builds/` is empty, ask
  the user to run `/update-build` first.
- Skills: all of them by default (`group=all`); `group=main` for the main skill only; a skill name
  from the user → find its group number in the tool's output (`== Group N: <skill>`) and rerun with
  `group=N` if needed.
- Focus: `damage`, `defence` or `balanced` (default), from the arguments or the user's words.
- If the main skill looks wrong or the config is at PoB defaults, say so: the numbers depend on them.

## 2. Run

From `pob\src`:
`..\runtime\luajit.exe ..\..\tools\pob_gems.lua ..\..\builds\<name>.xml group=all top=5 focus=<focus> csv=..\..\builds\_reports\<name>-gems.csv`
(about 1–2 s per skill; the CSV has every tested gem.)

Per skill group, main skill first:
- **scored by**: the skill's own damage if it deals damage (secondary damage skills as "% of the main
  skill's DPS", so every number is on one scale); else the main skill's damage + EHP (marks, buffs,
  movement skills). Utility skills PoB can't measure get one line: "PoB sees no effect".
- **current supports**: `value` = what each support gives now (the support switched off).
- **skill gem upgrades**: +1 level, the highest level the character level allows, 20% quality.
- **other tier of a socketed support**, **replace weakest (<support>)**, **add in a free socket**:
  compatible supports PoB scores higher, best tier per gem family, with mana cost and spirit change
  and a WARNING if attribute requirements would fail. `(lineage)` = rare unique-like supports;
  `(tier N)` = support gem tier.
- **what the suggested gems do**: each suggested gem's effect text from PoB's data. Use it; don't
  describe gems from memory.
- Score: 10 points ≈ +1% of the build's weighted damage/EHP.

## 3. Judge the results (don't just copy the list)

PoB only values what it models. Before recommending, check each pick:
- **Mechanics PoB doesn't calculate**: Impale, Scorch, Brittle, Sapped are forced to 0 in PoB-PoE2; so
  are utility effects (Conceal, movement, cooldowns, combo, Glory, shades). A support worth 0 there
  is not useless. Never suggest removing it on PoB's word alone; ask the user what it's for.
- **Read the gem notes for conditions and downsides**: Glory/Combo requirements, "no other supports",
  "less damage", other damage types removed (Brutality), flask charges consumed (Ambrosia). Say
  them next to the pick. A support that needs a playstyle change is not a free swap.
- **Strange numbers**: a support whose removal *raises* DPS, or a support worth hundreds of % on a
  secondary skill, means PoB sees that skill differently from how it's played (e.g. it doesn't
  poison in PoB, or its job is a debuff/combo/trigger, not damage). Point it out and ask; don't
  recommend from it.
- **Free sockets**: "add" only works if the skill gem has an empty support socket (sockets are added
  to the gem itself). PoB doesn't know the socket count: ask, or recommend "replace" instead.
- **One gem per family on a skill**: the tool already treats another tier of a socketed support as a
  swap. Rules for reusing the same support on several skills, and how tiers are obtained (uncut
  support gem levels), change between patches: check the current patch notes or poe2wiki before
  stating them.
- **Lineage supports** are rare and often expensive: say so, and offer a cheap alternative from the list.
- **Costs**: a pick that raises mana cost a lot can break mana sustain; a buff that reserves more
  Spirit than available won't fit. If the tool warns Spirit is over-reserved, the build's config
  probably lacks quest rewards (Configuration tab → quest checkboxes): suggest `/update-build` or
  fixing the config before trusting buff/aura numbers.
- **Skill gem level**: higher levels need an Uncut Skill Gem of that level and the character level
  shown; quality comes from Gemcutter's Prisms. Mention both as cheap upgrades when they score well.

## 4. Report

Short and practical:
1. Build, main skill, DPS, EHP and warnings (one or two lines).
2. **Main skill**: what each support gives now (rank them), the best swap for the weakest one (with
   its condition/downside), the best addition if a socket is free, and the gem level/quality gain.
3. **Other skills**: only the ones with a clear, real improvement; one line each. Group utility skills
   in one line ("PoB can't value: ...").
4. **Upgrade order**: the 3–5 changes worth the most per effort/cost (cheap first: gem level, quality,
   a normal support swap; lineage gems last, with price caveat).
5. Caveats: config assumptions and anything PoB can't value.

Offer to test a concrete setup: copy the build to `builds/<name>.test.xml`, change the `<Gem ...>`
lines of that skill (copy an existing `<Gem>` line and change `nameSpec`, `gemId`, `skillId`,
`variantId` to the new gem's values from `pob/src/Data/Gems.lua`), and compare both with
`pob_calc.lua`.
