--!strict
-- Moves the sea, the bell and the daylight on each player's own screen, every frame.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Tide = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Tide")) :: any
local stateRemote = ReplicatedStorage:WaitForChild("State") :: RemoteEvent
local town = Workspace:WaitForChild("Saltmere")
local water = town:WaitForChild("Water") :: Part
local bell = town:WaitForChild("Bell") :: Model
local bellHome = bell:GetPivot()

local CALM = Color3.fromHex("2A8C97")
local WARNING = Color3.fromHex("3FC4BC")
local DAY = Color3.fromHex("8E93A0")
local GOLD = Color3.fromHex("8C7F8E")

local phase, endsAt = "calm", os.clock() + 1
stateRemote.OnClientEvent:Connect(function(state)
	phase = state.phase
	endsAt = os.clock() + state.remaining
end)

local front, height = Tide.NEAR, Tide.HIGH
RunService.RenderStepped:Connect(function(dt)
	local t = os.clock()
	local remaining = math.clamp(endsAt - t, 0, Tide.DURATIONS[phase])
	local ease = 1 - math.exp(-dt * 8)
	front += (Tide.front(phase, remaining) - front) * ease
	height += (Tide.water(phase, remaining) - height) * ease
	local top = height + math.sin(t * 0.8) * 0.12
	local edge = front + math.sin(t * 1.3) * 0.7
	water.Size = Vector3.new(1000, top + 1, 620)
	water.CFrame = CFrame.new(0, (top - 1) / 2, edge + 310)
	water.Color = water.Color:Lerp(if phase == "returning" then WARNING else CALM, ease)
	for i = 1, 3 do
		local foam = town:FindFirstChild("Foam" .. i) :: Part?
		if foam then
			-- one line on the breaking edge, two riding in behind it
			local z = if i == 1 then edge else edge + (i - 1) * 9 + math.sin(t * 0.7 + i) * 3
			foam.Size = Vector3.new(1000, if i == 1 then 1.1 else 0.25, if i == 1 then 2.4 else 1.4)
			foam.CFrame = CFrame.new(0, top, z)
		end
	end

	local swing = if phase == "bell" then math.sin(t * 6) * 0.5 else math.sin(t) * 0.02
	bell:PivotTo(bellHome * CFrame.Angles(swing, 0, 0))

	-- the light turns gold while the sea is out
	local hour = if phase == "calm" or phase == "bell" then 14 else 16.6
	local slow = 1 - math.exp(-dt * 0.5)
	Lighting.ClockTime += (hour - Lighting.ClockTime) * slow
	Lighting.OutdoorAmbient = Lighting.OutdoorAmbient:Lerp(if hour == 14 then DAY else GOLD, slow)
end)
