-- AdminOverview: แท็บ "ภาพรวมทั้งเกม" ของหน้าหลังบ้าน เรียงจาก "ต้องรู้ก่อน" ไป "รายละเอียด"
--   1 สรุปเป็นประโยค 3 ข้อ (แก้ตรงไหนก่อน / คนออกตอนไหน / แนวโน้ม)
--   2 ตัวเลขหลัก 5 ตัว เทียบกับช่วงก่อนหน้า
--   3 เส้นทางทูทอเรียล: แถบแคบลงตรงไหน คนหลุดตรงนั้น + เวลาที่ใช้แต่ละขั้น
--   4 คนเล่นรายวัน (ใหม่ / หน้าเดิม) กับจุดที่คนออกเกม
--   5 เล่นนานแค่ไหน กระสอบ เงินในเกม
-- ข้อมูลมาจาก AdminAction "Overview" (AdminService / MetricsService)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Charts = require(script.Parent:WaitForChild("Charts"))
local Glyph = require(script.Parent:WaitForChild("Glyph"))
local Kit = require(script.Parent:WaitForChild("Kit"))
local Theme = require(script.Parent:WaitForChild("Theme"))
local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local GuideConfig = require(Config:WaitForChild("GuideConfig"))
local SackTypes = require(Config:WaitForChild("SackTypes"))

local AdminOverview = {}

local C = Theme.Colors
local P = Charts.Colors
local CENTER = Enum.TextXAlignment.Center
local RIGHT = Enum.TextXAlignment.Right
local WHITE = Color3.new(1, 1, 1)
local WIDTH = 1130 -- ความกว้างเนื้อหา (DesignSize 1180 ลบขอบกับแถบเลื่อน)
local GAP = 12
local TOO_FEW = 3 -- คนน้อยกว่านี้ ไม่ชี้ว่าจุดไหนมีปัญหาเลย (คนที่ยังเล่นอยู่ก็นับว่ายังไม่ผ่าน)
local FEW = 10 -- คนน้อยกว่านี้ เตือนว่าอย่าเพิ่งเชื่อเปอร์เซ็นต์

---------------------------------------------------------------------
-- ตัวช่วย (แท็บผู้เล่นใช้ด้วย)
---------------------------------------------------------------------

function AdminOverview.Number(n: number): string
	local text = tostring(math.floor(n + 0.5))
	return (text:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""):gsub("^%-,", "-"))
end
local fmt = AdminOverview.Number

local function short(n: number): string
	if math.abs(n) >= 1e6 then
		return ("%.1fM"):format(n / 1e6)
	elseif math.abs(n) >= 1e4 then
		return ("%.1fK"):format(n / 1e3)
	end
	return fmt(n)
end

local function percent(part: number, whole: number): string
	return if whole > 0 then ("%d%%"):format(math.floor(part / whole * 100 + 0.5)) else "–"
end

function AdminOverview.Clear(frame: Instance)
	for _, child in frame:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- ขั้นที่ผู้เล่นอยู่ ("Tut:<Id>" / "Goal:<ลำดับ>") → ข้อความ, ไอคอน, อยู่ในทูทอเรียลไหม
function AdminOverview.Stage(stage: string): (string, string, boolean)
	local kind, rest = stage:match("^(%a+):(.+)$")
	if kind == "Tut" then
		for index, step in GuideConfig.Steps do
			if step.Id == rest then
				return ("สอนเล่น %d: %s"):format(index, step.Text), step.Icon, true
			end
		end
		return "สอนเล่น: ครบแล้ว ยังไม่กดปิด", "✅", true
	elseif kind == "Goal" then
		local index = tonumber(rest)
		local goal = index and GuideConfig.Goals[index]
		if not goal then
			return "ทำเป้าหมายครบทุกข้อ", "👑", false
		end
		local sack = goal.Id == "Sack" and SackTypes.Get(goal.Arg)
		return ("เป้าหมาย %d: %s"):format(index, if sack then goal.Text:format(sack.DisplayName) else goal.Text), goal.Icon, false
	end
	return "ไม่ทราบขั้น", "⏰", false
end

