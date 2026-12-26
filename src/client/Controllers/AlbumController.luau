-- AlbumController: อัลบั้มสะสมเสื้อ (ปุ่ม "อัลบั้ม" แถบซ้าย หรือกด H)
-- โชว์เสื้อทุกแบบในเกม แยกตามหมวด แบบละ 3 ช่อง (เคยได้ / สภาพดี / ป้ายทอง) ครบหมวดได้ของแต่งร้านพิเศษ
--   เคยได้แล้ว → รูปเสื้อเต็ม + ชื่อ (ขายไปแล้วก็ยังนับ)
--   ยังไม่เคยได้ → เงาดำ + "???"

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local Rarities = require(Config:WaitForChild("Rarities"))
local ShirtTemplates = require(Config:WaitForChild("ShirtTemplates"))
local ShirtCategories = require(Config:WaitForChild("ShirtCategories"))
local ShirtRules = require(Config:WaitForChild("ShirtRules"))
local Furniture = require(Config:WaitForChild("Furniture"))
local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))
local ShirtCard = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("ShirtCard"))
local HudController = require(script.Parent:WaitForChild("HudController"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local AlbumController = {}

local gui: ScreenGui
local window
local scroll: ScrollingFrame
local totalFill: Frame
local loading = false

local prizes: { [string]: any } = {} -- [หมวด] = ของรางวัล
for _, def in Furniture.List do
	if def.Reward then
		prizes[def.Reward] = def
	end
end

local function clearScroll()
	for _, child in scroll:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- ช่อง 3 แบบใต้การ์ด: ธรรมดา / สภาพดี 90% ขึ้นไป / ป้ายทอง
local SLOTS = {
	{ Icon = "👕", Color = Color3.fromRGB(120, 190, 255) },
	{ Icon = "✨", Color = Color3.fromRGB(110, 230, 120) },
	{ Icon = "⭐", Color = ShirtRules.GoldColor },
}

local function makeCard(template, have: { boolean }, parent: Instance, order: number)
	local rarity = Rarities.Get(template.Rarity)
	local owned = have[1]
	local card = Instance.new("Frame")
	card.LayoutOrder = order
	card.BackgroundColor3 = if owned then Theme.Colors.PanelLight else Theme.Colors.Backdrop
	card.Parent = parent
	Theme.Corner(card, 12)
	Theme.Stroke(card, if have[3] then ShirtRules.GoldColor else rarity.Color, if have[3] then 3 else 2, if owned then 0 else 0.6)

	local imageId, cropHalf = ShirtCard.GetImage(template)
	local image = Instance.new("ImageLabel")
	image.Size = UDim2.new(1, -16, 0, 90)
	image.Position = UDim2.fromOffset(8, 8)
	image.BackgroundTransparency = 1
	image.ScaleType = Enum.ScaleType.Fit
	image.Image = "rbxassetid://" .. imageId
	image.ImageColor3 = ShirtCard.GetTint(template)
	if cropHalf then
		ShirtCard.CropFront(image)
	end
	if not owned then
		-- เงาดำ: ยังไม่เคยได้
		image.ImageColor3 = Color3.fromRGB(92, 70, 54)
		image.ImageTransparency = 0.45
	end
	image.Parent = card
	Theme.Text(card, {
		Position = UDim2.fromOffset(6, 100),
		Size = UDim2.new(1, -12, 0, 32),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		TextSize = 13,
		TextColor3 = if owned then Theme.Colors.Text else Theme.Colors.Muted,
		Text = if owned then template.DisplayName else rarity.Name,
	})
	for index, slot in SLOTS do
		local pip = Theme.Text(card, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, (index - 2) * 34, 0, 136),
			Size = UDim2.fromOffset(28, 28),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = 16,
			TextTransparency = if have[index] then 0 else 0.75,
			BackgroundTransparency = if have[index] then 0.55 else 0.2,
			BackgroundColor3 = if have[index] then slot.Color else Theme.Colors.Backdrop,
			Text = slot.Icon,
		})
		Theme.Corner(pip, 14)
	end
end

