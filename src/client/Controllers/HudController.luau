-- HudController: แถบด้านซ้ายจอ = ป้ายเงิน + ปุ่มกระเบื้อง (คลังเสื้อ / ตกแต่ง / อัลบั้ม / อัตราสุ่ม)
-- controller อื่นเพิ่มปุ่มผ่าน HudController:AddButton(...) ตอน Start (HudController ต้องโหลดก่อน)

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))
local UIIcons = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("UIIcons"))
local Glyph = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Glyph"))

-- ปุ่มแถบซ้าย → ไอคอนเส้น (UI/Glyph) แทนรูป
local GLYPHS = {
	Inventory = "Shirt",
	Decor = "Decor",
	Manage = "Shop",
	Delivery = "Box",
	Quest = "Trophy",
	Album = "Book",
	Saleng = "Trike",
	Sound = "Note",
	Admin = "Chart",
}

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
		TextStrokeColor3 = Theme.Colors.CreamTop,
		TextStrokeTransparency = 0.1,
		Text = (if delta > 0 then "+" else "-") .. Theme.FormatMoney(math.abs(delta)),
	})
	-- วางให้อยู่ระดับเดียวกับป้ายเงิน
	local pill = column:FindFirstChild("Money") :: Frame -- ตัวห่อป้ายเงิน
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
	-- ชิปครีมแบบโหมดแต่งร้าน: ขอบล่างหนา + เหรียญทอง
	local holder = Instance.new("Frame")
	holder.Name = "Money"
	holder.LayoutOrder = 0
	holder.Size = UDim2.fromOffset(TILE_SIZE * 2 + 10, 50)
	holder.BackgroundTransparency = 1
	holder.Parent = column
	local lip = Instance.new("Frame")
	lip.Name = "Lip"
	lip.Position = UDim2.fromOffset(0, 4)
	lip.Size = UDim2.new(1, 0, 1, -4)
	lip.BackgroundColor3 = Theme.Colors.Lip
	lip.Parent = holder
	Theme.Corner(lip, 16)
	Theme.Stroke(lip, Theme.Colors.Edge, 2)
	local pill = Instance.new("Frame")
	pill.Name = "Face"
	pill.Size = UDim2.new(1, 0, 1, -4)
	pill.BackgroundColor3 = Theme.Colors.Panel
	pill.Parent = holder
	Theme.Corner(pill, 16)
	Theme.Stroke(pill, Theme.Colors.Edge, 2)

	local coin = Instance.new("Frame")
	coin.Name = "Coin"
	coin.Size = UDim2.fromOffset(34, 34)
	coin.Position = UDim2.fromOffset(6, 6)
	coin.BackgroundColor3 = Color3.fromRGB(236, 168, 64)
	coin.Parent = pill
	Theme.Corner(coin, 17)
	Theme.Stroke(coin, Color3.fromRGB(184, 122, 34), 2)
	Theme.Text(coin, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.Fonts.Title,
		TextSize = 22,
		TextColor3 = Theme.Colors.Edge,
		Text = "฿",
	})

	moneyLabel = Theme.Text(pill, {
		Size = UDim2.new(1, -54, 1, 0),
		Position = UDim2.fromOffset(48, 0),
		Font = Theme.Fonts.Title,
		TextSize = 22,
		TextColor3 = Theme.Colors.Text,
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
-- จอเล็กแล้วย่อปุ่มด้านซ้ายลง (แบบ 2 คอลัมน์สูงสุดราว 670)
local columnScale: UIScale? = nil
local function scaleForColumn(v: Vector2): number
	return math.min(Theme.BaseScale(v), if isTouch() then 1 else math.max(v.Y / 690, 0.4))
end

local function layoutForInput()
	local touch = isTouch()
	if columnScale then
		columnScale.Scale = scaleForColumn(Theme.GetViewport())
	end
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
	-- กระเบื้องนูน 3 ชั้น (ขอบเข้ม > ขอบล่างสีเข้มของปุ่ม > หน้าปุ่ม) แบบปุ่มในโหมดแต่งร้าน
	local tile = Instance.new("TextButton")
	tile.Name = text
	tile.LayoutOrder = order
	tile.AutoButtonColor = false
	tile.Text = ""
	tile.BackgroundTransparency = 1
	tile.Size = UDim2.fromOffset(TILE_SIZE, TILE_SIZE + 6)
	tile.Parent = grid

	local shell = Instance.new("Frame")
	shell.Name = "Shell"
	shell.AnchorPoint = Vector2.new(0.5, 0.5)
	shell.Position = UDim2.fromScale(0.5, 0.5)
	shell.Size = UDim2.fromScale(1, 1)
	shell.BackgroundColor3 = Theme.Colors.Edge
	shell.Parent = tile
	Theme.Corner(shell, 20)
	local scale = Instance.new("UIScale")
	scale.Parent = shell
	local ring = Theme.Stroke(shell, Theme.Colors.CreamTop, 3)
	ring.Enabled = false

	local lip = Instance.new("Frame")
	lip.Name = "Lip"
	lip.Position = UDim2.fromOffset(3, 3)
	lip.Size = UDim2.new(1, -6, 1, -6)
	lip.BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), 0.32)
	lip.Parent = shell
	Theme.Corner(lip, 17)

	local LIP = 6
	local up, down = UDim2.fromOffset(3, 3), UDim2.fromOffset(3, 3 + LIP - 2)
	local face = Instance.new("Frame")
	face.Name = "Face"
	face.Position = up
	face.Size = UDim2.new(1, -6, 1, -6 - LIP)
	face.BackgroundColor3 = color
	face.Parent = shell
	Theme.Corner(face, 17)
	-- แสงบนหน้าปุ่มจาง ๆ
	local sheen = Instance.new("UIGradient")
	sheen.Rotation = 90
	sheen.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(228, 228, 228))
	sheen.Parent = face

	local glyphName = GLYPHS[iconKey]
	if glyphName and Glyph.Has(glyphName) then
		local glyph = Glyph.Draw(face, glyphName, 40, Color3.new(1, 1, 1))
		glyph.Position = UDim2.new(0.5, 0, 0, 30)
	else
		Theme.Icon(face, UIIcons[iconKey] or { Id = 0, Emoji = "?" }, UDim2.fromOffset(50, 50), UDim2.new(0.5, -25, 0, 4))
	end
	Theme.Text(face, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -5),
		Size = UDim2.new(1, -6, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.Fonts.Title,
		TextSize = 15,
		TextColor3 = Color3.new(1, 1, 1),
		Text = text,
	})
	if hotkey then
		local badge = Theme.Text(tile, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -6, 0, 6),
			Size = UDim2.fromOffset(24, 24),
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.Colors.CreamTop,
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = Theme.Fonts.Title,
			TextSize = 13,
			TextColor3 = Theme.Colors.Text,
			ZIndex = 3,
			Text = hotkey.Name,
		})
		Theme.Corner(badge, 12)
		Theme.Stroke(badge, Theme.Colors.Edge, 2)
		hotkeys[hotkey] = callback
		table.insert(hotkeyBadges, badge)
		badge.Visible = not isTouch()
	end

	local quick = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local bounce = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	local hovering = false
	tile.MouseEnter:Connect(function()
		hovering = true
		TweenService:Create(scale, quick, { Scale = 1.05 }):Play()
	end)
	tile.MouseLeave:Connect(function()
		hovering = false
		TweenService:Create(scale, quick, { Scale = 1 }):Play()
		TweenService:Create(face, bounce, { Position = up }):Play()
	end)
	tile.MouseButton1Down:Connect(function()
		TweenService:Create(face, quick, { Position = down }):Play()
		TweenService:Create(scale, quick, { Scale = 0.97 }):Play()
	end)
	tile.MouseButton1Up:Connect(function()
		TweenService:Create(face, bounce, { Position = up }):Play()
		TweenService:Create(scale, bounce, { Scale = if hovering then 1.05 else 1 }):Play()
	end)
	tile.Activated:Connect(callback)

	local function setActive(active: boolean)
		ring.Enabled = active
		face.BackgroundColor3 = if active then color:Lerp(Color3.new(1, 1, 1), 0.12) else color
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

local hiddenBy: { [string]: boolean } = {}

function HudController:SetVisible(visible: boolean, reason: string?)
	hiddenBy[reason or "decor"] = if visible then nil else true
	if column then
		column.Visible = next(hiddenBy) == nil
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
	columnScale = Theme.AutoScale(column, scaleForColumn)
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
