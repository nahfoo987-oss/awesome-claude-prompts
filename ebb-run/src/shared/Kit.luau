--!strict
-- Building pieces for Saltmere. Everything is placed from a CFrame, so a whole house can be turned.
local Kit = {}

Kit.COLOURS = {
	plaster = "EFE6D2", plasterWarm = "E6CFA8", plasterRose = "E3BFA4", terracotta = "B8583C", terracottaPale = "C97650",
	stone = "CDBD9C", stoneDark = "9C8E76", timber = "6E5A4B", timberPale = "8F7760", tide = "38392F", moss = "6F8A4E",
	sea = "1F4E5F", shallow = "5FB3B3", tile = "2F7F8C", brass = "B98A3A", verdigris = "4F8F7C",
	lantern = "F2B441", iron = "35373A", wet = "8C7A62", sand = "D9C29A", leaf = "4F7440", cypress = "35573A",
	bloom = "C9527A", coral = "D8694F", coralPale = "E8A08A", ember = "FF7A2A", glass = "2C4C57",
}
local C = Kit.COLOURS
local M = Enum.Material

function Kit.part(parent: Instance, size: Vector3, cf: CFrame, hex: string, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = Color3.fromHex(hex)
	p.Material = material or M.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end
local part = Kit.part

-- small trim: no collision, no shadow, cheap
function Kit.trim(parent: Instance, size: Vector3, cf: CFrame, hex: string, material: Enum.Material?): Part
	local p = part(parent, size, cf, hex, material)
	p.CanCollide = false
	p.CanQuery = false
	p.CastShadow = false
	return p
end
local trim = Kit.trim

-- upright cylinder
function Kit.cyl(parent: Instance, radius: number, height: number, cf: CFrame, hex: string, material: Enum.Material?): Part
	local p = part(parent, Vector3.new(height, radius * 2, radius * 2), cf * CFrame.Angles(0, 0, math.pi / 2), hex, material)
	p.Shape = Enum.PartType.Cylinder
	return p
end
local cyl = Kit.cyl

-- stretched ball, for plants, creatures and domes
function Kit.egg(parent: Instance, size: Vector3, cf: CFrame, hex: string, material: Enum.Material?): Part
	local p = part(parent, size, cf, hex, material)
	p.CanCollide = false
	p.CanQuery = false
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end
local egg = Kit.egg

-- a wedge is tall on its +Z side
function Kit.wedge(parent: Instance, size: Vector3, cf: CFrame, hex: string, material: Enum.Material?): WedgePart
	local p = Instance.new("WedgePart")
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = Color3.fromHex(hex)
	p.Material = material or M.SmoothPlastic
	p.Parent = parent
	return p
end

function Kit.lamp(parent: Instance, cf: CFrame, reach: number?)
	trim(parent, Vector3.new(1.1, 0.25, 1.1), cf * CFrame.new(0, 0.85, 0), C.iron, M.Metal)
	trim(parent, Vector3.new(1.1, 0.2, 1.1), cf * CFrame.new(0, -0.75, 0), C.iron, M.Metal)
	local glow = trim(parent, Vector3.new(0.75, 1.3, 0.75), cf, C.lantern, M.Neon)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex("FFC873")
	light.Range = reach or 16
	light.Brightness = 1.2
	light.Parent = glow
end

-- half ring standing in the XY plane
function Kit.arch(parent: Instance, cf: CFrame, radius: number, thick: number, depth: number, hex: string, material: Enum.Material?)
	local n = 9
	local step = math.pi / n
	for i = 0, n - 1 do
		local a = (i + 0.5) * step
		trim(parent, Vector3.new(thick, 2 * (radius + thick / 2) * math.tan(step / 2), depth),
			cf * CFrame.new(math.cos(a) * radius, math.sin(a) * radius, 0) * CFrame.Angles(0, 0, a), hex, material)
	end
end

function Kit.gable(parent: Instance, cf: CFrame, w: number, d: number, rise: number, wallHex: string, roofHex: string)
	local over = 1.5
	local half = d / 2 + over
	local full = rise * half / (d / 2)
	local angle = math.atan2(full, half)
	local length = math.sqrt(full * full + half * half) + 0.3
	for _, side in { -1, 1 } do
		Kit.wedge(parent, Vector3.new(w, rise, d / 2), cf * CFrame.new(0, rise / 2, side * d / 4) * CFrame.Angles(0, if side == 1 then math.pi else 0, 0), wallHex, M.Plaster)
		local slab = cf * CFrame.new(0, rise - full / 2 + 0.35, side * half / 2) * CFrame.Angles(side * angle, 0, 0)
		part(parent, Vector3.new(w + 2.4, 0.7, length), slab, roofHex, M.ClayRoofTiles)
		for i = 0, 3 do -- each course of tiles overlaps the one below
			trim(parent, Vector3.new(w + 2.5, 0.3, length / 4 + 0.1), slab * CFrame.new(0, 0.42, (i / 4 - 0.375) * length) * CFrame.Angles(side * -0.07, 0, 0), if i % 2 == 0 then "A94E35" else "C0644A", M.ClayRoofTiles)
		end
		-- raised tile ribs give the roof edge a bumpy outline
		local ribs = math.floor((w + 2) / 1.7)
		for i = 0, ribs do
			local x = -(w + 2) / 2 + i * (w + 2) / ribs
			local rib = trim(parent, Vector3.new(length, 0.7, 0.7), slab * CFrame.new(x, 0.35, 0) * CFrame.Angles(0, math.pi / 2, 0), if i % 3 == 0 then C.terracottaPale else roofHex, M.Slate)
			rib.Shape = Enum.PartType.Cylinder
		end
	end
	local ridge = trim(parent, Vector3.new(w + 2.6, 1.1, 1.1), cf * CFrame.new(0, rise + 0.75, 0), C.terracottaPale, M.Slate)
	ridge.Shape = Enum.PartType.Cylinder
end

-- a wall whose middle-bottom is at cf, facing +Z, with openings left out of it
type Hole = { x: number, w: number, low: number, high: number }
local function pierced(parent: Instance, cf: CFrame, length: number, height: number, thick: number, holes: { Hole }, hex: string, material: Enum.Material)
	table.sort(holes, function(a: Hole, b: Hole)
		return if a.x == b.x then a.low < b.low else a.x < b.x
	end)
	local function fill(x0: number, x1: number, y0: number, y1: number)
		if x1 - x0 > 0.05 and y1 - y0 > 0.05 then
			part(parent, Vector3.new(x1 - x0, y1 - y0, thick), cf * CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, -thick / 2), hex, material)
		end
	end
	local edge, i = -length / 2, 1
	while i <= #holes do
		-- openings above each other share a column as wide as the widest
		local x, wide, last = holes[i].x, 0, i
		while last <= #holes and holes[last].x == x do
			wide = math.max(wide, holes[last].w)
			last += 1
		end
		fill(edge, x - wide / 2, 0, height)
		local y = 0
		for k = i, last - 1 do
			local hole = holes[k]
			fill(x - wide / 2, x + wide / 2, y, hole.low)
			for _, side in { -1, 1 } do
				local a, b = x + side * hole.w / 2, x + side * wide / 2
				fill(math.min(a, b), math.max(a, b), hole.low, hole.high)
			end
			y = hole.high
		end
		fill(x - wide / 2, x + wide / 2, y, height)
		edge = x + wide / 2
		i = last
	end
	fill(edge, length / 2, 0, height)
