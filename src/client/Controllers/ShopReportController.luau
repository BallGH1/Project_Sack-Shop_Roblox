-- ShopReportController: ป้ายดาวร้าน + เทรนด์ใต้ป้ายเงิน กดแล้วเปิดหน้าต่าง "ร้านของฉัน"
--   ร้านได้กี่แต้มจากอะไร คนเดินผ่านเลี้ยวเข้ากี่คน ลูกค้าหายไปเพราะอะไร และควรแก้ตรงไหนก่อน
-- ตัวเลขมาจาก server (attribute ShopStars/ShopScore + Remotes.GetShopReport) เทรนด์อ่านจาก attribute ของ ReplicatedStorage

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local CustomerConfig = require(Config:WaitForChild("CustomerConfig"))
local ShirtCategories = require(Config:WaitForChild("ShirtCategories"))
local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))
local HudController = require(script.Parent:WaitForChild("HudController"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer
local SCORE = CustomerConfig.Score
local GOLD = Color3.fromRGB(232, 158, 32)

local ShopReportController = {}

local window
local ui: { [string]: any } = {}

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function starText(stars: number): string
	return string.rep("★", stars) .. string.rep("☆", #CustomerConfig.Stars - stars)
end

local function trendInfo(): (any, number)
	local category = ShirtCategories.Get(ReplicatedStorage:GetAttribute("TrendCategory"))
	local left = (ReplicatedStorage:GetAttribute("TrendEndsAt") or 0) - workspace:GetServerTimeNow()
	return category, math.max(0, math.floor(left))
end

local function clock(seconds: number): string
	return ("%d:%02d"):format(seconds // 60, seconds % 60)
end

local function panel(parent: Instance, position: UDim2, size: UDim2, color: Color3?): Frame
	local frame = Instance.new("Frame")
	frame.Position = position
	frame.Size = size
	frame.BackgroundColor3 = color or Theme.Colors.PanelLight
	frame.BorderSizePixel = 0
	frame.Parent = parent
	Theme.Corner(frame, 12)
	return frame
end

---------------------------------------------------------------------
-- ป้ายใต้เงิน
---------------------------------------------------------------------

local function createPill()
	local pill = HudController:AddWide(1, 64)
	pill.Name = "ShopStatus"
	pill.BackgroundColor3 = Theme.Colors.Panel
	Theme.Corner(pill, 16)
	Theme.Stroke(pill, Theme.Colors.AccentDark, 2)
	Theme.AttachHover(pill)
	ui.PillStars = Theme.Text(pill, {
		Position = UDim2.fromOffset(0, 5),
		Size = UDim2.new(1, 0, 0, 28),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.Fonts.Title,
		TextSize = 24,
		TextColor3 = GOLD,
		Text = starText(1),
	})
	ui.PillTrend = Theme.Text(pill, {
		Position = UDim2.fromOffset(6, 35),
		Size = UDim2.new(1, -12, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
		Text = "",
	})
	local limit = Instance.new("UITextSizeConstraint")
	limit.MaxTextSize = 15
	limit.Parent = ui.PillTrend
	pill.Activated:Connect(function()
		window:Toggle()
	end)

	local function syncStars()
		ui.PillStars.Text = starText(player:GetAttribute("ShopStars") or 1)
	end
	player:GetAttributeChangedSignal("ShopStars"):Connect(syncStars)
	syncStars()
end

---------------------------------------------------------------------
-- หน้าต่างร้านของฉัน
---------------------------------------------------------------------

local BARS = {
	{ Key = "Beauty", Name = "ความสวย", Max = SCORE.Beauty, Color = Color3.fromRGB(236, 130, 176) },
	{ Key = "Service", Name = "บริการไว", Max = SCORE.Service, Color = Color3.fromRGB(98, 178, 250) },
	{ Key = "Variety", Name = "หลากหลาย", Max = SCORE.Variety, Color = Color3.fromRGB(168, 132, 246) },
	{ Key = "FullRacks", Name = "ของเต็มราว", Max = SCORE.FullRacks, Color = Color3.fromRGB(98, 204, 112) },
}

local function createWindow(gui: ScreenGui)
	window = Theme.Window(gui, {
		Name = "ShopReport",
		Title = "ร้านของฉัน",
		Subtitle = "ยิ่งน่าเข้า คนเดินผ่านยิ่งเลี้ยวเข้ามา",
		Glyph = "Star",
		GlyphColor = Color3.fromRGB(226, 150, 46),
		MaxSize = Vector2.new(800, 540),
	})
	local body = window.Body

	-- ซ้ายบน: ดาว + โอกาสเข้า
	local head = panel(body, UDim2.fromOffset(0, 0), UDim2.new(0.52, -8, 0, 124))
	ui.Stars = Theme.Text(head, {
		Position = UDim2.fromOffset(16, 8),
		Size = UDim2.new(1, -130, 0, 44),
		Font = Theme.Fonts.Title,
		TextSize = 38,
		TextColor3 = GOLD,
		Text = starText(1),
	})
	ui.Score = Theme.Text(head, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 8),
		Size = UDim2.fromOffset(120, 44),
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Theme.Fonts.Title,
		TextSize = 22,
		Text = "",
	})
	ui.Chance = Theme.Text(head, {
		Position = UDim2.fromOffset(16, 56),
		Size = UDim2.new(1, -32, 0, 24),
		TextSize = 18,
		Text = "",
	})
	ui.Next = Theme.Text(head, {
		Position = UDim2.fromOffset(16, 82),
		Size = UDim2.new(1, -32, 0, 34),
		TextSize = 16,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = "",
	})

	-- ซ้ายล่าง: 4 แถบคะแนน
	local bars = panel(body, UDim2.fromOffset(0, 136), UDim2.new(0.52, -8, 1, -136))
	ui.Bars = {}
	for i, bar in BARS do
		local y = 12 + (i - 1) * 58
		Theme.Text(bars, { Position = UDim2.fromOffset(16, y), Size = UDim2.new(0.6, 0, 0, 22), TextSize = 17, Text = bar.Name })
		local value = Theme.Text(bars, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -16, 0, y),
			Size = UDim2.fromOffset(120, 22),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextSize = 17,
			TextColor3 = Theme.Ink(bar.Color),
			Text = "",
		})
		local track = panel(bars, UDim2.fromOffset(16, y + 26), UDim2.new(1, -32, 0, 14), Theme.Colors.Backdrop)
		local fill = panel(track, UDim2.new(), UDim2.fromScale(0, 1), bar.Color)
		ui.Bars[bar.Key] = { Value = value, Fill = fill, Max = bar.Max }
	end
	ui.Tidy = Theme.Text(bars, {
		Position = UDim2.fromOffset(16, 12 + #BARS * 58),
		Size = UDim2.new(1, -32, 0, 44),
		TextSize = 16,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = "",
	})

	-- ขวาบน: เทรนด์
	local trend = panel(body, UDim2.new(0.52, 4, 0, 0), UDim2.new(0.48, -4, 0, 76))
	ui.TrendPanel = trend
	ui.TrendName = Theme.Text(trend, {
		Position = UDim2.fromOffset(16, 10),
		Size = UDim2.new(1, -90, 0, 28),
		Font = Theme.Fonts.Title,
		TextSize = 20,
		Text = "",
	})
	ui.TrendTime = Theme.Text(trend, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 10),
		Size = UDim2.fromOffset(80, 28),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextSize = 18,
		Text = "",
	})
	Theme.Text(trend, {
		Position = UDim2.fromOffset(16, 42),
		Size = UDim2.new(1, -32, 0, 22),
		TextSize = 16,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Text,
		Text = ("เสื้อหมวดนี้ลูกค้าจ่ายเพิ่ม %d%% และมีคนถามหามากขึ้น"):format(math.round(CustomerConfig.Trend.Pay * 100)),
	})

	-- ขวากลาง: 10 นาทีล่าสุด
	local recent = panel(body, UDim2.new(0.52, 4, 0, 88), UDim2.new(0.48, -4, 0, 92))
	ui.Counts = {}
	for i, item in { { "Passed", "เดินผ่าน" }, { "Entered", "เข้าร้าน" }, { "Bought", "ซื้อ" } } do
		local x = (i - 1) / 3
		ui.Counts[item[1]] = Theme.Text(recent, {
			Position = UDim2.new(x, 0, 0, 10),
			Size = UDim2.new(1 / 3, 0, 0, 40),
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = Theme.Fonts.Title,
			TextSize = 30,
			Text = "0",
		})
		Theme.Text(recent, {
			Position = UDim2.new(x, 0, 0, 52),
			Size = UDim2.new(1 / 3, 0, 0, 20),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = 16,
			TextColor3 = Theme.Colors.Muted,
			Text = item[2],
		})
	end

	-- ขวาล่าง: ลูกค้าหายไปเพราะอะไร
	local lost = panel(body, UDim2.new(0.52, 4, 0, 192), UDim2.new(0.48, -4, 1, -192))
	Theme.Text(lost, {
		Position = UDim2.fromOffset(16, 8),
		Size = UDim2.new(1, -32, 0, 24),
		TextSize = 16,
		TextColor3 = Theme.Colors.AccentDark,
		Text = "ลูกค้าหายไปเพราะ (10 นาทีล่าสุด)",
	})
	ui.Reasons = {}
	for i = 1, 4 do
		local row = {}
		local y = 38 + (i - 1) * 56
		row.Title = Theme.Text(lost, { Position = UDim2.fromOffset(16, y), Size = UDim2.new(1, -32, 0, 20), TextSize = 16, Text = "" })
		row.Tip = Theme.Text(lost, {
			Position = UDim2.fromOffset(16, y + 20),
			Size = UDim2.new(1, -32, 0, 34),
			TextSize = 15,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			Font = Theme.Fonts.Body,
			TextColor3 = Theme.Colors.Muted,
			Text = "",
		})
		ui.Reasons[i] = row
	end