local function render(collected: { [string]: boolean }, album: { [string]: { Fine: boolean?, Gold: boolean? } })
	clearScroll()
	local total, owned, gold = 0, 0, 0
	Theme.Text(scroll, {
		LayoutOrder = 0,
		Size = UDim2.new(1, -8, 0, 24),
		TextSize = 15,
		TextColor3 = Theme.Colors.Muted,
		Text = ("👕 เคยได้    ✨ สภาพ %d%% ขึ้นไป (ซักหรือเย็บช่วยได้)    ⭐ ป้ายทอง 1 ใน %d"):format(ShirtRules.FineCondition, ShirtRules.GoldOdds),
	})

	for categoryIndex, category in ShirtCategories.List do
		local templates = table.clone(ShirtTemplates.ByCategory[category.Id] or {})
		table.sort(templates, function(a, b)
			return Rarities.Get(a.Rarity).Order > Rarities.Get(b.Rarity).Order
		end)
		local have, need = 0, #templates * 2
		local slots = {}
		for _, template in templates do
			local page = album[template.Id] or {}
			local row = { collected[template.Id] == true, page.Fine == true, page.Gold == true }
			slots[template.Id] = row
			have += (if row[1] then 1 else 0) + (if row[2] then 1 else 0)
			gold += if row[3] then 1 else 0
			owned += if row[1] then 1 else 0
			total += 1
		end

		local header = Instance.new("Frame")
		header.LayoutOrder = categoryIndex * 2
		header.Size = UDim2.new(1, -8, 0, 58)
		header.BackgroundColor3 = Theme.Colors.PanelLighter
		header.Parent = scroll
		Theme.Corner(header, 10)
		Theme.Text(header, {
			Position = UDim2.fromOffset(14, 6),
			Size = UDim2.new(0.5, 0, 0, 26),
			Font = Theme.Fonts.Title,
			TextSize = 20,
			Text = category.Icon .. " " .. category.Name,
		})
		local prize = prizes[category.Id]
		local done = prize ~= nil and Players.LocalPlayer:GetAttribute("Reward_" .. prize.Id) == true
		Theme.Text(header, {
			Position = UDim2.fromOffset(14, 32),
			Size = UDim2.new(1, -250, 0, 20),
			TextSize = 14,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextColor3 = if done then Theme.Colors.Success else Theme.Colors.AccentDark,
			Text = if not prize
				then ""
				elseif done then ("ได้ %s แล้ว วางฟรีในโหมดตกแต่ง"):format(prize.DisplayName)
				else ("ครบหมวดได้ %s"):format(prize.DisplayName),
		})
		local bar = Instance.new("Frame")
		bar.AnchorPoint = Vector2.new(1, 0.5)
		bar.Position = UDim2.new(1, -80, 0.5, 0)
		bar.Size = UDim2.fromOffset(140, 10)
		bar.BackgroundColor3 = Theme.Colors.Backdrop
		bar.Parent = header
		Theme.Corner(bar, 5)
		local fill = Instance.new("Frame")
		fill.Size = UDim2.fromScale(have / math.max(need, 1), 1)
		fill.BackgroundColor3 = category.Color
		fill.Parent = bar
		Theme.Corner(fill, 5)
		Theme.Text(header, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(60, 24),
			TextXAlignment = Enum.TextXAlignment.Right,
			Font = Theme.Fonts.Title,
			TextSize = 16,
			TextColor3 = if have == need then Theme.Colors.Success else Theme.Colors.Text,
			Text = ("%d/%d"):format(have, need),
		})

		local body = Instance.new("Frame")
		body.LayoutOrder = categoryIndex * 2 + 1
		body.Size = UDim2.new(1, -8, 0, 0)
		body.AutomaticSize = Enum.AutomaticSize.Y
		body.BackgroundTransparency = 1
		body.Parent = scroll
		local grid = Instance.new("UIGridLayout")
		grid.CellSize = UDim2.fromOffset(124, 172)
		grid.CellPadding = UDim2.fromOffset(10, 10)
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = body
		for index, template in templates do
			makeCard(template, slots[template.Id], body, index)
		end
	end

	window.SubtitleLabel.Text = ("เคยได้ %d จาก %d แบบ   ป้ายทอง %d"):format(owned, total, gold)
	totalFill.Size = UDim2.fromScale(if total > 0 then owned / total else 0, 1)
end

local function refresh()
	if loading then
		return
	end
	loading = true
	window.SubtitleLabel.Text = "กำลังโหลด..."
	local remote = Remotes:WaitForChild("GetInventory") :: RemoteFunction
	local result
	for _ = 1, 3 do
		local ok, response = pcall(remote.InvokeServer, remote)
		if ok and response then
			result = response
			break
		end
		task.wait(0.4)
	end
	loading = false
	if not result then
		window.SubtitleLabel.Text = "โหลดไม่สำเร็จ ลองเปิดใหม่อีกครั้ง"
		return
	end
	local collected = {}
	for _, templateId in result.Collection or {} do
		collected[templateId] = true
	end
	render(collected, result.Album or {})
end

function AlbumController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "AlbumGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 10
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	window = Theme.Window(gui, {
		Name = "AlbumWindow",
		Title = "อัลบั้มสะสมเสื้อ",
		Glyph = "Book",
		GlyphColor = Color3.fromRGB(64, 118, 190),
		Subtitle = "",
	})
	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, 0, 0, 10)
	bar.BackgroundColor3 = Theme.Colors.PanelLighter
	bar.Parent = window.Body
	Theme.Corner(bar, 5)
	totalFill = Instance.new("Frame")
	totalFill.Size = UDim2.fromScale(0, 1)
	totalFill.BackgroundColor3 = Theme.Colors.Accent
	totalFill.Parent = bar
	Theme.Corner(totalFill, 5)

	local holder = Instance.new("Frame")
	holder.Position = UDim2.fromOffset(0, 20)
	holder.Size = UDim2.new(1, 0, 1, -20)
	holder.BackgroundTransparency = 1
	holder.Parent = window.Body
	scroll = Theme.Scroll(holder)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 8)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = scroll
	Theme.Padding(scroll, 2, 4)

	local _, setActive = HudController:AddButton(6, "Album", "อัลบั้ม", Enum.KeyCode.H, Color3.fromRGB(64, 118, 190), function()
		window:Toggle()
	end)
	window.Opened:Connect(function()
		setActive(true)
		refresh()
	end)
	window.Closed:Connect(function()
		setActive(false)
	end)
end

return AlbumController
