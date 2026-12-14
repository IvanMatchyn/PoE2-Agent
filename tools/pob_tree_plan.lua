-- Headless PoB (PoE2): apply a planned passive tree change and draw it.
-- Usage (run from pob/src):
--   ../runtime/luajit.exe ../../tools/pob_tree_plan.lua <build.xml> out=<path without extension>
--       [add=<node>,<node>...] [remove=<node>,<node>...] [attr=str|dex|int] [label=<text>] [xml=1]
--
-- <node> is a node id (from pob_tree.lua's CSV) or an exact node name.
-- remove: the node and every node that is only connected through it are refunded (PoB's own dealloc).
-- add:    the node and the shortest path to it are allocated (PoB's own alloc), after the removals.
-- attr:   what newly allocated attribute nodes (+5 to any attribute) give; default str (PoB's default).
--
-- Writes:
--   <out>.svg  the tree around the build: kept nodes gold, new nodes green circles, removed nodes red circles
--   <out>.xml  (only with xml=1) the build with two trees: "Current" and "Planned" (active). In PoB: Tree tab, tick
--              "Compare" and pick "Current" to see the difference in PoB itself.
-- Works for any build: nothing here knows about a specific character, class or skill.

local C = dofile("../../tools/pob_common.lua")
local opts, pos = C.parseArgs({ ... }, { attr = "str" })
local xmlPath = pos[1]
if not xmlPath or not opts.out then
	io.stderr:write("usage: luajit pob_tree_plan.lua <build.xml> out=<path> [add=a,b] [remove=c,d] [attr=str|dex|int] [label=text]\n")
	os.exit(1)
end

C.loadBuild(xmlPath)
local spec = build.spec
local tree = spec.tree
local baseOut = C.base

local function split(s)
	local list = { }
	for part in tostring(s or ""):gmatch("[^,;]+") do
		part = part:match("^%s*(.-)%s*$")
		if part ~= "" then list[#list + 1] = part end
	end
	return list
end

-- Find a node by id or name. wantAlloc: prefer allocated (remove) or reachable unallocated (add).
local function findNode(ref, wantAlloc)
	local id = tonumber(ref)
	if id then return spec.nodes[id] end
	local best
	for _, node in pairs(spec.nodes) do
		if node.dn and node.dn:lower() == ref:lower()
			and (not node.ascendancyName or node.ascendancyName == spec.curAscendClassName) then
			if wantAlloc then
				if node.alloc then return node end
			elseif not node.alloc and node.pathDist and (not best or node.pathDist < best.pathDist) then
				best = node
			end
		end
	end
	return best
end

local function allocSet()
	local set = { }
	for id, node in pairs(spec.allocNodes) do
		if node.type ~= "ClassStart" and node.type ~= "AscendClassStart" then
			set[id] = true
		end
	end
	return set
end

local before = allocSet()
-- Attribute chosen on each allocated attribute node, so nodes re-used by a new path keep it.
local beforeAttr = { }
for id in pairs(before) do
	local dn = spec.nodes[id].dn
	if dn == "Strength" or dn == "Dexterity" or dn == "Intelligence" then beforeAttr[id] = dn end
end
spec.title = "Current"
local currentXml = { elem = "Spec" }
spec:Save(currentXml)

local warnings = { }
for _, ref in ipairs(split(opts.remove)) do
	local node = findNode(ref, true)
	if not node then warnings[#warnings + 1] = "remove: node not found or not allocated: " .. ref
	elseif not node.alloc then warnings[#warnings + 1] = "remove: not allocated: " .. (node.dn or ref)
	else spec:DeallocNode(node) end
end
for _, ref in ipairs(split(opts.add)) do
	local node = findNode(ref, false)
	if not node then warnings[#warnings + 1] = "add: node not found or not reachable: " .. ref
	elseif node.alloc then warnings[#warnings + 1] = "add: already allocated: " .. (node.dn or ref)
	elseif not node.path then warnings[#warnings + 1] = "add: no path to " .. (node.dn or ref)
	else spec:AllocNode(node) end
end

-- New attribute nodes: give the chosen attribute.
local attrName = ({ str = "Strength", dex = "Dexterity", int = "Intelligence" })[tostring(opts.attr):lower()] or "Strength"
local after = allocSet()
for id in pairs(after) do
	local node = spec.nodes[id]
	if node.isAttribute then
		spec:SwitchAttributeNode(id, spec:GetAttributeIndexForNodeId(id, beforeAttr[id] or attrName))
	end
end
spec:BuildAllDependsAndPaths()

local added, removed = { }, { }
for id in pairs(after) do if not before[id] then added[#added + 1] = id end end
for id in pairs(before) do if not after[id] then removed[#removed + 1] = id end end
table.sort(added); table.sort(removed)

spec.title = string.format("Planned (+%d / -%d)", #added, #removed)
local plannedXml = { elem = "Spec" }
spec:Save(plannedXml)

-- Stats of the planned tree.
build.buildFlag = true
runCallback("OnFrame")
C.mainSkill = build.calcsTab.mainEnv.player.mainSkill
local planCalc = build.calcsTab:GetMiscCalculator()
local planOut = planCalc(nil, false, nil, false)
local deltaText = C.deltaText(C.delta(planOut))

-- Planned build XML (only with xml=1): the original file with its <Tree> replaced by Current + Planned.
local s
if tostring(opts.xml) == "1" then
local xmlText = C.readFile(xmlPath)
local treeText = common.xml.ComposeXML({ elem = "Tree", attrib = { activeSpec = "2" }, currentXml, plannedXml })
treeText = treeText:gsub("^<%?xml[^>]*%?>%s*", "")
local e
s, e = xmlText:find("<Tree[%s>].-</Tree>")
if s then
	C.writeFile(opts.out .. ".xml", xmlText:sub(1, s - 1) .. treeText .. xmlText:sub(e + 1))
else
	warnings[#warnings + 1] = "no <Tree> element in the build XML; planned XML not written"
end
end

---------------------------------------------------------------- SVG
local function esc(t) return (tostring(t):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;")) end
local function drawable(node)
	return node and node.x and node.group and not node.ascendancyName and not node.isProxy
		and not (node.group and node.group.isProxy) and node.type ~= "OnlyImage"
		and node.type ~= "ClassStart" and node.type ~= "AscendClassStart"
end

-- Crop: everything allocated before or after, plus a margin.
local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
for _, set in ipairs({ before, after }) do
	for id in pairs(set) do
		local n = tree.nodes[id]
		if drawable(n) then
			minX, minY = math.min(minX, n.x), math.min(minY, n.y)
			maxX, maxY = math.max(maxX, n.x), math.max(maxY, n.y)
		end
	end
end
if minX == math.huge then minX, minY, maxX, maxY = -2000, -2000, 2000, 2000 end
local pad = 1400
minX, minY, maxX, maxY = minX - pad, minY - pad, maxX + pad, maxY + pad
local w, h = maxX - minX, maxY - minY
local header = 1000
local function inView(n) return n.x >= minX and n.x <= maxX and n.y >= minY and n.y <= maxY end

local COL = { bg = "#0d0f14", line = "#2b303b", node = "#454b59", kept = "#d9bf72", add = "#35d07f", rem = "#ff4d4d", text = "#e8e8e8" }
local function state(id)
	if before[id] and after[id] then return "kept" end
	if after[id] then return "add" end
	if before[id] then return "rem" end
end
local RADIUS = { Normal = 26, Notable = 44, Keystone = 62, Socket = 40, Mastery = 30 }

local svg = { }
local function add(t) svg[#svg + 1] = t end
add(string.format('<svg xmlns="http://www.w3.org/2000/svg" viewBox="%d %d %d %d" width="%d" height="%d">',
	minX, minY - header, w, h + header, math.floor(w / 4), math.floor((h + header) / 4)))
add(string.format('<rect x="%d" y="%d" width="%d" height="%d" fill="%s"/>', minX, minY - header, w, h + header, COL.bg))

-- Connections: unallocated first, then kept, removed, added on top.
local layers = { none = { }, kept = { }, rem = { }, add = { } }
for id, node in pairs(tree.nodes) do
	if drawable(node) then
		for _, con in pairs(node.connections or { }) do
			local other = tree.nodes[con.id]
			if drawable(other) and con.id ~= id and (inView(node) or inView(other)) then
				local sa, sb = state(id), state(con.id)
				local layer = "none"
				if sa and sb then
					if sa == "add" or sb == "add" then layer = "add"
					elseif sa == "rem" or sb == "rem" then layer = "rem"
					else layer = "kept" end
					if (sa == "add" and sb == "rem") or (sa == "rem" and sb == "add") then layer = "none" end
				end
				local d
				local orbit = math.abs(con.orbit or 0)
				local r = orbit ~= 0 and tree.orbitRadii[orbit + 1]
				local dx, dy = other.x - node.x, other.y - node.y
				local dist = math.sqrt(dx * dx + dy * dy)
				if r and dist > 0 and dist < r * 2 then
					local perp = math.sqrt(r * r - dist * dist / 4) * (con.orbit > 0 and 1 or -1)
					local cx = node.x + dx / 2 + perp * (dy / dist)
					local cy = node.y + dy / 2 - perp * (dx / dist)
					local cross = (node.x - cx) * (other.y - cy) - (node.y - cy) * (other.x - cx)
					d = string.format("M%.0f %.0fA%.0f %.0f 0 0 %d %.0f %.0f", node.x, node.y, r, r, cross > 0 and 1 or 0, other.x, other.y)
				else
					d = string.format("M%.0f %.0fL%.0f %.0f", node.x, node.y, other.x, other.y)
				end
				table.insert(layers[layer], d)
			end
		end
	end
end
local LINE = { none = { COL.line, 10 }, kept = { COL.kept, 16 }, rem = { COL.rem, 18 }, add = { COL.add, 18 } }
for _, layer in ipairs({ "none", "kept", "rem", "add" }) do
	add(string.format('<path fill="none" stroke="%s" stroke-width="%d" d="%s"/>', LINE[layer][1], LINE[layer][2], table.concat(layers[layer], "")))
end

-- Nodes.
local labels = { }
for id, node in pairs(tree.nodes) do
	if drawable(node) and inView(node) then
		local st = state(id)
		local r = RADIUS[node.type] or 26
		local fill = st == "kept" and COL.kept or st == "add" and COL.add or st == "rem" and COL.rem or COL.node
		add(string.format('<circle cx="%.0f" cy="%.0f" r="%d" fill="%s"/>', node.x, node.y, r, fill))
		if st == "add" or st == "rem" then
			add(string.format('<circle cx="%.0f" cy="%.0f" r="%d" fill="none" stroke="%s" stroke-width="24"/>',
				node.x, node.y, r + 60, st == "add" and COL.add or COL.rem))
			if node.type == "Notable" or node.type == "Keystone" or node.type == "Socket" then
				labels[#labels + 1] = { node = node, col = st == "add" and COL.add or COL.rem }
			end
		elseif st == "kept" and node.type == "Keystone" then
			labels[#labels + 1] = { node = node, col = COL.kept }
		end
	end
end
for _, l in ipairs(labels) do
	add(string.format('<text x="%.0f" y="%.0f" font-family="Segoe UI,Arial,sans-serif" font-size="110" font-weight="600" fill="%s" stroke="%s" stroke-width="28" paint-order="stroke" text-anchor="middle">%s</text>',
		l.node.x, l.node.y - (RADIUS[l.node.type] or 26) - 70, l.col, COL.bg, esc(l.node.dn or "")))
end

-- Header: title, point counts, stat change, legend.
local name = xmlPath:match("([^/\\]+)%.xml$") or xmlPath
local title = opts.label and tostring(opts.label) or ("Tree update: " .. name)
local hx, hy = minX + 120, minY - header + 220
add(string.format('<text x="%d" y="%d" font-family="Segoe UI,Arial,sans-serif" font-size="170" font-weight="700" fill="%s">%s</text>', hx, hy, COL.text, esc(title)))
-- Ascendancy nodes are not on this part of the tree: list them in the header instead.
local treeAdd, treeRem, ascText = 0, 0, { }
for _, id in ipairs(added) do
	local n = tree.nodes[id]
	if n.ascendancyName then ascText[#ascText + 1] = "+" .. n.dn else treeAdd = treeAdd + 1 end
end
for _, id in ipairs(removed) do
	local n = tree.nodes[id]
	if n.ascendancyName then ascText[#ascText + 1] = "-" .. n.dn else treeRem = treeRem + 1 end
end
add(string.format('<text x="%d" y="%d" font-family="Segoe UI,Arial,sans-serif" font-size="110" fill="%s">%s</text>', hx, hy + 190, COL.text,
	esc(string.format("+%d new points, %s refunded  |  %s", treeAdd, treeRem > 0 and ("-" .. treeRem) or "0", deltaText))))
if #ascText > 0 then
	add(string.format('<text x="%d" y="%d" font-family="Segoe UI,Arial,sans-serif" font-size="110" fill="%s">%s</text>', hx, hy + 340, COL.kept,
		esc("Ascendancy: " .. table.concat(ascText, ", "))))
end
local lx, ly = hx, hy + 560
for _, item in ipairs({ { COL.add, "new" }, { COL.rem, "removed (respec)" }, { COL.kept, "kept" } }) do
	add(string.format('<circle cx="%d" cy="%d" r="44" fill="%s"/><circle cx="%d" cy="%d" r="78" fill="none" stroke="%s" stroke-width="16"/>',
		lx + 80, ly - 36, item[1], lx + 80, ly - 36, item[1]))
	add(string.format('<text x="%d" y="%d" font-family="Segoe UI,Arial,sans-serif" font-size="110" fill="%s">%s</text>', lx + 200, ly, COL.text, item[2]))
	lx = lx + 1500
end
add("</svg>")
C.writeFile(opts.out .. ".svg", table.concat(svg, "\n"))

---------------------------------------------------------------- report
local function names(list)
	local out = { }
	for _, id in ipairs(list) do
		local n = tree.nodes[id]
		out[#out + 1] = string.format("%s (%s, %d)", n and n.dn or "?", n and n.type or "?", id)
	end
	return table.concat(out, "; ")
end
print(C.summary())
print(string.format("Added %d: %s", #added, names(added)))
print(string.format("Removed %d: %s", #removed, names(removed)))
print("Change: " .. deltaText)
for _, wmsg in ipairs(warnings) do print("WARNING: " .. wmsg) end
print("Wrote " .. opts.out .. ".svg")
if s then print("Wrote " .. opts.out .. ".xml (trees: Current, Planned)") end
