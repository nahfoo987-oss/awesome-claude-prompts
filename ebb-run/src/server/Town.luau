--!strict
-- Saltmere Harbour: plaster, terracotta and tile above a dark high-water line.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Kit = require(ReplicatedStorage.Shared.Kit)
local C, M = Kit.COLOURS, Enum.Material
local part, trim, cyl, egg = Kit.part, Kit.trim, Kit.cyl, Kit.egg

local Town = {}

local TOP = 12 -- quay surface
local LINE = 8 -- high water: every wall and post is dark below this
local UPPER = 21 -- second terrace

local function at(x: number, y: number, z: number, turn: number?): CFrame
	return CFrame.new(x, y, z) * CFrame.Angles(0, turn or 0, 0)
end

type Hill = { x: number, y: number, z: number, r: number, rock: boolean }
local HILLS: { Hill } = {
	{ x = -95, y = -22, z = -150, r = 78, rock = false }, { x = -20, y = -38, z = -165, r = 92, rock = false },
	{ x = 60, y = -26, z = -160, r = 86, rock = false }, { x = 135, y = -8, z = -120, r = 58, rock = true },
	{ x = -160, y = -8, z = -100, r = 58, rock = true }, { x = 152, y = -6, z = -48, r = 44, rock = true },
	{ x = -152, y = -8, z = -46, r = 44, rock = true },
}

local function hillTop(x: number, z: number): number
	local best = 0
	for _, h in HILLS do
		local inside = h.r ^ 2 - (x - h.x) ^ 2 - (z - h.z) ^ 2
		if inside > 0 then
			best = math.max(best, h.y + math.sqrt(inside))
		end
	end
	return best
end

local function land(root: Instance)
	local terrain = Workspace.Terrain
	terrain:SetMaterialColor(M.Sand, Color3.fromHex("CDB48A"))
	terrain:SetMaterialColor(M.Rock, Color3.fromHex("8E8471"))
	terrain:SetMaterialColor(M.Grass, Color3.fromHex("7C8F4C"))
	terrain:SetMaterialColor(M.Limestone, Color3.fromHex("B7A98B"))
	terrain:FillBlock(CFrame.new(0, -6, 312), Vector3.new(1000, 12, 624), M.Sand)
	for _, h in HILLS do
		local centre = Vector3.new(h.x, h.y, h.z)
		terrain:FillBall(centre, h.r, if h.rock then M.Limestone else M.Grass)
	end
	-- crags on the hillside and sea stacks on the horizon
	local random = Random.new(7)
	for i = 1, 16 do
		local x, z = random:NextNumber(-150, 130), random:NextNumber(-150, -102)
		Kit.place(root, ({ "rocka", "craga", "rockb", "rockc" })[i % 4 + 1], at(x, hillTop(x, z) - 3, z, i * 1.7), random:NextNumber(5, 10))
	end
	for i, s in { { -210, 330, 26 }, { -178, 372, 17 }, { 190, 400, 30 }, { 232, 350, 18 }, { 150, 460, 16 } } do
		local kind = if i == 3 then "seaarch" elseif i % 2 == 0 then "cragb" else "craga"
		Kit.place(root, kind, at(s[1], -1, s[2], if i == 3 then 0.45 else i * 1.9), s[3])
	end
	-- broken cliffs in front of the two headlands
	for _, side in { -1, 1 } do
		for i, c in { { 118, -8, 13 }, { 130, 6, 17 }, { 148, 12, 21 }, { 112, -30, 9 } } do
			Kit.place(root, if i % 2 == 0 then "cragb" else "craga", at(side * c[1], -1, c[2], i * 2.3 + side), c[3])
		end
	end
end

