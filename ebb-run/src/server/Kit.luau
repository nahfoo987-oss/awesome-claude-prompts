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

function Kit.window(parent: Instance, cf: CFrame, shutter: string, lit: boolean, flowers: boolean)
	trim(parent, Vector3.new(3, 4.2, 0.3), cf, C.stone, M.Limestone)
	trim(parent, Vector3.new(2.3, 3.5, 0.4), cf, if lit then "FFD08A" else C.glass, if lit then M.Neon else M.Glass)
	trim(parent, Vector3.new(0.2, 3.5, 0.55), cf, C.timber, M.Wood)
	trim(parent, Vector3.new(2.3, 0.2, 0.55), cf, C.timber, M.Wood)
	trim(parent, Vector3.new(3.6, 0.4, 0.9), cf * CFrame.new(0, -2.2, 0.3), C.stone, M.Limestone)
	for _, side in { -1, 1 } do
		trim(parent, Vector3.new(1.3, 3.8, 0.25), cf * CFrame.new(side * 2.1, 0, 0.25) * CFrame.Angles(0, side * -0.25, 0), shutter, M.WoodPlanks)
	end
	if flowers then
		trim(parent, Vector3.new(3.2, 0.8, 0.9), cf * CFrame.new(0, -2.0, 0.9), C.terracotta, M.Slate)
		for i = -1, 1 do
			egg(parent, Vector3.new(1.4, 1.2, 1.2), cf * CFrame.new(i, -1.3, 0.9), if i == 0 then C.bloom else C.leaf, M.Grass)
		end
	end
end

function Kit.door(parent: Instance, cf: CFrame, hex: string)
	trim(parent, Vector3.new(4, 5.5, 0.5), cf * CFrame.new(0, 2.75, 0), hex, M.WoodPlanks)
	local top = trim(parent, Vector3.new(0.5, 4, 4), cf * CFrame.new(0, 5.5, 0) * CFrame.Angles(0, math.pi / 2, 0), hex, M.WoodPlanks)
	top.Shape = Enum.PartType.Cylinder
	Kit.arch(parent, cf * CFrame.new(0, 5.5, 0.1), 2.4, 0.8, 0.8, C.stone, M.Limestone)
	for _, side in { -1, 1 } do
		trim(parent, Vector3.new(0.8, 5.5, 0.8), cf * CFrame.new(side * 2.4, 2.75, 0.1), C.stone, M.Limestone)
	end
	part(parent, Vector3.new(6, 0.5, 2), cf * CFrame.new(0, 0.25, 1), C.stone, M.Limestone)
end

export type House = { w: number, d: number, h: number, wall: string?, shutter: string?, awning: string?, balcony: boolean?, far: boolean? }

