--!strict
-- Puts the harbour, the light and the seabed together.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Layout = require(ReplicatedStorage.Shared.Layout)
local Kit = require(ReplicatedStorage.Shared.Kit)
local Town = require(script.Parent.Town)
local C, M = Kit.COLOURS, Enum.Material
local part, trim, cyl, egg = Kit.part, Kit.trim, Kit.cyl, Kit.egg

local World = {}

World.SPAWN = Vector3.new(0, 16, -20)

local function at(x: number, y: number, z: number): CFrame
	return CFrame.new(x, y, z)
end

-- invisible walls so nobody walks off the map and loses their haul
local function wall(parent: Instance, sizeX: number, sizeZ: number, x: number, z: number)
	local p = part(parent, Vector3.new(sizeX, 90, sizeZ), CFrame.new(x, 41, z), "000000")
	p.Transparency = 1
	p.CanQuery = false
	p.CastShadow = false
end

local function sky()
	local air = Instance.new("Atmosphere")
	air.Density = 0.28
	air.Offset = 0.1
	air.Color = Color3.fromHex("CFE3EA")
	air.Decay = Color3.fromHex("E9C79A")
	air.Glare = 0.2
	air.Haze = 1.4
	air.Parent = Lighting
	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.35
	bloom.Size = 20
	bloom.Threshold = 1.6
	bloom.Parent = Lighting
	local grade = Instance.new("ColorCorrectionEffect")
	grade.Contrast = 0.08
	grade.Saturation = 0.12
	grade.TintColor = Color3.fromHex("FFF8EC")
	grade.Parent = Lighting
	local rays = Instance.new("SunRaysEffect")
	rays.Intensity = 0.06
	rays.Spread = 0.6
	rays.Parent = Lighting
	Lighting.Brightness = 2.6
	Lighting.EnvironmentDiffuseScale = 0.7
	Lighting.EnvironmentSpecularScale = 0.8
	Lighting.ClockTime = 14
	Lighting.GeographicLatitude = 32
	Lighting.Ambient = Color3.fromHex("6B6256") -- so rooms are never black
	Lighting.OutdoorAmbient = Color3.fromHex("8E93A0")
	local clouds = Instance.new("Clouds")
	clouds.Cover = 0.52
	clouds.Density = 0.5
	clouds.Parent = Workspace.Terrain
end

export type Built = { water: Part, bell: Model, forge: BasePart, dock: BasePart }

function World.build(): Built
	local root = Instance.new("Folder")
	root.Name = "Saltmere"
	root.Parent = Workspace

	sky()
	-- a hidden floor under the sand, in case the terrain is still loading
	part(root, Vector3.new(260, 2, 220), at(0, -2.2, 110), C.sand, M.Sand)
	for _, side in { -1, 1 } do
		wall(root, 1, 220, side * 130, 110)
		wall(root, 30, 1, side * 115, 0)
		wall(root, 1, 80, side * 100, -40)
	end
	wall(root, 260, 1, 0, 220)
	wall(root, 200, 1, 0, -79) -- behind the terrace houses

	local town = Town.build(root)

	local spawnPad = Instance.new("SpawnLocation")
	spawnPad.Anchored = true
	spawnPad.Size = Vector3.new(10, 1, 10)
	-- turned to face the sea
	spawnPad.CFrame = at(World.SPAWN.X, 11.6, World.SPAWN.Z) * CFrame.Angles(0, math.pi, 0)
	spawnPad.Transparency = 1
	spawnPad.CanCollide = false
	spawnPad.Parent = root
	for _, child in spawnPad:GetChildren() do
		child:Destroy()
	end

	-- each player's own screen moves the water, so it stays smooth
	local water = part(root, Vector3.new(1000, 8, 620), at(0, 4, 311), "2A8C97", M.Glass)
	water.Name = "Water"
	water.Transparency = 0.25
	water.Reflectance = 0.12
	water.CanCollide = false
	water.CanQuery = false
	water.CastShadow = false
	for i = 1, 3 do
		local foam = trim(root, Vector3.new(1000, 0.4, 2), at(0, 8, i * 4), "F4FAF7", M.SmoothPlastic)
		foam.Name = "Foam" .. i
		foam.Transparency = 0.1 + i * 0.18
	end

	return { water = water, bell = town.bell, forge = town.forge, dock = town.dock }
