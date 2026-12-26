-- SewController: ร้านเย็บผ้า (ฝั่ง client)
--
--   1. หน้าต่างเลือกงานซ่อม: เสื้อในคลังที่มีรอยขาด/ผ้ายืด (1 ตำหนิ = 1 งาน) บอกขนาดความเสียหาย + ค่าซ่อม
--   2. มินิเกมเย็บ: เข็มวิ่งไปมาบนแถบ กด "เย็บ!" (Space / แตะ / ปุ่ม A) ให้ตรงช่องเขียว
--      ตรงกลางพอดี = เพอร์เฟกต์ · ในช่อง = ดี · นอกช่อง = เบี้ยว (ยังเย็บได้ แค่คุณภาพต่ำ ซ่อมสำเร็จเสมอ)
--      คุณภาพเฉลี่ยทุกเข็มส่งไป server → สภาพเสื้อดีขึ้นตามคุณภาพ
--   3. จักรในร้าน (Tag "SewStation"): ตอนมีคนเย็บ (Attribute SewActive) เข็มขยับขึ้นลง ล้อมือหมุน
--
-- Remotes: OpenSewMenu (server → client, stationName) / SewAction ("Start" | "Finish" | "Cancel")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local ShirtRules = require(Config:WaitForChild("ShirtRules"))
local DefectOverlays = require(Config:WaitForChild("DefectOverlays"))
local ShirtTemplates = require(Config:WaitForChild("ShirtTemplates"))
local Rarities = require(Config:WaitForChild("Rarities"))