end

-- where the plaster has fallen and the old brick shows
local BRICKS = { "B9805C", "A96D4C", "C79A74", "9F7556" }
local function patch(parent: Instance, cf: CFrame, seed: number)
	trim(parent, Vector3.new(3, 1.9, 0.14), cf, C.stoneDark, M.Cobblestone)
	for row = -1, 1 do
		for i = -1, 1 do
			local k = seed + row * 3 + i
			if (k * 7) % 5 ~= 0 then
				trim(parent, Vector3.new(1 + (k * 3 % 4) * 0.12, 0.55, 0.3), cf * CFrame.new(i * 1.2 + (row % 2) * 0.5, row * 0.66, 0.05), BRICKS[k % 4 + 1], M.Brick)
			end
		end
	end
end

function Kit.window(parent: Instance, cf: CFrame, shutter: string, lit: boolean, flowers: boolean, clear: boolean?)
	for _, side in { -1, 1 } do
		trim(parent, Vector3.new(0.5, 4.4, 0.5), cf * CFrame.new(side * 1.4, 0, 0), C.stone, M.Limestone)
	end
	trim(parent, Vector3.new(4, 0.75, 0.6), cf * CFrame.new(0, 2.1, 0), C.timber, M.Wood)
	local pane = trim(parent, Vector3.new(2.3, 3.5, 0.2), cf, if lit then "FFD08A" else C.glass, if lit and not clear then M.Neon else M.Glass)
	if clear then
		pane.Transparency = 0.55
		pane.CanCollide = true
	end
	trim(parent, Vector3.new(0.2, 3.5, 0.45), cf, C.timber, M.Wood)
	for _, y in { -0.6, 0.6 } do
		trim(parent, Vector3.new(2.3, 0.18, 0.4), cf * CFrame.new(0, y, 0), C.timber, M.Wood)
	end
	trim(parent, Vector3.new(3.6, 0.4, 0.9), cf * CFrame.new(0, -2.0, 0.3), C.stone, M.Limestone)
	for _, side in { -1, 1 } do -- shutters with two battens each
		local leaf = cf * CFrame.new(side * 2.35, 0, 0.3) * CFrame.Angles(0, side * -0.3, 0)
		trim(parent, Vector3.new(1.35, 3.8, 0.2), leaf, shutter, M.WoodPlanks)
		for _, y in { -1.2, 1.2 } do
			trim(parent, Vector3.new(1.3, 0.35, 0.14), leaf * CFrame.new(0, y, 0.14), C.timber, M.Wood)
		end
	end
	if flowers then
		trim(parent, Vector3.new(3.2, 0.8, 0.9), cf * CFrame.new(0, -1.9, 0.9), C.terracotta, M.Slate)
		Kit.place(parent, "posy", cf * CFrame.new(0, -1.5, 0.9), 1.1)
	end
end

-- cf is the ground at the middle of the doorway. A door that opens is a Model on a hinge.
function Kit.door(parent: Instance, cf: CFrame, hex: string, opens: boolean?)
	local door = Instance.new("Model")
	door.Name = if opens then "Door" else "ShutDoor"
	local hinge = trim(door, Vector3.new(0.3, 6.6, 0.3), cf * CFrame.new(-2.1, 3.8, -0.2), C.iron, M.Metal)
	door.PrimaryPart = hinge
	local leaf = part(door, Vector3.new(4.1, 6.7, 0.35), cf * CFrame.new(0, 3.85, -0.2), hex, M.WoodPlanks)
	leaf.Name = "Leaf"
	for _, y in { 1.8, 5.8 } do
		trim(door, Vector3.new(3.4, 0.35, 0.5), cf * CFrame.new(-0.3, y, -0.2), C.iron, M.Metal)
	end
	local handle = trim(door, Vector3.new(0.35, 0.8, 0.9), cf * CFrame.new(1.5, 3.7, -0.2), C.brass, M.Metal)
	handle.Name = "Handle"
	door.Parent = parent
	for _, side in { -1, 1 } do
		trim(parent, Vector3.new(0.9, 7.2, 0.9), cf * CFrame.new(side * 2.55, 3.6, 0), C.stone, M.Limestone)
	end
	trim(parent, Vector3.new(6.8, 0.9, 1), cf * CFrame.new(0, 7.6, 0), C.timber, M.Wood)
	part(parent, Vector3.new(6, 0.5, 2), cf * CFrame.new(0, 0.25, 1), C.stone, M.Limestone)
end

