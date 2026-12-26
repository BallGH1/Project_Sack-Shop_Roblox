-- QuestController: หน้าต่าง "ภารกิจ" (ปุ่มแถบซ้าย หรือกด K)
--   แท็บภารกิจวันนี้ = 3 ข้อ + ทำติดกันกี่วัน · แท็บอันดับ = ร้านในเซิร์ฟ (กดไปเที่ยวได้) + รายได้สูงสุดทั้งเกม

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local DailyConfig = require(Config:WaitForChild("DailyConfig"))
local SackTypes = require(Config:WaitForChild("SackTypes"))
local UI = script.Parent.Parent:WaitForChild("UI")
local Kit = require(UI:WaitForChild("Kit"))
local Theme = require(UI:WaitForChild("Theme"))
local HudController = require(script.Parent:WaitForChild("HudController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local player = Players.LocalPlayer
local CENTER, RIGHT = Enum.TextXAlignment.Center, Enum.TextXAlignment.Right
local MEDALS = { "🥇", "🥈", "🥉" }

local QuestController = {}

local window
local select: (string) -> ()
local daily: any = nil
local receivedAt = 0
local taskRows: { any } = {}
local streakText: TextLabel
local resetText: TextLabel
local streakDots: { Frame } = {}
local shopList: ScrollingFrame
local globalList: ScrollingFrame
local badge: TextLabel? = nil

---------------------------------------------------------------------
-- ภารกิจวันนี้
---------------------------------------------------------------------

local function comma(n: number): string
	return (Theme.FormatMoney(n):gsub("฿", ""))
end

local function renderDaily()
	if not daily then
		return
	end
	local left = 0
	for index, row in taskRows do
		local entry = daily.Tasks[index]
		local info = entry and DailyConfig.Get(entry.Id)
		row.Panel.Visible = info ~= nil
		if info then
			local done = entry.Have >= entry.Goal
			left += if done then 0 else 1
			Kit.SetBadge(row.Icon, if done then "✅" else info.Icon)
			row.Title.Text = info.Text:format(comma(entry.Goal))
			row.Count.Text = ("%s / %s"):format(comma(math.floor(entry.Have)), comma(entry.Goal))
			row.Count.TextColor3 = if done then Theme.Colors.Success else Theme.Colors.Text
			row.Bar(entry.Have / entry.Goal)
		end
	end
	local inCycle = if daily.Streak > 0 then (daily.Streak - 1) % DailyConfig.StreakCycle + 1 else 0
	for day, dot in streakDots do
		dot.BackgroundColor3 = if day <= inCycle then Theme.Colors.Accent else Theme.Colors.Backdrop
	end
	streakText.Text = if daily.Done
		then ("วันนี้ครบแล้ว! ทำติดกัน %d วัน"):format(daily.Streak)
		else "ครบ 3 ข้อ ได้ช่วงคนแห่เข้าร้าน 5 นาที"
	if badge then
		badge.Visible = left > 0
		badge.Text = tostring(left)
	end
end

local function setDaily(view: any)
	if view then
		daily = view
		receivedAt = os.clock()
		renderDaily()
	end
end

local function buildDaily(page: Frame)
	for index = 1, DailyConfig.PerDay do
		local panel = Kit.Panel(page, UDim2.fromOffset(0, (index - 1) * 88), UDim2.new(1, 0, 0, 80))
		local circle = Kit.Badge(panel, UDim2.fromOffset(14, 14), 52, "", Theme.Colors.PanelLighter)
		local title = Theme.Text(panel, { Position = UDim2.fromOffset(82, 12), Size = UDim2.new(1, -240, 0, 28), Font = Theme.Fonts.Title, TextSize = 20, TextTruncate = Enum.TextTruncate.AtEnd, Text = "" })
		local count = Theme.Text(panel, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 12), Size = UDim2.fromOffset(150, 28), TextXAlignment = RIGHT, TextSize = 18, Text = "" })
		local bar = Kit.Bar(panel, UDim2.fromOffset(82, 50), UDim2.new(1, -98, 0, 14), Theme.Colors.Accent)
		taskRows[index] = { Panel = panel, Icon = circle, Title = title, Count = count, Bar = bar }
	end
	local foot = Kit.Panel(page, UDim2.fromOffset(0, 268), UDim2.new(1, 0, 1, -268))
	streakText = Theme.Text(foot, { Position = UDim2.fromOffset(16, 10), Size = UDim2.new(1, -200, 0, 28), Font = Theme.Fonts.Title, TextSize = 18, TextColor3 = Theme.Colors.AccentDark, Text = "" })
	resetText = Theme.Text(foot, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 10), Size = UDim2.fromOffset(180, 28), TextXAlignment = RIGHT, TextSize = 15, TextColor3 = Theme.Colors.Muted, Text = "" })
	for day = 1, DailyConfig.StreakCycle do
		local dot = Kit.Panel(foot, UDim2.new((day - 0.5) / DailyConfig.StreakCycle, -20, 0, 48), UDim2.fromOffset(40, 40), Theme.Colors.Backdrop, 20)
		Theme.Text(dot, { Size = UDim2.fromScale(1, 1), TextXAlignment = CENTER, Font = Theme.Fonts.Title, TextSize = 18, Text = tostring(day) })
		streakDots[day] = dot
		for _, reward in DailyConfig.Streak do
			if reward.Days == day then
				local sack = SackTypes.Get(reward.Sack)
				Theme.Text(foot, {
					AnchorPoint = Vector2.new(0.5, 0),
					Position = UDim2.new((day - 0.5) / DailyConfig.StreakCycle, 0, 0, 90),
					Size = UDim2.new(1 / DailyConfig.StreakCycle, 20, 0, 22),
					TextXAlignment = CENTER,
					TextSize = 14,
					TextColor3 = Theme.Colors.Money,
					Text = (if sack then sack.DisplayName else "กระสอบ"),
				})
			end
		end
	end
