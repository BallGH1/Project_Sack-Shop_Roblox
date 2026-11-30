-- DecorController: โหมดตกแต่งร้าน (ปุ่ม "ตกแต่ง" แถบซ้าย หรือกด B)
--
--   แผงด้านขวา         : แท็บหมวด + รายการของ (พับ/กางหมวดได้) → เลือกของ → เข้าโหมดวาง
--   โหมดวาง           : เงาของตามเมาส์ (เขียว = วางได้ / แดง = วางไม่ได้)
--                       คลิกซ้าย = วาง · R = หมุน (ของวางพื้น) · Q = ยกเลิก
--   คลิกของที่วางแล้ว   : ย้าย / ขายคืน · คลิกผนัง/ประตู/หน้าต่าง : ทุบ
--   หมวด "ก่อสร้าง"     : ซื้อที่ดิน / ลากผนัง / ประตู / หน้าต่าง (Controllers/BuildController)
--
-- client แค่แสดงผล + ส่งตำแหน่ง ส่วนการตัดสิน (เงิน, อยู่ในร้าน, ทับของอื่น) ทำซ้ำบน server เสมอ

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local Furniture = require(Shared.Config:WaitForChild("Furniture"))
local UIIcons = require(Shared.Config:WaitForChild("UIIcons"))
local FurnitureBuilder = require(Shared:WaitForChild("Building"):WaitForChild("FurnitureBuilder"))
local PlacementRules = require(Shared.Building:WaitForChild("PlacementRules"))
local ShopGrid = require(Shared.Building:WaitForChild("ShopGrid"))
local StructureBuilder = require(Shared.Building:WaitForChild("StructureBuilder"))
local BuildConfig = require(Shared.Config:WaitForChild("BuildConfig"))
local BuildController = require(script.Parent:WaitForChild("BuildController"))
local ShopView = require(script.Parent:WaitForChild("ShopView"))
local PathCheck = require(Shared.Building:WaitForChild("PathCheck"))
local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))
local HudController = require(script.Parent:WaitForChild("HudController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local DECOR = GameConfig.Decor

local DecorController = {}

local player = Players.LocalPlayer

type Placing = {
	Def: any,
	Ghost: Model,
	Highlight: Highlight,
	Rot: number,
	MoveId: string?,
	Original: Model?,
	Payload: any,
	Valid: boolean,
	Busy: boolean,
	PathModel: Model, -- โมเดลจริง (ชนได้ ไม่ได้วาง) ไว้ตรวจทางเดินลูกค้า
	PathKey: string,
	PathOk: boolean,
}

local gui: ScreenGui
local dock: Frame
local countLabel: TextLabel
local hintBar: Frame
local hintStatus: TextLabel
local hintControls: TextLabel
local moveButton: TextButton
local contextPanel: Frame
local contextTitle: TextLabel
local removeButton: TextButton
local priceLabels: { [string]: TextLabel } = {}
local setHudActive: (boolean) -> ()

local decorMode = false
local placing: Placing? = nil
local selected: { Model: Model, Id: string, Def: any, Box: SelectionBox, IsWall: boolean }? = nil
local renderConnection: RBXScriptConnection? = nil
local cutaway = true -- โหมดตกแต่ง: ผนังร้านตัวเองโปร่ง หลังคาซ่อน (ShopView)
local cutawayButton: TextButton
local WALL_FADE = 0.6
local removeConfirmUntil = 0

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function getMyPlot(): Model?
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, plot in plots:GetChildren() do
		if plot:GetAttribute("OwnerUserId") == player.UserId then
			return plot
		end
	end
	return nil
end

local function furnitureCount(plot: Model?): number
	local folder = plot and plot:FindFirstChild("Furniture")
	return if folder then #folder:GetChildren() else 0
end

local function money(): number
	return player:GetAttribute("Money") or 0
end

local function updateCount()
	if countLabel then
		countLabel.Text = ("วางแล้ว %d / %d ชิ้น"):format(furnitureCount(getMyPlot()), DECOR.MaxFurniture)
	end
end

local function updatePriceColors()
	for id, label in priceLabels do
		local def = Furniture.Get(id)
		label.BackgroundColor3 = if def and money() >= def.Price then Theme.Colors.Success else Theme.Colors.Danger
	end
end

local function invoke(...): (boolean, string)
	local remote = Remotes:WaitForChild("DecorAction") :: RemoteFunction
	local okCall, ok, message = pcall(remote.InvokeServer, remote, ...)
	if not okCall then
		return false, "เชื่อมต่อ server ไม่สำเร็จ ลองใหม่"
	end
	return ok == true, tostring(message)
end

local function mouseRay(): Ray
	local position = UserInputService:GetMouseLocation()
	return workspace.CurrentCamera:ViewportPointToRay(position.X, position.Y)
end

local function setModelFaded(model: Model?, faded: boolean)
	if not model then
		return
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = if faded then 0.75 else 0
		end
	end
end

---------------------------------------------------------------------
-- โหมดวาง
---------------------------------------------------------------------

local function makeGhost(def): (Model, Highlight)
	local ghost = FurnitureBuilder.Build(def)
	ghost.Name = "DecorGhost"
	for _, d in ghost:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			if d.Transparency < 1 then
				d.Transparency = math.max(d.Transparency, 0.35)
			end
		elseif d:IsA("Light") then
			d.Enabled = false
		end
	end
	local highlight = Instance.new("Highlight")
	highlight.FillTransparency = 0.65
	highlight.OutlineTransparency = 0
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Adornee = ghost
	highlight.Parent = ghost
	ghost.Parent = workspace
	return ghost, highlight
end

-- จุดที่เมาส์ชี้บนระนาบพื้นในร้าน (local ของแปลง)
local function mouseOnFloor(plot: Model): Vector3?
	local frame = ShopGrid.GetFrame(plot)
	if not frame then
		return nil
	end
	local ray = mouseRay()
	local origin = frame:PointToObjectSpace(ray.Origin)
	local direction = frame:VectorToObjectSpace(ray.Direction)
	if direction.Y >= -1e-4 then
		return nil
	end
	local t = (BuildConfig.FloorTop - origin.Y) / direction.Y
	if t < 0 or t > 2000 then
		return nil
	end
	return origin + direction * t
end

-- คำนวณตำแหน่งจากเมาส์ คืน (CFrame, payload) หรือ nil
local function computePlacement(plot: Model, def, rot: number): (CFrame?, any)
	if def.Surface == "Floor" then
		local point = mouseOnFloor(plot)
		if not point then
			return nil
		end
		local payload = { X = PlacementRules.Snap(point.X), Z = PlacementRules.Snap(point.Z), Rot = rot }
		return PlacementRules.FloorCFrame(plot, def, payload.X, payload.Z, rot), payload
	end

	-- ติดผนัง: ยิงหาผนังเต็มของร้าน แล้วดูว่าชี้ฝั่งไหน
	local walls = plot:FindFirstChild("Walls")
	if not walls then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { walls }
	local ray = mouseRay()
	local result = workspace:Raycast(ray.Origin, ray.Direction * 600, params)
	if not result then
		return nil
	end
	local segment: Instance = result.Instance
	while segment.Parent and segment.Parent ~= walls do
		segment = segment.Parent
	end
	if segment.Parent ~= walls or segment:GetAttribute("Kind") ~= "Wall" then
		return nil
	end
	local key = segment.Name
	local front = PlacementRules.WallFaceFrame(plot, key, -1)
	if not front then
		return nil
	end
	local side = if front:PointToObjectSpace(result.Position).Z < 0 then -1 else 1
	local face = PlacementRules.WallFaceFrame(plot, key, side) :: CFrame
	local localPos = face:PointToObjectSpace(result.Position)
	-- ดันให้อยู่ในขอบผนัง จะได้เลื่อนไปชิดมุมง่าย
	local maxU = ShopGrid.Cell / 2 - BuildConfig.PostSize / 2 - def.Size.X / 2
	local u = math.clamp(localPos.X, -maxU, maxU)
	local v = math.clamp(localPos.Y, 0.3 + def.Size.Y / 2, BuildConfig.WallHeight - 0.2 - def.Size.Y / 2)
	local payload = { Wall = key, Side = side, U = PlacementRules.Snap(u), V = PlacementRules.Snap(v) }
	return PlacementRules.WallCFrame(plot, def, key, side, payload.U, payload.V), payload
end

local function setHint(text: string, ok: boolean)
	hintStatus.Text = text
	hintStatus.TextColor3 = if ok then Theme.Colors.Success else Theme.Colors.Danger
end

local function updatePlacing()
	local state = placing
	if not state then
		return
	end
	local plot = getMyPlot()
	if not plot then
		return
	end
	local cframe, payload = computePlacement(plot, state.Def, state.Rot)
	if not cframe then
		state.Ghost:PivotTo(CFrame.new(0, -500, 0))
		state.Valid = false
		setHint(if state.Def.Surface == "Floor" then "ชี้เมาส์ไปที่พื้นในร้านของคุณ" else "ชี้เมาส์ไปที่ผนังในร้านของคุณ", false)
		return
	end
	state.Ghost:PivotTo(cframe)
	state.Payload = payload

	local ok, reason = PlacementRules.Validate(plot, state.Def, payload, cframe, state.Original)
	if ok then
		-- ลูกค้ายังเดินไปเคาน์เตอร์ได้ไหม (ตรวจใหม่เฉพาะตอนตำแหน่งเปลี่ยน)
		local key = ("%s|%s|%s|%s|%s"):format(tostring(payload.X or payload.Wall), tostring(payload.Z or payload.Side), tostring(payload.Rot or payload.U), tostring(payload.V), tostring(furnitureCount(plot)))
		if key ~= state.PathKey then
			state.PathKey = key
			state.PathModel:PivotTo(cframe)
			state.PathOk = PathCheck.Allows(plot, {
				Add = { state.PathModel },
				Ignore = if state.Original then { state.Original } else nil,
				Counter = if state.Def.Role == "Counter" then state.PathModel else nil,
			})
		end
		if not state.PathOk then
			ok, reason = false, PathCheck.BlockedMessage
		end
	end
	if ok and not state.MoveId then
		if money() < state.Def.Price then
			ok, reason = false, "เงินไม่พอ (" .. Theme.FormatMoney(state.Def.Price) .. ")"
		elseif furnitureCount(plot) >= DECOR.MaxFurniture then
			ok, reason = false, ("วางครบ %d ชิ้นแล้ว"):format(DECOR.MaxFurniture)
		end
	end
	state.Valid = ok
	state.Highlight.FillColor = if ok then Theme.Colors.Success else Theme.Colors.Danger
	state.Highlight.OutlineColor = state.Highlight.FillColor
	if ok then
		setHint(if state.MoveId then "ย้ายมาตรงนี้ได้" else "วางได้ · " .. Theme.FormatMoney(state.Def.Price), true)
	else
		setHint("วางไม่ได้: " .. (reason or "ตำแหน่งนี้"), false)
	end
end

local function stopPlacing()
	local state = placing
	if not state then
		return
	end
	placing = nil
	state.Ghost:Destroy()
	state.PathModel:Destroy()
	setModelFaded(state.Original, false)
	hintBar.Visible = false
	dock.Visible = decorMode
end

local function startPlacing(def, moveId: string?, original: Model?)
	stopPlacing()
	local ghost, highlight = makeGhost(def)
	placing = {
		Def = def,
		Ghost = ghost,
		Highlight = highlight,
		Rot = 0,
		MoveId = moveId,
		Original = original,
		Payload = nil,
		Valid = false,
		Busy = false,
		PathModel = FurnitureBuilder.Build(def),
		PathKey = "",
		PathOk = true,
	}
	setModelFaded(original, true)
	dock.Visible = false
	contextPanel.Visible = false
	hintBar.Visible = true
	local rotateButton = hintBar:FindFirstChild("Rotate", true) :: TextButton
	rotateButton.Visible = def.Surface == "Floor"
	hintControls.Text = if def.Surface == "Floor" then "คลิกซ้าย: วาง   ·   R: หมุน   ·   Q: ยกเลิก" else "คลิกซ้าย: วาง   ·   Q: ยกเลิก"
end

local function confirmPlacement()
	local state = placing
	if not state or not state.Valid or state.Busy or not state.Payload then
		return
	end
	state.Busy = true
	local ok, message
	if state.MoveId then
		ok, message = invoke("Move", state.MoveId, state.Payload)
	else
		ok, message = invoke("Place", state.Def.Id, state.Payload)
	end
	state.Busy = false
	NotificationController:Show(message, if ok then "success" else "error")
	if ok and placing == state then
		stopPlacing()
		task.delay(0.2, updateCount)
	end
end

---------------------------------------------------------------------
-- เลือกของที่วางแล้ว (ย้าย / ขายคืน)
---------------------------------------------------------------------

local function clearSelection()
	if selected then
		selected.Box:Destroy()
		selected = nil
	end
	contextPanel.Visible = false
end

local function showSelection(model: Model, id: string, def: any, isWall: boolean, title: string, refund: number, removable: boolean, movable: boolean)
	local box = Instance.new("SelectionBox")
	box.Adornee = model
	box.Color3 = Theme.Colors.Accent
	box.LineThickness = 0.06
	box.SurfaceTransparency = 0.85
	box.SurfaceColor3 = Theme.Colors.Accent
	box.Parent = gui
	selected = { Model = model, Id = id, Def = def, Box = box, IsWall = isWall }

	contextTitle.Text = title
	local verb = if isWall then "ทุบ" else "ขายคืน"
	removeButton.Text = if refund > 0 then verb .. " " .. Theme.FormatMoney(refund) elseif isWall then "ทุบ (ของฟรี)" else "เก็บออก (ของฟรี)"
	removeButton.Visible = removable
	moveButton.Visible = movable
	Theme.SetButtonVariant(removeButton, "danger")
	removeConfirmUntil = 0
	contextPanel.Visible = true
end

local function selectModel(model: Model)
	clearSelection()
	local def = Furniture.Get(model:GetAttribute("FurnitureType") or "")
	local id = model:GetAttribute("FurnitureId")
	if not def or not id then
		return
	end
	local refund = model:GetAttribute("Refund")
	if typeof(refund) ~= "number" then
		refund = math.floor(def.Price * DECOR.RefundRate)
	end
	showSelection(model, id, def, false, def.Icon .. "  " .. def.DisplayName, refund, not def.Fixed, true)
end

local function selectWall(model: Model)
	clearSelection()
	local item = BuildConfig.Get(model:GetAttribute("Kind"))
	if not item then
		return
	end
	local refund = model:GetAttribute("Refund")
	showSelection(model, model.Name, item, true, item.Icon .. "  " .. item.DisplayName, if typeof(refund) == "number" then refund else 0, true, false)
end

local function trySelectUnderMouse()
	local plot = getMyPlot()
	if not plot then
		return
	end
	-- ของตกแต่งก่อน (ผนังโปร่งอยู่ คลิกโดนของหลังผนังได้) ไม่เจอค่อยหาผนัง
	local ray = mouseRay()
	local result: RaycastResult? = nil
	for _, name in { "Furniture", "Walls" } do
		local folder = plot:FindFirstChild(name)
		if folder and not result then
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Include
			params.FilterDescendantsInstances = { folder }
			result = workspace:Raycast(ray.Origin, ray.Direction * 600, params)
		end
	end
	if not result then
		clearSelection()
		return
	end
	local instance: Instance = result.Instance
	while instance.Parent and instance.Parent.Parent ~= plot do
		instance = instance.Parent
	end
	local folder = instance.Parent
	if not (folder and instance:IsA("Model")) then
		clearSelection()
	elseif folder.Name == "Walls" then
		selectWall(instance)
	else
		selectModel(instance)
	end
end

---------------------------------------------------------------------
-- เปิด/ปิดโหมดตกแต่ง
---------------------------------------------------------------------

local function applyView()
	if decorMode then
		ShopView.Apply(getMyPlot(), if cutaway then WALL_FADE else 0, if cutaway then 1 else 0)
	else
		ShopView.Clear()
	end
	if cutawayButton then
		cutawayButton.Text = if cutaway then "👁 ผนังโปร่ง: เปิด" else "👁 ผนังโปร่ง: ปิด"
		Theme.SetButtonVariant(cutawayButton, if cutaway then "primary" else "secondary")
	end
end

-- เข้าโหมดตกแต่งตอนกล้องอยู่ใกล้ตัวละคร → ถอยกล้องออกให้เห็นทั้งร้าน
local MIN_DECOR_ZOOM = 32
local function zoomOut()
	local camera = workspace.CurrentCamera
	if camera.CameraType ~= Enum.CameraType.Custom then
		return
	end
	if (camera.CFrame.Position - camera.Focus.Position).Magnitude >= MIN_DECOR_ZOOM then
		return
	end
	local oldMin = player.CameraMinZoomDistance
	player.CameraMinZoomDistance = MIN_DECOR_ZOOM
	task.delay(0.1, function()
		player.CameraMinZoomDistance = oldMin
	end)
end

local function setDecorMode(on: boolean)
	if decorMode == on then
		return
	end
	decorMode = on
	applyView()
	if on then
		Theme.CloseAllWindows()
		zoomOut()
		updateCount()
		updatePriceColors()
		dock.Visible = true
		renderConnection = RunService.RenderStepped:Connect(function()
			updatePlacing()
			BuildController.Update()
		end)
	else
		BuildController.Stop()
		stopPlacing()
		clearSelection()
		dock.Visible = false
		if renderConnection then
			renderConnection:Disconnect()
			renderConnection = nil
		end
	end
	setHudActive(on)
end

---------------------------------------------------------------------
-- UI
---------------------------------------------------------------------

local function makePreview(def, parent: GuiObject, size: UDim2, position: UDim2, model: Model?, extent: Vector3?)
	local viewport = Instance.new("ViewportFrame")
	viewport.Size = size
	viewport.Position = position
	viewport.BackgroundColor3 = Color3.fromRGB(70, 128, 214)
	viewport.Ambient = Color3.fromRGB(200, 195, 190)
	viewport.LightColor = Color3.fromRGB(255, 244, 228)
	viewport.LightDirection = Vector3.new(-1, -1.5, 1)
	viewport.Parent = parent
	Theme.Corner(viewport, 10)
	Theme.Gradient(viewport, Color3.fromRGB(255, 255, 255), Color3.fromRGB(150, 170, 210))

	local shown = model or FurnitureBuilder.Build(def)
	shown.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = 35
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	local size = extent or def.Size
	local center = if model then shown:GetBoundingBox().Position else Vector3.zero
	local radius = size.Magnitude / 2
	local distance = radius / math.tan(math.rad(17.5)) * 1.0
	local direction = Vector3.new(0.55, 0.3, -1).Unit -- มองจากด้านหน้า (-Z) เฉียง ๆ
	camera.CFrame = CFrame.lookAt(center + direction * distance, center)
end

local PANEL_WIDTH = 610
local PANEL_HEIGHT = 640
local HUD_WIDTH = 230 -- ความกว้างปุ่มด้านซ้าย (ก่อนย่อ) ห้ามแผงทับ
local panelCollapsed = false
local dockScale = 1
local sections: { [string]: { Header: TextButton, Content: Frame, Arrow: TextLabel, Open: boolean } } = {}
local categoryTabs: { [string]: UIStroke } = {}
local currentCategory = "All"
local collapseHandle: TextButton

local function setSectionOpen(id: string, open: boolean)
	local section = sections[id]
	if section then
		section.Open = open
		section.Content.Visible = open
		section.Arrow.Text = if open then "▼" else "▶"
	end
end

local function selectCategory(id: string)
	currentCategory = id
	for tabId, stroke in categoryTabs do
		stroke.Color = if tabId == id then Color3.new(1, 1, 1) else Color3.fromRGB(42, 29, 20)
		stroke.Thickness = if tabId == id then 4 else 3
	end
	for sectionId, section in sections do
		local visible = id == "All" or id == sectionId
		section.Header.Visible = visible
		section.Content.Visible = visible and section.Open
	end
end

local function dockPosition(collapsed: boolean): UDim2
	-- พับแล้วเลื่อนออกนอกจอพอดีความกว้างจริง (หลังย่อ) ให้ปุ่ม < ยังโผล่อยู่
	return if collapsed then UDim2.new(1, PANEL_WIDTH * dockScale, 0.5, 0) else UDim2.new(1, -16, 0.5, 0)
end

local function setPanelCollapsed(collapsed: boolean)
	panelCollapsed = collapsed
	TweenService:Create(dock, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = dockPosition(collapsed),
	}):Play()
	collapseHandle.Text = if collapsed then "<" else ">"
end

local function makeItemCard(def, parent: Instance)
	local card = Instance.new("TextButton")
	card.Name = def.Id
	card.AutoButtonColor = false
	card.Text = ""
	card.BackgroundColor3 = Theme.Colors.PanelLight
	card.Parent = parent
	Theme.Corner(card, 14)
	Theme.Stroke(card, Theme.Colors.Stroke, 2)
	Theme.AttachHover(card)

	makePreview(def, card, UDim2.new(1, -12, 0, 118), UDim2.fromOffset(6, 6))

	-- ป้ายราคา (เขียว = ซื้อได้ / แดง = เงินไม่พอ)
	local price = Theme.Text(card, {
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 30),
		Position = UDim2.fromOffset(12, 12),
		BackgroundTransparency = 0,
		BackgroundColor3 = Theme.Colors.Success,
		Font = Theme.Fonts.Title,
		TextSize = 18,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.5,
		Text = Theme.FormatMoney(def.Price),
	})
	price.ZIndex = 3
	Theme.Corner(price, 15)
	Theme.Padding(price, 0, 10)
	Theme.Stroke(price, Color3.new(1, 1, 1), 2)
	priceLabels[def.Id] = price

	Theme.Text(card, {
		Position = UDim2.fromOffset(10, 130),
		Size = UDim2.new(1, -20, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 17,
		Text = def.DisplayName,
	})
	local badges = Instance.new("Frame")
	badges.Position = UDim2.fromOffset(10, 158)
	badges.Size = UDim2.new(1, -20, 0, 20)
	badges.BackgroundTransparency = 1
	badges.Parent = card
	local badgeRow = Instance.new("UIListLayout")
	badgeRow.FillDirection = Enum.FillDirection.Horizontal
	badgeRow.HorizontalAlignment = Enum.HorizontalAlignment.Center
	badgeRow.Padding = UDim.new(0, 4)
	badgeRow.SortOrder = Enum.SortOrder.LayoutOrder
	badgeRow.Parent = badges
	Theme.Badge(badges, if def.Surface == "Floor" then "วางพื้น" else "ติดผนัง", Color3.fromRGB(90, 110, 150)).LayoutOrder = 1
	if def.Slots > 0 then
		Theme.Badge(badges, def.Slots .. " ช่อง", Color3.fromRGB(110, 90, 70)).LayoutOrder = 2
	elseif def.Role == "Counter" then
		Theme.Badge(badges, "จ่ายเงิน", Color3.fromRGB(150, 80, 180)).LayoutOrder = 2
	elseif def.Role == "Washer" then
		Theme.Badge(badges, ("ซัก %d ตัว · %ds"):format(def.Capacity or 1, def.Duration or 60), Color3.fromRGB(50, 130, 180)).LayoutOrder = 2
	end
	if def.PriceBonus > 0 then
		Theme.Badge(badges, ("+%d%%"):format(math.floor(def.PriceBonus * 100 + 0.5)), Color3.fromRGB(60, 140, 80)).LayoutOrder = 3
	end
	Theme.Text(card, {
		Position = UDim2.fromOffset(10, 182),
		Size = UDim2.new(1, -20, 0, 32),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Font = Theme.Fonts.Body,
		TextSize = 12,
		TextColor3 = Theme.Colors.Muted,
		Text = def.Description,
	})

	card.Activated:Connect(function()
		clearSelection()
		BuildController.Stop()
		startPlacing(def)
	end)
end

-- การ์ดของในหมวดก่อสร้าง (ที่ดิน / ผนัง / ประตู / หน้าต่าง)
local function makeBuildCard(item, parent: Instance)
	local card = Instance.new("TextButton")
	card.Name = item.Id
	card.AutoButtonColor = false
	card.Text = ""
	card.BackgroundColor3 = Theme.Colors.PanelLight
	card.Parent = parent
	Theme.Corner(card, 14)
	Theme.Stroke(card, Theme.Colors.Stroke, 2)
	Theme.AttachHover(card)

	local model = StructureBuilder.BuildPreview(item.Kind)
	local _, extent = model:GetBoundingBox()
	makePreview(item, card, UDim2.new(1, -12, 0, 118), UDim2.fromOffset(6, 6), model, extent)

	local price = Theme.Text(card, {
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 30),
		Position = UDim2.fromOffset(12, 12),
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.fromRGB(90, 110, 150),
		Font = Theme.Fonts.Title,
		TextSize = 18,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.5,
		Text = if item.Kind == "Land" or item.Kind == "Paint" then "เริ่ม " .. Theme.FormatMoney(item.Price) else Theme.FormatMoney(item.Price) .. "/ช่อง",
	})
	price.ZIndex = 3
	Theme.Corner(price, 15)
	Theme.Padding(price, 0, 10)
	Theme.Stroke(price, Color3.new(1, 1, 1), 2)

	Theme.Text(card, {
		Position = UDim2.fromOffset(10, 130),
		Size = UDim2.new(1, -20, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 17,
		Text = item.Icon .. " " .. item.DisplayName,
	})
	Theme.Text(card, {
		Position = UDim2.fromOffset(10, 160),
		Size = UDim2.new(1, -20, 0, 50),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Font = Theme.Fonts.Body,
		TextSize = 13,
		TextColor3 = Theme.Colors.Muted,
		Text = item.Description,
	})

	card.Activated:Connect(function()
		clearSelection()
		stopPlacing()
		dock.Visible = false
		BuildController.Start(item, {
			SetHint = setHint,
			Open = function(controls: string)
				hintControls.Text = controls
				local rotateButton = hintBar:FindFirstChild("Rotate", true) :: TextButton
				rotateButton.Visible = false
				hintBar.Visible = true
			end,
			Close = function()
				hintBar.Visible = false
				dock.Visible = decorMode
			end,
		})
	end)
end

local function buildDock()
	-- แผงตกแต่งด้านขวาของจอ: แท็บหมวด (ซ้าย) + รายการของแบ่งหมวด (ขวา)
	dock = Instance.new("Frame")
	dock.Name = "DecorPanel"
	dock.AnchorPoint = Vector2.new(1, 0.5)
	dock.Position = UDim2.new(1, -16, 0.5, 0)
	dock.Size = UDim2.fromOffset(PANEL_WIDTH, PANEL_HEIGHT)
	dock.BackgroundColor3 = Theme.Colors.Panel
	dock.Visible = false
	dock.Parent = gui
	Theme.Corner(dock, 20)
	Theme.Stroke(dock, Theme.Colors.Stroke, 3)
	-- ย่อทั้งแผงให้พอดีความสูงจอ และไม่ทับปุ่มด้านซ้าย
	Theme.AutoScale(dock, function(v)
		local hud = HUD_WIDTH * Theme.BaseScale(v)
		dockScale = math.clamp(math.min(1, v.Y * 0.88 / PANEL_HEIGHT, (v.X - hud - 16 - 56) / PANEL_WIDTH), 0.4, 1)
		dock.Position = dockPosition(panelCollapsed)
		return dockScale
	end)

	-- ปุ่มพับแผงเก็บด้านข้าง
	collapseHandle = Theme.Button(dock, ">", "secondary", UDim2.fromOffset(40, 76))
	collapseHandle.AnchorPoint = Vector2.new(1, 0.5)
	collapseHandle.Position = UDim2.new(0, -6, 0.5, 0)
	collapseHandle.Font = Theme.Fonts.Title
	collapseHandle.TextSize = 26
	collapseHandle.Activated:Connect(function()
		setPanelCollapsed(not panelCollapsed)
	end)

	-- แท็บหมวด
	local sidebar = Instance.new("Frame")
	sidebar.Position = UDim2.fromOffset(12, 12)
	sidebar.Size = UDim2.new(0, 112, 1, -24)
	sidebar.BackgroundTransparency = 1
	sidebar.Parent = dock
	local sideLayout = Instance.new("UIListLayout")
	sideLayout.Padding = UDim.new(0, 10)
	sideLayout.SortOrder = Enum.SortOrder.LayoutOrder
	sideLayout.Parent = sidebar

	-- แท็บสูงเท่ากันทุกอัน ให้พอดีความสูงแผงเมื่อมีหมวดเพิ่ม
	local tabCount = #Furniture.Categories + 1
	local tabHeight = math.min(98, math.floor((PANEL_HEIGHT - 24 - 10 * (tabCount - 1)) / tabCount))
	local function addTab(order: number, id: string, label: string, icon, color: Color3)
		local tab = Instance.new("TextButton")
		tab.LayoutOrder = order
		tab.AutoButtonColor = false
		tab.Text = ""
		tab.Size = UDim2.fromOffset(112, tabHeight)
		tab.BackgroundColor3 = color
		tab.Parent = sidebar
		Theme.Corner(tab, 16)
		local stroke = Theme.Stroke(tab, Color3.fromRGB(42, 29, 20), 3)
		Theme.AttachHover(tab)
		categoryTabs[id] = stroke
		Theme.Icon(tab, icon, UDim2.fromOffset(58, 58), UDim2.new(0.5, -29, 0, 8))
		Theme.Text(tab, {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -6),
			Size = UDim2.new(1, -6, 0, 22),
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = Theme.Fonts.Title,
			TextSize = 16,
			TextColor3 = Color3.new(1, 1, 1),
			TextStrokeColor3 = Color3.fromRGB(42, 29, 20),
			TextStrokeTransparency = 0.1,
			Text = label,
		})
		tab.Activated:Connect(function()
			selectCategory(id)
		end)
	end
	addTab(0, "All", "ทั้งหมด", UIIcons.Decor, Color3.fromRGB(150, 110, 80))
	for index, category in Furniture.Categories do
		addTab(index, category.Id, category.DisplayName, UIIcons[category.IconKey], category.Color)
	end

	-- เนื้อหาด้านขวา
	local content = Instance.new("Frame")
	content.Position = UDim2.fromOffset(136, 12)
	content.Size = UDim2.new(1, -148, 1, -24)
	content.BackgroundTransparency = 1
	content.Parent = dock

	local topBar = Instance.new("Frame")
	topBar.Size = UDim2.new(1, 0, 0, 40)
	topBar.BackgroundTransparency = 1
	topBar.Parent = content
	local expandAll = Theme.Button(topBar, "กางทั้งหมด", "secondary", UDim2.fromOffset(110, 36))
	expandAll.TextSize = 15
	expandAll.Activated:Connect(function()
		for id in sections do
			setSectionOpen(id, true)
		end
		selectCategory(currentCategory)
	end)
	local closeAll = Theme.Button(topBar, "พับทั้งหมด", "secondary", UDim2.fromOffset(110, 36))
	closeAll.Position = UDim2.fromOffset(118, 0)
	closeAll.TextSize = 15
	closeAll.Activated:Connect(function()
		for id in sections do
			setSectionOpen(id, false)
		end
	end)
	cutawayButton = Theme.Button(topBar, "", "primary", UDim2.fromOffset(170, 36))
	cutawayButton.Position = UDim2.fromOffset(236, 0)
	cutawayButton.TextSize = 15
	cutawayButton.Activated:Connect(function()
		cutaway = not cutaway
		applyView()
	end)
	local close = Theme.Button(topBar, "X", "danger", UDim2.fromOffset(40, 40))
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, 0, 0, -2)
	close.Font = Theme.Fonts.Title
	close.TextSize = 20
	close.Activated:Connect(function()
		setDecorMode(false)
	end)

	countLabel = Theme.Text(content, {
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 0, 20),
		TextSize = 14,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = "",
	})

	local scrollHolder = Instance.new("Frame")
	scrollHolder.Position = UDim2.fromOffset(0, 72)
	scrollHolder.Size = UDim2.new(1, 0, 1, -72)
	scrollHolder.BackgroundTransparency = 1
	scrollHolder.Parent = content
	local scroll = Theme.Scroll(scrollHolder)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 8)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = scroll
	Theme.Padding(scroll, 2, 4)

	for index, category in Furniture.Categories do
		local items = {}
		if category.Id == "Build" then
			items = BuildConfig.Items
		else
			for _, def in Furniture.List do
				if def.Category == category.Id and not def.Hidden then
					table.insert(items, def)
				end
			end
		end

		local header = Instance.new("TextButton")
		header.LayoutOrder = index * 2
		header.AutoButtonColor = false
		header.Text = ""
		header.Size = UDim2.new(1, -8, 0, 40)
		header.BackgroundColor3 = Theme.Colors.PanelLighter
		header.Parent = scroll
		Theme.Corner(header, 10)
		local arrow = Theme.Text(header, {
			Position = UDim2.fromOffset(12, 0),
			Size = UDim2.fromOffset(20, 40),
			Font = Theme.Fonts.Title,
			TextSize = 14,
			TextColor3 = Theme.Colors.Accent,
			Text = "▼",
		})
		Theme.Text(header, {
			Position = UDim2.fromOffset(36, 0),
			Size = UDim2.new(1, -100, 1, 0),
			Font = Theme.Fonts.Title,
			TextSize = 18,
			Text = category.DisplayName,
		})
		local count = Theme.Text(header, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0.5, 0),
			Size = UDim2.fromOffset(40, 26),
			BackgroundTransparency = 0,
			BackgroundColor3 = Theme.Colors.Backdrop,
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = Theme.Fonts.Title,
			TextSize = 15,
			Text = tostring(#items),
		})
		Theme.Corner(count, 13)

		local body = Instance.new("Frame")
		body.LayoutOrder = index * 2 + 1
		body.Size = UDim2.new(1, -8, 0, 0)
		body.AutomaticSize = Enum.AutomaticSize.Y
		body.BackgroundTransparency = 1
		body.Parent = scroll
		local grid = Instance.new("UIGridLayout")
		grid.CellSize = UDim2.fromOffset(204, 222)
		grid.CellPadding = UDim2.fromOffset(10, 10)
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = body
		for _, def in items do
			if category.Id == "Build" then
				makeBuildCard(def, body)
			else
				makeItemCard(def, body)
			end
		end

		sections[category.Id] = { Header = header, Content = body, Arrow = arrow, Open = true }
		header.Activated:Connect(function()
			setSectionOpen(category.Id, not sections[category.Id].Open)
		end)
	end

	Theme.Text(scroll, {
		LayoutOrder = 999,
		Size = UDim2.new(1, -8, 0, 40),
		TextWrapped = true,
		TextSize = 13,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = "💡 คลิกของที่วางไว้แล้วในร้าน เพื่อย้ายหรือขายคืน · กด > เพื่อเก็บแผงไว้ข้างจอ",
	})

	selectCategory("All")
