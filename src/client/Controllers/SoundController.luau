-- SoundController: เสียงสั้น ๆ ในร้าน (ได้เงิน / เปิดกระสอบ / ของหายาก / ช่วงคนแห่)
--   ปิดได้ในหน้าตั้งค่าเสียง (attribute "SfxOn" จำไว้ใน Data.Settings)
--   ทุกไฟล์มาจาก ProSoundEffects / APMOfficial ที่ Roblox แจกให้ใช้ฟรี

local Players = game:GetService("Players")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer

local SOUNDS = {
	Sale = { Id = 9113728049, Volume = 0.35, Gap = 0.6 }, -- ลิ้นชักเก็บเงิน
	Rip = { Id = 9113834475, Volume = 0.6, Gap = 0.2 }, -- ผ้าขาด
	Rare = { Id = 9045808811, Volume = 0.5, Gap = 2 }, -- แตรสั้น ๆ ตอนได้ของหายาก
	Rush = { Id = 9125935023, Volume = 0.5, Gap = 3 }, -- กระดิ่งประตูร้าน
}

local SoundController = {}

local players: { [string]: AudioPlayer } = {}
local lastAt: { [string]: number } = {}

local function build()
	local output = Instance.new("AudioDeviceOutput")
	output.Name = "SfxOutput"
	output.Parent = SoundService
	for name, info in SOUNDS do
		local audio = Instance.new("AudioPlayer")
		audio.Name = "Sfx" .. name
		audio.Asset = "rbxassetid://" .. info.Id
		audio.Volume = info.Volume
		audio.Parent = SoundService
		local wire = Instance.new("Wire")
		wire.SourceInstance = audio
		wire.TargetInstance = output
		wire.Parent = audio
		players[name] = audio
	end
end

function SoundController:Play(name: string)
	local audio, info = players[name], SOUNDS[name]
	if not audio or player:GetAttribute("SfxOn") == false then
		return
	end
	local now = os.clock()
	if now - (lastAt[name] or 0) < info.Gap then
		return
	end
	lastAt[name] = now
	audio.TimePosition = 0
	audio:Play()
end

function SoundController:Start()
	build()
	local last = player:GetAttribute("Money")
	player:GetAttributeChangedSignal("Money"):Connect(function()
		local money = player:GetAttribute("Money")
		if last and money and money > last then
			self:Play("Sale")
		end
		last = money
	end)
	player:GetAttributeChangedSignal("RushStartsAt"):Connect(function()
		if player:GetAttribute("RushStartsAt") then
			self:Play("Rush")
		end
	end)
end

return SoundController
