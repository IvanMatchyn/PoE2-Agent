-- Headless PoB (PoE2): check the support gems of each skill and what would improve them.
-- Usage (run from pob/src):
--   ../runtime/luajit.exe ../../tools/pob_gems.lua <build.xml> [group=all|main|<n>] [top=5]
--       [focus=balanced|damage|defence] [csv=<file>]
--
-- For each skill group (socket group with an active skill gem):
--   * scored by: the group's own damage if it deals damage, else the main skill's damage + EHP
--     (marks, buffs, auras, movement skills support the main skill or are utility);
--   * what each socketed support gives now (the support switched off);
--   * the skill gem at higher level / 20% quality;
--   * every compatible support gem not in the group: added in a free socket, and replacing the weakest
--     support; supports of a family already socketed are tested as a tier change of that support.
-- Score: 10 points = +1% of the build's weighted damage/EHP (see pob_common.lua FOCUS).
-- PoB can't value what it doesn't model (utility, ailments it ignores such as Impale): 0 is not useless.
-- Works for any build: nothing here knows about a specific character, class or skill.

local C = dofile("../../tools/pob_common.lua")
local opts, pos = C.parseArgs({ ... }, { group = "all", top = 5, focus = "balanced" })
local xmlPath = pos[1]
if not xmlPath then
	io.stderr:write("usage: luajit pob_gems.lua <build.xml> [group=all|main|<n>] [top=5] [focus=balanced|damage|defence] [csv=<file>]\n")
	os.exit(1)
end

C.loadBuild(xmlPath)
local st = build.skillsTab
local mainGroupIndex = build.mainSocketGroup
local charLevel = build.characterLevel or 1

local function activeGem(group)
	for _, gem in ipairs(group.gemList) do
		if gem.gemData and not gem.gemData.grantedEffect.support then return gem end
	end
end