end

export type Spot = { part: Part, item: string }

local GLOW: { [string]: string } = {
	driftwood = "FFD9A0", brass = "FFC24A", saltglass = "9FF5EA",
	rope = "FFE3A8", shell = "FFC0AC", tidestone = "B9A4FF", egg = "FFC24A",
}

-- Each find has its own shape. The returned part carries the prompt.
local function find(folder: Instance, item: string, cf: CFrame): Part
	local size = if item == "egg" then Vector3.new(3.4, 4.4, 3.4) else Vector3.new(2.4, 2, 2.4)
	local core = trim(folder, size, cf, GLOW[item])
	core.Transparency = 1
	core.Name = item
	if item == "egg" then
		core:SetAttribute("Kind", "egg")
		core:AddTag("Sculpt")
	end
	if item == "egg" then
		egg(core, Vector3.new(3.2, 4.4, 3.2), cf * CFrame.new(0, 0.6, 0), C.shallow, M.CeramicTiles)
		for i, y in { -0.4, 0.7, 1.7 } do
			egg(core, Vector3.new(3.4 - i * 0.18, 0.4, 3.4 - i * 0.18), cf * CFrame.new(0, y, 0), C.brass, M.Metal)
		end
		for i = 0, 6 do
			egg(core, Vector3.new(1.6, 0.8, 2.6), cf * CFrame.Angles(0, i * 0.9, 0) * CFrame.new(0, -1.2, 1.7), C.leaf, M.Grass)
		end
	elseif item == "driftwood" then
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
	local light = Instance.new("PointLight")
	light.Color = Color3.fromHex(GLOW[item])
	light.Range = 9
	light.Brightness = 1.6
	light.Parent = core
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Color = ColorSequence.new(Color3.fromHex(GLOW[item]))
	sparkle.Size = NumberSequence.new(0.35)
	sparkle.Rate = 5
	sparkle.Lifetime = NumberRange.new(1, 2)
	sparkle.Speed = NumberRange.new(1, 2.5)
	sparkle.LightEmission = 1
	sparkle.Parent = core
	return core
end

local function coral(folder: Instance, cf: CFrame, s: number, random: Random)
	local hex = ({ C.coral, C.coralPale, C.bloom, C.lantern })[random:NextInteger(1, 4)]
	for i = 0, 5 do
		local arm = cf * CFrame.Angles(0, i * 1.05, 0) * CFrame.Angles(0.35 + i % 2 * 0.25, 0, 0)
		cyl(folder, 0.28 * s, 3 * s, arm * CFrame.new(0, 1.4 * s, 0), hex, M.Sandstone).CanCollide = false
		egg(folder, Vector3.new(1, 1, 1) * s, arm * CFrame.new(0, 3 * s, 0), hex, M.Sandstone)
	end
end