local function duration(seconds: number): string
	seconds = math.floor(seconds + 0.5)
	return if seconds < 60 then ("%d วิ"):format(seconds) else ("%d:%02d นาที"):format(seconds // 60, seconds % 60)
end

local function card(parent: Instance, x: number, width: number, height: number, title: string?, note: string?): Frame
	local frame = Charts.Box(parent, UDim2.fromOffset(x, 0), UDim2.fromOffset(width, height), P.Card, 14)
	Theme.Stroke(frame, C.Stroke, 1.5)
	Theme.Padding(frame, 14, 18)
	if title then
		Theme.Text(frame, { Size = UDim2.new(1, 0, 0, 22), Font = Theme.Fonts.Title, TextSize = 20, Text = title })
	end
	if note then
		Theme.Text(frame, { Position = UDim2.fromOffset(0, 23), Size = UDim2.new(1, 0, 0, 18), Font = Theme.Fonts.Body, TextSize = 15, TextColor3 = C.Muted, Text = note })
	end
	return frame
end

local function empty(parent: Instance, y: number, text: string)
	Theme.Text(parent, {
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, 0, 1, -y),
		TextXAlignment = CENTER,
		TextSize = 17,
		TextColor3 = C.Muted,
		TextWrapped = true,
		Text = text,
	})
end

---------------------------------------------------------------------
-- คิดตัวเลขทูทอเรียล
---------------------------------------------------------------------

type Step = { Name: string, Icon: string, Count: number, Reach: number, Time: number? }

-- Reach = คนที่ผ่านขั้นนี้ หรือทำขั้นหลังจากนี้ไปแล้ว (ทำข้ามขั้นได้ จึงนับแบบนี้ เส้นถึงจะแคบลงทางเดียว)
local function tutorialSteps(now: { [string]: number }): ({ Step }, number)
	local started = now["Tut:Start"] or 0
	local steps: { Step } = { { Name = "เริ่มเล่น", Icon = "🧑", Count = started, Reach = 0 } }
	for _, step in GuideConfig.Steps do
		local n = now["TutN:" .. step.Id] or 0
		table.insert(steps, {
			Name = step.Text,
			Icon = step.Icon,
			Count = now["Tut:" .. step.Id] or 0,
			Reach = 0,
			Time = if n > 0 then (now["TutSec:" .. step.Id] or 0) / n else nil,
		})
	end
	local best = now["Tut:Done"] or 0
	for index = #steps, 1, -1 do
		best = math.max(best, steps[index].Count)
		steps[index].Reach = best
	end
	-- คนที่เริ่มเมื่อวานแล้วมาทำต่อวันนี้ ทำให้บางขั้นมากกว่าคนเริ่ม: ใช้ตัวที่มากกว่าเป็นฐาน
	return steps, steps[1].Reach
end

-- ช่วงที่คนหายเยอะสุด คืนลำดับขั้นก่อนหน้า (หายระหว่างขั้นนี้กับขั้นถัดไป)
local function worstDrop(steps: { Step }): (number?, number)
	local worst, lost = nil, 0
	if steps[1].Reach < TOO_FEW then
		return nil, 0
	end
	for index = 1, #steps - 1 do
		local gone = steps[index].Reach - steps[index + 1].Reach
		if gone > lost then
			worst, lost = index, gone
		end
	end
	return worst, lost
end

local function quitList(now: { [string]: number }): ({ { Stage: string, Count: number } }, number)
	local list, total = {}, 0
	for name, value in now do
		local stage = name:match("^Quit:(.+)$")
		if stage and value > 0 then
			table.insert(list, { Stage = stage, Count = value })
			total += value
		end
	end
	table.sort(list, function(a, b)
		return if a.Count ~= b.Count then a.Count > b.Count else a.Stage < b.Stage
	end)
	return list, total
end

---------------------------------------------------------------------
-- วาด
---------------------------------------------------------------------

type Attach = (GuiObject, () -> { string }) -> ()

