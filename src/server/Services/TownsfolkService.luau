-- TownsfolkService: คนประจำที่ในแมพ (ผู้โดยสารสถานี พนักงานร้านรถ ร้านซัก ร้านเย็บ)
--   ในไฟล์แมพเป็นหุ่นบล็อกยืนเฉย ๆ ไว้บอกตำแหน่ง ตอนเกมรันสลับเป็น avatar จริงจาก NpcLooks ที่ยืนขยับตัวได้
--   ดึงสกินไม่ได้ = หุ่นบล็อกเดิมยังอยู่ ไม่มีที่ไหนว่าง · แก้แค่ตอนรัน ไม่แตะแมพที่เซฟไว้

local NpcKit = require(script.Parent.Parent.Modules.NpcKit)
local NpcLooks = require(script.Parent.Parent.Modules.NpcLooks)

local TownsfolkService = {}

local TEE = 9112474888 -- Basic T-Shirt (Roblox)
local JEANS = 382537569 -- Black Jeans (Roblox)
local LEATHER_APRON = 9125090129 -- Apron - Leather
local READY = 8 -- รอให้มีต้นแบบกี่ตัวก่อน จะได้ไม่หน้าซ้ำกันทั้งสถานี
local GIVE_UP = 90 -- วินาที

local TAILOR = { Pants = JEANS, Wear = { { Id = TEE, Type = "TShirt", Tint = Color3.fromRGB(255, 250, 238) }, { Id = LEATHER_APRON, Type = "Jacket" } } }

local function collect(): { Model }
	local list: { Model } = {}
	local map = workspace:FindFirstChild("Map")
	local places = map and map:FindFirstChild("Places") -- ไม่รวมคนบนรถไฟ (ขยับตามขบวนที่ client)
	for _, d in if places then places:GetDescendants() else {} do
		if d:IsA("Model") and (d.Name == "Staff" or d.Name == "TailorNPC") and d:FindFirstChild("Torso") and d:FindFirstChild("Leg") then
			table.insert(list, d)
		end
	end
	return list
end

local function replace(dummy: Model)
	local torso, leg = dummy:FindFirstChild("Torso") :: BasePart, dummy:FindFirstChild("Leg") :: BasePart
	local npc: Model? = nil
	if dummy.Name == "TailorNPC" then
		npc = NpcLooks.Worker(TAILOR)
	elseif dummy:FindFirstChild("Cap") or math.min(torso.Color.R, torso.Color.G, torso.Color.B) > 0.9 then
		-- ใส่หมวกหรือเสื้อขาว (คนขายตั๋ว เซลส์) = พนักงานของที่นั่น: เสื้อสีเดิมของหุ่น
		npc = NpcLooks.Worker({ Pants = JEANS, Wear = { { Id = TEE, Type = "TShirt", Tint = torso.Color } } })
	else
		npc = NpcLooks.Take()
	end
	if not npc then
		return
	end
	-- หน้าหุ่น = ด้านที่มีตา (หุ่นช่างเย็บหันคนละแกนกับตัวอื่น)
	local eye, head = dummy:FindFirstChild("Eye") :: BasePart?, dummy:FindFirstChild("Head") :: BasePart?
	local facing = torso.CFrame.LookVector
	if eye and head then
		facing = torso.CFrame:VectorToObjectSpace(eye.Position - head.Position)
		facing = torso.CFrame:VectorToWorldSpace(if math.abs(facing.X) > math.abs(facing.Z) then Vector3.new(math.sign(facing.X), 0, 0) else Vector3.new(0, 0, math.sign(facing.Z)))
	end
	local ground = Vector3.new(torso.Position.X, leg.Position.Y - leg.Size.Y / 2, torso.Position.Z)
	npc.Name = "Townsfolk"
	local newHead = npc:FindFirstChild("Head")
	for _, d in dummy:GetDescendants() do
		if d:IsA("BillboardGui") and newHead then
			d.Parent = newHead -- ป้ายชื่อเหนือหัว
		end
	end
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart
	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	root.Anchored = true
	if humanoid then
		humanoid.EvaluateStateMachine = false -- ยืนอยู่กับที่ ไม่ต้องคิดการเดิน
	end
	NpcKit.Spawn(npc, ground, ground + facing)
	dummy:Destroy()
end

function TownsfolkService:Start()
	task.spawn(function()
		local deadline = os.clock() + GIVE_UP
		while NpcLooks.Count() < READY and os.clock() < deadline do
			task.wait(1)
		end
		for _, dummy in collect() do
			local ok, err = pcall(replace, dummy)
			if not ok then
				warn("[TownsfolkService] เปลี่ยนคนไม่ได้: " .. tostring(err))
			end
			task.wait(0.1)
		end
	end)
end

return TownsfolkService
