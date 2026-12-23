--!strict
local Profile = {}

local function key(userId: number): string
	return "player_" .. userId
end

function Profile.blank()
	return { version = 0, banked = {} :: { [string]: number }, items = {} :: { any }, creatures = {} :: { [string]: boolean } }
end

-- canSave is false when loading failed, so a good save is never overwritten.
function Profile.load(store: any, userId: number, pause: (() -> ())?)
	local ok, saved = false, nil
	for attempt = 1, 3 do
		ok, saved = pcall(function()
			return store:GetAsync(key(userId))
		end)
		if ok then
			break
		end
		if attempt < 3 and pause then
			pause()
		end
	end
	local profile = Profile.blank()
	if ok and type(saved) == "table" then
		for field, value in saved do
			(profile :: any)[field] = value
		end
	end
	return profile, ok
end

-- Refuses to write over a save newer than the one this session loaded.
function Profile.save(store: any, userId: number, profile: any, canSave: boolean): boolean
	if not canSave then
		return false
	end
	local written = false
	local ok = pcall(function()
		store:UpdateAsync(key(userId), function(old: any)
			written = false
			if type(old) == "table" and (old.version or 0) > profile.version then
				return nil
			end
			local data = table.clone(profile)
			data.version = profile.version + 1
			written = true
			return data
		end)
	end)
	if ok and written then
		profile.version += 1
		return true
	end
	return false
end

return Profile
