-- StaffPage: แท็บพนักงานในหน้าต่างจัดการร้าน
--   ซ้าย = พนักงาน 4 คน เห็นทันทีว่าใครทำอะไรอยู่ ใครติดปัญหา · ขวา = คนที่เลือก: จ้าง อัปเลเวล ให้พัก ตั้งคำสั่ง เลือกที่ยืน
--   คำสั่งทั้งหมดมาจาก StaffConfig.Roles[].Orders เพิ่มข้อใหม่ที่นั่นแล้วโผล่ในหน้านี้เอง

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StaffConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("StaffConfig"))
local Kit = require(script.Parent:WaitForChild("Kit"))
local Theme = require(script.Parent:WaitForChild("Theme"))

local C = Theme.Colors
local LIST_WIDTH, GAP, CARD = 244, 12, 118

local StaffPage = {}

export type Host = {
	State: () -> any,
	Request: (action: string, value: any?) -> (),
	OnRender: (() -> ()) -> (),
}

local WORK_TEXT = { Cashier = "คิดเงิน %d คน", Stocker = "แขวน %d ตัว", Rider = "ส่ง %d งาน", Cleaner = "ซักหรือเย็บ %d ตัว" }

local function statLine(role: StaffConfig.StaffRole, level: number, stockRoom: boolean?): string
	local text = role.StatText
	for name, value in StaffConfig.StatsOf(role, level, stockRoom) do
		text = text:gsub("{" .. name .. "}", ("%g"):format(value))
	end
	return text
end

local function dots(level: number): string
	return string.rep("●", level) .. string.rep("○", StaffConfig.MaxLevel - level)
end

local function statusColor(entry: any): Color3
	return if entry.Off then C.Stroke elseif entry.Stuck then C.Danger else C.Success
end

local function dot(parent: Instance, position: UDim2): Frame
	return Kit.Panel(parent, position, UDim2.fromOffset(10, 10), C.Stroke, 5)
end

local function group(parent: Instance, name: string): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.Parent = parent
	return frame
end

