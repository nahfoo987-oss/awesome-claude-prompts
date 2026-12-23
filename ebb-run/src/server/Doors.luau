--!strict
-- House doors that swing. Kit builds each as a Model named "Door" whose PrimaryPart stands on the hinge.
local TweenService = game:GetService("TweenService")

local Doors = {}
local SWING = TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

local function hang(door: Model)
	local hinge = (door.PrimaryPart :: BasePart).CFrame
	local shut: { [BasePart]: CFrame } = {}
	for _, child in door:GetChildren() do
		if child:IsA("BasePart") then
			shut[child] = child.CFrame
		end
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "Door"
	prompt.ActionText = "Open"
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = door:FindFirstChild("Handle") or door.PrimaryPart
	local open = false
	prompt.Triggered:Connect(function()
		open = not open
		prompt.ActionText = if open then "Close" else "Open"
		-- every player's screen plays the creak when this changes
		door:SetAttribute("Open", open)
		local turned = hinge * CFrame.Angles(0, if open then 1.75 else 0, 0) * hinge:Inverse()
		for part, home in shut do
			part.CanCollide = not open and part.Name == "Leaf"
			TweenService:Create(part, SWING, { CFrame = turned * home }):Play()
		end
	end)
end

function Doors.start(root: Instance)
	for _, item in root:GetDescendants() do
		if item:IsA("Model") and item.Name == "Door" then
			hang(item)
		end
	end
end

return Doors
