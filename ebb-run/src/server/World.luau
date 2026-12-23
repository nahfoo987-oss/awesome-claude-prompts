--!strict
-- Block-out of Saltmere in art direction B: dark stone, verdigris roofs, a giant bell in a broken ring.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Layout = require(ReplicatedStorage.Shared.Layout)

local World = {}

local QUAY_TOP = 12
World.SPAWN = Vector3.new(0, QUAY_TOP + 4, -35)

local function colour(hex: string): Color3
	return Color3.fromHex(hex)
end

local function part(parent: Instance, size: Vector3, cf: CFrame, hex: string, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = colour(hex)
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function at(x: number, y: number, z: number): CFrame
	return CFrame.new(x, y, z)
end

-- invisible walls so nobody walks off the map and loses their haul
local function wall(parent: Instance, sizeX: number, sizeZ: number, x: number, z: number)
	local p = part(parent, Vector3.new(sizeX, 60, sizeZ), CFrame.new(x, 26, z), "000000")
	p.Transparency = 1
	p.CanQuery = false
end

local function house(root: Instance, x: number, z: number, height: number)
	part(root, Vector3.new(16, height, 14), at(x, QUAY_TOP + height / 2, z), "6B6F68", Enum.Material.Slate)
	for i = 0, 3 do
		local shrink = i * 4
		part(root, Vector3.new(19 - shrink, 3, 17 - shrink), at(x, QUAY_TOP + height + 1.5 + i * 3, z), "3F8575")
	end
	for _, dx in { -4, 4 } do
		part(root, Vector3.new(3, 4, 0.4), at(x + dx, QUAY_TOP + 6, z + 7.1), "FFB154", Enum.Material.Neon)
	end
end

local function greatBell(root: Instance): BasePart
	local centre = Vector3.new(-26, QUAY_TOP + 34, -62)
	for i = 0, 27 do
		if i ~= 7 and i ~= 8 then -- the break in the ring
			local a = i / 28 * math.pi * 2
			local cf = CFrame.new(centre + Vector3.new(math.cos(a) * 28, math.sin(a) * 28, 0)) * CFrame.Angles(0, 0, a)
			part(root, Vector3.new(6, 7, 8), cf, "56605F", Enum.Material.Slate)
			if i % 4 == 0 then
				part(root, Vector3.new(0.8, 4, 0.4), cf * CFrame.new(0, 0, 4.1), "57E0C8", Enum.Material.Neon)
			end
		end
	end
	part(root, Vector3.new(1, 16, 1), at(centre.X, centre.Y + 17, centre.Z), "2D2A26", Enum.Material.Metal)
	local bell = part(root, Vector3.new(14, 11, 14), at(centre.X, centre.Y + 3, centre.Z), "9A7A38", Enum.Material.Metal)
	local lip = Instance.new("CylinderMesh")
	lip.Parent = bell
	return bell
end

export type Town = { water: Part, bell: BasePart, forge: BasePart, dock: BasePart }

function World.build(): Town
	local root = Instance.new("Folder")
	root.Name = "Saltmere"
	root.Parent = Workspace

	-- seabed and quay, with the painted high-water line that gives the game its name
	part(root, Vector3.new(260, 4, 220), at(0, -2, 110), "3E4446", Enum.Material.Sand)
	part(root, Vector3.new(200, QUAY_TOP + 4, 80), at(0, (QUAY_TOP - 4) / 2, -40), "56605F", Enum.Material.Cobblestone)
	part(root, Vector3.new(200, 0.8, 0.4), at(0, 8, 0.2), "57E0C8", Enum.Material.Neon)

	for _, side in { -1, 1 } do
		wall(root, 1, 220, side * 130, 110)
		wall(root, 30, 1, side * 115, 0)
		wall(root, 1, 80, side * 100, -40)
	end
	wall(root, 260, 1, 0, 220)
	wall(root, 200, 1, 0, -80)

	-- the dock runs out from the quay; standing on it banks what you carry
	local dock = part(root, Vector3.new(14, 1, 24), at(0, QUAY_TOP - 0.5, 12), "7A5C45", Enum.Material.WoodPlanks)
	dock.Name = "Dock"
	for _, x in { -6, 6 } do
		for _, z in { 6, 22 } do
			part(root, Vector3.new(1.4, QUAY_TOP - 1, 1.4), at(x, (QUAY_TOP - 1) / 2, z), "5B4636", Enum.Material.Wood)
			part(root, Vector3.new(1.8, 0.8, 1.8), at(x, 8, z), "EFE6D2")
		end
	end
	local rise, run = QUAY_TOP, 30
	local slope = math.atan2(rise, run)
	part(root, Vector3.new(10, 1, math.sqrt(rise * rise + run * run)),
		at(0, rise / 2 - 0.5, 24 + run / 2) * CFrame.Angles(slope, 0, 0), "8A6E57", Enum.Material.WoodPlanks)

	house(root, 32, -30, 14)
	house(root, 56, -44, 20)
	house(root, -62, -28, 14)
	local bell = greatBell(root)

	local forge = part(root, Vector3.new(7, 5, 7), at(22, QUAY_TOP + 2.5, -10), "4A5355", Enum.Material.Basalt)
	forge.Name = "Forge"
	part(root, Vector3.new(3, 2, 0.4), at(22, QUAY_TOP + 2, -6.3), "FF6A1E", Enum.Material.Neon)
	part(root, Vector3.new(2, 8, 2), at(23, QUAY_TOP + 9, -11), "7A5F30", Enum.Material.Metal)

	local spawnPad = Instance.new("SpawnLocation")
	spawnPad.Anchored = true
	spawnPad.Size = Vector3.new(10, 1, 10)
	spawnPad.CFrame = at(World.SPAWN.X, QUAY_TOP + 0.5, World.SPAWN.Z)
	spawnPad.Color = colour("6A6F69")
	spawnPad.Parent = root

	local water = part(root, Vector3.new(400, 1, 300), at(0, 7.5, 151), "1D6B6C", Enum.Material.Glass)
	water.Name = "Water"
	water.Transparency = 0.35
	water.CanCollide = false
	water.CanQuery = false

	return { water = water, bell = bell, forge = forge, dock = dock }
end

export type Spot = { part: Part, item: string }

-- Three hand-seeded seabed layouts: the same layout number always looks the same.
function World.layout(number: number, materials: { string }): (Folder, { Spot })
	local folder = Instance.new("Folder")
	folder.Name = "Seabed"
	folder.Parent = Workspace
	local random = Random.new(number * 101)
	local function somewhere(y: number): CFrame
		return CFrame.new(random:NextNumber(-90, 90), y, random:NextNumber(58, 170))
	end

	local rocks: { Layout.Rock } = {}
	for _ = 1, 35 do
		local size = random:NextNumber(3, 10)
		local cf = somewhere(size * 0.2)
		part(folder, Vector3.new(size, size * 0.6, size), cf * CFrame.Angles(0, random:NextNumber(0, 6), 0), "465259", Enum.Material.Slate)
		table.insert(rocks, { x = cf.X, z = cf.Z, size = size })
	end
	-- wreck ribs, broken columns, or a toppled stone head, one landmark per layout
	local lx, lz = ({ -50, 45, 0 })[number], ({ 110, 95, 140 })[number]
	for i = 0, 5 do
		if number == 1 then
			for _, side in { -1, 1 } do
				part(folder, Vector3.new(1.5, 16, 1.5), at(lx + side * 6, 7, lz + i * 5) * CFrame.Angles(0, 0, side * 0.4), "5B4636", Enum.Material.Wood)
			end
		elseif number == 2 then
			local h = random:NextNumber(6, 18)
			part(folder, Vector3.new(4, h, 4), at(lx + (i % 3) * 9, h / 2, lz + (i // 3) * 12), "646B66", Enum.Material.Marble)
		end
	end
	if number == 3 then
		part(folder, Vector3.new(18, 20, 18), at(lx, 8, lz), "5E6A66", Enum.Material.Slate)
		for _, side in { -1, 1 } do
			part(folder, Vector3.new(4, 1, 0.5), at(lx + side * 4, 12, lz - 9.2), "57E0C8", Enum.Material.Neon)
		end
	end

	for _, child in folder:GetChildren() do
		local p = child :: BasePart
		if p.Size.Y > 6 then
			table.insert(rocks, { x = p.Position.X, z = p.Position.Z, size = math.max(p.Size.X, p.Size.Z) })
		end
	end

	local looks: { [string]: string } = {
		driftwood = "A98B6E", brass = "D9A441", saltglass = "9FE8E0",
		rope = "D9C29A", shell = "EFC3B0", tidestone = "8F7BE0", egg = "F2B441",
	}
	local spots: { Spot } = {}
	local function loot(item: string)
		local cf = somewhere(1.5)
		for _ = 1, 20 do
			if Layout.clear(cf.X, cf.Z, rocks) then
				break
			end
			cf = somewhere(1.5)
		end
		local p = part(folder, Vector3.new(2, 2, 2), cf, looks[item], Enum.Material.Neon)
		p.CanCollide = false
		p.Name = item
		if item == "egg" then
			p.Shape = Enum.PartType.Ball
			p.Size = Vector3.new(3.5, 3.5, 3.5)
		end
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Take"
		prompt.ObjectText = item
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = p
		table.insert(spots, { part = p, item = item })
	end
	for i = 1, 18 do
		loot(materials[(i - 1) % #materials + 1])
	end
	loot("egg")
	return folder, spots
end

return World