-- เลือก 1 จากหลายอย่าง: รางเดียว ตัวที่เลือกเป็นสีส้ม คืนฟังก์ชันตั้งค่าที่เลือก
local function segmented(parent: Instance, position: UDim2, size: UDim2, options: { { Id: string, Name: string } }, onPick: (string) -> ()): (string) -> ()
	local track = Kit.Panel(parent, position, size, C.Backdrop, 10)
	local buttons: { [string]: TextButton } = {}
	local function show(id: string)
		for key, button in buttons do
			local on = key == id
			button.BackgroundTransparency = if on then 0 else 1
			button.TextColor3 = if on then Color3.new(1, 1, 1) else C.Text
			button.Font = if on then Theme.Fonts.Bold else Theme.Fonts.Body
		end
	end
	for index, option in options do
		local button = Instance.new("TextButton")
		button.Name = option.Id
		button.AutoButtonColor = false
		button.Position = UDim2.new((index - 1) / #options, 3, 0, 3)
		button.Size = UDim2.new(1 / #options, -6, 1, -6)
		button.BackgroundColor3 = C.AccentDark
		button.TextSize = 15
		button.Text = option.Name
		button.Parent = track
		Theme.Corner(button, 8)
		buttons[option.Id] = button
		button.Activated:Connect(function()
			show(option.Id)
			onPick(option.Id)
		end)
	end
	return show
end

-- การ์ดในรายชื่อด้านซ้าย
local function buildCard(parent: Instance, index: number, role: StaffConfig.StaffRole, host: Host, onPick: () -> ()): (boolean) -> ()
	local card = Instance.new("TextButton")
	card.Name = role.Id
	card.Text = ""
	card.AutoButtonColor = false
	card.Position = UDim2.fromOffset(0, (index - 1) * (CARD + 10))
	card.Size = UDim2.fromOffset(LIST_WIDTH, CARD)
	card.BackgroundColor3 = C.PanelLight
	card.Parent = parent
	Theme.Corner(card, 12)
	local stroke = Theme.Stroke(card, C.AccentDark, 2)
	stroke.Enabled = false
	card.Activated:Connect(onPick)
	Kit.Badge(card, UDim2.fromOffset(12, 12), 44, role.Icon, role.Color)
	Theme.Text(card, { Position = UDim2.fromOffset(66, 10), Size = UDim2.new(1, -74, 0, 24), Font = Theme.Fonts.Title, TextSize = 19, Text = role.Name })
	local sub = Theme.Text(card, { Position = UDim2.fromOffset(66, 34), Size = UDim2.new(1, -74, 0, 22), TextSize = 15, TextColor3 = C.AccentDark, Text = "" })
	local light = dot(card, UDim2.fromOffset(14, 73))
	local status = Theme.Text(card, {
		Position = UDim2.fromOffset(32, 66),
		Size = UDim2.new(1, -42, 0, 44),
		TextSize = 15,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Theme.Fonts.Body,
		Text = "",
	})
	host.OnRender(function()
		local entry = host.State().Staff[role.Id]
		sub.Text = if entry then dots(entry.Level) else "จ้าง " .. Theme.FormatMoney(role.HirePrice)
		light.Visible = entry ~= nil
		status.Position = UDim2.fromOffset(if entry then 32 else 14, 66)
		if entry then
			light.BackgroundColor3 = statusColor(entry)
			status.Text = entry.Status
			status.TextColor3 = if entry.Stuck then Theme.Ink(C.Danger) else C.Muted
		else
			status.Text = "ยังไม่ได้จ้าง"
			status.TextColor3 = C.Muted
		end
	end)
	return function(selected: boolean)
		stroke.Enabled = selected
		card.BackgroundColor3 = if selected then C.CreamTop else C.PanelLight
	end
end

-- ยังไม่ได้จ้าง: ทำอะไรให้ได้บ้าง ต้องมีอะไร คิดเงินยังไง
local function buildHire(page: Frame, role: StaffConfig.StaffRole, host: Host)
	Theme.Text(page, {
		Position = UDim2.fromOffset(18, 88),
		Size = UDim2.new(1, -36, 0, 76),
		TextSize = 18,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Theme.Fonts.Body,
		Text = role.Description,
	})
	for index, row in {
		{ "ร้านต้องมี", role.Needs },
		{ "เริ่มที่", statLine(role, 1) },
		{ "เลเวลเต็ม", statLine(role, StaffConfig.MaxLevel) },
		{ "ส่วนแบ่ง", role.CutText .. " ไม่มีเงินเดือน" },
	} do
		local y = 178 + (index - 1) * 40
		Theme.Text(page, { Position = UDim2.fromOffset(18, y), Size = UDim2.fromOffset(110, 32), TextSize = 16, TextColor3 = C.Muted, Font = Theme.Fonts.Body, Text = row[1] })
		Theme.Text(page, { Position = UDim2.fromOffset(134, y), Size = UDim2.new(1, -152, 0, 32), TextSize = 17, Text = row[2] })
	end
	local buy = Theme.Button(page, "จ้าง " .. Theme.FormatMoney(role.HirePrice), "success", UDim2.new(1, -36, 0, 54))
	buy.AnchorPoint = Vector2.new(0, 1)
	buy.Position = UDim2.new(0, 18, 1, -18)
	buy.TextSize = 21
	buy.Activated:Connect(function()
		host.Request("Hire", role.Id)
	end)
	host.OnRender(function()
		local money = Players.LocalPlayer:GetAttribute("Money") or 0
		Theme.SetButtonVariant(buy, if money >= role.HirePrice then "success" else "secondary")
	end)
end

-- จ้างแล้ว: ทำอะไรอยู่ อัปเลเวล ตั้งคำสั่ง
local function buildWork(page: Frame, role: StaffConfig.StaffRole, host: Host)
	local rest = Theme.Button(page, "", "secondary", UDim2.fromOffset(140, 42))
	rest.AnchorPoint = Vector2.new(1, 0)
	rest.Position = UDim2.new(1, -16, 0, 16)
	rest.TextSize = 17
	rest.Activated:Connect(function()
		host.Request("Toggle", role.Id)
	end)

	local strip = Kit.Panel(page, UDim2.fromOffset(16, 82), UDim2.new(1, -32, 0, 38), C.CreamTop, 10)
	local light = dot(strip, UDim2.fromOffset(12, 14))
	local status = Theme.Text(strip, { Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -250, 1, 0), TextSize = 16, TextTruncate = Enum.TextTruncate.AtEnd, Text = "" })
	local today = Theme.Text(strip, {
		Position = UDim2.new(1, -222, 0, 0),
		Size = UDim2.new(0, 210, 1, 0),
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = Theme.Fonts.Body,
		TextColor3 = C.Muted,
		Text = "",
	})

	local now = Theme.Text(page, { Position = UDim2.fromOffset(18, 130), Size = UDim2.new(1, -250, 0, 26), TextSize = 16, Text = "" })
	local nextLevel = Theme.Text(page, { Position = UDim2.fromOffset(18, 156), Size = UDim2.new(1, -250, 0, 24), TextSize = 15, Font = Theme.Fonts.Body, TextColor3 = C.Muted, Text = "" })
	local buy = Theme.Button(page, "", "success", UDim2.fromOffset(208, 44))
	buy.AnchorPoint = Vector2.new(1, 0)
	buy.Position = UDim2.new(1, -16, 0, 133)
	buy.TextSize = 17
	buy.Activated:Connect(function()
		host.Request("Hire", role.Id)
	end)
	local line = Kit.Panel(page, UDim2.fromOffset(18, 190), UDim2.new(1, -36, 0, 2), C.Stroke, 1)
	line.BackgroundTransparency = 0.5

	local y = 204
	local shows: { [string]: (string) -> () } = {}
	for _, order in role.Orders do
		Theme.Text(page, { Position = UDim2.fromOffset(18, y), Size = UDim2.fromOffset(170, 40), TextSize = 16, Text = order.Name })
		shows[order.Id] = segmented(page, UDim2.fromOffset(190, y), UDim2.new(1, -206, 0, 40), order.Options, function(id)
			host.Request("Order", { Role = role.Id, Order = order.Id, Value = id })
		end)
		y += 48
	end
	local spotText, spotClear
	if role.Spot then
		spotText = Theme.Text(page, { Position = UDim2.fromOffset(18, y), Size = UDim2.fromOffset(170, 40), TextSize = 16, Text = "ที่ประจำ" })
		local set = Theme.Button(page, "ยืนตรงที่ฉันยืนอยู่", "secondary", UDim2.fromOffset(200, 38))
		set.Position = UDim2.fromOffset(190, y)
		set.TextSize = 15
		set.Activated:Connect(function()
			host.Request("Spot", { Role = role.Id })
		end)
		spotClear = Theme.Button(page, "หาที่เอง", "secondary", UDim2.fromOffset(120, 38))
		spotClear.Position = UDim2.fromOffset(400, y)
		spotClear.TextSize = 15
		spotClear.Activated:Connect(function()
			host.Request("Spot", { Role = role.Id, Clear = true })
		end)
	end

	host.OnRender(function()
		local state = host.State()
		local entry = state.Staff[role.Id]
		if not entry then
			return
		end
		rest.Text = if entry.Off then "เรียกมาทำงาน" else "ให้กลับไปพัก"
		Theme.SetButtonVariant(rest, if entry.Off then "success" else "secondary")
		light.BackgroundColor3 = statusColor(entry)
		status.Text = entry.Status
		status.TextColor3 = if entry.Stuck then Theme.Ink(C.Danger) else C.Text
		local done, cut = state.Book[role.Id] or 0, state.Book["Cut_" .. role.Id] or 0
		today.Text = if done > 0 then "รอบนี้ " .. WORK_TEXT[role.Id]:format(done) .. " · ได้แบ่ง " .. Theme.FormatMoney(cut) else ""
		local room = role.Id == "Stocker" and state.StockRoom
		now.Text = "ตอนนี้ " .. statLine(role, entry.Level, room) .. (if room then " (มีห้องหลังร้าน)" else "")
		if entry.Level < StaffConfig.MaxLevel then
			local price = StaffConfig.PriceOf(role, entry.Level + 1)
			nextLevel.Text = "เลเวลหน้า " .. statLine(role, entry.Level + 1, room)
			buy.Text = ("อัปเลเวล %d  %s"):format(entry.Level + 1, Theme.FormatMoney(price))
			Theme.SetButtonVariant(buy, if (Players.LocalPlayer:GetAttribute("Money") or 0) >= price then "success" else "secondary")
		else
			nextLevel.Text = "ส่วนแบ่ง " .. role.CutText
			buy.Text = "เลเวลเต็มแล้ว"
			Theme.SetButtonVariant(buy, "secondary")
		end
		for id, show in shows do
			show(state.Orders[role.Id][id])
		end
		if spotText and spotClear then
			spotText.Text = if entry.Spot then "ที่ประจำ: คุณเลือกให้" else "ที่ประจำ: หาเอง"
			spotClear.Visible = entry.Spot
		end
	end)
end

function StaffPage.Build(page: Frame, host: Host)
	local marks: { [string]: (boolean) -> () } = {}
	local details: { [string]: Frame } = {}
	local function select(id: string)
		for key, mark in marks do
			mark(key == id)
			details[key].Visible = key == id
		end
	end
	for index, role in StaffConfig.Roles do
		marks[role.Id] = buildCard(page, index, role, host, function()
			select(role.Id)
		end)
		local detail = Kit.Panel(page, UDim2.fromOffset(LIST_WIDTH + GAP, 0), UDim2.new(1, -(LIST_WIDTH + GAP), 0, 4 * CARD + 30), C.PanelLight, 14)
		detail.Name = "Detail_" .. role.Id
		details[role.Id] = detail
		Kit.Badge(detail, UDim2.fromOffset(16, 14), 54, role.Icon, role.Color)
		Theme.Text(detail, { Position = UDim2.fromOffset(84, 14), Size = UDim2.new(1, -250, 0, 30), Font = Theme.Fonts.Title, TextSize = 24, Text = role.Name })
		local level = Theme.Text(detail, { Position = UDim2.fromOffset(84, 44), Size = UDim2.new(1, -250, 0, 24), TextSize = 16, TextColor3 = C.AccentDark, Text = "" })
		local hire, work = group(detail, "Hire"), group(detail, "Work")
		buildHire(hire, role, host)
		buildWork(work, role, host)
		host.OnRender(function()
			local entry = host.State().Staff[role.Id]
			hire.Visible, work.Visible = entry == nil, entry ~= nil
			level.Text = if entry then dots(entry.Level) .. "  เลเวล " .. entry.Level else "จ้างครั้งเดียว อยู่ตลอด"
		end)
	end
	select(StaffConfig.Roles[1].Id)
end

return StaffPage