local function quay(root: Instance)
	part(root, Vector3.new(200, TOP, 80), at(0, TOP / 2 - 0.2, -40.2), C.stone, M.Cobblestone)
	part(root, Vector3.new(200, 0.6, 80), at(0, TOP - 0.3, -40), "D8CBAE", M.Pavement)
	part(root, Vector3.new(200.6, 1.2, 2.2), at(0, TOP + 0.1, -0.6), C.stone, M.Limestone)
	-- everything the sea touches is dark, with weed at the line
	part(root, Vector3.new(200.4, LINE, 0.8), at(0, LINE / 2, 0.2), C.tide, M.Slate)
	trim(root, Vector3.new(200.4, 0.5, 1), at(0, LINE, 0.25), C.moss, M.Grass)
	local random = Random.new(3)
	for i = 0, 110 do -- weed hanging from the line, barnacles lower down
		local x = -98 + i * 1.78
		local long = random:NextNumber(1, 4)
		if i % 2 == 1 then
			Kit.place(root, "weed", at(x, LINE + 0.1, 0.6), 0.7 + long * 0.16)
		end
		if i % 2 == 0 then
			local s = random:NextNumber(0.4, 1)
			egg(root, Vector3.new(s, s, 0.5), at(x + 0.6, random:NextNumber(0.5, 5), 0.65), "B9AE97", M.Slate)
		end
	end
	for i = 0, 9 do -- buttresses and mooring posts
		local x = -90 + i * 20
		part(root, Vector3.new(4, LINE, 2.4), at(x, LINE / 2, 1), C.tide, M.Slate)
		part(root, Vector3.new(3.8, TOP - LINE, 2), at(x, (TOP + LINE) / 2, 0.8), C.stone, M.Limestone)
		cyl(root, 0.7, 2, at(x + 6, TOP + 1.2, -2), C.iron, M.Metal)
		cyl(root, 1, 0.4, at(x + 6, TOP + 2.3, -2), C.iron, M.Metal)
	end
	for _, x in { -58, 38 } do -- storm drains
		Kit.arch(root, at(x, 3, 0.8), 3, 1, 0.8, C.stoneDark, M.Limestone)
		trim(root, Vector3.new(5.4, 4, 0.3), at(x, 2, 0.75), "15181A")
		trim(root, Vector3.new(4, 1.8, 0.3), at(x, 4.6, 0.75), "15181A")
	end
	-- upper terrace with a stair on each side of the square
	part(root, Vector3.new(200, UPPER - TOP, 30), at(0, (UPPER + TOP) / 2, -65), C.stone, M.Cobblestone)
	part(root, Vector3.new(200, 0.8, 1.6), at(0, UPPER + 0.2, -50.4), C.stone, M.Limestone)
	for _, x in { -8, 40 } do
		for i = 0, 8 do
			part(root, Vector3.new(8, i + 1, 1.4), at(x, TOP + (i + 1) / 2, -37.5 - i * 1.4), C.stone, M.Limestone)
		end
	end
	-- the square: a tiled compass rose
	cyl(root, 11, 0.3, at(0, TOP + 0.02, -23), C.stoneDark, M.Cobblestone)
	cyl(root, 9.8, 0.3, at(0, TOP + 0.06, -23), C.plaster, M.CeramicTiles)
	for i = 0, 7 do
		local long = if i % 2 == 0 then 8.6 else 5.6
		trim(root, Vector3.new(1.3, 0.3, long), at(0, TOP + 0.1, -23, i * math.pi / 4) * CFrame.new(0, 0, long / 2), if i % 2 == 0 then C.tile else C.terracotta, M.CeramicTiles)
	end
end

