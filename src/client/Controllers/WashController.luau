-- WashController: แอนิเมชันเครื่องซักผ้า + หน้าต่างเลือกเสื้อที่จะซัก (ฝั่ง client)
--
-- เครื่องทุกเครื่องมี Tag "Washer" (server ใส่ให้) และ Attribute WashState / WashStart / WashEnd
--   Idle    : ถังนิ่ง ไฟเทา
--   Running : 70% แรก = ซัก (ถังหมุนช้า สลับทิศ มีฟอง)  30% หลัง = ปั่นหมาด (หมุนเร็ว ถังสั่น)  ไฟส้มกะพริบ
--   Done    : ถังค่อย ๆ หยุด ไฟเขียว ป้าย "ซักเสร็จ!"
-- การหมุนทำบน client ล้วน (ลื่น ไม่กินเน็ต) เซิร์ฟเวอร์ส่งแค่เวลาเริ่ม/จบ
--
-- หน้าต่างซัก: server เปิดให้ผ่าน Remotes.OpenWashMenu แล้ว client ส่ง Remotes.WashAction("Start", ref, ids)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local UI = script.Parent.Parent:WaitForChild("UI")
local Theme = require(UI:WaitForChild("Theme"))
local ShirtCard = require(UI:WaitForChild("ShirtCard"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local WashController = {}

local TAG = "Washer"
local ANIMATE_DISTANCE = 140
local WASH_PHASE = 0.7 -- สัดส่วนเวลาที่เป็นช่วงซัก (ที่เหลือ = ปั่นหมาด)

type Machine = {
	Model: Model,
	Drum: Instance?,
	Offset: CFrame?,
	Window: BasePart?,
	Light: BasePart?,
	LightColor: Color3?,
	Display: TextLabel?,
	Angle: number,
	Speed: number,
	Bubbles: ParticleEmitter?,
	Billboard: BillboardGui,
	Label: TextLabel,
	Bar: Frame,
	BarFill: Frame,
	NextResolve: number,
}

local machines: { [Model]: Machine } = {}
local gui: ScreenGui

---------------------------------------------------------------------
-- เครื่องแต่ละเครื่อง
---------------------------------------------------------------------

local function pivotOf(instance: Instance): CFrame
	if instance:IsA("Model") then
		return instance:GetPivot()
	end
	return (instance :: BasePart).CFrame
end

local function setPivot(instance: Instance, cframe: CFrame)
	if instance:IsA("Model") then
		instance:PivotTo(cframe)
	else
		(instance :: BasePart).CFrame = cframe
	end
end

local function formatTime(seconds: number): string
	seconds = math.max(0, math.ceil(seconds))
	return ("%d:%02d"):format(seconds // 60, seconds % 60)
end

local function makeBubbles(window: BasePart): ParticleEmitter
	local bubbles = Instance.new("ParticleEmitter")
	bubbles.Name = "WashBubbles"
	bubbles.Enabled = false
	bubbles.Rate = 18
	bubbles.Lifetime = NumberRange.new(0.6, 1.2)
	bubbles.Speed = NumberRange.new(0.4, 1.2)
	bubbles.SpreadAngle = Vector2.new(60, 60)
	bubbles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0.35) })
	bubbles.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	bubbles.Color = ColorSequence.new(Color3.fromRGB(235, 248, 255))
	bubbles.LightEmission = 0.3
	bubbles.Parent = window
	return bubbles
end

-- ชิ้นส่วนในเครื่องอาจยังโหลดมาไม่ครบตอนเห็นเครื่องครั้งแรก → หาซ้ำจนเจอ
local function resolveParts(machine: Machine)
	local model = machine.Model
	if not machine.Drum then
		local drum = model:FindFirstChild("Drum", true)
		if drum and model.PrimaryPart then
			machine.Drum = drum
			machine.Offset = model:GetPivot():ToObjectSpace(pivotOf(drum))
		end
	end
	if machine.Drum and not machine.Window then
		local window = machine.Drum:FindFirstChild("Window", true)
		if window and window:IsA("BasePart") then
			machine.Window = window
			machine.Bubbles = makeBubbles(window)
		end
	end
	if not machine.Light then
		local light = model:FindFirstChild("Light", true)
		if light and light:IsA("BasePart") then
			machine.Light = light
			machine.LightColor = light.Color
		end
	end
	if not machine.Display then
		local text = model:FindFirstChild("DisplayText", true)
		if text and text:IsA("TextLabel") then
			machine.Display = text
		end
	end
	if not machine.Billboard.Adornee then
		local anchor = model.PrimaryPart or model:FindFirstChild("Hitbox")
		if anchor then
			machine.Billboard.Adornee = anchor
			local _, size = model:GetBoundingBox()
			machine.Billboard.StudsOffsetWorldSpace = Vector3.new(0, size.Y / 2 + 1.6, 0)
		end
	end
