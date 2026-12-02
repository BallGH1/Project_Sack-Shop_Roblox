-- FountainController: โชว์ไฟ + จังหวะน้ำพุ (ฝั่ง client ล้วน ไม่กินเน็ต)
--
-- น้ำพุที่มี Tag "FountainShow" (สร้างด้วย Modules/FountainBuilder)
--   Part ที่มี Attribute ShowLight = true  → ไฟเหลืองอำพันเปลี่ยนโทนช้า ๆ (ShowOffset = เหลื่อมจังหวะของแต่ละดวง) ไฟ Light ข้างในเปลี่ยนตาม
--   ParticleEmitter ที่มี Attribute ShowJet → ปรับจำนวนน้ำที่ฉีดเป็นจังหวะ + ย้อมสีน้ำอ่อน ๆ ตามไฟ
--     "ring"   : คลื่นไล่รอบวง
--     "inner"  : เปิด/ปิดสลับคู่คี่
--     "top"    : ลำกลางพุ่งแรง/เบาเป็นช่วง
--     "garden" : น้ำพุเล็กในแปลงกระเพื่อม
--     "koi"    : ฉีดตลอด
-- อัปเดตแค่ตอนกล้องอยู่ใกล้ และ 10 ครั้ง/วินาที

local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local FountainController = {}

local TAG = "FountainShow"
local VIEW_DISTANCE = 320
local UPDATE_INTERVAL = 0.1

type Show = {
	Model: Model,
	Center: Vector3,
	Lights: { { Part: BasePart, Offset: number, Lights: { Light } } },
	Jets: { { Emitter: ParticleEmitter, Kind: string, Base: number, Offset: number } },
	Scanned: number,
}

local shows: { [Model]: Show } = {}

local function scan(show: Show)
	show.Lights = {}
	show.Jets = {}
	for _, d in show.Model:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("ShowLight") == true then
			local lights = {}
			for _, child in d:GetChildren() do
				if child:IsA("Light") then
					table.insert(lights, child)
				end
			end
			table.insert(show.Lights, { Part = d, Offset = d:GetAttribute("ShowOffset") or 0, Lights = lights })
		elseif d:IsA("ParticleEmitter") and type(d:GetAttribute("ShowJet")) == "string" then
			table.insert(show.Jets, {
				Emitter = d,
				Kind = d:GetAttribute("ShowJet"),
				Base = d:GetAttribute("BaseRate") or d.Rate,
				Offset = d:GetAttribute("ShowOffset") or 0,
			})
		end
	end
	show.Scanned = os.clock()
end

local function register(model: Instance)
	if not model:IsA("Model") or shows[model] then
		return
	end
	local cf = model:GetBoundingBox()
	local show: Show = { Model = model, Center = cf.Position, Lights = {}, Jets = {}, Scanned = 0 }
	shows[model] = show
	scan(show)
end

local function jetRate(kind: string, base: number, offset: number, t: number): number
	if kind == "ring" or kind == "garden" then
		local wave = math.sin(t * 1.6 - offset * math.pi * 4)
		return base * (0.35 + 0.65 * math.max(wave, 0))
	elseif kind == "inner" then
		local phase = math.floor(t / 3) % 3
		local index = math.floor(offset * 8 + 0.5)
		if phase == 0 then
			return base
		end
		return if index % 2 == phase - 1 then base else 0
	elseif kind == "top" then
		return base * (0.6 + 0.4 * (math.sin(t * 0.7) + 1) / 2)
	end
	return base
end

local function update(show: Show, t: number)
	-- ชิ้นส่วนอาจโหลดมาไม่ครบตอนแรก (Streaming ในอนาคต) → สแกนใหม่เป็นระยะ
	if os.clock() - show.Scanned > 10 then
		scan(show)
	end
	for _, entry in show.Lights do
		-- โทนไฟเหลืองอำพัน ↔ เหลืองทอง (ตามน้ำพุจริง ไม่ใช่สีรุ้ง)
		local wave = (math.sin(t * 0.35 + entry.Offset * math.pi * 2) + 1) / 2
		local color = Color3.fromHSV(0.085 + 0.05 * wave, 0.8, 1)
		entry.Part.Color = color
		for _, l in entry.Lights do
			l.Color = color
		end
	end
	local tint = Color3.fromHSV(0.11, 0.2, 1)
	local sequence = ColorSequence.new(Color3.fromRGB(240, 250, 255), tint)
	for _, jet in show.Jets do
		jet.Emitter.Rate = jetRate(jet.Kind, jet.Base, jet.Offset, t)
		jet.Emitter.Color = sequence
	end
end

function FountainController:Start()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(register)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(model)
		shows[model :: Model] = nil
	end)
	for _, model in CollectionService:GetTagged(TAG) do
		register(model)
	end

	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed < UPDATE_INTERVAL then
			return
		end
		elapsed = 0
		local camera = workspace.CurrentCamera
		if not camera then
			return
		end
		local t = workspace:GetServerTimeNow()
		for model, show in shows do
			if not model.Parent then
				shows[model] = nil
			elseif (camera.CFrame.Position - show.Center).Magnitude < VIEW_DISTANCE then
				update(show, t)
			end
		end
	end)
end

return FountainController
