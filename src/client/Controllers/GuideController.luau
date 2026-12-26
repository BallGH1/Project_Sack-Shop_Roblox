-- GuideController: แถบเป้าหมายต่อไป (กลางจอด้านบน) ลูกศรนำทางตอนทูทอเรียล และการ์ดคำแนะนำ
-- ข้อความมาจาก Config/GuideConfig · server (TutorialService) เป็นคนบอกว่าตอนนี้ข้อไหน

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local GuideConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("GuideConfig"))
local UI = script.Parent.Parent:WaitForChild("UI")
local Kit = require(UI:WaitForChild("Kit"))
local Theme = require(UI:WaitForChild("Theme"))
local HudController = require(script.Parent:WaitForChild("HudController"))

local player = Players.LocalPlayer
local CENTER = Enum.TextXAlignment.Center
local WIDTH, HEIGHT = 460, 60
local HINT_TIME = 14
local ARRIVED = 7 -- studs: ใกล้แค่นี้ไม่ต้องโชว์หมุด

local GuideController = {}

local gui: ScreenGui
local bar: Frame
local iconBadge: Frame
local title: TextLabel
local sub: TextLabel
local counter: TextLabel
local skip: TextButton
local fill: Frame
local view: any = nil
local collapsed = false

---------------------------------------------------------------------
-- หมุดกับเส้นนำทาง
---------------------------------------------------------------------

local anchor: Part
local marker: BillboardGui
local markerText: TextLabel
local beam: Beam

local function createMarker()
	anchor = Instance.new("Part")
	anchor.Name = "GuideMarker"
	anchor.Anchored = true
	anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = false, false, false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.Parent = workspace
	local finish = Instance.new("Attachment")
	finish.Parent = anchor
	beam = Instance.new("Beam")
	beam.Attachment1 = finish
	beam.Color = ColorSequence.new(Theme.Colors.Accent)
	beam.Width0, beam.Width1 = 0.5, 0.9
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.35), NumberSequenceKeypoint.new(1, 0.35) })
	beam.Segments = 1
	beam.Enabled = false
	beam.Parent = anchor

	marker = Instance.new("BillboardGui")
	marker.Size = UDim2.fromOffset(110, 74)
	marker.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
	marker.AlwaysOnTop = true
	marker.LightInfluence = 0
	marker.Enabled = false
	marker.Parent = anchor
	markerText = Theme.Text(marker, {
		Size = UDim2.new(1, 0, 0, 30),
		TextXAlignment = CENTER,
		Font = Theme.Fonts.Title,
		TextSize = 18,
		TextColor3 = Theme.Colors.CreamTop,
		TextStrokeColor3 = Theme.Colors.Edge,
		TextStrokeTransparency = 0.1,
		Text = "",
	})
	Theme.Text(marker, {
		Position = UDim2.fromOffset(0, 26),
		Size = UDim2.new(1, 0, 0, 44),
		TextXAlignment = CENTER,
		Font = Theme.Fonts.Title,
		TextSize = 40,
		TextColor3 = Theme.Dark.Accent,
		TextStrokeTransparency = 0.2,
		Text = "▼",
	})
end

