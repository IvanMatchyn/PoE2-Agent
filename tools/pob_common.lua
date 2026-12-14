-- Shared helpers for the headless PoB (PoE2) tools. Load with:
--   local C = dofile("../../tools/pob_common.lua")   (cwd must be pob/src)
-- Works for any build: nothing here knows about a specific character, class or skill.

package.path = "../runtime/lua/?.lua;../runtime/lua/?/init.lua;" .. package.path
package.cpath = "../runtime/?.dll;" .. package.cpath

local C = { }

-- Gear slots a character equips (flasks, charms and jewels are handled separately).
C.GEAR_SLOTS = { "Weapon 1", "Weapon 2", "Helmet", "Body Armour", "Gloves", "Boots",
	"Amulet", "Ring 1", "Ring 2", "Ring 3", "Belt" }

-- How much damage vs. defence counts. Ratios against the current build, like PoB's own trade weights.
C.FOCUS = {
	balanced = { dps = 1, ehp = 0.5 },
	damage = { dps = 1, ehp = 0.1 },
	defence = { dps = 0.1, ehp = 1 },
}

function C.parseArgs(args, defaults)
	local opts = { }
	for k, v in pairs(defaults or { }) do opts[k] = v end
	local positional = { }
	for _, a in ipairs(args) do
		local k, v = a:match("^([%w_]+)=(.*)$")
		if k then opts[k] = tonumber(v) or v else positional[#positional + 1] = a end
	end
	return opts, positional
end

function C.readFile(path)
	local f = io.open(path, "rb")
	if not f then return nil end
	local s = f:read("*a")
	f:close()
	return s
end

function C.writeFile(path, text)
	local f = assert(io.open(path, "wb"), "cannot write " .. path)
	f:write(text)
	f:close()
end

-- Start headless PoB and load a build XML. Sets globals `build` etc.
function C.loadBuild(xmlPath)
	dofile("HeadlessWrapper.lua")
	loadBuildFromXML(assert(C.readFile(xmlPath), "cannot open " .. xmlPath), xmlPath)
	C.mainSkill = build.calcsTab.mainEnv.player.mainSkill
	C.calcFunc, C.calcBase = build.calcsTab:GetMiscCalculator()
	C.base = C.calc(nil)
	return build
end

function C.calc(override)
	-- (override, useFullDPS, fastCalcOptions, skipEHP)
	return C.calcFunc(override, false, nil, false)
end

local function actorDps(out, showAverage)
	if not out then return 0 end
	local hitPlusDot = (out.TotalDPS or 0) + (out.TotalDotDPS or 0)
	if showAverage then return hitPlusDot end
	return math.max(out.CombinedDPS or 0, hitPlusDot)
end

-- Main skill hit DPS + DoT DPS + minion DPS. (PoB's CombinedDPS is only the average hit for some skills.)
function C.dps(out)
	return actorDps(out, C.mainSkill.skillData.showAverage) + actorDps(out.Minion, false)
end

function C.ehp(out)
	return out.TotalEHP or 0
end

-- One number for "how good is this output" relative to the loaded build (1.0 per stat = unchanged).
function C.score(out, focus)
	local w = C.FOCUS[focus] or C.FOCUS.balanced
	local bd, be = C.dps(C.base), C.ehp(C.base)
	local s = 0
	if bd > 0 then s = s + w.dps * C.dps(out) / bd end
	if be > 0 then s = s + w.ehp * C.ehp(out) / be end
	return s * 1000
end

function C.delta(out)
	local b = C.base
	return {
		dps = C.dps(out) - C.dps(b),
		dpsPct = C.dps(b) > 0 and (C.dps(out) - C.dps(b)) / C.dps(b) * 100 or 0,
		ehp = C.ehp(out) - C.ehp(b),
		life = (out.Life or 0) - (b.Life or 0),
		es = (out.EnergyShield or 0) - (b.EnergyShield or 0),
		eva = (out.Evasion or 0) - (b.Evasion or 0),
		arm = (out.Armour or 0) - (b.Armour or 0),
		fire = (out.FireResist or 0) - (b.FireResist or 0),
		cold = (out.ColdResist or 0) - (b.ColdResist or 0),
		light = (out.LightningResist or 0) - (b.LightningResist or 0),
		chaos = (out.ChaosResist or 0) - (b.ChaosResist or 0),
		str = (out.Str or 0) - (b.Str or 0),
		dex = (out.Dex or 0) - (b.Dex or 0),
		int = (out.Int or 0) - (b.Int or 0),
	}
end

function C.deltaText(d)
	local parts = { string.format("DPS %+.1f%% (%+.0f)", d.dpsPct, d.dps) }
	local function add(label, v)
		if math.abs(v) >= 0.5 then parts[#parts + 1] = string.format("%s %+.0f", label, v) end
	end
	add("EHP", d.ehp); add("Life", d.life); add("ES", d.es); add("Eva", d.eva); add("Arm", d.arm)
	add("FireRes", d.fire); add("ColdRes", d.cold); add("LightRes", d.light); add("ChaosRes", d.chaos)
	add("Str", d.str); add("Dex", d.dex); add("Int", d.int)
	return table.concat(parts, ", ")
end

function C.summary()
	local b = C.base
	return string.format("Main skill: %s | DPS %.1f | EHP %.0f | Life %.0f | ES %.0f | Res F/C/L/Ch %d/%d/%d/%d | Str/Dex/Int %d/%d/%d | Level %s",
		C.mainSkill.activeEffect.grantedEffect.name, C.dps(b), C.ehp(b), b.Life or 0, b.EnergyShield or 0,
		b.FireResist or 0, b.ColdResist or 0, b.LightningResist or 0, b.ChaosResist or 0,
		b.Str or 0, b.Dex or 0, b.Int or 0, tostring(build.characterLevel))
end

function C.slotItem(slotName)
	local slot = build.itemsTab.slots[slotName]
	if not slot or not slot.selItemId or slot.selItemId == 0 then return slot, nil end
	return slot, build.itemsTab.items[slot.selItemId]
end

-- Rare item of the same base with no mods: the baseline for "what do this item's mods give".
function C.blankItem(item)
	local base = item and item.baseName or "Diamond"
	return new("Item"):Item("Rarity: RARE\nStat Tester\n" .. base)
end

function C.modLines(item)
	local lines = { }
	for _, group in ipairs({ "enchantModLines", "runeModLines", "implicitModLines", "explicitModLines" }) do
		for _, m in ipairs(item[group] or { }) do
			lines[#lines + 1] = m.line
		end
	end
	return lines
end

-- Mod weights for a slot, PoB's way: put each mod the trade site knows for this item category on a
-- blank item at a mid-roll value and measure the score gain per point of the mod.
-- Returns list sorted by gain: { tradeId, text, line, value, gain, weight }.
function C.modWeights(slotName, item, focus, opts)
	opts = opts or { }
	local tradeHelpers = LoadModule("Classes/TradeHelpers")
	local categoryQuery, category = tradeHelpers.getTradeCategory(slotName, item)
	if not category then return nil, "slot not supported: " .. slotName end
	local modData = LoadModule("Data/QueryMods.lua")
	local testItem = C.blankItem(item)
	local blankScore = C.score(C.calc({ repSlotName = slotName, repItem = testItem }), focus)
	local quality = opts.quality or 0.5
	local seen, out = { }, { }
	local groups = { "Explicit", "Implicit" }
	if opts.corrupted then groups[#groups + 1] = "Corrupted" end
	for _, groupName in ipairs(groups) do
		for _, entry in pairs(modData[groupName] or { }) do
			local range = entry[category]
			if range and not seen[entry.tradeMod.id] then
				seen[entry.tradeMod.id] = true
				local value = math.ceil((range.max - range.min) * quality + range.min)
				local line
				local sc = entry.specialCaseData or { }
				if (value == 1 or value == -1) and sc.overrideModLineSingular then line = sc.overrideModLineSingular
				elseif value ~= 1 and value ~= -1 and sc.overrideModLinePlural then line = sc.overrideModLinePlural
				elseif sc.overrideModLine then line = sc.overrideModLine
				else line = entry.tradeMod.text end
				local v = value
				if entry.invertOnNegative and v < 0 then
					line = tradeHelpers.swapInverse(line)
					v = -v
				end
				if line:find("+#") and v >= 0 then
					line = line:gsub("#", v)
				elseif entry.usePositiveSign and v >= 0 then
					line = line:gsub("#", "+" .. tostring(v))
				else
					line = line:gsub("+?#", v)
				end
				line = line:gsub("%(Local%)", "")
				testItem.explicitModLines = { { line = line, custom = true } }
				testItem:BuildAndParseRaw()
				local gain = C.score(C.calc({ repSlotName = slotName, repItem = testItem }), focus) - blankScore
				if gain > 0.01 and value ~= 0 then
					out[#out + 1] = { tradeId = entry.tradeMod.id, text = entry.tradeMod.text, line = line,
						value = value, gain = gain, weight = gain / value }
				end
			end
		end
	end
	table.sort(out, function(a, b) return a.gain > b.gain end)
	return out, categoryQuery, category, blankScore
end

-- JSON
function C.json() return require("dkjson") end

return C
