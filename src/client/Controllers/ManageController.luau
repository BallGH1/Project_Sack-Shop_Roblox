-- ManageController: หน้าต่าง "จัดการร้าน" (ปุ่ม "จัดการ" แถบซ้าย หรือกด N)
--   แท็บพนักงาน (UI/StaffPage) โฆษณา รถ สรุปยอด (เดินไปที่ร้านขายรถก็เปิดแท็บรถได้) · ข้อมูลและการตัดสินใจอยู่ที่ server (Remotes.ManageAction)
-- และใบสรุปตอนกลับถึงร้าน (Remotes.AwaySummary) + ป้ายนับถอยหลังช่วงคนแห่ด้านบนจอ

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local CustomerConfig = require(Config:WaitForChild("CustomerConfig"))
local DeliveryConfig = require(Config:WaitForChild("DeliveryConfig"))
local StaffConfig = require(Config:WaitForChild("StaffConfig"))
local VehicleConfig = require(Config:WaitForChild("VehicleConfig"))
local UI = script.Parent.Parent:WaitForChild("UI")
local Kit = require(UI:WaitForChild("Kit"))
local StaffPage = require(UI:WaitForChild("StaffPage"))
local Theme = require(UI:WaitForChild("Theme"))
local HudController = require(script.Parent:WaitForChild("HudController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local player = Players.LocalPlayer
local CENTER = Enum.TextXAlignment.Center

local ManageController = {}

local window
local selectTab: (string) -> ()
local state: any = nil
local renderers: { () -> () } = {}
local busy = false

local function renderAll()
	if state then
		for _, render in renderers do
			render()
		end
	end
end

local function request(action: string, value: any?)
	if busy then
		return
	end
	busy = true
	local ok, message, fresh = Kit.Invoke("ManageAction", action, value)
	busy = false
	if message then
		NotificationController:Show(message, if ok then "success" else "error")
	end
	if fresh then
		state = fresh
		renderAll()
	end
end

---------------------------------------------------------------------
-- แท็บโฆษณา + เปิด/ปิดร้าน
---------------------------------------------------------------------

local function buildAds(page: Frame)
	local info = Theme.Text(page, {
		Size = UDim2.new(1, 0, 0, 44),
		TextSize = 16,
		TextWrapped = true,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = ("ลงได้ทีละอย่าง นาน %d นาที ช่วยให้คนเดินเข้าง่ายขึ้นนิดหน่อย แต่ไม่เพิ่มดาว อยากได้ดาวต้องแต่งร้าน"):format(StaffConfig.AdDuration // 60),
	})
	info.TextYAlignment = Enum.TextYAlignment.Top
	local buttons = {}
	for index, ad in StaffConfig.Ads do
		local card = Kit.Panel(page, UDim2.fromOffset(0, 52 + (index - 1) * 82), UDim2.new(1, 0, 0, 74))
		Kit.Badge(card, UDim2.fromOffset(12, 11), 52, ad.Icon, Theme.Colors.PanelLighter)
		Theme.Text(card, { Position = UDim2.fromOffset(78, 10), Size = UDim2.new(0.5, 0, 0, 26), Font = Theme.Fonts.Title, TextSize = 19, Text = ("%s  +%d แต้ม"):format(ad.Name, ad.Points) })
		Theme.Text(card, {
			Position = UDim2.fromOffset(78, 38),
			Size = UDim2.new(0.6, 0, 0, 24),
			TextSize = 15,
			Font = Theme.Fonts.Body,
			TextColor3 = Theme.Colors.Muted,
			Text = ad.Description,
		})
		local buy = Theme.Button(card, "", "success", UDim2.fromOffset(170, 46))
		buy.AnchorPoint = Vector2.new(1, 0.5)
		buy.Position = UDim2.new(1, -14, 0.5, 0)
		buy.Activated:Connect(function()
			request("BuyAd", ad.Id)
		end)
		buttons[ad.Id] = { Button = buy, Ad = ad }
	end
	local door = Kit.Panel(page, UDim2.fromOffset(0, 306), UDim2.new(1, 0, 0, 66))
	local doorText = Theme.Text(door, { Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, -220, 1, 0), TextSize = 18, Text = "" })
	local doorButton = Theme.Button(door, "", "secondary", UDim2.fromOffset(170, 44))
	doorButton.AnchorPoint = Vector2.new(1, 0.5)
	doorButton.Position = UDim2.new(1, -14, 0.5, 0)
	doorButton.Activated:Connect(function()
		request("Open", not state.Open)
	end)
	local rush = Theme.Text(page, {
		Position = UDim2.fromOffset(0, 384),
		Size = UDim2.new(1, 0, 0, 50),
		TextSize = 15,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = "",
	})
	table.insert(renderers, function()
		local money = player:GetAttribute("Money") or 0
		for id, item in buttons do
			local running = state.Ad
			if running then
				item.Button.Text = if running.Id == id then "เหลือ " .. Kit.Clock(running.Left) else "รอก่อน"
				Theme.SetButtonVariant(item.Button, if running.Id == id then "primary" else "secondary")
			else
				item.Button.Text = "ลง " .. Theme.FormatMoney(item.Ad.Price)
				Theme.SetButtonVariant(item.Button, if money >= item.Ad.Price then "success" else "secondary")
			end
		end
		doorText.Text = if state.Open then "ร้านเปิดอยู่" else "ร้านปิดอยู่ ไม่มีใครเข้ามาใหม่"
		doorButton.Text = if state.Open then "ปิดร้าน" else "เปิดร้าน"
		Theme.SetButtonVariant(doorButton, if state.Open then "danger" else "success")
		rush.Text = "ช่วงคนแห่ 5 นาทีได้ฟรี: ตอนร้านขึ้นดาวใหม่ ตอนทำภารกิจครบ และสุ่มมาเองระหว่างเล่น"
			.. (if state.RushStored > 0 then ("  (รออยู่ %d รอบ)"):format(state.RushStored) else "")
	end)
end

---------------------------------------------------------------------
-- แท็บรถ
---------------------------------------------------------------------

local garage: any = nil
local renderGarage: () -> () = function() end

local function vehicleRequest(action: string, id: string?)
	local ok, message, fresh = Kit.Invoke("VehicleAction", action, id)
	if message then
		NotificationController:Show(message, if ok then "success" else "error")
	end
	if fresh then
		garage = fresh
		renderGarage()
	end
end

local function buildVehicles(page: Frame)
	local rows = {}
	for index, vehicle in VehicleConfig.List do
		local card = Kit.Panel(page, UDim2.fromOffset(0, (index - 1) * 128), UDim2.new(1, 0, 0, 118))
		Kit.Badge(card, UDim2.fromOffset(16, 22), 74, vehicle.Icon, Theme.Colors.PanelLighter)
		Theme.Text(card, { Position = UDim2.fromOffset(108, 14), Size = UDim2.new(0.5, 0, 0, 28), Font = Theme.Fonts.Title, TextSize = 21, Text = vehicle.Name })
		Theme.Text(card, {
			Position = UDim2.fromOffset(108, 44),
			Size = UDim2.new(0.6, 0, 0, 24),
			TextSize = 17,
			TextColor3 = Theme.Colors.AccentDark,
			Text = ("ขนได้ %d ใบ  เร็วกว่าเดิน %.1f เท่า"):format(vehicle.Capacity, vehicle.MaxSpeed / 16),
		})
		Theme.Text(card, {
			Position = UDim2.fromOffset(108, 74),
			Size = UDim2.new(1, -310, 0, 24),
			TextSize = 15,
			Font = Theme.Fonts.Body,
			TextColor3 = Theme.Colors.Muted,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = vehicle.Description,
		})
		local button = Theme.Button(card, "", "success", UDim2.fromOffset(180, 50))
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -16, 0.5, 0)
		button.Activated:Connect(function()
			if garage then
				vehicleRequest(if garage.Owned[vehicle.Id] then "Use" else "Buy", vehicle.Id)
			end
		end)
		rows[vehicle.Id] = { Button = button, Vehicle = vehicle }
	end
	function renderGarage()
		if not garage then
			return
		end
		local money = player:GetAttribute("Money") or 0
		for id, row in rows do
			if garage.Using == id then
				row.Button.Text = "ใช้อยู่"
				Theme.SetButtonVariant(row.Button, "primary")
			elseif garage.Owned[id] then
				row.Button.Text = "ใช้คันนี้"
				Theme.SetButtonVariant(row.Button, "secondary")
			else
				row.Button.Text = "ซื้อ " .. Theme.FormatMoney(row.Vehicle.Price)
				Theme.SetButtonVariant(row.Button, if money >= row.Vehicle.Price then "success" else "secondary")
			end
		end
	end
	table.insert(renderers, renderGarage)
end

---------------------------------------------------------------------
-- สรุปยอด (ใช้ทั้งในแท็บและใบสรุปตอนกลับร้าน)
---------------------------------------------------------------------

local WORK_TEXT = {
	Cashier = "คิดเงิน %d คน",
	Stocker = "แขวนเสื้อ %d ตัว",
	Rider = "ส่งของ %d งาน",
	Cleaner = "ซักหรือเย็บ %d ตัว",
}

-- แปลงบัญชีเป็นบรรทัด { ไอคอน, ข้อความ, สี }
local function bookLines(book: { [string]: number }): { { any } }
	local lines = {}
	for _, role in StaffConfig.Roles do
		local count = book[role.Id]
		if count and count > 0 then
			table.insert(lines, { role.Icon, role.Name .. WORK_TEXT[role.Id]:format(count), Theme.Colors.Text })
		end
	end
	if (book.Markdowns or 0) > 0 then
		table.insert(lines, { "🏷️", ("ลดราคาตัวที่ลูกค้าบ่นว่าแพง %d ครั้ง"):format(book.Markdowns), Theme.Colors.Text })
	end
	local lost = {}
	for id, reason in CustomerConfig.Reasons do
		local count = book["Lost_" .. id]
		if count and count > 0 then
			table.insert(lost, { Count = count, Text = reason.Text })
		end
	end
	table.sort(lost, function(a, b)
		return a.Count > b.Count
	end)
	for i = 1, math.min(#lost, 4) do
		table.insert(lines, { "🚶", ("ลูกค้าหาย %d คน: %s"):format(lost[i].Count, lost[i].Text), Theme.Colors.Danger })
	end
	return lines
end

local function fillLines(holder: Instance, lines: { { any } })
	for _, child in holder:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	for index, line in lines do
		Theme.Text(holder, {
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 0, 28),
			TextSize = 17,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextColor3 = Theme.Ink(line[3]),
			Text = line[1] .. "  " .. line[2],
		})
	end
end

local function lineHolder(parent: Instance, position: UDim2, size: UDim2): Frame
	local holder = Instance.new("Frame")
	holder.Position = position
	holder.Size = size
	holder.BackgroundTransparency = 1
	holder.Parent = parent
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 2)
	list.Parent = holder
	return holder
