-- HudController: แถบด้านซ้ายจอ = ป้ายเงิน + ปุ่มกระเบื้อง (คลังเสื้อ / ตกแต่ง / อัลบั้ม / อัตราสุ่ม)
-- controller อื่นเพิ่มปุ่มผ่าน HudController:AddButton(...) ตอน Start (HudController ต้องโหลดก่อน)

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))
local UIIcons = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("UIIcons"))

local HudController = {}

local player = Players.LocalPlayer
local gui: ScreenGui
local column: Frame
local grid: Frame
local tileLayout: UIGridLayout
local TILE_SIZE = 92
local moneyLabel: TextLabel
local displayedMoney = 0
local hotkeys: { [Enum.KeyCode]: () -> () } = {}

---------------------------------------------------------------------
-- เงิน
---------------------------------------------------------------------

-- ตัวเลขบนป้ายเงิน: เหรียญข้างหน้ามี ฿ อยู่แล้ว ไม่ต้องใส่ซ้ำ
local function pillMoney(amount: number): string
	return (Theme.FormatMoney(amount):gsub("฿", ""))
end

local function popDelta(delta: number)
	local label = Theme.Text(gui, {
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.fromOffset(160, 26),
		Position = UDim2.new(0, 196, 0, 0),
		Font = Theme.Fonts.Title,
		TextSize = 22,
		TextColor3 = if delta > 0 then Theme.Colors.Success else Theme.Colors.Danger,
		TextStrokeTransparency = 0.4,
		Text = (if delta > 0 then "+" else "-") .. Theme.FormatMoney(math.abs(delta)),
	})
	-- วางให้อยู่ระดับเดียวกับป้ายเงิน
	local pill = column:FindFirstChild("Money") :: Frame
	label.Position = UDim2.fromOffset(pill.AbsolutePosition.X + pill.AbsoluteSize.X + 10, pill.AbsolutePosition.Y + pill.AbsoluteSize.Y / 2)
	local tween = TweenService:Create(label, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = label.Position - UDim2.fromOffset(0, 34),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	tween:Play()
	tween.Completed:Connect(function()
		label:Destroy()
	end)
end

local function animateMoney(target: number)
	local start = displayedMoney
	local delta = target - start
	if delta == 0 then
		moneyLabel.Text = pillMoney(target)
		return
	end
	popDelta(delta)
	displayedMoney = target
	local counter = Instance.new("NumberValue")
	counter.Value = start
	counter.Changed:Connect(function(value)
		moneyLabel.Text = pillMoney(value)
	end)
	local tween = TweenService:Create(counter, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target })
	tween:Play()
	tween.Completed:Connect(function()
		moneyLabel.Text = pillMoney(target)
		counter:Destroy()
	end)
end

local function createMoneyPill()
	local pill = Instance.new("Frame")
	pill.Name = "Money"
	pill.LayoutOrder = 0
	pill.Size = UDim2.fromOffset(TILE_SIZE * 2 + 10, 46)
	pill.BackgroundColor3 = Theme.Colors.Panel
	pill.Parent = column
	Theme.Corner(pill, 23)
	Theme.Stroke(pill, Theme.Colors.AccentDark, 2)
	Theme.Gradient(pill, Color3.fromRGB(255, 255, 255), Color3.fromRGB(200, 195, 190))

	local coin = Theme.Text(pill, {
		Size = UDim2.fromOffset(34, 34),
		Position = UDim2.fromOffset(6, 6),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.Colors.Money,
		TextColor3 = Color3.fromRGB(110, 70, 10),
		Font = Theme.Fonts.Title,
		TextSize = 27,
		Text = "฿",
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	Theme.Corner(coin, 17)
	Theme.Stroke(coin, Color3.fromRGB(200, 140, 30), 2)

	moneyLabel = Theme.Text(pill, {
		Size = UDim2.new(1, -52, 1, 0),
		Position = UDim2.fromOffset(46, 0),
		Font = Theme.Fonts.Title,
		TextSize = 22,
		TextColor3 = Theme.Colors.Money,
		Text = "฿0",
	})

	local function sync()
		local money = player:GetAttribute("Money")
		if typeof(money) == "number" then
			animateMoney(money)
		end
	end
	displayedMoney = player:GetAttribute("Money") or 0
	moneyLabel.Text = pillMoney(displayedMoney)
	player:GetAttributeChangedSignal("Money"):Connect(sync)
end

---------------------------------------------------------------------
-- ปุ่มเมนู
---------------------------------------------------------------------

local hotkeyBadges: { TextLabel } = {}

local function isTouch(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Touch
end

-- จอสัมผัส: เลื่อนแถบขึ้นชิดบน ไม่ให้ทับปุ่มเดินมุมซ้ายล่าง และซ่อนป้ายปุ่มลัด
local function layoutForInput()
	local touch = isTouch()
	column.AnchorPoint = Vector2.new(0, if touch then 0 else 0.5)
	column.Position = if touch then UDim2.new(0, 14, 0, 4) else UDim2.new(0, 14, 0.5, 0)
	-- จอสัมผัสเตี้ย: เรียงปุ่ม 3 คอลัมน์ แถบจะได้ไม่ยาวลงไปทับปุ่มเดิน
	if grid then
		local columns = if touch then 3 else 2
		grid.Size = UDim2.fromOffset(TILE_SIZE * columns + 10 * (columns - 1), 0)
	end
	for _, badge in hotkeyBadges do
		badge.Visible = not touch
	end
end

-- เพิ่มปุ่มกระเบื้องด้านซ้าย (รูปด้านบน + ชื่อด้านล่าง) คืนปุ่มกับฟังก์ชันตั้งสถานะ "กำลังเปิดอยู่"
--   iconKey = คีย์ใน Config/UIIcons, color = สีกระเบื้อง
function HudController:AddButton(order: number, iconKey: string, text: string, hotkey: Enum.KeyCode?, color: Color3, callback: () -> ()): (TextButton, (boolean) -> ())
	local tile = Instance.new("TextButton")
	tile.Name = text
	tile.LayoutOrder = order
	tile.AutoButtonColor = false
	tile.Text = ""
	tile.Size = UDim2.fromOffset(TILE_SIZE, TILE_SIZE + 6)
	tile.BackgroundColor3 = color
	tile.Parent = grid
	Theme.Corner(tile, 18)
	local stroke = Theme.Stroke(tile, Color3.fromRGB(42, 29, 20), 3)
	-- เงาด้านล่างให้ดูนูน (gradient ไม่กระทบรูป/ตัวหนังสือที่เป็นลูก)
	local shade = Instance.new("UIGradient")
	shade.Rotation = 90
	shade.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.8, Color3.fromRGB(235, 235, 235)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(150, 150, 150)),
	})
	shade.Parent = tile
	Theme.AttachHover(tile)

	Theme.Icon(tile, UIIcons[iconKey] or { Id = 0, Emoji = "?" }, UDim2.fromOffset(62, 62), UDim2.new(0.5, -31, 0, 6))
	Theme.Text(tile, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -6),
		Size = UDim2.new(1, -6, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.Fonts.Title,
		TextSize = 16,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeColor3 = Color3.fromRGB(42, 29, 20),
		TextStrokeTransparency = 0.1,
		Text = text,
	})
	if hotkey then
		local badge = Theme.Text(tile, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -4, 0, 4),
			Size = UDim2.fromOffset(26, 26),
			BackgroundTransparency = 0,
			BackgroundColor3 = Color3.new(1, 1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = Theme.Fonts.Title,
			TextSize = 14,
			TextColor3 = color,
			Text = hotkey.Name,
		})
		Theme.Corner(badge, 13)
		Theme.Stroke(badge, Color3.fromRGB(42, 29, 20), 2)
		hotkeys[hotkey] = callback
		table.insert(hotkeyBadges, badge)
		badge.Visible = not isTouch()
	end

	tile.Activated:Connect(callback)

	local function setActive(active: boolean)
		stroke.Color = if active then Color3.new(1, 1, 1) else Color3.fromRGB(42, 29, 20)
		stroke.Thickness = if active then 4 else 3
	end
	return tile, setActive