local function table_(parent: Instance, cf: CFrame)
	part(parent, Vector3.new(4.4, 0.35, 2.8), cf * CFrame.new(0, 2.6, 0), C.timberPale, M.WoodPlanks)
	for _, x in { -1.8, 1.8 } do
		for _, z in { -1, 1 } do
			trim(parent, Vector3.new(0.35, 2.5, 0.35), cf * CFrame.new(x, 1.25, z), C.timber, M.Wood)
		end
	end
	cyl(parent, 0.35, 0.8, cf * CFrame.new(-0.9, 3.2, 0.3), C.tile, M.CeramicTiles)
	cyl(parent, 0.8, 0.15, cf * CFrame.new(0.7, 2.85, -0.1), C.plaster, M.CeramicTiles)
	egg(parent, Vector3.new(1.1, 0.7, 0.8), cf * CFrame.new(0.7, 3.1, -0.1), "C98F4E", M.Sandstone)
	for _, side in { -1, 1 } do -- stools you can sit on
		local seat = Instance.new("Seat")
		seat.Anchored = true
		seat.Size = Vector3.new(1.7, 0.4, 1.7)
		seat.CFrame = cf * CFrame.new(side * 3.2, 1.6, 0) * CFrame.Angles(0, side * math.pi / 2, 0)
		seat.Color = Color3.fromHex(C.timberPale)
		seat.Material = M.WoodPlanks
		seat.TopSurface = Enum.SurfaceType.Smooth
		seat.BottomSurface = Enum.SurfaceType.Smooth
		seat.Parent = parent
		cyl(parent, 0.45, 1.4, cf * CFrame.new(side * 3.2, 0.7, 0), C.timber, M.Wood)
	end
end

local function bed(parent: Instance, cf: CFrame, hex: string)
	part(parent, Vector3.new(3.4, 1, 6.4), cf * CFrame.new(0, 0.8, 0), C.timber, M.WoodPlanks)
	part(parent, Vector3.new(3.1, 0.6, 6), cf * CFrame.new(0, 1.5, 0), C.plaster, M.Fabric)
	part(parent, Vector3.new(3.3, 0.35, 3.9), cf * CFrame.new(0, 1.8, 1.1), hex, M.Fabric)
	part(parent, Vector3.new(2.3, 0.5, 1.1), cf * CFrame.new(0, 2, -2.2), "F6F0E2", M.Fabric)
	part(parent, Vector3.new(3.4, 2.8, 0.35), cf * CFrame.new(0, 1.7, -3.3), C.timber, M.WoodPlanks)
end

local function shelf(parent: Instance, cf: CFrame)
	for i, y in { 3.4, 5.4 } do
		trim(parent, Vector3.new(5, 0.25, 1), cf * CFrame.new(0, y, 0.5), C.timber, M.WoodPlanks)
		for k = -2, 2 do
			local tall = 0.6 + (k * k + i) % 3 * 0.3
			cyl(parent, 0.32, tall, cf * CFrame.new(k * 0.95, y + 0.12 + tall / 2, 0.5), ({ C.tile, C.terracotta, C.verdigris, C.brass })[(k + i + 4) % 4 + 1], M.CeramicTiles).CanCollide = false
		end
	end
end

export type House = { w: number, d: number, h: number, wall: string?, shutter: string?, awning: string?, balcony: boolean?, far: boolean?, open: boolean? }

local function rooms(parent: Instance, cf: CFrame, o: House, floors: number, cloth: string, doorX: number)
	local w, d, h = o.w, o.d, o.h
	part(parent, Vector3.new(w - 1.6, 0.5, d - 1.6), cf * CFrame.new(0, 0.25, 0), C.timberPale, M.WoodPlanks)
	local base = cf * CFrame.new(0, 0.5, 0)
	local away = if doorX < -1 then 1 else -1 -- furnish the side the door does not open on
	trim(parent, Vector3.new(6, 0.08, 4.4), base * CFrame.new(away * w * 0.2, 0.05, 0.4), cloth, M.Fabric)
	trim(parent, Vector3.new(5.2, 0.1, 3.6), base * CFrame.new(away * w * 0.2, 0.06, 0.4), C.plaster, M.Fabric)
	table_(parent, base * CFrame.new(away * w * 0.2, 0, 0.4))
	shelf(parent, base * CFrame.new(away * w * 0.2, 0, -d / 2 + 0.8))
	Kit.barrel(parent, base * CFrame.new(-away * (w / 2 - 2.6), 0, d / 2 - 3.4))
	local ceiling = if floors > 1 then 8.8 else h - 0.7
	for i = -1, 1 do
		trim(parent, Vector3.new(0.6, 0.7, d - 2), cf * CFrame.new(i * w * 0.3, ceiling - 0.4, 0), C.timber, M.Wood)
	end
	Kit.lamp(parent, cf * CFrame.new(0, ceiling - 1.5, 0), 20)
	if floors > 1 then
		-- upstairs, reached by a ladder through a gap in the back corner
		local gapX, gap = -away * (w / 2 - 2.7), 3.4
		local back = -d / 2 + 0.8 + gap
		part(parent, Vector3.new(w - 1.6, 0.6, d / 2 - 0.8 - back), cf * CFrame.new(0, 9, (d / 2 - 0.8 + back) / 2), C.timberPale, M.WoodPlanks)
		local rest = w - 1.6 - gap - 0.2
		part(parent, Vector3.new(rest, 0.6, gap), cf * CFrame.new(away * ((w - 1.6) / 2 - rest / 2), 9, back - gap / 2), C.timberPale, M.WoodPlanks)
		local ladder = Instance.new("TrussPart")
		ladder.Anchored = true
		ladder.Size = Vector3.new(2, 10, 2)
		ladder.CFrame = cf * CFrame.new(gapX, 5.5, -d / 2 + 1.9)
		ladder.Color = Color3.fromHex(C.timber)
		ladder.Material = M.Wood
		ladder.Parent = parent
		bed(parent, cf * CFrame.new(away * (w / 2 - 3), 9.3, -d / 2 + 4.6), cloth)
		Kit.crate(parent, cf * CFrame.new(-away * (w / 2 - 2.4), 9.3, d / 2 - 2.6), 2)
		Kit.lamp(parent, cf * CFrame.new(0, h - 2.2, 0), 16)
	else
		bed(parent, base * CFrame.new(-away * (w / 2 - 3), 0, -d / 2 + 4.6), cloth)
	end
