-- NpcKit: ตัวคน NPC ที่ลูกค้า (NPCService) พนักงาน (StaffService) และคนรับของ (DeliveryService) ใช้ร่วมกัน
--   สร้างตัว (หน้าตาจาก NpcLooks), ฟองคำพูด, ท่าเดิน, เดินหาทางอ้อมของ, หันหน้า
-- ทุกตัวอยู่ใน workspace.NPCs และ collision group "Customers" (เดินทะลุกันเอง ไม่ดันกัน)

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local NpcLooks = require(script.Parent.NpcLooks)
local PASSER = CustomerConfig.Passer

local NpcKit = {}

local rng = Random.new()
local npcFolder: Folder? = nil
local CUSTOMER_GROUP = "Customers"
NpcKit.Group = CUSTOMER_GROUP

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

local function pick<T>(list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local LEG_PARTS = { UpperLeg = true, LowerLeg = true, Foot = true, LowerTorso = true }

-- เตรียมตัวละครให้เป็น NPC: collision group, ปิดสถานะที่ไม่ใช้, ป้ายเหนือหัว
local function setup(npc: Model)
	npc.Name = "Customer"
	for _, d in npc:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = CUSTOMER_GROUP
			d.CanTouch = false
		elseif d:IsA("LocalScript") then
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
end

-- ตัวบล็อกธรรมดา: ใช้ตอนยังไม่มีสกินจาก NpcLooks (เพิ่งเปิดเซิร์ฟ / ดึงสกินไม่ได้)
local template: Model? = nil
local function getTemplate(): Model?
	if template then
		return template
	end
	local ok, npc = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(Instance.new("HumanoidDescription"), Enum.HumanoidRigType.R15)
	end)
	if not ok or not npc then
		warn("[NpcKit] สร้าง NPC ไม่สำเร็จ: " .. tostring(npc))
		return nil
	end
	local colors = npc:FindFirstChildOfClass("BodyColors")
	if colors then
		colors:Destroy()
	end
	setup(npc)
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

export type Look = {
	Shirt: Color3?, -- สีชุดของตัวบล็อก (ตอนไม่มีสกิน)
	Pants: Color3?,
	Label: string?,
	LabelColor: Color3?,
	NoHair: boolean?,
	Owner: Player?, -- เจ้าของร้าน (ลูกค้าจะไม่ใช้หน้าของเจ้าของร้านเอง)
	Role: { [string]: any }?, -- พนักงาน: StaffConfig role → ใส่ยูนิฟอร์ม (โหลดครั้งแรก yield หลายวินาทีได้)
}

local function createBlock(options: Look): Model?
	local source = getTemplate()
	if not source then
		return nil
	end
	local npc = source:Clone()
	local skin, shirt, pants = pick(SKIN_COLORS), options.Shirt or pick(SHIRT_COLORS), options.Pants or pick(PANTS_COLORS)
	for _, d in npc:GetChildren() do
		if d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			local limb = d.Name:gsub("^Left", ""):gsub("^Right", "")
			d.Color = if LEG_PARTS[limb] then pants elseif limb == "UpperTorso" or limb == "UpperArm" then shirt else skin
		end
	end
	if not options.NoHair then
		addHair(npc)
	end
	npc:SetAttribute("Block", true)
	return npc
end

-- สร้างคน 1 คน (ยังไม่อยู่ในโลก)
function NpcKit.Create(look: Look?): Model?
	local options: Look = look or {}
	local npc: Model? = nil
	if options.Role and options.Owner then
		npc = NpcLooks.Staff(options.Owner, options.Role.Id, options.Role.Uniform)
	else
		npc = NpcLooks.Take(options.Owner and options.Owner.UserId)
	end
	npc = npc or createBlock(options)
	if not npc then
		return nil
	end
	npc.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	if options.Label then
		local label = NpcKit.Overhead(npc, "Kind")
		if label then
			label.Text = options.Label
			label.BackgroundColor3 = options.LabelColor or label.BackgroundColor3
			label.Visible = true
		end
	end
	return npc
end

-- ความสูงจากพื้นถึงจุดหมุนของตัว (แต่ละสกินขายาวไม่เท่ากัน ใช้เลขเดียวแล้วบางคนลอยบางคนจม)
local function standHeight(npc: Model): number
	local humanoid = npc:FindFirstChildOfClass("Humanoid")
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if humanoid and root then humanoid.HipHeight + root.Size.Y / 2 else 3
end

-- เอาเข้าโลก: ยืนที่ position หันไปทาง lookAt แล้วให้ server คุมการเดิน
function NpcKit.Spawn(npc: Model, position: Vector3, lookAt: Vector3)
	npc:PivotTo(CFrame.lookAt(position, Vector3.new(lookAt.X, position.Y, lookAt.Z)) + Vector3.new(0, standHeight(npc), 0))
	npc.Parent = npcFolder
	local root = npc:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		pcall(function()
			root:SetNetworkOwner(nil)
		end)
	end
	NpcKit.StartAnimations(npc)