end

local function tidyText(report): string
	local bonus = math.round(report.TidyBonus * 100)
	if bonus >= math.round(SCORE.TidyBonus * 100) then
		return ("หน้าร้านเรียบร้อย ความสวยเพิ่ม %d%%\n"):format(bonus)
			.. (if report.StockRoom then "มีห้องหลังร้าน คนจัดของทำงานไวขึ้น" else "กั้นห้องหลังร้านแล้วย้ายชั้นเก็บเสื้อเข้าไป คนจัดของจะไวขึ้น")
	end
	local why = {}
	if report.FrontWashers > 0 then
		table.insert(why, ("เครื่องซัก %d เครื่อง"):format(report.FrontWashers))
	end
	if report.FrontSacks > SCORE.TidySackFree then
		table.insert(why, ("กระสอบ %d ใบ"):format(report.FrontSacks))
	end
	return ("โบนัสหน้าร้านเรียบร้อย +%d%% จาก %d%% มี%sอยู่หน้าร้าน ลองกั้นห้องหลังร้านไว้เก็บ"):format(
		bonus,
		math.round(SCORE.TidyBonus * 100),
		table.concat(why, " กับ")
	)
end

local function render(report)
	ui.Stars.Text = starText(report.Stars)
	ui.Score.Text = ("%d แต้ม"):format(math.floor(report.Score + 0.5))
	ui.Chance.Text = ("คนเดินผ่าน 100 คน เลี้ยวเข้า %d คน"):format(math.round(report.Chance * 100))
	local nextTier = CustomerConfig.Stars[report.Stars + 1]
	ui.Next.Text = if nextTier
		then ("อีก %d แต้มได้ %d ดาว: %s"):format(math.max(1, math.ceil(nextTier.Score - report.Score)), report.Stars + 1, nextTier.Unlock)
		else "ดาวเต็มแล้ว รักษาบริการไว้ให้ดี"
	for key, bar in ui.Bars do
		local points = report.Points[key]
		bar.Value.Text = ("%d / %d"):format(math.floor(points + 0.5), bar.Max)
		TweenService:Create(bar.Fill, TweenInfo.new(0.25), { Size = UDim2.fromScale(math.clamp(points / bar.Max, 0, 1), 1) }):Play()
	end
	ui.Tidy.Text = tidyText(report)

	for key, label in ui.Counts do
		label.Text = tostring(report.Counts[key] or 0)
	end
	local reasons = {}
	for id, info in CustomerConfig.Reasons do
		local count = report.Counts[id]
		if count then
			table.insert(reasons, { Info = info, Count = count })
		end
	end
	table.sort(reasons, function(a, b)
		return a.Count > b.Count
	end)
	for i, row in ui.Reasons do
		local reason = reasons[i]
		if reason then
			row.Title.Text = ("%s  x%d"):format(reason.Info.Text, reason.Count)
			row.Tip.Text = reason.Info.Tip
		else
			row.Title.Text = if i == 1 then "ยังไม่มีใครหายไปไหน" else ""
			row.Tip.Text = ""
		end
	end
end

local function updateTrend()
	local category, left = trendInfo()
	if not category then
		return
	end
	ui.PillTrend.Text = ("%s %s %s"):format(category.Icon, category.Name, clock(left))
	ui.TrendName.Text = ("%s เทรนด์: %s"):format(category.Icon, category.Name)
	ui.TrendTime.Text = clock(left)
	ui.TrendPanel.BackgroundColor3 = category.Color:Lerp(Theme.Colors.CreamTop, 0.62)
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

function ShopReportController:Start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "ShopReportGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 12
	gui.Parent = player:WaitForChild("PlayerGui")
	createWindow(gui)
	createPill()

	local remote = Remotes:WaitForChild("GetShopReport") :: RemoteFunction
	local token = 0
	window.Opened:Connect(function()
		token += 1
		local mine = token
		while window:IsOpen() and mine == token do
			local ok, report = pcall(remote.InvokeServer, remote)
			if ok and report and window:IsOpen() then
				render(report)
			end
			task.wait(2)
		end
	end)

	task.spawn(function()
		while true do
			updateTrend()
			task.wait(1)
		end
	end)
end

return ShopReportController