local function drawInsights(row: Frame, info)
	local now, before = info.Now, info.Before
	local steps, started = tutorialSteps(now)
	local worst, lost = worstDrop(steps)
	local quits, quitTotal = quitList(now)
	local period = if info.Span == 1 then "เมื่อวาน" else ("%d วันก่อนหน้า"):format(info.Span)
	local cells = {}

	if worst then
		local base = steps[worst].Reach
		table.insert(cells, {
			Glyph = "Bell",
			Color = P.Bad,
			Label = "แก้ตรงนี้ก่อน",
			Text = "คนหลุดเยอะสุดก่อน “" .. steps[worst + 1].Name .. "”",
			Note = ("หาย %s จาก %s คน (%s)%s"):format(fmt(lost), fmt(base), percent(lost, base), if started < FEW then " · คนยังน้อย อย่าเพิ่งสรุป" else ""),
		})
	else
		table.insert(cells, {
			Glyph = "Check",
			Color = if started >= TOO_FEW then P.Good else C.Muted,
			Label = "ทูทอเรียล",
			Text = if started >= TOO_FEW then "ไม่มีใครหลุดกลางทาง" elseif started > 0 then "คนยังน้อย ยังสรุปไม่ได้" else "ยังไม่มีคนเริ่มทูทอเรียล",
			Note = if started > 0 and started < TOO_FEW then ("เริ่มทูทอเรียลแค่ %s คน"):format(fmt(started)) elseif started > 0 then ("เริ่ม %s คน ผ่านครบทุกคน"):format(fmt(started)) else "ในช่วงเวลาที่เลือก",
		})
	end

	if quits[1] then
		local name = AdminOverview.Stage(quits[1].Stage)
		table.insert(cells, {
			Glyph = "Back",
			Color = P.Main,
			Label = "ออกเกมบ่อยสุดตอน",
			Text = name,
			Note = ("%s จาก %s ครั้งที่มีคนออก (%s)"):format(fmt(quits[1].Count), fmt(quitTotal), percent(quits[1].Count, quitTotal)),
		})
	else
		table.insert(cells, { Glyph = "Back", Color = C.Muted, Label = "ออกเกมบ่อยสุดตอน", Text = "ยังไม่มีใครออกเกม", Note = "ในช่วงเวลาที่เลือก" })
	end

	local players, old = now.Players or 0, before.Players or 0
	local change = players - old
	table.insert(cells, {
		Glyph = "Person",
		Color = if old == 0 or change == 0 then P.Second elseif change > 0 then P.Good else P.Bad,
		Label = "แนวโน้มคนเล่น",
		Text = if old == 0 then ("มีคนเล่น %s คน"):format(fmt(players)) elseif change == 0 then "คนเล่นเท่าเดิม" else ("คนเล่น%s %s"):format(if change > 0 then "เพิ่มขึ้น" else "ลดลง", percent(math.abs(change), old)),
		Note = if old == 0 then "ยังไม่มีข้อมูลของ" .. period .. "ให้เทียบ" else ("%s คน เทียบกับ %s คน%s"):format(fmt(players), fmt(old), " (" .. period .. ")"),
	})

	local width = (WIDTH - GAP * 2) / 3
	for index, cell in cells do
		local frame = card(row, (index - 1) * (width + GAP), width, 92)
		local badge = Charts.Box(frame, UDim2.new(0, -4, 0.5, -23), UDim2.fromOffset(46, 46), cell.Color, 14)
		Glyph.Draw(badge, cell.Glyph, 26, WHITE).Position = UDim2.fromScale(0.5, 0.5)
		local function line(y: number, height: number, size: number, text: string, color: Color3, font: Enum.Font)
			Theme.Text(frame, { Position = UDim2.fromOffset(54, y), Size = UDim2.new(1, -54, 0, height), TextSize = size, Font = font, TextColor3 = color, TextTruncate = Enum.TextTruncate.AtEnd, Text = text })
		end
		line(-4, 20, 15, cell.Label, C.Muted, Theme.Fonts.Bold)
		line(17, 26, 19, cell.Text, C.Text, Theme.Fonts.Title)
		line(46, 18, 15, cell.Note, C.Muted, Theme.Fonts.Body)
	end
end

