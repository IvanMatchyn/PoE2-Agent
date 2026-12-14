-- Headless PoB (PoE2): check every equipped item of a build and estimate where upgrades matter most.
-- Usage (run from pob/src):
--   ../runtime/luajit.exe ../../tools/pob_items.lua <build.xml> [focus=balanced|damage|defence] [mods=6] [top=6]
--
-- Per slot:
--   * what the item's mods give now (item vs. the same base with no mods),
--   * the most valuable mods for this slot (mid-roll value, from the trade site's mod list),
--   * a rough "good rare" estimate: blank base + the best <mods> mods at mid roll, all at once,
--     and the gap between that and the current item = upgrade potential.
-- Works for any build.

local C = dofile("../../tools/pob_common.lua")
local opts, pos = C.parseArgs({ ... }, { focus = "balanced", mods = 6, top = 6 })
local xmlPath = pos[1]
if not xmlPath then
	io.stderr:write("usage: luajit pob_items.lua <build.xml> [focus=balanced|damage|defence] [mods=6] [top=6]\n")
	os.exit(1)
end

C.loadBuild(xmlPath)
local baseScore = C.score(C.base, opts.focus)

print("== " .. xmlPath)
print(C.summary())
print(string.format("Focus: %s (score weights dps %.1f / ehp %.1f)", opts.focus,
	C.FOCUS[opts.focus].dps, C.FOCUS[opts.focus].ehp))

local rows = { }
for _, slotName in ipairs(C.GEAR_SLOTS) do
	local slot, item = C.slotItem(slotName)
	if slot and (item or slotName ~= "Ring 3") then
		local row = { slot = slotName, item = item }
		if not item then
			row.empty = true
		else
			-- Uniques can't be "improved" by mods; still measure what they give.
			local blank = C.blankItem(item)
			local blankOut = C.calc({ repSlotName = slotName, repItem = blank })
			row.itemValue = baseScore - C.score(blankOut, opts.focus)
			row.removeDelta = C.delta(blankOut)
		end
		local weights, err = C.modWeights(slotName, item, opts.focus)
		if weights then
			row.weights = weights
			-- "Good rare" estimate: best N distinct mods at mid roll, applied together.
			local blank = C.blankItem(item)
			-- One mod per kind (an item can't have the same mod twice); hybrid mods count as one kind.
			local lines, kinds = { }, { }
			for _, w in ipairs(weights) do
				if #lines >= opts.mods then break end
				local kind = w.text:gsub("%(.-%)", ""):gsub("[%d#%.%+%-]", ""):gsub("%s+", " ")
				if not kinds[kind] then
					kinds[kind] = true
					lines[#lines + 1] = { line = w.line, custom = true }
				end
			end
			row.goodMods = lines
			blank.explicitModLines = lines
			blank:BuildAndParseRaw()
			local goodOut = C.calc({ repSlotName = slotName, repItem = blank })
			row.goodDelta = C.delta(goodOut)
			row.potential = C.score(goodOut, opts.focus) - baseScore
		else
			row.err = err
		end
		rows[#rows + 1] = row
	end
end

table.sort(rows, function(a, b) return (a.potential or -1e9) > (b.potential or -1e9) end)

print("\nSlots ranked by upgrade potential (score points; 10 = +1% of the build's weighted DPS/EHP):")
for _, r in ipairs(rows) do
	print(string.format("\n### %s — %s", r.slot,
		r.empty and "EMPTY" or string.format("%s (%s, %s)", r.item.name or "?", r.item.baseName or "?", r.item.rarity or "?")))
	if r.empty then
		print("   Nothing equipped: any item here is an upgrade.")
	else
		print(string.format("   Item's mods give now: score %.0f | without its mods: %s", r.itemValue, C.deltaText(r.removeDelta)))
		print("   Mods: " .. table.concat(C.modLines(r.item), " | "))
		if r.item.requirements then
			local q = r.item.requirements
			print(string.format("   Requires: level %s, Str %s, Dex %s, Int %s", tostring(q.level or 0),
				tostring(q.strMod or q.str or 0), tostring(q.dexMod or q.dex or 0), tostring(q.intMod or q.int or 0)))
		end
	end
	if r.err then
		print("   (" .. r.err .. ")")
	elseif r.potential then
		print(string.format("   Upgrade potential vs. a good rare with %d best mods at mid roll: score %+.0f → %s",
			opts.mods, r.potential, C.deltaText(r.goodDelta)))
		local good = { }
		for _, l in ipairs(r.goodMods) do good[#good + 1] = l.line end
		print("   (good rare = " .. table.concat(good, " | ") .. ")")
		print("   Most valuable mods here (mid roll → gain):")
		for i = 1, math.min(opts.top, #r.weights) do
			local w = r.weights[i]
			print(string.format("     %-60s score %+.1f", w.line:sub(1, 60), w.gain))
		end
	end
end

-- Global warnings anyone should see.
local b = C.base
local warn = { }
for _, elem in ipairs({ "Fire", "Cold", "Lightning", "Chaos" }) do
	local missing = b["Missing" .. elem .. "Resist"] or 0
	if missing > 0 then
		warn[#warn + 1] = string.format("%s resistance %d%% (%d%% below max)", elem, b[elem .. "Resist"] or 0, missing)
	end
end
if #warn > 0 then
	print("\nWARNING — uncapped: " .. table.concat(warn, "; "))
end
