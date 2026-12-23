--!strict
local Profile = {}

local function key(userId: number): string
	return "player_" .. userId
end

function Profile.blank()
	return { banked = {} :: { [string]: number }, items = {} :: { any }, creatures = {} :: { [string]: boolean } }
end

-- canSave is false when loading failed, so a good save is never overwritten.
function Profile.load(store: any, userId: number)
	local ok, saved = pcall(function()
		return store:GetAsync(key(userId))
	end)
	local profile = Profile.blank()
	if ok and type(saved) == "table" then
		for field, value in saved do
			(profile :: any)[field] = value
		end
	end
	return profile, ok
end

function Profile.save(store: any, userId: number, profile: any, canSave: boolean): boolean
	if not canSave then
		return false
	end
	return (pcall(function()
		store:SetAsync(key(userId), profile)
	end))
end

return Profile