-- Three hand-seeded seabed layouts: the same layout number always looks the same.
function World.layout(number: number, materials: { string }): (Folder, { Spot })
	local folder = Instance.new("Folder")
	folder.Name = "Seabed"
	folder.Parent = Workspace
	local terrain = Workspace.Terrain
	-- wipe the last seabed's rocks; the quay and its cliffs start at z = 0
	terrain:FillBlock(CFrame.new(0, 14, 128), Vector3.new(288, 28, 184), M.Air)
	terrain:FillBlock(CFrame.new(0, -6, 128), Vector3.new(288, 12, 184), M.Sand)
	local random = Random.new(number * 101)
	local function somewhere(y: number): CFrame
		return CFrame.new(random:NextNumber(-90, 90), y, random:NextNumber(58, 170))
	end

	local rocks: { Layout.Rock } = {}
	local function rock(x: number, z: number, r: number)
		terrain:FillBall(Vector3.new(x, r * 0.15, z), r, if random:NextInteger(1, 3) == 1 then M.Limestone else M.Rock)
		table.insert(rocks, { x = x, z = z, size = r * 2 })
	end
	for _ = 1, 13 do
		local cf, r = somewhere(0), random:NextNumber(3, 6)
		rock(cf.X, cf.Z, r)
		rock(cf.X + r * 1.1, cf.Z + random:NextNumber(-3, 3), r * 0.75)
		Kit.bush(folder, CFrame.new(cf.X + r * 0.3, r * 0.95, cf.Z - r * 0.3), r * 0.4)
		coral(folder, CFrame.new(cf.X - r - 1, 0, cf.Z - 1), random:NextNumber(0.6, 1.1), random)
	end
	for i = 0, 11 do -- crags close the bay off at both sides
		for _, side in { -1, 1 } do
			rock(side * random:NextNumber(108, 122), 44 + i * 15, random:NextNumber(6, 11))
		end
	end
	for _ = 1, 16 do -- tide pools, thin enough to walk through
		local r = random:NextNumber(4, 10)
		local cf = somewhere(0.06)
		for k = 0, 2 do
			local pool = cyl(folder, r * (1 - k * 0.2), 0.12, cf * CFrame.new(k * r * 0.55, k * 0.01, (k % 2) * r * 0.5), C.shallow, M.Glass)
			pool.Transparency = 0.2
			pool.Reflectance = 0.25
			pool.CanCollide = false
			pool.CastShadow = false
		end
	end
	for _ = 1, 26 do
		local cf = somewhere(0.2) * CFrame.Angles(0, random:NextNumber(0, 6), 0)
		for k = 0, 2 do
			egg(folder, Vector3.new(0.7, 0.3, 3.4), cf * CFrame.Angles(0, k * 0.7, 0) * CFrame.new(0, 0, 1.4), C.leaf, M.Grass)
		end
	end

	-- one landmark each: a wreck, a fallen colonnade with a great compass, a drowned guardian
	local lx, lz = ({ -48, 44, 0 })[number], ({ 105, 100, 132 })[number]
	table.insert(rocks, { x = lx, z = lz, size = 24 })
	if number == 1 then
		local hull = CFrame.new(lx, -0.6, lz) * CFrame.Angles(0, 0.5, 0) * CFrame.Angles(0, 0, 0.14)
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
	elseif number == 2 then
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
			table.insert(rocks, { x = cf.X, z = cf.Z, size = 5 })
		end
		local dial = CFrame.new(lx, 4.5, lz) * CFrame.Angles(0, -2.7, 0) * CFrame.Angles(0.5, 0, 0)
		for _, ring in { { 9, 1.2 }, { 6.4, 0.6 } } do
			Kit.arch(folder, dial, ring[1], ring[2], 1, C.brass, M.Metal)
			Kit.arch(folder, dial * CFrame.Angles(0, 0, math.pi), ring[1], ring[2], 1, C.verdigris, M.Metal)
		end
		for i = 0, 7 do
			trim(folder, Vector3.new(0.7, if i % 2 == 0 then 8.6 else 5.8, 0.5), dial * CFrame.Angles(0, 0, i * math.pi / 4) * CFrame.new(0, 3.6, 0), if i % 2 == 0 then C.brass else C.verdigris, M.Metal)
		end
	else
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

	local spots: { Spot } = {}
	local function loot(item: string)
		local cf = somewhere(1.4)
		for _ = 1, 40 do
			if Layout.clear(cf.X, cf.Z, rocks) then
				break
			end
			cf = somewhere(1.4)
		end
		local core = find(folder, item, cf)
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Take"
		prompt.ObjectText = item
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = core
		table.insert(spots, { part = core, item = item })
	end
	for i = 1, 18 do
		loot(materials[(i - 1) % #materials + 1])
	end
	loot("egg")
	return folder, spots
end

return World