end

---------------------------------------------------------------------
-- อันดับร้าน
---------------------------------------------------------------------

local function listIn(page: Frame, x: number, width: number, title: string): ScrollingFrame
	Theme.Text(page, { Position = UDim2.new(x, 0, 0, 0), Size = UDim2.new(width, -8, 0, 28), Font = Theme.Fonts.Title, TextSize = 18, TextColor3 = Theme.Colors.AccentDark, Text = title })
	local holder = Instance.new("Frame")
	holder.Position = UDim2.new(x, 0, 0, 32)
	holder.Size = UDim2.new(width, -8, 1, -32)
	holder.BackgroundTransparency = 1
	holder.Parent = page
	local scroll = Theme.Scroll(holder)
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll
	return scroll
end

local function clear(list: ScrollingFrame)
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function note(list: ScrollingFrame, text: string)
	Theme.Text(list, { Size = UDim2.new(1, -10, 0, 70), TextWrapped = true, TextXAlignment = CENTER, TextSize = 16, TextColor3 = Theme.Colors.Muted, Text = text })
end

local refreshRank: () -> ()

local function renderRank(view)
	clear(shopList)
	clear(globalList)
	for index, shop in view.Shops do
		local mine = shop.UserId == player.UserId
		local panel = Kit.Panel(shopList, UDim2.new(), UDim2.new(1, -10, 0, 74), if mine then Theme.Colors.PanelLighter else Theme.Colors.PanelLight)
		panel.LayoutOrder = index
		Theme.Text(panel, { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0, 40, 1, 0), TextXAlignment = CENTER, Font = Theme.Fonts.Title, TextSize = 24, Text = MEDALS[index] or tostring(index) })
		Theme.Text(panel, { Position = UDim2.fromOffset(58, 8), Size = UDim2.new(1, -170, 0, 26), Font = Theme.Fonts.Title, TextSize = 18, TextTruncate = Enum.TextTruncate.AtEnd, Text = shop.Name .. (if mine then " (คุณ)" else "") })
		Theme.Text(panel, {
			Position = UDim2.fromOffset(58, 38),
			Size = UDim2.new(1, -170, 0, 24),
			TextSize = 14,
			TextColor3 = Theme.Colors.Muted,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = ("%s  ⭐%d  สวย %s  ❤️%d"):format(Theme.FormatMoney(shop.Value), shop.Stars, comma(shop.Beauty), shop.Likes),
		})
		local go = Theme.Button(panel, if mine then "กลับร้าน" else "ไปดูร้าน", if mine then "secondary" else "success", UDim2.fromOffset(100, 42))
		go.AnchorPoint = Vector2.new(1, 0.5)
		go.Position = UDim2.new(1, -10, 0.5, 0)
		go.TextSize = 16
		go.Activated:Connect(function()
			local ok, message = Kit.Invoke("RankAction", "Visit", shop.UserId)
			if message then
				NotificationController:Show(message, if ok then "success" else "error")
			end
			if ok then
				window:Close()
			end
		end)
	end
	if #view.Shops == 0 then
		note(shopList, "ยังไม่มีร้านเปิดในเซิร์ฟนี้")
	end
	if not view.Global then
		note(globalList, "อันดับทั้งเกมจะขึ้นเมื่อเล่นในเกมจริง")
	elseif #view.Global == 0 then
		note(globalList, "ยังไม่มีใครติดอันดับ")
	end
	for index, item in view.Global or {} do
		local mine = item.UserId == player.UserId
		local panel = Kit.Panel(globalList, UDim2.new(), UDim2.new(1, -10, 0, 42), if mine then Theme.Colors.PanelLighter else Theme.Colors.PanelLight, 10)
		panel.LayoutOrder = index
		Theme.Text(panel, { Position = UDim2.fromOffset(8, 0), Size = UDim2.new(0, 32, 1, 0), TextXAlignment = CENTER, Font = Theme.Fonts.Title, TextSize = 17, Text = MEDALS[index] or tostring(index) })
		Theme.Text(panel, { Position = UDim2.fromOffset(46, 0), Size = UDim2.new(1, -170, 1, 0), TextSize = 16, TextTruncate = Enum.TextTruncate.AtEnd, Text = item.Name })
		Theme.Text(panel, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 0), Size = UDim2.new(0, 120, 1, 0), TextXAlignment = RIGHT, TextSize = 16, TextColor3 = Theme.Colors.Money, Text = Theme.FormatMoney(item.Value) })
	end
