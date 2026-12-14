-- Headless PoB (PoE2) damage/defence calculator.
-- Usage (run from pob/src):  luajit ../../tools/pob_calc.lua <build.xml> [more.xml ...]
-- Prints the main stats of each build so they can be compared.

package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
package.cpath = "../runtime/?.dll;" .. package.cpath

local files = { ... }
if #files == 0 then
	io.stderr:write("usage: luajit pob_calc.lua <build.xml> [more.xml ...]\n")
	os.exit(1)
end

dofile("HeadlessWrapper.lua")

-- Note: for skills where PoB shows average damage (skillData.showAverage, some attacks and triggers),
-- CombinedDPS is the average hit, NOT DPS; compare TotalDPS + TotalDotDPS instead.
local STATS = {
	"FullDPS", "CombinedDPS", "CombinedAvg", "TotalDPS", "AverageDamage", "AverageHit", "Speed",
	"TotalDot", "TotalDotDPS", "PoisonDPS", "PoisonDamage", "IgniteDPS", "BleedDPS",
	"CritChance", "CritMultiplier", "HitChance",
	"WithIgniteDPS", "WithPoisonDPS", "WithBleedDPS",
	"Life", "EnergyShield", "Mana", "Spirit", "Armour", "Evasion",
	"TotalEHP", "FireResist", "ColdResist", "LightningResist", "ChaosResist",
}

local function readFile(path)
	local f = assert(io.open(path, "rb"), "cannot open " .. path)
	local s = f:read("*a")
	f:close()
	return s
end

for _, path in ipairs(files) do
	loadBuildFromXML(readFile(path), path)
	local out = build.calcsTab.mainOutput
	local env = build.calcsTab.mainEnv
	local skill = env and env.player and env.player.mainSkill
	print("== " .. path)
	print(string.format("%-16s %s", "MainSkill", skill and skill.activeEffect.grantedEffect.name or "?"))
	if skill and skill.skillData.showAverage then
		print(string.format("%-16s %s", "Mode", "average-hit (CombinedDPS = avg hit; real DPS = TotalDPS + TotalDotDPS)"))
	end
	print(string.format("%-16s %.2f", "Hit+DoT DPS", (out.TotalDPS or 0) + (out.TotalDotDPS or 0)))
	for _, k in ipairs(STATS) do
		local v = out[k]
		if type(v) == "number" and v ~= 0 then
			print(string.format("%-16s %.2f", k, v))
		end
	end
end