end

local function buildSummary(page: Frame)
	local values = {}
	local boxes = {
		{ "Sold", "ขายแล้ว (ตัว)" },
		{ "Money", "เข้ากระเป๋า" },
		{ "Cut", "แบ่งพนักงาน" },
		{ "Tips", "ทิป" },
	}
	for index, box in boxes do
		local card = Kit.Panel(page, UDim2.new((index - 1) / 4, 0, 0, 28), UDim2.new(1 / 4, -8, 0, 84))
		values[box[1]] = Theme.Text(card, { Position = UDim2.fromOffset(0, 12), Size = UDim2.new(1, 0, 0, 34), TextXAlignment = CENTER, Font = Theme.Fonts.Title, TextSize = 24, Text = "0" })
		Theme.Text(card, { Position = UDim2.fromOffset(0, 50), Size = UDim2.new(1, 0, 0, 22), TextXAlignment = CENTER, TextSize = 15, TextColor3 = Theme.Colors.Muted, Text = box[2] })
	end
	Theme.Text(page, { Size = UDim2.new(1, 0, 0, 22), TextSize = 16, TextColor3 = Theme.Colors.AccentDark, Text = "ตั้งแต่เข้าเกมรอบนี้" })
	local panel = Kit.Panel(page, UDim2.fromOffset(0, 124), UDim2.new(1, 0, 0, 254))
	local holder = lineHolder(panel, UDim2.fromOffset(16, 12), UDim2.new(1, -32, 1, -24))
	local total = Theme.Text(page, { Position = UDim2.fromOffset(0, 388), Size = UDim2.new(1, 0, 0, 26), TextSize = 16, TextColor3 = Theme.Colors.Muted, Text = "" })
	table.insert(renderers, function()
		for key, label in values do
			local value = state.Book[key] or 0
			label.Text = if key == "Sold" then tostring(value) else Theme.FormatMoney(value)
		end
		local lines = bookLines(state.Book)
		if #lines == 0 then
			lines = { { "🛍️", "ยังไม่มีอะไรเกิดขึ้น แขวนเสื้อขึ้นราวแล้วรอลูกค้าได้เลย", Theme.Colors.Muted } }
		end
		fillLines(holder, lines)
		total.Text = ("ตั้งแต่เปิดร้านมา ขายไป %d ตัว เปิดกระสอบ %d ใบ ทำเงินรวม %s"):format(state.Stats.ShirtsSold, state.Stats.SacksOpened, Theme.FormatMoney(state.Stats.TotalEarned))
	end)