end

local function buildHintBar()
	hintBar = Instance.new("Frame")
	hintBar.Name = "PlacementHint"
	hintBar.AnchorPoint = Vector2.new(0.5, 1)
	hintBar.Position = UDim2.new(0.5, 0, 1, -18)
	hintBar.Size = UDim2.fromOffset(560, 96)
	hintBar.BackgroundColor3 = Theme.Colors.Panel
	hintBar.Visible = false
	hintBar.Parent = gui
	Theme.AutoScale(hintBar)
	Theme.Corner(hintBar, 14)
	Theme.Stroke(hintBar, Theme.Colors.Stroke, 2)

	hintStatus = Theme.Text(hintBar, {
		Position = UDim2.fromOffset(16, 10),
		Size = UDim2.new(1, -32, 0, 24),
		Font = Theme.Fonts.Title,
		TextSize = 18,
		Text = "",
	})
	hintControls = Theme.Text(hintBar, {
		Position = UDim2.fromOffset(16, 36),
		Size = UDim2.new(1, -32, 0, 18),
		Font = Theme.Fonts.Body,
		TextSize = 14,
		TextColor3 = Theme.Colors.Muted,
		Text = "คลิกซ้าย: วาง   ·   R: หมุน   ·   Q: ยกเลิก",
	})

	local buttons = Instance.new("Frame")
	buttons.Position = UDim2.fromOffset(16, 58)
	buttons.Size = UDim2.new(1, -32, 0, 30)
	buttons.BackgroundTransparency = 1
	buttons.Parent = hintBar
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.HorizontalAlignment = Enum.HorizontalAlignment.Right
	row.Padding = UDim.new(0, 8)
	row.Parent = buttons

	local rotate = Theme.Button(buttons, "🔄 หมุน (R)", "secondary", UDim2.fromOffset(120, 30))
	rotate.Name = "Rotate"
	rotate.TextSize = 15
	rotate.Activated:Connect(function()
		if placing then
			placing.Rot = (placing.Rot + 1) % 4
		end
	end)
	local cancel = Theme.Button(buttons, "ยกเลิก (Q)", "danger", UDim2.fromOffset(120, 30))
	cancel.TextSize = 15
	cancel.Activated:Connect(function()
		BuildController.Stop()
		stopPlacing()
	end)
