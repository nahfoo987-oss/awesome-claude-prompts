--!strict
-- Draws the sculpted boats, plants, finds and wreck wherever the server left a "Scenery" marker, sways the plants
-- nearby and floats the boats when the sea comes in.
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Kit = require(Shared:WaitForChild("Kit")) :: any
local Meshes = require(Shared:WaitForChild("Meshes"))
local Tide = require(Shared:WaitForChild("Tide")) :: any
local stateRemote = ReplicatedStorage:WaitForChild("State") :: RemoteEvent

local phase, endsAt = "calm", os.clock() + 1
stateRemote.OnClientEvent:Connect(function(state)
	phase = state.phase
	endsAt = os.clock() + state.remaining
end)

local DRAFT = 0.8 -- how deep a boat sits
local NEAR = 110 -- plants further than this stand still
local SWAY = { cypress = 0.012, bush = 0.03, bloom = 0.03, trail = 0.03, trailbloom = 0.03, posy = 0.04, kelp = 0.03, weed = 0.05 }

type Flame = { part: BasePart, size: Vector3, base: CFrame }
type Piece = { model: Model, home: CFrame, sway: number, boat: boolean, lift: number, seed: number, flame: Flame? }
local pieces: { [BasePart]: Piece } = {}

local function draw(item: Instance)
	local marker = item :: BasePart
	local kind = marker:GetAttribute("Kind") :: string
	local scale = (marker:GetAttribute("Scale") :: number?) or 1
	local boat = string.sub(kind, 1, 4) == "boat"
	local from = Meshes.template(kind)
	if not CollectionService:HasTag(marker, "Scenery") or not marker:IsDescendantOf(Workspace) then
		return -- the seabed changed while this was being made
	end
	local home = marker.CFrame
	local model = Instance.new("Model")
	model.Name = kind
	-- a small hidden part at the root keeps the pivot where the plant meets the ground
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Transparency = 1
	root.Size = Vector3.new(0.2, 0.2, 0.2)
	root.CFrame = home
	root.Parent = model
	model.PrimaryPart = root
	local flame: Flame? = nil
	if from then
		for _, limb in from do
			local part = limb.part:Clone() :: BasePart
			local middle = (limb.pivot * limb.rest).Position * scale
			part.Size *= scale
			if part.Material ~= Enum.Material.Neon then
				part.Color = marker.Color -- lights keep their own colour
			end
			part.CFrame = home * CFrame.new(middle)
			part.Parent = model
			if limb.name == "flame" then
				flame = { part = part, size = part.Size, base = part.CFrame * CFrame.new(0, -part.Size.Y / 2, 0) }
			end
		end
	else
		Kit.simple[kind](model, home, scale, marker.Color:ToHex())
	end
	if boat then -- a plain hull to stand on, whatever is drawn
		local hull = Instance.new("Part")
		hull.Name = "Hull"
		hull.Anchored = true
		hull.Transparency = 1
		hull.CanQuery = false
		hull.CastShadow = false
		hull.Size = Vector3.new(3.4, 0.9, 11)
		hull.CFrame = home * CFrame.new(0, 0.5, 0)
		hull.Parent = model
	end
	model.Parent = Workspace
	pieces[marker] = { model = model, home = home, sway = if from then (SWAY :: any)[kind] or 0 else 0, boat = boat, lift = 0, seed = home.X * 0.7 + home.Z * 0.3, flame = flame }
end

local function clear(item: Instance)
	local piece = pieces[item :: BasePart]
	pieces[item :: BasePart] = nil
	if piece then
		piece.model:Destroy()
	end
end

CollectionService:GetInstanceAddedSignal("Scenery"):Connect(draw)
CollectionService:GetInstanceRemovedSignal("Scenery"):Connect(clear)
for _, item in CollectionService:GetTagged("Scenery") do
	task.spawn(draw, item)
end
-- get the later tides' landmarks ready now, so nothing pops in when the sea goes out
task.spawn(function()
	for _, kind in { "wreck", "temple", "guardian", "hand" } do
		Meshes.template(kind)
		task.wait(0.5)
	end
end)

RunService.RenderStepped:Connect(function(dt)
	local t = os.clock()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local eye = camera.CFrame.Position
	local remaining = math.clamp(endsAt - t, 0, Tide.DURATIONS[phase])
	local front, height = Tide.front(phase, remaining), Tide.water(phase, remaining)
	for _, piece in pieces do
		local home = piece.home
		if piece.boat then
			local want = Tide.float(home.Z, front, height, DRAFT)
			if want == 0 and piece.lift < 0.01 then
				continue -- resting on the sand
			end
			piece.lift += (want - piece.lift) * (1 - math.exp(-dt * 2.5))
			local afloat = math.clamp(piece.lift / 3, 0, 1)
			-- level as she lifts, then rock gently
			local _, turn, _ = home:ToOrientation()
			local level = CFrame.new(home.Position) * CFrame.fromOrientation(0, turn, 0)
			local rock = CFrame.Angles(math.sin(t * 0.9 + piece.seed) * 0.03 * afloat, 0, math.sin(t * 1.3 + piece.seed) * 0.05 * afloat)
			local bob = math.sin(t * 0.8) * 0.12 * afloat
			piece.model:PivotTo(CFrame.new(0, piece.lift + bob, 0) * home:Lerp(level, afloat) * rock)
		elseif piece.flame then -- the forge fire leaps and settles
			local f = piece.flame :: Flame
			local h = 1 + 0.1 * math.sin(t * 9) + 0.07 * math.sin(t * 14.3 + 1)
			f.part.Size = Vector3.new(f.size.X * (2 - h), f.size.Y * h, f.size.Z)
			f.part.CFrame = f.base * CFrame.new(0, f.size.Y * h / 2, 0)
		elseif piece.sway > 0 and (home.Position - eye).Magnitude < NEAR then
			local gust = math.sin(t * 1.1 + piece.seed) + 0.5 * math.sin(t * 2.7 + piece.seed * 2)
			piece.model:PivotTo(home * CFrame.Angles(gust * piece.sway * 0.5, 0, gust * piece.sway))
		end
	end
end)
