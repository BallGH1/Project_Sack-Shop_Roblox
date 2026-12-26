-- SackOpenController: แอนิเมชันเปิดกระสอบแบบ "กรีด"
-- รับผลจาก Remotes.SackOpened (server สุ่มเสร็จแล้ว client แค่แสดงผล)
--
-- ลำดับ
--   1) กระสอบ (รูป render จาก art/generate_sack_ui.py) ตกลงกลางจอ กระแทกพื้นยุบตัว ฝุ่นฟุ้ง
--   2) เส้นประ "กรีดตรงนี้" + กรรไกรวิ่งตามเส้น → ผู้เล่นลากผ่านกระสอบ (แตะ / รอ AUTO_SLASH_TIME = กรีดให้)
--   3) ใบมีดวาบตามรอย + ประกายไฟ → หยุดภาพแวบหนึ่ง จอขาววาบ กระสอบสั่น
--      → รอยปริเรืองแสง ฝากระสอบดันขึ้น สั่นแรงขึ้น → ระเบิด! ฝาปลิวหมุนออกไป สายรัด/เศษผ้ากระจาย ลำแสงพุ่งออกจากปาก
--   4) เสื้อ 3D (หมุนช้า ๆ) + ชื่อ ลอยออกจากปากกระสอบทีละตัว โชว์กลางจอ แล้วบินเข้ากองนับจำนวนมุมขวาบน
--      เรียงจากธรรมดา → แรร์สุด ตัวแรร์มีลุ้น (ลำแสงเปลี่ยนสี กระสอบสั่น แฟลช + ป้าย rarity)
--      แตะจอ = ข้ามช่วงโชว์ไปตัวถัดไป (ฟรี)
--      ปุ่ม "ข้ามไปดูผล" (UI/SkipButton จ่าย Robux) = ตัดช่วง 1-4 ทิ้ง ไปข้อ 5 เลย
--   5) เปิดครบ → กระสอบร่วงหาย แล้วโชว์เสื้อที่ได้ทั้งหมดเป็นการ์ดพร้อมกัน + มูลค่ารวม + ปุ่มเก็บเข้าคลัง

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ContentProvider = game:GetService("ContentProvider")
local Debris = game:GetService("Debris")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local Rarities = require(Config:WaitForChild("Rarities"))
local SackTypes = require(Config:WaitForChild("SackTypes"))
local SackArt = require(Config:WaitForChild("SackArt"))
local HudController = require(script.Parent:WaitForChild("HudController"))
local SoundController = require(script.Parent:WaitForChild("SoundController"))
local ShirtRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("ShirtRules"))
local ShirtCard = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("ShirtCard"))
local ShirtViewport = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("ShirtViewport"))
local SkipButton = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("SkipButton"))
local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))

local SackOpenController = {}

local CARD = Vector2.new(168, 230) -- สัดส่วนเดียวกับ ShirtCard.Size
local GRID_GAP = 14
local SACK_Y = 0.57 -- กลางกระสอบ (สัดส่วนจอ)
local SHOW_Y = 0.4 -- ตำแหน่งโชว์เสื้อ
local AUTO_SLASH_TIME = 6
local WARM = Color3.fromRGB(255, 226, 150)
local FABRIC = {
	Color3.fromRGB(70, 100, 160),
	Color3.fromRGB(200, 70, 70),
	Color3.fromRGB(235, 228, 210),
	Color3.fromRGB(90, 130, 80),
	Color3.fromRGB(60, 60, 66),
	Color3.fromRGB(220, 180, 90),
	Color3.fromRGB(150, 90, 170),
}
local BEAM_ANGLES = { -62, -40, -20, 0, 20, 40, 62 }

local gui: ScreenGui
local overlay: Frame
local rays: Frame
local title: TextLabel
local hint: TextLabel
local counter: Frame
local counterText: TextLabel
local sackRoot: Frame
local wholeImg: ImageLabel
local bottomImg: ImageLabel
local lidPivot: Frame
local lidImg: ImageLabel
local openGlow: Frame
local openCore: Frame
local guide: Frame
local guideDashes: Frame
local scissors: TextLabel
local beamRoot: Frame
local fxLayer: Frame
local grid: Frame
local gridLayout: UIGridLayout
local gridScale: UIScale
local summary: TextLabel
local closeButton: TextButton
local inputCatcher: TextButton

local queue = {}
local busy = false
local phase = "idle" -- idle | slash | reveal | done
local skipHold = false
local run = 0 -- เปลี่ยนเลขเมื่อช่วงเล่นจบ/ถูกข้าม งานที่ตั้งเวลาไว้จะได้รู้ตัวว่าหมดสิทธิ์แล้ว
local skipAll: (() -> ())? = nil -- มีค่าเฉพาะช่วงที่ข้ามได้
local slashConnections: { RBXScriptConnection } = {}
local stageScale = 1
local sackSize = Vector2.new(480, 400)
local art = SackArt.Get("Basic")
local idleWobble = false
local beamsOn = false

---------------------------------------------------------------------
-- ตัวช่วย
---------------------------------------------------------------------

