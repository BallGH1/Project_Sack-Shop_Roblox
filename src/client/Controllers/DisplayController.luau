-- DisplayController: หน้าต่างวางเสื้อ (ราวเหล็ก / ราวตากผ้า / ตู้โชว์ / กรอบรูป)
--   ช่องว่าง     → เลือกเสื้อจากคลัง → วางขาย (ตั้งราคา) หรือ วางโชว์ (ไม่ขาย) / ปุ่ม "กลับ" ไปเลือกตัวใหม่
--   ช่องมีเสื้อ  → แก้ราคา / สลับวางขาย-วางโชว์ / เก็บกลับคลัง
-- server เป็นคนเปิดหน้าต่าง (Remotes.OpenDisplayMenu) และตัดสินทุกคำสั่ง (Remotes.DisplayAction)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local CustomerConfig = require(Config:WaitForChild("CustomerConfig"))
local ShirtRules = require(Config:WaitForChild("ShirtRules"))
local ShirtCategories = require(Config:WaitForChild("ShirtCategories"))
local ShirtTemplates = require(Config:WaitForChild("ShirtTemplates"))

local UI = script.Parent.Parent:WaitForChild("UI")
local ShirtCard = require(UI:WaitForChild("ShirtCard"))
local Theme = require(UI:WaitForChild("Theme"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local DisplayController = {}

local gui: ScreenGui
local window
local currentSlot: string? = nil
local currentLabel = ""
local busy = false
local viewToken = 0

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function clearBody()
	for _, child in window.Body:GetChildren() do
		child:Destroy()
	end
end

local function parsePrice(text: string): number?
	local digits = (text:gsub("%D", ""))
	return tonumber(digits)
end

-- มูลค่าที่เดาได้ตอนนี้ (ช่วงแคบลงเมื่อลูกค้าบ่นเรื่องราคา)
local function estimate(shirt): number
	return ShirtRules.Estimate(shirt)
end

local function quickPrice(shirt, ratio: number): number
	return ShirtRules.QuickPrice(shirt, ratio)
end

local function suggestedPrice(shirt): number
	return quickPrice(shirt, CustomerConfig.PriceButtons[2].Ratio)
end

-- เดาว่าราคานี้จะขายยากง่ายแค่ไหน (เทียบกับที่ลูกค้าน่าจะคิด ใช้เกณฑ์เดียวกับคำบ่นของลูกค้า)
local function outlook(shirt, price: number): (string, Color3)
	local ratio = price / math.max(estimate(shirt) * (if shirt.IsGraded then 1 else 0.9), 1)
	if ratio <= 0.84 then
		return "ขายไว", Theme.Colors.Info
	elseif ratio <= 1.02 then
		return "ขายง่าย", Theme.Colors.Success
	elseif ratio <= 1.2 then
		return "พอมีลุ้น", Theme.Colors.Money
	elseif ratio <= 1.5 then
		return "ขายยาก", Color3.fromRGB(245, 150, 70)
	end
	return "แทบไม่มีใครซื้อ", Theme.Colors.Danger
end

-- ส่งคำสั่งไป server แล้วแจ้งผล คืน true ถ้าสำเร็จ
local function send(action: string, ...): boolean
	if busy then
		return false
	end
	busy = true
	local remote = Remotes:WaitForChild("DisplayAction") :: RemoteFunction
	local okCall, ok, message = pcall(remote.InvokeServer, remote, action, currentSlot, ...)
	busy = false
	if not okCall then
		NotificationController:Show("เชื่อมต่อ server ไม่สำเร็จ ลองใหม่", "error")
		return false
	end
	NotificationController:Show(tostring(message), if ok then "success" else "error")
	return ok == true
end

---------------------------------------------------------------------
-- Views
---------------------------------------------------------------------

local showPickView: () -> ()

-- ขั้นราคาของปุ่ม - / + (ราว 5% ปัดให้เป็นเลขสวย)
local function stepOf(price: number): number
	local raw = math.max(1, price * 0.05)
	for _, nice in { 1, 2, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000 } do
		if raw <= nice then
			return nice
		end
	end
	return 10000
end

local function sectionLabel(parent: Instance, order: number, text: string)
	return Theme.Text(parent, {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 22),
		Font = Theme.Fonts.Bold,
		TextSize = 15,
		TextColor3 = Theme.Colors.Muted,
		Text = text,
	})
end

-- หน้าเสื้อที่เลือก: ซ้ายการ์ดเสื้อ + หมวด / ขวาราคาประเมิน ช่องราคา ปุ่มราคาเร็ว / ล่างปุ่มยืนยัน
-- occupied = ช่องนี้มีเสื้ออยู่แล้ว (มาจากการกด E ที่เสื้อที่วางไว้)
local function showPriceView(shirt, price: number?, occupied: boolean, showOnly: boolean?)
	viewToken += 1
	clearBody()
	if occupied then
		window.TitleLabel.Text = if showOnly then "เสื้อที่วางโชว์" else "เสื้อที่วางขาย"
	else
		window.TitleLabel.Text = "ตั้งราคาแล้ววาง"
	end
	window.SubtitleLabel.Text = currentLabel

	-- ซ้าย: การ์ดเสื้อ + หมวด
	local left = Instance.new("Frame")
	left.Name = "Left"
	left.Size = UDim2.new(0, 196, 1, 0)
	left.BackgroundTransparency = 1
	left.Parent = window.Body
	local card = ShirtCard.Create(shirt)
	card.Size = UDim2.fromOffset(196, 268)
	card.Parent = left

	local template = ShirtTemplates.Get(shirt.TemplateId)
	local category = template and ShirtCategories.Get(template.Category)
	if category then
		local trending = ReplicatedStorage:GetAttribute("TrendCategory") == category.Id
		local chip = Theme.Text(left, {
			Position = UDim2.fromOffset(0, 278),
			Size = UDim2.new(1, 0, 0, 32),
			BackgroundTransparency = 0,
			BackgroundColor3 = if trending then Color3.fromRGB(250, 226, 170) else Theme.Colors.PanelLighter,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = 15,
			Text = ("%s หมวด%s"):format(category.Icon, category.Name),
		})
		Theme.Corner(chip, 10)
		if trending then
			Theme.Stroke(chip, Theme.Colors.Accent, 2)
			Theme.Text(left, {
				Position = UDim2.fromOffset(0, 314),
				Size = UDim2.new(1, 0, 0, 36),
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Center,
				TextSize = 13,
				TextColor3 = Theme.Colors.Money,
				Text = ("🔥 กำลังเป็นเทรนด์ ลูกค้าจ่ายเพิ่ม %d%%"):format(math.round(CustomerConfig.Trend.Pay * 100)),
			})
		end
	end

	-- ขวา
	local right = Instance.new("Frame")
	right.Name = "Right"
	right.Position = UDim2.fromOffset(216, 0)
	right.Size = UDim2.new(1, -216, 1, -64)
	right.BackgroundTransparency = 1
	right.Parent = window.Body
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 8)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = right

	-- ราคาประเมิน
	local heard = not shirt.IsGraded and shirt.Heard
	local graded = shirt.IsGraded and shirt.TrueValue
	local info = Instance.new("Frame")
	info.LayoutOrder = 1
	info.Size = UDim2.new(1, 0, 0, if heard then 92 else 70)
	info.BackgroundColor3 = Theme.Colors.PanelLight
	info.Parent = right
	Theme.Corner(info, 14)
	Theme.Stroke(info, Theme.Colors.Stroke, 1.5)
	Theme.Padding(info, 8, 14)
	Theme.Text(info, {
		Size = UDim2.new(1, 0, 0, 20),
		TextSize = 14,
		Font = Theme.Fonts.Bold,
		TextColor3 = Theme.Colors.Muted,
		Text = if graded then "ราคาจริง (ส่งเกรดแล้ว)" else "ลูกค้าน่าจะยอมจ่ายราว ๆ",
	})
	Theme.Text(info, {
		Position = UDim2.fromOffset(0, 22),
		Size = UDim2.new(1, 0, 0, 30),
		Font = Theme.Fonts.Title,
		TextSize = 26,
		TextColor3 = Theme.Colors.Money,
		Text = if graded
			then Theme.FormatMoney(shirt.TrueValue)
			else Theme.FormatMoney(shirt.PriceMin) .. "  –  " .. Theme.FormatMoney(shirt.PriceMax),
	})
	if heard then
		Theme.Text(info, {
			Position = UDim2.fromOffset(0, 54),
			Size = UDim2.new(1, 0, 0, 20),
			TextSize = 14,
			Font = Theme.Fonts.Body,
			TextColor3 = Theme.Colors.Muted,
			Text = ("ตั้ง %s ลูกค้าบอก \"%s\""):format(Theme.FormatMoney(shirt.HeardPrice), heard),
		})
	end

	sectionLabel(right, 2, "ราคาขาย")

	-- ช่องราคา: [-] [ราคา  ขายง่าย] [+]
	local priceRow = Instance.new("Frame")
	priceRow.LayoutOrder = 3
	priceRow.Size = UDim2.new(1, 0, 0, 56)
	priceRow.BackgroundTransparency = 1
	priceRow.Parent = right
	local minus = Theme.Button(priceRow, "–", "secondary", UDim2.fromOffset(56, 56))
	minus.Font = Theme.Fonts.Title
	minus.TextSize = 26
	local plus = Theme.Button(priceRow, "+", "secondary", UDim2.fromOffset(56, 56))
	plus.AnchorPoint = Vector2.new(1, 0)
	plus.Position = UDim2.fromScale(1, 0)
	plus.Font = Theme.Fonts.Title
	plus.TextSize = 26

	local box = Instance.new("TextBox")
	box.Position = UDim2.fromOffset(64, 0)
	box.Size = UDim2.new(1, -128, 1, -4)
	box.BackgroundColor3 = Color3.fromRGB(255, 252, 246)
	box.ClearTextOnFocus = false
	box.Font = Theme.Fonts.Title
	box.TextSize = 28
	box.TextColor3 = Theme.Colors.Text
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.PlaceholderText = "ราคา เช่น 120"
	box.PlaceholderColor3 = Theme.Colors.Muted
	box.Text = tostring(price or suggestedPrice(shirt))
	box.Parent = priceRow
	Theme.Corner(box, 12)
	Theme.Stroke(box, Theme.Colors.Edge, 2)
	local boxPad = Instance.new("UIPadding")
	boxPad.PaddingLeft = UDim.new(0, 40)
	boxPad.Parent = box
	Theme.Text(box, {
		Position = UDim2.fromOffset(-30, 0),
		Size = UDim2.new(0, 24, 1, 0),
		Font = Theme.Fonts.Title,
		TextSize = 24,
		TextColor3 = Theme.Colors.Money,
		Text = "฿",
	})

	local outlookChip = Theme.Text(box, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(0, 30),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 0,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 15,
		TextColor3 = Color3.new(1, 1, 1),
		Text = "",
	})
	Theme.Corner(outlookChip, 15)
	Theme.Padding(outlookChip, 0, 12)

	local function updateOutlook()
		local value = parsePrice(box.Text)
		if value and value > 0 then
			local text, color = outlook(shirt, value)
			outlookChip.Text = text
			outlookChip.BackgroundColor3 = color
			outlookChip.Visible = true
		else
			outlookChip.Visible = false
		end
	end
	box:GetPropertyChangedSignal("Text"):Connect(updateOutlook)
	updateOutlook()

	local function nudge(direction: number)
		local value = parsePrice(box.Text) or suggestedPrice(shirt)
		box.Text = tostring(math.max(1, value + direction * stepOf(value)))
	end
	minus.Activated:Connect(function()
		nudge(-1)
	end)
	plus.Activated:Connect(function()
		nudge(1)
	end)

	-- ราคาเร็ว: ถูก กลาง แพง (กดแล้วเติมให้ ยังแก้เองได้)
	local quick = Instance.new("Frame")
	quick.LayoutOrder = 4
	quick.Size = UDim2.new(1, 0, 0, 48)
	quick.BackgroundTransparency = 1
	quick.Parent = right
	local quickList = Instance.new("UIListLayout")
	quickList.FillDirection = Enum.FillDirection.Horizontal
	quickList.Padding = UDim.new(0, 8)
	quickList.Parent = quick
	for _, option in CustomerConfig.PriceButtons do
		local value = quickPrice(shirt, option.Ratio)
		local button = Theme.Button(quick, ("%s  %s"):format(option.Name, Theme.FormatMoney(value)), "secondary", UDim2.new(1 / 3, -6, 1, 0))
		button.TextSize = 16
		button.Activated:Connect(function()
			box.Text = tostring(value)
		end)
	end

	Theme.Text(right, {
		LayoutOrder = 5,
		Size = UDim2.new(1, 0, 0, 36),
		TextWrapped = true,
		TextSize = 14,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = if occupied and showOnly
			then "วางโชว์อยู่ ลูกค้าไม่หยิบ ใส่ราคาแล้วกดวางขายเพื่อเริ่มขาย"
			else "วางขาย = ลูกค้าซื้อได้  ·  วางโชว์ = แต่งร้านเฉย ๆ ไม่ขาย",
	})

	local function readPrice(): number?
		local value = parsePrice(box.Text)
		if not value or value < 1 then
			NotificationController:Show("ใส่ราคาเป็นตัวเลขก่อนนะ", "error")
			return nil
		end
		return value
	end

	-- แถวปุ่มล่างสุด (ชิดขวา ปุ่มหลักอยู่ขวาสุด)
	local row = Instance.new("Frame")
	row.Name = "Actions"
	row.AnchorPoint = Vector2.new(0, 1)
	row.Position = UDim2.new(0, 216, 1, 0)
	row.Size = UDim2.new(1, -216, 0, 52)
	row.BackgroundTransparency = 1
	row.Parent = window.Body
	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	rowLayout.Padding = UDim.new(0, 10)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = row

	local function action(text: string, variant: string, width: number, order: number, callback: () -> ())
		local button = Theme.Button(row, text, variant, UDim2.new(0, width, 1, 0))
		button.LayoutOrder = order
		button.Activated:Connect(callback)
		return button
	end

	if not occupied then
		action("< เลือกตัวอื่น", "secondary", 150, 1, function()
			showPickView()
		end)
		action("วางโชว์", "secondary", 140, 2, function()
			if send("Display", shirt.Id, parsePrice(box.Text), true) then
				window:Close()
			end
		end)
		action("วางขาย", "primary", 190, 3, function()
			local value = readPrice()
			if value and send("Display", shirt.Id, value, false) then
				window:Close()
			end
		end)
		return
	end

	action("เก็บกลับคลัง", "danger", 140, 1, function()
		if send("Unlist") then
			window:Close()
		end
	end)
	if showOnly then
		action("วางขายราคานี้", "primary", 220, 3, function()
			local value = readPrice()
			if value and send("SetPrice", value) then
				window:Close()
			end
		end)
	else
		action("เปลี่ยนเป็นโชว์", "secondary", 170, 2, function()
			if send("ShowOnly") then
				window:Close()
			end
		end)
		action("อัปเดตราคา", "primary", 170, 3, function()
			local value = readPrice()
			if value and send("SetPrice", value) then
				window:Close()
			end
		end)
	end