end

-- ใบสรุปตอนกลับถึงร้าน: ขึ้นด้านขวาของจอ หายเองใน 12 วินาที
local awayToken = 0
local function showAway(gui: ScreenGui, book: { [string]: number }, seconds: number)
	awayToken += 1
	local mine = awayToken
	local old = gui:FindFirstChild("AwayCard")
	if old then
		old:Destroy()
	end
	local lines = bookLines(book)
	local card = Instance.new("TextButton")
	card.Name = "AwayCard"
	card.Text = ""
	card.AutoButtonColor = false
	card.AnchorPoint = Vector2.new(1, 0.5)
	card.Position = UDim2.new(1, 420, 0.42, 0)
	card.Size = UDim2.fromOffset(400, 92 + #lines * 30)
	card.BackgroundColor3 = Theme.Colors.Panel
	card.Parent = gui
	Theme.Corner(card, 16)
	Theme.Stroke(card, Theme.Colors.AccentDark, 2)
	Theme.AutoScale(card, function(v)
		return math.max(Theme.BaseScale(v), 0.6)
	end)
	Theme.Text(card, {
		Position = UDim2.fromOffset(18, 10),
		Size = UDim2.new(1, -36, 0, 24),
		TextSize = 16,
		TextColor3 = Theme.Colors.AccentDark,
		Text = ("ตอนคุณไม่อยู่ %s นาที"):format(Kit.Clock(seconds)),
	})
	Theme.Text(card, {
		Position = UDim2.fromOffset(18, 34),
		Size = UDim2.new(1, -36, 0, 34),
		Font = Theme.Fonts.Title,
		TextSize = 24,
		TextColor3 = Theme.Colors.Money,
		Text = ("ขายได้ %d ตัว  %s"):format(book.Sold or 0, "+" .. Theme.FormatMoney(book.Money or 0)),
	})
	fillLines(lineHolder(card, UDim2.fromOffset(18, 76), UDim2.new(1, -36, 1, -84)), lines)
	TweenService:Create(card, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.new(1, -16, 0.42, 0) }):Play()
	local function hide()
		if card.Parent then
			local tween = TweenService:Create(card, TweenInfo.new(0.25), { Position = UDim2.new(1, 420, 0.42, 0) })
			tween:Play()
			tween.Completed:Wait()
			card:Destroy()
		end
	end
	card.Activated:Connect(hide)
	task.delay(12, function()
		if mine == awayToken then
			hide()
		end
	end)