end

-- cf is the ground at the middle of the house; the front looks along +Z
function Kit.house(parent: Instance, cf: CFrame, o: House)
	local w, d, h = o.w, o.d, o.h
	local wall, shutter = o.wall or C.plaster, o.shutter or C.tile
	Kit.gable(parent, cf * CFrame.new(0, h, 0), w, d, d * 0.3, wall, C.terracotta)
	part(parent, Vector3.new(w + 0.8, 0.7, d + 0.8), cf * CFrame.new(0, h - 0.35, 0), C.stone, M.Limestone)
	part(parent, Vector3.new(2, 5, 2), cf * CFrame.new(w * 0.3, h + d * 0.3, -d * 0.2), wall, M.Plaster)
	part(parent, Vector3.new(2.6, 0.6, 2.6), cf * CFrame.new(w * 0.3, h + d * 0.3 + 2.7, -d * 0.2), C.terracotta, M.Slate)
	local columns = math.max(2, math.floor(w / 6))
	local floors = math.max(1, math.floor(h / 8))
	if o.far then
		part(parent, Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), wall, M.Plaster)
		for i = 1, columns do
			local x = (i - (columns + 1) / 2) * w / columns
			trim(parent, Vector3.new(1.8, 2.8, 0.3), cf * CFrame.new(x, h * 0.55, d / 2), C.glass, M.Glass)
			for _, side in { -1, 1 } do
				trim(parent, Vector3.new(0.9, 3, 0.35), cf * CFrame.new(x + side * 1.4, h * 0.55, d / 2), shutter, M.WoodPlanks)
			end
		end
		return
	end

	local doorAt = math.ceil(columns / 2)
	local function column(i: number): number
		return (i - (columns + 1) / 2) * w / columns
	end
	local doorX = column(doorAt)
	local onBalcony = o.balcony and floors > 1
	if o.open then
		local front: { Hole }, side: { Hole } = {}, {}
		for f = 0, floors - 1 do
			for i = 1, columns do
				if i ~= doorAt then
					table.insert(front, { x = column(i), w = 2.4, low = 3.8 + f * 7, high = 7.4 + f * 7 })
				elseif f == 0 then
					table.insert(front, { x = doorX, w = 4.3, low = 0, high = 7.3 })
				elseif onBalcony then
					table.insert(front, { x = doorX, w = 3.6, low = 9.3, high = h - 0.8 })
				else
					table.insert(front, { x = doorX, w = 2.4, low = 10.8, high = 14.4 })
				end
			end
			table.insert(side, { x = 0, w = 2.4, low = 3.8 + f * 7, high = 7.4 + f * 7 })
		end
		pierced(parent, cf * CFrame.new(0, 0, d / 2), w, h, 0.8, front, wall, M.Plaster)
		pierced(parent, cf * CFrame.new(0, 0, -d / 2) * CFrame.Angles(0, math.pi, 0), w, h, 0.8, {}, wall, M.Plaster)
		for _, s in { -1, 1 } do
			pierced(parent, cf * CFrame.new(s * w / 2, 0, 0) * CFrame.Angles(0, s * math.pi / 2, 0), d - 1.6, h, 0.8, table.clone(side), wall, M.Plaster)
		end
		rooms(parent, cf, o, floors, shutter, doorX)
	else
		part(parent, Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), wall, M.Plaster)
	end

	-- stone footing, left open at the door
	local foot = 2.8
	for _, s in { -1, 1 } do
		part(parent, Vector3.new(0.4, foot, d + 0.8), cf * CFrame.new(s * (w / 2 + 0.2), foot / 2, 0), C.stoneDark, M.Cobblestone)
		local from, to = doorX + s * 2.3, s * (w / 2 + 0.4)
		part(parent, Vector3.new(math.abs(to - from), foot, 0.4), cf * CFrame.new((from + to) / 2, foot / 2, d / 2 + 0.2), C.stoneDark, M.Cobblestone)
		for i = 0, math.floor(h / 1.5) - 3 do -- interlocking corner stones
			local long = if i % 2 == 0 then 2.1 else 1.3
			trim(parent, Vector3.new(long, 1.3, 0.35), cf * CFrame.new(s * (w / 2 - long / 2 + 0.15), foot + 0.8 + i * 1.5, d / 2 + 0.05), if i % 3 == 0 then C.stoneDark else C.stone, M.Limestone)
			trim(parent, Vector3.new(0.35, 1.3, 3.4 - long), cf * CFrame.new(s * (w / 2 + 0.05), foot + 0.8 + i * 1.5, d / 2 - (3.4 - long) / 2 + 0.15), if i % 3 == 1 then C.stoneDark else C.stone, M.Limestone)
		end
		for f = 0, floors - 1 do
			Kit.window(parent, cf * CFrame.new(s * (w / 2 + 0.1), 5.6 + f * 7, 0) * CFrame.Angles(0, s * math.pi / 2, 0), shutter, false, false, o.open)
		end
		patch(parent, cf * CFrame.new(s * (w / 2 + 0.05), h * 0.72, -d * 0.3) * CFrame.Angles(0, s * math.pi / 2, 0), 5 + s)
	end
	if not onBalcony then -- fallen plaster between the windows
		for i = 1, columns - 1 do
			patch(parent, cf * CFrame.new((column(i) + column(i + 1)) / 2, h - 2.7, d / 2 + 0.05), i * 2 + math.floor(w))
		end
	end
	local beams = math.floor(w / 2)
	for i = 0, beams do -- roof beams poke out under the eaves
		trim(parent, Vector3.new(0.6, 0.7, 1.7), cf * CFrame.new((i / beams - 0.5) * (w - 0.8), h - 1.05, d / 2 + 0.7), C.timber, M.Wood)
	end

	for f = 0, floors - 1 do
		for i = 1, columns do
			local x = column(i)
			if i == doorAt and f == 0 then
				Kit.door(parent, cf * CFrame.new(x, 0, d / 2 + 0.1), shutter, o.open)
				Kit.lamp(parent, cf * CFrame.new(x + 3.6, 7, d / 2 + 1))
			elseif i == doorAt and onBalcony then
				if not o.open then
					trim(parent, Vector3.new(3.6, h - 10.1, 0.3), cf * CFrame.new(x, (h + 8.5) / 2, d / 2 + 0.1), shutter, M.WoodPlanks)
				end
				for _, s in { -1, 1 } do -- shutters folded back
					trim(parent, Vector3.new(1.7, h - 10.4, 0.25), cf * CFrame.new(x + s * 2.7, (h + 8.5) / 2, d / 2 + 0.25), shutter, M.WoodPlanks)
				end
			else
				Kit.window(parent, cf * CFrame.new(x, 5.6 + f * 7, d / 2 + 0.1), shutter, (i + f) % 3 == 0, f > 0, o.open)
			end
		end
	end
	if onBalcony then
		local y = 9
		part(parent, Vector3.new(w * 0.7, 0.6, 3.4), cf * CFrame.new(0, y, d / 2 + 1.7), C.timber, M.WoodPlanks)
		part(parent, Vector3.new(w * 0.7, 0.35, 0.35), cf * CFrame.new(0, y + 3, d / 2 + 3.2), C.timber, M.Wood)
		for i = 0, 8 do
			trim(parent, Vector3.new(0.25, 2.8, 0.25), cf * CFrame.new((i / 8 - 0.5) * w * 0.68, y + 1.6, d / 2 + 3.2), C.timber, M.Wood)
		end
		for _, side in { -1, 1 } do
			trim(parent, Vector3.new(0.6, 0.6, 4.2), cf * CFrame.new(side * w * 0.28, y - 1.6, d / 2 + 1.3) * CFrame.Angles(-0.8, 0, 0), C.timber, M.Wood)
		end
	end
	if o.awning then
		for i = 0, 5 do
			trim(parent, Vector3.new(w * 0.12, 0.25, 5.5), cf * CFrame.new((i - 2.5) * w * 0.12, 8.8, d / 2 + 2.6) * CFrame.Angles(0.3, 0, 0), if i % 2 == 0 then o.awning else C.plaster, M.Fabric)
		end
		for _, side in { -1, 1 } do
			trim(parent, Vector3.new(0.35, 8, 0.35), cf * CFrame.new(side * w * 0.33, 4, d / 2 + 5), C.timber, M.Wood)
		end
		-- a stall under the awning
		local stall = cf * CFrame.new(w * 0.27, 0, d / 2 + 3)
		part(parent, Vector3.new(5, 0.3, 2.2), stall * CFrame.new(0, 2.8, 0), C.timberPale, M.WoodPlanks)
		part(parent, Vector3.new(4.6, 2.6, 1.8), stall * CFrame.new(0, 1.3, 0), C.timber, M.WoodPlanks)
		for i = -2, 2 do
			egg(parent, Vector3.new(0.7, 0.45, 1.5), stall * CFrame.new(i * 0.9, 3.15, 0) * CFrame.Angles(0, i * 0.15, 0), if i % 2 == 0 then "8FB2B8" else C.coralPale, M.Slate)
		end
	end