end

function showPickView()
	viewToken += 1
	local token = viewToken
	clearBody()
	window.TitleLabel.Text = "เลือกเสื้อมาวาง"
	window.SubtitleLabel.Text = currentLabel

	local loadingLabel = Theme.Text(window.Body, { Size = UDim2.new(1, 0, 0, 30), TextColor3 = Theme.Colors.Muted, Text = "กำลังโหลดคลัง..." })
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
	if token ~= viewToken or not window:IsOpen() then
		return -- ผู้เล่นเปลี่ยนหน้า/ปิดไปแล้วระหว่างโหลด
	end
	loadingLabel:Destroy()
	if not result then
		Theme.Text(window.Body, { Size = UDim2.new(1, 0, 0, 30), TextColor3 = Theme.Colors.Danger, Text = "โหลดคลังไม่สำเร็จ ลองปิดแล้วเปิดใหม่" })
		return
	end

	local shirts = {}
	for _, shirt in result.Shirts do
		if not shirt.OnDisplay then
			table.insert(shirts, shirt)
		end
	end
	ShirtCard.Sort(shirts)

	if #shirts == 0 then
		Theme.Text(window.Body, {
			Size = UDim2.new(1, 0, 0, 80),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Theme.Colors.Muted,
			TextSize = 18,
			Text = "📦\nไม่มีเสื้อในคลังที่วางขายได้ ไปเปิดกระสอบก่อนนะ",
		})
		return
	end

	local scroll = Theme.Scroll(window.Body)
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(ShirtCard.Size.X, ShirtCard.Size.Y)
	grid.CellPadding = UDim2.fromOffset(10, 10)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = scroll
	Theme.Padding(scroll, 4)

	for index, shirt in shirts do
		local card = ShirtCard.Create(shirt)
		card.LayoutOrder = index
		card.Parent = scroll
		Theme.AttachHover((function()
			local click = Instance.new("TextButton")
			click.Size = UDim2.fromScale(1, 1)
			click.BackgroundTransparency = 1
			click.Text = ""
			click.ZIndex = 5
			click.Parent = card
			click.Activated:Connect(function()
				showPriceView(shirt, suggestedPrice(shirt), false)
			end)
			return click
		end)())
	end
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

function DisplayController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "DisplayGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 12
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	window = Theme.Window(gui, {
		Name = "DisplayWindow",
		Title = "วางเสื้อ",
		Glyph = "Hanger",
		GlyphColor = Color3.fromRGB(226, 132, 58),
		DesignSize = Vector2.new(872, 486),
	})
	window.Closed:Connect(function()
		currentSlot = nil
		viewToken += 1
		clearBody()
	end)

	local openRemote = Remotes:WaitForChild("OpenDisplayMenu") :: RemoteEvent
	openRemote.OnClientEvent:Connect(function(slotKey, current, label)
		currentSlot = slotKey
		currentLabel = if type(label) == "string" then label else ""
		window:Open()
		if current then
			showPriceView(current.Shirt, current.Price, true, current.ShowOnly == true)
		else
			showPickView()
		end
	end)
end

return DisplayController