end

---------------------------------------------------------------------
-- ป้ายช่วงคนแห่ (กลางจอด้านบน)
---------------------------------------------------------------------

local function createRushBanner(gui: ScreenGui)
	local banner = Kit.Panel(gui, UDim2.new(0.5, 0, 0, 72), UDim2.fromOffset(330, 40), Color3.fromRGB(206, 72, 58), 20) -- ใต้แถบเป้าหมาย (GuideController)
	banner.Name = "RushBanner"
	banner.AnchorPoint = Vector2.new(0.5, 0)
	banner.Visible = false
	Theme.Stroke(banner, Theme.Colors.Edge, 2)
	Theme.AutoScale(banner, function(v)
		return math.max(Theme.BaseScale(v), 0.62)
	end)
	local label = Theme.Text(banner, { Size = UDim2.fromScale(1, 1), TextXAlignment = CENTER, Font = Theme.Fonts.Title, TextSize = 20, TextColor3 = Color3.new(1, 1, 1), Text = "" })
	task.spawn(function()
		while true do
			local startsAt, endsAt = player:GetAttribute("RushStartsAt"), player:GetAttribute("RushEndsAt")
			local now = workspace:GetServerTimeNow()
			banner.Visible = endsAt ~= nil and now < endsAt and not player:GetAttribute("InMenu")
			if endsAt and startsAt then
				if now < startsAt then
					banner.BackgroundColor3 = Theme.Colors.AccentDark
					label.Text = "คนจะแห่เข้าร้านใน " .. Kit.Clock(startsAt - now)
				else
					banner.BackgroundColor3 = Color3.fromRGB(206, 72, 58)
					label.Text = "ช่วงคนแห่ เหลือ " .. Kit.Clock(endsAt - now)
				end
			end
			task.wait(0.25)
		end
	end)
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

