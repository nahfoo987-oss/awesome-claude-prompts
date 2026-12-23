--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Items")
local Items = require(ReplicatedStorage.Shared.Items)
local Tide = require(ReplicatedStorage.Shared.Tide) :: any
local craftRemote = ReplicatedStorage:WaitForChild("Craft") :: RemoteEvent
local stateRemote = ReplicatedStorage:WaitForChild("State") :: RemoteEvent
local player = Players.LocalPlayer

local INK = Color3.fromHex("14262E")
local PAPER = Color3.fromHex("EFE6D2")
local LANTERN = Color3.fromHex("F2B441")
local BRASS = Color3.fromHex("B98A3A")
local LEATHER = Color3.fromHex("3B2A20")

local gui = Instance.new("ScreenGui")
gui.Name = "Hud"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local function edge(parent: Instance, radius: UDim, thickness: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = radius
	corner.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = BRASS
	stroke.Thickness = thickness
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = parent
end

local function panel(position: UDim2, size: UDim2, anchor: Vector2): Frame
	local f = Instance.new("Frame")
	f.Position = position
	f.Size = size
	f.AnchorPoint = anchor
	f.BackgroundColor3 = LEATHER
	f.BackgroundTransparency = 0.12
	f.BorderSizePixel = 0
	f.Parent = gui
	edge(f, UDim.new(0, 10), 2)
	return f
end

local function text(parent: Instance, height: number, order: number): TextLabel
	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -16, 0, height)
	label.LayoutOrder = order
	label.BackgroundTransparency = 1
	label.TextColor3 = PAPER
	label.Font = Enum.Font.Merriweather
	label.TextSize = 16
	label.TextWrapped = true
	label.Text = ""
	label.Parent = parent
	return label
end

-- words float over the world with a soft outline, no box behind them
local function caption(position: UDim2, anchor: Vector2, size: number): TextLabel
	local label = text(gui, size + 6, 0)
	label.Size = UDim2.new(0.5, 0, 0, size + 6)
	label.Position = position
	label.AnchorPoint = anchor
	label.TextSize = size
	label.TextStrokeColor3 = INK
	label.TextStrokeTransparency = 0.45
	return label
end

-- brass tide dial: the water in the glass is the water in the bay
local dial = Instance.new("CanvasGroup")
dial.AnchorPoint = Vector2.new(0.5, 0)
dial.Position = UDim2.new(0.5, 0, 0, 8)
dial.Size = UDim2.fromOffset(68, 68)
dial.BackgroundColor3 = PAPER
dial.Parent = gui
edge(dial, UDim.new(1, 0), 4)
local sea = Instance.new("Frame")
sea.AnchorPoint = Vector2.new(0.5, 1)
sea.Position = UDim2.fromScale(0.5, 1)
sea.BackgroundColor3 = Color3.fromHex("3E8FA0")
sea.BorderSizePixel = 0
sea.Parent = dial
local clock = text(dial, 68, 0)
clock.Size = UDim2.fromScale(1, 1)
clock.TextSize = 24
clock.TextColor3 = INK
local phaseLabel = caption(UDim2.new(0.5, 0, 0, 84), Vector2.new(0.5, 0), 17)
local hint = caption(UDim2.new(0.5, 0, 0, 106), Vector2.new(0.5, 0), 14)

-- one slim leather strip; the corners stay free for touch controls
local strip = panel(UDim2.new(0.5, 0, 1, -10), UDim2.new(0.42, 0, 0, 44), Vector2.new(0.5, 1))
local rows = Instance.new("UIListLayout")
rows.HorizontalAlignment = Enum.HorizontalAlignment.Center
rows.VerticalAlignment = Enum.VerticalAlignment.Center
rows.SortOrder = Enum.SortOrder.LayoutOrder
rows.Parent = strip
local carriedLabel = text(strip, 20, 1)
carriedLabel.TextSize = 14
carriedLabel.TextTruncate = Enum.TextTruncate.AtEnd
carriedLabel.TextWrapped = false
local helperLabel = text(strip, 18, 2)
helperLabel.TextSize = 12
helperLabel.TextTruncate = Enum.TextTruncate.AtEnd
helperLabel.TextWrapped = false
local saveLabel = caption(UDim2.new(1, -12, 0, 8), Vector2.new(1, 0), 12)
saveLabel.Size = UDim2.new(0.2, 0, 0, 18)
saveLabel.TextXAlignment = Enum.TextXAlignment.Right
saveLabel.TextColor3 = LANTERN