local function supports(group)
	local list = { }
	for _, gem in ipairs(group.gemList) do
		if gem.gemData and gem.gemData.grantedEffect.support then list[#list + 1] = gem end
	end
	return list
end

-- Make a group the main skill and reset the calculator to it.
local function setMain(index)
	build.mainSocketGroup = index
	build.buildFlag = true
	runCallback("OnFrame")
	C.mainSkill = build.calcsTab.mainEnv.player.mainSkill
	C.calcFunc, C.calcBase = build.calcsTab:GetMiscCalculator()
	C.base = C.calc(nil)
end

local function newGem(gemData)
	return {
		level = gemData.naturalMaxLevel or 1, quality = 0, count = 1, enabled = true,
		enableGlobal1 = true, enableGlobal2 = true, gemId = gemData.id, nameSpec = gemData.name,
		skillId = gemData.grantedEffectId, gemData = gemData,
	}
end

local function reqWarning(out)
	local w = { }
	for _, a in ipairs({ "Str", "Dex", "Int" }) do
		if (out["Req" .. a] or 0) > (out[a] or 0) then
			w[#w + 1] = string.format("needs %d %s (have %d)", out["Req" .. a], a, out[a] or 0)
		end
	end
	return table.concat(w, ", ")
end

local function costText(out, base)
	local parts = { }
	local mc, bmc = out.ManaCost or 0, base.ManaCost or 0
	if math.abs(mc - bmc) >= 0.5 then parts[#parts + 1] = string.format("mana cost %+.0f", mc - bmc) end
	local sp, bsp = out.SpiritUnreserved or 0, base.SpiritUnreserved or 0
	if math.abs(sp - bsp) >= 0.5 then parts[#parts + 1] = string.format("spirit left %+.0f", sp - bsp) end
	return table.concat(parts, ", ")
end

-- Set per group: a secondary damage skill is scored against the main skill's DPS (same scale for all).
local secondary = nil -- { ownDps = n }
local groupMax = 0 -- largest |score| printed for the current group
local mainDps = 0

local function deltaText(out)
	local d = C.delta(out)
	if secondary then
		local txt = string.format("DPS %+.0f (= %+.1f%% of main skill DPS)", d.dps, mainDps > 0 and d.dps / mainDps * 100 or 0)
		local t = C.deltaText(d):gsub("^DPS [^,]+", function() return txt end)
		return t
	end
	return C.deltaText(d)
end

local function line(label, out, score, isValue)
	if math.abs(score) > groupMax then groupMax = math.abs(score) end
	local d = C.delta(out)
	local extra = { }
	local cost = costText(out, C.base)
	if cost ~= "" then extra[#extra + 1] = cost end
	local req = reqWarning(out)
	if req ~= "" and reqWarning(C.base) == "" then extra[#extra + 1] = "WARNING " .. req end
	return string.format("  %-44s %s %+7.1f | %s%s", label, isValue and "value" or "score", score, deltaText(out),
		#extra > 0 and (" | " .. table.concat(extra, " | ")) or "")
end

local function gemLabel(gemData)
	local ge = gemData.grantedEffect
	local tags = { }
	if gemData.Tier and gemData.Tier > 0 then tags[#tags + 1] = "tier " .. gemData.Tier end
	if ge.isLineage then tags[#tags + 1] = "lineage" end
	return gemData.name .. (#tags > 0 and (" (" .. table.concat(tags, ", ") .. ")") or "")
end

local csvRows = { }

-- Effect text of every gem the report suggests, printed once per group (from PoB's gem data).
local notes, noted = { }, { }
local function noteGem(gemData)
	local desc = gemData.grantedEffect.description
	if desc and not noted[gemData.name] then
		noted[gemData.name] = true
		notes[#notes + 1] = string.format("    %s: %s", gemData.name, desc:gsub("%s+", " "))
	end
end

local function analyseGroup(index)
	local buf = { }
	local function emit(s) buf[#buf + 1] = s end
	groupMax = 0
	local group = st.socketGroupList[index]
	local active = activeGem(group)
	if not active then return end
	local supportList = supports(group)

	-- Damage skill or utility? Use the group's own damage when it has any.
	setMain(index)
	local ownDps = C.dps(C.base)
	local mode = "own damage"
	if ownDps <= 0 or not C.mainSkill or C.mainSkill.activeEffect.grantedEffect ~= active.gemData.grantedEffect then
		setMain(mainGroupIndex)
		mode = "main skill damage + EHP (utility/buff skill)"
	end
	secondary = (mode == "own damage" and index ~= mainGroupIndex) and { ownDps = ownDps } or nil
	if secondary then mode = "own damage, as % of the main skill's DPS" end
	local baseScore = C.score(C.base, opts.focus)
	local w = C.FOCUS[opts.focus] or C.FOCUS.balanced
	local baseEhp = C.ehp(C.base)
	local function score(out)
		if secondary then
			return (w.dps * (mainDps > 0 and (C.dps(out) - ownDps) / mainDps or 0)
				+ w.ehp * (baseEhp > 0 and (C.ehp(out) - baseEhp) / baseEhp or 0)) * 1000
		end
		return C.score(out, opts.focus) - baseScore
	end

	emit(string.format("\n== Group %d: %s L%d Q%d%s | scored by %s%s", index, active.nameSpec, active.level or 0,
		active.quality or 0, active.enabled and "" or " (DISABLED)", mode,
		mode:match("^own") and string.format(" (DPS %.1f)", ownDps) or ""))
	local names = { }
	for _, g in ipairs(supportList) do names[#names + 1] = gemLabel(g.gemData) .. (g.enabled and "" or " OFF") end
	emit("  supports: " .. (#names > 0 and table.concat(names, ", ") or "none"))

	-- 1. What each support gives now.
	emit("  -- current supports (value = what it gives now: loss if removed)")
	local weakest, weakestScore
	for _, gem in ipairs(supportList) do
		if gem.enabled then
			gem.enabled = false
			local out = C.calc(nil)
			gem.enabled = true
			local s = -score(out)
			emit(line(gem.nameSpec, out, s, true))
			csvRows[#csvRows + 1] = { index, active.nameSpec, "current", gem.nameSpec, s, C.delta(out), (out.ManaCost or 0) - (C.base.ManaCost or 0) }
			if not weakestScore or s < weakestScore then weakest, weakestScore = gem, s end
		end
	end

	-- 2. Skill gem level / quality.
	emit("  -- skill gem upgrades")
	local levels = active.gemData.grantedEffect.levels or { }
	local maxLevel = active.level or 1
	for l = (active.level or 1) + 1, math.min(#levels, 20) do
		if (levels[l].levelRequirement or 0) <= charLevel then maxLevel = l end
	end
	local tests = { }
	if (active.level or 1) + 1 <= #levels then tests[#tests + 1] = { level = active.level + 1 } end
	if maxLevel > (active.level or 1) + 1 then tests[#tests + 1] = { level = maxLevel } end
	if (active.quality or 0) < 20 then tests[#tests + 1] = { quality = 20 } end
	local oldLevel, oldQuality = active.level, active.quality
	for _, t in ipairs(tests) do
		active.level = t.level or oldLevel
		active.quality = t.quality or oldQuality
		local out = C.calc(nil)
		active.level, active.quality = oldLevel, oldQuality
		local label = t.level and string.format("level %d -> %d%s", oldLevel, t.level,
			(levels[t.level] and (levels[t.level].levelRequirement or 0) > charLevel) and string.format(" (needs char lvl %d)", levels[t.level].levelRequirement) or "")
			or string.format("quality %d -> 20", oldQuality or 0)
		emit(line(label, out, score(out)))
	end
	if #tests == 0 then emit("  (max level and quality)") end

	-- 3. Compatible supports not in the group.
	local families = { }
	for _, gem in ipairs(supportList) do
		if gem.gemData.gemFamily then families[gem.gemData.gemFamily] = gem end
	end
	local canSupport = { }
	for gemId, gemData in pairs(build.data.gems) do
		local ge = gemData.grantedEffect
		if ge.support and not ge.legacy and not ge.fromItem and not ge.fromTree then
			for _, activeSkill in ipairs(group.displaySkillList or { }) do
				if calcLib.canGrantedEffectSupportActiveSkill(ge, activeSkill) then
					canSupport[#canSupport + 1] = gemData
					break
				end
			end
		end
	end

	local added, replaced, tierChanges = { }, { }, { }
	for _, gemData in ipairs(canSupport) do
		local inGroup = false
		for _, gem in ipairs(supportList) do if gem.gemData == gemData then inGroup = true end end
		local same = gemData.gemFamily and families[gemData.gemFamily]
		if not inGroup then
			if same then
				-- Another tier/variant of a support already socketed: swap it.
				local old = same.gemData
				same.gemData = gemData
				local out = C.calc(nil)
				same.gemData = old
				tierChanges[#tierChanges + 1] = { label = same.nameSpec .. " -> " .. gemLabel(gemData), out = out, s = score(out), gemData = gemData }
			else
				local gem = newGem(gemData)
				table.insert(group.gemList, gem)
				local out = C.calc(nil)
				table.remove(group.gemList)
				added[#added + 1] = { label = "+ " .. gemLabel(gemData), out = out, s = score(out), gemData = gemData }
				if weakest then
					local old, oldLvl = weakest.gemData, weakest.level
					weakest.gemData, weakest.level = gemData, gemData.naturalMaxLevel or 1
					local rout = C.calc(nil)
					weakest.gemData, weakest.level = old, oldLvl
					replaced[#replaced + 1] = { label = weakest.nameSpec .. " -> " .. gemLabel(gemData), out = rout, s = score(rout), gemData = gemData }
				end
			end
		end
	end

	-- One entry per family (its best tier), best first.
	local function bestPerFamily(list)
		local best = { }
		for _, e in ipairs(list) do
			local fam = e.gemData.gemFamily or e.gemData.name
			if not best[fam] or e.s > best[fam].s then best[fam] = e end
		end
		local out = { }
		for _, e in pairs(best) do out[#out + 1] = e end
		table.sort(out, function(a, b) return a.s > b.s end)
		return out
	end
	local function show(title, list)
		list = bestPerFamily(list)
		emit("  -- " .. title)
		local shown = 0
		for _, e in ipairs(list) do
			if shown >= opts.top or e.s <= 0.05 then break end
			emit(line(e.label, e.out, e.s))
			shown = shown + 1
			noteGem(e.gemData)
		end
		if shown == 0 then emit("  (nothing PoB scores higher)") end
		for _, e in ipairs(list) do
			csvRows[#csvRows + 1] = { index, active.nameSpec, title, e.label, e.s, C.delta(e.out), (e.out.ManaCost or 0) - (C.base.ManaCost or 0) }
		end
	end
	show("other tier of a socketed support", tierChanges)
	if weakest then show(string.format("replace weakest (%s)", weakest.nameSpec), replaced) end
	show("add in a free socket", added)

	if #notes > 0 then
		emit("  -- what the suggested gems do")
		for _, n in ipairs(notes) do emit(n) end
	end
	notes = { }
	if groupMax < 0.05 then
		-- Nothing PoB can measure: header, gems and one line instead of rows of zeros.
		print(buf[1]); print(buf[2])
		print("  PoB sees no damage/EHP effect from this skill's gems, level or quality (utility; judge by hand)")
	else
		for _, l in ipairs(buf) do print(l) end
	end
	setMain(mainGroupIndex)
	secondary = nil
end

print("== " .. xmlPath)
print(C.summary())
local b = C.base
mainDps = C.dps(b)
print(string.format("Spirit %d, unreserved %d | Mana %d, main skill mana cost %.0f | focus %s",
	b.Spirit or 0, b.SpiritUnreserved or 0, b.Mana or 0, b.ManaCost or 0, opts.focus))
if (b.SpiritUnreserved or 0) < 0 then
	print("WARNING: Spirit is over-reserved in PoB: check the config's quest rewards (Spirit) and which buffs are really on")
end

local indexes = { }
if opts.group == "main" then
	indexes = { mainGroupIndex }
elseif tonumber(opts.group) then
	indexes = { tonumber(opts.group) }
else
	for i, group in ipairs(st.socketGroupList) do
		-- Skip skills granted by items/tree/weapons that carry no supports (nothing to change there).
		if group.enabled ~= false and activeGem(group) and not (group.source and #group.gemList <= 1) then
			indexes[#indexes + 1] = i
		end
	end
	-- Main skill first.
	table.sort(indexes, function(x, y)
		if (x == mainGroupIndex) ~= (y == mainGroupIndex) then return x == mainGroupIndex end
		return x < y
	end)
end
local started = os.clock()
for _, i in ipairs(indexes) do analyseGroup(i) end
print(string.format("\n(%.0f s)", os.clock() - started))

if opts.csv then
	local f = assert(io.open(opts.csv, "w"))
	f:write("group,skill,test,change,score,dps_pct,ehp,mana_cost\n")
	for _, r in ipairs(csvRows) do
		f:write(string.format("%d,\"%s\",\"%s\",\"%s\",%.2f,%.2f,%.0f,%.0f\n", r[1], r[2], r[3], r[4]:gsub('"', "'"),
			r[5], r[6].dpsPct, r[6].ehp, r[7]))
	end
	f:close()
	print("Full table: " .. opts.csv)
end