end

-- เพิ่มป้ายกว้างเต็มแถบระหว่างป้ายเงินกับกระเบื้องปุ่ม (เช่น ดาวร้าน) ผู้เรียกใส่เนื้อหาเอง
function HudController:AddWide(order: number, height: number): TextButton
	local button = Instance.new("TextButton")
	button.LayoutOrder = order
	button.Size = UDim2.fromOffset(TILE_SIZE * 2 + 10, height)
	button.AutoButtonColor = false
	button.Text = ""
	button.Parent = column
	return button
end

-- ซ่อน/แสดงแถบด้านซ้ายทั้งแถบ (เช่น โหมดแต่งร้านใช้จอเต็ม) ปุ่มลัดยังใช้ได้
function HudController:IsVisible(): boolean
	return column ~= nil and column.Visible
end

function HudController:SetVisible(visible: boolean)
	if column then
		column.Visible = visible
	end
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

function HudController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "HudGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 5
	gui.Parent = player:WaitForChild("PlayerGui")

	column = Instance.new("Frame")
	column.Name = "LeftColumn"
	column.AnchorPoint = Vector2.new(0, 0.5)
	column.Position = UDim2.new(0, 14, 0.5, 0)
	column.Size = UDim2.fromOffset(TILE_SIZE * 2 + 10, 300)
	column.AutomaticSize = Enum.AutomaticSize.Y
	column.BackgroundTransparency = 1
	column.Parent = gui
	Theme.AutoScale(column) -- จอเล็กแล้วย่อปุ่มด้านซ้ายลง
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 10)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = column

	layoutForInput()
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(layoutForInput)

	createMoneyPill()

	-- กระเบื้องปุ่ม 2 คอลัมน์ใต้ป้ายเงิน
	grid = Instance.new("Frame")
	grid.Name = "Tiles"
	grid.LayoutOrder = 10
	grid.Size = UDim2.fromOffset(TILE_SIZE * 2 + 10, 0)
	grid.AutomaticSize = Enum.AutomaticSize.Y
	grid.BackgroundTransparency = 1
	grid.Parent = column
	tileLayout = Instance.new("UIGridLayout")
	tileLayout.CellSize = UDim2.fromOffset(TILE_SIZE, TILE_SIZE + 6)
	tileLayout.CellPadding = UDim2.fromOffset(10, 10)
	tileLayout.SortOrder = Enum.SortOrder.LayoutOrder
	tileLayout.Parent = grid
	layoutForInput()

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or player:GetAttribute("InMenu") then
			return -- อยู่หน้าเมนู (MenuController) ปุ่มลัดยังไม่ทำงาน
		end
		local callback = hotkeys[input.KeyCode]
		if callback then
			callback()
		end
	end)
end

return HudController
