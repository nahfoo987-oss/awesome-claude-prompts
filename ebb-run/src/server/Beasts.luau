--!strict
-- Bodies for the four tidal creatures. Each faces +Z and stands on y = 0.
local Kit = require(script.Parent.Kit)
local C, M = Kit.COLOURS, Enum.Material
local trim, egg = Kit.trim, Kit.egg

local Beasts = {}

local SKIN = "2F6E7C"
local BELLY = "E9DCC0"

local function rod(m: Instance, r: number, h: number, cf: CFrame, hex: string, material: Enum.Material?)
	Kit.cyl(m, r, h, cf, hex, material).CanCollide = false
end

local function eyes(m: Instance, cf: CFrame, gap: number, s: number)
	for _, side in { -1, 1 } do
		egg(m, Vector3.new(s, s, s), cf * CFrame.new(side * gap, 0, 0), C.lantern)
		egg(m, Vector3.new(s * 0.55, s * 0.7, s * 0.4), cf * CFrame.new(side * gap, 0, s * 0.38), "14181A")
	end
end

local BUILD: { [string]: (Model) -> () } = {
	skimmer = function(m)
		egg(m, Vector3.new(5.2, 0.8, 2.6), CFrame.new(0, 2.5, 0), SKIN, M.Slate)
		egg(m, Vector3.new(1.5, 1, 3.6), CFrame.new(0, 2.5, 0.6), SKIN, M.Slate)
		egg(m, Vector3.new(1.3, 0.5, 3), CFrame.new(0, 2.2, 0.6), BELLY)
		for i, z in { 0.5, -0.5, -1.4 } do
			local h = ({ 1.6, 2.6, 1.2 })[i]
			Kit.wedge(m, Vector3.new(0.12, h, 1.3), CFrame.new(0, 2.8 + h / 2, z) * CFrame.Angles(0, math.pi, 0), C.terracotta, M.Fabric).CanCollide = false
		end
		for _, p in { { -0.9, 0.6 }, { 0.9, 0.6 }, { 0, -1 } } do
			rod(m, 0.09, 2.4, CFrame.new(p[1], 1.2, p[2]), C.timber, M.Wood)
		end
		eyes(m, CFrame.new(0, 2.7, 2), 0.45, 0.4)
	end,
	bellcrab = function(m)
		egg(m, Vector3.new(3, 1.4, 2.4), CFrame.new(0, 0.9, 0), SKIN, M.Slate)
		rod(m, 1.45, 1, CFrame.new(0, 1.6, -0.1), C.verdigris, M.Metal)
		egg(m, Vector3.new(2.8, 2.6, 2.8), CFrame.new(0, 2.1, -0.1), C.verdigris, M.Metal)
		rod(m, 1.6, 0.3, CFrame.new(0, 1.2, -0.1), C.sand, M.Fabric)
		rod(m, 0.3, 0.6, CFrame.new(0, 3.6, -0.1), C.brass, M.Metal)
		eyes(m, CFrame.new(0, 1.05, 1.25), 0.4, 0.4)
		for _, side in { -1, 1 } do
			egg(m, Vector3.new(0.9, 0.8, 1.4), CFrame.new(side * 1.3, 0.6, 1.4), C.coral, M.Slate)
			for i = 0, 2 do
				rod(m, 0.14, 1.5, CFrame.new(side * 1.8, 0.55, 0.4 - i * 0.7) * CFrame.Angles(0, 0, side * 0.8), C.coral, M.Slate)
			end
		end
	end,
	lampfin = function(m)
		egg(m, Vector3.new(1.3, 2.8, 1.2), CFrame.new(0, 3, 0.1) * CFrame.Angles(0.15, 0, 0), SKIN, M.Slate)
		egg(m, Vector3.new(0.9, 2.6, 0.9), CFrame.new(0, 1.3, -0.1) * CFrame.Angles(-0.3, 0, 0), SKIN, M.Slate)
		for _, side in { -1, 1 } do
			egg(m, Vector3.new(0.18, 1.7, 0.9), CFrame.new(side * 0.8, 3, -0.2) * CFrame.Angles(0.5, 0, side * -0.7), C.terracottaPale, M.Fabric)
		end
		egg(m, Vector3.new(0.2, 1.5, 1), CFrame.new(0, 4.1, -0.6) * CFrame.Angles(-0.4, 0, 0), C.terracottaPale, M.Fabric)
		egg(m, Vector3.new(1, 0.9, 1.5), CFrame.new(0, 4.3, 0.3), SKIN, M.Slate)
		egg(m, Vector3.new(0.6, 2.6, 0.5), CFrame.new(0, 2.3, 0.35), BELLY)
		egg(m, Vector3.new(2.2, 0.25, 1.2), CFrame.new(0, 0.2, -0.6), C.terracottaPale, M.Fabric)
		eyes(m, CFrame.new(0, 4.4, 0.75), 0.38, 0.36)
		rod(m, 0.08, 1.4, CFrame.new(0, 5.2, 0.2) * CFrame.Angles(0.5, 0, 0), C.timber, M.Wood)
		rod(m, 0.08, 1.1, CFrame.new(0, 5.8, 1) * CFrame.Angles(1.5, 0, 0), C.timber, M.Wood)
		local lantern = egg(m, Vector3.new(0.7, 1, 0.7), CFrame.new(0, 5.2, 1.6), C.lantern, M.Neon)
		local light = Instance.new("PointLight")
		light.Color = Color3.fromHex("FFC873")
		light.Range = 14
		light.Parent = lantern
	end,
	mudpup = function(m)
		egg(m, Vector3.new(2.2, 1.7, 3), CFrame.new(0, 1.1, -0.3), SKIN, M.Slate)
		egg(m, Vector3.new(2.1, 1.5, 1.6), CFrame.new(0, 1.3, 1.4), SKIN, M.Slate)
		egg(m, Vector3.new(1.8, 0.7, 1.4), CFrame.new(0, 0.9, 1.5), BELLY)
		egg(m, Vector3.new(1.8, 0.8, 2.2), CFrame.new(0, 1.8, -0.5), C.moss, M.Grass)
		egg(m, Vector3.new(0.5, 0.9, 1.6), CFrame.new(0, 1.6, -2.1) * CFrame.Angles(0.6, 0, 0), C.tile, M.Slate)
		eyes(m, CFrame.new(0, 1.7, 1.95), 0.6, 0.42)
		for _, side in { -1, 1 } do
			for i = -1, 1 do
				rod(m, 0.12, 1.3, CFrame.new(side * 1.2, 1.6 + i * 0.3, 1) * CFrame.Angles(0, 0, side * (-0.9 - i * -0.4)), C.coral, M.Sandstone)
			end
			for _, z in { 0.8, -1.2 } do
				egg(m, Vector3.new(0.8, 0.8, 1), CFrame.new(side * 1, 0.35, z), SKIN, M.Slate)
			end
		end
	end,
}

function Beasts.make(id: string): Model
	local model = Instance.new("Model")
	model.Name = id
	local root = trim(model, Vector3.new(1, 1, 1), CFrame.new(), SKIN)
	root.Transparency = 1
	model.PrimaryPart = root
	BUILD[id](model)
	return model
end

return Beasts
