-- Headless PoB (PoE2): turn character JSON from the official API into a build XML.
-- Usage (run from pob/src):
--   ../runtime/luajit.exe ../../tools/pob_import.lua <character.json> <out.xml>
-- <character.json> is the API response PoB saves as poe_api_response.json
-- ({"character": {...}}) or the bare character object.
-- If <out.xml> already exists, the import is applied on top of it, like re-importing in
-- the PoB window: config options, main skill choice and skill-group settings are kept.

package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
package.cpath = "../runtime/?.dll;" .. package.cpath

local jsonPath, outPath = ...
if not jsonPath or not outPath then
	io.stderr:write("usage: luajit pob_import.lua <character.json> <out.xml>\n")
	os.exit(1)
end

dofile("HeadlessWrapper.lua")
local dkjson = require("dkjson")

local function readFile(path)
	local f = io.open(path, "rb")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

local body = assert(readFile(jsonPath), "cannot open " .. jsonPath)
local data, _, err = dkjson.decode(body)
assert(data, "bad JSON: " .. tostring(err))
local char = data.character or data
assert(char.passives and char.equipment,
	"no character data in " .. jsonPath .. " (it may hold the character list: import the character in PoB first)")

local oldXml = readFile(outPath)
if oldXml then
	loadBuildFromXML(oldXml, outPath)
	print("Updating existing build (config kept): " .. outPath)
else
	newBuild()
	print("Creating new build: " .. outPath)
end

local importTab = build.importTab
importTab.controls.charImportTreeClearJewels.state = true
importTab.controls.charImportItemsClearItems.state = true
importTab.controls.charImportItemsClearSkills.state = true

-- Same order as the PoB window's "import passive tree" then "import items and skills".
importTab:ImportPassiveTreeAndJewels(char)
build.calcsTab:BuildOutput()
importTab:ImportItemsAndSkills(char)
runCallback("OnFrame")

local xmlText = assert(build:SaveDB(outPath), "could not compose build XML")
local f = assert(io.open(outPath, "wb"), "cannot write " .. outPath)
f:write(xmlText)
f:close()

local out = build.calcsTab.mainOutput
local skill = build.calcsTab.mainEnv.player.mainSkill
print(string.format("Character: %s, level %s %s (%s)", tostring(char.name), tostring(char.level),
	tostring(char.class), tostring(char.league)))
print(string.format("Main skill: %s | FullDPS %.1f | CombinedDPS %.1f | Life %d | ES %d | EHP %.0f",
	skill and skill.activeEffect.grantedEffect.name or "?", out.FullDPS or 0, out.CombinedDPS or 0,
	out.Life or 0, out.EnergyShield or 0, out.TotalEHP or 0))
print("Saved " .. outPath)