local function tower(root: Instance): Model
	local f = at(-30, TOP, -42)
	part(root, Vector3.new(15, 4, 15), f * CFrame.new(0, 2, 0), C.stone, M.Limestone)
	part(root, Vector3.new(12, 40, 12), f * CFrame.new(0, 20, 0), C.plaster, M.Plaster)
	for _, y in { 14, 27, 40 } do
		part(root, Vector3.new(13.6, 1, 13.6), f * CFrame.new(0, y, 0), C.stone, M.Limestone)
	end
	for side = 0, 3 do
		local face = f * CFrame.Angles(0, side * math.pi / 2, 0) * CFrame.new(0, 0, 6.05)
		-- tiled panels
		for _, y in { 20.5, 33.5 } do
			trim(root, Vector3.new(6.6, 10, 0.3), face * CFrame.new(0, y, 0), C.brass, M.Metal)
			trim(root, Vector3.new(6, 9.4, 0.4), face * CFrame.new(0, y, 0), C.tile, M.CeramicTiles)
			for k = -1, 1 do
				trim(root, Vector3.new(2, 2, 0.5), face * CFrame.new(0, y + k * 2.9, 0) * CFrame.Angles(0, 0, math.pi / 4), if k == 0 then C.lantern else C.plaster, M.CeramicTiles)
			end
		end
		for _, x in { -5.4, 5.4 } do
			trim(root, Vector3.new(1.4, 40, 0.5), face * CFrame.new(x, 20, 0), C.stone, M.Limestone)
		end
		-- open belfry
		part(root, Vector3.new(2.6, 12, 2.6), f * CFrame.Angles(0, side * math.pi / 2, 0) * CFrame.new(4.7, 46.5, 4.7), C.plaster, M.Plaster)
		Kit.arch(root, face * CFrame.new(0, 48.5, -1.2), 3.8, 1.2, 2.2, C.stone, M.Limestone)
		trim(root, Vector3.new(7, 0.5, 0.5), face * CFrame.new(0, 43, -0.8), C.brass, M.Metal)
	end
	part(root, Vector3.new(14, 1.4, 14), f * CFrame.new(0, 53.2, 0), C.stone, M.Limestone)
	cyl(root, 5.8, 2.4, f * CFrame.new(0, 55, 0), C.plaster, M.Plaster)
	egg(root, Vector3.new(12.4, 13, 12.4), f * CFrame.new(0, 56, 0), C.tile, M.CeramicTiles)
	for i = 0, 3 do -- brass ribs over the dome
		Kit.arch(root, f * CFrame.new(0, 56, 0) * CFrame.Angles(0, i * math.pi / 4, 0), 6.25, 0.35, 0.5, C.brass, M.Metal)
	end
	cyl(root, 0.35, 6, f * CFrame.new(0, 65, 0), C.brass, M.Metal)
	egg(root, Vector3.new(2, 2, 2), f * CFrame.new(0, 64, 0), C.brass, M.Metal)
	-- weather vane in the shape of a wave
	trim(root, Vector3.new(4.5, 0.4, 0.3), f * CFrame.new(0.6, 67.4, 0), C.brass, M.Metal)
	Kit.arch(root, f * CFrame.new(1.6, 67.6, 0), 1.2, 0.4, 0.3, C.brass, M.Metal)
	Kit.door(root, f * CFrame.new(0, 0, 7.55), C.tile)

	-- the bell swings from its top
	local bell = Instance.new("Model")
	bell.Name = "Bell"
	local pivot = trim(bell, Vector3.new(1, 1, 1), f * CFrame.new(0, 51.6, 0), C.iron, M.Metal)
	bell.PrimaryPart = pivot
	for _, ring in { { 0.5, 1.4, -1 }, { 1.7, 1.2, -2 }, { 2.1, 2.2, -3.6 }, { 2.5, 1.4, -5.2 }, { 3.1, 0.8, -6.2 } } do
		local p = cyl(bell, ring[1], ring[2], pivot.CFrame * CFrame.new(0, ring[3], 0), C.brass, M.Metal)
		p.CanCollide = false
	end
	egg(bell, Vector3.new(1.2, 1.4, 1.2), pivot.CFrame * CFrame.new(0, -7, 0), C.iron, M.Metal)
	bell.Parent = root
	return bell
end