end

local function buildContextPanel()
	contextPanel = Instance.new("Frame")
	contextPanel.Name = "FurnitureActions"
	contextPanel.AnchorPoint = Vector2.new(0.5, 1)
	contextPanel.Position = UDim2.new(0.5, 0, 1, -18)
	contextPanel.Size = UDim2.fromOffset(440, 104)
	contextPanel.BackgroundColor3 = Theme.Colors.Panel
	contextPanel.Visible = false
	contextPanel.Parent = gui
	Theme.AutoScale(contextPanel)
	Theme.Corner(contextPanel, 14)
	Theme.Stroke(contextPanel, Theme.Colors.Accent, 2)

	contextTitle = Theme.Text(contextPanel, {
		Position = UDim2.fromOffset(16, 10),
		Size = UDim2.new(1, -32, 0, 26),
		Font = Theme.Fonts.Title,
		TextSize = 20,
		TextColor3 = Theme.Colors.Accent,
		Text = "",
	})

	local buttons = Instance.new("Frame")
	buttons.Position = UDim2.fromOffset(16, 52)
	buttons.Size = UDim2.new(1, -32, 0, 40)
	buttons.BackgroundTransparency = 1
	buttons.Parent = contextPanel
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.Padding = UDim.new(0, 8)
	row.Parent = buttons

	moveButton = Theme.Button(buttons, "✋ ย้าย", "primary", UDim2.fromOffset(120, 40))
	moveButton.Activated:Connect(function()
		if selected then
			local s = selected
			clearSelection()
			startPlacing(s.Def, s.Id, s.Model)
		end
	end)

	removeButton = Theme.Button(buttons, "ขายคืน", "danger", UDim2.fromOffset(170, 40))
	removeButton.Activated:Connect(function()
		if not selected then
			return
		end
		-- กดสองครั้งเพื่อยืนยัน
		if os.clock() > removeConfirmUntil then
			removeConfirmUntil = os.clock() + 3
			removeButton.Text = "กดอีกครั้งเพื่อยืนยัน"
			return
		end
		local id = selected.Id
		local isWall = selected.IsWall
		clearSelection()
		local ok, message
		if isWall then
			local remote = Remotes:WaitForChild("BuildAction") :: RemoteFunction
			local okCall, a, b = pcall(remote.InvokeServer, remote, "RemoveWall", id)
			ok, message = okCall and a == true, if okCall then tostring(b) else "เชื่อมต่อ server ไม่สำเร็จ ลองใหม่"
		else
			ok, message = invoke("Remove", id)
		end
		NotificationController:Show(message, if ok then "success" else "error")
		task.delay(0.2, updateCount)
	end)

	local cancel = Theme.Button(buttons, "ยกเลิก", "secondary", UDim2.fromOffset(100, 40))
	cancel.Activated:Connect(clearSelection)
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

