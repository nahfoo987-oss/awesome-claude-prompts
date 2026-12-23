--!strict
local DataStoreService = game:GetService("DataStoreService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Tide = require(ReplicatedStorage.Shared.Tide)
local Run = require(ReplicatedStorage.Shared.Run)
local Forge = require(ReplicatedStorage.Shared.Forge)
local Items = require(ReplicatedStorage.Shared.Items)
local Creatures = require(ReplicatedStorage.Shared.Creatures)
local Profile = require(ReplicatedStorage.Shared.Profile)
local World = require(script.Parent.World)

local FORGE_REACH = 20
local CREATURE_COLOURS: { [string]: string } = {
	skimmer = "5FC7C0", bellcrab = "D9826A", lampfin = "F2B441", mudpup = "8C7A62",
}

local craftRemote = Instance.new("RemoteEvent")
craftRemote.Name = "Craft"
craftRemote.Parent = ReplicatedStorage
local stateRemote = Instance.new("RemoteEvent")
stateRemote.Name = "State"
stateRemote.Parent = ReplicatedStorage

local store: any
local opened, result = pcall(function()
	return DataStoreService:GetDataStore("EbbRunV1")
end)
if opened then
	store = result
else
	-- unpublished place: play works, nothing is saved
	store = { GetAsync = function() error("no data store") end }
	warn("Ebb Run: saving is off:", result)
end

type Session = { run: any, profile: any, canSave: boolean, helper: Part? }
local sessions: { [Player]: Session } = {}

local town = World.build()
local bellHome = town.bell.CFrame
local seabed: Folder? = nil
local spots: { any } = {}
local builtEbb = 0
local started = os.clock()

local function now()
	return Tide.at(os.clock() - started)
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function send(player: Player)
	local session = sessions[player]
	local tide = now()
	if not session then
		-- still loading: show the tide straight away
		stateRemote:FireClient(player, { phase = tide.phase, remaining = tide.remaining, loading = true })
		return
	end
	stateRemote:FireClient(player, {
		phase = tide.phase,
		remaining = tide.remaining,
		carried = session.run.carried,
		banked = session.run.banked,
		-- the screen shows the latest few, so send only those
		items = table.move(session.profile.items, math.max(1, #session.profile.items - 7), #session.profile.items, 1, {}),
		creatures = session.profile.creatures,
		saving = session.canSave,
	})
end

local function take(player: Player, spot: any)
	local session, root = sessions[player], rootOf(player)
	local index = table.find(spots, spot)
	if not session or not root or not index then
		return
	end
	-- the prompt allows 10 studs to the surface; measure from the server's own positions
	local distance = (root.Position - spot.part.Position).Magnitude - spot.part.Size.X / 2
	if Run.pickup(session.run, spot.item, now().phase, distance) then
		table.remove(spots, index)
		spot.part:Destroy()
		send(player)
	end
end

local function rebuild(layout: number)
	if seabed then
		seabed:Destroy()
	end
	seabed, spots = World.layout(layout, Items.materials)
	for _, spot in spots do
		local prompt = spot.part:FindFirstChildOfClass("ProximityPrompt") :: ProximityPrompt
		prompt.Triggered:Connect(function(player)
			take(player, spot)
		end)
	end
end

-- saves for one user run one at a time, and a rejoin waits for them
local pending: { [number]: number } = {}
local writing: { [number]: boolean } = {}

local function save(player: Player)
	local session = sessions[player]
	if not session or not session.canSave then
		return
	end
	local id = player.UserId
	pending[id] = (pending[id] or 0) + 1
	while writing[id] do
		task.wait()
	end
	writing[id] = true
	if not Profile.save(store, id, session.profile, session.canSave) then
		warn("Ebb Run: save failed or was out of date for user", id)
	end
	writing[id] = nil
	pending[id] -= 1
end

local function join(player: Player)
	send(player)
	while (pending[player.UserId] or 0) > 0 do
		task.wait()
	end
	local profile, canSave = Profile.load(store, player.UserId, function()
		task.wait(2)
	end)
	if not canSave then
		warn("Ebb Run: could not load user", player.UserId, "- this session will not be saved")
	end
	if not player.Parent then
		return
	end
	local run = Run.new()
	run.banked = profile.banked
	sessions[player] = { run = run, profile = profile, canSave = canSave }
	player.CharacterAdded:Connect(function()
		-- dying on the flat loses what you carried, like the tide would
		Run.wash(run)
	end)
	send(player)
end

local function leave(player: Player)
	save(player)
	local session = sessions[player]
	if session and session.helper then
		session.helper:Destroy()
	end
	sessions[player] = nil
end

Players.PlayerAdded:Connect(join)
Players.PlayerRemoving:Connect(leave)
for _, player in Players:GetPlayers() do
	task.spawn(join, player)
end
game:BindToClose(function()
	for player in sessions do
		save(player)
	end
end)

craftRemote.OnServerEvent:Connect(function(player, recipeId)
	local session, root = sessions[player], rootOf(player)
	if not session or not root or type(recipeId) ~= "string" then
		return
	end
	if (root.Position - town.forge.Position).Magnitude > FORGE_REACH then
		return
	end
	local item = Forge.craft(session.run.banked, recipeId, player.UserId, player.DisplayName, os.time())
	if item then
		table.insert(session.profile.items, item)
		send(player)
		task.spawn(save, player)
	end
end)

local function onDock(position: Vector3): boolean
	local offset = town.dock.CFrame:PointToObjectSpace(position)
	return math.abs(offset.X) <= town.dock.Size.X / 2
		and math.abs(offset.Z) <= town.dock.Size.Z / 2
		and offset.Y > 0 and offset.Y < 8
end

local function moveHelper(player: Player, session: Session, root: BasePart)
	local owned = next(session.profile.creatures)
	if not owned then
		return
	end
	local helper = session.helper
	if not helper then
		local p = Instance.new("Part")
		p.Name = player.Name .. "Helper"
		p.Shape = Enum.PartType.Ball
		p.Size = Vector3.new(2, 2, 2)
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.Color = Color3.fromHex(CREATURE_COLOURS[owned] or "5FC7C0")
		p.Position = root.Position
		p.Parent = Workspace
		session.helper = p
		helper = p
	end
	local positions = {}
	for _, spot in spots do
		table.insert(positions, { x = spot.part.Position.X, z = spot.part.Position.Z })
	end
	local target = root.Position + Vector3.new(3, 1, 0)
	local nearest = Creatures.nearest({ x = root.Position.X, z = root.Position.Z }, positions)
	local phase = now().phase
	if nearest and (phase == "out" or phase == "returning") then
		local toward = Vector3.new(positions[nearest].x - root.Position.X, 0, positions[nearest].z - root.Position.Z)
		if toward.Magnitude > 0.1 then
			target = root.Position + toward.Unit * math.min(7, toward.Magnitude) + Vector3.new(0, 1, 0)
		end
	end
	local body = helper :: Part
	body.Position = body.Position:Lerp(target, 0.35)
end

local function light(dusk: boolean)
	Lighting.ClockTime = if dusk then 17.6 else 14
	Lighting.Brightness = 2.5
	Lighting.OutdoorAmbient = Color3.fromHex(if dusk then "6B5A72" else "9A9388")
end

local sinceSend = 0
local sinceSave = os.clock()
while true do
	local tide = now()
	-- a new seabed appears when the sea has covered the last one
	if tide.ebb ~= builtEbb then
		builtEbb = tide.ebb
		rebuild(tide.layout)
	end
	town.water.Position = Vector3.new(0, Tide.water(tide.phase, tide.remaining) - 0.5, 151)
	town.bell.CFrame = if tide.phase == "bell" then bellHome * CFrame.Angles(0, 0, math.sin(os.clock() * 7) * 0.35) else bellHome
	light(tide.phase ~= "calm")
	-- the sea turns bright as it comes back, a warning you can see from the flat
	town.water.Color = Color3.fromHex(if tide.phase == "returning" then "57E0C8" else "1D6B6C")

	for player, session in sessions do
		local root = rootOf(player)
		if not root then
			continue
		end
		local position = root.Position
		if (tide.phase == "calm" or tide.phase == "bell") and position.Z > 0 and position.Y < 10 then
			Run.wash(session.run)
			root.AssemblyLinearVelocity = Vector3.zero
			root.CFrame = CFrame.new(World.SPAWN)
			send(player)
		elseif onDock(position) and next(session.run.carried) then
			Run.bank(session.run)
			local born = Creatures.hatchAll(session.run.banked, session.profile.creatures, function()
				return math.random()
			end)
			send(player)
			if #born > 0 then
				task.spawn(save, player)
			end
		end
		moveHelper(player, session, root)
	end

	sinceSend += 1
	if sinceSend >= 5 then
		sinceSend = 0
		for _, player in Players:GetPlayers() do
			send(player)
		end
	end
	if os.clock() - sinceSave > 120 then
		sinceSave = os.clock()
		for player in sessions do
			task.spawn(save, player)
		end
	end
	task.wait(0.1)
end