-- something to bump into that is drawn by a sculpted mesh
local function hidden(root: Instance, size: Vector3, cf: CFrame): Part
	local p = part(root, size, cf, C.stone)
	p.Transparency = 1
	p.CastShadow = false
	return p
end

local function forge(root: Instance): Part
	local f = at(26, TOP, -15)
	part(root, Vector3.new(20, 0.5, 14), f * CFrame.new(0, 0.2, 0), C.stoneDark, M.Cobblestone)
	part(root, Vector3.new(20, 12, 1.6), f * CFrame.new(0, 6, -6.4), C.stone, M.Cobblestone)
	part(root, Vector3.new(1.6, 12, 9), f * CFrame.new(9.2, 6, -2), C.plaster, M.Plaster)
	for _, x in { -9, 0, 9 } do
		part(root, Vector3.new(1.3, 12, 1.3), f * CFrame.new(x, 6, 6), C.timber, M.Wood)
		trim(root, Vector3.new(0.8, 4, 0.8), f * CFrame.new(x + 1.4, 10.4, 6) * CFrame.Angles(0, 0, -0.8), C.timber, M.Wood)
	end
	part(root, Vector3.new(21, 1.2, 1.2), f * CFrame.new(0, 12, 6), C.timber, M.Wood)
	Kit.gable(root, f * CFrame.new(0, 12.4, 0), 20, 13, 4.5, C.plaster, C.terracotta)
	-- the hearth: a copper scallop hood on stone sea-snails. The hidden block keeps its name, sound and light.
	Kit.place(root, "hearth", f * CFrame.new(-1, 0.45, -3.6), 1)
	local hearth = hidden(root, Vector3.new(8.7, 4, 4.7), f * CFrame.new(-1, 2.2, -3.5))
	hearth.Name = "Forge"
	hidden(root, Vector3.new(8.4, 6, 2.6), f * CFrame.new(-1, 8, -4.4))
	part(root, Vector3.new(4, 11.5, 3.4), f * CFrame.new(-1, 18.2, -4.4), C.stone, M.Cobblestone)
	part(root, Vector3.new(5, 0.9, 4.4), f * CFrame.new(-1, 24, -4.4), C.terracotta, M.Slate)
	local fire = Instance.new("PointLight")
	fire.Color = Color3.fromHex("FF9A4A")
	fire.Range = 26
	fire.Brightness = 2.5
	local coals = trim(root, Vector3.new(4, 0.4, 2), f * CFrame.new(-1, 5.4, -2.6), C.ember)
	coals.Transparency = 1
	fire.Parent = coals
	local sparks = Instance.new("ParticleEmitter")
	sparks.Color = ColorSequence.new(Color3.fromHex("FFB55A"))
	sparks.Size = NumberSequence.new(0.14)
	sparks.Rate = 7
	sparks.Lifetime = NumberRange.new(0.8, 1.6)
	sparks.Speed = NumberRange.new(2, 4)
	sparks.LightEmission = 1
	sparks.Parent = coals
	local smoke = Instance.new("Smoke")
	smoke.Color = Color3.fromHex("B9B2A6")
	smoke.Opacity = 0.08
	smoke.RiseVelocity = 5
	smoke.Size = 3
	smoke.Parent = part(root, Vector3.new(1, 1, 1), f * CFrame.new(-1, 24.2, -4.4), C.iron)
	-- anvil, then bellows, quench tub, bench and tools. Hidden boxes match `anvil` and `smithy` in art/sculpt.py
	Kit.place(root, "anvil", f * CFrame.new(4.2, 0.45, 1.8), 1)
	hidden(root, Vector3.new(2.6, 3.5, 2.6), f * CFrame.new(4.2, 2.2, 1.8))
	Kit.place(root, "smithy", f * CFrame.new(0, 0.45, 0), 1)
	hidden(root, Vector3.new(3.4, 4, 2.2), f * CFrame.new(-7.6, 2.4, -3.9))
	hidden(root, Vector3.new(2.2, 2.4, 2.2), f * CFrame.new(4.75, 1.6, -3.9))
	hidden(root, Vector3.new(1.7, 3.2, 5.4), f * CFrame.new(7.6, 2, -1.9))
	-- a scallop sign, so it reads as the maker's place from the dock
	trim(root, Vector3.new(0.4, 0.4, 3), f * CFrame.new(-9, 9.4, 7.6), C.iron, M.Metal)
	Kit.place(root, "shellsign", f * CFrame.new(-9, 9.3, 8.5) * CFrame.Angles(0, math.pi / 2, 0), 1)
	Kit.barrel(root, f * CFrame.new(-8, 0.4, 3))
	Kit.barrel(root, f * CFrame.new(-8.1, 0.4, 0.4))
	Kit.crate(root, f * CFrame.new(7.4, 0.4, 3.6), 2.4)
	Kit.lamp(root, f * CFrame.new(9, 9.4, 7), 18)
	return hearth