local UI = script.Parent.Parent:WaitForChild("UI")
local Theme = require(UI:WaitForChild("Theme"))
local ShirtCard = require(UI:WaitForChild("ShirtCard"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local player = Players.LocalPlayer

local SewController = {}

local TAG = "SewStation"
local STITCH_ACTION = "SewStitch"
local STITCH_COOLDOWN = 0.32 -- server ไม่รับเย็บเร็วกว่า 0.3 วิ/เข็ม
local BASE_SPEED = 0.8 -- ความเร็วเข็มบนแถบ (ความยาวแถบ/วินาที)
local SPEED_STEP = 0.09 -- เร็วขึ้นทุกเข็ม
local GOOD_WIDTH = 0.2 -- ความกว้างช่องเขียว (สัดส่วนของแถบ)
local PERFECT_WIDTH = 0.07

local THREAD_COLORS = {
	Perfect = Color3.fromRGB(110, 230, 120),
	Good = Color3.fromRGB(250, 215, 90),
	Off = Color3.fromRGB(235, 120, 90),
}

local gui: ScreenGui
local window
local currentStation: string? = nil
local viewToken = 0
local busy = false
local minigameActive = false -- กำลังเล่นมินิเกม (ปิดหน้าต่าง = ยกเลิก)

---------------------------------------------------------------------
-- แอนิเมชันจักรในร้าน
---------------------------------------------------------------------

type Station = {
	Model: Model,
	Needle: BasePart?,
	NeedleBase: CFrame?,
	Wheel: BasePart?,
	WheelBase: CFrame?,
	Angle: number,
	NextResolve: number,
}

local stations: { [Model]: Station } = {}

local function resolveStation(station: Station)
	local model = station.Model
	if not station.Needle then
		local needle = model:FindFirstChild("Needle", true)
		if needle and needle:IsA("BasePart") then
			station.Needle = needle
			station.NeedleBase = needle.CFrame
		end
	end
	if not station.Wheel then
		local wheel = model:FindFirstChild("HandWheel", true)
		if wheel and wheel:IsA("BasePart") then
			station.Wheel = wheel
			station.WheelBase = wheel.CFrame
		end
	end
end

local function registerStation(model: Instance)
	if not model:IsA("Model") or stations[model] then
		return
	end
	local station: Station = { Model = model, Angle = 0, NextResolve = 0 }
	stations[model] = station
	resolveStation(station)
end

local function updateStation(station: Station, dt: number, now: number)
	if (not station.Needle or not station.Wheel) and os.clock() >= station.NextResolve then
		station.NextResolve = os.clock() + 0.5
		resolveStation(station)
	end
	local active = station.Model:GetAttribute("SewActive") == true
	if station.Needle and station.NeedleBase then
		local offset = if active then math.abs(math.sin(now * 14)) * 0.18 else 0
		station.Needle.CFrame = station.NeedleBase * CFrame.new(0, -offset, 0)
	end
	if station.Wheel and station.WheelBase and active then
		station.Angle = (station.Angle + dt * 9) % (math.pi * 2)
		station.Wheel.CFrame = station.WheelBase * CFrame.Angles(station.Angle, 0, 0)
	end
end

---------------------------------------------------------------------
-- หน้าต่าง
---------------------------------------------------------------------

local function clearBody()
	for _, child in window.Body:GetChildren() do
		child:Destroy()
	end
end

local function unbindStitch()
	ContextActionService:UnbindAction(STITCH_ACTION)
end

local function invoke(...): (boolean, boolean, any, any)
	local action = Remotes:WaitForChild("SewAction") :: RemoteFunction
	return pcall(action.InvokeServer, action, ...)
end

local showMenu -- ประกาศล่วงหน้า (หน้าผลลัพธ์กด "ซ่อมตัวอื่น" กลับมา)

local function shirtColor(shirt): Color3
	local rarity = Rarities.ByName[shirt.Rarity] or Rarities.List[1]
	return rarity.Color:Lerp(Color3.new(1, 1, 1), 0.55)
end

-- เส้นตรงหนา ๆ ระหว่าง 2 จุด (a, b = หน่วย scale ในกรอบ parent ที่กำหนดขนาดเป็น offset)
-- ใช้ขนาดออกแบบ (Size.Offset) ไม่ใช่ AbsoluteSize เพราะหน้าต่างถูกย่อด้วย UIScale อยู่แล้ว
local function line(parent: GuiObject, a: Vector2, b: Vector2, thickness: number, color: Color3, z: number): Frame
	local size = Vector2.new(parent.Size.X.Offset, parent.Size.Y.Offset)
	local pa = Vector2.new(a.X * size.X, a.Y * size.Y)
	local pb = Vector2.new(b.X * size.X, b.Y * size.Y)
	local mid = (pa + pb) / 2
	local delta = pb - pa
	local f = Instance.new("Frame")
	f.AnchorPoint = Vector2.new(0.5, 0.5)
	f.Position = UDim2.fromOffset(mid.X, mid.Y)
	f.Size = UDim2.fromOffset(delta.Magnitude + thickness * 0.5, thickness)
	f.Rotation = math.deg(math.atan2(delta.Y, delta.X))
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.ZIndex = z
	f.Parent = parent
	Theme.Corner(f, math.ceil(thickness / 2))
	return f
end

---------------------------------------------------------------------
-- หน้าผลลัพธ์
---------------------------------------------------------------------

local function showResult(shirt, defectId: string, quality: number, result)
	clearBody()
	window.TitleLabel.Text = "ซ่อมเสร็จแล้ว!"
	window.SubtitleLabel.Text = ShirtRules.Defects[defectId].Name .. "หายแล้ว"

	local stars = if quality >= 0.85 then "⭐⭐⭐" elseif quality >= 0.6 then "⭐⭐" else "⭐"
	Theme.Text(window.Body, {
		Size = UDim2.new(1, 0, 0, 50),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.Fonts.Title,
		TextSize = 34,
		TextColor3 = Theme.Colors.AccentDark,
		Text = ("%s  ฝีมือการเย็บ %d%%"):format(stars, math.round(quality * 100)),
	})

	local card = ShirtCard.Create({
		Id = shirt.Id,
		TemplateId = shirt.TemplateId,
		DisplayName = shirt.DisplayName,
		Rarity = shirt.Rarity,
		Condition = result.After,
		Defects = (function()
			local defects = table.clone(shirt.Defects or {})
			local index = table.find(defects, defectId)
			if index then
				table.remove(defects, index)
			end
			return defects
		end)(),
		PriceMin = result.PriceMin,
		PriceMax = result.PriceMax,
	})
	card.AnchorPoint = Vector2.new(0, 0)
	card.Position = UDim2.fromOffset(40, 70)
	card.Size = UDim2.fromOffset(190, 254)
	card.Parent = window.Body

	local info = Instance.new("Frame")
	info.Position = UDim2.fromOffset(270, 70)
	info.Size = UDim2.new(1, -300, 0, 260)
	info.BackgroundColor3 = Theme.Colors.PanelLight
	info.Parent = window.Body
	Theme.Corner(info, 12)
	Theme.Padding(info, 16)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 10)
	list.Parent = info
	local function row(text: string, color: Color3?)
		Theme.Text(info, { Size = UDim2.new(1, 0, 0, 30), TextSize = 20, Font = Theme.Fonts.Bold, TextColor3 = color or Theme.Colors.Text, Text = text })
	end
	row(("สภาพ  %d%%  →  %d%%   (+%d%%)"):format(result.Before, result.After, result.After - result.Before), Theme.Colors.Success)
	row(("ราคาเดิม  %s - %s"):format(ShirtCard.FormatMoney(result.OldPriceMin), ShirtCard.FormatMoney(result.OldPriceMax)), Theme.Colors.Muted)
	row(("ราคาใหม่  %s - %s"):format(ShirtCard.FormatMoney(result.PriceMin), ShirtCard.FormatMoney(result.PriceMax)), Theme.Colors.Money)
	row(("ค่าซ่อม  %s"):format(ShirtCard.FormatMoney(result.Paid)), Theme.Colors.Text)
	if quality < 0.85 then
		row("เย็บให้ตรงกลางช่องเขียว สภาพจะดีขึ้นมากกว่านี้", Theme.Colors.Muted)
	end

	local again = Theme.Button(window.Body, "ซ่อมตัวอื่น", "primary", UDim2.fromOffset(220, 50))
	again.AnchorPoint = Vector2.new(1, 1)
	again.Position = UDim2.new(1, -240, 1, 0)
	local close = Theme.Button(window.Body, "ปิด", "secondary", UDim2.fromOffset(200, 50))
	close.AnchorPoint = Vector2.new(1, 1)
	close.Position = UDim2.new(1, 0, 1, 0)
	again.Activated:Connect(function()
		if currentStation then
			task.spawn(showMenu, currentStation)
		end
	end)
	close.Activated:Connect(function()
		window:Close()
	end)
end

---------------------------------------------------------------------
-- มินิเกมเย็บ
---------------------------------------------------------------------

local function runMinigame(shirt, defectId: string, info)
	clearBody()
	minigameActive = true
	local token = viewToken
	local stitches: number = info.Stitches
	local isHole = defectId == "hole"
	window.TitleLabel.Text = if isHole then "เย็บปะรอยขาด" else "เย็บเก็บตะเข็บผ้ายืด"
	window.SubtitleLabel.Text = ("%s · ความเสียหาย%s · ค่าซ่อม %s"):format(shirt.DisplayName, ShirtRules.DamageLevelNames[info.Level], ShirtCard.FormatMoney(info.Price))

	-- ผ้า (ซ้าย)
	local fabric = Instance.new("Frame")
	fabric.Name = "Fabric"
	fabric.Position = UDim2.fromOffset(0, 0)
	fabric.Size = UDim2.fromOffset(380, 380)
	fabric.BackgroundColor3 = shirtColor(shirt)
	fabric.ClipsDescendants = true
	fabric.Parent = window.Body
	Theme.Corner(fabric, 14)
	Theme.Stroke(fabric, Theme.Colors.Stroke, 3)
	local template = ShirtTemplates.Get(shirt.TemplateId)
	local imageId, cropHalf = ShirtCard.GetImage(template)
	-- รอยขาดจริงของเสื้อตัวนี้ (เส้นเดียวกับรูปที่ซ้อนบนเสื้อ) → ซูมผ้าไปตรงรอยขาด แล้วเย็บตามเส้นนั้น
	local tear = if isHole then DefectOverlays.Tear(shirt) else nil
	local viewOffset, viewSize = Vector2.zero, 512
	local zoomed = tear ~= nil and cropHalf
	if tear and zoomed then
		local minX, minY, maxX, maxY = math.huge, math.huge, -math.huge, -math.huge
		for _, p in tear.Points do
			minX, minY = math.min(minX, p.X), math.min(minY, p.Y)
			maxX, maxY = math.max(maxX, p.X), math.max(maxY, p.Y)
		end
		viewSize = math.clamp(math.max(maxX - minX, maxY - minY) * 1.6, 110, 260)
		viewOffset = Vector2.new(
			math.clamp((minX + maxX - viewSize) / 2, 0, 512 - viewSize),
			math.clamp((minY + maxY - viewSize) / 2, 0, 512 - viewSize)
		)
	end
	local function frontImage(id: number, name: string, z: number, transparency: number)
		local image = Instance.new("ImageLabel")
		image.Name = name
		image.Size = UDim2.fromScale(1, 1)
		image.BackgroundTransparency = 1
		image.Image = "rbxassetid://" .. id
		image.ImageTransparency = transparency
		image.ZIndex = z
		if zoomed then
			image.ScaleType = Enum.ScaleType.Stretch
			image.ImageRectOffset = viewOffset
			image.ImageRectSize = Vector2.new(viewSize, viewSize)
		else
			image.ScaleType = Enum.ScaleType.Crop
			if cropHalf then
				ShirtCard.CropFront(image)
			end
		end
		image.Parent = fabric
		return image
	end
	if imageId > 0 then
		frontImage(imageId, "Shirt", 1, 0.15).ImageColor3 = ShirtCard.GetTint(template)
	end
	-- ผ้าทอเป็นลายตาราง (ให้ดูเป็นผ้า)
	for i = 1, 11 do
		for _, vertical in { true, false } do
			local weave = Instance.new("Frame")
			weave.BorderSizePixel = 0
			weave.BackgroundColor3 = Color3.new(0, 0, 0)
			weave.BackgroundTransparency = 0.93
			weave.Position = if vertical then UDim2.fromScale(i / 12, 0) else UDim2.fromScale(0, i / 12)
			weave.Size = if vertical then UDim2.new(0, 2, 1, 0) else UDim2.new(1, 0, 0, 2)
			weave.ZIndex = 2
			weave.Parent = fabric
		end
	end

	-- รอยขาด/ตะเข็บ: เส้นที่ต้องเย็บตาม (พิกัด 0..1 ของผืนผ้า)
	local tearPoints: { Vector2 } = {}
	if tear and zoomed then
		for _, p in tear.Points do
			table.insert(tearPoints, (p - viewOffset) / viewSize)
		end
	else
		for i = 0, 14 do
			local t = i / 14
			local jag = if isHole then (if i % 2 == 0 then -0.035 else 0.035) else math.sin(t * math.pi * 4) * 0.03
			table.insert(tearPoints, Vector2.new(0.14 + t * 0.72, 0.52 + jag))
		end
	end
	local segments = #tearPoints - 1
	local function tearAt(t: number): Vector2
		local f = t * segments
		local i = math.clamp(math.floor(f), 0, segments - 1)
		return tearPoints[i + 1]:Lerp(tearPoints[i + 2], f - i)
	end
	-- รูปรอยขาดเดียวกับบนเสื้อ (ถ้าอัปโหลดแล้ว) ไม่งั้นวาดเส้นตามรอยขาด
	local tearImage = if tear and zoomed and tear.TextureId > 0 then frontImage(tear.TextureId, "Tear", 3, 0) else nil
	for i = 1, segments do
		if isHole and not tearImage then
			line(fabric, tearPoints[i], tearPoints[i + 1], 14, Color3.fromRGB(28, 22, 20), 3)
			line(fabric, tearPoints[i] + Vector2.new(0, 0.012), tearPoints[i + 1] + Vector2.new(0, 0.012), 4, Color3.fromRGB(235, 225, 205), 3).BackgroundTransparency = 0.4
		elseif not isHole then
			line(fabric, tearPoints[i], tearPoints[i + 1], 3, Color3.fromRGB(60, 50, 45), 3).BackgroundTransparency = 0.3
		end
	end
	local stitchPoints: { Vector2 } = {}
	for i = 1, stitches do
		table.insert(stitchPoints, tearAt((i - 0.5) / stitches))
	end
	local markers: { Frame } = {}
	for i, point in stitchPoints do
		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0.5, 0.5)
		dot.Position = UDim2.fromScale(point.X, point.Y)
		dot.Size = UDim2.fromOffset(12, 12)
		dot.BackgroundColor3 = Color3.new(1, 1, 1)
		dot.BackgroundTransparency = 0.35
		dot.ZIndex = 4
		dot.Parent = fabric
		Theme.Corner(dot, 6)
		markers[i] = dot
	end
	-- เข็ม (วาดเอง: ก้านเงิน + รูร้อยด้าย + ด้ายห้อย) ชี้ไปที่จุดเย็บถัดไป
	local needleIcon = Instance.new("Frame")
	needleIcon.AnchorPoint = Vector2.new(0.5, 1)
	needleIcon.Size = UDim2.fromOffset(6, 54)
	needleIcon.BackgroundColor3 = Color3.fromRGB(225, 228, 235)
	needleIcon.BorderSizePixel = 0
	needleIcon.ZIndex = 6
	needleIcon.Parent = fabric
	Theme.Corner(needleIcon, 3)
	Theme.Stroke(needleIcon, Color3.fromRGB(70, 70, 80), 1.5)
	local eye = Instance.new("Frame")
	eye.AnchorPoint = Vector2.new(0.5, 0)
	eye.Position = UDim2.new(0.5, 0, 0, 4)
	eye.Size = UDim2.fromOffset(2, 8)
	eye.BackgroundColor3 = Color3.fromRGB(70, 70, 80)
	eye.BorderSizePixel = 0
	eye.ZIndex = 7
	eye.Parent = needleIcon
	local thread = Instance.new("Frame")
	thread.Position = UDim2.new(0.5, 0, 0, 7)
	thread.Size = UDim2.fromOffset(3, 40)
	thread.Rotation = 35
	thread.BackgroundColor3 = Color3.fromRGB(230, 70, 80)
	thread.BorderSizePixel = 0
	thread.ZIndex = 5
	thread.Parent = needleIcon

	-- แผงควบคุม (ขวา)
	local panel = Instance.new("Frame")
	panel.Position = UDim2.fromOffset(400, 0)
	panel.Size = UDim2.new(1, -400, 0, 380)
	panel.BackgroundTransparency = 1
	panel.Parent = window.Body

	Theme.Text(panel, {
		Size = UDim2.new(1, 0, 0, 52),
		TextWrapped = true,
		TextSize = 16,
		TextColor3 = Theme.Colors.Muted,
		Text = "กด \"เย็บ!\" (หรือ Space) ตอนเข็มอยู่ในช่องเขียว\nตรงกลางพอดี = เพอร์เฟกต์ สภาพเสื้อดีขึ้นเยอะสุด",
	})
	local counter = Theme.Text(panel, {
		Position = UDim2.fromOffset(0, 60),
		Size = UDim2.new(1, 0, 0, 34),
		Font = Theme.Fonts.Title,
		TextSize = 26,
		Text = "",
	})
	local feedback = Theme.Text(panel, {
		Position = UDim2.fromOffset(0, 98),
		Size = UDim2.new(1, 0, 0, 40),
		Font = Theme.Fonts.Title,
		TextSize = 30,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
	})

	local bar = Instance.new("Frame")
	bar.Position = UDim2.fromOffset(0, 150)
	bar.Size = UDim2.new(1, 0, 0, 54)
	bar.BackgroundColor3 = Color3.fromRGB(45, 38, 34)
	bar.Parent = panel
	Theme.Corner(bar, 10)
	Theme.Stroke(bar, Theme.Colors.Stroke, 2)
	local good = Instance.new("Frame")
	good.AnchorPoint = Vector2.new(0.5, 0)
	good.Size = UDim2.fromScale(GOOD_WIDTH, 1)
	good.BackgroundColor3 = Color3.fromRGB(70, 170, 90)
	good.BorderSizePixel = 0
	good.Parent = bar
	local perfect = Instance.new("Frame")
	perfect.AnchorPoint = Vector2.new(0.5, 0)
	perfect.Position = UDim2.fromScale(0.5, 0)
	perfect.Size = UDim2.fromScale(PERFECT_WIDTH / GOOD_WIDTH, 1)
	perfect.BackgroundColor3 = Color3.fromRGB(140, 245, 150)
	perfect.BorderSizePixel = 0
	perfect.Parent = good
	local needle = Instance.new("Frame")
	needle.AnchorPoint = Vector2.new(0.5, 0.5)
	needle.Position = UDim2.fromScale(0, 0.5)
	needle.Size = UDim2.new(0, 6, 1, 14)
	needle.BackgroundColor3 = Color3.new(1, 1, 1)
	needle.BorderSizePixel = 0
	needle.ZIndex = 3
	needle.Parent = bar
	Theme.Corner(needle, 3)
	Theme.Stroke(needle, Color3.fromRGB(30, 30, 30), 1.5)

	local qualityBar = Instance.new("Frame")
	qualityBar.Position = UDim2.fromOffset(0, 222)
	qualityBar.Size = UDim2.new(1, 0, 0, 14)
	qualityBar.BackgroundColor3 = Theme.Colors.Backdrop
	qualityBar.Parent = panel
	Theme.Corner(qualityBar, 7)
	local qualityFill = Instance.new("Frame")
	qualityFill.Size = UDim2.fromScale(0, 1)
	qualityFill.BackgroundColor3 = Theme.Colors.Accent
	qualityFill.Parent = qualityBar
	Theme.Corner(qualityFill, 7)
	local qualityLabel = Theme.Text(panel, {
		Position = UDim2.fromOffset(0, 240),
		Size = UDim2.new(1, 0, 0, 22),
		TextSize = 15,
		TextColor3 = Theme.Colors.Muted,
		Text = "ฝีมือการเย็บ -",
	})

	local sewButton = Theme.Button(panel, "เย็บ!", "primary", UDim2.new(1, 0, 0, 74))
	sewButton.Position = UDim2.fromOffset(0, 300)
	sewButton.Font = Theme.Fonts.Title
	sewButton.TextSize = 34

	-- สถานะเกม
	local done = 0
	local scores: { number } = {}
	local position = 0
	local direction = 1
	local speed = BASE_SPEED
	local zone = 0.5
	local lastStitch = 0
	local finished = false

	local function newZone()
		local candidate = zone
		for _ = 1, 10 do
			candidate = 0.15 + math.random() * 0.7
			if math.abs(candidate - position) > 0.25 then
				break
			end
		end
		zone = candidate
		good.Position = UDim2.fromScale(zone, 0)
	end

	local function refresh()
		counter.Text = ("เข็มที่ %d / %d"):format(math.min(done + 1, stitches), stitches)
		local nextPoint = stitchPoints[math.min(done + 1, stitches)]
		needleIcon.Position = UDim2.fromScale(nextPoint.X, nextPoint.Y + 0.01)
		if #scores > 0 then
			local sum = 0
			for _, s in scores do
				sum += s
			end
			local average = sum / #scores
			qualityFill.Size = UDim2.fromScale(average, 1)
			qualityLabel.Text = ("ฝีมือการเย็บ %d%%"):format(math.round(average * 100))
		end
	end

	local function finishGame()
		finished = true
		unbindStitch()
		minigameActive = false
		local sum = 0
		for _, s in scores do
			sum += s
		end
		local quality = sum / math.max(#scores, 1)
		sewButton.Text = "กำลังส่งงาน..."
		Theme.SetButtonVariant(sewButton, "secondary")
		task.wait(0.6)
		if token ~= viewToken then
			return
		end
		local okCall, ok, message, result = invoke("Finish", quality)
		if token ~= viewToken then
			return
		end
		if not okCall then
			NotificationController:Show("เชื่อมต่อ server ไม่สำเร็จ ลองใหม่", "error")
			window:Close()
			return
		end
		NotificationController:Show(tostring(message), if ok then "success" else "error")
		if ok and type(result) == "table" then
			showResult(shirt, defectId, quality, result)
		else
			window:Close()
		end
	end

	local function stitch()
		if finished or token ~= viewToken or os.clock() - lastStitch < STITCH_COOLDOWN then
			return
		end
		lastStitch = os.clock()
		local distance = math.abs(position - zone)
		local score, text, color
		if distance <= PERFECT_WIDTH / 2 then
			score, text, color = 1, "เพอร์เฟกต์!", THREAD_COLORS.Perfect
		elseif distance <= GOOD_WIDTH / 2 then
			score, text, color = 0.7, "ดี!", THREAD_COLORS.Good
		else
			score, text, color = 0.25, "เบี้ยวนิดนึง", THREAD_COLORS.Off
		end
		done += 1
		table.insert(scores, score)
		-- ด้ายรูปตัว X คร่อมรอยขาด
		local point = stitchPoints[done]
		local half = 0.035
		line(fabric, point + Vector2.new(-half, -half), point + Vector2.new(half, half), 5, color, 5)
		line(fabric, point + Vector2.new(-half, half), point + Vector2.new(half, -half), 5, color, 5)
		markers[done].Visible = false
		feedback.Text = text
		feedback.TextColor3 = Theme.Ink(color)
		feedback.TextTransparency = 0
		TweenService:Create(feedback, TweenInfo.new(0.6), { TextTransparency = 0.6 }):Play()
		if done >= stitches then
			refresh()
			task.spawn(finishGame)
			return
		end
		speed += SPEED_STEP
		newZone()
		refresh()
	end

	sewButton.Activated:Connect(stitch)
	ContextActionService:BindActionAtPriority(STITCH_ACTION, function(_, state)
		if state == Enum.UserInputState.Begin then
			stitch()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 50, Enum.KeyCode.Space, Enum.KeyCode.ButtonA)

	newZone()
	refresh()
	local connection
	connection = RunService.RenderStepped:Connect(function(dt)
		if token ~= viewToken or finished then
			connection:Disconnect()
			return
		end
		position += direction * speed * dt
		if position >= 1 then
			position, direction = 1, -1
		elseif position <= 0 then
			position, direction = 0, 1
		end
		needle.Position = UDim2.fromScale(position, 0.5)
		needleIcon.Rotation = 20 + math.sin(os.clock() * 12) * 6
	end)
end

---------------------------------------------------------------------
-- หน้าเลือกงานซ่อม
---------------------------------------------------------------------

local function startJob(stationName: string, shirt, defectId: string)
	if busy then
		return
	end
	busy = true
	local okCall, ok, message, info = invoke("Start", stationName, shirt.Id, defectId)
	busy = false
	if not okCall then
		NotificationController:Show("เชื่อมต่อ server ไม่สำเร็จ ลองใหม่", "error")
		return
	end
	if not ok or type(info) ~= "table" then
		NotificationController:Show(tostring(message), "error")
		return
	end
	viewToken += 1
	runMinigame(shirt, defectId, info)
end

showMenu = function(stationName: string)
	viewToken += 1
	local token = viewToken
	currentStation = stationName
	minigameActive = false
	unbindStitch()
	clearBody()
	window.TitleLabel.Text = "ร้านเย็บผ้า · รับซ่อมเสื้อ"
	window.SubtitleLabel.Text = "ซ่อมรอยขาด / ผ้ายืด · ค่าซ่อมตามความแรร์และขนาดความเสียหาย"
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

	-- 1 ตำหนิ = 1 งาน
	local jobs = {}
	local shirts = {}
	for _, shirt in result.Shirts do
		if not shirt.OnDisplay then
			table.insert(shirts, shirt)
		end
	end
	ShirtCard.Sort(shirts)
	for _, shirt in shirts do
		for _, defectId in ShirtRules.SewDefects do
			if table.find(shirt.Defects or {}, defectId) then
				table.insert(jobs, { Shirt = shirt, Defect = defectId, Quote = ShirtRules.RepairQuote(shirt.Rarity, shirt.Condition) })
			end
		end
	end
	if #jobs == 0 then
		Theme.Text(window.Body, {
			Size = UDim2.new(1, 0, 0, 90),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Theme.Colors.Muted,
			TextSize = 18,
			Text = "✂️\nไม่มีเสื้อที่มีรอยขาดหรือผ้ายืดในคลัง\n(เสื้อที่แขวนขายอยู่ต้องเก็บกลับคลังก่อน)",
		})
		return
	end

	Theme.Text(window.Body, {
		Size = UDim2.new(1, 0, 0, 24),
		TextSize = 15,
		TextColor3 = Theme.Colors.Muted,
		Text = ("แตะเสื้อที่จะซ่อม · เงินคุณ %s"):format(ShirtCard.FormatMoney(player:GetAttribute("Money") or 0)),
	})
	local holder = Instance.new("Frame")
	holder.Position = UDim2.fromOffset(0, 30)
	holder.Size = UDim2.new(1, 0, 1, -30)
	holder.BackgroundTransparency = 1
	holder.Parent = window.Body
	local scroll = Theme.Scroll(holder)
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(ShirtCard.Size.X, ShirtCard.Size.Y + 52)
	grid.CellPadding = UDim2.fromOffset(10, 10)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = scroll
	Theme.Padding(scroll, 4)

	for index, job in jobs do
		local cell = Instance.new("Frame")
		cell.BackgroundTransparency = 1
		cell.LayoutOrder = index
		cell.Parent = scroll
		local card = ShirtCard.Create(job.Shirt)
		card.Size = UDim2.new(1, 0, 0, ShirtCard.Size.Y)
		card.Parent = cell
		local tag = Theme.Text(cell, {
			Position = UDim2.fromOffset(0, ShirtCard.Size.Y + 6),
			Size = UDim2.new(1, 0, 0, 44),
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.Colors.PanelLight,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextWrapped = true,
			TextSize = 14,
			Font = Theme.Fonts.Bold,
			Text = ("%s · %s\nค่าซ่อม %s"):format(ShirtRules.Defects[job.Defect].Name, job.Quote.LevelName, ShirtCard.FormatMoney(job.Quote.Price)),
			TextColor3 = if job.Quote.Level == 3 then Theme.Colors.Danger elseif job.Quote.Level == 2 then Theme.Colors.AccentDark else Theme.Colors.Text,
		})
		Theme.Corner(tag, 8)
		local click = Instance.new("TextButton")
		click.Size = UDim2.fromScale(1, 1)
		click.BackgroundTransparency = 1
		click.Text = ""
		click.ZIndex = 5
		click.Parent = cell
		Theme.AttachHover(click)
		click.Activated:Connect(function()
			if token == viewToken then
				startJob(stationName, job.Shirt, job.Defect)
			end
		end)
	end
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

function SewController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "SewGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 12
	gui.Parent = player:WaitForChild("PlayerGui")

	window = Theme.Window(gui, {
		Name = "SewWindow",
		Title = "ร้านเย็บผ้า",
		Glyph = "Scissors",
		GlyphColor = Color3.fromRGB(200, 76, 104),
		MaxSize = Vector2.new(884, 580),
	})
	window.Closed:Connect(function()
		if minigameActive then
			minigameActive = false
			task.spawn(invoke, "Cancel")
			NotificationController:Show("ยกเลิกการซ่อม (ไม่เสียเงิน)", "info")
		end
		unbindStitch()
		currentStation = nil
		viewToken += 1
		clearBody()
	end)

	local openRemote = Remotes:WaitForChild("OpenSewMenu") :: RemoteEvent
	openRemote.OnClientEvent:Connect(function(stationName)
		if type(stationName) == "string" then
			task.spawn(showMenu, stationName)
		end
	end)

	CollectionService:GetInstanceAddedSignal(TAG):Connect(registerStation)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(model)
		stations[model :: Model] = nil
	end)
	for _, model in CollectionService:GetTagged(TAG) do
		registerStation(model)
	end

	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		for model, station in stations do
			if model.Parent then
				updateStation(station, dt, now)
			else
				stations[model] = nil
			end
		end
	end)
end

return SewController