-- เปิดหน้าต่างที่แท็บนี้ (ระบบอื่นเรียกได้ เช่น ปุ่มเรียกรถ)
function ManageController:Open(tab: string?)
	window:Open()
	if tab then
		selectTab(tab)
	end
end

function ManageController:Start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "ManageGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 12
	gui.Parent = player:WaitForChild("PlayerGui")
	window = Theme.Window(gui, {
		Name = "ManageWindow",
		Title = "จัดการร้าน",
		Subtitle = "จ้างคนมาช่วย แล้วออกไปหาของได้สบายใจ",
		Glyph = "Shop",
		GlyphColor = Color3.fromRGB(192, 94, 72),
		MaxSize = Vector2.new(900, 652),
	})
	local pages
	selectTab, pages = Kit.Tabs(window.Body, {
		{ Id = "Staff", Name = "พนักงาน" },
		{ Id = "Ads", Name = "โฆษณา" },
		{ Id = "Vehicles", Name = "รถ" },
		{ Id = "Summary", Name = "สรุปยอด" },
	}, function(id)
		if id == "Vehicles" then
			task.spawn(vehicleRequest, "Get")
		end
	end)
	StaffPage.Build(pages.Staff, {
		State = function()
			return state
		end,
		Request = request,
		OnRender = function(render)
			table.insert(renderers, render)
		end,
	})
	buildAds(pages.Ads)
	buildVehicles(pages.Vehicles)
	buildSummary(pages.Summary)
	selectTab("Staff")
	local bannerGui = Instance.new("ScreenGui") -- อยู่ใต้หน้าต่าง ไม่บังหัวหน้าต่าง
	bannerGui.Name = "RushGui"
	bannerGui.ResetOnSpawn = false
	bannerGui.DisplayOrder = 2
	bannerGui.Parent = player.PlayerGui
	createRushBanner(bannerGui)

	local _, setActive = HudController:AddButton(3, "Manage", "จัดการร้าน", Enum.KeyCode.N, Color3.fromRGB(192, 94, 72), function()
		window:Toggle()
	end)
	local token = 0
	window.Opened:Connect(function()
		setActive(true)
		token += 1
		local mine = token
		while window:IsOpen() and mine == token do
			local _, _, fresh = Kit.Invoke("ManageAction", "Get")
			if fresh then
				state = fresh
				renderAll()
			end
			task.wait(1)
		end
	end)
	window.Closed:Connect(function()
		setActive(false)
	end)

	-- ร้านขายรถในเมือง: กด E เปิดแท็บรถ
	local dealer = Instance.new("Part")
	dealer.Name = "CarDealerPoint"
	dealer.Anchored = true
	dealer.CanCollide, dealer.CanQuery, dealer.CanTouch = false, false, false
	dealer.Transparency = 1
	dealer.Size = Vector3.one
	dealer.Position = DeliveryConfig.CarDealer
	dealer.Parent = workspace
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "ดูรถ"
	prompt.ObjectText = "ร้านขายรถ"
	prompt.MaxActivationDistance = 16
	prompt.RequiresLineOfSight = false
	prompt.Parent = dealer
	prompt.Triggered:Connect(function()
		ManageController:Open("Vehicles")
	end)

	local away = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("AwaySummary") :: RemoteEvent
	away.OnClientEvent:Connect(function(book, seconds)
		showAway(gui, book, seconds)
	end)
end

return ManageController