local function drawNumbers(row: Frame, info, attach: Attach)
	local now, before = info.Now, info.Before
	local period = if info.Span == 1 then "เมื่อวาน" else ("%d วันก่อน"):format(info.Span)
	local function ratio(a: number?, b: number?): number?
		return if b and b > 0 then (a or 0) / b else nil
	end
	local function done(counts): number?
		local steps, started = tutorialSteps(counts)
		return ratio(steps[#steps].Reach, started)
	end
	local function daily(read: (any, number) -> number): { number }
		local values = {}
		for index, day in info.Trend do
			table.insert(values, read(day.Counts, index))
		end
		return values
	end
	local tiles = {
		{ Glyph = "Person", Name = "คนเล่น", Now = now.Players or 0, Old = before.Players or 0, Tip = "นับคนไม่ซ้ำในแต่ละวัน แล้วรวมทุกวัน", Days = daily(function(c)
			return c.Players or 0
		end) },
		{ Glyph = "Star", Name = "คนใหม่", Now = now.New or 0, Old = before.New or 0, Tip = "เข้าเกมครั้งแรกในชีวิต", Days = daily(function(c)
			return c.New or 0
		end) },
		{ Glyph = "Check", Name = "จบทูทอเรียล", Now = done(now), Old = done(before), Percent = true, Tip = "ทำครบทุกขั้น จากคนที่เริ่ม (ไม่นับคนกดข้าม)", Days = daily(function(c)
			return done(c) or 0
		end) },
		{ Glyph = "Undo", Name = "กลับมาวันถัดไป", Now = ratio(now.D1, info.NewNow), Old = ratio(before.D1, info.NewBefore), Percent = true, Tip = "คนใหม่ของวันก่อน ที่วันต่อมากลับมาเล่นอีก", Days = daily(function(c)
			return c.D1 or 0
		end) },
		{ Glyph = "Clock", Name = "เล่นเฉลี่ยต่อครั้ง", Now = ratio(now.Minutes, now.Joins), Old = ratio(before.Minutes, before.Joins), Unit = " นาที", Tip = "นับตั้งแต่เข้าจนออกจากเกม", Days = daily(function(c)
			return ratio(c.Minutes, c.Joins) or 0
		end) },
	}
	local width = (WIDTH - GAP * (#tiles - 1)) / #tiles
	for index, tile in tiles do
		local frame = card(row, (index - 1) * (width + GAP), width, 112)
		frame.Active = true
		Glyph.Draw(frame, tile.Glyph, 16, C.Muted).Position = UDim2.fromOffset(8, 9)
		Theme.Text(frame, { Position = UDim2.fromOffset(24, 0), Size = UDim2.new(1, -24, 0, 18), TextSize = 16, TextColor3 = C.Muted, Text = tile.Name })
		local function show(value: number?): string
			if not value then
				return "–"
			elseif tile.Percent then
				return ("%d%%"):format(math.floor(value * 100 + 0.5))
			elseif tile.Unit then
				return ("%.1f"):format(value) .. tile.Unit
			end
			return short(value)
		end
		Theme.Text(frame, { Position = UDim2.fromOffset(0, 21), Size = UDim2.new(1, 0, 0, 38), Font = Theme.Fonts.Title, TextSize = 29, Text = show(tile.Now) })
		-- ขึ้นหรือลงจากช่วงก่อนหน้า: ลูกศร + ตัวเลข (ไม่ใช้สีอย่างเดียว)
		local text, color = "ยังเทียบไม่ได้", C.Muted
		if tile.Now and tile.Old and (tile.Old > 0 or tile.Percent) then
			local diff = tile.Now - tile.Old
			local amount = if tile.Percent then math.floor(math.abs(diff) * 100 + 0.5) else math.floor(math.abs(diff) / math.max(tile.Old, 0.001) * 100 + 0.5)
			if amount == 0 then
				text = "เท่าเดิม"
			else
				text = ("%s %d%s"):format(if diff > 0 then "▲" else "▼", amount, if tile.Percent then " จุด" else "%")
				color = Theme.Ink(if diff > 0 then P.Good else P.Bad)
			end
		end
		Theme.Text(frame, { Position = UDim2.fromOffset(0, 64), Size = UDim2.new(0.55, 0, 0, 18), TextSize = 15, TextColor3 = color, Text = text })
		Charts.Mini(frame, UDim2.new(1, -72, 0, 48), Vector2.new(72, 34), tile.Days, info.Span)
		attach(frame, function()
			return { tile.Name .. "  " .. show(tile.Now), period .. "  " .. show(if tile.Old == 0 and not tile.Percent then nil else tile.Old), tile.Tip }
		end)
	end
end

local function drawTutorial(row: Frame, info, attach: Attach)
	local now = info.Now
	local steps, started = tutorialSteps(now)
	local frame = card(row, 0, WIDTH, 356, "เส้นทางทูทอเรียล", "แถบกว้าง = คนยังอยู่เยอะ · แคบลงตรงไหน คนหลุดตรงนั้น (รวมคนที่กำลังเล่นอยู่) · เวลา = ใช้เฉลี่ยต่อขั้น")
	if started == 0 then
		empty(frame, 40, "ยังไม่มีใครเริ่มทูทอเรียลในช่วงนี้\nลองเลือก 7 วัน หรือ 30 วัน")
		return
	end
	local inner = WIDTH - 36
	local slot = inner / #steps
	local worst = worstDrop(steps)
	local shares = {}
	for _, step in steps do
		table.insert(shares, step.Reach / started)
	end

	local FLOW_Y, FLOW_H = 128, 84
	Charts.Flow(frame, UDim2.fromOffset(0, FLOW_Y), Vector2.new(inner, FLOW_H), shares, worst)
	for index, step in steps do
		local x = (index - 1) * slot
		local cell = Charts.Box(frame, UDim2.fromOffset(x, 48), UDim2.fromOffset(slot, 230))
		cell.Active = true
		local lost = if index > 1 then steps[index - 1].Reach - step.Reach else 0
		local bad = worst ~= nil and index == worst + 1
		Kit.Badge(cell, UDim2.new(0.5, -17, 0, 2), 34, step.Icon, if bad then P.Bad else P.Main)
		Theme.Text(cell, {
			Position = UDim2.fromOffset(6, 39),
			Size = UDim2.new(1, -12, 0, 38),
			TextXAlignment = CENTER,
			TextWrapped = true,
			TextSize = 15,
			LineHeight = 1.05,
			Text = step.Name,
		})
		Theme.Text(cell, { Position = UDim2.fromOffset(0, 168), Size = UDim2.new(1, 0, 0, 28), TextXAlignment = CENTER, Font = Theme.Fonts.Title, TextSize = 25, Text = percent(step.Reach, started) })
		Theme.Text(cell, {
			Position = UDim2.fromOffset(0, 198),
			Size = UDim2.new(1, 0, 0, 20),
			TextXAlignment = CENTER,
			TextSize = 15,
			Font = Theme.Fonts.Body,
			TextColor3 = C.Muted,
			Text = fmt(step.Reach) .. " คน" .. (if step.Time then "  ·  " .. duration(step.Time) else ""),
		})
		if lost > 0 then
			-- ป้ายคนหาย คร่อมรอยต่อระหว่างขั้นก่อนกับขั้นนี้
			local pill = Theme.Text(frame, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(x, FLOW_Y + FLOW_H / 2),
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, 24),
				BackgroundTransparency = 0,
				BackgroundColor3 = if bad then P.Bad else P.Card,
				TextColor3 = if bad then WHITE else C.Text,
				TextXAlignment = CENTER,
				TextSize = 15,
				ZIndex = 3,
				Text = ("หาย %s คน"):format(fmt(lost)),
			})
			Theme.Corner(pill, 12)
			Theme.Stroke(pill, if bad then P.Card else C.Stroke, 2)
			Theme.Padding(pill, 0, 9)
		end
		attach(cell, function()
			local lines = { step.Name, ("ไปถึงขั้นนี้ %s คน (%s)"):format(fmt(step.Reach), percent(step.Reach, started)) }
			if index > 1 then
				table.insert(lines, ("หายจากขั้นก่อน %s คน (%s)"):format(fmt(lost), percent(lost, steps[index - 1].Reach)))
				if step.Count < step.Reach then
					table.insert(lines, ("ทำขั้นนี้จริง %s คน ที่เหลือข้ามไปทำขั้นหลัง"):format(fmt(step.Count)))
				end
			end
			if step.Time then
				table.insert(lines, "ใช้เวลาเฉลี่ย " .. duration(step.Time))
			end
			return lines
		end)
	end

	-- สุดท้ายแล้วคนที่เริ่มไปอยู่ไหน
	local finished = math.min(steps[#steps].Reach, started)
	local skipped = math.min(now["Tut:Skip"] or 0, started - finished)
	Theme.Text(frame, { Position = UDim2.fromOffset(0, 300), Size = UDim2.fromOffset(150, 28), TextSize = 16, TextColor3 = C.Muted, Text = "คนที่เริ่มทั้งหมด" })
	Charts.Split(frame, UDim2.fromOffset(150, 300), inner - 150, {
		{ Name = "ทำครบทุกขั้น", Value = finished, Color = P.Good, Ink = WHITE },
		{ Name = "กดข้าม", Value = skipped, Color = P.Second, Ink = WHITE },
		{ Name = "ยังทำไม่จบ หรือเลิกเล่น", Value = started - finished - skipped, Color = P.Quiet, Ink = C.Text },
	}, attach)
end

local function legend(parent: Instance, y: number, items: { { Name: string, Color: Color3 } })
	local holder = Charts.Box(parent, UDim2.fromOffset(0, y), UDim2.new(1, 0, 0, 20))
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 16)
	layout.Parent = holder
	for index, item in items do
		local entry = Charts.Box(holder, UDim2.new(), UDim2.fromOffset(0, 20))
		entry.LayoutOrder = index
		entry.AutomaticSize = Enum.AutomaticSize.X
		Charts.Box(entry, UDim2.fromOffset(0, 4), UDim2.fromOffset(12, 12), item.Color, 3)
		Theme.Text(entry, { Position = UDim2.fromOffset(18, 0), Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, TextSize = 15, TextColor3 = C.Muted, Text = item.Name })
	end
end

local function drawPeople(row: Frame, info, attach: Attach)
	local width = 690
	local frame = card(row, 0, width, 288, "คนเล่นแต่ละวัน", if info.Span == 1 then "7 วันล่าสุด · แท่งขวาสุดคือวันนี้ (ยังไม่จบวัน)" else "นับคนไม่ซ้ำ · แท่งขวาสุดคือวันนี้ (ยังไม่จบวัน)")
	legend(frame, 2, { { Name = "คนใหม่", Color = P.Second }, { Name = "หน้าเดิม", Color = P.Main } })
	local columns: { Charts.Column } = {}
	local many = #info.Trend > 14
	for index, day in info.Trend do
		local players = day.Counts.Players or 0
		local new = math.min(day.Counts.New or 0, players)
		local label = day.Day:sub(9, 10) .. "/" .. day.Day:sub(6, 7)
		table.insert(columns, {
			Label = if index == #info.Trend then "วันนี้" elseif many and (#info.Trend - index) % 5 ~= 0 then "" else label,
			Parts = { players - new, new },
			Cap = if not many and players > 0 then fmt(players) else nil,
			Tip = { label .. "  " .. fmt(players) .. " คน", ("คนใหม่ %s · หน้าเดิม %s"):format(fmt(new), fmt(players - new)), ("เข้าเกม %s ครั้ง"):format(fmt(day.Counts.Joins or 0)) },
		})
	end
	Charts.Columns(frame, UDim2.fromOffset(0, 50), Vector2.new(width - 36, 210), columns, { P.Main, P.Second }, true, attach)
end

local function drawQuits(row: Frame, info, attach: Attach)
	local x = 690 + GAP
	local list, total = quitList(info.Now)
	local frame = card(row, x, WIDTH - x, 288, "คนออกเกมตอนไหน", "5 จุดแรกที่คนออกบ่อยสุด")
	if total == 0 then
		empty(frame, 40, "ยังไม่มีใครออกเกมในช่วงนี้")
		return
	end
	local inner = WIDTH - x - 36
	for index = 1, math.min(#list, 5) do
		local quit = list[index]
		local name, icon, tutorial = AdminOverview.Stage(quit.Stage)
		local line = Charts.Box(frame, UDim2.fromOffset(0, 50 + (index - 1) * 43), UDim2.fromOffset(inner, 38))
		line.Active = true
		Kit.Badge(line, UDim2.fromOffset(0, 1), 32, icon, if index == 1 then P.Bad else P.Quiet)
		Theme.Text(line, { Position = UDim2.fromOffset(42, 0), Size = UDim2.new(1, -96, 0, 20), TextSize = 16, TextTruncate = Enum.TextTruncate.AtEnd, Text = name })
		Theme.Text(line, { Position = UDim2.new(1, -50, 0, 0), Size = UDim2.fromOffset(50, 20), TextXAlignment = RIGHT, Font = Theme.Fonts.Title, TextSize = 17, Text = percent(quit.Count, total) })
		Charts.Box(line, UDim2.fromOffset(42, 24), UDim2.fromOffset((inner - 42) * quit.Count / list[1].Count, 6), if index == 1 then P.Bad else P.Main, 3)
		attach(line, function()
			return { name, ("ออก %s ครั้ง จากทั้งหมด %s"):format(fmt(quit.Count), fmt(total)), if tutorial then "ยังอยู่ในช่วงสอนเล่น" else "ผ่านช่วงสอนเล่นแล้ว" }
		end)
	end
end

local function drawBottom(row: Frame, info, attach: Attach)
	local now = info.Now
	local width = (WIDTH - GAP * 2) / 3
	local inner = width - 36

	-- เล่นนานแค่ไหน: หาช่วงที่คนตรงกลางอยู่
	local lengthTotal = 0
	for _, bucket in info.Lengths do
		lengthTotal += now["Len:" .. bucket] or 0
	end
	local middle, seen = nil, 0
	for index, bucket in info.Lengths do
		seen += now["Len:" .. bucket] or 0
		if not middle and lengthTotal > 0 and seen >= lengthTotal / 2 then
			middle = index
		end
	end
	local lengths = card(row, 0, width, 250, "เล่นนานแค่ไหนต่อครั้ง", if middle then ("ครึ่งหนึ่งเล่นไม่เกินช่วง %s นาที"):format(info.Lengths[middle]) else "หน่วยเป็นนาที")
	if lengthTotal == 0 then
		empty(lengths, 40, "ยังไม่มีใครเล่นจบรอบในช่วงนี้")
	else
		local columns: { Charts.Column } = {}
		for index, bucket in info.Lengths do
			local value = now["Len:" .. bucket] or 0
			table.insert(columns, {
				Label = bucket,
				Parts = { value },
				Cap = percent(value, lengthTotal),
				Quiet = index ~= middle,
				Tip = { bucket .. " นาที", ("%s ครั้ง จาก %s"):format(fmt(value), fmt(lengthTotal)) },
			})
		end
		Charts.Columns(lengths, UDim2.fromOffset(0, 48), Vector2.new(inner, 174), columns, { P.Main }, false, attach)
	end

	-- กระสอบ
	local sacks = card(row, width + GAP, width, 250, "กระสอบที่คนซื้อ", ("เปิดไปทั้งหมด %s ใบ รวมใบฟรี"):format(fmt(now.Opened or 0)))
	local most = 1
	for _, sack in SackTypes.List do
		most = math.max(most, now["Sack:" .. sack.Id] or 0)
	end
	for index, sack in SackTypes.List do
		local value = now["Sack:" .. sack.Id] or 0
		local y = 50 + (index - 1) * 35
		local swatch = Charts.Box(sacks, UDim2.fromOffset(0, y + 2), UDim2.fromOffset(26, 26), sack.Color, 8)
		Theme.Stroke(swatch, C.Edge, 1.5, 0.4)
		Glyph.Draw(swatch, "Box", 15, Theme.Ink(sack.Color)).Position = UDim2.fromScale(0.5, 0.5)
		Theme.Text(sacks, { Position = UDim2.fromOffset(36, y), Size = UDim2.new(1, -96, 0, 18), TextSize = 16, TextTruncate = Enum.TextTruncate.AtEnd, Text = sack.DisplayName })
		Theme.Text(sacks, { Position = UDim2.new(1, -60, 0, y), Size = UDim2.fromOffset(60, 18), TextXAlignment = RIGHT, TextSize = 16, Font = Theme.Fonts.Title, Text = fmt(value) })
		if value > 0 then
			Charts.Box(sacks, UDim2.fromOffset(36, y + 21), UDim2.fromOffset((inner - 36) * value / most, 6), P.Main, 3)
		else
			Charts.Box(sacks, UDim2.fromOffset(36, y + 23), UDim2.fromOffset(inner - 36, 1), P.Grid)
		end
	end

	-- เงินในเกม: ได้มากกว่าใช้เยอะ ๆ = ของในเกมถูกเกินไป
	local earned, spent = now.SoldBaht or 0, now.Spent or 0
	local economy = card(row, (width + GAP) * 2, width, 250, "เงินในเกม", "จากการเล่นจริง ไม่รวมเงินที่แอดมินให้")
	local topMoney = math.max(earned, spent, 1)
	for index, item in { { "คนได้จากขายเสื้อ", earned, P.Main }, { "คนใช้ออกไป", spent, P.Second } } do
		local y = 48 + (index - 1) * 50
		Theme.Text(economy, { Position = UDim2.fromOffset(0, y), Size = UDim2.new(0.6, 0, 0, 22), TextSize = 16, TextColor3 = C.Muted, Text = item[1] })
		Theme.Text(economy, { Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 22), TextXAlignment = RIGHT, Font = Theme.Fonts.Title, TextSize = 20, Text = "฿" .. short(item[2]) })
		Charts.Box(economy, UDim2.fromOffset(0, y + 26), UDim2.fromOffset(math.max(inner * item[2] / topMoney, 2), 10), item[3], 4)
	end
	local facts = {
		{ "ขายเสื้อ", fmt(now.Sold or 0) .. " ตัว" },
		{ "ส่งของ", fmt(now.Delivered or 0) .. " งาน" },
		{ "คนพร้อมกันสูงสุด", fmt(now["Max:Server"] or 0) .. " คน" },
		{ "แอดมินให้เงิน", "฿" .. short(now.AdminBaht or 0) },
	}
	for index, fact in facts do
		local x, y = ((index - 1) % 2) * (inner / 2 + 4), 152 + (index - 1) // 2 * 36
		local cell = Charts.Box(economy, UDim2.fromOffset(x, y), UDim2.fromOffset(inner / 2 - 4, 32), C.PanelLight, 8)
		Theme.Text(cell, { Position = UDim2.fromOffset(9, 0), Size = UDim2.new(1, -18, 1, 0), TextSize = 14, TextColor3 = C.Muted, Text = fact[1] })
		Theme.Text(cell, { Position = UDim2.fromOffset(9, 0), Size = UDim2.new(1, -18, 1, 0), TextXAlignment = RIGHT, TextSize = 15, Text = fact[2] })
	end
end

---------------------------------------------------------------------
-- สร้างหน้า
---------------------------------------------------------------------

-- page = หน้าของแท็บ · bar = พื้นที่ว่างขวาของแถวแท็บ (ปุ่มเลือกช่วงเวลา) · คืนฟังก์ชันโหลดข้อมูลใหม่
function AdminOverview.Build(page: Frame, bar: Frame, windowFrame: Frame): () -> ()
	local attach = Charts.Tooltip(windowFrame)
	local days, token = 7, 0
	local load: () -> ()

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 8)
	layout.Parent = bar
	-- ข้อมูลมาจากไหน + ออนไลน์กี่คน
	local status = Charts.Box(bar, UDim2.new(), UDim2.fromOffset(0, 30), C.PanelLight, 15)
	status.LayoutOrder = 0
	status.AutomaticSize = Enum.AutomaticSize.X
	Theme.Padding(status, 0, 12)
	local dot = Charts.Box(status, UDim2.new(0, 0, 0.5, -4), UDim2.fromOffset(8, 8), C.Muted, 4)
	local statusText = Theme.Text(status, { Position = UDim2.fromOffset(14, 0), Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, TextSize = 15, TextColor3 = C.Muted, Text = "กำลังโหลด" })

	local buttons = {}
	local function paint()
		for value, button in buttons do
			Theme.SetButtonVariant(button, if value == days then "primary" else "secondary")
		end
	end
	for order, option in { { 1, "วันนี้" }, { 7, "7 วัน" }, { 30, "30 วัน" } } do
		local button = Theme.Button(bar, option[2], "secondary", UDim2.fromOffset(84, 40))
		button.LayoutOrder = order
		button.TextSize = 16
		buttons[option[1]] = button
		button.Activated:Connect(function()
			days = option[1]
			paint()
			load()
		end)
	end
	local reload = Theme.Button(bar, "โหลดใหม่", "secondary", UDim2.fromOffset(98, 40))
	reload.LayoutOrder = 9
	reload.TextSize = 17
	reload.Activated:Connect(function()
		load()
	end)
	paint()

	local scroll = Theme.Scroll(page)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, GAP)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = scroll
	Theme.Padding(scroll, 3, 3)

	local function draw(info)
		AdminOverview.Clear(scroll)
		local order = 0
		local function row(height: number): Frame
			order += 1
			local frame = Charts.Box(scroll, UDim2.new(), UDim2.fromOffset(WIDTH, height))
			frame.LayoutOrder = order
			return frame
		end
		dot.BackgroundColor3 = if info.Live and info.Failed == 0 then P.Good else P.Main
		statusText.Text = (if not info.Live then "Studio: นับแค่เซิร์ฟนี้" elseif info.Failed > 0 then ("อ่านไม่ได้ %d วัน"):format(info.Failed) else "รวมทุกเซิร์ฟ") .. (" · ออนไลน์ที่นี่ %d"):format(info.Online)
		drawInsights(row(92), info)
		drawNumbers(row(112), info, attach)
		drawTutorial(row(356), info, attach)
		local people = row(288)
		drawPeople(people, info, attach)
		drawQuits(people, info, attach)
		drawBottom(row(254), info, attach)
	end

	load = function()
		token += 1
		local mine = token
		statusText.Text = "กำลังโหลด"
		local ok, info = Kit.Invoke("AdminAction", "Overview", days)
		if mine ~= token then
			return -- กดเปลี่ยนช่วงไปแล้วระหว่างรอ
		end
		if ok and type(info) == "table" then
			draw(info)
			return
		end
		statusText.Text = "โหลดไม่สำเร็จ"
		dot.BackgroundColor3 = P.Bad
		AdminOverview.Clear(scroll)
		Theme.Text(scroll, { Size = UDim2.new(1, 0, 0, 30), TextColor3 = C.Danger, Text = "โหลดไม่สำเร็จ: " .. tostring(info or "server ไม่ตอบ") })
	end
	return load
end

return AdminOverview
