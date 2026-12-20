-- HaggleController: แผงต่อราคาหน้าเคาน์เตอร์ (ขึ้นด้านล่างจอ ยังเห็นหน้าลูกค้าอยู่)
--   ดูสีหน้าลูกค้า แล้วเลือก: ตกลงตามที่เขาขอ / ขอเจอกันครึ่งทาง / ยืนราคาเต็ม / ไม่ขาย
-- server เปิดให้ (Remotes.OpenHaggle) และตัดสินผล (Remotes.HaggleAction)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local HaggleController = {}

local frame: Frame
local scale: UIScale
local baseScale = 1
local face: TextLabel
local line: TextLabel
local detail: TextLabel
local timerFill: Frame
local buttons: { [string]: TextButton } = {}
local timerTween: Tween? = nil
local token = 0
local busy = false

local function close()
	token += 1
	frame.Visible = false
	if timerTween then
		timerTween:Cancel()
		timerTween = nil
	end
end

local function show(view)
	token += 1
	local mine = token
	face.Text = view.Face
	line.Text = "\"" .. view.Line .. "\""
	detail.Text = ("%s ป้าย %s ลูกค้าขอ %s"):format(view.Name, Theme.FormatMoney(view.Total), Theme.FormatMoney(view.Offer))
	buttons.Accept.Text = "ตกลง " .. Theme.FormatMoney(view.Offer)
	buttons.Mid.Text = "ขอ " .. Theme.FormatMoney(view.Mid)
	buttons.Full.Text = "ราคาเต็ม " .. Theme.FormatMoney(view.Total)
	buttons.Mid.Visible = not view.Final and view.Mid > view.Offer and view.Mid < view.Total
	buttons.Full.Visible = not view.Final

	if not frame.Visible then
		Theme.CloseAllWindows()
		frame.Visible = true
		scale.Scale = baseScale * 0.88
		TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = baseScale }):Play()
	end
	if timerTween then
		timerTween:Cancel()
	end
	timerFill.Size = UDim2.fromScale(1, 1)
	timerTween = TweenService:Create(timerFill, TweenInfo.new(view.Time, Enum.EasingStyle.Linear), { Size = UDim2.fromScale(0, 1) })
	timerTween:Play()
	task.delay(view.Time, function()
		if mine == token then
			close() -- ไม่ตอบทันก็ปิดเฉย ๆ กดที่เคาน์เตอร์คุยใหม่ได้จนกว่าลูกค้าจะหมดความอดทน
		end
	end)
end

local function answer(action: string)
	if busy then
		return
	end
	busy = true
	local remote = Remotes:WaitForChild("HaggleAction") :: RemoteFunction
	local ok, result = pcall(remote.InvokeServer, remote, action)
	busy = false
	if ok and result and not result.Done then
		show(result) -- ลูกค้าเสนอราคาสุดท้าย
	else
		close()
	end
end

function HaggleController:Start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "HaggleGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 14
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

	frame = Instance.new("Frame")
	frame.Name = "Haggle"
	frame.AnchorPoint = Vector2.new(0.5, 1)
	frame.Position = UDim2.new(0.5, 0, 1, -24)
	frame.Size = UDim2.fromOffset(640, 190)
	frame.BackgroundColor3 = Theme.Colors.Panel
	frame.Visible = false
	frame.Parent = gui
	Theme.Corner(frame, 18)
	Theme.Stroke(frame, Theme.Colors.AccentDark, 2)
	scale = Instance.new("UIScale")
	scale.Parent = frame
	Theme.OnViewportChanged(function(v)
		-- จอเล็ก: ขยับไปทางขวาให้พ้นแถบปุ่มด้านซ้าย
		local small = v.X < 1000
		frame.Position = UDim2.new(if small then 0.56 else 0.5, 0, 1, if small then -8 else -24)
		baseScale = math.clamp(math.min(v.X * (if small then 0.72 else 0.9) / 640, v.Y * 0.5 / 190), 0.5, 1)
		scale.Scale = baseScale
	end)

	face = Theme.Text(frame, {
		Position = UDim2.fromOffset(18, 14),
		Size = UDim2.fromOffset(72, 72),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 58,
		Text = "",
	})
	line = Theme.Text(frame, {
		Position = UDim2.fromOffset(104, 16),
		Size = UDim2.new(1, -124, 0, 34),
		Font = Theme.Fonts.Title,
		TextSize = 21,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "",
	})
	detail = Theme.Text(frame, {
		Position = UDim2.fromOffset(104, 52),
		Size = UDim2.new(1, -124, 0, 24),
		TextSize = 16,
		TextColor3 = Theme.Colors.Muted,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "",
	})

	local track = Instance.new("Frame")
	track.Position = UDim2.fromOffset(18, 94)
	track.Size = UDim2.new(1, -36, 0, 6)
	track.BackgroundColor3 = Theme.Colors.Backdrop
	track.BorderSizePixel = 0
	track.Parent = frame
	Theme.Corner(track, 3)
	timerFill = Instance.new("Frame")
	timerFill.Size = UDim2.fromScale(1, 1)
	timerFill.BackgroundColor3 = Theme.Colors.Accent
	timerFill.BorderSizePixel = 0
	timerFill.Parent = track
	Theme.Corner(timerFill, 3)

	local row = Instance.new("Frame")
	row.Position = UDim2.fromOffset(18, 114)
	row.Size = UDim2.new(1, -36, 0, 58)
	row.BackgroundTransparency = 1
	row.Parent = frame
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalFlex = Enum.UIFlexAlignment.Fill
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row
	for order, info in { { "Accept", "primary" }, { "Mid", "secondary" }, { "Full", "secondary" }, { "Reject", "danger" } } do
		local button = Theme.Button(row, "ไม่ขาย", info[2], UDim2.new(0, 120, 1, 0))
		button.Name = info[1]
		button.LayoutOrder = order
		button.TextSize = 17
		button.Activated:Connect(function()
			answer(info[1])
		end)
		buttons[info[1]] = button
	end

	local remote = Remotes:WaitForChild("OpenHaggle") :: RemoteEvent
	remote.OnClientEvent:Connect(function(view)
		if view then
			show(view)
		else
			close()
		end
	end)
end

return HaggleController
