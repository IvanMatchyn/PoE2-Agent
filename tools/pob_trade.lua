-- Headless PoB (PoE2): find trade items that beat the equipped one in a slot. Works for any build.
-- Two steps, with the HTTP calls done by curl in between (see .claude/skills/search-item/SKILL.md):
--
-- 1) Build the search (run from pob/src):
--    ../runtime/luajit.exe ../../tools/pob_trade.lua query <build.xml> "<slot>" out=<query.json>
--        [focus=balanced|damage|defence] [price=<max>] [currency=<id>] [status=securable|available|online|any]
--        [maxlevel=<char level>] [mods=<how many top mods to search for, default 20>]
--        [min=<listing must have at least this many of them, default 3>] [sort=desc|asc (price)] [corrupted=1]
--    slot = Weapon 1 | Weapon 2 | Helmet | Body Armour | Gloves | Boots | Amulet | Ring 1 | Ring 2 | Belt
--    currency: exalted (default) | divine | chaos | ... - only listings priced in that currency match
--
-- 2) Score the listings fetched from the trade API against the equipped item:
--    ../runtime/luajit.exe ../../tools/pob_trade.lua eval <build.xml> "<slot>" <fetch1.json> [fetch2.json ...]
--        [focus=...] [top=10]

local C = dofile("../../tools/pob_common.lua")
local args = { ... }
local mode = table.remove(args, 1)
local opts, pos = C.parseArgs(args, { focus = "balanced", mods = 20, min = 3, top = 10, status = "available", currency = "exalted" })
local xmlPath, slotName = pos[1], pos[2]
if not (mode and xmlPath and slotName) then
	io.stderr:write("usage: pob_trade.lua query|eval <build.xml> \"<slot>\" ... (see header)\n")
	os.exit(1)
end

C.loadBuild(xmlPath)
local dkjson = C.json()
local slot, current = C.slotItem(slotName)
assert(slot, "unknown slot: " .. slotName)

local function itemTitle(item)
	if not item then return "(empty)" end
	return string.format("%s, %s (%s)", item.name or "?", item.baseName or "?", item.rarity or "?")
end

if mode == "query" then
	assert(opts.out, "out=<query.json> is required")
	local weights, categoryQuery = C.modWeights(slotName, current, opts.focus, { corrupted = opts.corrupted })
	assert(weights, categoryQuery)
	assert(#weights > 0, "no mod adds anything to this build in this slot")

	-- Logged-out trade searches can't use weighted sums ("Query is too complex"), so ask for listings
	-- that have at least <min> of the most valuable mods; PoB then scores every listing (eval step).
	local filters = { }
	for i = 1, math.min(opts.mods, #weights) do
		filters[#filters + 1] = { id = weights[i].tradeId }
	end
	local minCount = math.min(opts.min or 3, #filters)

	local query = {
		status = { option = opts.status },
		stats = { { type = "count", value = { min = minCount }, filters = filters } },
		filters = {
			type_filters = { filters = { category = { option = categoryQuery } } },
			misc_filters = { filters = { mirrored = { option = "false" } } },
		},
	}
	if opts.price then
		query.filters.trade_filters = { filters = { price = { max = opts.price } } }
		-- Always name the currency: without it the site uses an "equivalent" unit that is unclear.
		query.filters.trade_filters.filters.price.option = opts.currency
	end
	local maxLevel = opts.maxlevel or build.characterLevel
	if maxLevel and tonumber(maxLevel) then
		query.filters.req_filters = { filters = { lvl = { max = tonumber(maxLevel) } } }
	end

	-- Most expensive first within the budget (the market prices good items higher); sort=asc for bargains.
	C.writeFile(opts.out, dkjson.encode({ query = query, sort = { price = opts.sort == "asc" and "asc" or "desc" } }))

	print("== " .. xmlPath)
	print(C.summary())
	print(string.format("Slot: %s | equipped: %s | trade category: %s", slotName, itemTitle(current), categoryQuery))
	print(string.format("Focus: %s | price max: %s %s | status: %s | max item level req: %s",
		opts.focus, tostring(opts.price or "none"), opts.currency, opts.status, tostring(maxLevel)))
	print(string.format("Search: at least %d of the %d most valuable mods (of %d that help), sorted by price %s. Top mods:",
		minCount, #filters, #weights, opts.sort == "asc" and "low→high" or "high→low"))
	for i = 1, math.min(12, #weights) do
		print(string.format("  %-62s score %+.1f at mid roll", weights[i].line:sub(1, 62), weights[i].gain))
	end
	print("Query written to " .. opts.out)

elseif mode == "eval" then
	-- Reuse PoB's own trade-result parser: hand it the downloaded JSON instead of a web response.
	local requests = new("TradeQueryRequests"):TradeQueryRequests()
	local listings = { }
	for _, file in ipairs({ select(3, unpack(pos)) }) do
		local body = assert(C.readFile(file), "cannot open " .. file)
		requests.requestQueue.fetch = { }
		requests:FetchResultBlock("local", function(items, err)
			assert(items, err)
			for _, it in ipairs(items) do listings[#listings + 1] = it end
		end)
		requests.requestQueue.fetch[1].callback(body)
	end

	local baseScore = C.score(C.base, opts.focus)
	local results, failed = { }, 0
	for _, l in ipairs(listings) do
		local ok, item = pcall(function() return new("Item"):Item(l.item_string) end)
		if ok and item and item.base then
			local out = C.calc({ repSlotName = slotName, repItem = item })
			local d = C.delta(out)
			local q = item.requirements or { }
			local reqProblem
			if (q.strMod or q.str or 0) > (out.Str or 0) then reqProblem = "needs more Str" end
			if (q.dexMod or q.dex or 0) > (out.Dex or 0) then reqProblem = "needs more Dex" end
			if (q.intMod or q.int or 0) > (out.Int or 0) then reqProblem = "needs more Int" end
			results[#results + 1] = { l = l, item = item, d = d, gain = C.score(out, opts.focus) - baseScore,
				reqProblem = reqProblem }
		else
			failed = failed + 1
		end
	end
	table.sort(results, function(a, b) return a.gain > b.gain end)

	print("== " .. xmlPath)
	print(C.summary())
	print(string.format("Slot: %s | equipped: %s", slotName, itemTitle(current)))
	print(string.format("Listings: %d scored, %d could not be parsed. Upgrades (score > 0): %d. Focus: %s",
		#results, failed, (function() local n = 0 for _, r in ipairs(results) do if r.gain > 0 then n = n + 1 end end return n end)(),
		opts.focus))
	local shown = 0
	for _, r in ipairs(results) do
		if shown >= opts.top then break end
		shown = shown + 1
		print(string.format("\n#%d  score %+.0f  |  %s %s  |  %s", shown, r.gain, tostring(r.l.amount), tostring(r.l.currency),
			itemTitle(r.item)))
		print("    " .. C.deltaText(r.d) .. (r.reqProblem and ("  ⚠ " .. r.reqProblem) or ""))
		print("    Mods: " .. table.concat(C.modLines(r.item), " | "))
		print("    Seller: " .. tostring(r.l.trader) .. "  |  listing id: " .. tostring(r.l.id))
		if r.l.whisper and r.l.whisper ~= "" then
			print("    Whisper: " .. r.l.whisper)
		end
	end
	if shown == 0 then print("\nNo listings.") end
else
	error("mode must be query or eval")
end
