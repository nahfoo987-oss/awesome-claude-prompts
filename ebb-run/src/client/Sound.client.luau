--!strict
-- Plays the harbour: sea, gulls, forge fire, the bell, and a sound for each thing you do.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Sounds = require(Shared:WaitForChild("Sounds")) :: any
local Tide = require(Shared:WaitForChild("Tide")) :: any
local stateRemote = ReplicatedStorage:WaitForChild("State") :: RemoteEvent
local town = Workspace:WaitForChild("Saltmere")

local loops: { [string]: Sound } = {}
local function loop(name: string, from: Instance?)
	local sound = Sounds.make(name, from)
	if sound then
		loops[name] = sound
		sound:Play()
	end
end
for _, name in { "waves", "gulls", "wind", "music", "surge" } do
	loop(name)
end
loop("fire", town:WaitForChild("Forge"))
local bell = (town:WaitForChild("Bell") :: Model).PrimaryPart

local function count(bag: { [string]: number }?): number
	local n = 0
	for _, amount in bag or {} do
		n += amount
	end
	return n
end

type Seen = { phase: string, carried: number, banked: number, items: string, creatures: number }
local seen: Seen? = nil
local phase, endsAt = "calm", os.clock()

local function toll()
	for _ = 1, 4 do
		Sounds.play("bell", bell)
		task.wait(1.3)
	end
end

stateRemote.OnClientEvent:Connect(function(state)
	phase = state.phase
	endsAt = os.clock() + state.remaining
	if state.loading then
		return
	end
	local newest = state.items[#state.items]
	local now: Seen = {
		phase = state.phase, carried = count(state.carried), banked = count(state.banked),
		items = if newest then `{newest.recipe} {newest.madeAt}` else "",
		creatures = count(state.creatures and (function()
			local owned = {}
			for id in state.creatures do
				owned[id] = 1
			end
			return owned
		end)()),
	}
	local before = seen
	seen = now
	if not before then
		return
	end
	if now.phase ~= before.phase then
		if now.phase == "bell" then
			task.spawn(toll)
		elseif now.phase == "out" then
			Sounds.play("drain")
		elseif now.phase == "returning" then
			-- one more stroke: come home
			Sounds.play("bell", bell)
		end
	end
	if now.creatures > before.creatures then
		Sounds.play("hatch")
	end
	if now.items ~= before.items then
		Sounds.play("hammer")
	end
	if now.carried > before.carried then
		Sounds.play("take")
	elseif now.carried < before.carried then
		-- the haul reached home, or the sea took it
		Sounds.play(if now.banked > before.banked or now.creatures > before.creatures then "bank" else "washed")
	end
end)

for _, item in town:GetDescendants() do
	if item:IsA("Model") and item.Name == "Door" then
		item:GetAttributeChangedSignal("Open"):Connect(function()
			Sounds.play("door", item.PrimaryPart)
		end)
	end
end

RunService.RenderStepped:Connect(function(dt)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	-- the sea is as loud as its edge is near
	local front = Tide.front(phase, math.clamp(endsAt - os.clock(), 0, Tide.DURATIONS[phase]))
	local near = math.clamp(1 - math.max(0, front - camera.CFrame.Position.Z) / 170, 0.12, 1)
	local ease = 1 - math.exp(-dt * 2)
	local function level(name: string, share: number)
		local sound = loops[name]
		if sound then
			sound.Volume += (Sounds.list[name].volume * share - sound.Volume) * ease
		end
	end
	level("waves", near)
	level("surge", if phase == "returning" then near else 0)
	level("wind", if phase == "out" or phase == "returning" then 1 else 0.4)
	level("gulls", if phase == "returning" then 0.2 else 1)
	level("music", if phase == "returning" then 0.3 else 1)
end)