end

local function dock(root: Instance): Part
	local bank = part(root, Vector3.new(14, 1, 24), at(0, TOP - 0.5, 12), C.timber, M.WoodPlanks)
	bank.Name = "Dock"
	local random = Random.new(5)
	for i = 0, 11 do
		trim(root, Vector3.new(14.6 + random:NextNumber(0, 0.8), 0.3, 1.75), at(random:NextNumber(-0.2, 0.2), TOP + 0.03, 1 + i * 2, random:NextNumber(-0.015, 0.015)), if i % 3 == 0 then C.timber else C.timberPale, M.WoodPlanks)
	end
	for _, x in { -6.6, 6.6 } do
		for z = 3, 23, 5 do
			cyl(root, 0.95, LINE, at(x, LINE / 2, z), C.tide, M.Wood)
			cyl(root, 0.8, TOP + 2.6 - LINE, at(x, (LINE + TOP + 2.6) / 2, z), C.timber, M.Wood)
			cyl(root, 1.02, 0.45, at(x, LINE, z), C.moss, M.Grass)
			cyl(root, 0.95, 0.5, at(x, TOP + 1.4, z), C.sand, M.Fabric)
			if z < 23 then
				trim(root, Vector3.new(0.6, 0.6, 7.4), at(x, 5, z + 2.5) * CFrame.Angles(if x > 0 then 0.85 else -0.85, 0, 0), C.timber, M.Wood)
				trim(root, Vector3.new(0.25, 0.25, 5), at(x, TOP + 1.3, z + 2.5), C.sand, M.Fabric)
			end
		end
	end
	-- ramp down to the sand
	local rise, run = TOP, 30
	local slope = math.atan2(rise, run)
	local length = math.sqrt(rise * rise + run * run)
	local ramp = at(0, rise / 2 - 0.5, 24 + run / 2) * CFrame.Angles(slope, 0, 0)
	part(root, Vector3.new(10, 1, length), ramp, C.timberPale, M.WoodPlanks)
	for i = 0, 9 do
		trim(root, Vector3.new(10, 0.25, 0.5), ramp * CFrame.new(0, 0.55, -length / 2 + 2 + i * 3.1), C.timber, M.Wood)
	end
	for _, x in { -5, 5 } do
		trim(root, Vector3.new(0.6, 0.8, length), ramp * CFrame.new(x, 0.6, 0), C.timber, M.Wood)
		for _, z in { 32, 41 } do
			local y = TOP - (z - 24) * rise / run
			cyl(root, 0.7, y, at(x, y / 2 - 0.5, z), C.tide, M.Wood)
		end
	end
	-- cargo crane with a lantern, the far mark to run for
	part(root, Vector3.new(1.4, 15, 1.4), at(-6, TOP + 7.5, 21), C.timber, M.Wood)
	part(root, Vector3.new(1.1, 1.1, 11), at(-6, TOP + 14.6, 24), C.timber, M.Wood)
	trim(root, Vector3.new(0.8, 0.8, 6), at(-6, TOP + 12.6, 23.2) * CFrame.Angles(-0.8, 0, 0), C.timber, M.Wood)
	trim(root, Vector3.new(0.2, 3, 0.2), at(-6, TOP + 12.6, 28.6), C.sand, M.Fabric)
	Kit.lamp(root, at(-6, TOP + 10.4, 28.6), 40)
	Kit.crate(root, at(5, TOP + 0.1, 4, 0.2), 2.6)
	Kit.crate(root, at(4.8, TOP + 2.7, 4.2, 0.6), 1.8)
	Kit.barrel(root, at(-5, TOP + 0.1, 5))
	Kit.barrel(root, at(-4.6, TOP + 0.1, 8))
	for i = 0, 3 do
		cyl(root, 1.3 - i * 0.1, 0.35, at(5, TOP + 0.3 + i * 0.33, 19), C.sand, M.Fabric)
	end
	Kit.boat(root, at(-24, 0, 15, 0.5) * CFrame.Angles(0, 0, 0.2), "boat")
	Kit.boat(root, at(27, 0, 14, -1.1) * CFrame.Angles(0, 0, -0.18), "boatred")
	Kit.boat(root, at(-52, 0, 20, 0.95) * CFrame.Angles(0, 0, -0.16), "boatsail")
	Kit.boat(root, at(62, 0, 18, 0.35) * CFrame.Angles(0, 0, 0.17), "boat")
	return bank