end

local function isResolved(machine: Machine): boolean
	return machine.Drum ~= nil and machine.Window ~= nil and machine.Light ~= nil and machine.Billboard.Adornee ~= nil
end

local function register(model: Instance)
	if not model:IsA("Model") or machines[model] then
		return
	end
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "WashStatus"
	billboard.Size = UDim2.fromOffset(150, 46)
	billboard.MaxDistance = 45
	billboard.AlwaysOnTop = true
	billboard.LightInfluence = 0
	billboard.Enabled = false
	billboard.Parent = gui

	local label = Theme.Text(billboard, {
		Size = UDim2.new(1, 0, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.Fonts.Title,
		TextSize = 18,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.2,
		Text = "",
	})
	local bar = Instance.new("Frame")
	bar.Position = UDim2.new(0.1, 0, 0, 28)
	bar.Size = UDim2.new(0.8, 0, 0, 10)
	bar.BackgroundColor3 = Color3.fromRGB(40, 40, 45)
	bar.Parent = billboard
	Theme.Corner(bar, 5)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Color3.fromRGB(90, 190, 240)
	fill.Parent = bar
	Theme.Corner(fill, 5)

	local machine: Machine = {
		Model = model,
		Angle = 0,
		Speed = 0,
		Billboard = billboard,
		Label = label,
		Bar = bar,
		BarFill = fill,
		NextResolve = 0,
	}
	machines[model] = machine
	resolveParts(machine)
end

local function unregister(model: Instance)
	local machine = machines[model :: Model]
	if machine then
		machine.Billboard:Destroy()
		if machine.Bubbles then
			machine.Bubbles:Destroy()
		end
		machines[model :: Model] = nil
	end
end

local function updateMachine(machine: Machine, dt: number, now: number, cameraPos: Vector3)
	local model = machine.Model
	if not isResolved(machine) and os.clock() >= machine.NextResolve then
		machine.NextResolve = os.clock() + 0.5
		resolveParts(machine)
	end
	local state = model:GetAttribute("WashState")
	local startTime = model:GetAttribute("WashStart")
	local endTime = model:GetAttribute("WashEnd")
	local running = state == "Running" and type(startTime) == "number" and type(endTime) == "number"
	local progress = if running then math.clamp((now - startTime) / math.max(endTime - startTime, 1), 0, 1) else 0
	local spinning = running and progress >= WASH_PHASE

	-- ความเร็วถัง (rad/s): ซัก = ช้าสลับทิศทุก 3 วิ / ปั่น = เร็ว / เสร็จ = ค่อย ๆ หยุด
	local target = 0
	if running then
		target = if spinning then 22 else (if math.floor(now / 3) % 2 == 0 then 3.5 else -3.5)
	end
	machine.Speed += (target - machine.Speed) * math.min(1, dt * (if spinning then 1.5 else 3))
	machine.Angle = (machine.Angle + machine.Speed * dt) % (math.pi * 2)

	local near = (model:GetPivot().Position - cameraPos).Magnitude < ANIMATE_DISTANCE
	if near and machine.Drum and machine.Offset and (math.abs(machine.Speed) > 0.01 or machine.Angle ~= 0) then
		local shake = CFrame.new()
		if spinning then
			shake = CFrame.new((math.random() - 0.5) * 0.06, (math.random() - 0.5) * 0.06, 0)
		end
		setPivot(machine.Drum, model:GetPivot() * machine.Offset * shake * CFrame.Angles(0, 0, machine.Angle))
	end
	if machine.Bubbles then
		machine.Bubbles.Enabled = running and not spinning and near
	end
	if machine.Light then
		if running then
			local blink = (math.sin(now * 6) + 1) / 2
			machine.Light.Color = Color3.fromRGB(255, 150, 40):Lerp(Color3.fromRGB(120, 60, 20), blink * 0.6)
		elseif state == "Done" then
			machine.Light.Color = Color3.fromRGB(80, 230, 110)
		else
			machine.Light.Color = machine.LightColor or Color3.fromRGB(90, 90, 90)
		end
	end

	-- จอบนเครื่อง: เวลาที่เหลือ / END กระพริบ / --:--
	if machine.Display then
		if running then
			machine.Display.Text = formatTime(endTime - now)
			machine.Display.TextColor3 = if spinning then Color3.fromRGB(255, 190, 70) else Color3.fromRGB(90, 220, 255)
		elseif state == "Done" then
			machine.Display.Text = if math.floor(now * 2) % 2 == 0 then "END" else ""
			machine.Display.TextColor3 = Color3.fromRGB(90, 235, 120)
		else
			machine.Display.Text = "--:--"
			machine.Display.TextColor3 = Color3.fromRGB(90, 220, 255)
		end
	end

	-- ป้ายเหนือเครื่อง
	local billboard = machine.Billboard
	if running then
		billboard.Enabled = true
		machine.Bar.Visible = true
		machine.BarFill.Size = UDim2.fromScale(progress, 1)
		machine.BarFill.BackgroundColor3 = if spinning then Color3.fromRGB(240, 180, 60) else Color3.fromRGB(90, 190, 240)
		machine.Label.Text = (if spinning then "ปั่นหมาด " else "กำลังซัก ") .. formatTime(endTime - now)
	elseif state == "Done" then
		billboard.Enabled = true
		machine.Bar.Visible = false
		local mine = model:GetAttribute("WashOwner") == player.UserId
		machine.Label.Text = if mine then "ซักเสร็จ! กด E เก็บผ้า" else "ซักเสร็จ!"
	else
		billboard.Enabled = false
	end
end

---------------------------------------------------------------------
-- หน้าต่างเลือกเสื้อ
---------------------------------------------------------------------

local window
local currentRef: string? = nil
local busy = false
local viewToken = 0

local function clearBody()
	for _, child in window.Body:GetChildren() do
		child:Destroy()
	end
end

local function hasStain(shirt): boolean
	return table.find(shirt.Defects or {}, "stain") ~= nil
end

local function showMenu(ref: string, info)
	viewToken += 1
	local token = viewToken
	currentRef = ref
	clearBody()
	local capacity = info.Capacity or 1
	window.TitleLabel.Text = info.Title or "เครื่องซักผ้า"
	window.SubtitleLabel.Text = ("ซักได้ %d ตัว · %d วินาที · %s"):format(capacity, info.Duration or 0, if (info.Price or 0) > 0 then "ค่าซัก " .. ShirtCard.FormatMoney(info.Price) else "ซักฟรี")
	window:Open()

	local loading = Theme.Text(window.Body, { Size = UDim2.new(1, 0, 0, 30), TextColor3 = Theme.Colors.Muted, Text = "กำลังโหลดคลัง..." })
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
		return
	end
	loading:Destroy()
	if not result then
		Theme.Text(window.Body, { Size = UDim2.new(1, 0, 0, 30), TextColor3 = Theme.Colors.Danger, Text = "โหลดคลังไม่สำเร็จ ลองใหม่" })
		return
	end

	local shirts = {}
	for _, shirt in result.Shirts do
		if hasStain(shirt) and not shirt.OnDisplay then
			table.insert(shirts, shirt)
		end
	end
	ShirtCard.Sort(shirts)
	if #shirts == 0 then
		Theme.Text(window.Body, {
			Size = UDim2.new(1, 0, 0, 90),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Theme.Colors.Muted,
			TextSize = 18,
			Text = "🧼\nไม่มีเสื้อที่มีคราบในคลัง\n(เสื้อที่แขวนขายอยู่ต้องเก็บกลับคลังก่อน)",
		})
		return
	end

	local holder = Instance.new("Frame")
	holder.Size = UDim2.new(1, 0, 1, -64)
	holder.BackgroundTransparency = 1
	holder.Parent = window.Body
	local scroll = Theme.Scroll(holder)
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(ShirtCard.Size.X, ShirtCard.Size.Y)
	grid.CellPadding = UDim2.fromOffset(10, 10)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = scroll
	Theme.Padding(scroll, 4)

	local footer = Instance.new("Frame")
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.fromScale(0, 1)
	footer.Size = UDim2.new(1, 0, 0, 54)
	footer.BackgroundTransparency = 1
	footer.Parent = window.Body
	local countLabel = Theme.Text(footer, {
		Size = UDim2.new(1, -230, 1, 0),
		TextSize = 18,
		Font = Theme.Fonts.Title,
		Text = "",
	})
	local startButton = Theme.Button(footer, "เริ่มซัก", "primary", UDim2.fromOffset(210, 48))
	startButton.AnchorPoint = Vector2.new(1, 0.5)
	startButton.Position = UDim2.new(1, 0, 0.5, 0)

	local selected: { string } = {}
	local marks: { [string]: TextLabel } = {}
	local function refresh()
		countLabel.Text = ("เลือกแล้ว %d / %d ตัว"):format(#selected, capacity)
		Theme.SetButtonVariant(startButton, if #selected > 0 then "primary" else "secondary")
		for id, mark in marks do
			mark.Visible = table.find(selected, id) ~= nil
		end
	end

	for index, shirt in shirts do
		local card = ShirtCard.Create(shirt)
		card.LayoutOrder = index
		card.Parent = scroll
		local mark = Theme.Text(card, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 4),
			Size = UDim2.fromOffset(30, 30),
			BackgroundTransparency = 0,
			BackgroundColor3 = Color3.fromRGB(60, 170, 90),
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = Theme.Fonts.Title,
			TextSize = 20,
			TextColor3 = Color3.new(1, 1, 1),
			Text = "✓",
			ZIndex = 6,
			Visible = false,
		})
		Theme.Corner(mark, 15)
		marks[shirt.Id] = mark
		local click = Instance.new("TextButton")
		click.Size = UDim2.fromScale(1, 1)
		click.BackgroundTransparency = 1
		click.Text = ""
		click.ZIndex = 5
		click.Parent = card
		Theme.AttachHover(click)
		click.Activated:Connect(function()
			local position = table.find(selected, shirt.Id)
			if position then
				table.remove(selected, position)
			elseif #selected < capacity then
				table.insert(selected, shirt.Id)
			else
				NotificationController:Show(("เครื่องนี้ซักได้ทีละ %d ตัว"):format(capacity), "error")
			end
			refresh()
		end)
	end

	startButton.Activated:Connect(function()
		if busy or #selected == 0 or currentRef ~= ref then
			return
		end
		busy = true
		local action = Remotes:WaitForChild("WashAction") :: RemoteFunction
		local okCall, ok, message = pcall(action.InvokeServer, action, "Start", ref, selected)
		busy = false
		if not okCall then
			NotificationController:Show("เชื่อมต่อ server ไม่สำเร็จ ลองใหม่", "error")
			return
		end
		NotificationController:Show(tostring(message), if ok then "success" else "error")
		if ok then
			window:Close()
		end
	end)
	refresh()
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

function WashController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "WashGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 12
	gui.Parent = player:WaitForChild("PlayerGui")

	window = Theme.Window(gui, {
		Name = "WashWindow",
		Title = "เครื่องซักผ้า",
		Glyph = "Washer",
		GlyphColor = Color3.fromRGB(38, 146, 140),
		MaxSize = Vector2.new(884, 580),
	})
	window.Closed:Connect(function()
		currentRef = nil
		viewToken += 1
		clearBody()
	end)

	local openRemote = Remotes:WaitForChild("OpenWashMenu") :: RemoteEvent
	openRemote.OnClientEvent:Connect(function(ref, info)
		if type(ref) == "string" and type(info) == "table" then
			task.spawn(showMenu, ref, info)
		end
	end)

	CollectionService:GetInstanceAddedSignal(TAG):Connect(register)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(unregister)
	for _, model in CollectionService:GetTagged(TAG) do
		register(model)
	end

	RunService.RenderStepped:Connect(function(dt)
		local now = workspace:GetServerTimeNow()
		local camera = workspace.CurrentCamera
		local cameraPos = if camera then camera.CFrame.Position else Vector3.zero
		for model, machine in machines do
			if model.Parent then
				updateMachine(machine, dt, now, cameraPos)
			else
				unregister(model)
			end
		end
	end)
end

return WashController
