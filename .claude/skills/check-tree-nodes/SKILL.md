---
name: check-tree-nodes
description: Score every passive tree node of a PoE2 build with headless Path of Building — what each allocated node is worth, which unallocated nodes (path included) add the most damage or defence — and recommend what to take next and what to respec. Use when the user asks which nodes to take, what to respec, or how to improve their passive tree.
argument-hint: "[build name or path to .xml] [defence|damage] [depth=N] [full]"
---

# Check tree nodes

Works for any build in `builds/` (see `/update-build` for how builds get there).
Paths are relative to the project root (the folder with CLAUDE.md).

Arguments: `$ARGUMENTS`

## 1. Pick the build

- A name → `builds/<name>.xml`; a path → that file.
- Nothing given → the only `builds/*.xml` that isn't `*.prev.xml`; if there are several, the most
  recently changed one. Say which build was used.
- If `builds/` is empty, tell the user to run `/update-build` first and stop.
- If the build is older than the user's last change in game, suggest `/update-build` first.

## 2. Check the build is set up right

Run `..\runtime\luajit.exe ..\..\tools\pob_calc.lua ..\..\builds\<name>.xml` from `pob\src`.
- Main skill must be the skill the user actually uses (PoB's import guesses). If unsure, ask.
- Mention the config (enemy type, charges, buffs) when it's still at PoB defaults: conditional nodes
  ("if you've crit recently", "against rare/unique enemies") are valued by those settings.

## 3. Score the nodes

From `pob\src`:

`..\runtime\luajit.exe ..\..\tools\pob_tree.lua ..\..\builds\<name>.xml depth=6 top=15 csv=..\..\builds\_reports\<name>-tree.csv`

Options: `depth=N` (how many points away to look; 6 is a good default, 8–10 for a long-term plan),
`top=N`, `metric=full` (use PoB's Full DPS: all skills ticked "Include in Full DPS", for builds
that use several damage skills). It takes a few seconds.

Output sections:
- **BEST UNALLOCATED by DPS per point** — the path cost is included (`pts`): the score is for
  allocating every node on the way. `via/includes` lists notables picked up on the way, which
  can be the real reason a path scores high.
- **BEST UNALLOCATED by total DPS** — bigger goals, regardless of path length.
- **BEST UNALLOCATED by EHP per point** — defence.
- **WEAKEST ALLOCATED** — respec candidates: little DPS/EHP lost if removed (with every node
  that only it connects; `pts` = points refunded).
- **STRONGEST ALLOCATED** — what the build relies on.

The CSV has every node for deeper questions (filter it instead of rerunning).

## 4. Judge the results (don't just copy the list)

PoB only values what it models. Before recommending, check each pick:
- **Utility PoB can't score**: immunities (e.g. "Immune to Poison"), movement speed, recovery on kill,
  stun/ailment avoidance, flask/charm effects, leech, skill-granting nodes. A 0% node is not useless.
- **Mechanics PoB doesn't calculate at all**: PoB-PoE2 sets Impale, Scorch, Brittle and Sapped chance
  to 0 (`Modules/CalcOffence.lua`, "Legacy PoE1 ailments"; check it's still there after updates). Nodes
  and supports for them always score 0% ("Impale Magnitude", "Maximum Impales", the Impale support).
  If the build applies that mechanic (look at its support gems, e.g. Impale on any skill, and ask),
  never call these nodes respec candidates: say PoB can't value them and the user's own testing decides.
- **Secondary skills**: only the main skill is scored (or Full DPS with `metric=full`). Nodes for another
  skill the user uses (another attack, a skill that applies a debuff for the main one) score 0 here.
  Check the build's other skill groups before calling a node useless.
- **Attribute nodes**: they may be needed for gem or gear requirements. Before suggesting removal,
  check the build's requirements (Str/Dex/Int in `pob_calc` output vs. gems and items).
- **Conditional nodes**: value depends on config (boss/rare, recently crit, etc.). Say so.
- **Path nodes**: a node that scores 0 alone may be the only link to valuable nodes (that's why
  removal counts all its dependents).
- **Trade-offs**: show the defence lost by damage picks (e.g. "reduced Evasion") and vice versa.
- **Weak defence first**: if resistances are uncapped or EHP is low for the level, put defensive picks
  ahead of damage, unless the user asked for damage only.
- Ascendancy nodes are not scored (they're picked from trials, not points).

## 5. Report

Short and practical:
1. Build used, main skill, current DPS and EHP (one line).
2. **Next points**: the 3–5 best picks per point, with the path (`via`), DPS % and defence change.
3. **Bigger goals**: 1–3 strong targets farther away.
4. **Defence picks**, if defence is weak.
5. **Respec candidates**: allocated nodes worth little, minus the ones that are utility or needed for
   requirements, and what to put the points into instead (compare per-point values).
6. Caveats: config assumptions and anything PoB can't value.

## 6. Offer a picture of the updated tree (always ask, at the end)

After the report, ask with `AskUserQuestion` whether to make a picture of the recommended tree: **Yes**
(an SVG with new nodes in green circles, removed nodes in red circles) or **No**. The user wants only the
SVG: don't make a PNG or PoB code unless they ask for one in that conversation.

If they say yes, decide the plan first: the "Next points" picks (and "Bigger goals" if the user wants a
long-term plan) to **add**, and the respec candidates you recommended to **remove**. Use node ids
from the CSV (`id` column) or exact node names; ids are safer (names can repeat). Give only the target
nodes: the tool adds the shortest path to each one itself, and removing a node also removes the nodes
that are only connected through it. Ascendancy nodes of the build's ascendancy can be added too.

From the project root (PowerShell):

`.\tools\tree-plan.ps1 -Build builds\<name>.xml -Add "<id>,<id>" -Remove "<id>" [-Attr str|dex|int]`

- `-Attr`: what new "+5 to any attribute" nodes are set to; choose what the build needs (gem/gear
  requirements), default str.
- Only if asked: `-Png` (also a PNG) and `-PobCode` (also `.xml` + `.code.txt`, a PoB code with two trees,
  "Current" and "Planned": import it, then in the Tree tab tick **Compare** and pick "Current").
- Writes `classTreeUpdates\<name>-<date-time>.svg` and prints the
  nodes added/removed (paths included), the DPS/EHP change and warnings (node not found, not
  reachable, already allocated). Fix warnings and rerun before reporting.

Tell the user (don't open the picture yourself unless asked; it costs tokens and they can view it):
- The SVG path (opens in any browser). Ascendancy changes are listed in the picture's header (they're
  not on the main tree).
- The full DPS/EHP change of the whole plan and the total point cost.

To test other respecs by hand: copy the build to `builds/<name>.test.xml`, change the
`<Spec nodes="...">` list, and compare both with `pob_calc.lua`.