end

local function homes(root: Instance)
	local house = Kit.house
	house(root, at(-60, TOP, -24, 0.08), { w = 20, d = 14, h = 16, balcony = true, wall = C.plasterWarm, open = true })
	house(root, at(-85, TOP, -26, -0.05), { w = 17, d = 14, h = 11, awning = C.terracotta, shutter = "4C6E86", open = true })
	house(root, at(58, TOP, -26, -0.08), { w = 20, d = 14, h = 17, balcony = true, shutter = "4C6E86", open = true })
	house(root, at(84, TOP, -24, 0.06), { w = 17, d = 13, h = 11, awning = C.tile, wall = C.plasterRose, open = true })
	house(root, at(-80, UPPER, -66), { w = 18, d = 13, h = 15, wall = C.plasterRose })
	house(root, at(-56, UPPER, -68), { w = 15, d = 13, h = 11 })
	house(root, at(-8, UPPER, -67), { w = 18, d = 13, h = 12, awning = C.tile, wall = C.plasterWarm, open = true })
	house(root, at(14, UPPER, -66), { w = 14, d = 13, h = 17, open = true })
	house(root, at(38, UPPER, -68), { w = 17, d = 13, h = 12, wall = C.plasterRose })
	house(root, at(60, UPPER, -66), { w = 16, d = 13, h = 17, shutter = "4C6E86", balcony = true, open = true })
	house(root, at(83, UPPER, -67), { w = 18, d = 13, h = 12, wall = C.plasterWarm })
	-- the town climbs the hill behind; nobody goes there yet
	local random = Random.new(12)
	local walls = { C.plaster, C.plasterWarm, C.plasterRose }
	for row = 0, 2 do
		for i = 0, 6 do
			local x = -96 + i * 31 + row * 11 + random:NextNumber(-4, 4)
			local z = -96 - row * 17 + random:NextNumber(-2, 2)
			house(root, at(x, hillTop(x, z + 5) - 3, z, random:NextNumber(-0.25, 0.25)), { w = random:NextNumber(12, 17), d = 11, h = random:NextNumber(11, 17), wall = walls[random:NextInteger(1, 3)], far = true })
		end
		for _ = 1, 7 do
			local x, z = random:NextNumber(-110, 115), -88 - row * 17
			Kit.cypress(root, at(x, hillTop(x, z) - 1, z), random:NextNumber(12, 20), true)
		end
	end
