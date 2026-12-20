-- ShirtCard: การ์ดแสดงเสื้อ 1 ตัว (ใช้ทั้งตอนเปิดกระสอบ คลัง ราว ซัก ซ่อม)
-- ขนาดการ์ดกำหนดจากภายนอก (เช่น CellSize ของ UIGridLayout) ข้างในใช้ scale ทั้งหมด
-- สัดส่วนที่ออกแบบไว้: ShirtCard.Size (กว้าง:สูง ≈ 0.73)
--
--  ┌──────────────────────┐
--  │ [Uncommon]   วางขาย │  ← ป้าย rarity + ป้ายวางขาย (ในกรอบรูป)
--  │        👕            │  ← กรอบรูปไล่สีตาม rarity + แสงพื้น + เงาเสื้อ (Epic+ มีแสงวาบวิ่ง)
--  ├──────────────────────┤
--  │   College Hoodie     │  ← ชื่อ
--  │ สภาพ           57%  │
--  │ ▓▓▓▓▓▓▓░░░░░░░░░░░  │  ← แถบสภาพ (สีตามระดับสภาพ)
--  │  ฿60 - ฿301          │  ← ราคา
--  └──────────────────────┘
--  รายละเอียดอื่น (ตำหนิ, รูป 3D) อยู่ในหน้าดูรายละเอียด (UI/ShirtDetail)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local Rarities = require(Config:WaitForChild("Rarities"))
local ShirtRules = require(Config:WaitForChild("ShirtRules"))
local DefectOverlays = require(Config:WaitForChild("DefectOverlays"))
local ShirtCategories = require(Config:WaitForChild("ShirtCategories"))
local ShirtTemplates = require(Config:WaitForChild("ShirtTemplates"))
local Theme = require(script.Parent:WaitForChild("Theme"))

local ShirtCard = {}

-- ขนาดมาตรฐานของการ์ด (ใช้เป็น CellSize ในหน้าต่างต่าง ๆ)
ShirtCard.Size = Vector2.new(194, 266)