local function updateMarker()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local target = view and view.Target
	if not target or not root or player:GetAttribute("InMenu") then
		marker.Enabled = false
		beam.Enabled = false
		return
	end
	anchor.Position = target + Vector3.new(0, math.abs(math.sin(os.clock() * 3)) * 0.8, 0)
	local distance = (root.Position - target).Magnitude
	marker.Enabled = distance > ARRIVED
	markerText.Text = ("%d ม."):format(distance // 3)
	local attachment = root:FindFirstChild("RootAttachment") or root:FindFirstChildOfClass("Attachment")
	beam.Attachment0 = attachment :: Attachment?
	beam.Enabled = attachment ~= nil and distance > ARRIVED and not collapsed
end

---------------------------------------------------------------------
-- แถบเป้าหมาย
---------------------------------------------------------------------

-- จอสัมผัสไม่มีปุ่ม E / F
local function forInput(text: string): string
	if UserInputService.PreferredInput == Enum.PreferredInput.Touch then
		return (text:gsub("กด [EF] ค้าง", "แตะปุ่มค้าง"):gsub("กด [EF] ", "แตะปุ่ม"))
	end
	return text
end

local function render()
	if not view then
		return
	end
	Kit.SetBadge(iconBadge, view.Icon)
	title.Text = view.Text
	sub.Text = forInput(view.Sub)
	skip.Visible = view.Tutorial == true
	if view.Tutorial then
		counter.Text = ("%d/%d"):format(view.Index, view.Total)
	else
		counter.Text = if view.Need > 1 then ("%d/%d"):format(math.min(view.Have, view.Need), view.Need) else ""
	end
	local room = if skip.Visible then 148 elseif counter.Text ~= "" then 84 else 16
	title.Size = UDim2.new(1, -62 - room, 0, 26)
	sub.Size = UDim2.new(1, -62 - (if skip.Visible then 148 else 16), 0, 20)
	counter.Position = UDim2.new(1, if skip.Visible then -84 else -16, 0, 6)
	local ratio = if view.Tutorial then (view.Index - 1) / view.Total else view.Have / view.Need
	TweenService:Create(fill, TweenInfo.new(0.4), { Size = UDim2.fromScale(math.clamp(ratio, 0, 1), 1) }):Play()
end

local function setView(new: any)
	local moved = view and new and new.Text ~= view.Text
	view = new
	render()
	if moved then
		bar.BackgroundColor3 = Theme.Colors.Success
		TweenService:Create(bar, TweenInfo.new(0.9), { BackgroundColor3 = Theme.Colors.Panel }):Play()
	end
end

local function createBar()
	bar = Kit.Panel(gui, UDim2.new(0.5, 0, 0, 6), UDim2.fromOffset(WIDTH, HEIGHT), Theme.Colors.Panel, 18)
	bar.Name = "GoalBar"
	bar.AnchorPoint = Vector2.new(0.5, 0)
	bar.BackgroundTransparency = 0
	bar.Visible = false
	Theme.Stroke(bar, Theme.Colors.AccentDark, 2)
	Theme.AutoScale(bar, function(v)
		return math.clamp(math.min(Theme.BaseScale(v), (v.X - 300) / WIDTH), 0.62, 1)
	end)
	-- แตะที่ไอคอนเพื่อย่อ/ขยาย
	local toggle = Instance.new("TextButton")
	toggle.Position = UDim2.fromOffset(9, 9)
	toggle.Size = UDim2.fromOffset(42, 42)
	toggle.BackgroundColor3 = Theme.Colors.PanelLighter
	toggle.AutoButtonColor = true
	toggle.Text = ""
	toggle.Parent = bar
	Theme.Corner(toggle, 21)
	iconBadge = Kit.Badge(toggle, UDim2.new(), 42, "", Theme.Colors.PanelLighter)
	iconBadge.Active = false

	local body = Instance.new("Frame")
	body.Size = UDim2.fromScale(1, 1)
	body.BackgroundTransparency = 1
	body.Parent = bar
	title = Theme.Text(body, { Position = UDim2.fromOffset(62, 6), Size = UDim2.new(1, -78, 0, 26), Font = Theme.Fonts.Title, TextSize = 19, TextTruncate = Enum.TextTruncate.AtEnd, Text = "" })
	sub = Theme.Text(body, { Position = UDim2.fromOffset(62, 30), Size = UDim2.new(1, -78, 0, 20), TextSize = 14, TextColor3 = Theme.Colors.Muted, TextTruncate = Enum.TextTruncate.AtEnd, Text = "" })
	counter = Theme.Text(body, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 6), Size = UDim2.fromOffset(60, 26), TextXAlignment = Enum.TextXAlignment.Right, Font = Theme.Fonts.Title, TextSize = 17, TextColor3 = Theme.Colors.AccentDark, Text = "" })
	skip = Theme.Button(body, "ข้าม", "secondary", UDim2.fromOffset(62, 34))
	skip.AnchorPoint = Vector2.new(1, 0.5)
	skip.Position = UDim2.new(1, -12, 0.5, 0)
	skip.TextSize = 15
	skip.Activated:Connect(function()
		setView(Kit.Invoke("GuideAction", "Skip"))
	end)
	local track = Instance.new("Frame")
	track.AnchorPoint = Vector2.new(0, 1)
	track.Position = UDim2.new(0, 62, 1, -5)
	track.Size = UDim2.new(1, -150, 0, 4)
	track.BackgroundColor3 = Theme.Colors.Backdrop
	track.BorderSizePixel = 0
	track.Parent = body
	Theme.Corner(track, 2)
	fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = Theme.Colors.Accent
	fill.BorderSizePixel = 0
	fill.Parent = track
	Theme.Corner(fill, 2)

	toggle.Activated:Connect(function()
		collapsed = not collapsed
		body.Visible = not collapsed
		TweenService:Create(bar, TweenInfo.new(0.18), { Size = UDim2.fromOffset(if collapsed then HEIGHT else WIDTH, HEIGHT) }):Play()
	end)