end

function Kit.barrel(parent: Instance, cf: CFrame)
	cyl(parent, 1.2, 3, cf * CFrame.new(0, 1.5, 0), C.timberPale, M.WoodPlanks)
	for _, y in { 0.6, 2.4 } do
		cyl(parent, 1.28, 0.25, cf * CFrame.new(0, y, 0), C.iron, M.Metal)
	end
end

function Kit.crate(parent: Instance, cf: CFrame, s: number)
	part(parent, Vector3.new(s, s, s), cf * CFrame.new(0, s / 2, 0), C.timberPale, M.WoodPlanks)
	for _, y in { 0.15, s - 0.15 } do
		trim(parent, Vector3.new(s + 0.25, 0.4, s + 0.25), cf * CFrame.new(0, y, 0), C.timber, M.Wood)
	end
end

-- Plants and boats are sculpted shapes from art/sculpt.py. The server only leaves an invisible marker;
-- src/client/Scenery.client.luau draws the shape there, or one of the simple versions below.
function Kit.place(parent: Instance, kind: string, cf: CFrame, scale: number, tint: string?): Part
	local marker = Instance.new("Part")
	marker.Name = kind
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanQuery = false
	marker.CanTouch = false
	marker.CastShadow = false
	marker.Transparency = 1
	marker.Size = Vector3.new(1, 1, 1)
	marker.CFrame = cf
	marker.Color = Color3.fromHex(tint or "FFFFFF")
	marker:SetAttribute("Kind", kind)
	marker:SetAttribute("Scale", scale)
	marker:AddTag("Scenery")
	marker.Parent = parent
	return marker
end

function Kit.cypress(parent: Instance, cf: CFrame, h: number, far: boolean?)
	Kit.place(parent, if far then "cypressfar" else "cypress", cf, h / 16)
	if not far then -- something to bump into
		local trunk = trim(parent, Vector3.new(1.6, 8, 1.6), cf * CFrame.new(0, 4, 0), C.timber)
		trunk.Transparency = 1
		trunk.CanCollide = true
	end
end

function Kit.bush(parent: Instance, cf: CFrame, s: number, bloom: boolean?)
	Kit.place(parent, if bloom then "bloom" else "bush", cf, s * 0.52)
end

-- flowers falling down a wall
function Kit.trail(parent: Instance, cf: CFrame, length: number, bloom: boolean)
	Kit.place(parent, if bloom then "trailbloom" else "trail", cf, length / 5.6)