end

-- หมวกกันน็อกเต็มใบ: เปลือก + กระจกหน้า + แถบคาด ขนาดตามหัว
function NpcKit.Helmet(npc: Model, color: Color3)
	local head = npc:FindFirstChild("Head") :: BasePart?
	if not head then
		return
	end
	local d = math.max(head.Size.X, head.Size.Y, head.Size.Z) * 1.32
	local shell = NpcKit.Wear(npc, "Head", Vector3.one * d, CFrame.new(0, d * 0.1, d * 0.05), color, Enum.PartType.Ball)
	if shell then
		shell.Reflectance = 0.06
	end
	local visor = NpcKit.Wear(npc, "Head", Vector3.new(d * 0.8, d * 0.34, d * 0.5), CFrame.new(0, d * 0.08, -d * 0.27), Color3.fromRGB(30, 34, 42), nil)
	if visor then
		visor.Material = Enum.Material.Glass
		visor.Reflectance = 0.15
	end
	NpcKit.Wear(npc, "Head", Vector3.new(d * 0.14, d * 0.2, d * 0.96), CFrame.new(0, d * 0.53, d * 0.05), Color3.fromRGB(250, 246, 236), nil)
end

-- ติดชิ้นส่วนเล็ก ๆ กับตัว (ผ้ากันเปื้อน หมวก เป้) offset เทียบกับชิ้น limb
function NpcKit.Wear(npc: Model, limb: string, size: Vector3, offset: CFrame, color: Color3, shape: Enum.PartType?): Part?
	local base = npc:FindFirstChild(limb) :: BasePart?
	if not base then
		return nil
	end
	local part = Instance.new("Part")
	part.Name = "Wear"
	part.Shape = shape or Enum.PartType.Block
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.CanCollide, part.CanQuery, part.CanTouch, part.Massless = false, false, false, true
	part.CFrame = base.CFrame * offset
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = base
	weld.Part1 = part
	weld.Parent = part
	part.Parent = npc
	return part
end

-- ท่าเดิน/ยืนมาตรฐานของ Roblox เล่นจาก server (สลับตามความเร็วจริง)
local idleAnimation = Instance.new("Animation")
idleAnimation.AnimationId = "rbxassetid://507766388"
local walkAnimation = Instance.new("Animation")
walkAnimation.AnimationId = "rbxassetid://507777826"

function NpcKit.StartAnimations(npc: Model)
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

function NpcKit.Overhead(npc: Model, name: string): TextLabel?
	local head = npc:FindFirstChild("Head")
	local gui = head and head:FindFirstChild("Overhead")
	return gui and gui:FindFirstChild(name) :: TextLabel?
end

function NpcKit.Say(npc: Model, text: string, duration: number?)
	local label = NpcKit.Overhead(npc, "Bubble")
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

-- เดินไปที่จุดหมาย เช็กทุกเฟรม
--   passing = จุดระหว่างทาง: เข้าใกล้พอก็ไปจุดต่อไปเลย ไม่รอ MoveToFinished (รอแล้วลูกค้าจะยืนชะงักทุกจุด)
--   ไม่ขยับเข้าใกล้เลยเกิน STUCK_TIME วินาที วาร์ปไปเลย (กันลูกค้าค้างกลางทาง)
local PASS_RADIUS = 1
local STUCK_TIME = 3
local MOVE_REFRESH = 4 -- MoveTo หมดเวลาเองที่ 8 วินาที ต้องสั่งซ้ำก่อน

function NpcKit.WalkTo(npc: Model, target: Vector3, passing: boolean?)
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
			npc:PivotTo(root.CFrame.Rotation + target + Vector3.new(0, standHeight(npc), 0))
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
function NpcKit.WalkPath(npc: Model, target: Vector3)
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
			NpcKit.WalkTo(npc, waypoints[i].Position, i < #waypoints)
		end
	else
		NpcKit.WalkTo(npc, target)
	end
end

-- ค่อย ๆ หันไปทางเป้าหมาย (หันทันทีดูกระตุก)
local TURN_TIME = 0.25

function NpcKit.Face(npc: Model, target: Vector3)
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

function NpcKit.Init()
	if npcFolder then
		return
	end
	PhysicsService:RegisterCollisionGroup(CUSTOMER_GROUP)
	PhysicsService:CollisionGroupSetCollidable(CUSTOMER_GROUP, CUSTOMER_GROUP, false)
	-- เผื่อ copy โฟลเดอร์นี้มาจากตอนกด Play → ทิ้งของเก่า ระบบสร้างใหม่เอง
	local stale = workspace:FindFirstChild("NPCs")
	if stale then
		stale:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "NPCs"
	folder.Parent = workspace
	npcFolder = folder
	NpcLooks.Init(setup)
end

return NpcKit
