-- Headless PoB (PoE2): score every passive tree node of a build.
-- Usage (run from pob/src):
--   ../runtime/luajit.exe ../../tools/pob_tree.lua <build.xml> [depth=6] [top=15] [metric=main|full] [csv=<file>]
--
-- Works for any build. For each ALLOCATED node: what is lost if it (and the nodes that only it
-- connects) is removed. For each UNALLOCATED node within <depth> points: what is gained by
-- allocating the whole path to it.
-- Damage metric:
--   main (default) = the build's main skill: hit DPS + DoT DPS (poison/ignite/bleed) + minion DPS.
--                    (PoB's own "Combined DPS" is only the average hit for some skills.)
--   full           = PoB's Full DPS: every skill ticked "Include in Full DPS" in the build.
-- Defence metric = Effective Hit Pool (TotalEHP); life, ES, evasion, armour and resists are listed too.

package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
package.cpath = "../runtime/?.dll;" .. package.cpath

local args = { ... }
local xmlPath = args[1]
if not xmlPath then
	io.stderr:write("usage: luajit pob_tree.lua <build.xml> [depth=6] [top=15] [csv=<file>]\n")
	os.exit(1)
end
local opts = { depth = 6, top = 15, metric = "main" }
for i = 2, #args do
	local k, v = args[i]:match("^(%w+)=(.+)$")
	if k then opts[k] = tonumber(v) or v end
end

dofile("HeadlessWrapper.lua")

local f = assert(io.open(xmlPath, "rb"), "cannot open " .. xmlPath)
local xmlText = f:read("*a")
f:close()
loadBuildFromXML(xmlText, xmlPath)

local calcsTab = build.calcsTab
local spec = build.spec
local mainSkill = calcsTab.mainEnv.player.mainSkill
local calcFunc, calcBase = calcsTab:GetMiscCalculator()

-- Same number for every skill type: hit DPS + all damage over time (+ minions).
local function actorDps(out, showAverage)
	if not out then return 0 end
	local hitPlusDot = (out.TotalDPS or 0) + (out.TotalDotDPS or 0)
	if showAverage then
		return hitPlusDot
	end
	return math.max(out.CombinedDPS or 0, hitPlusDot)
end

local useFull = opts.metric == "full"
local function dps(out)
	if useFull then
		return out.FullDPS or 0
	end
	return actorDps(out, mainSkill.skillData.showAverage) + actorDps(out.Minion, false)
end

local function calc(override)
	-- (override, useFullDPS, fastCalcOptions, skipEHP)
	return calcFunc(override, useFull, nil, false)
end

local base = calc(nil)
if useFull and (base.FullDPS or 0) <= 0 then
	print("NOTE: no skill is included in Full DPS in this build; falling back to metric=main")
	useFull = false
	base = calc(nil)
end
local baseDPS, baseEHP = dps(base), base.TotalEHP or 0

local function delta(out)
	return {
		dps = dps(out) - baseDPS,
		ehp = (out.TotalEHP or 0) - baseEHP,
		life = (out.Life or 0) - (base.Life or 0),
		es = (out.EnergyShield or 0) - (base.EnergyShield or 0),
		eva = (out.Evasion or 0) - (base.Evasion or 0),
		arm = (out.Armour or 0) - (base.Armour or 0),
		fire = (out.FireResist or 0) - (base.FireResist or 0),
		cold = (out.ColdResist or 0) - (base.ColdResist or 0),
		light = (out.LightningResist or 0) - (base.LightningResist or 0),
		chaos = (out.ChaosResist or 0) - (base.ChaosResist or 0),
	}
end

local function isScorable(node)
	return node.modKey and node.modKey ~= ""
		and (node.type == "Normal" or node.type == "Notable" or node.type == "Keystone")
		and not calcsTab.mainEnv.grantedPassives[node.id]
end

local function statText(node)
	local t = { }
	for _, line in ipairs(node.sd or { }) do
		t[#t + 1] = line
	end
	return table.concat(t, "; ")
end

local allocated, candidates = { }, { }
local started = os.clock()

for id, node in pairs(spec.nodes) do
	if isScorable(node) then
		if node.alloc then
			-- Removing a node also removes every node that is only connected through it.
			local remove = { }
			local points = 0
			for _, dep in ipairs(node.depends or { node }) do
				remove[dep] = true
				points = points + 1
			end
			local d = delta(calc({ removeNodes = remove }))
			allocated[#allocated + 1] = { node = node, points = math.max(points, 1), d = d }
		elseif node.path and node.pathDist and node.pathDist <= opts.depth
			and not (node.ascendancyName and node.ascendancyName ~= spec.curAscendClassName) then
			local add = { }
			for _, p in ipairs(node.path) do
				add[p] = true
			end
			local d = delta(calc({ addNodes = add }))
			candidates[#candidates + 1] = { node = node, points = node.pathDist, d = d }
		end
	end
end

local function pct(v)
	if baseDPS <= 0 then return 0 end
	return v / baseDPS * 100
end

local function defText(d)
	local parts = { }
	local function add(label, v, fmt)
		if math.abs(v) >= 0.5 then parts[#parts + 1] = string.format(fmt, label, v) end
	end
	add("EHP", d.ehp, "%s %+.0f")
	add("Life", d.life, "%s %+.0f")
	add("ES", d.es, "%s %+.0f")
	add("Eva", d.eva, "%s %+.0f")
	add("Arm", d.arm, "%s %+.0f")
	add("FireRes", d.fire, "%s %+.0f")
	add("ColdRes", d.cold, "%s %+.0f")
	add("LightRes", d.light, "%s %+.0f")
	add("ChaosRes", d.chaos, "%s %+.0f")
	return table.concat(parts, ", ")
end

-- Notables/keystones picked up on the way (their value is part of the path's score).
local function viaText(e)
	local list = e.node.alloc and e.node.depends or e.node.path
	local names = { }
	for _, p in ipairs(list or { }) do
		if p ~= e.node and (p.type == "Notable" or p.type == "Keystone") then
			names[#names + 1] = p.dn
		end
	end
	if #names == 0 then return "" end
	return "\n      via/includes: " .. table.concat(names, ", ")
end

local function line(e, sign)
	local n = e.node
	return string.format("%-34s %-8s pts %-2d  DPS %+7.2f%% (%+.0f)  %5.2f%%/pt  %s\n      %s%s",
		(n.dn or "?"):sub(1, 34), n.type, e.points, sign * pct(e.d.dps), sign * e.d.dps,
		sign * pct(e.d.dps) / e.points, defText(e.d), statText(n), viaText(e))
end

print(string.format("== %s", xmlPath))
print(string.format("Main skill: %s | DPS (%s) %.1f | EHP %.0f | Life %.0f | ES %.0f | Res F/C/L/Ch %d/%d/%d/%d",
	mainSkill.activeEffect.grantedEffect.name, useFull and "Full DPS" or "main skill hit+DoT+minion", baseDPS, baseEHP, base.Life or 0, base.EnergyShield or 0,
	base.FireResist or 0, base.ColdResist or 0, base.LightningResist or 0, base.ChaosResist or 0))
print(string.format("Allocated nodes scored: %d | Unallocated within %d points: %d | %.0f s",
	#allocated, opts.depth, #candidates, os.clock() - started))

-- Allocated: losing value is negative delta, so flip sign: "value" = what the node gives now.
for _, e in ipairs(allocated) do e.value = -e.d.dps; e.perPoint = -e.d.dps / e.points end
for _, e in ipairs(candidates) do e.value = e.d.dps; e.perPoint = e.d.dps / e.points end

local function top(list, cmp, n)
	table.sort(list, cmp)
	local out = { }
	for i = 1, math.min(n, #list) do out[i] = list[i] end
	return out
end

print("\n--- BEST UNALLOCATED by DPS per point (path included) ---")
for _, e in ipairs(top(candidates, function(a, b) return a.perPoint > b.perPoint end, opts.top)) do
	print(line(e, 1))
end

print("\n--- BEST UNALLOCATED by total DPS (any path length) ---")
for _, e in ipairs(top(candidates, function(a, b) return a.value > b.value end, opts.top)) do
	print(line(e, 1))
end

print("\n--- BEST UNALLOCATED by EHP per point ---")
for _, e in ipairs(top(candidates, function(a, b) return a.d.ehp / a.points > b.d.ehp / b.points end, opts.top)) do
	print(line(e, 1))
end

-- For allocated nodes, show what is LOST on removal (negative = loss) so the sign is natural.
print("\n--- WEAKEST ALLOCATED (respec candidates): DPS lost if removed, per point ---")
for _, e in ipairs(top(allocated, function(a, b)
	if a.perPoint ~= b.perPoint then return a.perPoint < b.perPoint end
	return a.d.ehp > b.d.ehp
end, opts.top)) do
	print(line(e, 1))
end

print("\n--- STRONGEST ALLOCATED (keep) ---")
for _, e in ipairs(top(allocated, function(a, b) return a.perPoint > b.perPoint end, math.min(opts.top, 10))) do
	print(line(e, 1))
end

if opts.csv then
	local out = assert(io.open(opts.csv, "w"))
	out:write("state,name,type,id,points,dps_delta,dps_pct,dps_pct_per_point,ehp,life,es,evasion,armour,fire,cold,lightning,chaos,stats\n")
	local function row(state, e)
		local n, d = e.node, e.d
		out:write(string.format("%s,\"%s\",%s,%s,%d,%.2f,%.3f,%.3f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,%.0f,\"%s\"\n",
			state, (n.dn or ""):gsub('"', "'"), n.type, tostring(n.id), e.points, d.dps, pct(d.dps), pct(d.dps) / e.points,
			d.ehp, d.life, d.es, d.eva, d.arm, d.fire, d.cold, d.light, d.chaos, statText(n):gsub('"', "'")))
	end
	for _, e in ipairs(allocated) do row("allocated", e) end
	for _, e in ipairs(candidates) do row("unallocated", e) end
	out:close()
	print("\nFull table: " .. opts.csv)
	-- (the folder must exist; the skill creates builds/_reports)
end
