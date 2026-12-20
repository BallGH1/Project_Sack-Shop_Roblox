-- NPCService: คนเดินผ่านหน้าร้าน → เลี้ยวเข้า → ดูเสื้อ → ซื้อ → ต่อคิวจ่ายเงิน (ตัดสินบน server ทั้งหมด)
-- ตัวเลขทุกตัวอยู่ใน Config/CustomerConfig
--
-- คนเดินผ่าน: ทุกแปลงที่มีเจ้าของมีคนเดินผ่านเท่ากัน โอกาสเลี้ยวเข้ามาจากความน่าเข้าของร้าน (ShopScoreService)
--   ถ้าไม่มีใครอยู่ใกล้ ๆ จะไม่สร้างตัวคนที่แค่เดินผ่าน สร้างเฉพาะคนที่จะเข้าร้าน
--
-- ตัดสินใจซื้อ (GDD ข้อ 7.2)
--   perceivedValue = trueValue            (เสื้อส่งเกรดแล้ว)
--                  = trueValue × 0.8–1.0  (ยังไม่ส่งเกรด NPC ไม่ค่อยไว้ใจ)
--   ratio = ราคาที่ตั้ง / perceivedValue
--     ≤ 0.8     ซื้อแน่นอน
--     0.8–1.0   95% → 70%
--     1.0–1.2   70% → 30%
--     1.2–1.5   30% → 5%
--     > 1.5     ไม่ซื้อ ("แพงไป!")
--   คำบ่นเรื่องราคาถูกจำไว้กับเสื้อ ช่วยบีบช่วงราคาให้เจ้าของ (ShopService:RecordReaction)
--
-- ลูกค้าส่วนใหญ่มีหมวดที่อยากได้ เจอของตรงใจจ่ายเพิ่มจากป้าย · เสื้อหมวดเทรนด์ก็จ่ายเพิ่ม (TrendService)
-- ที่เคาน์เตอร์: เจ้าของกด "คิดเงิน" หรือคุยราคากับคนที่ขอต่อ (Remotes.OpenHaggle / HaggleAction)
--   รอนานเกินความอดทน ลูกค้าวางเสื้อคืนแล้วเดินออก และคะแนนบริการของร้านลด
-- แต่ละร้านต้องมีจุด Fixtures/NpcSpawn (ทางเท้าหน้าแปลง) ที่เหลือหาทางเดินเอง
-- เคาน์เตอร์เป็นของตกแต่ง (Furniture Role = "Counter") ในโมเดลมี Register, CheckoutSpot1..N
--   เคาน์เตอร์ดีขึ้น = ลูกค้าพร้อมกันได้มากขึ้น (MaxCustomers) และรอได้นานขึ้น (Patience)

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local ShirtCategories = require(ReplicatedStorage.Shared.Config.ShirtCategories)
local ShirtTemplates = require(ReplicatedStorage.Shared.Config.ShirtTemplates)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local PlotService = require(script.Parent.PlotService)
local ShopService = require(script.Parent.ShopService)
local ShopScoreService = require(script.Parent.ShopScoreService)
local TrendService = require(script.Parent.TrendService)
local Notify = require(script.Parent.Parent.Modules.Notify)

local PASSER = CustomerConfig.Passer
local REGISTER_DISTANCE = 9

local NPCService = {}

local rng = Random.new()
local npcFolder: Folder
local haggleRemote: RemoteEvent
local CUSTOMER_GROUP = "Customers" -- ลูกค้าเดินทะลุกันเองได้ (ไม่ดันกันที่คิวจนติดหรือกระเด็น)
local customers: { [Player]: { [Model]: boolean } } = {} -- ทุกคนหน้าร้านและในร้าน
local inside: { [Player]: { [Model]: boolean } } = {} -- เฉพาะคนที่เข้าร้านแล้ว
local nextPasser: { [Player]: number } = {}

local SKIN_COLORS = {
	Color3.fromRGB(255, 220, 190),
	Color3.fromRGB(234, 190, 150),
	Color3.fromRGB(200, 150, 110),
	Color3.fromRGB(150, 105, 75),
	Color3.fromRGB(105, 70, 50),
}
local SHIRT_COLORS = {
	Color3.fromRGB(200, 60, 60),
	Color3.fromRGB(60, 110, 200),
	Color3.fromRGB(240, 240, 235),
	Color3.fromRGB(40, 40, 45),
	Color3.fromRGB(90, 160, 90),
	Color3.fromRGB(240, 190, 60),
	Color3.fromRGB(150, 90, 180),
}
local PANTS_COLORS = {
	Color3.fromRGB(50, 60, 90),
	Color3.fromRGB(35, 35, 40),
	Color3.fromRGB(110, 95, 75),
	Color3.fromRGB(80, 80, 85),
}

local HAIR_COLORS = {
	Color3.fromRGB(28, 22, 20),
	Color3.fromRGB(66, 42, 28),
	Color3.fromRGB(122, 78, 44),
	Color3.fromRGB(196, 150, 84),
	Color3.fromRGB(120, 120, 126),
	Color3.fromRGB(150, 60, 48),
}

---------------------------------------------------------------------
-- Buy decision
---------------------------------------------------------------------

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function buyChance(ratio: number): number
	if ratio <= 0.8 then
		return 1
	elseif ratio <= 1.0 then
		return lerp(0.95, 0.70, (ratio - 0.8) / 0.2)
	elseif ratio <= 1.2 then
		return lerp(0.70, 0.30, (ratio - 1.0) / 0.2)
	elseif ratio <= 1.5 then
		return lerp(0.30, 0.05, (ratio - 1.2) / 0.3)
	end
	return 0
end

local function reactionText(ratio: number): string
	if ratio <= 0.8 then
		return "ถูกจัง!"
	elseif ratio <= 1.0 then
		return "ราคาดีนะ..."
	elseif ratio <= 1.2 then
		return "ก็พอได้ ขอคิดดูก่อน"
	elseif ratio <= 1.5 then
		return "แพงไปหน่อย"
	end
	return "แพงไป!"
end

local function evaluate(listing): number
	local shirt = listing.Shirt
	local perceived = if shirt.IsGraded then shirt.TrueValue else shirt.TrueValue * rng:NextNumber(0.8, 1.0)
	-- ตู้โชว์ / กรอบรูป ทำให้เสื้อดูมีค่ากว่า ลูกค้ายอมจ่ายเพิ่ม
	perceived *= 1 + (listing.Bonus or 0)
	return listing.Price / math.max(perceived, 1)