end

-- a fishing boat, bow toward +Z, resting on the sand. Kinds: boat, boatred, boatsail (with a mast).
function Kit.boat(parent: Instance, cf: CFrame, kind: string)
	Kit.place(parent, kind, cf, 1)
end

-- the simple versions, for when sculpted meshes are not allowed
local simple: { [string]: (Instance, CFrame, number, string) -> () } = {}
function simple.cypress(parent, cf, scale, _)
	local h = 16 * scale
	cyl(parent, 0.5, 3, cf * CFrame.new(0, 1.5, 0), C.timber, M.Wood)
	egg(parent, Vector3.new(h * 0.26, h, h * 0.26), cf * CFrame.new(0, 1.5 + h / 2, 0), C.cypress, M.Grass)
	egg(parent, Vector3.new(h * 0.31, h * 0.6, h * 0.31), cf * CFrame.new(0, 1.2 + h * 0.32, 0), C.leaf, M.Grass)
end

-- many small tilted leaf clumps read as a plant; a few big balls read as balloons
local function clumps(parent: Instance, cf: CFrame, s: number, bloom: boolean)
	for i = 0, 10 do
		local a, up = i * 2.4, (i % 4) / 3
		local reach = s * 0.55 * (1 - up * 0.55)
		local size = s * (0.62 - up * 0.14)
		local clump = cf * CFrame.new(math.cos(a) * reach, s * (0.15 + up * 0.55), math.sin(a) * reach * 0.8)
		egg(parent, Vector3.new(size, size * 0.62, size * 0.8), clump * CFrame.Angles(a, a * 1.7, 0.5), if i % 3 == 0 then C.cypress else C.leaf, M.Grass)
		if bloom then
			egg(parent, Vector3.new(1, 0.7, 1) * (s * 0.2), clump * CFrame.new(0, size * 0.3, size * 0.3), if i % 4 == 0 then "E58BB0" else C.bloom, M.Fabric)
		end
	end
end

-- flowers falling down a wall
local function falling(parent: Instance, cf: CFrame, length: number, bloom: boolean)
	for i = 0, math.floor(length * 1.6) do
		local drop = i / 1.6
		local x = math.sin(i * 2.3) * (1.5 - drop / length)
		egg(parent, Vector3.new(1.3, 0.9, 0.7), cf * CFrame.new(x, -drop, 0) * CFrame.Angles(0, 0, i), if bloom and i % 3 ~= 0 then C.bloom else C.leaf, M.Grass)
	end
end

-- a rowing boat, bow toward +Z
local function rowboat(parent: Instance, cf: CFrame, hex: string)
	part(parent, Vector3.new(3, 0.4, 9), cf * CFrame.new(0, 0.3, 0), C.timber, M.WoodPlanks)
	for _, side in { -1, 1 } do
		for i, hexNow in { C.plaster, hex } do
			local y, lean = 0.2 + i * 0.95, side * -0.35
			part(parent, Vector3.new(0.3, 1.1, 9), cf * CFrame.new(side * (1.5 + i * 0.33), y, -0.5) * CFrame.Angles(0, 0, lean), hexNow, M.WoodPlanks)
			part(parent, Vector3.new(0.3, 1.1, 4.2), cf * CFrame.new(side * (0.75 + i * 0.2), y + 0.15, 5.6) * CFrame.Angles(0, side * -0.46, 0) * CFrame.Angles(0, 0, lean), hexNow, M.WoodPlanks)
		end
	end
	part(parent, Vector3.new(4, 2, 0.4), cf * CFrame.new(0, 1.2, -5), hex, M.WoodPlanks)
	for _, z in { -2.5, 1.5 } do
		trim(parent, Vector3.new(4.1, 0.3, 1.1), cf * CFrame.new(0, 1.7, z), C.timberPale, M.WoodPlanks)
	end
end


function simple.bush(parent, cf, scale, _)
	clumps(parent, cf, scale / 0.52, false)
end
simple.cypressfar = simple.cypress
function simple.bloom(parent, cf, scale, _)
	clumps(parent, cf, scale / 0.52, true)
end
function simple.trail(parent, cf, scale, _)
	falling(parent, cf, scale * 5.6, false)
end
function simple.trailbloom(parent, cf, scale, _)
	falling(parent, cf, scale * 5.6, true)
end
function simple.boat(parent, cf, _, _)
	rowboat(parent, cf, C.tile)
end
function simple.boatred(parent, cf, _, _)
	rowboat(parent, cf, C.terracotta)
end
simple.boatsail = simple.boat
function simple.posy(parent, cf, _, _)
	for i = -1, 1 do
		egg(parent, Vector3.new(1.4, 1.2, 1.2), cf * CFrame.new(i, 0, 0), if i == 0 then C.bloom else C.leaf, M.Grass)
	end
end
function simple.kelp(parent, cf, scale, _)
	for k = 0, 4 do
		egg(parent, Vector3.new(0.7, 0.3, 3.4) * scale, cf * CFrame.Angles(0, k * 1.26, 0) * CFrame.new(0, 0.3, 1.4), C.leaf, M.Grass)
	end
end
function simple.weed(parent, cf, scale, _)
	for k = -1, 1 do
		egg(parent, Vector3.new(0.6, 2.4, 0.4) * scale, cf * CFrame.new(k * 0.8 * scale, -1 * scale, 0.1), C.moss, M.Grass)
	end
end
function simple.coral(parent, cf, scale, hex)
	for i = 0, 5 do
		local arm = cf * CFrame.Angles(0, i * 1.05, 0) * CFrame.Angles(0.35 + i % 2 * 0.25, 0, 0)
		cyl(parent, 0.28 * scale, 3 * scale, arm * CFrame.new(0, 1.4 * scale, 0), hex, M.Sandstone).CanCollide = false
	end