end

local function dressing(root: Instance)
	for _, p in { { -46, -9 }, { -72, -10 }, { 44, -8 }, { 71, -9 }, { -15, -36 }, { 14, -36 } } do
		cyl(root, 1.7, 1.8, at(p[1], TOP + 0.9, p[2]), C.terracotta, M.Slate)
		cyl(root, 2, 0.5, at(p[1], TOP + 1.8, p[2]), C.terracottaPale, M.Slate)
		Kit.bush(root, at(p[1], TOP + 1.9, p[2]), 2.8, true)
	end
	for _, x in { -94, -44, 28, 48, 95 } do
		Kit.cypress(root, at(x, UPPER, -56), 17)
	end
	for i = 0, 12 do -- flowers spill over the terrace wall
		local x = -92 + i * 15.5
		if math.abs(x + 8) > 6 and math.abs(x - 40) > 6 then
			Kit.bush(root, at(x, UPPER - 1, -49.6), 3.4, i % 2 == 0)
			Kit.trail(root, at(x + 1, UPPER - 1, -49.4), 5 + i % 3 * 1.5, i % 2 == 0)
		end
	end
	for _, x in { -78, -52, -14, 14, 46, 74 } do -- lamp posts along the front
		cyl(root, 0.35, 8, at(x, TOP + 4, -4), C.iron, M.Metal)
		cyl(root, 0.8, 0.8, at(x, TOP + 0.6, -4), C.iron, M.Metal)
		Kit.lamp(root, at(x, TOP + 9, -4), 22)
	end
	-- drying nets and fish racks
	for _, x in { -36, 40 } do
		for _, dx in { -4, 4 } do
			cyl(root, 0.3, 7, at(x + dx, TOP + 3.5, -6), C.timber, M.Wood)
		end
		trim(root, Vector3.new(8.4, 0.3, 0.3), at(x, TOP + 6.8, -6), C.timber, M.Wood)
		for i = 0, 6 do
			trim(root, Vector3.new(0.12, 4.6, 0.12), at(x - 3.6 + i * 1.2, TOP + 4.4, -6), C.sand, M.Fabric)
		end
		for i = 0, 3 do
			trim(root, Vector3.new(7.4, 0.12, 0.12), at(x, TOP + 2.6 + i * 1.2, -6), C.sand, M.Fabric)
		end
	end
	Kit.crate(root, at(-41, TOP, -6), 2.6)
	Kit.barrel(root, at(46, TOP, -10))
	-- strings of pennants from the tower to the forge
	for i = 1, 15 do
		local t = i / 16
		local y = TOP + 20 - math.sin(t * math.pi) * 5
		local line = at(-24 + t * 40, y, -36 + t * 26, -0.576)
		local dip = math.atan2(-math.cos(t * math.pi) * 5 * math.pi, 47.7)
		trim(root, Vector3.new(3.1, 0.12, 0.12), line * CFrame.Angles(0, 0, dip), C.sand, M.Fabric)
		-- a pointed pennant from two wedges
		for _, side in { -1, 1 } do
			local half = Kit.wedge(root, Vector3.new(0.12, 1.7, 0.7), line * CFrame.new(side * 0.35, -0.9, 0) * CFrame.Angles(0, side * -math.pi / 2, 0) * CFrame.Angles(math.pi, 0, 0), ({ C.terracotta, C.lantern, C.tile })[i % 3 + 1], M.Fabric)
			half.CanCollide = false
			half.CastShadow = false
		end
	end
end

function Town.build(root: Instance): { bell: Model, forge: BasePart, dock: BasePart }
	land(root)
	quay(root)
	homes(root)
	dressing(root)
	return { bell = tower(root), forge = forge(root), dock = dock(root) }
end

return Town