end

---------------------------------------------------------------------
-- NPC model
---------------------------------------------------------------------

local function pick<T>(list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local LEG_PARTS = { UpperLeg = true, LowerLeg = true, Foot = true, LowerTorso = true }

-- ตัวต้นแบบสร้างครั้งเดียว แล้ว clone มาเปลี่ยนสี (คนเดินผ่านเยอะ สร้างใหม่ทุกคนจะหนัก)
local template: Model? = nil
local function getTemplate(): Model?
	if template then
		return template
	end
	local ok, npc = pcall(function()
		return Players:CreateHumanoidModelFromDescription(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	end)
	if not ok or not npc then
		warn("[NPCService] สร้าง NPC ไม่สำเร็จ: " .. tostring(npc))
		return nil
	end
	npc.Name = "Customer"
	for _, d in npc:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = CUSTOMER_GROUP
		elseif d:IsA("LocalScript") or d:IsA("BodyColors") then
			d:Destroy() -- Animate เป็น LocalScript ไม่ทำงานบน NPC (เล่นท่าเดินเองใน startAnimations)
		end
	end
	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.WalkSpeed = PASSER.WalkSpeed
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		for _, state in { "Climbing", "Swimming", "FallingDown", "Ragdoll", "Seated", "Jumping" } do
			humanoid:SetStateEnabled((Enum.HumanoidStateType :: any)[state], false)
		end
	end

	-- เหนือหัว: ฟองคำพูด + ป้ายบอกว่าหาอะไรอยู่ (เรียงกันเองจากล่างขึ้นบน ไม่ทับกัน)
	local head = npc:FindFirstChild("Head")
	if head then
		local gui = Instance.new("BillboardGui")
		gui.Name = "Overhead"
		gui.Size = UDim2.fromOffset(230, 112)
		gui.SizeOffset = Vector2.new(0, 0.5)
		gui.StudsOffset = Vector3.new(0, 1.3, 0)
		gui.MaxDistance = 70
		gui.LightInfluence = 0
		gui.Parent = head
		local list = Instance.new("UIListLayout")
		list.HorizontalAlignment = Enum.HorizontalAlignment.Center
		list.VerticalAlignment = Enum.VerticalAlignment.Bottom
		list.Padding = UDim.new(0, 4)
		list.SortOrder = Enum.SortOrder.LayoutOrder
		list.Parent = gui

		local function pill(name: string, order: number, height: number, textSize: number, back: Color3, color: Color3)
			local label = Instance.new("TextLabel")
			label.Name = name
			label.LayoutOrder = order
			label.AutomaticSize = Enum.AutomaticSize.X
			label.Size = UDim2.fromOffset(0, height)
			label.BackgroundColor3 = back
			label.TextColor3 = color
			label.Font = Enum.Font.GothamBold
			label.TextSize = textSize
			label.Visible = false
			label.Parent = gui
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 12)
			corner.Parent = label
			local padding = Instance.new("UIPadding")
			padding.PaddingLeft = UDim.new(0, 10)
			padding.PaddingRight = UDim.new(0, 10)
			padding.Parent = label
		end
		pill("Bubble", 1, 34, 17, Color3.new(1, 1, 1), Color3.fromRGB(30, 30, 30))
		pill("Kind", 2, 24, 14, Color3.fromRGB(255, 200, 64), Color3.fromRGB(30, 24, 18))
		pill("Want", 3, 24, 14, Color3.fromRGB(33, 28, 25), Color3.fromRGB(247, 239, 225))
	end
	template = npc
	return npc
end

-- ผม/หมวกง่าย ๆ ให้คนเดินผ่านไม่หน้าตาเหมือนกันหมด
local function addHair(npc: Model)
	local head = npc:FindFirstChild("Head") :: BasePart?
	if not head then
		return
	end
	local function attach(shape: Enum.PartType, size: Vector3, offset: CFrame, color: Color3)
		local part = Instance.new("Part")
		part.Name = "Hair"
		part.Shape = shape
		part.Size = size
		part.Color = color
		part.Material = Enum.Material.SmoothPlastic
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.Massless = true
		part.CFrame = head.CFrame * offset
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = head
		weld.Part1 = part
		weld.Parent = part
		part.Parent = npc
	end
	local s = head.Size
	local style = rng:NextInteger(1, 4)
	if style <= 2 then
		-- ผมสั้น / ผมยาวประบ่า
		local color = pick(HAIR_COLORS)
		attach(Enum.PartType.Block, Vector3.new(s.X * 0.96, s.Y * 0.34, s.Z * 1.02), CFrame.new(0, s.Y * 0.4, 0.03), color)
		attach(Enum.PartType.Block, Vector3.new(s.X * 0.96, s.Y * (if style == 1 then 0.5 else 1.05), s.Z * 0.35), CFrame.new(0, if style == 1 then s.Y * 0.08 else -s.Y * 0.16, s.Z * 0.39), color)
	elseif style == 3 then
		-- หมวกแก๊ป
		local color = pick(SHIRT_COLORS)
		attach(Enum.PartType.Block, Vector3.new(s.X * 0.98, s.Y * 0.36, s.Z * 1.04), CFrame.new(0, s.Y * 0.4, 0), color)
		attach(Enum.PartType.Block, Vector3.new(s.X * 0.9, 0.1, s.Z * 0.6), CFrame.new(0, s.Y * 0.26, -s.Z * 0.72), color:Lerp(Color3.new(0, 0, 0), 0.25))
	else
		-- ผมมวย
		local color = pick(HAIR_COLORS)
		attach(Enum.PartType.Block, Vector3.new(s.X * 0.96, s.Y * 0.34, s.Z * 1.02), CFrame.new(0, s.Y * 0.4, 0.03), color)
		attach(Enum.PartType.Ball, Vector3.one * s.Y * 0.5, CFrame.new(0, s.Y * 0.62, s.Z * 0.3), color)
	end
end

local function createCustomer(kind): Model?
	local source = getTemplate()
	if not source then
		return nil
	end
	local npc = source:Clone()
	local skin, shirt, pants = pick(SKIN_COLORS), pick(SHIRT_COLORS), pick(PANTS_COLORS)
	for _, d in npc:GetChildren() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			local limb = d.Name:gsub("^Left", ""):gsub("^Right", "")
			d.Color = if LEG_PARTS[limb] then pants elseif limb == "UpperTorso" or limb == "UpperArm" then shirt else skin
		end
	end
	addHair(npc)
	if kind.Name then
		local head = npc:FindFirstChild("Head")
		local label = head and head:FindFirstChild("Overhead") and (head :: any).Overhead.Kind
		if label then
			label.Text = kind.Icon .. " " .. kind.Name
			label.BackgroundColor3 = kind.Color
			label.Visible = true
		end
	end
	return npc
end

-- ท่าเดิน/ยืนมาตรฐานของ Roblox เล่นจาก server (สลับตามความเร็วจริง)
local idleAnimation = Instance.new("Animation")
idleAnimation.AnimationId = "rbxassetid://507766388"
local walkAnimation = Instance.new("Animation")
walkAnimation.AnimationId = "rbxassetid://507777826"

local function startAnimations(npc: Model)
	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator", humanoid)
	local ok, idle, walk = pcall(function()
		return animator:LoadAnimation(idleAnimation), animator:LoadAnimation(walkAnimation)
	end)
	if not ok then
		return
	end
	idle.Priority = Enum.AnimationPriority.Idle
	idle.Looped = true
	walk.Priority = Enum.AnimationPriority.Movement
	walk.Looped = true
	idle:Play()
	humanoid.Running:Connect(function(speed)
		if speed > 1 then
			if not walk.IsPlaying then
				walk:Play(0.15)
			end
			walk:AdjustSpeed(speed / 12)
		elseif walk.IsPlaying then
			walk:Stop(0.15)
		end
	end)
end

local function overhead(npc: Model, name: string): TextLabel?
	local head = npc:FindFirstChild("Head")
	local gui = head and head:FindFirstChild("Overhead")
	return gui and gui:FindFirstChild(name) :: TextLabel?
end

local function say(npc: Model, text: string, duration: number?)
	local label = overhead(npc, "Bubble")
	if not label then
		return
	end
	label.Text = text
	label.Visible = true
	task.delay(duration or 2.5, function()
		if label.Parent and label.Text == text then
			label.Visible = false
		end
	end)
end

-- ป้ายบอกว่ามาหาอะไร (ขึ้นตอนเลี้ยวเข้าร้าน)
local function showWant(npc: Model, kind, want: string?)
	local label = overhead(npc, "Want")
	if not label then
		return
	end
	local category = ShirtCategories.Get(want)
	if kind.MinRarity then
		label.Text = "💎 หา " .. kind.MinRarity .. " ขึ้นไป"
	elseif category then
		label.Text = category.Icon .. " หา" .. category.Name
		label.BackgroundColor3 = category.Color:Lerp(Color3.new(0, 0, 0), 0.45)
	else
		return
	end
	label.Visible = true
end

local function hideWant(npc: Model)
	local label = overhead(npc, "Want")
	if label then
		label.Visible = false
	end
end

-- เดินไปที่จุดหมาย เช็กทุกเฟรม
--   passing = จุดระหว่างทาง: เข้าใกล้พอก็ไปจุดต่อไปเลย ไม่รอ MoveToFinished (รอแล้วลูกค้าจะยืนชะงักทุกจุด)
--   ไม่ขยับเข้าใกล้เลยเกิน STUCK_TIME วินาที วาร์ปไปเลย (กันลูกค้าค้างกลางทาง)
local PASS_RADIUS = 1
local STUCK_TIME = 3
local MOVE_REFRESH = 4 -- MoveTo หมดเวลาเองที่ 8 วินาที ต้องสั่งซ้ำก่อน

local function walkTo(npc: Model, target: Vector3, passing: boolean?)
	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not humanoid or not root then
		return
	end
	local best, stuckFor, sinceMove = math.huge, 0, math.huge
	local arrived = false -- จุดสุดท้าย: Humanoid หยุดเองก่อนถึงจุดพอดีเล็กน้อย ต้องถามจากมัน
	local connection = humanoid.MoveToFinished:Connect(function(success)
		arrived = arrived or success
	end)
	while npc.Parent and not arrived do
		local offset = target - root.Position
		local distance = Vector3.new(offset.X, 0, offset.Z).Magnitude
		if passing and distance <= PASS_RADIUS then
			break
		end
		if distance < best - 0.1 then
			best, stuckFor = distance, 0
		elseif stuckFor > STUCK_TIME then
			npc:PivotTo(root.CFrame.Rotation + target + Vector3.new(0, 3, 0))
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			break
		end
		if sinceMove >= MOVE_REFRESH then
			humanoid:MoveTo(target)
			sinceMove = 0
		end
		local dt = RunService.Heartbeat:Wait()
		stuckFor += dt
		sinceMove += dt
	end
	connection:Disconnect()
end

-- เดินแบบหาทางอ้อมของที่ขวาง (ของตกแต่งที่ผู้เล่นวางเอง) ถ้าหาทางไม่ได้เดินตรง ๆ
local function walkPath(npc: Model, target: Vector3)
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or not npc.Parent then
		return
	end
	local path = PathfindingService:CreatePath({
		AgentRadius = 1.4, -- 1.6 เดินผ่านประตูกว้าง 5 ไม่ได้ (navmesh ปัดขนาด) · 1.4 ผ่านช่องกว้าง ≥ 4 (วัดแล้ว)
		AgentHeight = 5,
		AgentCanJump = false,
		WaypointSpacing = math.huge, -- เอาเฉพาะจุดที่ต้องเลี้ยว
	})
	local ok = pcall(function()
		path:ComputeAsync(root.Position, target)
	end)
	if ok and path.Status == Enum.PathStatus.Success then
		local waypoints = path:GetWaypoints()
		for i = 2, #waypoints do -- จุดแรกคือที่ยืนอยู่แล้ว
			walkTo(npc, waypoints[i].Position, i < #waypoints)
		end
	else
		walkTo(npc, target)
	end
end

local function shuffle(list)
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

---------------------------------------------------------------------
-- Checkout queue
---------------------------------------------------------------------

type Pick = {
	Key: string, -- ช่องที่หยิบเสื้อมา
	ShirtId: string,
	Price: number, -- ป้ายราคา
	Bonus: number, -- จ่ายเพิ่มกี่ส่วน (ตรงใจ / เทรนด์)
	Matched: boolean,
	Trendy: boolean,
	Name: string,
}

type Haggle = {
	Offer: number,
	Max: number, -- ความลับ: ยอมจ่ายสูงสุด (ไม่ส่งให้ client)
	Mood: any,
	Line: string,
	Final: boolean, -- เสนอราคาสุดท้ายแล้ว สวนต่อไม่ได้
}

type QueueEntry = {
	Npc: Model,
	Items: { Pick },
	Total: number, -- ป้ายราคารวม
	Haggle: Haggle?,
	Arrived: boolean, -- ยืนถึงหน้าเคาน์เตอร์แล้ว
	Paid: boolean,
	Refused: boolean, -- คุยราคาไม่ลงตัว ไม่ซื้อแล้ว
	ServedAt: number?, -- เวลาที่เจ้าของเริ่มคุยด้วย (หยุดนับเวลารอ)
	HoldUntil: number, -- กำลังคุยราคาอยู่ ยังไม่หมดความอดทนก่อนเวลานี้
}

local queues: { [Player]: { QueueEntry } } = {}
local registerPrompts: { [Model]: ProximityPrompt } = {}

-- เคาน์เตอร์ของร้าน (ของตกแต่งที่มี Register อยู่ข้างใน)
local function getCounter(plot: Model): Model?
	local folder = plot:FindFirstChild("Furniture")
	if not folder then
		return nil
	end
	for _, model in folder:GetChildren() do
		if model:IsA("Model") and model:FindFirstChild("Register") then
			return model
		end
	end
	return nil
end

local function counterPart(counter: Model?, name: string): BasePart?
	local part = counter and counter:FindFirstChild(name)
	return if part and part:IsA("BasePart") then part else nil
end

-- ค่าของเคาน์เตอร์ (MaxCustomers / Patience) ไม่มีเคาน์เตอร์ = ค่าปกติใน CustomerConfig
local function counterStat(plot: Model, name: string, default: number): number
	local counter = getCounter(plot)
	local value = counter and counter:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

-- ปุ่ม "คิดเงิน" อยู่ที่ Register ของเคาน์เตอร์ (สร้างใหม่ถ้าเคาน์เตอร์ถูกเก็บ/ซื้อใหม่)
local function getRegisterPrompt(plot: Model): ProximityPrompt?
	local register = counterPart(getCounter(plot), "Register")
	if not register then
		return nil
	end
	local prompt = registerPrompts[plot]
	if prompt and prompt.Parent == register then
		return prompt
	end
	if prompt then
		prompt:Destroy()
	end
	prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "เครื่องคิดเงิน"
	prompt.ActionText = "คิดเงิน"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = REGISTER_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = register
	registerPrompts[plot] = prompt
	prompt.Triggered:Connect(function(player)
		if PlotService:GetOwner(plot) == player then
			NPCService:CheckoutNext(player)
		end
	end)
	return prompt
end

local function formatMoney(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "฿" .. (formatted:gsub("^,", ""))
end

-- ปัดให้เป็นเลขที่คนพูดกันจริง (90, 450, 1,250)
local function niceRound(amount: number): number
	local step = if amount < 100 then 1 elseif amount < 1000 then 5 elseif amount < 10000 then 50 else 100
	return math.max(1, math.round(amount / step) * step)
end

-- เงินที่จ่ายจริงต่อตัว: ราคาที่ตกลงกัน + ส่วนเพิ่มจากของตรงใจ/เทรนด์
local function payFor(item: Pick, dealRatio: number): number
	return math.max(1, math.round(item.Price * dealRatio * (1 + item.Bonus)))
end

local function payTotal(entry: QueueEntry, deal: number): number
	local sum = 0
	for _, item in entry.Items do
		sum += payFor(item, deal / entry.Total)
	end
	return sum
end

-- ปุ่มที่เคาน์เตอร์: เปิดเฉพาะตอนมีลูกค้ายืนรอคนแรกในคิว
local function updateRegister(player: Player)
	local plot = PlotService:GetPlot(player)
	local prompt = plot and getRegisterPrompt(plot)
	if not prompt then
		return
	end
	local first = queues[player] and queues[player][1]
	if first and first.Arrived and not first.Refused then
		prompt.Enabled = true
		if first.Haggle then
			prompt.ActionText = "คุยราคา " .. formatMoney(first.Haggle.Offer)
		else
			prompt.ActionText = "คิดเงิน " .. formatMoney(payTotal(first, first.Total))
		end
	else
		prompt.Enabled = false
	end
end

local function removeFromQueue(player: Player, entry: QueueEntry)
	local queue = queues[player]
	if not queue then
		return
	end
	local position = table.find(queue, entry)
	if position then
		table.remove(queue, position)
	end
	if entry.Haggle and player.Parent then
		haggleRemote:FireClient(player, nil) -- ปิดหน้าต่างต่อราคาถ้ายังเปิดอยู่
	end
	updateRegister(player)
end

-- เสื้อพับในมือลูกค้า (สีตาม rarity)
local function holdShirt(npc: Model, rarityName: string)
	if npc:FindFirstChild("HeldShirt") then
		return
	end
	local hand = npc:FindFirstChild("RightHand") or npc:FindFirstChild("Right Arm")
	if not hand or not hand:IsA("BasePart") then
		return
	end
	local rarity = Rarities.ByName[rarityName] or Rarities.List[1]
	local held = Instance.new("Part")
	held.Name = "HeldShirt"
	held.Size = Vector3.new(1.3, 0.35, 1)
	held.Color = rarity.Color:Lerp(Color3.new(1, 1, 1), 0.25)
	held.Material = Enum.Material.Fabric
	held.CanCollide = false
	held.CanQuery = false
	held.CanTouch = false
	held.Massless = true
	held.CFrame = hand.CFrame * CFrame.new(0, -0.5, -0.4)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = hand
	weld.Part1 = held
	weld.Parent = held
	held.Parent = npc
end

local function dropHeldShirt(npc: Model)
	local held = npc:FindFirstChild("HeldShirt")
	if held then
		held:Destroy()
	end
end

-- ค่อย ๆ หันไปทางเป้าหมาย (หันทันทีดูกระตุก)
local TURN_TIME = 0.25

local function faceTowards(npc: Model, target: Vector3)
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local flat = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z)
	if flat.Magnitude < 0.1 then
		return
	end
	local from, goal = root.CFrame.Rotation, CFrame.lookAt(Vector3.zero, flat)
	if from.LookVector:Dot(goal.LookVector) > 0.995 then
		return
	end
	local elapsed = 0
	while elapsed < TURN_TIME and npc.Parent do
		elapsed += RunService.Heartbeat:Wait()
		root.CFrame = from:Lerp(goal, math.min(elapsed / TURN_TIME, 1)) + root.Position
	end
end

-- รับเงินลูกค้าคนนี้ที่ราคาตกลงรวม deal (ก่อนบวกส่วนเพิ่ม)
local function settle(player: Player, entry: QueueEntry, deal: number): boolean
	local ratio = deal / entry.Total
	local sold, sum, extra = 0, 0, 0
	local matched, trendy = false, false
	for _, item in entry.Items do
		local pay = payFor(item, ratio)
		if ShopService:SellToNPC(player, item.Key, item.ShirtId, pay) then
			sold += 1
			sum += pay
			extra += pay - math.round(item.Price * ratio)
			matched = matched or item.Matched
			trendy = trendy or item.Trendy
		end
	end
	-- ขายไม่สำเร็จ (เสื้อหายไประหว่างทาง ไม่ควรเกิด) ก็ปล่อยลูกค้าออกไปเฉย ๆ
	entry.Paid = true
	removeFromQueue(player, entry)
	if sold > 0 then
		local text = if sold > 1 then ("ขายเหมา %d ตัว ได้ %s"):format(sold, formatMoney(sum)) else ("ขาย %s ได้ %s"):format(entry.Items[1].Name, formatMoney(sum))
		if extra > 0 then
			local why = if matched and trendy then "ตรงใจ + เทรนด์" elseif trendy then "เทรนด์" else "ตรงใจ"
			text ..= (" (%s +%s)"):format(why, formatMoney(extra))
		end
		Notify(player, text, "success")
		ShopScoreService:Record(player, "Bought")
	end
	return sold > 0
end

---------------------------------------------------------------------
-- ต่อราคา
---------------------------------------------------------------------

local function pickWeighted(list: { any }): any
	local total = 0
	for _, item in list do
		total += item.Weight
	end
	local roll = rng:NextNumber() * total
	for _, item in list do
		roll -= item.Weight
		if roll <= 0 then
			return item
		end
	end
	return list[#list]
end

local function rollHaggle(total: number): Haggle?
	local config = CustomerConfig.Haggle
	local offer = niceRound(total * rng:NextNumber(config.OfferMin, config.OfferMax))
	if offer >= total then
		return nil
	end
	local mood = pickWeighted(config.Moods)
	return {
		Offer = offer,
		Max = offer + (total - offer) * rng:NextNumber(mood.Max[1], mood.Max[2]),
		Mood = mood,
		Line = pick(mood.Lines),
		Final = false,
	}
end

local function midPrice(entry: QueueEntry): number
	local haggle = entry.Haggle :: Haggle
	return math.clamp(niceRound((haggle.Offer + entry.Total) / 2), haggle.Offer, entry.Total)
end

-- ข้อมูลที่ client ใช้วาดหน้าต่าง (ไม่มีราคาสูงสุดในใจลูกค้า)
local function haggleView(entry: QueueEntry)
	local haggle = entry.Haggle :: Haggle
	return {
		Offer = haggle.Offer,
		Mid = midPrice(entry),
		Total = entry.Total,
		Face = haggle.Mood.Face,
		Line = haggle.Line,
		Final = haggle.Final,
		Name = entry.Items[1].Name,
		Time = CustomerConfig.Haggle.AnswerTime,
	}
end

local function handleHaggle(player: Player, action: any): any
	local queue = queues[player]
	local entry = queue and queue[1]
	local haggle = entry and entry.Haggle
	if not entry or not haggle or not entry.Arrived or entry.Paid or entry.Refused then
		return { Done = true }
	end
	local plot = PlotService:GetPlot(player)
	local register = plot and counterPart(getCounter(plot), "Register")
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not register or not root or ((root :: BasePart).Position - register.Position).Magnitude > REGISTER_DISTANCE + 6 then
		return { Done = true }
	end

	local npc = entry.Npc
	if action == "Accept" then
		say(npc, "ขอบคุณนะ!")
		settle(player, entry, haggle.Offer)
		return { Done = true }
	elseif action == "Reject" then
		entry.Refused = true
		say(npc, "ไม่เป็นไร ไว้คราวหน้า")
		updateRegister(player)
		return { Done = true }
	elseif (action ~= "Mid" and action ~= "Full") or haggle.Final then
		return nil
	end

	local ask = if action == "Full" then entry.Total else midPrice(entry)
	if ask <= haggle.Max then
		say(npc, if action == "Full" then "ก็ได้ ยอมแล้ว!" else "โอเค ตกลงกันตรงนี้")
		settle(player, entry, ask)
		return { Done = true }
	elseif ask - haggle.Max <= (entry.Total - haggle.Offer) * CustomerConfig.Haggle.NearMiss then
		-- เกินใจไปนิดเดียว: เสนอราคาสุดท้าย
		haggle.Offer = math.clamp(niceRound(haggle.Max), haggle.Offer, entry.Total)
		haggle.Final = true
		haggle.Line = "ให้ได้เท่านี้จริง ๆ ไม่ได้ก็ไม่เป็นไร"
		entry.HoldUntil = os.clock() + CustomerConfig.Haggle.AnswerTime + 1
		say(npc, "สุดท้ายแล้วนะ " .. formatMoney(haggle.Offer))
		updateRegister(player)
		return haggleView(entry)
	end
	entry.Refused = true
	say(npc, "แพงไป ไม่เอาแล้ว!")
	ShopScoreService:Record(player, "Haggle")
	updateRegister(player)
	return { Done = true, Walked = true }
end

-- คิดเงินลูกค้าคนแรกในคิว
--   เจ้าของกดปุ่มเอง: ถ้าลูกค้ากำลังต่อราคา จะเปิดหน้าต่างคุยราคาให้ก่อน
--   auto = true (พนักงานแคชเชียร์ในเฟส 3): รับราคาที่ลูกค้าเสนอเลย
function NPCService:CheckoutNext(player: Player, auto: boolean?): boolean
	local queue = queues[player]
	local first = queue and queue[1]
	if not first or not first.Arrived or first.Paid or first.Refused then
		return false
	end
	first.ServedAt = first.ServedAt or os.clock()
	if first.Haggle and not auto then
		first.HoldUntil = os.clock() + CustomerConfig.Haggle.AnswerTime + 1
		haggleRemote:FireClient(player, haggleView(first))
		return false
	end
	return settle(player, first, if first.Haggle then first.Haggle.Offer else first.Total)
end

local function ownerNearby(player: Player, plot: Model): boolean
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local base = plot.PrimaryPart
	return root ~= nil and base ~= nil and ((root :: BasePart).Position - base.Position).Magnitude <= CustomerConfig.Score.OwnerAwayDistance
end

-- ต่อคิวที่เคาน์เตอร์ แล้วรอจนกว่าจะได้คิดเงิน หรือหมดความอดทน
local function waitForCheckout(player: Player, plot: Model, npc: Model, entry: QueueEntry, stillValid: () -> boolean)
	local counter = getCounter(plot)
	local spot1 = counterPart(counter, "CheckoutSpot1")
	local register = counterPart(counter, "Register")
	if not spot1 then
		return
	end

	queues[player] = queues[player] or {}
	table.insert(queues[player], entry)

	local patience = counterStat(plot, "Patience", CustomerConfig.Visit.CheckoutPatience)
	local deadline = os.clock() + patience
	local waitingSince: number? = nil
	local warned = false
	local currentSpot: BasePart? = nil

	while stillValid() and not entry.Paid and not entry.Refused do
		local queue = queues[player]
		local position = if queue then table.find(queue, entry) else nil
		if not position then
			break
		end

		-- เดินไปตำแหน่งคิวของตัวเอง (คนแรก = หน้าเคาน์เตอร์, คนที่ n = CheckoutSpot<n> ถ้าไม่มีใช้จุดก่อนหน้า)
		local targetSpot = spot1
		for n = position, 2, -1 do
			local queueSpot = counterPart(counter, "CheckoutSpot" .. n)
			if queueSpot then
				targetSpot = queueSpot
				break
			end
		end
		if targetSpot ~= currentSpot then
			currentSpot = targetSpot
			entry.Arrived = false
			updateRegister(player)
			walkPath(npc, targetSpot.Position)
			if register then
				faceTowards(npc, register.Position)
			end
			waitingSince = waitingSince or os.clock()
		end
		if position == 1 and not entry.Arrived then
			entry.Arrived = true
			updateRegister(player)
			if entry.Haggle then
				say(npc, ("ลดเหลือ %s ได้ไหม %s"):format(formatMoney(entry.Haggle.Offer), entry.Haggle.Mood.Face), 5)
			else
				say(npc, if #entry.Items > 1 then "เหมาหมดนี่เลย!" else "คิดเงินด้วย")
			end
		end

		local remaining = math.max(deadline, entry.HoldUntil) - os.clock()
		if remaining <= 0 then
			break
		elseif remaining <= 12 and not warned and not entry.ServedAt then
			warned = true
			say(npc, "เร็ว ๆ หน่อยได้ไหม...")
		end
		task.wait(0.25)
	end

	if not entry.Paid then
		removeFromQueue(player, entry)
	end
	if not stillValid() then
		return
	end

	-- คะแนนบริการจากเวลาที่ลูกค้ารอ
	local config = CustomerConfig.Score
	if entry.ServedAt and (entry.Paid or entry.Refused) then
		local waited = math.max(entry.ServedAt - (waitingSince or entry.ServedAt), 0)
		local slow = math.clamp((waited - config.ServiceFastTime) / math.max(patience - config.ServiceFastTime, 1), 0, 1)
		ShopScoreService:AddService(player, lerp(1, config.ServiceSlowScore, slow))
	elseif not entry.Paid and not entry.Refused then
		ShopScoreService:Record(player, "Wait")
		if ownerNearby(player, plot) then
			ShopScoreService:AddService(player, 0)
		end
	end
end

---------------------------------------------------------------------
-- Customer visit
---------------------------------------------------------------------

-- เลือกแบบลูกค้าตามดาวร้าน
local function rollKind(stars: number): CustomerConfig.CustomerKind
	local available = {}
	for _, kind in CustomerConfig.Kinds do
		if stars >= kind.Stars then
			table.insert(available, kind)
		end
	end
	return pickWeighted(available)
end

-- หมวดที่ลูกค้าอยากได้ (nil = เดินดูเฉย ๆ)
local function rollWant(kind: CustomerConfig.CustomerKind): string?
	local trend = TrendService:Get()
	if kind.FollowTrend then
		return trend
	elseif kind.MinRarity or rng:NextNumber() >= CustomerConfig.Want.Chance then
		return nil
	end
	local list = {}
	for _, category in ShirtCategories.List do
		if category.WantWeight > 0 then
			local weight = category.WantWeight * (if category.Id == trend then CustomerConfig.Want.TrendWeight else 1)
			table.insert(list, { Id = category.Id, Weight = weight })
		end
	end
	return pickWeighted(list).Id
end

local function categoryOf(shirt): string?
	local template = ShirtTemplates.Get(shirt.TemplateId)
	return template and template.Category
end

local function rarityAtLeast(rarityName: string, minimum: string?): boolean
	if not minimum then
		return true
	end
	local rarity, least = Rarities.ByName[rarityName], Rarities.ByName[minimum]
	return rarity ~= nil and least ~= nil and rarity.Order >= least.Order
end

-- มีของที่ลูกค้าแบบนี้สนใจวางขายอยู่ไหม (ก่อนเลี้ยวเข้า)
local function hasSomethingFor(player: Player, kind: CustomerConfig.CustomerKind): (boolean, string?)
	local listings = ShopService:GetListings(player)
	if #listings == 0 then
		return false, "Empty"
	end
	for _, listing in listings do
		if rarityAtLeast(listing.Shirt.Rarity, kind.MinRarity) then
			return true, nil
		end
	end
	return false, "NoRare"
end

-- เดินดูของ เลือก ต่อคิวจ่ายเงิน (ตัว npc อยู่ในโลกแล้ว)
local function visitShop(player: Player, plot: Model, npc: Model, kind: CustomerConfig.CustomerKind, want: string?, stillValid: () -> boolean)
	local picked: { Pick } = {}
	local sawExpensive, sawMatch = false, false

	-- 1) จัดกลุ่มเสื้อตามจุดที่ยืนดู (ราวเดียวกัน = ยืนดูที่เดียว) จุดที่มีของตรงใจไปก่อน
	local stops, stopList = {}, {}
	for _, listing in ShopService:GetListings(player) do
		local info = rarityAtLeast(listing.Shirt.Rarity, kind.MinRarity) and ShopService:GetBrowseInfo(player, listing.Key)
		if info then
			local stop = stops[info.StopId]
			if not stop then
				stop = { Point = info.Point, Match = {}, Other = {} }
				stops[info.StopId] = stop
				table.insert(stopList, stop)
			end
			local matches = kind.MinRarity ~= nil or (want ~= nil and categoryOf(listing.Shirt) == want)
			sawMatch = sawMatch or matches
			table.insert(if matches then stop.Match else stop.Other, {
				Key = listing.Key,
				ShirtId = listing.ShirtId,
				LookAt = info.LookAt,
				Matches = matches,
			})
		end
	end
	shuffle(stopList)
	table.sort(stopList, function(a, b)
		return #a.Match > #b.Match
	end)

	for stopIndex, stop in stopList do
		if stopIndex > CustomerConfig.Visit.MaxStops or #picked >= kind.MaxItems or not stillValid() then
			break
		end
		walkPath(npc, stop.Point)
		shuffle(stop.Match)
		shuffle(stop.Other)
		local items = stop.Match
		table.move(stop.Other, 1, #stop.Other, #items + 1, items)
		for _, item in items do
			if not stillValid() or #picked >= kind.MaxItems then
				break
			end
			faceTowards(npc, item.LookAt)
			task.wait(CustomerConfig.Visit.LookTime)
			if not stillValid() then
				break
			end
			-- อ่านข้อมูลล่าสุด แล้วตัดสินใจ + หยิบในจังหวะเดียว (ไม่มี yield คั่น)
			local listing = ShopService:GetListing(player, item.Key)
			if not listing or listing.ShirtId ~= item.ShirtId or listing.Reserved then
				continue
			end
			if not getCounter(plot) then
				say(npc, "อยากซื้อ แต่ไม่มีที่จ่ายเงินเลย...")
				ShopScoreService:Record(player, "NoCounter")
				return
			end
			local ratio = evaluate(listing)
			local chance = buyChance(ratio)
			if ratio <= 1.2 then
				chance += (if item.Matches then CustomerConfig.Want.MatchBuyBoost else 0) + (kind.BuyBoost or 0)
			end
			if rng:NextNumber() < chance then
				if ShopService:ReserveForNPC(player, listing.Key, listing.ShirtId) then
					local trendy = categoryOf(listing.Shirt) == TrendService:Get()
					table.insert(picked, {
						Key = listing.Key,
						ShirtId = listing.ShirtId,
						Price = listing.Price,
						Bonus = (if item.Matches then CustomerConfig.Want.MatchPay else 0) + (if trendy then CustomerConfig.Trend.Pay else 0),
						Matched = item.Matches,
						Trendy = trendy,
						Name = ShopService:GetShirtName(listing.Shirt),
					})
					holdShirt(npc, listing.Shirt.Rarity)
					say(npc, if item.Matches then "นี่แหละที่หาอยู่!" elseif trendy then "กำลังฮิตเลยตัวนี้!" else "เอาตัวนี้!")
				end
			else
				sawExpensive = sawExpensive or ratio > 1
				ShopService:RecordReaction(player, listing, ratio, reactionText(ratio))
				say(npc, reactionText(ratio))
			end
		end
	end
	task.wait(1)

	if #picked == 0 then
		if stillValid() then
			if want and not sawMatch then
				local category = ShirtCategories.Get(want)
				say(npc, ("ไม่มีแนว%sเลย"):format(if category then category.Name else want))
				ShopScoreService:Record(player, "NoWant")
			elseif sawExpensive then
				ShopScoreService:Record(player, "Price")
			end
			task.wait(0.6)
		end
		return
	end

	local function releaseAll()
		for _, item in picked do
			ShopService:ReleaseReservation(player, item.Key)
		end
		dropHeldShirt(npc)
	end
	if not stillValid() then
		releaseAll() -- เจ้าของออกเกมระหว่างทาง: ข้อมูลเสื้อยังอยู่บนราวตามเดิม
		return
	end

	-- 2) ถือเสื้อไปจ่ายเงินที่เคาน์เตอร์
	local total, anyMatch = 0, false
	for _, item in picked do
		total += item.Price
		anyMatch = anyMatch or item.Matched
	end
	local entry: QueueEntry = {
		Npc = npc,
		Items = picked,
		Total = total,
		Haggle = nil,
		Arrived = false,
		Paid = false,
		Refused = false,
		ServedAt = nil,
		HoldUntil = 0,
	}
	local config = CustomerConfig.Haggle
	if not kind.NoHaggle and not anyMatch and total >= config.MinPrice and rng:NextNumber() < config.Chance then
		entry.Haggle = rollHaggle(total)
	end
	waitForCheckout(player, plot, npc, entry, stillValid)
	if entry.Paid then
		if not entry.Haggle then
			say(npc, "ขอบคุณ!")
		end
	else
		releaseAll()
		if stillValid() and not entry.Refused then
			say(npc, "รอนานจัง ไม่เอาแล้ว!")
		end
	end
	task.wait(1)
end

---------------------------------------------------------------------
-- คนเดินผ่านหน้าร้าน
---------------------------------------------------------------------

local function countKeys(set: { [any]: any }?): number
	local count = 0
	for _ in set or {} do
		count += 1
	end
	return count
end

local function roomInShop(player: Player, plot: Model): boolean
	return countKeys(inside[player]) < counterStat(plot, "MaxCustomers", CustomerConfig.Visit.MaxPerShop)
end

-- มีใครเห็นทางเท้าหน้าร้านนี้ไหม
local function someoneNear(plot: Model): boolean
	local base = plot.PrimaryPart
	if not base then
		return false
	end
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and ((root :: BasePart).Position - base.Position).Magnitude <= PASSER.SeeDistance then
			return true
		end
	end
	return false
end

local function runPasser(player: Player, plot: Model)
	local frame = ShopGrid.GetFrame(plot)
	local spawnPoint = plot:FindFirstChild("NpcSpawn", true) :: BasePart?
	if not frame or not spawnPoint then
		return
	end
	local groundY = frame:PointToObjectSpace(spawnPoint.Position).Y
	local laneZ = rng:NextNumber(PASSER.SidewalkZ[2], PASSER.SidewalkZ[1])
	local side = if rng:NextNumber() < 0.5 then -1 else 1
	local function onSidewalk(x: number): Vector3
		return frame:PointToWorldSpace(Vector3.new(x, groundY, laneZ))
	end

	local kind = rollKind(ShopScoreService:GetStars(player))
	local want = rollWant(kind)
	local interested = rng:NextNumber() < ShopScoreService:GetChance(player)
	local decideX = rng:NextNumber(PASSER.DecideX[1], PASSER.DecideX[2])
	local visible = someoneNear(plot)
	if not visible then
		-- ไม่มีใครดูอยู่: คนที่ไม่เข้าไม่ต้องสร้างตัว นับไว้เฉย ๆ
		ShopScoreService:Record(player, "Passed")
		if not interested or not hasSomethingFor(player, kind) or not roomInShop(player, plot) then
			return
		end
	end

	local npc = createCustomer(kind)
	if not npc then
		return
	end
	customers[player] = customers[player] or {}
	customers[player][npc] = true
	local function stillValid(): boolean
		return npc.Parent ~= nil and player.Parent ~= nil and PlotService:GetPlot(player) == plot
	end

	local x = if visible then PASSER.StartX * side else decideX
	npc:PivotTo(CFrame.lookAt(onSidewalk(x), onSidewalk(x - side)) + Vector3.new(0, 3, 0))
	npc.Parent = npcFolder
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		pcall(function()
			root:SetNetworkOwner(nil) -- ให้ server คุมการเดิน
		end)
	end
	startAnimations(npc)

	-- เดินตรงไปตามทางเท้า (แบ่งช่วงเพื่อเช็กว่าร้านยังอยู่ เดินผ่านรอยต่อโดยไม่หยุด)
	local function strollTo(targetX: number)
		while stillValid() and math.abs(targetX - x) > 0.5 do
			x += math.clamp(targetX - x, -40, 40)
			walkTo(npc, onSidewalk(x), true)
		end
	end

	if visible then
		strollTo(decideX)
		if stillValid() then
			ShopScoreService:Record(player, "Passed")
		end
	end
	if interested and stillValid() then
		local ready, reason = hasSomethingFor(player, kind)
		if ready and not roomInShop(player, plot) then
			ready, reason = false, "Full"
		end
		if ready then
			inside[player] = inside[player] or {}
			inside[player][npc] = true
			ShopScoreService:Record(player, "Entered")
			showWant(npc, kind, want)
			local ok, err = pcall(visitShop, player, plot, npc, kind, want, stillValid)
			if not ok then
				warn("[NPCService] ลูกค้าสะดุด: " .. tostring(err))
			end
			if inside[player] then
				inside[player][npc] = nil -- ขาออกไม่นับว่ากินที่ในร้านแล้ว
			end
			hideWant(npc)
			if stillValid() then
				walkPath(npc, onSidewalk(x))
			end
		elseif reason then
			ShopScoreService:Record(player, reason)
			say(npc, if reason == "Full" then "คนเยอะจัง ไว้มาใหม่" elseif reason == "NoRare" then "ไม่มีของหายากเลย" else "ยังไม่มีอะไรขายเลย")
			task.wait(0.8)
		end
	end
	if stillValid() and someoneNear(plot) then
		strollTo(-PASSER.StartX * side)
	end

	if customers[player] then
		customers[player][npc] = nil
	end
	npc:Destroy()
end

---------------------------------------------------------------------
-- Scheduler
---------------------------------------------------------------------

local function update()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local plot = PlotService:GetPlot(player)
		if not plot then
			nextPasser[player] = nil
		elseif not nextPasser[player] then
			nextPasser[player] = now + rng:NextNumber(2, 4)
		elseif now >= nextPasser[player] then
			nextPasser[player] = now + rng:NextNumber(PASSER.IntervalMin, PASSER.IntervalMax)
			if countKeys(customers[player]) - countKeys(inside[player]) < PASSER.MaxPerShop then
				task.spawn(runPasser, player, plot)
			end
		end
	end
end

-- มีลูกค้าต่อคิวจ่ายเงินอยู่ไหม (DecorService ใช้กันย้าย/เก็บเคาน์เตอร์ตอนมีคิว)
function NPCService:HasQueue(player: Player): boolean
	local queue = queues[player]
	return queue ~= nil and #queue > 0
end

local function clearCustomers(player: Player)
	nextPasser[player] = nil
	queues[player] = nil
	inside[player] = nil
	local list = customers[player]
	customers[player] = nil
	if list then
		for npc in list do
			npc:Destroy()
		end
	end
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

function NPCService:Init()
	PhysicsService:RegisterCollisionGroup(CUSTOMER_GROUP)
	PhysicsService:CollisionGroupSetCollidable(CUSTOMER_GROUP, CUSTOMER_GROUP, false)
	-- เผื่อ copy โฟลเดอร์นี้มาจากตอนกด Play → ทิ้งของเก่า ระบบสร้างใหม่เอง
	local stale = workspace:FindFirstChild("NPCs")
	if stale then
		stale:Destroy()
	end
	npcFolder = Instance.new("Folder")
	npcFolder.Name = "NPCs"
	npcFolder.Parent = workspace

	local remotes = ReplicatedStorage.Remotes
	local function ensure(className: string, name: string): any
		local remote = remotes:FindFirstChild(name)
		if not remote then
			remote = Instance.new(className)
			remote.Name = name
			remote.Parent = remotes
		end
		return remote
	end
	haggleRemote = ensure("RemoteEvent", "OpenHaggle")
	local action = ensure("RemoteFunction", "HaggleAction")
	action.OnServerInvoke = handleHaggle
end

function NPCService:Start()
	-- ปุ่ม "คิดเงิน" สร้างที่เคาน์เตอร์ตอนมีลูกค้ามาต่อคิว (getRegisterPrompt) เฉพาะเจ้าของร้านกดได้
	PlotService.PlotReleased:Connect(function(_player, plot)
		local prompt = registerPrompts[plot]
		if prompt then
			prompt.Enabled = false
		end
	end)

	Players.PlayerRemoving:Connect(clearCustomers)
	task.spawn(function()
		while true do
			task.wait(0.5)
			update()
		end
	end)
end

return NPCService