end

function refreshRank()
	local view = Kit.Invoke("RankAction", "Get")
	if view then
		renderRank(view)
	end
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

function QuestController:Open(tab: string?)
	select(tab or "Daily")
	window:Open()
end

function QuestController:Start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "QuestGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 12
	gui.Parent = player:WaitForChild("PlayerGui")
	window = Theme.Window(gui, {
		Name = "QuestWindow",
		Title = "ภารกิจ",
		Subtitle = "ของวันนี้ กับอันดับร้านทั้งเมือง",
		Glyph = "Trophy",
		GlyphColor = Color3.fromRGB(200, 76, 104),
		MaxSize = Vector2.new(840, 560),
	})
	local pages
	select, pages = Kit.Tabs(window.Body, {
		{ Id = "Daily", Name = "ภารกิจวันนี้" },
		{ Id = "Rank", Name = "อันดับร้าน" },
	}, function(id)
		if id == "Rank" then
			task.spawn(refreshRank)
		end
	end)
	buildDaily(pages.Daily)
	shopList = listIn(pages.Rank, 0, 0.6, "ร้านในเซิร์ฟนี้")
	globalList = listIn(pages.Rank, 0.6, 0.4, "รายได้รวมทั้งเกม")
	select("Daily")

	local tile, setActive = HudController:AddButton(5, "Quest", "ภารกิจ", Enum.KeyCode.K, Color3.fromRGB(200, 76, 104), function()
		window:Toggle()
	end)
	-- ตัวเลขแดงบนปุ่ม = ภารกิจที่เหลือวันนี้
	local count = Theme.Text(tile, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(6, 6),
		Size = UDim2.fromOffset(26, 26),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.Colors.Danger,
		TextXAlignment = CENTER,
		Font = Theme.Fonts.Title,
		TextSize = 15,
		Visible = false,
		ZIndex = 4,
		TextColor3 = Color3.new(1, 1, 1),
		Text = "",
	})
	Theme.Corner(count, 13)
	Theme.Stroke(count, Theme.Colors.Edge, 2)
	badge = count
	window.Opened:Connect(function()
		setActive(true)
	end)
	window.Closed:Connect(function()
		setActive(false)
	end)

	local changed = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("DailyChanged") :: RemoteEvent
	changed.OnClientEvent:Connect(setDaily)
	task.spawn(function()
		while not player:GetAttribute("DataLoaded") do
			task.wait(0.5)
		end
		setDaily(Kit.Invoke("DailyAction", "Get"))
		while true do
			task.wait(1)
			if daily then
				local left = daily.ResetIn - (os.clock() - receivedAt)
				resetText.Text = ("ชุดใหม่ใน %d ชม. %d นาที"):format(left // 3600, (left % 3600) // 60)
				if left <= 0 then
					task.wait(2)
					setDaily(Kit.Invoke("DailyAction", "Get"))
				end
			end
		end
	end)
end

return QuestController
