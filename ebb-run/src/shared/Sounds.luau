--!strict
-- Every sound in the game, by name. All are free Creator Store audio from Roblox's licensed partners:
-- effects by Pro Sound Effects, music ("Air Currents", classical guitar) by APM Music. An id of 0 means silent.
local Debris = game:GetService("Debris")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Sounds = {}

export type Entry = { id: number, volume: number, loop: boolean?, reach: number?, pitch: number?, seconds: number? }
Sounds.list = {
	-- always there
	waves = { id = 9112751340, volume = 0.5, loop = true },
	gulls = { id = 9112870623, volume = 0.18, loop = true },
	wind = { id = 9113286782, volume = 0.12, loop = true },
	music = { id = 1842276365, volume = 0.16, loop = true },
	fire = { id = 9112780462, volume = 0.8, loop = true, reach = 45 },
	-- the tide
	bell = { id = 9113803913, volume = 1.4, reach = 600 },
	drain = { id = 9120559990, volume = 0.5, seconds = 8 },
	surge = { id = 9120551859, volume = 0.8, loop = true },
	-- what you do
	take = { id = 9116394545, volume = 0.5 },
	bank = { id = 9113848878, volume = 0.5 },
	hammer = { id = 9113447191, volume = 0.7 },
	hatch = { id = 9125635430, volume = 0.7 },
	washed = { id = 9120585252, volume = 0.7 },
	door = { id = 9114135682, volume = 0.6, reach = 40 },
	-- creature calls
	skimmer = { id = 9114123851, volume = 0.4, reach = 45 },
	bellcrab = { id = 9113957245, volume = 0.4, reach = 45 },
	lampfin = { id = 9114124375, volume = 0.4, reach = 45 },
	mudpup = { id = 9113858648, volume = 0.4, pitch = 0.8, reach = 45 },
} :: { [string]: Entry }

-- with a part, the sound comes from that place; without one, it plays in both ears
function Sounds.make(name: string, from: Instance?): Sound?
	local entry = Sounds.list[name]
	if not entry or entry.id == 0 then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = "rbxassetid://" .. entry.id
	sound.Volume = entry.volume
	sound.Looped = entry.loop == true
	sound.PlaybackSpeed = entry.pitch or 1
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 8
	sound.RollOffMaxDistance = entry.reach or 100
	sound.Parent = from or SoundService
	return sound
end

function Sounds.play(name: string, from: Instance?)
	local sound = Sounds.make(name, from)
	if not sound then
		return
	end
	local entry = Sounds.list[name]
	-- a little variety, so repeats do not sound like a machine
	sound.PlaybackSpeed *= 0.94 + math.random() * 0.12
	sound:Play()
	local seconds = entry.seconds or 14
	if entry.seconds then -- a cut-short sound fades instead of stopping dead
		TweenService:Create(sound, TweenInfo.new(2, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 0, false, seconds - 2), { Volume = 0 }):Play()
	end
	Debris:AddItem(sound, seconds)
end

return Sounds
