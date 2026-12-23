--!strict
-- Draws and animates every creature on this player's screen: the wild ones, everyone's helpers, and eggs.
-- The server only moves an invisible part tagged "Sculpt". If the game does not allow meshes made by script
-- (Experience Settings > Security > Allow Mesh / Image APIs), the simple part bodies are used instead.
local AssetService = game:GetService("AssetService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Sculpt = require(Shared:WaitForChild("Sculpt")) :: any
local SimpleBeasts = require(Shared:WaitForChild("Beasts")) :: any
local Tide = require(Shared:WaitForChild("Tide")) :: any
local Sounds = require(Shared:WaitForChild("Sounds")) :: any
local sculpts = Shared:WaitForChild("Sculpts")
local stateRemote = ReplicatedStorage:WaitForChild("State") :: RemoteEvent

type Limb = { part: BasePart, name: string, pivot: CFrame, rest: CFrame }
type Body = { limbs: { Limb }, simple: Model?, folder: Instance }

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
	part.Material = if piece.name == "glow" then Enum.Material.Neon else Enum.Material.SmoothPlastic
	if piece.name == "glow" then
		part.Color = Color3.fromHex("FFC45E")
		local light = Instance.new("PointLight")
		light.Color = Color3.fromHex("FFC873")
		light.Range = 16
		light.Parent = part
	end
	local pivot = CFrame.new(piece.pivot[1], piece.pivot[2], piece.pivot[3])
	return { part = part, name = piece.name, pivot = pivot, rest = pivot:Inverse() * CFrame.new(shape.middle[1], shape.middle[2], shape.middle[3]) }
end

local function template(kind: string): { Limb } | false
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
			warn("Ebb Run: sculpted creatures are off, using simple bodies. Turn on Allow Mesh / Image APIs.", result)
		end
		templates[kind] = (if ok then result else false) :: any
		building[kind] = nil
	end
	return templates[kind] :: any
end

local function make(kind: string): Body?
	local folder = Instance.new("Folder")
	folder.Name = kind
	local from = template(kind)
	if from then
		local limbs = {}
		for _, limb in from do
			local part = limb.part:Clone()
			part.Parent = folder
			table.insert(limbs, { part = part, name = limb.name, pivot = limb.pivot, rest = limb.rest })
		end
		folder.Parent = Workspace
		return { limbs = limbs, folder = folder }
	elseif kind ~= "egg" then
		local simple = SimpleBeasts.make(kind)
		simple.Parent = folder
		folder.Parent = Workspace
		return { limbs = {}, simple = simple, folder = folder }
	end
	return nil
end

-- walk is 0 when standing and 1 at full pace
local function pose(body: Body, cf: CFrame, t: number, walk: number)
	local stride = math.sin(t * 9) * walk
	local breath = math.sin(t * 1.8)
	local lift = CFrame.new(0, math.abs(math.cos(t * 9)) * 0.12 * walk + breath * 0.025, 0)
	if body.simple then
		body.simple:PivotTo(cf * lift)
		return
	end
	for _, limb in body.limbs do
		local turn, at = CFrame.identity, cf * lift
		local name = limb.name
		if name == "body" then
			turn = CFrame.Angles(0, 0, stride * 0.05)
		elseif name == "legA" or name == "legB" then
			turn = CFrame.Angles(stride * (if name == "legA" then 0.45 else -0.45), 0, 0)
			at = cf
		elseif name == "sail" then
			turn = CFrame.Angles(0, 0, breath * 0.07)
		elseif name == "tail" then
			turn = CFrame.Angles(0, math.sin(t * (2 + walk * 4)) * 0.35, 0)
		elseif name == "gills" or name == "arms" then
			turn = CFrame.Angles(math.sin(t * 2.6) * 0.13, 0, 0)
		elseif name == "claws" then
			turn = CFrame.Angles(math.max(0, math.sin(t * 1.1)) * -0.22, 0, 0)
		elseif name == "glow" then
			turn = CFrame.Angles(math.sin(t * 1.5) * 0.12, 0, stride * 0.2)
		end
		limb.part.CFrame = at * limb.pivot * turn * limb.rest
	end
end

-- everything the server owns: helpers and eggs
local owned: { [BasePart]: { body: Body?, cf: CFrame, pace: number } } = {}
local function track(item: Instance)
	local part = item :: BasePart
	local kind = part:GetAttribute("Kind") :: string
	owned[part] = { body = nil, cf = part.CFrame, pace = 0 }
	local body = make(kind)
	local entry = owned[part]
	if not entry then
		if body then
			body.folder:Destroy() -- it left while its body was being made
		end
		return
	end
	entry.body = body
	if body and kind == "egg" then
		for _, child in part:GetChildren() do
			if child:IsA("BasePart") then
				child:Destroy()
			end
		end
	end
end
CollectionService:GetInstanceAddedSignal("Sculpt"):Connect(track)
CollectionService:GetInstanceRemovedSignal("Sculpt"):Connect(function(item)
	local entry = owned[item :: BasePart]
	owned[item :: BasePart] = nil
	if entry and entry.body then
		entry.body.folder:Destroy()
	end
end)
for _, item in CollectionService:GetTagged("Sculpt") do
	task.spawn(track, item)
end

-- wild creatures live on each screen only: they are company, not targets
type Wild = { kind: string, home: Vector3, roam: number, town: boolean, body: Body?, at: Vector3, goal: Vector3, face: number, rest: number, pace: number, call: number }
local wild: { Wild } = {}
local function add(kind: string, x: number, y: number, z: number, roam: number)
	local home = Vector3.new(x, y, z)
	table.insert(wild, { kind = kind, home = home, roam = roam, town = y > 5, at = home, goal = home, face = math.random() * 6, rest = math.random() * 5, pace = 0, call = 4 + math.random() * 12 })
end
add("mudpup", 6, 12.1, -29, 5)
add("bellcrab", 40, 12.1, -14, 4)
add("skimmer", -20, 12.1, -13, 5)
add("lampfin", -45, 12.1, -14, 3)
for _, spot in { { "skimmer", -30, 70 }, { "skimmer", -42, 82 }, { "mudpup", 28, 62 }, { "bellcrab", 50, 95 }, { "bellcrab", -65, 120 }, { "lampfin", 15, 130 }, { "mudpup", -15, 150 }, { "skimmer", 70, 150 } } do
	add(spot[1] :: string, spot[2] :: number, 0.1, spot[3] :: number, 16)
end

local phase, endsAt = "calm", os.clock()
stateRemote.OnClientEvent:Connect(function(state)
	phase = state.phase
	endsAt = os.clock() + state.remaining
end)

local SPEED = { skimmer = 7, bellcrab = 3.5, lampfin = 3, mudpup = 4.5 }
-- the ground under a spot, or nil where something is in the way
local function ground(spot: Vector3, from: number): number?
	local hit = Workspace:Raycast(Vector3.new(spot.X, from + 5, spot.Z), Vector3.new(0, -9, 0))
	if hit and math.abs(hit.Position.Y - from) < 1.4 and hit.Normal.Y > 0.7 then
		return hit.Position.Y
	end
	return nil
end

RunService.RenderStepped:Connect(function(dt)
	local t = os.clock()
	for part, entry in owned do
		if entry.body then
			local before = entry.cf.Position
			-- the server moves helpers ten times a second; ease between those steps
			entry.cf = if part:GetAttribute("Kind") == "egg" then part.CFrame * CFrame.new(0, -1.4, 0) else entry.cf:Lerp(part.CFrame, 1 - math.exp(-dt * 10))
			local pace = math.clamp((entry.cf.Position - before).Magnitude / math.max(dt, 0.001) / 8, 0, 1)
			entry.pace += (pace - entry.pace) * math.min(1, dt * 8)
			pose(entry.body, entry.cf, t, entry.pace)
		end
	end

	local dry = phase == "out" and Tide.front(phase, math.max(0, endsAt - t)) or 0
	for i, w in wild do
		local awake = w.town or w.at.Z < dry - 4
		if not w.body then
			continue
		end
		local body = w.body :: Body
		-- the sand-dwellers dig in before the sea returns
		local parent = if awake then Workspace else nil
		if body.folder.Parent ~= parent then
			body.folder.Parent = parent
		end
		if not awake then
			continue
		end
		local offset = Vector3.new(w.goal.X - w.at.X, 0, w.goal.Z - w.at.Z)
		local moving = offset.Magnitude > 0.5 and w.rest <= 0
		if moving then
			local step = offset.Unit * math.min(offset.Magnitude, (SPEED :: any)[w.kind] * dt)
			local floor = ground(w.at + step + offset.Unit * 1.5, w.at.Y)
			if floor then
				w.at = Vector3.new(w.at.X + step.X, w.at.Y + (floor - w.at.Y) * math.min(1, dt * 8), w.at.Z + step.Z)
				local want = math.atan2(offset.X, offset.Z)
				w.face += math.atan2(math.sin(want - w.face), math.cos(want - w.face)) * math.min(1, dt * 5)
			else
				w.goal, w.rest = w.at, 1
			end
		else
			w.rest -= dt
			if w.rest <= 0 then
				local a, r = math.random() * math.pi * 2, math.sqrt(math.random()) * w.roam
				w.goal = w.home + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
				w.rest = if offset.Magnitude <= 0.5 then 0 else 2 + math.random() * 5
			end
			if (w.goal - w.at).Magnitude < 1 then
				w.rest = 2 + math.random() * 5
			end
		end
		w.pace += ((if moving then 1 else 0) - w.pace) * math.min(1, dt * 6)
		pose(body, CFrame.new(w.at) * CFrame.Angles(0, w.face, 0), t + i * 1.7, w.pace)
		w.call -= dt
		if w.call <= 0 then
			w.call = 9 + math.random() * 16
			local limb = body.limbs[1]
			local mouth = if limb then limb.part else body.simple and body.simple.PrimaryPart
			if mouth then
				Sounds.play(w.kind, mouth)
			end
		end
	end
end)

for _, w in wild do
	w.body = make(w.kind)
end