end

---------------------------------------------------------------------
-- การ์ดคำแนะนำ (ขึ้นทีละใบ มุมขวาล่าง)
---------------------------------------------------------------------

local queue: { string } = {}
local showing = false

local function showNext()
	local id = table.remove(queue, 1)
	local info = id and GuideConfig.Hints[id]
	if not info then
		showing = false
		return
	end
	showing = true
	local card = Kit.Panel(gui, UDim2.new(1, 420, 1, -120), UDim2.fromOffset(380, 132), Theme.Colors.Panel, 18)
	card.Name = "HintCard"
	card.AnchorPoint = Vector2.new(1, 1)
	Theme.Stroke(card, Theme.Colors.Accent, 2)
	Theme.AutoScale(card, function(v)
		return math.max(Theme.BaseScale(v), 0.66)
	end)
	Kit.Badge(card, UDim2.fromOffset(14, 14), 48, info.Icon, Theme.Colors.PanelLighter)
	Theme.Text(card, { Position = UDim2.fromOffset(74, 10), Size = UDim2.new(1, -86, 0, 28), Font = Theme.Fonts.Title, TextSize = 18, TextColor3 = Theme.Colors.AccentDark, TextTruncate = Enum.TextTruncate.AtEnd, Text = info.Title })
	Theme.Text(card, { Position = UDim2.fromOffset(74, 38), Size = UDim2.new(1, -88, 0, 50), TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, TextSize = 15, Text = forInput(info.Text) })
	local ok = Theme.Button(card, "เข้าใจแล้ว", "primary", UDim2.fromOffset(110, 32))
	ok.AnchorPoint = Vector2.new(1, 1)
	ok.Position = UDim2.new(1, -12, 1, -10)
	ok.TextSize = 15
	local closed = false
	local function close()
		if closed then
			return
		end
		closed = true
		local tween = TweenService:Create(card, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.new(1, 420, 1, -120) })
		tween:Play()
		tween.Completed:Wait()
		card:Destroy()
		showNext()
	end
	ok.Activated:Connect(close)
	TweenService:Create(card, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Position = UDim2.new(1, -16, 1, -120) }):Play()
	task.delay(HINT_TIME, close)
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

function GuideController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "GuideGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 3 -- ใต้หน้าต่างทุกบาน
	gui.Parent = player:WaitForChild("PlayerGui")
	createBar()
	createMarker()

	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local changed = remotes:WaitForChild("GuideChanged") :: RemoteEvent
	local hint = remotes:WaitForChild("GuideHint") :: RemoteEvent
	changed.OnClientEvent:Connect(setView)
	hint.OnClientEvent:Connect(function(id)
		table.insert(queue, id)
		if not showing then
			showNext()
		end
	end)
	RunService.Heartbeat:Connect(function()
		bar.Visible = view ~= nil and not player:GetAttribute("InMenu") and HudController:IsVisible()
		updateMarker()
	end)
end

return GuideController
