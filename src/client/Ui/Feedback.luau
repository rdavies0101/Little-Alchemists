--!strict
-- Sound and phone vibration for UI and brewing moments. Cues and their ids
-- live in Shared/Ui/UiSounds; a blank id is silent. Players can switch sound
-- and vibration off separately (Sound / Buzz toggles on the brewing HUD).
-- Settings last for the session for now.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local UiSounds = require(ReplicatedStorage.Shared.Ui.UiSounds)

export type Loop = {
	set: (volume: number, pitch: number) -> (), -- volume 0-1 of the cue's own
	stop: () -> (),
}

local Feedback = {}

local soundOn = true
local vibrationOn = true
local changed = Instance.new("BindableEvent")
Feedback.changed = changed.Event -- fires after either setting changes

local folder: Folder? = nil
local function soundFolder(): Folder
	if folder and folder.Parent then
		return folder
	end
	local f = Instance.new("Folder")
	f.Name = "UiSounds"
	f.Parent = SoundService
	folder = f
	return f
end

local HAPTIC_TYPES: { [string]: EnumItem } = {
	tick = Enum.HapticEffectType.UIClick,
	strong = Enum.HapticEffectType.UINotification,
	buzz = Enum.HapticEffectType.GameplayCollision,
}
local haptics: { [string]: any } = {}
local hapticsBroken = false

-- Phone/controller vibration. Silently does nothing where unsupported.
function Feedback.haptic(kind: string)
	if not vibrationOn or hapticsBroken then
		return
	end
	local hapticType = HAPTIC_TYPES[kind]
	if not hapticType then
		return
	end
	local ok = pcall(function()
		local effect = haptics[kind]
		if not effect then
			effect = (Instance.new :: any)("HapticEffect")
			effect.Type = hapticType
			effect.Parent = Workspace
			haptics[kind] = effect
		end
		effect:Play()
	end)
	if not ok then
		hapticsBroken = true -- older clients: stop trying
	end
end

local function newSound(cue: UiSounds.Cue, pitch: number?): Sound
	local s = Instance.new("Sound")
	s.SoundId = cue.id
	s.Volume = cue.volume
	s.PlaybackSpeed = pitch or 1
	s.Looped = cue.loop == true
	s.Parent = soundFolder()
	return s
end

-- Play a one-shot cue. pitch: playback speed, 1 = normal (combos raise it).
function Feedback.play(name: string, pitch: number?)
	local cue = UiSounds[name]
	if not cue then
		warn(`[Feedback] unknown cue {name}`)
		return
	end
	if cue.haptic then
		Feedback.haptic(cue.haptic)
	end
	if not soundOn or cue.id == "" then
		return
	end
	local s = newSound(cue, pitch)
	s.Ended:Once(function()
		s:Destroy()
	end)
	s:Play()
	task.delay(10, function()
		if s.Parent then
			s:Destroy()
		end
	end)
end

-- Start a looping cue (grinding, simmering). Call set() every frame or so to
-- follow the activity, stop() when it ends.
function Feedback.loop(name: string): Loop
	local cue = UiSounds[name]
	local sound: Sound? = nil
	if cue and cue.id ~= "" then
		sound = newSound(cue, 1)
	end
	return {
		set = function(volume: number, pitch: number)
			local s = sound
			if not s or not cue then
				return
			end
			s.Volume = cue.volume * math.clamp(volume, 0, 1)
			s.PlaybackSpeed = pitch
			local want = soundOn and volume > 0.01
			if want and not s.IsPlaying then
				s:Play()
			elseif not want and s.IsPlaying then
				s:Pause()
			end
		end,
		stop = function()
			if sound then
				sound:Destroy()
				sound = nil
			end
		end,
	}
end

function Feedback.soundEnabled(): boolean
	return soundOn
end

function Feedback.vibrationEnabled(): boolean
	return vibrationOn
end

function Feedback.setSound(on: boolean)
	soundOn = on
	if not on then
		for _, s in soundFolder():GetChildren() do
			if s:IsA("Sound") then
				s:Stop()
			end
		end
	end
	changed:Fire()
end

function Feedback.setVibration(on: boolean)
	vibrationOn = on
	changed:Fire()
end

return Feedback