end
simple.fan = simple.coral
-- the finds and the wreck, plain
local function find(core: Instance, item: string, cf: CFrame)
	if item == "driftwood" then
		for i = -1, 1 do
			cyl(core, 0.35, 3.4, cf * CFrame.new(i * 0.3, -0.7 + i * 0.2, 0) * CFrame.Angles(0, i, 1.45), "C2AA8A", M.Wood).CanCollide = false
		end
	elseif item == "brass" then
		for i = 0, 7 do -- a lost gear
			trim(core, Vector3.new(0.6, 0.6, 2.6), cf * CFrame.new(0, -0.2, 0) * CFrame.Angles(0.5, 0, 0) * CFrame.Angles(0, i * math.pi / 8, 0), C.brass, M.Metal)
		end
		cyl(core, 1, 0.5, cf * CFrame.new(0, -0.2, 0) * CFrame.Angles(0.5, 0, 0), C.brass, M.Metal).CanCollide = false
	elseif item == "rope" then
		for i = 0, 3 do
			cyl(core, 1.2 - i * 0.12, 0.4, cf * CFrame.new(0, -1.2 + i * 0.36, 0), if i % 2 == 0 then C.sand else "C2A878", M.Fabric).CanCollide = false
		end
	elseif item == "shell" then
		for i = -3, 3 do
			trim(core, Vector3.new(0.4, 2.2, 0.6), cf * CFrame.new(0, -1.2, 0) * CFrame.Angles(-0.5, 0, i * 0.32) * CFrame.new(0, 1.1, 0), if i % 2 == 0 then C.coralPale else C.plaster, M.Marble)
		end
	else -- saltglass and tidestone stand up as crystals
		for i = 0, 4 do
			trim(core, Vector3.new(0.6, 2.4 - i * 0.3, 0.6), cf * CFrame.Angles(0, i * 1.26, 0) * CFrame.new(0, -0.3 - i * 0.1, 0.45) * CFrame.Angles(0.4, 0.8, 0), if item == "saltglass" then "8FE3DA" else "8F7BE0", M.Neon)
		end
	end
end
for _, item in { "driftwood", "brass", "saltglass", "rope", "shell", "tidestone" } do
	simple[item] = function(parent: Instance, cf: CFrame, _: number, _: string)
		find(parent, item, cf * CFrame.new(0, 1.4, 0))
	end
end
function simple.wreck(folder, hull, _, _)
	part(folder, Vector3.new(2, 2, 44), hull * CFrame.new(0, 0.8, 0), C.timber, M.Wood)
	for i = 0, 8 do
		local z = -20 + i * 5
		local wide = 7.5 * math.sqrt(1 - (z / 26) ^ 2)
		for _, side in { -1, 1 } do
			local ribs = if (i + side) % 4 == 0 then 2 else 4
			for k = 0, ribs - 1 do
				local a = -1.35 + k * 0.5
				part(folder, Vector3.new(1, wide * 0.62, 1.1), hull * CFrame.new(side * math.cos(a) * wide * 1.15, wide * 1.2 + math.sin(a) * wide * 1.2, z) * CFrame.Angles(0, 0, side * a), C.timber, M.Wood)
			end
		end
	end
	for k = 0, 2 do
		part(folder, Vector3.new(0.5, 1.6, 30), hull * CFrame.new(-6.8 - k * 0.7, 2.6 + k * 1.7, -2) * CFrame.Angles(0, 0, 0.35), C.timberPale, M.WoodPlanks)
	end
	part(folder, Vector3.new(1.6, 24, 1.6), hull * CFrame.new(3, 11, 3) * CFrame.Angles(0, 0, -0.35), C.timberPale, M.Wood)
	-- what is left of the sail
	for i, size in { Vector3.new(0.15, 11, 5), Vector3.new(0.15, 6, 3) } do
		Kit.wedge(folder, size, hull * CFrame.new(6.6, 14 - i * 1.5, 3 - i * 4 + 3.4) * CFrame.Angles(0, 0, -0.35), C.plasterWarm, M.Fabric).CanCollide = false
	end
end
function simple.temple(folder, spot, _, _)
	local lx, lz = spot.X, spot.Z
	for i = 0, 6 do
		local a = i / 7 * math.pi * 2
		local h = ({ 17, 8, 14, 5, 18, 10, 13 })[i + 1]
		local cf = CFrame.new(lx + math.cos(a) * 20, 0, lz + math.sin(a) * 20) * CFrame.Angles(0.05, a, 0.06)
		part(folder, Vector3.new(5.4, 1.4, 5.4), cf * CFrame.new(0, 0.7, 0), C.stoneDark, M.Limestone)
		cyl(folder, 1.8, h, cf * CFrame.new(0, h / 2, 0), C.stone, M.Limestone)
		for k = 1, math.floor(h / 5) do
			cyl(folder, 2, 0.6, cf * CFrame.new(0, k * 5 - 1, 0), C.tile, M.CeramicTiles)
		end
		if h > 12 then
			part(folder, Vector3.new(5, 1.2, 5), cf * CFrame.new(0, h + 0.5, 0), C.stone, M.Limestone)
		end
	end
	local dial = CFrame.new(lx, 4.5, lz) * CFrame.Angles(0, -2.7, 0) * CFrame.Angles(0.5, 0, 0)
	for _, ring in { { 9, 1.2 }, { 6.4, 0.6 } } do
		Kit.arch(folder, dial, ring[1], ring[2], 1, C.brass, M.Metal)
		Kit.arch(folder, dial * CFrame.Angles(0, 0, math.pi), ring[1], ring[2], 1, C.verdigris, M.Metal)
	end
	for i = 0, 7 do
		trim(folder, Vector3.new(0.7, if i % 2 == 0 then 8.6 else 5.8, 0.5), dial * CFrame.Angles(0, 0, i * math.pi / 4) * CFrame.new(0, 3.6, 0), if i % 2 == 0 then C.brass else C.verdigris, M.Metal)
	end