-- On a phone the bag panel must end above the movement thumbstick, which rests from about y 220 on the
-- smallest screens. Small viewports get a shorter panel with smaller text.
local camera = Workspace.CurrentCamera or Workspace:WaitForChild("Camera")
local function fit()
	local small = camera.ViewportSize.Y < 500
	bag.Size = UDim2.new(0.28, 0, 0, if small then 140 else 230)
	for _, label in { carriedLabel, bankedLabel, helperLabel, saveLabel } do
		label.TextSize = if small then 13 else 16
	end
	carriedLabel.Size = UDim2.new(1, -16, 0, if small then 36 else 70)
	bankedLabel.Size = UDim2.new(1, -16, 0, if small then 52 else 72)
	helperLabel.Size = UDim2.new(1, -16, 0, if small then 18 else 40)
	saveLabel.Size = UDim2.new(1, -16, 0, if small then 16 else 34)
end
camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
fit()

local forgePanel = panel(UDim2.new(1, -8, 0.42, 0), UDim2.new(0.34, 0, 0.55, 0), Vector2.new(1, 0.5))
forgePanel.Visible = false
local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.fromScale(1, 1)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.CanvasSize = UDim2.new()
scroll.Parent = forgePanel
local scrollList = Instance.new("UIListLayout")
scrollList.HorizontalAlignment = Enum.HorizontalAlignment.Center
scrollList.SortOrder = Enum.SortOrder.LayoutOrder
scrollList.Padding = UDim.new(0, 6)
scrollList.Parent = scroll

local bankedLabel = text(scroll, 0, -1)
bankedLabel.AutomaticSize = Enum.AutomaticSize.Y
bankedLabel.TextSize = 14

local ids = {}
for id in Items.recipes do
	table.insert(ids, id)
end
table.sort(ids)
for order, id in ids do
	local recipe = Items.recipes[id]
	local costs = {}
	for material, n in recipe.cost do
		table.insert(costs, n .. " " .. material)
	end
	table.sort(costs)
	local button = Instance.new("TextButton")
	button.Size = UDim2.new(1, -12, 0, 52)
	button.LayoutOrder = order
	button.BackgroundColor3 = PAPER
	button.TextColor3 = INK
	button.Font = Enum.Font.Merriweather
	button.TextSize = 14
	button.TextWrapped = true
	button.Text = recipe.name .. "\n" .. table.concat(costs, ", ")
	button.Parent = scroll
	local corner = Instance.new("UICorner")
	corner.Parent = button
	button.Activated:Connect(function()
		craftRemote:FireServer(id)
	end)
end
local made = text(scroll, 0, 100)
made.AutomaticSize = Enum.AutomaticSize.Y

local function list(bagTable: { [string]: number }): string
	local parts = {}
	for id, n in bagTable do
		table.insert(parts, n .. " " .. id)
	end
	table.sort(parts)
	return if #parts > 0 then table.concat(parts, ", ") else "nothing"
end

local TITLES: { [string]: string } = {
	calm = "Tide is in", bell = "The bell rings", out = "The Ebb", returning = "The tide returns",
}
local HINTS: { [string]: string } = {
	calm = "Visit the forge", bell = "Head for the dock", out = "Take what glows", returning = "Run to the dock!",
}

local phase, endsAt = "calm", os.clock()

stateRemote.OnClientEvent:Connect(function(state)
	phase = state.phase
	endsAt = os.clock() + state.remaining
	if state.loading then
		carriedLabel.Text = "Loading your things..."
		return
	end
	carriedLabel.Text = "Carried: " .. list(state.carried)
	bankedLabel.Text = "Home: " .. list(state.banked)
	local helpers = {}
	for id in state.creatures do
		table.insert(helpers, id)
	end
	table.sort(helpers)
	helperLabel.Text = if #helpers > 0 then "Helpers: " .. table.concat(helpers, ", ") else "Bring an egg home"
	saveLabel.Text = if state.saving then "" else "Saving is off"
	local lines = {}
	for i = #state.items, math.max(1, #state.items - 7), -1 do
		local item = state.items[i]
		local recipe = Items.recipes[item.recipe]
		table.insert(lines, (if recipe then recipe.name else item.recipe) .. ", made by " .. item.maker)
	end
	made.Text = if #lines > 0 then "Your work:\n" .. table.concat(lines, "\n") else ""
end)

RunService.RenderStepped:Connect(function()
	local remaining = math.clamp(endsAt - os.clock(), 0, Tide.DURATIONS[phase])
	local level = (Tide.water(phase, remaining) - Tide.LOW) / (Tide.HIGH - Tide.LOW)
	sea.Size = UDim2.fromScale(1, 0.12 + 0.76 * level + 0.02 * math.sin(os.clock() * 2))
	clock.Text = tostring(math.ceil(remaining))
	phaseLabel.Text = TITLES[phase]
	hint.Text = HINTS[phase]
	phaseLabel.TextColor3 = if phase == "returning" then LANTERN else PAPER
	phaseLabel.TextSize = if phase == "returning" then 19 + 3 * math.abs(math.sin(os.clock() * 4)) else 17

	local saltmere = Workspace:FindFirstChild("Saltmere")
	local forge = saltmere and saltmere:FindFirstChild("Forge") :: BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	forgePanel.Visible = forge ~= nil and root ~= nil and (root.Position - forge.Position).Magnitude <= 20
end)
