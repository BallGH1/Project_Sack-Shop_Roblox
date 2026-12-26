-- ShirtDetail: แผงรายละเอียดเสื้อ 1 ตัว (เปิดเมื่อกดการ์ดในคลัง แสดงด้านขวาของหน้าต่างคลัง)
--
--   ┌───────────────────────────┐
--   │ [Rare]                  X │
--   │ College Hoodie            │
--   │ ┌───────────────────────┐ │
--   │ │      เสื้อ 3D หมุนได้     │ │  ← ลากหมุน / ล้อเมาส์ซูม / ปุ่ม หน้า-หลัง
--   │ └───────────────────────┘ │
--   │ สภาพ  57%  สีซีดเล็กน้อย    │
--   │ ▓▓▓▓▓▓▓░░░░░░             │
--   │ ตำหนิ                      │
--   │  ✂ รอยขาด (กลาง) ซ่อมได้...  │
--   │ ราคาประเมิน ฿60 - ฿301      │
--   └───────────────────────────┘
--
--   local detail = ShirtDetail.new(parent)   -- detail.Frame (ขนาด DESIGN_WIDTH x สูงเต็ม parent)
--   detail:Show(shirt) / detail:Hide() / detail.Closed:Connect(...)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local Rarities = require(Config:WaitForChild("Rarities"))
local ShirtRules = require(Config:WaitForChild("ShirtRules"))
local ShirtCategories = require(Config:WaitForChild("ShirtCategories"))
local ShirtTemplates = require(Config:WaitForChild("ShirtTemplates"))
local Glyph = require(script.Parent:WaitForChild("Glyph"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local ShirtCard = require(script.Parent:WaitForChild("ShirtCard"))
local ShirtViewport = require(script.Parent:WaitForChild("ShirtViewport"))

local ShirtDetail = {}
ShirtDetail.__index = ShirtDetail

ShirtDetail.Width = 360

local DEFECT_INFO = {
	hole = { Icon = "✂️", Color = Color3.fromRGB(232, 104, 92), Fix = "ซ่อมได้ที่ร้านเย็บผ้า" },
	stain = { Icon = "💧", Color = Color3.fromRGB(214, 168, 90), Fix = "ซักออกได้ที่ร้านซักผ้า" },
	stretched = { Icon = "↔️", Color = Color3.fromRGB(126, 166, 236), Fix = "ซ่อมได้ที่ร้านเย็บผ้า" },
	faded = { Icon = "🌫️", Color = Color3.fromRGB(176, 176, 186), Fix = "ยังแก้ไม่ได้" },
}

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Theme.Fonts.Bold
	l.TextColor3 = Theme.Colors.Text
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Center
	l.TextSize = 16
	for key, value in props do
		(l :: any)[key] = value
	end
	l.Parent = parent
	return l
end

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

function ShirtDetail.new(parent: Instance)
	local self = setmetatable({}, ShirtDetail)
	local closedEvent = Instance.new("BindableEvent")
	self.Closed = closedEvent.Event
	self._closed = closedEvent

	local frame = Instance.new("Frame")
	frame.Name = "ShirtDetail"
	frame.Size = UDim2.new(0, ShirtDetail.Width, 1, 0)
	frame.BackgroundColor3 = Theme.Colors.Panel
	frame.Visible = false
	frame.Parent = parent
	corner(frame, 16)
	Theme.Stroke(frame, Theme.Colors.Stroke, 2)
	Theme.Gradient(frame, Color3.new(1, 1, 1), Color3.fromRGB(250, 244, 234))
	self.Frame = frame
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	self.PopScale = scale

	-- หัว: ป้าย rarity + ชื่อ + ปุ่มปิด
	local badge = text(frame, {
		Name = "Rarity",
		Position = UDim2.fromOffset(16, 14),
		Size = UDim2.fromOffset(110, 26),
		BackgroundTransparency = 0,
		Font = Theme.Fonts.Title,
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Color3.new(1, 1, 1),
	})
	corner(badge, 13)
	self.Badge = badge
	self.BadgeStroke = Theme.Stroke(badge, Color3.new(1, 1, 1), 1, 0.5)

	local close = Theme.Button(frame, "", "danger", UDim2.fromOffset(34, 34))
	Glyph.Draw(close, "Close", 15, Color3.new(1, 1, 1)).Position = UDim2.fromScale(0.5, 0.5)
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -12, 0, 10)
	close.TextSize = 18
	close.Font = Theme.Fonts.Title
	close.Activated:Connect(function()
		self:Hide()
	end)

	self.Name = text(frame, {
		Name = "ShirtName",
		Position = UDim2.fromOffset(16, 44),
		Size = UDim2.new(1, -32, 0, 34),
		Font = Theme.Fonts.Title,
		TextSize = 24,
		TextScaled = true,
		TextWrapped = true,
	})
	local nameLimit = Instance.new("UITextSizeConstraint")
	nameLimit.MaxTextSize = 24
	nameLimit.Parent = self.Name
	self.Category = text(frame, {
		Position = UDim2.fromOffset(16, 78),
		Size = UDim2.new(1, -32, 0, 18),
		Font = Theme.Fonts.Body,
		TextSize = 14,
		TextColor3 = Theme.Colors.Muted,
	})

	-- เวที 3D
	local stage = Instance.new("Frame")
	stage.Name = "Stage"
	stage.Position = UDim2.fromOffset(16, 104)
	stage.Size = UDim2.new(1, -32, 0, 250)
	stage.BackgroundColor3 = Color3.new(1, 1, 1)
	stage.ClipsDescendants = true
	stage.Parent = frame
	corner(stage, 12)
	self.Stage = stage
	self.StageGradient = Instance.new("UIGradient")
	self.StageGradient.Rotation = 90
	self.StageGradient.Parent = stage
	self.StageStroke = Theme.Stroke(stage, Color3.new(1, 1, 1), 1.5, 0.5)

	local floor = Instance.new("Frame")
	floor.AnchorPoint = Vector2.new(0.5, 0.5)
	floor.Position = UDim2.fromScale(0.5, 0.9)
	floor.Size = UDim2.fromScale(0.7, 0.1)
	floor.BackgroundColor3 = Color3.new(1, 1, 1)
	floor.BackgroundTransparency = 0.7
	floor.BorderSizePixel = 0
	floor.Parent = stage
	local floorCorner = Instance.new("UICorner")
	floorCorner.CornerRadius = UDim.new(1, 0)
	floorCorner.Parent = floor
	local floorFade = Instance.new("UIGradient")
	floorFade.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.5, 0.2),
		NumberSequenceKeypoint.new(1, 1),
	})
	floorFade.Parent = floor

	self.View = ShirtViewport.new({ Interactive = true, AutoSpin = 22, Pitch = 6 })
	self.View.Frame.ZIndex = 2
	self.View.Frame.Parent = stage

	-- ปุ่มหันหน้า/หลัง + คำแนะนำ
	local front = Theme.Button(stage, "ด้านหน้า", "secondary", UDim2.fromOffset(84, 28))
	front.Position = UDim2.fromOffset(8, 8)
	front.TextSize = 14
	front.ZIndex = 3
	front.Activated:Connect(function()
		self.View:SetYaw(0, true)
	end)
	local back = Theme.Button(stage, "ด้านหลัง", "secondary", UDim2.fromOffset(84, 28))
	back.Position = UDim2.fromOffset(98, 8)
	back.TextSize = 14
	back.ZIndex = 3
	back.Activated:Connect(function()
		self.View:SetYaw(180, true)
	end)
	text(stage, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -6),
		Size = UDim2.new(1, -16, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.Fonts.Body,
		TextSize = 13,
		TextColor3 = Color3.fromRGB(235, 228, 215),
		TextStrokeTransparency = 0.5,
		Text = "ลากเพื่อหมุน · ล้อเมาส์เพื่อซูม",
		ZIndex = 3,
	})

	-- รายละเอียดใต้รูป (เลื่อนได้)
	local info = Theme.Scroll(frame)
	info.Position = UDim2.fromOffset(16, 364)
	info.Size = UDim2.new(1, -24, 1, -376)
	self.Info = info
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 8)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = info

	return self