function DecorController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "DecorGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 8
	gui.Parent = player:WaitForChild("PlayerGui")

	buildDock()
	buildHintBar()
	buildContextPanel()
	applyView()

	local _, setActive = HudController:AddButton(2, "Decor", "ตกแต่ง", Enum.KeyCode.B, Color3.fromRGB(53, 168, 77), function()
		setDecorMode(not decorMode)
	end)
	setHudActive = setActive

	-- เปิดหน้าต่างอื่น (คลังเสื้อ, อัลบั้ม ฯลฯ) → ออกจากโหมดตกแต่ง ไม่ให้แผงซ้อนกัน
	Theme.WindowOpened:Connect(function()
		setDecorMode(false)
	end)

	player:GetAttributeChangedSignal("Money"):Connect(updatePriceColors)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not decorMode then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			if gameProcessed then
				return -- คลิกโดน UI
			end
			if BuildController.IsActive() then
				BuildController.MouseDown()
			elseif placing then
				confirmPlacement()
			else
				trySelectUnderMouse()
			end
		elseif not gameProcessed and BuildController.IsActive() then
			if input.KeyCode == Enum.KeyCode.Q or input.KeyCode == Enum.KeyCode.X then
				BuildController.Stop()
			end
		elseif not gameProcessed and placing then
			if input.KeyCode == Enum.KeyCode.R and placing.Def.Surface == "Floor" then
				placing.Rot = (placing.Rot + 1) % 4
			elseif input.KeyCode == Enum.KeyCode.Q or input.KeyCode == Enum.KeyCode.X then
				stopPlacing()
			end
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if decorMode and input.UserInputType == Enum.UserInputType.MouseButton1 and BuildController.IsActive() then
			BuildController.MouseUp()
		end
	end)

	-- ตายแล้วเกิดใหม่: ยกเลิกการวางค้าง
	player.CharacterAdded:Connect(function()
		BuildController.Stop()
		stopPlacing()
	end)
end

return DecorController
