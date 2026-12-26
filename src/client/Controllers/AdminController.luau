-- AdminController: หน้าหลังบ้านของแอดมิน (ปุ่ม "หลังบ้าน" ขึ้นเฉพาะคนที่ server ติด attribute IsAdmin)
--   แท็บ ภาพรวม  = dashboard ทั้งเกม (วาดใน UI/AdminOverview + UI/Charts)
--   แท็บ ผู้เล่น   = คนในเซิร์ฟนี้ เลือกคนแล้ว เพิ่ม/ลด/ตั้งเงิน ให้กระสอบ แจกช่วงคนแห่ วาร์ปไปหา
-- ทุกคำสั่งไปที่ Remotes.AdminAction และ server ตรวจสิทธิ์เองอีกรอบ

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UI = script.Parent.Parent:WaitForChild("UI")
local Theme = require(UI:WaitForChild("Theme"))
local Kit = require(UI:WaitForChild("Kit"))
local AdminOverview = require(UI:WaitForChild("AdminOverview"))
local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local SackTypes = require(Config:WaitForChild("SackTypes"))
local HudController = require(script.Parent:WaitForChild("HudController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local AdminController = {}

local player = Players.LocalPlayer
local C = Theme.Colors

local window
local playersPage: Frame
local selectedUserId: number? = nil
local refreshPlayers: () -> () = function() end

local fmt = AdminOverview.Number
local clear = AdminOverview.Clear
local stageInfo = AdminOverview.Stage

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
		DesignSize = Vector2.new(1180, 720),
	})
	-- ปุ่มเลือกช่วงเวลา อยู่แถวเดียวกับแท็บ ใช้เฉพาะหน้าภาพรวม
	local rangeBar = Instance.new("Frame")
	rangeBar.Position = UDim2.fromOffset(410, 0)
	rangeBar.Size = UDim2.new(1, -410, 0, 40)
	rangeBar.BackgroundTransparency = 1
	rangeBar.Parent = window.Body
	local loadOverview: () -> () = function() end
	local selectTab, pages = Kit.Tabs(window.Body, {
		{ Id = "Overview", Name = "ภาพรวมทั้งเกม" },
		{ Id = "Players", Name = "ผู้เล่นในเซิร์ฟนี้" },
	}, function(id)
		rangeBar.Visible = id == "Overview"
		if id == "Overview" then
			task.spawn(loadOverview)
		else
			task.spawn(refreshPlayers)
		end
	end, 400)
	loadOverview = AdminOverview.Build(pages.Overview, rangeBar, window.Frame)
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