-- cf is the ground at the middle of the house; the front looks along +Z
function Kit.house(parent: Instance, cf: CFrame, o: House)
	local w, d, h = o.w, o.d, o.h
	local wall, shutter = o.wall or C.plaster, o.shutter or C.tile
	part(parent, Vector3.new(w, h, d), cf * CFrame.new(0, h / 2, 0), wall, M.Plaster)
	Kit.gable(parent, cf * CFrame.new(0, h, 0), w, d, d * 0.3, wall, C.terracotta)
	part(parent, Vector3.new(w + 0.8, 0.7, d + 0.8), cf * CFrame.new(0, h - 0.35, 0), C.stone, M.Limestone)
	part(parent, Vector3.new(2, 5, 2), cf * CFrame.new(w * 0.3, h + d * 0.3, -d * 0.2), wall, M.Plaster)
	part(parent, Vector3.new(2.6, 0.6, 2.6), cf * CFrame.new(w * 0.3, h + d * 0.3 + 2.7, -d * 0.2), C.terracotta, M.Slate)
	local columns = math.max(2, math.floor(w / 6))
	local floors = math.max(1, math.floor(h / 8))
	if o.far then
		for i = 1, columns do
			trim(parent, Vector3.new(1.8, 2.8, 0.3), cf * CFrame.new((i - (columns + 1) / 2) * w / columns, h * 0.55, d / 2), C.glass, M.Glass)
		end
		return
	end
	part(parent, Vector3.new(w + 0.8, 2, d + 0.8), cf * CFrame.new(0, 1, 0), C.stone, M.Cobblestone)
	for _, side in { -1, 1 } do
		for i = 0, math.floor(h / 2.4) - 1 do -- stone corners
			local long = if i % 2 == 0 then 2 else 1.3
			trim(parent, Vector3.new(long, 1.1, 0.4), cf * CFrame.new(side * (w / 2 - long / 2 + 0.15), 2.8 + i * 2.4, d / 2 + 0.05), C.stone, M.Limestone)
		end
		for f = 0, floors - 1 do
			Kit.window(parent, cf * CFrame.new(side * (w / 2 + 0.1), 5.6 + f * 7, 0) * CFrame.Angles(0, side * math.pi / 2, 0), shutter, false, false)
		end
	end
	local doorAt = math.ceil(columns / 2)
	for f = 0, floors - 1 do
		for i = 1, columns do
			local x = (i - (columns + 1) / 2) * w / columns
			if f == 0 and i == doorAt then
				Kit.door(parent, cf * CFrame.new(x, 0, d / 2 + 0.1), shutter)
				Kit.lamp(parent, cf * CFrame.new(x + 3.6, 7, d / 2 + 1))
			else
				Kit.window(parent, cf * CFrame.new(x, 5.6 + f * 7, d / 2 + 0.1), shutter, (i + f) % 3 == 0, f > 0)
			end
		end
	end
	if o.balcony and floors > 1 then
		local y = 9.2
		part(parent, Vector3.new(w * 0.7, 0.6, 3.4), cf * CFrame.new(0, y, d / 2 + 1.7), C.timber, M.WoodPlanks)
		trim(parent, Vector3.new(w * 0.7, 0.35, 0.35), cf * CFrame.new(0, y + 3, d / 2 + 3.2), C.timber, M.Wood)
		for i = 0, 8 do
			trim(parent, Vector3.new(0.25, 2.8, 0.25), cf * CFrame.new((i / 8 - 0.5) * w * 0.68, y + 1.6, d / 2 + 3.2), C.timber, M.Wood)
		end
		for _, side in { -1, 1 } do
			trim(parent, Vector3.new(0.6, 0.6, 4.2), cf * CFrame.new(side * w * 0.28, y - 1.6, d / 2 + 1.3) * CFrame.Angles(-0.8, 0, 0), C.timber, M.Wood)
		end
	end
	if o.awning then
		for i = 0, 5 do
			trim(parent, Vector3.new(w * 0.12, 0.25, 5.5), cf * CFrame.new((i - 2.5) * w * 0.12, 8.2, d / 2 + 2.6) * CFrame.Angles(0.4, 0, 0), if i % 2 == 0 then o.awning else C.plaster, M.Fabric)
		end
		for _, side in { -1, 1 } do
			trim(parent, Vector3.new(0.35, 7.2, 0.35), cf * CFrame.new(side * w * 0.33, 3.6, d / 2 + 5), C.timber, M.Wood)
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

function Kit.cypress(parent: Instance, cf: CFrame, h: number)
	cyl(parent, 0.5, 3, cf * CFrame.new(0, 1.5, 0), C.timber, M.Wood)
	egg(parent, Vector3.new(h * 0.26, h, h * 0.26), cf * CFrame.new(0, 1.5 + h / 2, 0), C.cypress, M.Grass)
	egg(parent, Vector3.new(h * 0.31, h * 0.6, h * 0.31), cf * CFrame.new(0, 1.2 + h * 0.32, 0), C.leaf, M.Grass)
end

-- many small tilted leaf clumps read as a plant; a few big balls read as balloons
function Kit.bush(parent: Instance, cf: CFrame, s: number, bloom: boolean?)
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
function Kit.trail(parent: Instance, cf: CFrame, length: number, bloom: boolean)
	for i = 0, math.floor(length * 1.6) do
		local drop = i / 1.6
		local x = math.sin(i * 2.3) * (1.5 - drop / length)
		egg(parent, Vector3.new(1.3, 0.9, 0.7), cf * CFrame.new(x, -drop, 0) * CFrame.Angles(0, 0, i), if bloom and i % 3 ~= 0 then C.bloom else C.leaf, M.Grass)
	end
end

-- a rowing boat, bow toward +Z
function Kit.boat(parent: Instance, cf: CFrame, hex: string)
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

return Kit
