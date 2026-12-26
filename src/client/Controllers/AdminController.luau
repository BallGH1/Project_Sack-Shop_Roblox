-- AdminController: หน้าหลังบ้านของแอดมิน (ปุ่ม "หลังบ้าน" ขึ้นเฉพาะคนที่ server ติด attribute IsAdmin)
--   แท็บ ภาพรวม  = สถิติรายวันทั้งเกม: คนเล่น คนใหม่ กลับมาเล่น ทูทอเรียลหลุดขั้นไหน ออกเกมตอนอยู่ขั้นไหน เล่นนานแค่ไหน
--   แท็บ ผู้เล่น   = คนในเซิร์ฟนี้ เลือกคนแล้ว เพิ่ม/ลด/ตั้งเงิน ให้กระสอบ แจกช่วงคนแห่ วาร์ปไปหา
-- ทุกคำสั่งไปที่ Remotes.AdminAction และ server ตรวจสิทธิ์เองอีกรอบ

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UI = script.Parent.Parent:WaitForChild("UI")
local Theme = require(UI:WaitForChild("Theme"))
local Kit = require(UI:WaitForChild("Kit"))
local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local GuideConfig = require(Config:WaitForChild("GuideConfig"))
local SackTypes = require(Config:WaitForChild("SackTypes"))
local HudController = require(script.Parent:WaitForChild("HudController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local AdminController = {}

local player = Players.LocalPlayer
local C = Theme.Colors
local CENTER = Enum.TextXAlignment.Center
local RIGHT = Enum.TextXAlignment.Right

local window
local overviewPage: Frame
local playersPage: Frame
local days = 7
local selectedUserId: number? = nil
local refreshPlayers: () -> () = function() end

local function fmt(n: number): string
	local text = tostring(math.floor(n + 0.5))
	return (text:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

local function pct(part: number, whole: number): string
	if whole <= 0 then
		return "–"
	end
	return ("%d%%"):format(math.floor(part / whole * 100 + 0.5))
end

local function clear(frame: Instance)
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function card(parent: Instance, order: number, height: number): Frame
	local frame = Instance.new("Frame")
	frame.LayoutOrder = order
	frame.Size = UDim2.new(1, -8, 0, height)
	frame.BackgroundColor3 = C.PanelLight
	frame.Parent = parent
	Theme.Corner(frame, 14)
	Theme.Stroke(frame, C.Stroke, 1.5)
	Theme.Padding(frame, 12, 16)
	return frame
end

local function heading(parent: Instance, text: string, note: string?)
	Theme.Text(parent, { Size = UDim2.new(1, 0, 0, 24), Font = Theme.Fonts.Title, TextSize = 18, Text = text })
	if note then
		Theme.Text(parent, {
			Position = UDim2.fromOffset(0, 24),
			Size = UDim2.new(1, 0, 0, 18),
			Font = Theme.Fonts.Body,
			TextSize = 13,
			TextColor3 = C.Muted,
			Text = note,
		})
	end
end

-- แถบแนวนอน 1 แถว: ชื่อ | แถบ | ตัวเลข (สีเดียว ตัวหนังสือใช้สีตัวหนังสือ)
local function barRow(parent: Instance, y: number, name: string, value: number, max: number, valueText: string)
	Theme.Text(parent, {
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(0.36, -8, 0, 24),
		TextSize = 14,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = name,
	})
	local track = Kit.Panel(parent, UDim2.new(0.36, 0, 0, y + 5), UDim2.new(0.46, 0, 0, 14), C.Backdrop, 4)
	local fill = Kit.Panel(track, UDim2.new(), UDim2.fromScale(if max > 0 then math.clamp(value / max, 0, 1) else 0, 1), C.Accent, 4)
	fill.Visible = value > 0
	Theme.Text(parent, {
		Position = UDim2.new(0.82, 8, 0, y),
		Size = UDim2.new(0.18, -8, 0, 24),
		TextXAlignment = RIGHT,
		TextSize = 14,
		Text = valueText,
	})
end

local function sum(dayList, name: string): number
	local total = 0
	for _, day in dayList do
		total += day.Counts[name] or 0
	end
	return total
end

---------------------------------------------------------------------
-- ภาพรวม
---------------------------------------------------------------------

local overviewScroll: ScrollingFrame
local overviewToken = 0

-- ขั้นที่ผู้เล่นอยู่ ("Tut:<Id>" / "Goal:<ลำดับ>") → ข้อความ + ลำดับไว้เรียง
local function stageInfo(stage: string): (string, number)
	local kind, rest = stage:match("^(%a+):(.+)$")
	if kind == "Tut" then
		for index, step in GuideConfig.Steps do
			if step.Id == rest then
				return ("สอนเล่น %d: %s"):format(index, step.Text), index
			end
		end
		return "สอนเล่น: ครบแล้ว ยังไม่กดปิด", 50
	elseif kind == "Goal" then
		local index = tonumber(rest)
		local goal = index and GuideConfig.Goals[index]
		if not goal then
			return "ทำเป้าหมายครบทุกข้อ", 999
		end
		local sack = goal.Id == "Sack" and SackTypes.Get(goal.Arg)
		return ("เป้าหมาย %d: %s"):format(index, if sack then goal.Text:format(sack.DisplayName) else goal.Text), 100 + index
	end
	return stage, 1000
end

local function drawOverview(info)
	clear(overviewScroll)
	local dayList = info.Days
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	if not info.Live then
		local note = card(overviewScroll, nextOrder(), 44)
		note.BackgroundColor3 = Color3.fromRGB(250, 226, 170)
		Theme.Text(note, {
			Size = UDim2.fromScale(1, 1),
			TextSize = 14,
			TextWrapped = true,
			Text = "ตอนนี้นับแค่เซิร์ฟนี้ (Studio ยังไม่เปิดสิทธิ์ DataStore) เกมจริงจะรวมทุกเซิร์ฟให้เอง",
		})
	end

	-- ตัวเลขหลัก
	local players, new, joins, minutes = sum(dayList, "Players"), sum(dayList, "New"), sum(dayList, "Joins"), sum(dayList, "Minutes")
	-- กลับมาเล่นวันถัดไป: D1 ของวันนี้เทียบกับคนใหม่ของเมื่อวาน (ในช่วงที่เลือก)
	local d1, d1Base = 0, 0
	for i = 2, #dayList do
		d1 += dayList[i].Counts.D1 or 0
		d1Base += dayList[i - 1].Counts.New or 0
	end
	local tiles = {
		{ "คนเล่น (ไม่ซ้ำต่อวัน)", fmt(players) },
		{ "คนใหม่", fmt(new) },
		{ "กลับมาวันถัดไป", pct(d1, d1Base) },
		{ "เล่นเฉลี่ยต่อครั้ง", if joins > 0 then ("%.1f นาที"):format(minutes / joins) else "–" },
		{ "ขายเสื้อได้", fmt(sum(dayList, "Sold")) .. " ตัว" },
		{ "เงินจากการขาย", "฿" .. fmt(sum(dayList, "SoldBaht")) },
	}
	local tileRow = Instance.new("Frame")
	tileRow.LayoutOrder = nextOrder()
	tileRow.Size = UDim2.new(1, -8, 0, 84)
	tileRow.BackgroundTransparency = 1
	tileRow.Parent = overviewScroll
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.new(1 / #tiles, -8, 1, 0)
	grid.CellPadding = UDim2.fromOffset(8, 0)
	grid.Parent = tileRow
	for _, tile in tiles do
		local box = Kit.Panel(tileRow, UDim2.new(), UDim2.new(), C.PanelLight, 14)
		Theme.Stroke(box, C.Stroke, 1.5)
		Theme.Text(box, {
			Position = UDim2.fromOffset(12, 10),
			Size = UDim2.new(1, -24, 0, 18),
			TextSize = 13,
			Font = Theme.Fonts.Bold,
			TextColor3 = C.Muted,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = tile[1],
		})
		Theme.Text(box, {
			Position = UDim2.fromOffset(12, 34),
			Size = UDim2.new(1, -24, 0, 36),
			Font = Theme.Fonts.Title,
			TextSize = 26,
			TextScaled = false,
			Text = tile[2],
		})
	end

	-- คนเล่นรายวัน (คอลัมน์)
	if #dayList > 1 then
		local chart = card(overviewScroll, nextOrder(), 210)
		heading(chart, "คนเล่นแต่ละวัน", "นับคนไม่ซ้ำ · ตัวเลขบนแท่ง = จำนวนคน")
		local maxPlayers = 1
		for _, day in dayList do
			maxPlayers = math.max(maxPlayers, day.Counts.Players or 0)
		end
		local plot = Instance.new("Frame")
		plot.Position = UDim2.fromOffset(0, 50)
		plot.Size = UDim2.new(1, 0, 1, -50)
		plot.BackgroundTransparency = 1
		plot.Parent = chart
		local width = 1 / #dayList
		for index, day in dayList do
			local value = day.Counts.Players or 0
			local slot = Instance.new("Frame")
			slot.Position = UDim2.fromScale((index - 1) * width, 0)
			slot.Size = UDim2.fromScale(width, 1)
			slot.BackgroundTransparency = 1
			slot.Parent = plot
			local h = value / maxPlayers
			local bar = Kit.Panel(slot, UDim2.new(0.18, 0, 1 - h * 0.72, -22), UDim2.new(0.64, 0, h * 0.72, 0), C.Accent, 4)
			bar.Visible = value > 0
			Theme.Text(slot, {
				Position = UDim2.new(0, 0, 1 - h * 0.72, -42),
				Size = UDim2.new(1, 0, 0, 18),
				TextXAlignment = CENTER,
				TextSize = 13,
				Text = if value > 0 or #dayList <= 14 then fmt(value) else "",
			})
			Theme.Text(slot, {
				Position = UDim2.new(0, 0, 1, -18),
				Size = UDim2.new(1, 0, 0, 18),
				TextXAlignment = CENTER,
				TextSize = 12,
				Font = Theme.Fonts.Body,
				TextColor3 = C.Muted,
				Text = if #dayList <= 14 or index % 5 == 0 or index == #dayList then day.Day:sub(9, 10) .. "/" .. day.Day:sub(6, 7) else "",
			})
		end
	end

	-- ทูทอเรียล: เหลือคนเท่าไหร่ในแต่ละขั้น
	local started = sum(dayList, "Tut:Start")
	local funnel = { { "เริ่มทูทอเรียล", started } }
	for _, step in info.Steps do
		table.insert(funnel, { step.Text, sum(dayList, "Tut:" .. step.Id) })
	end
	table.insert(funnel, { "ทำครบทุกขั้น", sum(dayList, "Tut:Done") })
	local tutorial = card(overviewScroll, nextOrder(), 60 + #funnel * 30 + 26)
	heading(tutorial, "ทูทอเรียล: คนผ่านแต่ละขั้น", "เทียบกับคนที่เริ่ม · ทำข้ามขั้นได้ ตัวเลขจึงไม่ลดลงเรื่อย ๆ เสมอไป")
	for index, row in funnel do
		barRow(tutorial, 50 + (index - 1) * 30, row[1], row[2], math.max(started, 1), ("%s · %s"):format(fmt(row[2]), pct(row[2], started)))
	end
	Theme.Text(tutorial, {
		Position = UDim2.new(0, 0, 1, -22),
		Size = UDim2.new(1, 0, 0, 20),
		TextSize = 13,
		Font = Theme.Fonts.Body,
		TextColor3 = C.Muted,
		Text = ("กดข้ามทูทอเรียล %s คน (%s ของคนที่เริ่ม)"):format(fmt(sum(dayList, "Tut:Skip")), pct(sum(dayList, "Tut:Skip"), started)),
	})

	-- ออกเกมตอนอยู่ขั้นไหน
	local quits: { { Stage: string, Count: number } } = {}
	local totalQuits = 0
	local seen = {}
	for _, day in dayList do
		for name, value in day.Counts do
			local stage = name:match("^Quit:(.+)$")
			if stage then
				totalQuits += value
				if seen[stage] then
					seen[stage].Count += value
				else
					seen[stage] = { Stage = stage, Count = value }
					table.insert(quits, seen[stage])
				end
			end
		end
	end
	table.sort(quits, function(a, b)
		return select(2, stageInfo(a.Stage)) < select(2, stageInfo(b.Stage))
	end)
	local quitCard = card(overviewScroll, nextOrder(), 56 + math.max(#quits, 1) * 30)
	heading(quitCard, "ออกเกมตอนอยู่ขั้นไหน", "ทุกครั้งที่ออก นับขั้นที่ทำอยู่ตอนนั้น · ยาวสุดคือจุดที่คนติดหรือเบื่อ")
	local maxQuit = 1
	for _, q in quits do
		maxQuit = math.max(maxQuit, q.Count)
	end
	for index, q in quits do
		barRow(quitCard, 50 + (index - 1) * 30, (stageInfo(q.Stage)), q.Count, maxQuit, ("%s · %s"):format(fmt(q.Count), pct(q.Count, totalQuits)))
	end
	if #quits == 0 then
		Theme.Text(quitCard, { Position = UDim2.fromOffset(0, 50), Size = UDim2.new(1, 0, 0, 22), TextSize = 14, TextColor3 = C.Muted, Text = "ยังไม่มีใครออกเกมในช่วงนี้" })
	end

	-- เล่นนานแค่ไหนต่อครั้ง
	local lengths = card(overviewScroll, nextOrder(), 56 + #info.Lengths * 30)
	heading(lengths, "เล่นนานแค่ไหนต่อครั้ง", "หน่วยนาที")
	local maxLen = 1
	for _, bucket in info.Lengths do
		maxLen = math.max(maxLen, sum(dayList, "Len:" .. bucket))
	end
	local lenTotal = 0
	for _, bucket in info.Lengths do
		lenTotal += sum(dayList, "Len:" .. bucket)
	end
	for index, bucket in info.Lengths do
		local value = sum(dayList, "Len:" .. bucket)
		barRow(lengths, 50 + (index - 1) * 30, bucket .. " นาที", value, maxLen, ("%s · %s"):format(fmt(value), pct(value, lenTotal)))
	end

	-- กระสอบที่ซื้อ
	local sackCard = card(overviewScroll, nextOrder(), 56 + #info.Sacks * 30)
	heading(sackCard, "กระสอบที่ซื้อ", ("เปิดกระสอบทั้งหมด %s ใบ (รวมใบฟรี)"):format(fmt(sum(dayList, "Opened"))))
	local maxSack = 1
	for _, sack in info.Sacks do
		maxSack = math.max(maxSack, sum(dayList, "Sack:" .. sack.Id))
	end
	for index, sack in info.Sacks do
		local value = sum(dayList, "Sack:" .. sack.Id)
		barRow(sackCard, 50 + (index - 1) * 30, sack.Name, value, maxSack, fmt(value))
	end

	local foot = card(overviewScroll, nextOrder(), 44)
	Theme.Text(foot, {
		Size = UDim2.fromScale(1, 1),
		TextSize = 13,
		Font = Theme.Fonts.Body,
		TextColor3 = C.Muted,
		TextWrapped = true,
		Text = ("ส่งของสำเร็จ %s งาน · ใช้เงินในเกมรวม ฿%s · แอดมินให้เงิน ฿%s · ออนไลน์เซิร์ฟนี้ %d คน · คนในเซิร์ฟเดียวสูงสุด %s"):format(
			fmt(sum(dayList, "Delivered")),
			fmt(sum(dayList, "Spent")),
			fmt(sum(dayList, "AdminBaht")),
			info.Online,
			fmt((function()
				local m = 0
				for _, day in dayList do
					m = math.max(m, day.Counts["Max:Server"] or 0)
				end
				return m
			end)())
		),
	})
end

local function loadOverview()
	overviewToken += 1
	local token = overviewToken
	clear(overviewScroll)
	Theme.Text(overviewScroll, { Size = UDim2.new(1, 0, 0, 30), TextColor3 = C.Muted, Text = "กำลังโหลด..." })
	local ok, info = Kit.Invoke("AdminAction", "Overview", days)
	if token ~= overviewToken then
		return
	end
	if not ok or type(info) ~= "table" then
		clear(overviewScroll)
		Theme.Text(overviewScroll, { Size = UDim2.new(1, 0, 0, 30), TextColor3 = C.Danger, Text = "โหลดไม่สำเร็จ: " .. tostring(info) })
		return
	end
	drawOverview(info)
end

local function buildOverview(page: Frame)
	overviewPage = page
	local bar = Instance.new("Frame")
	bar.Size = UDim2.new(1, 0, 0, 40)
	bar.BackgroundTransparency = 1
	bar.Parent = page
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 8)
	layout.Parent = bar
	local rangeButtons = {}
	local function paint()
		for value, button in rangeButtons do
			Theme.SetButtonVariant(button, if value == days then "primary" else "secondary")
		end
	end
	for _, option in { { 1, "วันนี้" }, { 7, "7 วัน" }, { 30, "30 วัน" } } do
		local button = Theme.Button(bar, option[2], "secondary", UDim2.fromOffset(110, 40))
		rangeButtons[option[1]] = button
		button.Activated:Connect(function()
			days = option[1]
			paint()
			loadOverview()
		end)
	end
	local reload = Theme.Button(bar, "โหลดใหม่", "secondary", UDim2.fromOffset(120, 40))
	reload.Activated:Connect(loadOverview)
	paint()

	overviewScroll = Theme.Scroll(page)
	overviewScroll.Position = UDim2.fromOffset(0, 52)
	overviewScroll.Size = UDim2.new(1, 0, 1, -52)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 10)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = overviewScroll
	Theme.Padding(overviewScroll, 3, 3)
end

---------------------------------------------------------------------
-- ผู้เล่น
---------------------------------------------------------------------

local function buildPlayers(page: Frame)
	playersPage = page
	local listFrame = Theme.Scroll(page)
	listFrame.Size = UDim2.new(0, 260, 1, 0)
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 6)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = listFrame
	Theme.Padding(listFrame, 3, 3)

	local detail = Kit.Panel(page, UDim2.fromOffset(276, 0), UDim2.new(1, -276, 1, 0), C.PanelLight, 14)
	Theme.Stroke(detail, C.Stroke, 1.5)
	Theme.Padding(detail, 14, 18)

	local cache = {}

	local function run(action: string, ...)
		local ok, message = Kit.Invoke("AdminAction", action, ...)
		NotificationController:Show(tostring(message or "ไม่ตอบกลับ"), if ok then "success" else "error")
		task.delay(0.4, refreshPlayers)
		return ok
	end

	local function drawDetail()
		clear(detail)
		local info = selectedUserId and cache[selectedUserId]
		if not info then
			Theme.Text(detail, { Size = UDim2.new(1, 0, 0, 30), TextColor3 = C.Muted, Text = "เลือกผู้เล่นทางซ้าย" })
			return
		end
		Theme.Text(detail, {
			Size = UDim2.new(1, 0, 0, 30),
			Font = Theme.Fonts.Title,
			TextSize = 22,
			Text = ("%s  (@%s)"):format(info.DisplayName, info.Name),
		})
		if info.Loading then
			Theme.Text(detail, { Position = UDim2.fromOffset(0, 34), Size = UDim2.new(1, 0, 0, 22), TextColor3 = C.Muted, Text = "กำลังโหลดข้อมูล..." })
			return
		end
		local facts = {
			{ "เงิน", "฿" .. fmt(info.Money) },
			{ "รายได้รวม", "฿" .. fmt(info.Earned) },
			{ "ขายแล้ว", fmt(info.Sold) .. " ตัว" },
			{ "เปิดกระสอบ", fmt(info.Opened) .. " ใบ" },
			{ "เสื้อในคลัง", fmt(info.Shirts) .. " ตัว" },
			{ "ดาวร้าน", tostring(info.Stars) },
			{ "เล่นมาแล้ว", ("%d ชม. %d นาที"):format(info.PlayTime // 3600, info.PlayTime % 3600 // 60) },
			{ "แปลง", if info.Plot then tostring(info.Plot) else "ยังไม่เลือก" },
		}
		for index, fact in facts do
			local column = (index - 1) % 4
			local rowIndex = (index - 1) // 4
			local box = Kit.Panel(detail, UDim2.new(column / 4, 0, 0, 40 + rowIndex * 64), UDim2.new(0.25, -8, 0, 56), C.Panel, 10)
			Theme.Text(box, { Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -20, 0, 16), TextSize = 12, TextColor3 = C.Muted, Text = fact[1] })
			Theme.Text(box, { Position = UDim2.fromOffset(10, 24), Size = UDim2.new(1, -20, 0, 26), Font = Theme.Fonts.Title, TextSize = 18, TextTruncate = Enum.TextTruncate.AtEnd, Text = fact[2] })
		end
		Theme.Text(detail, {
			Position = UDim2.fromOffset(0, 172),
			Size = UDim2.new(1, 0, 0, 20),
			TextSize = 14,
			TextColor3 = C.Muted,
			Text = "ตอนนี้อยู่ขั้น  " .. stageInfo(tostring(info.Stage)),
		})

		-- เงิน
		Theme.Text(detail, { Position = UDim2.fromOffset(0, 204), Size = UDim2.new(1, 0, 0, 22), Font = Theme.Fonts.Title, TextSize = 16, Text = "เงิน" })
		local moneyRow = Instance.new("Frame")
		moneyRow.Position = UDim2.fromOffset(0, 230)
		moneyRow.Size = UDim2.new(1, 0, 0, 44)
		moneyRow.BackgroundTransparency = 1
		moneyRow.Parent = detail
		local moneyLayout = Instance.new("UIListLayout")
		moneyLayout.FillDirection = Enum.FillDirection.Horizontal
		moneyLayout.Padding = UDim.new(0, 8)
		moneyLayout.SortOrder = Enum.SortOrder.LayoutOrder
		moneyLayout.Parent = moneyRow
		for index, amount in { 1000, 10000, 100000, 1000000 } do
			local button = Theme.Button(moneyRow, "+฿" .. fmt(amount), "success", UDim2.fromOffset(112, 44))
			button.LayoutOrder = index
			button.TextSize = 15
			button.Activated:Connect(function()
				run("Money", info.UserId, amount)
			end)
		end

		local customRow = Instance.new("Frame")
		customRow.Position = UDim2.fromOffset(0, 282)
		customRow.Size = UDim2.new(1, 0, 0, 44)
		customRow.BackgroundTransparency = 1
		customRow.Parent = detail
		local box = Instance.new("TextBox")
		box.Size = UDim2.new(1, -372, 1, -4)
		box.BackgroundColor3 = Color3.fromRGB(255, 252, 246)
		box.ClearTextOnFocus = false
		box.Font = Theme.Fonts.Title
		box.TextSize = 18
		box.TextColor3 = C.Text
		box.PlaceholderText = "จำนวน เช่น -500 หรือ 25000"
		box.PlaceholderColor3 = C.Muted
		box.Text = ""
		box.Parent = customRow
		Theme.Corner(box, 10)
		Theme.Stroke(box, C.Edge, 2)
		local function amount(): number?
			local value = tonumber((box.Text:gsub("[,%s฿]", "")))
			if not value then
				NotificationController:Show("ใส่จำนวนเป็นตัวเลขก่อน", "error")
			end
			return value and math.floor(value)
		end
		local add = Theme.Button(customRow, "เพิ่ม/ลด", "primary", UDim2.fromOffset(176, 44))
		add.Position = UDim2.new(1, -364, 0, 0)
		add.Activated:Connect(function()
			local value = amount()
			if value then
				run("Money", info.UserId, value)
			end
		end)
		local set = Theme.Button(customRow, "ตั้งเป็นจำนวนนี้", "secondary", UDim2.fromOffset(180, 44))
		set.Position = UDim2.new(1, -180, 0, 0)
		set.TextSize = 16
		set.Activated:Connect(function()
			local value = amount()
			if value then
				run("SetMoney", info.UserId, value)
			end
		end)

		-- ของ / อื่น ๆ
		Theme.Text(detail, { Position = UDim2.fromOffset(0, 338), Size = UDim2.new(1, 0, 0, 22), Font = Theme.Fonts.Title, TextSize = 16, Text = "ให้กระสอบ" })
		local sackRow = Instance.new("Frame")
		sackRow.Position = UDim2.fromOffset(0, 364)
		sackRow.Size = UDim2.new(1, 0, 0, 40)
		sackRow.BackgroundTransparency = 1
		sackRow.Parent = detail
		local sackLayout = Instance.new("UIListLayout")
		sackLayout.FillDirection = Enum.FillDirection.Horizontal
		sackLayout.Padding = UDim.new(0, 6)
		sackLayout.SortOrder = Enum.SortOrder.LayoutOrder
		sackLayout.Parent = sackRow
		for index, sack in SackTypes.List do
			local button = Theme.Button(sackRow, sack.DisplayName, "secondary", UDim2.new(1 / #SackTypes.List, -6, 1, 0))
			button.LayoutOrder = index
			button.TextSize = 13
			button.TextWrapped = true
			button.Activated:Connect(function()
				run("Sack", info.UserId, sack.Id)
			end)
		end

		local otherRow = Instance.new("Frame")
		otherRow.Position = UDim2.fromOffset(0, 418)
		otherRow.Size = UDim2.new(1, 0, 0, 44)
		otherRow.BackgroundTransparency = 1
		otherRow.Parent = detail
		local otherLayout = Instance.new("UIListLayout")
		otherLayout.FillDirection = Enum.FillDirection.Horizontal
		otherLayout.Padding = UDim.new(0, 8)
		otherLayout.Parent = otherRow
		Theme.Button(otherRow, "แจกช่วงคนแห่", "secondary", UDim2.fromOffset(170, 44)).Activated:Connect(function()
			run("Rush", info.UserId)
		end)
		if info.UserId ~= player.UserId then
			Theme.Button(otherRow, "วาร์ปไปหา", "secondary", UDim2.fromOffset(150, 44)).Activated:Connect(function()
				run("GoTo", info.UserId)
			end)
		end
	end

	refreshPlayers = function()
		if not window or not window:IsOpen() or not playersPage.Visible then
			return
		end
		local ok, list = Kit.Invoke("AdminAction", "Players")
		if not ok or type(list) ~= "table" then
			return
		end
		clear(listFrame)
		cache = {}
		for index, info in list do
			cache[info.UserId] = info
			local active = info.UserId == selectedUserId
			local button = Theme.Button(listFrame, "", if active then "primary" else "secondary", UDim2.new(1, -10, 0, 58))
			button.LayoutOrder = index
			Theme.Text(button, {
				Position = UDim2.fromOffset(12, 4),
				Size = UDim2.new(1, -24, 0, 22),
				TextSize = 16,
				TextTruncate = Enum.TextTruncate.AtEnd,
				Text = info.DisplayName .. (if info.Admin then "  ★" else ""),
			})
			Theme.Text(button, {
				Position = UDim2.fromOffset(12, 26),
				Size = UDim2.new(1, -24, 0, 18),
				TextSize = 13,
				Font = Theme.Fonts.Body,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextColor3 = C.Muted,
				Text = if info.Loading then "กำลังโหลด" else ("฿%s · %s"):format(fmt(info.Money), (stageInfo(tostring(info.Stage)))),
			})
			button.Activated:Connect(function()
				selectedUserId = info.UserId
				refreshPlayers()
			end)
		end
		if not (selectedUserId and cache[selectedUserId]) then
			selectedUserId = if list[1] then list[1].UserId else nil
		end
		drawDetail()
	end
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "AdminGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 14
	gui.Parent = player:WaitForChild("PlayerGui")

	window = Theme.Window(gui, {
		Name = "AdminWindow",
		Title = "หลังบ้าน",
		Subtitle = "เห็นแค่แอดมิน · ปรับเงิน ให้ของ ดูว่าคนเล่นติดตรงไหน",
		Glyph = "Chart",
		GlyphColor = Color3.fromRGB(70, 84, 104),
		DesignSize = Vector2.new(1040, 640),
	})
	local selectTab, pages = Kit.Tabs(window.Body, {
		{ Id = "Overview", Name = "ภาพรวมทั้งเกม" },
		{ Id = "Players", Name = "ผู้เล่นในเซิร์ฟนี้" },
	}, function(id)
		if id == "Overview" then
			task.spawn(loadOverview)
		else
			task.spawn(refreshPlayers)
		end
	end)
	buildOverview(pages.Overview)
	buildPlayers(pages.Players)

	local _, setActive = HudController:AddButton(20, "Admin", "หลังบ้าน", Enum.KeyCode.F4, Color3.fromRGB(70, 84, 104), function()
		window:Toggle()
	end)
	window.Opened:Connect(function()
		setActive(true)
		selectTab(if playersPage.Visible then "Players" else "Overview")
	end)
	window.Closed:Connect(function()
		setActive(false)
	end)
	-- ตัวเลขผู้เล่นเปลี่ยนบ่อย อัปเดตเองทุก 5 วิตอนเปิดแท็บผู้เล่น
	task.spawn(function()
		while true do
			task.wait(5)
			refreshPlayers()
		end
	end)
end

function AdminController:Start()
	if player:GetAttribute("IsAdmin") then
		build()
		return
	end
	local connection
	connection = player:GetAttributeChangedSignal("IsAdmin"):Connect(function()
		if player:GetAttribute("IsAdmin") then
			connection:Disconnect()
			build()
		end
	end)
end

return AdminController