local function tween(object: Instance, time: number, props, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local t = TweenService:Create(
		object,
		TweenInfo.new(time, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out),
		props
	)
	t:Play()
	return t
end

local function viewport(): Vector2
	local camera = workspace.CurrentCamera
	return if camera then camera.ViewportSize else Vector2.new(1280, 720)
end

-- ตำแหน่ง input (ไม่รวมแถบบน) → พิกัดของ ScreenGui ที่ IgnoreGuiInset
local function toGui(position: Vector3): Vector2
	return Vector2.new(position.X, position.Y) + GuiService:GetGuiInset()
end

local function pill(parent: Instance)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = parent
end

local function fadeGradient(parent: Instance, rotation: number, keypoints: { { number } })
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = rotation
	local list = {}
	for _, kp in keypoints do
		table.insert(list, NumberSequenceKeypoint.new(kp[1], kp[2]))
	end
	gradient.Transparency = NumberSequence.new(list)
	gradient.Parent = parent
	return gradient
end

-- เส้นรอยกรีดในพิกัดของกระสอบ (px): ปลายซ้าย, ปลายขวา, กลาง, ยาว, มุม
local function cutLine(): (Vector2, Vector2, Vector2, number, number)
	local left = art.CutLeft * sackSize
	local right = art.CutRight * sackSize
	local delta = right - left
	return left, right, (left + right) / 2, delta.Magnitude, math.deg(math.atan2(delta.Y, delta.X))
end

-- จุดบนกระสอบ (px ในกระสอบ) → พิกัดจอ
local function sackToScreen(local_: Vector2): Vector2
	return sackRoot.AbsolutePosition + local_
end

local function openingCenter(): Vector2
	local _, _, mid = cutLine()
	return sackToScreen(mid)
end

local sackY = SACK_Y -- ตำแหน่งกระสอบตอนนี้ (เลื่อนลงล่างตอนเสื้อออก ให้มีที่โชว์เสื้อ)
local function sackBase(): UDim2
	return UDim2.fromScale(0.5, sackY)
end

local function flash(color: Color3, strength: number?)
	overlay.BackgroundColor3 = color
	overlay.BackgroundTransparency = strength or 0.1
	tween(overlay, 0.55, { BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.25 })
end

local function shake(target: GuiObject, base: UDim2, intensity: number, duration: number, rising: boolean?)
	local start = os.clock()
	while os.clock() - start < duration do
		local k = (os.clock() - start) / duration
		local amount = intensity * stageScale * (if rising then k else 1 - k)
		target.Position = base + UDim2.fromOffset((math.random() * 2 - 1) * amount, (math.random() * 2 - 1) * amount)
		RunService.RenderStepped:Wait()
	end
	target.Position = base
end

local function tintRays(color: Color3, transparency: number)
	for _, ray in rays:GetChildren() do
		if ray:IsA("Frame") then
			tween(ray, 0.4, { BackgroundColor3 = color, BackgroundTransparency = transparency })
		end
	end
end

local function tintBeams(color: Color3, time: number?)
	for _, pivot in beamRoot:GetChildren() do
		local beam = pivot:FindFirstChild("Beam")
		if beam then
			tween(beam, time or 0.4, { BackgroundColor3 = color })
		end
	end
	tween(openGlow, time or 0.4, { BackgroundColor3 = color })
end

-- ประกายระเบิดออกจากจุดเดียว
local function burst(center: Vector2, color: Color3, count: number, distance: number)
	for _ = 1, count do
		local size = math.random(5, 12) * stageScale
		local p = Instance.new("Frame")
		p.AnchorPoint = Vector2.new(0.5, 0.5)
		p.Position = UDim2.fromOffset(center.X, center.Y)
		p.Size = UDim2.fromOffset(size, size)
		p.Rotation = 45
		p.BackgroundColor3 = color
		p.BorderSizePixel = 0
		p.ZIndex = 1
		p.Parent = fxLayer
		local glow = Instance.new("UIStroke")
		glow.Color = Color3.new(1, 1, 1)
		glow.Transparency = 0.3
		glow.Thickness = 1.5
		glow.Parent = p
		local angle = math.random() * math.pi * 2
		local dist = distance * (0.4 + math.random() * 0.8) * stageScale
		local target = center + Vector2.new(math.cos(angle), math.sin(angle)) * dist
		local time = 0.5 + math.random() * 0.5
		tween(p, time, {
			Position = UDim2.fromOffset(target.X, target.Y),
			Rotation = 45 + math.random(-200, 200),
			Size = UDim2.fromOffset(1, 1),
			BackgroundTransparency = 0.6,
		}, Enum.EasingStyle.Quart)
		Debris:AddItem(p, time + 0.05)
	end
end

-- เศษผ้า/สายรัด: พุ่งขึ้นแล้วร่วงลงแบบมีแรงโน้มถ่วง
local function confetti(center: Vector2, count: number, colors: { Color3 }, power: number)
	for _ = 1, count do
		local w = math.random(10, 22) * stageScale
		local p = Instance.new("Frame")
		p.AnchorPoint = Vector2.new(0.5, 0.5)
		p.Position = UDim2.fromOffset(center.X + math.random(-60, 60) * stageScale, center.Y)
		p.Size = UDim2.fromOffset(w, w * (0.4 + math.random() * 0.5))
		p.Rotation = math.random(0, 360)
		p.BackgroundColor3 = colors[math.random(#colors)]
		p.BorderSizePixel = 0
		p.ZIndex = 2
		p.Parent = fxLayer
		Theme.Corner(p, 2)
		local vx = (math.random() * 2 - 1) * 260 * power * stageScale
		local up = (180 + math.random() * 220) * power * stageScale
		local peak = Vector2.new(p.Position.X.Offset + vx * 0.6, center.Y - up)
		local land = Vector2.new(p.Position.X.Offset + vx, center.Y + (220 + math.random() * 200) * stageScale)
		local t1 = 0.35 + math.random() * 0.2
		local t2 = 0.7 + math.random() * 0.4
		tween(p, t1, { Position = UDim2.fromOffset(peak.X, peak.Y), Rotation = p.Rotation + math.random(-180, 180) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		task.delay(t1, function()
			tween(p, t2, {
				Position = UDim2.fromOffset(land.X, land.Y),
				Rotation = p.Rotation + math.random(-360, 360),
				BackgroundTransparency = 1,
			}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end)
		Debris:AddItem(p, t1 + t2 + 0.05)
	end
end

-- ฝุ่นฟุ้งตอนกระสอบกระแทกพื้น
local function dust(center: Vector2, width: number)
	for i = 1, 10 do
		local side = if i % 2 == 0 then 1 else -1
		local size = (30 + math.random() * 30) * stageScale
		local puff = Instance.new("Frame")
		puff.AnchorPoint = Vector2.new(0.5, 0.5)
		puff.Position = UDim2.fromOffset(center.X + side * math.random() * width * 0.4, center.Y)
		puff.Size = UDim2.fromOffset(size * 0.4, size * 0.4)
		puff.BackgroundColor3 = Color3.fromRGB(205, 190, 165)
		puff.BackgroundTransparency = 0.35
		puff.BorderSizePixel = 0
		puff.ZIndex = 1
		puff.Parent = fxLayer
		pill(puff)
		local target = puff.Position + UDim2.fromOffset(side * (width * 0.3 + math.random() * 80 * stageScale), -math.random() * 40 * stageScale)
		tween(puff, 0.7, { Position = target, Size = UDim2.fromOffset(size, size), BackgroundTransparency = 1 }, Enum.EasingStyle.Quart)
		Debris:AddItem(puff, 0.75)
	end
end

-- เส้นตามนิ้ว/เมาส์ตอนลากกรีด
local function trail(from: Vector2, to: Vector2)
	local delta = to - from
	local mid = (from + to) / 2
	local seg = Instance.new("Frame")
	seg.AnchorPoint = Vector2.new(0.5, 0.5)
	seg.Position = UDim2.fromOffset(mid.X, mid.Y)
	seg.Size = UDim2.fromOffset(delta.Magnitude + 6, 8 * stageScale)
	seg.Rotation = math.deg(math.atan2(delta.Y, delta.X))
	seg.BackgroundColor3 = Color3.new(1, 1, 1)
	seg.BorderSizePixel = 0
	seg.ZIndex = 3
	seg.Parent = fxLayer
	pill(seg)
	local stroke = Instance.new("UIStroke")
	stroke.Color = WARM
	stroke.Thickness = 3
	stroke.Transparency = 0.4
	stroke.Parent = seg
	tween(seg, 0.3, { BackgroundTransparency = 1, Size = UDim2.fromOffset(delta.Magnitude + 6, 1) })
	tween(stroke, 0.3, { Transparency = 1 })
	Debris:AddItem(seg, 0.35)
end

---------------------------------------------------------------------
-- สร้าง GUI
---------------------------------------------------------------------

local function image(name: string, parent: Instance, z: number): ImageLabel
	local img = Instance.new("ImageLabel")
	img.Name = name
	img.Size = UDim2.fromScale(1, 1)
	img.BackgroundTransparency = 1
	img.ScaleType = Enum.ScaleType.Stretch
	img.ZIndex = z
	img.Parent = parent
	return img
end

local function createSack()
	sackRoot = Instance.new("Frame")
	sackRoot.Name = "Sack"
	sackRoot.AnchorPoint = Vector2.new(0.5, 0.5)
	sackRoot.Position = sackBase()
	sackRoot.BackgroundTransparency = 1
	sackRoot.ZIndex = 3
	sackRoot.Parent = gui

	local shadow = Instance.new("Frame")
	shadow.Name = "Shadow"
	shadow.AnchorPoint = Vector2.new(0.5, 0.5)
	shadow.Position = UDim2.fromScale(0.5, 0.92)
	shadow.Size = UDim2.fromScale(0.86, 0.1)
	shadow.BackgroundColor3 = Color3.new(0, 0, 0)
	shadow.BackgroundTransparency = 0.45
	shadow.BorderSizePixel = 0
	shadow.ZIndex = 1
	shadow.Parent = sackRoot
	pill(shadow)
	fadeGradient(shadow, 0, { { 0, 1 }, { 0.2, 0.2 }, { 0.8, 0.2 }, { 1, 1 } })

	wholeImg = image("Whole", sackRoot, 2)
	bottomImg = image("Bottom", sackRoot, 2)

	-- แสงจากปากรอยกรีด (อยู่ระหว่างชิ้นล่างกับฝา)
	openGlow = Instance.new("Frame")
	openGlow.Name = "OpenGlow"
	openGlow.AnchorPoint = Vector2.new(0.5, 0.5)
	openGlow.BackgroundColor3 = WARM
	openGlow.BackgroundTransparency = 0.15
	openGlow.BorderSizePixel = 0
	openGlow.ZIndex = 3
	openGlow.Parent = sackRoot
	pill(openGlow)
	fadeGradient(openGlow, 0, { { 0, 1 }, { 0.15, 0.25 }, { 0.85, 0.25 }, { 1, 1 } })
	openCore = Instance.new("Frame")
	openCore.Name = "Core"
	openCore.AnchorPoint = Vector2.new(0.5, 0.5)
	openCore.Position = UDim2.fromScale(0.5, 0.5)
	openCore.Size = UDim2.fromScale(0.9, 0.3)
	openCore.BackgroundColor3 = Color3.new(1, 1, 1)
	openCore.BorderSizePixel = 0
	openCore.ZIndex = 3
	openCore.Parent = openGlow
	pill(openCore)
	fadeGradient(openCore, 0, { { 0, 1 }, { 0.2, 0 }, { 0.8, 0 }, { 1, 1 } })

	-- ฝากระสอบ: หมุนรอบ "บานพับ" ที่ปลายซ้ายของรอยกรีด (frame ขนาด 0 = จุดหมุน)
	lidPivot = Instance.new("Frame")
	lidPivot.Name = "LidPivot"
	lidPivot.Size = UDim2.fromOffset(0, 0)
	lidPivot.BackgroundTransparency = 1
	lidPivot.ZIndex = 4
	lidPivot.Parent = sackRoot
	lidImg = image("Top", lidPivot, 4)

	-- เส้นประบอกจุดกรีด + กรรไกรวิ่งตามเส้น
	guide = Instance.new("Frame")
	guide.Name = "Guide"
	guide.AnchorPoint = Vector2.new(0.5, 0.5)
	guide.BackgroundTransparency = 1
	guide.ZIndex = 6
	guide.Parent = sackRoot
	guideDashes = Instance.new("Frame")
	guideDashes.Name = "Dashes"
	guideDashes.Size = UDim2.fromScale(1, 1)
	guideDashes.BackgroundTransparency = 1
	guideDashes.ClipsDescendants = false
	guideDashes.ZIndex = 6
	guideDashes.Parent = guide
	scissors = Instance.new("TextLabel")
	scissors.Name = "Scissors"
	scissors.AnchorPoint = Vector2.new(0.5, 0.5)
	scissors.Size = UDim2.fromOffset(46, 46)
	scissors.BackgroundTransparency = 1
	scissors.Text = "✂️"
	scissors.TextScaled = true
	scissors.ZIndex = 7
	scissors.Parent = guide
end

local function createGui()
	gui = Instance.new("ScreenGui")
	gui.Name = "SackOpenGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 20
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- Instance.new ได้ Global เป็นค่าเริ่ม: ลูกของการ์ดจะจมใต้ฉาก
	gui.Enabled = false

	overlay = Instance.new("Frame")
	overlay.Name = "Overlay"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BackgroundTransparency = 0.25
	overlay.ZIndex = 1
	Theme.Gradient(overlay, Color3.fromRGB(60, 45, 30), Color3.fromRGB(10, 8, 6))
	overlay.Parent = gui

	-- แสงรัศมีหมุนช้า ๆ ด้านหลัง
	rays = Instance.new("Frame")
	rays.Name = "Rays"
	rays.AnchorPoint = Vector2.new(0.5, 0.5)
	rays.Position = UDim2.fromScale(0.5, 0.45)
	rays.Size = UDim2.fromOffset(1600, 1600)
	rays.BackgroundTransparency = 1
	rays.ZIndex = 2
	rays.Parent = gui
	for i = 0, 11 do
		local ray = Instance.new("Frame")
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.fromScale(0.5, 0.5)
		ray.Size = UDim2.new(0, 110, 1, 0)
		ray.Rotation = i * 15
		ray.BorderSizePixel = 0
		ray.BackgroundColor3 = Theme.Dark.Accent
		ray.BackgroundTransparency = 0.92
		ray.Parent = rays
		fadeGradient(ray, 90, { { 0, 1 }, { 0.5, 0.2 }, { 1, 1 } })
	end

	createSack()

	-- ลำแสงพุ่งจากปากกระสอบ (หมุนรอบจุดเดียวด้วย pivot ขนาด 0)
	beamRoot = Instance.new("Frame")
	beamRoot.Name = "Beams"
	beamRoot.Size = UDim2.fromOffset(0, 0)
	beamRoot.BackgroundTransparency = 1
	beamRoot.ZIndex = 4
	beamRoot.Parent = gui
	for i, angle in BEAM_ANGLES do
		local pivot = Instance.new("Frame")
		pivot.Name = "Pivot" .. i
		pivot.Size = UDim2.fromOffset(0, 0)
		pivot.Rotation = angle
		pivot.BackgroundTransparency = 1
		pivot.Parent = beamRoot
		local beam = Instance.new("Frame")
		beam.Name = "Beam"
		beam.AnchorPoint = Vector2.new(0.5, 1)
		beam.BackgroundColor3 = WARM
		beam.BackgroundTransparency = if i % 2 == 0 then 0.55 else 0.35
		beam.BorderSizePixel = 0
		beam.Parent = pivot
		fadeGradient(beam, 90, { { 0, 1 }, { 0.55, 0.6 }, { 1, 0 } }) -- ปลายจาง โคนสว่าง
		pill(beam)
	end

	title = Instance.new("TextLabel")
	title.Name = "Title"
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, 0.09)
	title.Size = UDim2.new(0.8, 0, 0, 56)
	title.BackgroundTransparency = 1
	title.TextScaled = true
	title.Font = Theme.Fonts.Title
	title.TextColor3 = Theme.Dark.Accent
	title.TextStrokeTransparency = 0.4
	title.ZIndex = 5
	title.Parent = gui

	-- ตัวนับเสื้อที่ได้ (มุมขวาบน) — การ์ดบินเข้ามาตรงนี้
	counter = Instance.new("Frame")
	counter.Name = "Counter"
	counter.AnchorPoint = Vector2.new(0.5, 0.5)
	counter.Position = UDim2.fromScale(0.88, 0.1)
	counter.Size = UDim2.fromOffset(150, 52)
	counter.BackgroundColor3 = Theme.Dark.Panel
	counter.BackgroundTransparency = 0.15
	counter.ZIndex = 6
	counter.Visible = false
	counter.Parent = gui
	pill(counter)
	Theme.Stroke(counter, Theme.Dark.Accent, 2, 0.2)
	counterText = Instance.new("TextLabel")
	counterText.Size = UDim2.fromScale(1, 1)
	counterText.BackgroundTransparency = 1
	counterText.Font = Theme.Fonts.Title
	counterText.TextScaled = true
	counterText.TextColor3 = Theme.Dark.Text
	counterText.ZIndex = 6
	counterText.Parent = counter
	Theme.Padding(counterText, 10, 16)
	local counterScale = Instance.new("UIScale")
	counterScale.Parent = counter

	grid = Instance.new("Frame")
	grid.Name = "Grid"
	grid.AnchorPoint = Vector2.new(0.5, 0.5)
	grid.Position = UDim2.fromScale(0.5, 0.44)
	grid.BackgroundTransparency = 1
	grid.ZIndex = 8
	grid.Parent = gui
	gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.fromOffset(CARD.X, CARD.Y)
	gridLayout.CellPadding = UDim2.fromOffset(GRID_GAP, GRID_GAP)
	gridLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	gridLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = grid
	gridScale = Instance.new("UIScale")
	gridScale.Parent = grid

	-- เลเยอร์บนสุด: การ์ดที่กำลังโชว์ ประกาย ป้าย rarity
	fxLayer = Instance.new("Frame")
	fxLayer.Name = "FX"
	fxLayer.Size = UDim2.fromScale(1, 1)
	fxLayer.BackgroundTransparency = 1
	fxLayer.ZIndex = 20
	fxLayer.Parent = gui

	hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.AnchorPoint = Vector2.new(0.5, 0.5)
	hint.Position = UDim2.fromScale(0.5, 0.93)
	hint.Size = UDim2.new(0.8, 0, 0, 36)
	hint.BackgroundTransparency = 1
	hint.TextScaled = true
	hint.Font = Theme.Fonts.Bold
	hint.TextColor3 = Theme.Dark.Text
	hint.TextStrokeTransparency = 0.3
	hint.ZIndex = 25
	hint.Parent = gui

	summary = Instance.new("TextLabel")
	summary.Name = "Summary"
	summary.AnchorPoint = Vector2.new(0.5, 0.5)
	summary.Position = UDim2.fromScale(0.5, 0.78)
	summary.Size = UDim2.new(0.8, 0, 0, 34)
	summary.BackgroundTransparency = 1
	summary.TextScaled = true
	summary.Font = Theme.Fonts.Bold
	summary.TextColor3 = Theme.Dark.Money
	summary.TextStrokeTransparency = 0.4
	summary.ZIndex = 25
	summary.Parent = gui

	-- ปุ่มใสทั้งจอ รับการลากกรีด / แตะข้าม
	inputCatcher = Instance.new("TextButton")
	inputCatcher.Name = "InputCatcher"
	inputCatcher.Size = UDim2.fromScale(1, 1)
	inputCatcher.BackgroundTransparency = 1
	inputCatcher.Text = ""
	inputCatcher.AutoButtonColor = false
	inputCatcher.ZIndex = 30
	inputCatcher.Parent = gui
	inputCatcher.InputBegan:Connect(function(input)
		if phase == "reveal" and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			skipHold = true
		end
	end)

	closeButton = Theme.Button(gui, "เก็บเข้าคลัง", "primary", UDim2.fromOffset(280, 54))
	closeButton.Name = "Close"
	closeButton.AnchorPoint = Vector2.new(0.5, 0.5)
	closeButton.Position = UDim2.fromScale(0.5, 0.895)
	closeButton.TextSize = 22
	closeButton.ZIndex = 40
	closeButton.Visible = false

	SkipButton.Create(gui, function()
		if skipAll then
			skipAll()
		end
	end)

	-- ทุกเฟรม: หมุนรัศมี / โยกกระสอบ / เส้นประวิ่ง / ลำแสงแกว่ง
	local clock = 0
	RunService.RenderStepped:Connect(function(dt)
		if not gui.Enabled then
			return
		end
		clock += dt
		rays.Rotation = (rays.Rotation + dt * 8) % 360
		if idleWobble then
			sackRoot.Rotation = math.sin(clock * 2.2) * 1.6
			hint.TextTransparency = 0.1 + 0.35 * (0.5 + 0.5 * math.sin(clock * 5))
			local guideLength = guide.AbsoluteSize.X
			for _, dash in guideDashes:GetChildren() do
				local base = dash:GetAttribute("X") :: number
				if base then
					dash.Position = UDim2.new(0, (base + clock * 40) % math.max(guideLength, 1), 0.5, 0)
				end
			end
			-- กรรไกรวิ่งซ้าย → ขวา แล้ววนใหม่
			local f = (clock * 0.45) % 1
			scissors.Position = UDim2.fromScale(f, 0.5)
			scissors.TextTransparency = if f > 0.85 then (f - 0.85) / 0.15 else 0
		end
		if beamsOn then
			beamRoot.Rotation = math.sin(clock * 0.9) * 5
			for i, pivot in beamRoot:GetChildren() do
				local beam = pivot:FindFirstChild("Beam") :: Frame?
				if beam then
					local base = beam:GetAttribute("Length") :: number?
					if base then
						beam.Size = UDim2.fromOffset(beam.Size.X.Offset, base * (0.85 + 0.15 * math.sin(clock * 3 + i)))
					end
				end
			end
		end
	end)

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

---------------------------------------------------------------------
-- จัดกระสอบตามขนาดจอ + ชนิดกระสอบ
---------------------------------------------------------------------

local function layoutSack(sackTypeId: string)
	local v = viewport()
	art = SackArt.Get(sackTypeId)
	local aspect = SackArt.ImageSize.X / SackArt.ImageSize.Y
	local h = v.Y * 0.56
	local w = h * aspect
	if w > v.X * 0.62 then
		w = v.X * 0.62
		h = w / aspect
	end
	sackSize = Vector2.new(math.floor(w), math.floor(h))
	sackRoot.Size = UDim2.fromOffset(sackSize.X, sackSize.Y)
	sackRoot.Rotation = 0

	wholeImg.Image = "rbxassetid://" .. art.Whole
	bottomImg.Image = "rbxassetid://" .. art.Bottom
	lidImg.Image = "rbxassetid://" .. art.Top
	wholeImg.Visible = true
	bottomImg.Visible = false
	lidPivot.Visible = false
	lidImg.ImageTransparency = 0

	local left, _, mid, length, angle = cutLine()
	lidPivot.Position = UDim2.fromOffset(left.X, left.Y)
	lidPivot.Rotation = 0
	lidImg.Size = UDim2.fromOffset(sackSize.X, sackSize.Y)
	lidImg.Position = UDim2.fromOffset(-left.X, -left.Y)

	openGlow.Visible = false
	openGlow.Position = UDim2.fromOffset(mid.X, mid.Y)
	openGlow.Rotation = angle
	openGlow.Size = UDim2.fromOffset(0, 0)
	openGlow.BackgroundColor3 = WARM

	-- เส้นประ
	guide.Position = UDim2.fromOffset(mid.X, mid.Y)
	guide.Size = UDim2.fromOffset(length, 6)
	guide.Rotation = angle
	guide.Visible = true
	for _, child in guideDashes:GetChildren() do
		child:Destroy()
	end
	local step = 26
	for i = 0, math.floor(length / step) do
		local dash = Instance.new("Frame")
		dash.AnchorPoint = Vector2.new(0, 0.5)
		dash.Size = UDim2.fromOffset(14, 5)
		dash.BackgroundColor3 = Color3.new(1, 1, 1)
		dash.BackgroundTransparency = 0.05
		dash.BorderSizePixel = 0
		dash.ZIndex = 6
		dash:SetAttribute("X", i * step)
		dash.Parent = guideDashes
		pill(dash)
		local outline = Instance.new("UIStroke")
		outline.Color = Color3.new(0, 0, 0)
		outline.Transparency = 0.5
		outline.Thickness = 1.5
		outline.Parent = dash
	end
	scissors.Size = UDim2.fromOffset(46 * stageScale, 46 * stageScale)

	-- ลำแสง
	beamsOn = false
	for _, pivot in beamRoot:GetChildren() do
		local beam = pivot:FindFirstChild("Beam") :: Frame?
		if beam then
			beam.Size = UDim2.fromOffset(sackSize.X * 0.13, 0)
			beam.BackgroundColor3 = WARM
			beam:SetAttribute("Length", nil)
		end
	end
end

local function preloadArt()
	local done = false
	task.spawn(function()
		ContentProvider:PreloadAsync({ wholeImg, bottomImg, lidImg })
		done = true
	end)
	local start = os.clock()
	while not done and os.clock() - start < 3 do
		task.wait()
	end
end

---------------------------------------------------------------------
-- ขั้นตอนกรีด
---------------------------------------------------------------------

-- รอผู้เล่นลากผ่านกระสอบ (หรือแตะ / หมดเวลา)
local function waitForSlash()
	local signal = Instance.new("BindableEvent")
	local finished = false
	local connections = {}
	slashConnections = connections
	local pressing = false
	local last: Vector2? = nil
	local travelled, inside = 0, 0

	local function finish()
		if finished then
			return
		end
		finished = true
		signal:Fire()
	end

	local function overSack(p: Vector2): boolean
		local pos, size = sackRoot.AbsolutePosition, sackRoot.AbsoluteSize
		local m = 30
		return p.X >= pos.X - m and p.X <= pos.X + size.X + m and p.Y >= pos.Y - m and p.Y <= pos.Y + size.Y + m
	end

	local function isPress(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
	end

	table.insert(connections, inputCatcher.InputBegan:Connect(function(input)
		if isPress(input) then
			pressing = true
			last = toGui(input.Position)
			travelled, inside = 0, 0
		end
	end))

	table.insert(connections, UserInputService.InputChanged:Connect(function(input)
		if not pressing or last == nil then
			return
		end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then
			return
		end
		local from = last :: Vector2
		local p = toGui(input.Position)
		local d = (p - from).Magnitude
		if d < 3 then
			return
		end
		trail(from, p)
		travelled += d
		if overSack((p + from) / 2) then
			inside += d
		end
		last = p
		if inside >= sackRoot.AbsoluteSize.X * 0.4 then
			finish()
		end
	end))

	table.insert(connections, UserInputService.InputEnded:Connect(function(input)
		if isPress(input) then
			if pressing and travelled < 12 then
				finish() -- แตะเฉย ๆ = กรีดให้
			end
			pressing = false
		end
	end))

	task.delay(AUTO_SLASH_TIME, finish)
	if not finished then
		signal.Event:Wait()
	end
	for _, c in connections do
		c:Disconnect()
	end
	signal:Destroy()
end

-- ใบมีดวาบตามรอยกรีด ซ้าย → ขวา พร้อมประกายไฟ
local function bladeStreak(duration: number)
	local left, _, _, length, angle = cutLine()
	local origin = sackToScreen(left)
	local reach = length * 1.12

	local pivot = Instance.new("Frame")
	pivot.Size = UDim2.fromOffset(0, 0)
	pivot.Position = UDim2.fromOffset(origin.X, origin.Y)
	pivot.Rotation = angle
	pivot.BackgroundTransparency = 1
	pivot.ZIndex = 4
	pivot.Parent = fxLayer

	local glow = Instance.new("Frame")
	glow.AnchorPoint = Vector2.new(0, 0.5)
	glow.Position = UDim2.fromOffset(-length * 0.06, 0)
	glow.Size = UDim2.fromOffset(0, 26 * stageScale)
	glow.BackgroundColor3 = WARM
	glow.BackgroundTransparency = 0.35
	glow.BorderSizePixel = 0
	glow.ZIndex = 4
	glow.Parent = pivot
	pill(glow)
	fadeGradient(glow, 0, { { 0, 1 }, { 0.3, 0.3 }, { 1, 0 } })

	local core = Instance.new("Frame")
	core.AnchorPoint = Vector2.new(0, 0.5)
	core.Position = UDim2.fromOffset(-length * 0.06, 0)
	core.Size = UDim2.fromOffset(0, 6 * stageScale)
	core.BackgroundColor3 = Color3.new(1, 1, 1)
	core.BorderSizePixel = 0
	core.ZIndex = 5
	core.Parent = pivot
	pill(core)
	fadeGradient(core, 0, { { 0, 1 }, { 0.15, 0 }, { 1, 0 } })

	-- หัวใบมีด: ดาวสว่างวิ่งนำ
	local head = Instance.new("Frame")
	head.AnchorPoint = Vector2.new(0.5, 0.5)
	head.Position = UDim2.fromOffset(-length * 0.06, 0)
	head.Size = UDim2.fromOffset(26 * stageScale, 26 * stageScale)
	head.Rotation = 45
	head.BackgroundColor3 = Color3.new(1, 1, 1)
	head.BorderSizePixel = 0
	head.ZIndex = 6
	head.Parent = pivot
	local headGlow = Instance.new("UIStroke")
	headGlow.Color = WARM
	headGlow.Thickness = 5
	headGlow.Parent = head

	tween(glow, duration, { Size = UDim2.fromOffset(reach, 26 * stageScale) }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
	tween(core, duration, { Size = UDim2.fromOffset(reach, 6 * stageScale) }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
	tween(head, duration, { Position = UDim2.fromOffset(reach - length * 0.06, 0), Rotation = 405 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)

	-- ประกายไฟกระเด็นตามทาง
	local rad = math.rad(angle)
	local dir = Vector2.new(math.cos(rad), math.sin(rad))
	local start = os.clock()
	while os.clock() - start < duration do
		local k = ((os.clock() - start) / duration) ^ 4
		burst(origin + dir * (reach * k - length * 0.06), WARM, 2, 50)
		RunService.RenderStepped:Wait()
	end

	-- เส้นค้างแล้วจางบาง ๆ
	tween(head, 0.2, { Size = UDim2.fromOffset(0, 0) })
	tween(glow, 0.35, { BackgroundTransparency = 1, Size = UDim2.fromOffset(reach, 2) })
	tween(core, 0.35, { BackgroundTransparency = 1, Size = UDim2.fromOffset(reach, 1) })
	Debris:AddItem(pivot, 0.4)
end

local function playSlash()
	idleWobble = false
	tween(hint, 0.15, { TextTransparency = 1 })
	tween(scissors, 0.15, { TextTransparency = 1 })
	for _, dash in guideDashes:GetChildren() do
		if dash:IsA("Frame") then
			tween(dash, 0.15, { BackgroundTransparency = 1 })
		end
	end

	local base = sackBase()
	local _, _, mid, length, _ = cutLine()

	-- ง้าง: กระสอบเอียงรับแรงเล็กน้อย
	tween(sackRoot, 0.12, { Rotation = -2.5 }, Enum.EasingStyle.Quad)
	task.wait(0.12)

	-- ฟัน!
	bladeStreak(0.16)

	-- หยุดภาพแวบหนึ่ง + จอขาว + เปลี่ยนเป็นกระสอบ 2 ชิ้น
	guide.Visible = false
	sackRoot.Rotation = 0
	wholeImg.Visible = false
	bottomImg.Visible = true
	lidPivot.Visible = true
	openGlow.Visible = true
	openGlow.Size = UDim2.fromOffset(length * 0.96, 4)
	flash(Color3.new(1, 1, 1), 0.2)
	task.wait(0.07)
	confetti(openingCenter(), 10, { art.Strap, art.Strap, WARM }, 0.6) -- สายรัดขาดกระเด็น
	shake(sackRoot, base, 16, 0.28)

	-- ผ้าดันฝาขึ้น: รอยปริกว้างขึ้น แสงรั่ว สั่นแรงขึ้นเรื่อย ๆ
	tween(lidPivot, 0.5, { Rotation = -4 }, Enum.EasingStyle.Quad)
	tween(openGlow, 0.5, { Size = UDim2.fromOffset(length * 1.0, sackSize.Y * 0.05) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	shake(sackRoot, base, 7, 0.5, true)

	-- ระเบิด!
	flash(WARM, 0.15)
	local center = openingCenter()
	local left = art.CutLeft * sackSize
	tween(lidPivot, 0.75, {
		Position = UDim2.fromOffset(left.X - sackSize.X * 0.55, left.Y - sackSize.Y * 1.1),
		Rotation = -80,
	}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	tween(lidImg, 0.75, { ImageTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	-- ชิ้นล่างยุบแล้วเด้ง
	tween(sackRoot, 0.09, { Size = UDim2.fromOffset(sackSize.X * 1.07, sackSize.Y * 0.9) })
	task.delay(0.09, function()
		tween(sackRoot, 0.6, { Size = UDim2.fromOffset(sackSize.X, sackSize.Y) }, Enum.EasingStyle.Elastic)
	end)
	confetti(center, 34, FABRIC, 1)
	confetti(center, 8, { art.Strap }, 0.9)
	burst(center, WARM, 22, 220)

	-- ลำแสงพุ่งจากปาก
	beamRoot.Position = UDim2.fromOffset(center.X, center.Y + sackSize.Y * 0.02)
	for i, pivot in beamRoot:GetChildren() do
		local beam = pivot:FindFirstChild("Beam") :: Frame?
		if beam then
			local len = sackSize.Y * (if i % 2 == 0 then 0.75 else 1.0)
			beam:SetAttribute("Length", nil)
			tween(beam, 0.45, { Size = UDim2.fromOffset(sackSize.X * 0.13, len) }, Enum.EasingStyle.Back)
			task.delay(0.46, function()
				beam:SetAttribute("Length", len)
			end)
		end
	end
	local mine = run
	task.delay(0.46, function()
		beamsOn = mine == run
	end)
	tween(openGlow, 0.4, { Size = UDim2.fromOffset(length * 1.04, sackSize.Y * 0.09) }, Enum.EasingStyle.Back)
	tintRays(WARM, 0.85)
	task.wait(0.8)
	lidPivot.Visible = false
end

---------------------------------------------------------------------
-- เสื้อออกจากกระสอบทีละตัว
---------------------------------------------------------------------

local function rarityBanner(rarity, at: Vector2)
	local banner = Instance.new("TextLabel")
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.fromOffset(at.X, at.Y)
	banner.Size = UDim2.fromOffset(520 * stageScale, 84 * stageScale)
	banner.BackgroundTransparency = 1
	banner.TextScaled = true
	banner.Font = Theme.Fonts.Title
	banner.Text = string.upper(rarity.Name) .. "!"
	banner.TextColor3 = rarity.Color
	banner.TextStrokeColor3 = Color3.new(0, 0, 0)
	banner.TextStrokeTransparency = 0
	banner.Rotation = -6
	banner.ZIndex = 10
	banner.Parent = fxLayer
	local scale = Instance.new("UIScale")
	scale.Scale = 2.6
	scale.Parent = banner
	tween(scale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
	return banner
end

-- หน้าซื้อ Robux เปิดอยู่: หยุดฉากรอ
local function waitWhilePaused()
	while SkipButton.IsPaused() do
		RunService.RenderStepped:Wait()
	end
end

local function holdFor(seconds: number)
	skipHold = false
	local left = seconds
	while left > 0 and not skipHold do
		local dt = RunService.RenderStepped:Wait()
		if not SkipButton.IsPaused() then
			left -= dt
		end
	end
	skipHold = false
end

local function reveal(shirt, index: number, total: number)
	local rarity: any = Rarities.ByName[shirt.Rarity] or Rarities.List[1]
	if shirt.Gold then
		-- ป้ายทอง: ลุ้นยาวและแสงทองเสมอ แม้เป็นเสื้อ Common
		rarity = { Name = "⭐ ป้ายทอง " .. rarity.Name, Color = ShirtRules.GoldColor, Order = math.max(rarity.Order, 5) }
	end
	local order = rarity.Order
	local v = viewport()

	-- ลุ้น: ลำแสงเปลี่ยนเป็นสีของ rarity, ของ Epic+ กระสอบสั่นแรงขึ้นเรื่อย ๆ
	if order >= 3 then
		tintBeams(rarity.Color, 0.35)
		if order >= 4 then
			tintRays(rarity.Color, 0.72)
			local _, _, _, length = cutLine()
			tween(openGlow, 1.1, { Size = UDim2.fromOffset(length * 1.08, sackSize.Y * 0.16) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			shake(sackRoot, sackBase(), if order >= 5 then 18 else 11, 1.15, true)
		else
			task.wait(0.3)
		end
	end

	if order >= 5 then
		SoundController:Play("Rare")
	end
	local start = openingCenter()
	local show = Vector2.new(v.X * 0.5, v.Y * SHOW_Y)
	local stageW = 340 * stageScale
	local stageH = 400 * stageScale

	-- เสื้อ 3D หมุนช้า ๆ + แสงรัศมีด้านหลัง + ชื่อ (ไม่ใช่การ์ด — การ์ดโชว์ตอนสรุปผล)
	local holder = Instance.new("Frame")
	holder.Name = "Reveal"
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Size = UDim2.fromOffset(stageW, stageH)
	holder.Position = UDim2.fromOffset(start.X, start.Y)
	holder.Rotation = math.random(-20, 20)
	holder.BackgroundTransparency = 1
	holder.ZIndex = 5
	holder.Parent = fxLayer

	for i, size in { 1.15, 0.8 } do
		local halo = Instance.new("Frame")
		halo.Name = "Halo" .. i
		halo.AnchorPoint = Vector2.new(0.5, 0.5)
		halo.Position = UDim2.fromScale(0.5, 0.4)
		halo.Size = UDim2.fromScale(size, size * stageW / stageH)
		halo.BackgroundColor3 = if i == 1 then rarity.Color else rarity.Color:Lerp(Color3.new(1, 1, 1), 0.5)
		halo.BackgroundTransparency = if i == 1 then 0.55 else 0.45
		halo.BorderSizePixel = 0
		halo.ZIndex = 5
		halo.Parent = holder
		pill(halo)
		fadeGradient(halo, if i == 1 then 0 else 90, { { 0, 1 }, { 0.5, 0 }, { 1, 1 } })
	end

	local view = ShirtViewport.new({ AutoSpin = 70, Pitch = 4 })
	view.Frame.Size = UDim2.fromScale(1, 0.8)
	view.Frame.ZIndex = 6
	view.Frame.Parent = holder
	view:SetShirt(shirt)
	view:SetYaw(-150) -- เริ่มจากด้านหลัง หมุนมาโชว์ลายด้านหน้า
	holder.Destroying:Connect(function()
		view:Destroy()
	end)

	local rarityText = Instance.new("TextLabel")
	rarityText.AnchorPoint = Vector2.new(0.5, 0)
	rarityText.Position = UDim2.fromScale(0.5, 0.79)
	rarityText.Size = UDim2.fromScale(1, 0.07)
	rarityText.BackgroundTransparency = 1
	rarityText.Font = Theme.Fonts.Title
	rarityText.TextScaled = true
	rarityText.TextWrapped = true
	rarityText.Text = string.upper(rarity.Name)
	rarityText.TextColor3 = rarity.Color:Lerp(Color3.new(1, 1, 1), 0.15)
	rarityText.TextStrokeTransparency = 0.2
	rarityText.ZIndex = 7
	rarityText.Parent = holder
	local nameText = Instance.new("TextLabel")
	nameText.AnchorPoint = Vector2.new(0.5, 0)
	nameText.Position = UDim2.fromScale(0.5, 0.86)
	nameText.Size = UDim2.fromScale(1.5, 0.12)
	nameText.BackgroundTransparency = 1
	nameText.Font = Theme.Fonts.Title
	nameText.TextScaled = true
	nameText.TextWrapped = true
	nameText.Text = shirt.DisplayName
	nameText.TextColor3 = Color3.new(1, 1, 1)
	nameText.TextStrokeTransparency = 0.1
	nameText.ZIndex = 7
	nameText.Parent = holder

	local scale = Instance.new("UIScale")
	scale.Scale = 0.1
	scale.Parent = holder

	-- กระสอบสำลักเสื้อออกมา
	tween(sackRoot, 0.07, { Size = UDim2.fromOffset(sackSize.X * 1.04, sackSize.Y * 0.95) })
	task.delay(0.07, function()
		tween(sackRoot, 0.4, { Size = UDim2.fromOffset(sackSize.X, sackSize.Y) }, Enum.EasingStyle.Elastic)
	end)
	confetti(start, 6, FABRIC, 0.5)
	burst(start, rarity.Color, 6 + order * 2, 90)

	local showScale = if order >= 4 then 1.15 elseif order >= 3 then 1.08 else 1
	tween(holder, 0.55, { Position = UDim2.fromOffset(show.X, show.Y), Rotation = 0 }, Enum.EasingStyle.Back)
	tween(scale, 0.55, { Scale = showScale }, Enum.EasingStyle.Back)
	task.wait(0.45)

	burst(show, rarity.Color, 10 + order * 4, 150 + order * 25)
	local banner: TextLabel? = nil
	if order >= 4 then
		flash(rarity.Color)
		banner = rarityBanner(rarity, show - Vector2.new(0, stageH * showScale * 0.5 + 10 * stageScale))
	elseif order >= 3 then
		flash(rarity.Color, 0.6)
	end
	tween(holder, 1.2, { Position = UDim2.fromOffset(show.X, show.Y - 10 * stageScale) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)

	holdFor(if order >= 5 then 2.4 elseif order >= 4 then 1.9 elseif order >= 3 then 1.4 else 1.05)

	-- บินเข้ากองมุมขวาบน
	if banner then
		tween(banner, 0.2, { TextTransparency = 1, TextStrokeTransparency = 1 })
		Debris:AddItem(banner, 0.25)
	end
	local target = counter.AbsolutePosition + counter.AbsoluteSize / 2
	tween(holder, 0.35, { Position = UDim2.fromOffset(target.X, target.Y), Rotation = 25 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
	tween(scale, 0.35, { Scale = 0.05 }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
	task.delay(0.35, function()
		holder:Destroy()
		counterText.Text = ("👕 %d/%d"):format(index, total)
		local pop = counter:FindFirstChildOfClass("UIScale")
		if pop then
			pop.Scale = 1.25
			tween(pop, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
		end
		burst(target, rarity.Color, 6, 50)
	end)

	if order >= 3 then
		tintBeams(WARM, 0.4)
		local _, _, _, length = cutLine()
		tween(openGlow, 0.4, { Size = UDim2.fromOffset(length * 1.04, sackSize.Y * 0.09) })
		tintRays(WARM, 0.85)
	end
	task.wait(0.2)
end

---------------------------------------------------------------------
-- โชว์ทั้งหมดตอนจบ
---------------------------------------------------------------------

local function showAll(shirts)
	local v = viewport()
	local sorted = ShirtCard.Sort(table.clone(shirts))
	local count = #sorted
	local columns = if count <= 5 then count else math.ceil(count / 2)
	local rows = math.ceil(count / columns)
	gridLayout.FillDirectionMaxCells = columns
	local width = columns * CARD.X + (columns - 1) * GRID_GAP
	local height = rows * CARD.Y + (rows - 1) * GRID_GAP
	grid.Size = UDim2.fromOffset(width, height)
	gridScale.Scale = math.min(1.25, v.X * 0.9 / width, v.Y * 0.52 / height)

	title.Text = ("ได้เสื้อ %d ตัว!"):format(count)
	for i, shirt in sorted do
		local rarity = Rarities.ByName[shirt.Rarity] or Rarities.List[1]
		local cell = Instance.new("Frame")
		cell.Name = "Cell" .. i
		cell.LayoutOrder = i
		cell.BackgroundTransparency = 1
		cell.Parent = grid
		local card = ShirtCard.Create(shirt)
		card.AnchorPoint = Vector2.new(0.5, 0.5)
		card.Position = UDim2.fromScale(0.5, 0.5)
		card.Size = UDim2.fromScale(1, 1)
		card.Parent = cell
		local scale = Instance.new("UIScale")
		scale.Scale = 0
		scale.Parent = card
		task.delay((i - 1) * 0.06, function()
			tween(scale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
			task.wait(0.05)
			local center = cell.AbsolutePosition + cell.AbsoluteSize / 2
			burst(center, rarity.Color, 4 + rarity.Order * 2, 80)
		end)
	end
end

---------------------------------------------------------------------
-- ลำดับทั้งหมด
---------------------------------------------------------------------

local function reset()
	for _, child in fxLayer:GetChildren() do
		child:Destroy()
	end
	for _, child in grid:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	tintRays(Theme.Dark.Accent, 0.92)
	overlay.BackgroundColor3 = Color3.new(0, 0, 0)
	overlay.BackgroundTransparency = 0.25
	summary.Text = ""
	summary.TextTransparency = 1
	closeButton.Visible = false
	counter.Visible = false
	sackRoot.Visible = true
	scissors.TextTransparency = 0
	skipHold = false
	hint.Position = UDim2.fromScale(0.5, 0.93)
end

-- ช่วงที่ข้ามได้: กระสอบตก → กรีด → เสื้อออกทีละตัว
local function playThrough(ordered)
	local v = viewport()

	-- 1) กระสอบตกลงมา กระแทก ยุบ ฝุ่นฟุ้ง
	phase = "slash"
	sackRoot.Position = UDim2.fromScale(0.5, -0.5)
	title.TextTransparency = 1
	hint.TextTransparency = 1
	overlay.BackgroundTransparency = 1
	gui.Enabled = true
	HudController:SetVisible(false, "sack") -- ซ่อนปุ่มซ้ายกับแถบเป้าหมาย ไม่ให้โผล่หลังหัวข้อ
	tween(overlay, 0.3, { BackgroundTransparency = 0.25 })
	tween(title, 0.4, { TextTransparency = 0 })
	tween(sackRoot, 0.38, { Position = sackBase() }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	task.wait(0.38)
	tween(sackRoot, 0.08, { Size = UDim2.fromOffset(sackSize.X * 1.1, sackSize.Y * 0.84) })
	dust(sackRoot.AbsolutePosition + Vector2.new(sackSize.X / 2, sackSize.Y * 0.92), sackSize.X)
	task.wait(0.08)
	tween(sackRoot, 0.55, { Size = UDim2.fromOffset(sackSize.X, sackSize.Y) }, Enum.EasingStyle.Elastic)
	task.wait(0.35)

	hint.Text = if UserInputService.TouchEnabled and not UserInputService.MouseEnabled
		then "ใช้นิ้วปาดผ่านกระสอบเพื่อกรีด"
		else "ลากเมาส์ผ่านกระสอบเพื่อกรีด"
	idleWobble = true
	SkipButton.SetActive(true)

	-- 2) กรีด
	waitForSlash()
	waitWhilePaused()
	SoundController:Play("Rip")
	playSlash()

	-- 3) เสื้อออกทีละตัว: เลื่อนกระสอบลงล่าง (ลำแสงตามไปด้วย) ให้มีที่โชว์เสื้อ
	local before = openingCenter()
	sackY = 0.84
	tween(sackRoot, 0.45, { Position = sackBase() }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	local dropBy = v.Y * (sackY - SACK_Y)
	tween(beamRoot, 0.45, { Position = UDim2.fromOffset(before.X, before.Y + dropBy + sackSize.Y * 0.02) }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
	task.wait(0.45)
	phase = "reveal"
	counterText.Text = ("👕 0/%d"):format(#ordered)
	counter.Visible = true
	hint.Text = "แตะจอเพื่อไปตัวต่อไป ▶"
	hint.Position = UDim2.fromScale(0.5, 0.06) -- กระสอบเลื่อนลงล่างแล้ว ย้ายคำใบ้ขึ้นบน
	tween(title, 0.3, { TextTransparency = 1 })
	tween(hint, 0.3, { TextTransparency = 0.4 })
	for i, shirt in ordered do
		waitWhilePaused()
		reveal(shirt, i, #ordered)
	end
	task.wait(0.35)
	waitWhilePaused()
end

-- เล่น playThrough จนจบหรือจนถูกข้าม
local function playOrSkip(ordered)
	local ended = Instance.new("BindableEvent")
	local finished = false
	local function finish()
		if not finished then
			finished = true
			skipAll = nil
			ended:Fire()
		end
	end
	local thread = task.spawn(function()
		playThrough(ordered)
		finish()
	end)
	local skipped = false
	if not finished then
		skipAll = function()
			skipped = true
			finish()
		end
		ended.Event:Wait()
	end
	ended:Destroy()
	SkipButton.SetActive(false)
	run += 1
	if not skipped then
		return
	end
	task.cancel(thread)
	for _, c in slashConnections do
		c:Disconnect()
	end
	idleWobble = false
	skipHold = false
	for _, child in fxLayer:GetChildren() do
		child:Destroy()
	end
end

local function show(sackTypeId: string, shirts)
	busy = true
	reset()
	sackY = SACK_Y

	local v = viewport()
	stageScale = math.clamp(math.min(v.X / 1400, v.Y / 800), 0.5, 1.3)
	layoutSack(sackTypeId)
	preloadArt()

	local sackType = SackTypes.Get(sackTypeId)
	title.Text = "เปิด" .. (if sackType then sackType.DisplayName else "กระสอบ")

	-- เรียงให้ของแรร์ออกท้ายสุด
	local reveals = ShirtCard.Sort(table.clone(shirts))
	local ordered = {}
	for i = #reveals, 1, -1 do
		table.insert(ordered, reveals[i])
	end

	playOrSkip(ordered)

	-- 4) กระสอบร่วงหาย แล้วโชว์ทั้งหมดทีเดียว
	phase = "done"
	beamsOn = false
	tween(hint, 0.2, { TextTransparency = 1 })
	for _, pivot in beamRoot:GetChildren() do
		local beam = pivot:FindFirstChild("Beam")
		if beam then
			tween(beam, 0.3, { Size = UDim2.fromOffset(0, 0) })
		end
	end
	tween(openGlow, 0.3, { Size = UDim2.fromOffset(0, 0) })
	tween(sackRoot, 0.45, { Position = UDim2.fromScale(0.5, 1.6) }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
	tween(counter, 0.3, { BackgroundTransparency = 1 })
	task.wait(0.45)
	sackRoot.Visible = false
	counter.Visible = false
	counter.BackgroundTransparency = 0.15
	tintRays(Theme.Dark.Accent, 0.88)
	flash(WARM, 0.5)

	showAll(shirts)
	tween(title, 0.3, { TextTransparency = 0 })

	local totalMin, totalMax = 0, 0
	for _, shirt in shirts do
		totalMin += shirt.PriceMin
		totalMax += shirt.PriceMax
	end
	summary.Text = ("มูลค่าประมาณรวม %s - %s"):format(ShirtCard.FormatMoney(totalMin), ShirtCard.FormatMoney(totalMax))
	task.wait(0.3 + #shirts * 0.06)
	tween(summary, 0.4, { TextTransparency = 0 })
	closeButton.Visible = true
	closeButton.Activated:Wait()

	gui.Enabled = false
	HudController:SetVisible(true, "sack")
	phase = "idle"
	busy = false
end

local function processQueue()
	if busy then
		return
	end
	while #queue > 0 do
		local item = table.remove(queue, 1)
		show(item.SackTypeId, item.Shirts)
	end
end

function SackOpenController:Start()
	createGui()
	-- โหลดรูปกระสอบไว้ก่อน จะได้ไม่ขึ้นเป็นกล่องว่างตอนเปิดครั้งแรก
	task.spawn(function()
		ContentProvider:PreloadAsync(SackArt.AllImages())
	end)
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("SackOpened") :: RemoteEvent
	remote.OnClientEvent:Connect(function(sackTypeId, shirts)
		table.insert(queue, { SackTypeId = sackTypeId, Shirts = shirts })
		processQueue()
	end)
end

return SackOpenController
