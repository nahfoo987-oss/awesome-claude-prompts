--!strict
-- Turns the sculpted shapes in Shared.Sculpts into Roblox meshes, once each, on this player's screen.
-- `template` gives false when the game does not allow meshes made by script
-- (Experience Settings > Security > Allow Mesh / Image APIs); callers then use simple parts.
local AssetService = game:GetService("AssetService")
local Sculpt = require(script.Parent.Sculpt) :: any
local sculpts = script.Parent:WaitForChild("Sculpts")

local Meshes = {}
export type Limb = { part: BasePart, name: string, pivot: CFrame, rest: CFrame }

-- what a piece is made of, by its name; anything else is painted
local LOOK = { ember = Enum.Material.Neon, flame = Enum.Material.Neon, tideglow = Enum.Material.Neon, glow = Enum.Material.Neon, runes = Enum.Material.Neon, gem = Enum.Material.Glass, metal = Enum.Material.Metal }

local templates: { [string]: { Limb } | false } = {}
local building: { [string]: boolean } = {}

local function buildLimb(piece: any): Limb
	local shape = Sculpt.unpack(piece)
	local mesh = AssetService:CreateEditableMesh()
	assert(mesh, "no mesh memory left")
	local verts, normals, colours = {}, {}, {}
	for i, p in shape.positions do
		local n, c = shape.normals[i], shape.colours[i]
		verts[i] = mesh:AddVertex(Vector3.new(p[1], p[2], p[3]))
		normals[i] = mesh:AddNormal(Vector3.new(n[1], n[2], n[3]))
		colours[i] = mesh:AddColor(Color3.new(c[1], c[2], c[3]), 1)
	end
	for i, f in shape.faces do
		local a, b, c = f[1], f[2], f[3]
		local face = mesh:AddTriangle(verts[a], verts[b], verts[c])
		mesh:SetFaceNormals(face, { normals[a], normals[b], normals[c] })
		mesh:SetFaceColors(face, { colours[a], colours[b], colours[c] })
		if i % 1500 == 0 then
			task.wait() -- spread the work so the game never hitches
		end
	end
	local content = Content.fromObject(mesh)
	-- a finished copy is far cheaper to keep than the editable one
	local ok, result, finished = pcall(function()
		return AssetService:CreateDataModelContentAsync(content)
	end)
	local done = ok and result == Enum.CreateContentResult.Success
	local part = AssetService:CreateMeshPartAsync(if done then finished else content, { CollisionFidelity = Enum.CollisionFidelity.Box })
	if done then
		mesh:Destroy()
	end
	part.Name = piece.name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Color = Color3.new(1, 1, 1)
	part.Material = (LOOK :: any)[piece.name] or Enum.Material.SmoothPlastic
	if piece.name == "runes" then
		part.Color = Color3.fromHex("B08CFF")
	elseif piece.name == "tideglow" then
		part.Color = Color3.fromHex("7BF0DC")
	elseif piece.name == "ember" then
		part.Color = Color3.fromHex("FF6A1E")
	elseif piece.name == "flame" then
		part.Color = Color3.fromHex("FFB53D")
	elseif piece.name == "gem" then
		part.Transparency = 0.12
		part.Reflectance = 0.08
	elseif piece.name == "glow" then
		part.Color = Color3.fromHex("FFC45E")
		local light = Instance.new("PointLight")
		light.Color = Color3.fromHex("FFC873")
		light.Range = 16
		light.Parent = part
	end
	local pivot = CFrame.new(piece.pivot[1], piece.pivot[2], piece.pivot[3])
	return { part = part, name = piece.name, pivot = pivot, rest = pivot:Inverse() * CFrame.new(shape.middle[1], shape.middle[2], shape.middle[3]) }
end

function Meshes.template(kind: string): { Limb } | false
	while building[kind] do
		task.wait()
	end
	if templates[kind] == nil then
		building[kind] = true
		local ok, result = pcall(function()
			local limbs = {}
			for _, piece in require(sculpts:WaitForChild(kind)) :: any do
				table.insert(limbs, buildLimb(piece))
			end
			return limbs
		end)
		if not ok then
			warn("Ebb Run: sculpted models are off, using simple shapes. Turn on Allow Mesh / Image APIs.", result)
		end
		templates[kind] = (if ok then result else false) :: any
		building[kind] = nil
	end
	return templates[kind] :: any
end

return Meshes