end

-- กล่องหัวข้อในส่วนรายละเอียด
local function section(parent: Instance, order: number, title: string, height: number): Frame
	local box = Instance.new("Frame")
	box.LayoutOrder = order
	box.Size = UDim2.new(1, -8, 0, height)
	box.BackgroundColor3 = Theme.Colors.PanelLight
	box.Parent = parent
	corner(box, 10)
	text(box, {
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -24, 0, 18),
		Font = Theme.Fonts.Bold,
		TextSize = 14,
		TextColor3 = Theme.Colors.Muted,
		Text = title,
	})
	return box
end

function ShirtDetail:_fillInfo(shirt)
	local info = self.Info
	for _, child in info:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local tier = ShirtRules.GetTier(shirt.Condition)

	-- สภาพ
	local cond = section(info, 1, "สภาพ", 66)
	text(cond, {
		Position = UDim2.fromOffset(12, 24),
		Size = UDim2.new(0.5, -12, 0, 24),
		Font = Theme.Fonts.Title,
		TextSize = 22,
		TextColor3 = Theme.Ink(tier.Color),
		Text = ("%d%%"):format(shirt.Condition),
	})
	text(cond, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 26),
		Size = UDim2.new(0.6, 0, 0, 20),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 15,
		TextColor3 = Theme.Ink(tier.Color),
		Text = tier.Label,
	})
	local bar = Instance.new("Frame")
	bar.Position = UDim2.fromOffset(12, 52)
	bar.Size = UDim2.new(1, -24, 0, 7)
	bar.BackgroundColor3 = Color3.fromRGB(217, 200, 176)
	bar.BorderSizePixel = 0
	bar.Parent = cond
	corner(bar, 4)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(math.clamp(shirt.Condition / 100, 0.03, 1), 1)
	fill.BackgroundColor3 = tier.Color
	fill.BorderSizePixel = 0
	fill.Parent = bar
	corner(fill, 4)

	-- ตำหนิ
	local defects = shirt.Defects or {}
	local rows = math.max(#defects, 1)
	local defectBox = section(info, 2, ("ตำหนิ (%d)"):format(#defects), 30 + rows * 44)
	if #defects == 0 then
		text(defectBox, {
			Position = UDim2.fromOffset(12, 30),
			Size = UDim2.new(1, -24, 0, 36),
			TextSize = 16,
			TextColor3 = Theme.Colors.Success,
			Text = "ไม่มีตำหนิ สภาพพร้อมขาย",
		})
	end
	for i, defectId in defects do
		local defect = ShirtRules.Defects[defectId]
		local style = DEFECT_INFO[defectId] or { Icon = "•", Color = Theme.Colors.Muted, Fix = "" }
		local name = if defect then defect.Name else defectId
		if defectId == "hole" then
			name ..= " (ขนาด" .. ShirtRules.DamageLevelNames[ShirtRules.DamageLevel(shirt.Condition)] .. ")"
		end
		local row = Instance.new("Frame")
		row.Position = UDim2.fromOffset(10, 28 + (i - 1) * 44)
		row.Size = UDim2.new(1, -20, 0, 38)
		row.BackgroundColor3 = style.Color
		row.BackgroundTransparency = 0.85
		row.Parent = defectBox
		corner(row, 8)
		Theme.Stroke(row, style.Color, 1, 0.6)
		text(row, {
			Position = UDim2.fromOffset(8, 0),
			Size = UDim2.fromOffset(26, 38),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = 18,
			Text = style.Icon,
		})
		text(row, {
			Position = UDim2.fromOffset(40, 2),
			Size = UDim2.new(1, -48, 0, 18),
			TextSize = 15,
			TextColor3 = Theme.Ink(style.Color),
			Text = name,
		})
		text(row, {
			Position = UDim2.fromOffset(40, 19),
			Size = UDim2.new(1, -48, 0, 16),
			Font = Theme.Fonts.Body,
			TextSize = 13,
			TextColor3 = Theme.Colors.Muted,
			Text = style.Fix,
		})
	end

	-- ราคา
	local heard = not shirt.IsGraded and shirt.Heard
	local priceBox = section(info, 3, if shirt.IsGraded then "มูลค่า (ตรวจเกรดแล้ว)" else "ราคาประเมิน", if heard then 80 else 58)
	if heard then
		text(priceBox, {
			Position = UDim2.fromOffset(12, 54),
			Size = UDim2.new(1, -24, 0, 18),
			Font = Theme.Fonts.Body,
			TextSize = 13,
			TextColor3 = Theme.Colors.Muted,
			Text = ("ตั้ง %s ลูกค้าบอก \"%s\""):format(ShirtCard.FormatMoney(shirt.HeardPrice), heard),
		})
	end
	local priceText = if shirt.IsGraded and shirt.TrueValue
		then ("%s · เกรด %d"):format(ShirtCard.FormatMoney(shirt.TrueValue), shirt.Grade)
		else ShirtCard.FormatMoney(shirt.PriceMin) .. " - " .. ShirtCard.FormatMoney(shirt.PriceMax)
	text(priceBox, {
		Position = UDim2.fromOffset(12, 26),
		Size = UDim2.new(1, -24, 0, 26),
		Font = Theme.Fonts.Title,
		TextSize = 22,
		TextColor3 = Theme.Colors.Money,
		Text = priceText,
	})

	if shirt.OnDisplay then
		local tag = section(info, 4, "สถานะ", 52)
		text(tag, {
			Position = UDim2.fromOffset(12, 24),
			Size = UDim2.new(1, -24, 0, 22),
			TextSize = 16,
			TextColor3 = Theme.Ink(Theme.Colors.Accent),
			Text = "วางขายอยู่บนราวในร้าน",
		})
	end
end

function ShirtDetail:Show(shirt)
	local rarity = Rarities.ByName[shirt.Rarity] or Rarities.List[1]
	local template = ShirtTemplates.Get(shirt.TemplateId)
	self.Shirt = shirt

	self.Badge.Text = rarity.Name
	self.Badge.BackgroundColor3 = rarity.Color:Lerp(Color3.new(0, 0, 0), 0.3)
	self.BadgeStroke.Color = rarity.Color:Lerp(Color3.new(1, 1, 1), 0.4)
	self.Name.Text = shirt.DisplayName
	local category = template and ShirtCategories.Get(template.Category)
	self.Category.Text = if category then ("%s หมวด%s"):format(category.Icon, category.Name) else ""
	self.StageGradient.Color = ColorSequence.new(
		rarity.Color:Lerp(Color3.new(1, 1, 1), 0.15),
		rarity.Color:Lerp(Color3.fromRGB(40, 24, 14), 0.6)
	)
	self.StageStroke.Color = rarity.Color

	self.View:SetShirt(shirt)
	self.View:SetYaw(0, true)
	self:_fillInfo(shirt)

	if not self.Frame.Visible then
		self.Frame.Visible = true
		self.PopScale.Scale = 0.92
		game:GetService("TweenService")
			:Create(self.PopScale, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
			:Play()
	end
end

function ShirtDetail:Hide()
	if not self.Frame.Visible then
		return
	end
	self.Frame.Visible = false
	self.Shirt = nil
	self.View:SetShirt(nil)
	self._closed:Fire()
end

function ShirtDetail:IsOpen(): boolean
	return self.Frame.Visible
end

return ShirtDetail