function ShirtCard.FormatMoney(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "฿" .. (formatted:gsub("^,", ""))
end

-- ข้อความขนาดพอดีกล่อง มีระยะห่างบน/ล่าง (สระ/วรรณยุกต์ไทยไม่ชนขอบ)
-- คืนกล่องนอก (ใส่พื้นหลัง/มุมมน/เส้นขอบได้) ข้างในมี TextLabel ชื่อ "Text" ที่หดเข้าตาม PadX/PadY
-- (ไม่ใช้ UIPadding แบบ scale เพราะมันคิดจากขนาดของ parent ทำให้ตัวหนังสือเล็กผิดปกติ)
local TEXT_PROPS = { Text = true, Font = true, TextColor3 = true, TextXAlignment = true, TextTransparency = true }

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local padY = props.PadY or 0.12
	local padX = props.PadX or 0
	local box = Instance.new("TextLabel")
	box.BackgroundTransparency = 1
	box.Text = ""
	box.ZIndex = 3
	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.AnchorPoint = Vector2.new(0.5, 0.5)
	text.Position = UDim2.fromScale(0.5, 0.5)
	text.Size = UDim2.fromScale(1 - padX * 2, 1 - padY * 2)
	text.BackgroundTransparency = 1
	text.TextScaled = true
	text.TextWrapped = true -- ต้องเปิด ไม่งั้น TextScaled ใต้ UIScale คำนวณตัวหนังสือเล็กผิดปกติ
	text.Font = Theme.Fonts.Bold
	text.TextColor3 = Theme.Colors.Text
	for key, value in props do
		if key == "PadX" or key == "PadY" then
			continue
		elseif TEXT_PROPS[key] then
			(text :: any)[key] = value
		else
			(box :: any)[key] = value
		end
	end
	text.ZIndex = box.ZIndex
	text.Parent = box
	box.Parent = parent
	return box
end

local function corner(parent: Instance, radius: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = radius
	c.Parent = parent
end

local function gradient(parent: Instance, rotation: number, colors: { Color3 }, transparency: { number }?)
	local g = Instance.new("UIGradient")
	g.Rotation = rotation
	local keys = {}
	for i, color in colors do
		table.insert(keys, ColorSequenceKeypoint.new((i - 1) / math.max(#colors - 1, 1), color))
	end
	g.Color = ColorSequence.new(keys)
	if transparency then
		local tkeys = {}
		for i, t in transparency do
			table.insert(tkeys, NumberSequenceKeypoint.new((i - 1) / math.max(#transparency - 1, 1), t))
		end
		g.Transparency = NumberSequence.new(tkeys)
	end
	g.Parent = parent
	return g
end

local RAINBOW = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 60, 60)),
	ColorSequenceKeypoint.new(0.25, Color3.fromRGB(255, 220, 60)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(80, 230, 120)),
	ColorSequenceKeypoint.new(0.75, Color3.fromRGB(80, 160, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(220, 90, 255)),
})

local function addRainbow(stroke: UIStroke, card: Frame)
	local g = Instance.new("UIGradient")
	g.Color = RAINBOW
	g.Parent = stroke
	local connection = RunService.RenderStepped:Connect(function(dt)
		g.Rotation = (g.Rotation + dt * 120) % 360
	end)
	card.Destroying:Connect(function()
		connection:Disconnect()
	end)
end

-- แสงวาบวิ่งผ่านกรอบรูปเป็นระยะ (Epic ขึ้นไป)
local function addShine(panel: Frame, card: Frame)
	local shine = Instance.new("Frame")
	shine.Name = "Shine"
	shine.Size = UDim2.fromScale(1, 1)
	shine.BackgroundColor3 = Color3.new(1, 1, 1)
	shine.BorderSizePixel = 0
	shine.ZIndex = 6
	shine.Parent = panel
	corner(shine, UDim.new(0.08, 0))
	local g = Instance.new("UIGradient")
	g.Rotation = 25
	g.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.42, 1),
		NumberSequenceKeypoint.new(0.5, 0.55),
		NumberSequenceKeypoint.new(0.58, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	g.Offset = Vector2.new(-1, 0)
	g.Parent = shine
	local tween = TweenService:Create(
		g,
		TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, -1, false, 1.6),
		{ Offset = Vector2.new(1, 0) }
	)
	tween:Play()
	card.Destroying:Connect(function()
		tween:Cancel()
	end)
end

-- รูปที่ใช้แสดงเสื้อแบบนี้ คืน (imageId, ต้องตัดครึ่งซ้ายไหม)
function ShirtCard.GetImage(template): (number, boolean)
	if not template then
		return 0, false
	end
	if (template.TextureId or 0) > 0 then
		return template.TextureId, true -- รูป 1024x512: ครึ่งซ้ายคือด้านหน้า
	elseif (template.ShirtImageId or 0) > 0 then
		return template.ShirtImageId, false
	elseif (template.GraphicId or 0) > 0 then
		return template.GraphicId, false
	end
	return 0, false
end

-- สีย้อมของแบบเสื้อ (ใส่ให้ ImageColor3)
function ShirtCard.GetTint(template): Color3
	return if template and template.Tint then template.Tint else Color3.new(1, 1, 1)
end

-- แสดงเฉพาะครึ่งซ้าย (ด้านหน้า) ของรูปเสื้อ 1024x512
function ShirtCard.CropFront(image: ImageLabel)
	image.ImageRectOffset = Vector2.new(0, 0)
	image.ImageRectSize = Vector2.new(512, 512)
end

-- รูปเสื้อ + ตำหนิทับ ลงใน box (ใช้ scale ทั้งหมด)
local function buildShirtImage(box: Frame, shirt)
	local template = ShirtTemplates.Get(shirt.TemplateId)
	local imageId, cropHalf = ShirtCard.GetImage(template)

	if imageId <= 0 then
		label(box, {
			Name = "Icon",
			Size = UDim2.fromScale(1, 1),
			Text = "👕",
			PadY = 0.1,
		})
		return
	end

	-- เงาเสื้อ (รูปเดิมสีดำ เลื่อนลงนิด) ให้ดูลอยจากพื้น
	local shadow = Instance.new("ImageLabel")
	shadow.Name = "Shadow"
	shadow.AnchorPoint = Vector2.new(0.5, 0.5)
	shadow.Position = UDim2.fromScale(0.52, 0.535)
	shadow.Size = UDim2.fromScale(1, 1)
	shadow.BackgroundTransparency = 1
	shadow.ScaleType = Enum.ScaleType.Fit
	shadow.Image = "rbxassetid://" .. imageId
	shadow.ImageColor3 = Color3.new(0, 0, 0)
	shadow.ImageTransparency = 0.55
	shadow.ZIndex = 3
	shadow.Parent = box

	local image = Instance.new("ImageLabel")
	image.Name = "Graphic"
	image.Size = UDim2.fromScale(1, 1)
	image.BackgroundTransparency = 1
	image.ScaleType = Enum.ScaleType.Fit
	image.Image = "rbxassetid://" .. imageId
	image.ImageColor3 = ShirtCard.GetTint(template)
	image.ZIndex = 4
	image.Parent = box
	if cropHalf then
		ShirtCard.CropFront(image)
		ShirtCard.CropFront(shadow)
	end

	-- ตำหนิแบบชั้นทับ (รูปเดียวกับที่ซ้อนบนเสื้อ 3D) — ใช้ได้เมื่อรูปเสื้อเป็น texture แบบใหม่ (ครึ่งซ้าย = ด้านหน้า)
	local layers = if cropHalf then DefectOverlays.Layers(shirt) else {}
	for order, defectId in { "faded", "stain", "hole" } do
		local overlayId = layers[defectId]
		if overlayId then
			local overlay = Instance.new("ImageLabel")
			overlay.Name = "Defect_" .. defectId
			overlay.Size = UDim2.fromScale(1, 1)
			overlay.BackgroundTransparency = 1
			overlay.ScaleType = Enum.ScaleType.Fit
			overlay.Image = "rbxassetid://" .. overlayId
			overlay.ZIndex = 4 + order
			ShirtCard.CropFront(overlay)
			overlay.Parent = box
		end
	end

	-- คราบเปื้อน (ตำแหน่งเดียวกับบนราว) — แบบเดิม ใช้เมื่อยังไม่มีชั้นทับ
	if table.find(shirt.Defects or {}, "stain") and not layers.stain then
		for index, spot in ShirtRules.StainSpots(shirt.Id) do
			local blot = Instance.new("Frame")
			blot.Name = "Stain" .. index
			blot.AnchorPoint = Vector2.new(0.5, 0.5)
			blot.Position = UDim2.fromScale(0.5 + spot.X * 0.6, 0.5 - spot.Y * 0.8)
			blot.Size = UDim2.fromScale(spot.Size * 0.6, spot.Size * 0.9)
			blot.BackgroundColor3 = spot.Color
			blot.BackgroundTransparency = 0.3
			blot.BorderSizePixel = 0
			blot.ZIndex = 5
			blot.Parent = box
			corner(blot, UDim.new(0.5, 0))
		end
	end

	-- รอยขาด (ตำแหน่ง/ขนาดเดียวกับบนราว) — แบบเดิม ใช้เมื่อยังไม่มีชั้นทับ
	if table.find(shirt.Defects or {}, "hole") and not layers.hole then
		local spot = ShirtRules.HoleSpot(shirt.Id)
		local level = ShirtRules.DamageLevel(shirt.Condition)
		local width = ({ 0.16, 0.24, 0.32 })[level] * 0.6
		for index, part in { { 1.2, 0.16, Color3.fromRGB(240, 232, 215), 0.2 }, { 1, 0.1, Color3.fromRGB(22, 18, 16), 0 } } do
			local tear = Instance.new("Frame")
			tear.Name = "Hole" .. index
			tear.AnchorPoint = Vector2.new(0.5, 0.5)
			tear.Position = UDim2.fromScale(0.5 + spot.X * 0.6, 0.5 - spot.Y * 0.8)
			tear.Size = UDim2.fromScale(width * part[1], part[2] * part[1])
			tear.Rotation = -spot.Angle
			tear.BackgroundColor3 = part[3]
			tear.BackgroundTransparency = part[4]
			tear.BorderSizePixel = 0
			tear.ZIndex = 5 + index
			tear.Parent = box
			corner(tear, UDim.new(0.5, 0))
		end
	end
end

-- shirt = ข้อมูลแบบ public จาก server
function ShirtCard.Create(shirt): Frame
	local rarity = Rarities.ByName[shirt.Rarity] or Rarities.List[1]
	local tier = ShirtRules.GetTier(shirt.Condition)
	local dark = rarity.Color:Lerp(Color3.new(0, 0, 0), 0.72)

	-- ตัวการ์ด
	local card = Instance.new("Frame")
	card.Name = "ShirtCard"
	card.Size = UDim2.fromOffset(ShirtCard.Size.X, ShirtCard.Size.Y)
	card.BackgroundColor3 = Color3.new(1, 1, 1)
	card.BorderSizePixel = 0
	gradient(card, 90, { Color3.fromRGB(58, 49, 43), Color3.fromRGB(30, 25, 22) })
	corner(card, UDim.new(0.065, 0))

	local stroke = Instance.new("UIStroke")
	stroke.Color = rarity.Color
	stroke.Thickness = if rarity.Order >= 4 then 3 else 2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = card
	if rarity.Name == "Mythic" and not shirt.Gold then
		stroke.Color = Color3.new(1, 1, 1)
		addRainbow(stroke, card)
	end

	if shirt.Gold then
		stroke.Color = ShirtRules.GoldColor
		stroke.Thickness = 4
	end

	-- กรอบรูป: ไล่สี rarity จากบนลงล่าง
	local panel = Instance.new("Frame")
	panel.Name = "ArtPanel"
	panel.Position = UDim2.fromScale(0.05, 0.036)
	panel.Size = UDim2.fromScale(0.9, 0.56)
	panel.BackgroundColor3 = Color3.new(1, 1, 1)
	panel.BorderSizePixel = 0
	panel.ZIndex = 2
	panel.Parent = card
	gradient(panel, 90, { rarity.Color:Lerp(Color3.new(0, 0, 0), 0.12), rarity.Color:Lerp(Color3.new(0, 0, 0), 0.5), dark })
	corner(panel, UDim.new(0.08, 0))
	local panelStroke = Instance.new("UIStroke")
	panelStroke.Color = rarity.Color:Lerp(Color3.new(1, 1, 1), 0.35)
	panelStroke.Transparency = 0.55
	panelStroke.Thickness = 1
	panelStroke.Parent = panel

	-- แสงพื้นใต้เสื้อ
	local floor = Instance.new("Frame")
	floor.Name = "Floor"
	floor.AnchorPoint = Vector2.new(0.5, 0.5)
	floor.Position = UDim2.fromScale(0.5, 0.88)
	floor.Size = UDim2.fromScale(0.78, 0.14)
	floor.BackgroundColor3 = rarity.Color:Lerp(Color3.new(1, 1, 1), 0.5)
	floor.BackgroundTransparency = 0.55
	floor.BorderSizePixel = 0
	floor.ZIndex = 2
	floor.Parent = panel
	corner(floor, UDim.new(1, 0))
	gradient(floor, 0, { Color3.new(1, 1, 1), Color3.new(1, 1, 1) }, { 1, 0.3, 1 })

	local box = Instance.new("Frame")
	box.Name = "IconBg" -- ชื่อเดิม (เผื่อสคริปต์อื่นอ้างถึง)
	box.AnchorPoint = Vector2.new(0.5, 0.5)
	box.Position = UDim2.fromScale(0.5, 0.56)
	box.Size = UDim2.fromScale(0.84, 0.8)
	box.BackgroundTransparency = 1
	box.ZIndex = 3
	box.Parent = panel
	buildShirtImage(box, shirt)

	-- ป้าย rarity มุมซ้ายบน
	local badge = label(panel, {
		Name = "Rarity",
		Position = UDim2.fromScale(0.045, 0.05),
		Size = UDim2.fromScale(0.56, 0.18),
		BackgroundTransparency = 0,
		BackgroundColor3 = rarity.Color:Lerp(Color3.new(0, 0, 0), 0.3),
		Text = rarity.Name,
		Font = Theme.Fonts.Title,
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 7,
		PadY = 0.16,
		PadX = 0.09,
	})
	corner(badge, UDim.new(1, 0))
	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	badgeStroke.Color = rarity.Color:Lerp(Color3.new(1, 1, 1), 0.4)
	badgeStroke.Thickness = 1
	badgeStroke.Parent = badge

	if rarity.Order >= 4 or shirt.Gold then
		addShine(panel, card)
	end
	if shirt.Gold then
		local goldTag = label(panel, {
			Name = "Gold",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0.045, 0.95),
			Size = UDim2.fromScale(0.5, 0.18),
			BackgroundTransparency = 0,
			BackgroundColor3 = ShirtRules.GoldColor,
			Text = "⭐ ป้ายทอง",
			Font = Theme.Fonts.Title,
			TextColor3 = Color3.fromRGB(70, 42, 8),
			ZIndex = 8,
			PadY = 0.14,
			PadX = 0.07,
		})
		corner(goldTag, UDim.new(1, 0))
	end

	-- หมวดเสื้อ มุมขวาล่างของรูป (ลูกค้าถามหาเป็นหมวด) หมวดที่เป็นเทรนด์อยู่มีขอบทอง
	local template = ShirtTemplates.Get(shirt.TemplateId)
	local category = template and ShirtCategories.Get(template.Category)
	if category then
		local chip = label(panel, {
			Name = "Category",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.fromScale(0.955, 0.95),
			Size = UDim2.fromScale(0.2, 0.2),
			SizeConstraint = Enum.SizeConstraint.RelativeXX,
			BackgroundTransparency = 0,
			BackgroundColor3 = category.Color:Lerp(Color3.new(0, 0, 0), 0.45),
			Text = category.Icon,
			ZIndex = 7,
			PadY = 0.14,
		})
		corner(chip, UDim.new(1, 0))
		if ReplicatedStorage:GetAttribute("TrendCategory") == category.Id then
			local trendStroke = Instance.new("UIStroke")
			trendStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			trendStroke.Color = Theme.Colors.Money
			trendStroke.Thickness = 3
			trendStroke.Parent = chip
		end
	end

	-- ป้าย "วางขายอยู่" มุมขวาบน
	if shirt.OnDisplay then
		local tag = label(panel, {
			Name = "OnDisplay",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(0.955, 0.05),
			Size = UDim2.fromScale(0.4, 0.18),
			BackgroundTransparency = 0,
			BackgroundColor3 = Color3.fromRGB(214, 120, 40),
			Text = "วางขายอยู่",
			ZIndex = 7,
			PadY = 0.16,
			PadX = 0.07,
		})
		corner(tag, UDim.new(1, 0))
	end

	-- ชื่อ
	label(card, {
		Name = "Name",
		Position = UDim2.fromScale(0.05, 0.612),
		Size = UDim2.fromScale(0.9, 0.1),
		Text = shirt.DisplayName,
		Font = Theme.Fonts.Title,
		TextColor3 = Color3.new(1, 1, 1),
		PadY = 0.06,
	})

	-- สภาพ: ข้อความ + แถบ
	label(card, {
		Name = "ConditionLabel",
		Position = UDim2.fromScale(0.07, 0.722),
		Size = UDim2.fromScale(0.5, 0.068),
		Text = "สภาพ",
		Font = Theme.Fonts.Bold,
		TextColor3 = Theme.Colors.Muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		PadY = 0.04,
	})
	label(card, {
		Name = "Condition",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(0.93, 0.722),
		Size = UDim2.fromScale(0.4, 0.068),
		Text = ("%d%%"):format(shirt.Condition),
		TextColor3 = tier.Color,
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Theme.Fonts.Title,
		PadY = 0.02,
	})
	local barBg = Instance.new("Frame")
	barBg.Name = "ConditionBar"
	barBg.Position = UDim2.fromScale(0.07, 0.8)
	barBg.Size = UDim2.fromScale(0.86, 0.026)
	barBg.BackgroundColor3 = Color3.fromRGB(18, 15, 13)
	barBg.BorderSizePixel = 0
	barBg.ZIndex = 3
	barBg.Parent = card
	corner(barBg, UDim.new(1, 0))
	local barFill = Instance.new("Frame")
	barFill.Name = "Fill"
	barFill.Size = UDim2.fromScale(math.clamp(shirt.Condition / 100, 0.03, 1), 1)
	barFill.BackgroundColor3 = Color3.new(1, 1, 1)
	barFill.BorderSizePixel = 0
	barFill.ZIndex = 4
	barFill.Parent = barBg
	corner(barFill, UDim.new(1, 0))
	gradient(barFill, 0, { tier.Color:Lerp(Color3.new(0, 0, 0), 0.25), tier.Color:Lerp(Color3.new(1, 1, 1), 0.2) })

	-- ราคา
	local priceText
	if shirt.IsGraded and shirt.TrueValue then
		priceText = ("%s · เกรด %d"):format(ShirtCard.FormatMoney(shirt.TrueValue), shirt.Grade)
	else
		priceText = ShirtCard.FormatMoney(shirt.PriceMin) .. " - " .. ShirtCard.FormatMoney(shirt.PriceMax)
	end
	local price = label(card, {
		Name = "Price",
		Position = UDim2.fromScale(0.05, 0.86),
		Size = UDim2.fromScale(0.9, 0.1),
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.fromRGB(20, 17, 15),
		Text = priceText,
		Font = Theme.Fonts.Title,
		TextColor3 = Theme.Colors.Money,
		PadY = 0.14,
		PadX = 0.06,
	})
	corner(price, UDim.new(1, 0))
	local priceStroke = Instance.new("UIStroke")
	priceStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	priceStroke.Color = Theme.Colors.Money
	priceStroke.Transparency = 0.75
	priceStroke.Thickness = 1
	priceStroke.Parent = price

	return card
end

-- เรียงเสื้อ: rarity สูงก่อน แล้วสภาพดีก่อน
function ShirtCard.Sort(shirts)
	table.sort(shirts, function(a, b)
		if (a.Gold == true) ~= (b.Gold == true) then
			return a.Gold == true
		end
		local ra = Rarities.ByName[a.Rarity]
		local rb = Rarities.ByName[b.Rarity]
		local oa = if ra then ra.Order else 0
		local ob = if rb then rb.Order else 0
		if oa ~= ob then
			return oa > ob
		end
		return a.Condition > b.Condition
	end)
	return shirts
end

return ShirtCard