end
function simple.guardian(folder, spot, _, _)
	local lx, lz = spot.X, spot.Z
	-- looks back at the town with one shoulder under the sand
	local head = CFrame.new(lx, 7, lz) * CFrame.Angles(0, math.pi + 0.3, 0) * CFrame.Angles(-0.12, 0, 0.2)
	local stoneHex = "8C9A8E"
	part(folder, Vector3.new(13, 9, 11), head, stoneHex, M.Limestone).Transparency = 1
	egg(folder, Vector3.new(15, 21, 15), head, stoneHex, M.Limestone)
	egg(folder, Vector3.new(10, 8, 9), head * CFrame.new(0, -7, 4), stoneHex, M.Limestone)
	trim(folder, Vector3.new(12, 1.8, 3.4), head * CFrame.new(0, 3.6, 5.6) * CFrame.Angles(0.15, 0, 0), stoneHex, M.Limestone)
	Kit.wedge(folder, Vector3.new(2.6, 6.6, 3.4), head * CFrame.new(0, 0, 7.8) * CFrame.Angles(0, math.pi, 0), stoneHex, M.Limestone)
	trim(folder, Vector3.new(5, 0.7, 1), head * CFrame.new(0, -5, 7.8), "56605A", M.Limestone)
	for _, side in { -1, 1 } do
		egg(folder, Vector3.new(3.2, 1.5, 1.4), head * CFrame.new(side * 3.4, 1.8, 6.4), "7BF0DC", M.Neon)
		for i = 0, 4 do -- hair and beard as kelp and rope
			egg(folder, Vector3.new(2.6, 13 - i, 2.6), head * CFrame.new(side * (6.8 - i * 0.4), -1 + i * 0.6, 2 - i * 2.4), if i % 2 == 0 then "6E7F6C" else C.moss, M.Slate)
		end
	end
	for i = 0, 6 do -- a tiled crown
		part(folder, Vector3.new(2, if i % 2 == 0 then 5 else 3.4, 1), head * CFrame.new(0, 8.6, 0) * CFrame.Angles(0, (i - 3) * 0.5, 0) * CFrame.new(0, 0, 5.4), if i % 2 == 0 then C.brass else C.tile, M.CeramicTiles)
	end
	egg(folder, Vector3.new(30, 12, 16), CFrame.new(lx, -2, lz + 6), stoneHex, M.Limestone)
end
function simple.hand(parent, cf, _, _)
	part(parent, Vector3.new(3.4, 3, 11.6), cf * CFrame.new(0, 1.6, -7) * CFrame.Angles(-0.577, 0, 0), "8C9A8E", M.Limestone)
	part(parent, Vector3.new(6, 1.4, 7.2), cf * CFrame.new(0, 4.6, 0.6), "8C9A8E", M.Limestone)
	for i = -1.5, 1.5 do
		part(parent, Vector3.new(1.2, 4.5, 1.2), cf * CFrame.new(i * 1.5, 6.6, 6), "8C9A8E", M.Limestone)
	end
end
function simple.hearth(root, cf, _, _)
	local f = cf * CFrame.new(1, -0.45, 3.6)
	part(root, Vector3.new(8, 4, 4.5), f * CFrame.new(-1, 2, -3.6), C.stoneDark, M.Cobblestone)
	part(root, Vector3.new(8, 5, 2), f * CFrame.new(-1, 9.4, -4.8), C.stoneDark, M.Cobblestone)
	Kit.arch(root, f * CFrame.new(-1, 4.2, -2.4), 2.9, 1.3, 2, C.stone, M.Limestone)
	trim(root, Vector3.new(5, 3, 0.4), f * CFrame.new(-1, 5.4, -4), C.ember, M.Neon)
	for i = -2, 2 do
		egg(root, Vector3.new(1.4, 1, 1.4), f * CFrame.new(-1 + i, 4.2, -2.6), if i % 2 == 0 then C.ember else "FFC24A", M.Neon)
	end
end
function simple.anvil(root, cf, _, _)
	local f = cf * CFrame.new(-4.5, -0.45, -1.4)
	cyl(root, 1.4, 2, f * CFrame.new(4.5, 1.2, 1.4), C.timber, M.Wood)
	part(root, Vector3.new(1.2, 0.8, 1.2), f * CFrame.new(4.5, 2.6, 1.4), C.iron, M.Metal)
	part(root, Vector3.new(3.4, 0.9, 1.5), f * CFrame.new(4.5, 3.4, 1.4), C.iron, M.Metal)
end
function simple.smithy(root, cf, _, _)
	local f = cf * CFrame.new(0, -0.45, 0)
	part(root, Vector3.new(1.4, 0.4, 5), f * CFrame.new(7.6, 3.4, -2), C.timberPale, M.WoodPlanks)
	for i = 0, 3 do
		trim(root, Vector3.new(0.3, 3, 0.3), f * CFrame.new(3.8 + i * 1.1, 7, -5.4), C.timberPale, M.Wood)
		trim(root, Vector3.new(0.9, 0.7, 0.5), f * CFrame.new(3.8 + i * 1.1, 8.4, -5.4), C.iron, M.Metal)
	end
end
function simple.shellsign(root, cf, _, _)
	local f = cf * CFrame.Angles(0, -math.pi / 2, 0) * CFrame.new(9, -9.3, -8.5)
	for i = -2, 2 do
		trim(root, Vector3.new(0.3, 2.6, 0.7), f * CFrame.new(-9, 7.4, 8.4) * CFrame.Angles(i * 0.33, 0, 0) * CFrame.new(0, 0.5, 0), C.brass, M.Metal)
	end
end
-- plain stones, piled up for the taller ones
local PILES: { [string]: number } = { rocka = 0, rockb = 0, rockc = 0, craga = 2, cragb = 2, seaarch = 3 }
for kind, tall in PILES do
	simple[kind] = function(parent: Instance, cf: CFrame, r: number, _: string)
		for i = 0, tall do
			egg(parent, Vector3.new(2, 2, 2) * r * (1 - i * 0.2), cf * CFrame.new(0, r * (0.15 + i * 0.6), 0), "B7A98B", M.Limestone)
		end
	end
end
Kit.simple = simple

return Kit
