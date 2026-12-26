-- DecorController: โหมดตกแต่งร้าน (ปุ่ม "ตกแต่ง" แถบซ้าย หรือกด B)
--
--   แท่นด้านล่าง       : แท็บแฟ้ม + ค้นหา/เรียงราคา + การ์ดของ → คลิกการ์ด → เข้าโหมดวาง
--   โหมดวาง           : เงาของตามเมาส์ (เขียว = วางได้ / แดง = วางไม่ได้)
--                       คลิก = วาง   R = หมุน (ของวางพื้น)   Q = ยกเลิก   Shift ค้าง = วางต่อ
--   คลิกของที่วางแล้ว   : ย้าย / ขายคืน   คลิกผนัง ประตู หน้าต่าง = ทุบ
--   หมวด "ก่อสร้าง"     : ซื้อที่ดิน / ลากผนัง / ประตู / หน้าต่าง (Controllers/BuildController)
--
-- client แค่แสดงผล + ส่งตำแหน่ง ส่วนการตัดสิน (เงิน, อยู่ในร้าน, ทับของอื่น) ทำซ้ำบน server เสมอ

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local Furniture = require(Shared.Config:WaitForChild("Furniture"))
local CustomerConfig = require(Shared.Config:WaitForChild("CustomerConfig"))
local ShirtCategories = require(Shared.Config:WaitForChild("ShirtCategories"))
local UIIcons = require(Shared.Config:WaitForChild("UIIcons"))
local FurnitureBuilder = require(Shared:WaitForChild("Building"):WaitForChild("FurnitureBuilder"))
local PlacementRules = require(Shared.Building:WaitForChild("PlacementRules"))
local ShopGrid = require(Shared.Building:WaitForChild("ShopGrid"))
local ShopScore = require(Shared.Building:WaitForChild("ShopScore"))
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

-- สีของโหมดแต่งร้าน (ครีม / กระดาษคราฟต์ / เอสเปรสโซ)
local C = {
	Cream = Color3.fromRGB(251, 245, 235), -- #FBF5EB ตัวแผง
	CreamTop = Color3.fromRGB(255, 251, 244), -- #FFFBF4
	CreamBottom = Color3.fromRGB(243, 231, 211), -- #F3E7D3
	Kraft = Color3.fromRGB(226, 209, 186), -- #E2D1BA แท็บที่ไม่ได้เลือก / ปุ่มรอง
	KraftDark = Color3.fromRGB(190, 166, 136),
	Card = Color3.fromRGB(243, 232, 215), -- #F3E8D7
	CardDim = Color3.fromRGB(231, 221, 205),
	Preview = Color3.fromRGB(234, 220, 198),
	PreviewTop = Color3.fromRGB(250, 243, 232),
	Text = Color3.fromRGB(59, 40, 30), -- #3B281E
	Text2 = Color3.fromRGB(125, 101, 84), -- #7D6554
	Border = Color3.fromRGB(194, 167, 138), -- #C2A78A
	Edge = Color3.fromRGB(78, 52, 36), -- #4E3424 ขอบปุ่มหลัก
	Lip = Color3.fromRGB(214, 192, 160), -- ขอบล่างของแผง/ชิปครีม
	Wood = Color3.fromRGB(150, 104, 66),
	Green = Color3.fromRGB(78, 154, 101), -- #4E9A65
	GreenLip = Color3.fromRGB(53, 110, 70), -- #356E46
	Red = Color3.fromRGB(201, 89, 80), -- #C95950
	RedLip = Color3.fromRGB(147, 59, 52), -- #933B34
	Gold = Color3.fromRGB(230, 162, 60), -- #E6A23C
	GoldLip = Color3.fromRGB(179, 119, 33), -- #B37721
}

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
	Replaces: Model?, -- เคาน์เตอร์เดิมที่จะถูกเปลี่ยนแทน
	PathModel: Model, -- โมเดลจริง (ชนได้ ไม่ได้วาง) ไว้ตรวจทางเดินลูกค้า
	PathKey: string,
	PathOk: boolean,
}

local gui: ScreenGui
local dock: Frame
local countLabel: TextLabel
local hintBar: Frame
local hintStatus: TextLabel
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
local topBar: Frame
local tooltip: Frame -- ป้ายข้อมูลการ์ด (สร้างในส่วน UI)
local hintTitle: TextLabel
local onMoneyChanged: () -> () = function() end -- ตั้งในส่วน UI
local setPlacingThumb: (any, boolean?) -> () = function() end -- ตั้งในส่วน UI
local setPlacingTitle: (string, string?) -> () = function() end
local setControls: (string) -> () = function() end
local setTactileKind: (TextButton, string) -> () = function() end
local updatePlotTag: () -> () = function() end
local showDock: (boolean) -> () = function() end
local showPlacementBar: (boolean) -> () = function() end
local showTopBar: (boolean) -> () = function() end
local popSelection: () -> () = function() end
local paintButton: TextButton
local hiddenBillboards: { BillboardGui } = {}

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

local updateBeautyLater: () -> () = function() end

local function updateCount()
	updateBeautyLater()
	if countLabel then
		countLabel.Text = ("%d / %d ชิ้น"):format(furnitureCount(getMyPlot()), DECOR.MaxFurniture)
	end
end

local beautyLabel: TextLabel

-- ความสวยของร้าน + ผลที่ได้ (สูตรเดียวกับ server: Furniture.ShopBeauty)
local function updateBeauty()
	local plot = getMyPlot()
	if beautyLabel then
		local beauty = Furniture.ShopBeauty(plot and plot:FindFirstChild("Furniture"))
		beautyLabel.Text = ("สวย %d   %d/%d แต้ม"):format(beauty, math.round(ShopScore.BeautyPoints(beauty)), CustomerConfig.Score.Beauty)
	end
end

local function updatePriceColors()
	for id, label in priceLabels do
		local def = Furniture.Get(id)
		label.BackgroundColor3 = if def and money() >= def.Price then Theme.Colors.Success else Theme.Colors.Danger
	end
	onMoneyChanged()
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
	if segment.Parent ~= walls or not BuildConfig.CanHang(segment:GetAttribute("Kind")) then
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
	hintStatus.TextColor3 = if ok then C.Green else C.Red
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

	local ok, reason = PlacementRules.Validate(plot, state.Def, payload, cframe, state.Original or state.Replaces)
	if ok then
		-- ลูกค้ายังเดินไปเคาน์เตอร์ได้ไหม (ตรวจใหม่เฉพาะตอนตำแหน่งเปลี่ยน)
		local key = ("%s|%s|%s|%s|%s"):format(tostring(payload.X or payload.Wall), tostring(payload.Z or payload.Side), tostring(payload.Rot or payload.U), tostring(payload.V), tostring(furnitureCount(plot)))
		if key ~= state.PathKey then
			state.PathKey = key
			state.PathModel:PivotTo(cframe)
			state.PathOk = PathCheck.Allows(plot, {
				Add = { state.PathModel },
				Ignore = if state.Original or state.Replaces then { (state.Original or state.Replaces) :: Model } else nil,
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
		elseif not state.Replaces and furnitureCount(plot) >= DECOR.MaxFurniture then
			ok, reason = false, ("วางครบ %d ชิ้นแล้ว"):format(DECOR.MaxFurniture)
		end
	end
	state.Valid = ok
	state.Highlight.FillColor = if ok then Theme.Colors.Success else Theme.Colors.Danger
	state.Highlight.OutlineColor = state.Highlight.FillColor
	if ok then
		local refund = state.Replaces and state.Replaces:GetAttribute("Refund")
		if state.Replaces then
			setHint("วางแทนเคาน์เตอร์เดิมได้" .. (if refund and refund > 0 then "  ได้คืน " .. Theme.FormatMoney(refund) else ""), true)
		else
			setHint(if state.MoveId then "ย้ายมาตรงนี้ได้" else "วางตรงนี้ได้", true)
		end
	else
		setHint("วางไม่ได้  " .. (reason or "ตำแหน่งนี้"), false)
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
	setModelFaded(state.Original or state.Replaces, false)
	showPlacementBar(false)
	showDock(decorMode)
end

local function startPlacing(def, moveId: string?, original: Model?)
	stopPlacing()
	local replaces: Model? = nil
	if def.Role == "Counter" and not moveId then
		local plot = getMyPlot()
		local folder = plot and plot:FindFirstChild("Furniture")
		for _, model in if folder then folder:GetChildren() else {} do
			local other = Furniture.Get(model:GetAttribute("FurnitureType") or "")
			if other and other.Role == "Counter" then
				replaces = model :: Model
			end
		end
	end
	local ghost, highlight = makeGhost(def)
	placing = {
		Def = def,
		Ghost = ghost,
		Highlight = highlight,
		Rot = 0,
		MoveId = moveId,
		Original = original,
		Replaces = replaces,
		Payload = nil,
		Valid = false,
		Busy = false,
		PathModel = FurnitureBuilder.Build(def),
		PathKey = "",
		PathOk = true,
	}
	setModelFaded(original or replaces, true)
	showDock(false)
	contextPanel.Visible = false
	showPlacementBar(true)
	local rotateButton = hintBar:FindFirstChild("Rotate", true) :: TextButton
	rotateButton.Visible = def.Surface == "Floor"
	setPlacingTitle(def.DisplayName, if moveId then "ย้ายของ" elseif def.Reward then "ของรางวัล" else Theme.FormatMoney(def.Price))
	setPlacingThumb(def)
	if moveId then
		setControls(if def.Surface == "Floor" then "คลิก:วางตรงนี้|R:หมุน|Q:ยกเลิก" else "คลิก:วางตรงนี้|Q:ยกเลิก")
	else
		setControls(if def.Surface == "Floor" then "คลิก:วาง|Shift ค้าง:วางต่อ|R:หมุน|Q:ยกเลิก" else "คลิก:วาง|Shift ค้าง:วางต่อ|Q:ยกเลิก")
	end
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
		task.delay(0.2, updateCount)
		-- กด Shift ค้างไว้ = วางชิ้นเดิมต่อได้เลย (ไม่ต้องกลับไปเลือกในแคตตาล็อก)
		local keepGoing = not state.MoveId and not state.Def.Unique
			and (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift))
		if keepGoing then
			state.PathKey = ""
		else
			stopPlacing()
		end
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
	box.Color3 = C.Gold
	box.LineThickness = 0.06
	box.SurfaceTransparency = 0.85
	box.SurfaceColor3 = C.Gold
	box.Parent = gui
	selected = { Model = model, Id = id, Def = def, Box = box, IsWall = isWall }

	contextTitle.Text = title
	local verb = if isWall then "ทุบ" else "ขายคืน"
	removeButton.Text = if refund > 0 then verb .. " " .. Theme.FormatMoney(refund) elseif isWall then "ทุบ (ของฟรี)" else "เก็บออก (ของฟรี)"
	-- ซ่อนตัวห่อทั้งปุ่ม (ไม่ให้เหลือช่องว่างในแผง)
	removeButton.Parent.Parent.Visible = removable
	moveButton.Parent.Parent.Visible = movable
	setTactileKind(removeButton, "red")
	removeConfirmUntil = 0
	contextPanel.Visible = true
	popSelection()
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
	showSelection(model, id, def, false, def.DisplayName, refund, not def.Fixed, true)
end

local function selectWall(model: Model)
	clearSelection()
	local item = BuildConfig.Get(model:GetAttribute("Kind"))
	if not item then
		return
	end
	local refund = model:GetAttribute("Refund")
	showSelection(model, model.Name, item, true, item.DisplayName, if typeof(refund) == "number" then refund else 0, true, false)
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
		setTactileKind(cutawayButton, if cutaway then "gold" else "kraft")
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

-- ป้ายลอยในโลก (BillboardGui) ซ่อนไว้ระหว่างแต่งร้าน ไม่ให้ตัวหนังสือลอยทับแถบด้านบน
local function setWorldSignsHidden(hidden: boolean)
	if hidden then
		for _, d in workspace:GetDescendants() do
			if d:IsA("BillboardGui") and d.Enabled then
				d.Enabled = false
				table.insert(hiddenBillboards, d)
			end
		end
	else
		for _, billboard in hiddenBillboards do
			if billboard.Parent then
				billboard.Enabled = true
			end
		end
		table.clear(hiddenBillboards)
	end
end

local function setDecorMode(on: boolean)
	if decorMode == on then
		return
	end
	decorMode = on
	applyView()
	showTopBar(on)
	setWorldSignsHidden(on)
	if on then
		updatePlotTag()
	end
	HudController:SetVisible(not on) -- ปุ่มด้านซ้ายซ่อนไว้ ไม่ให้ทับแคตตาล็อก (เงินแสดงบนแถบบนแทน)
	if on then
		Theme.CloseAllWindows()
		zoomOut()
		updateCount()
		updatePriceColors()
		showDock(true)
		renderConnection = RunService.RenderStepped:Connect(function()
			updatePlacing()
			BuildController.Update()
		end)
	else
		BuildController.Stop()
		stopPlacing()
		clearSelection()
		showDock(false)
		if renderConnection then
			renderConnection:Disconnect()
			renderConnection = nil
		end
	end
	setHudActive(on)
end

---------------------------------------------------------------------
-- UI โหมดแต่งร้าน (โทนครีม / กระดาษคราฟต์ ให้เข้ากับแมพสีสด)
--   ชิปด้านบน   : โหมด / เงิน / จำนวนชิ้น (ซ้าย)  ผนังโปร่ง / ออก (ขวา)  ป้ายแปลง (ขวา ใต้ปุ่ม)
--   แท่นด้านล่าง : แท็บแฟ้มติดขอบบน + ค้นหา/เรียง/ย่อ (ขวา) + การ์ด (รูป / ชื่อ / ราคา)
--   ป้ายข้อมูล   : ชี้การ์ด → รายละเอียดอยู่ในป้ายนี้แทนบนการ์ด
--   แถบวางของ   : ตอนกำลังวาง (แทนแท่นด้านล่าง)
--   แผงของที่เลือก: คลิกของในร้าน → ย้าย / ขายคืน
---------------------------------------------------------------------

local TAB_H = 54 -- ความสูงแถวแท็บ (หน่วยออกแบบ ก่อนย่อ)
local BODY_H = 244 -- ตัวแท่นใต้แท็บ
local DOCK_H = TAB_H + BODY_H
local CARD_W = 174
local CARD_H = 206
local HUD_H = 56 -- ความสูงปุ่ม/ชิปด้านบน
local MARGIN = 14 -- ระยะห่างขอบจอ (พิกเซลจริง)
local LIP = 5 -- ความหนาขอบล่างของปุ่มแบบกดยุบ
local dockScale = 1
local hudScale = 1

local FONT_TITLE = Enum.Font.GothamBlack
local FONT_BOLD = Enum.Font.GothamBold
local FONT_BODY = Enum.Font.GothamMedium
local QUICK = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SOFT = TweenInfo.new(0.2, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
local BOUNCE = TweenInfo.new(0.34, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local SLIDE = TweenInfo.new(0.36, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local SLIDE_OUT = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In)

local catalogStrip: ScrollingFrame
local emptyLabel: TextLabel
local tooltipTitle: TextLabel
local tooltipTags: Frame
local tooltipDesc: TextLabel
local tooltipPrice: TextLabel
local searchBox: TextBox
local sortButton: TextButton
local collapseButton: TextButton
local hintThumb: ViewportFrame?
local hintPrice: TextLabel
local keyRow: Frame
local moneyText: TextLabel
local plotTag: Frame
local plotTitle: TextLabel
local plotOwner: TextLabel

type CardInfo = {
	Cell: Frame, -- ช่องขนาดคงที่ในแถว (การ์ดข้างในขยาย/ยุบได้ โดยไม่ดันการ์ดข้าง ๆ)
	Scale: UIScale,
	Card: TextButton,
	Category: string,
	Name: string,
	Price: number,
	Def: any,
	IsBuild: boolean,
	NameLabel: TextLabel,
	PriceTag: Frame,
	Preview: ViewportFrame?, -- สร้างตอนโผล่ครั้งแรก (ของเกิน 150 ชิ้น สร้างพร้อมกันจะกระตุก)
	MakePreview: () -> ViewportFrame,
	Order: number,
}
type TabInfo = {
	Holder: TextButton,
	Seam: Frame,
	Line: UIStroke,
	Icon: Frame,
	Pop: UIScale,
	Label: TextLabel,
	TextWidth: number,
	Order: number,
	Active: boolean,
	X: number,
	Width: number,
}
local cards: { CardInfo } = {}
local tabs: { [string]: TabInfo } = {}
local currentCategory = Furniture.Categories[1].Id
local sortDescending = false
local affordOnly = false
local catalogCollapsed = false
local groupOf: { [string]: string } = {} -- หมวดย่อยที่เลือกอยู่ของแต่ละหมวด ("" = ทั้งหมด)
local groupRail: ScrollingFrame
local RAIL_W = 246 -- 2 คอลัมน์ x 4 แถว เห็นครบโดยไม่ต้องเลื่อน
local painting = false
local pickerOpen = false -- แผงวัสดุ/สีด้านขวาเปิดอยู่ (ทาสี หรือเลือกก่อนวาง)
local toolsWidth = 0 -- ความกว้างเครื่องมือด้านขวาของแถวแท็บ (หน่วยออกแบบ)
local layoutTabs: (boolean) -> () = function() end
local affordButton: TextButton
local scrollTarget = 0
local catalogRun = 0 -- กันแอนิเมชันการ์ดชุดเก่าทับชุดใหม่
local tooltipScale: UIScale
local tooltipBase = 1

---------------------------------------------------------------------
-- ชุดเครื่องมือหน้าตา (ครีม / คราฟต์ / ปุ่มกดยุบ)
---------------------------------------------------------------------

local function corner(parent: Instance, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

local function stroke(parent: Instance, color: Color3, thickness: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness or 2
	s.Parent = parent
	return s
end

local function padding(parent: Instance, vertical: number, horizontal: number)
	local p = Instance.new("UIPadding")
	p.PaddingTop = UDim.new(0, vertical)
	p.PaddingBottom = UDim.new(0, vertical)
	p.PaddingLeft = UDim.new(0, horizontal)
	p.PaddingRight = UDim.new(0, horizontal)
	p.Parent = parent
end

-- gradient "คูณ" กับสีพื้น → พื้นต้องเป็นขาว ไม่งั้นสีครีมจะเข้มกว่าที่ตั้งใจ (ต้นเหตุที่แท็บกับแท่นสีไม่ต่อกัน)
-- ช่วงบนเป็นสีเดียว เพื่อให้แท็บที่เลือกกลืนกับแท่นพอดี
local function creamGradient(parent: GuiObject)
	parent.BackgroundColor3 = Color3.new(1, 1, 1)
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, C.CreamTop),
		ColorSequenceKeypoint.new(0.15, C.CreamTop),
		ColorSequenceKeypoint.new(1, C.CreamBottom),
	})
	g.Parent = parent
end

local function list(parent: Instance, horizontal: boolean, gap: number): UIListLayout
	local l = Instance.new("UIListLayout")
	l.FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical
	l.Padding = UDim.new(0, gap)
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.VerticalAlignment = Enum.VerticalAlignment.Center
	l.Parent = parent
	return l
end

-- ตัวหนังสือ: สูงกว่าขนาดตัวอักษรราว 1.5 เท่า กันสระบน/ล่างภาษาไทย (่ ้ ๊ ๋ ุ ู) โดนตัด
local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = FONT_BOLD
	l.TextColor3 = C.Text
	l.TextSize = 18
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Center
	for key, value in props do
		(l :: any)[key] = value
	end
	if not props.Size then
		l.Size = UDim2.fromOffset(0, math.ceil(l.TextSize * 1.55))
		l.AutomaticSize = Enum.AutomaticSize.X
	end
	l.Parent = parent
	return l
end

local function tween(object: Instance, goal: { [string]: any }, info: TweenInfo?)
	TweenService:Create(object, info or QUICK, goal):Play()
end

---------------------------------------------------------------------
-- ไอคอนสีเดียว วาดจาก Frame (ไม่ต้องอัปโหลดรูป คมทุกขนาด) ออกแบบบนตาราง 24x24
--   {"r", x, y, w, h, มุม}  สี่เหลี่ยมทึบ     {"o", x, y, w, h, มุม, หนา}  กรอบ     {"l", x1, y1, x2, y2, หนา}  เส้น
---------------------------------------------------------------------
local ICONS: { [string]: { { any } } } = {
	Search = { { "o", 3, 3, 13, 13, 7, 2.8 }, { "l", 14.5, 14.5, 20.5, 20.5, 3.4 } },
	SortUp = { { "r", 2, 16, 13, 3.4, 1.7 }, { "r", 2, 10.3, 9, 3.4, 1.7 }, { "r", 2, 4.6, 5, 3.4, 1.7 }, { "l", 19, 4.5, 19, 19.5, 2.8 }, { "l", 15.8, 16, 19, 19.5, 2.8 }, { "l", 22.2, 16, 19, 19.5, 2.8 } },
	SortDown = { { "r", 2, 4.6, 13, 3.4, 1.7 }, { "r", 2, 10.3, 9, 3.4, 1.7 }, { "r", 2, 16, 5, 3.4, 1.7 }, { "l", 19, 4.5, 19, 19.5, 2.8 }, { "l", 15.8, 16, 19, 19.5, 2.8 }, { "l", 22.2, 16, 19, 19.5, 2.8 } },
	Wallet = { { "o", 2, 6, 20, 14, 3, 2.6 }, { "l", 5, 3.8, 17, 3.8, 2.6 }, { "r", 14, 11, 8, 4.4, 2.2 } },
	Chevron = { { "l", 4.5, 8.5, 12, 16, 3.6 }, { "l", 12, 16, 19.5, 8.5, 3.6 } },
	Eye = { { "o", 1, 5.5, 22, 13, 7, 2.6 }, { "r", 8.6, 8.6, 6.8, 6.8, 4 } },
	Close = { { "l", 5.5, 5.5, 18.5, 18.5, 3.6 }, { "l", 18.5, 5.5, 5.5, 18.5, 3.6 } },
	Brush = { { "r", 3, 2.5, 15, 7, 2 }, { "l", 18, 6, 21, 6, 2.4 }, { "l", 21, 6, 21, 12, 2.4 }, { "l", 21, 12, 11, 12, 2.4 }, { "r", 9, 12.5, 4, 9.5, 1.6 } },
	Move = { { "l", 12, 3, 12, 21, 2.6 }, { "l", 3, 12, 21, 12, 2.6 }, { "l", 9, 5.6, 12, 2.6, 2.6 }, { "l", 15, 5.6, 12, 2.6, 2.6 }, { "l", 9, 18.4, 12, 21.4, 2.6 }, { "l", 15, 18.4, 12, 21.4, 2.6 }, { "l", 5.6, 9, 2.6, 12, 2.6 }, { "l", 5.6, 15, 2.6, 12, 2.6 }, { "l", 18.4, 9, 21.4, 12, 2.6 }, { "l", 18.4, 15, 21.4, 12, 2.6 } },
	Trash = { { "r", 3, 5, 18, 3, 1.5 }, { "r", 8.5, 2, 7, 3.4, 1.2 }, { "r", 5, 9.5, 14, 12, 2.4 } },
	Rotate = { { "l", 5, 12, 7, 7, 2.8 }, { "l", 7, 7, 12, 5, 2.8 }, { "l", 12, 5, 17, 7, 2.8 }, { "l", 17, 7, 19, 12, 2.8 }, { "l", 19, 12, 17, 17, 2.8 }, { "l", 17, 17, 12, 19, 2.8 }, { "l", 5, 12, 1.8, 8.6, 2.8 }, { "l", 5, 12, 9, 10.2, 2.8 } },
	Star = { { "l", 12, 3, 14.6, 9.2, 2.6 }, { "l", 14.6, 9.2, 21, 9.6, 2.6 }, { "l", 21, 9.6, 16.2, 14, 2.6 }, { "l", 16.2, 14, 17.8, 20.4, 2.6 }, { "l", 17.8, 20.4, 12, 17, 2.6 }, { "l", 12, 17, 6.2, 20.4, 2.6 }, { "l", 6.2, 20.4, 7.8, 14, 2.6 }, { "l", 7.8, 14, 3, 9.6, 2.6 }, { "l", 3, 9.6, 9.4, 9.2, 2.6 }, { "l", 9.4, 9.2, 12, 3, 2.6 }, { "r", 8.6, 8.6, 6.8, 7.4, 3 } },
	-- หมวดของ
	Build = { { "r", 2, 4, 9, 4.6, 1 }, { "r", 13, 4, 9, 4.6, 1 }, { "r", 2, 10, 4.5, 4.6, 1 }, { "r", 8.5, 10, 7, 4.6, 1 }, { "r", 17.5, 10, 4.5, 4.6, 1 }, { "r", 2, 16, 9, 4.6, 1 }, { "r", 13, 16, 9, 4.6, 1 } },
	Racks = { { "l", 2.5, 5, 21.5, 5, 2.6 }, { "l", 4.5, 5, 4.5, 21, 2.6 }, { "l", 19.5, 5, 19.5, 21, 2.6 }, { "r", 7, 6.5, 4.2, 10, 1.4 }, { "r", 12.8, 6.5, 4.2, 10, 1.4 } },
	Cases = { { "o", 3, 2.5, 18, 19, 2.5, 2.6 }, { "l", 4, 12, 20, 12, 2.4 }, { "r", 8, 6, 8, 3.6, 1 }, { "r", 8, 15, 8, 3.6, 1 } },
	Wall = { { "o", 2, 3.5, 20, 17, 2.5, 2.6 }, { "r", 6.4, 7.4, 3.6, 3.6, 2 }, { "l", 7, 17, 12, 12, 2.6 }, { "l", 12, 12, 17, 17, 2.6 } },
	Counter = { { "r", 1.5, 10.5, 21, 4, 1.4 }, { "r", 3.5, 15.5, 17, 6, 1 }, { "r", 6, 3, 8, 6.5, 1.4 }, { "r", 15.5, 6.5, 4, 3, 1 } },
	Storage = { { "l", 4, 3, 4, 21, 2.4 }, { "l", 20, 3, 20, 21, 2.4 }, { "l", 4, 11, 20, 11, 2.4 }, { "l", 4, 20, 20, 20, 2.4 }, { "r", 7.5, 5, 6, 4.5, 1 }, { "r", 9, 14, 8, 4.5, 1 } },
	Machines = { { "o", 3, 2.5, 18, 19, 2.5, 2.6 }, { "o", 7.5, 8.5, 9, 9, 5, 2.4 }, { "r", 6.5, 5, 4, 2, 1 } },
	Decor = { { "r", 6.5, 15, 11, 7, 1.8 }, { "r", 10.8, 8, 2.4, 8, 1 }, { "r", 3, 6, 8.6, 6.4, 3.2 }, { "r", 12.4, 2.5, 8.6, 6.4, 3.2 } },
}

local function icon(parent: Instance, name: string, size: number, color: Color3): Frame
	local holder = Instance.new("Frame")
	holder.Name = "Icon"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Size = UDim2.fromOffset(size, size)
	local k = size / 24
	for _, s in ICONS[name] or {} do
		local f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.BackgroundColor3 = color
		if s[1] == "l" then
			-- เส้น = สี่เหลี่ยมมนหมุนตามมุม
			local a, b, thick = Vector2.new(s[2], s[3]), Vector2.new(s[4], s[5]), s[6]
			local mid, d = (a + b) / 2, b - a
			f.AnchorPoint = Vector2.new(0.5, 0.5)
			f.Position = UDim2.fromOffset(mid.X * k, mid.Y * k)
			f.Size = UDim2.fromOffset((d.Magnitude + thick) * k, thick * k)
			f.Rotation = math.deg(math.atan2(d.Y, d.X))
			corner(f, math.ceil(thick * k / 2))
		elseif s[1] == "o" then
			local t = s[7]
			f.BackgroundTransparency = 1
			f.Position = UDim2.fromOffset((s[2] + t) * k, (s[3] + t) * k)
			f.Size = UDim2.fromOffset((s[4] - t * 2) * k, (s[5] - t * 2) * k)
			corner(f, s[6] * k)
			stroke(f, color, t * k)
		else
			f.Position = UDim2.fromOffset(s[2] * k, s[3] * k)
			f.Size = UDim2.fromOffset(s[4] * k, s[5] * k)
			corner(f, s[6] * k)
		end
		f.Parent = holder
	end
	holder.Parent = parent
	return holder
end

local function recolorIcon(holder: Instance, color: Color3)
	for _, d in holder:GetDescendants() do
		if d:IsA("UIStroke") then
			tween(d, { Color = color }, SOFT)
		elseif d:IsA("Frame") then
			tween(d, { BackgroundColor3 = color }, SOFT)
		end
	end
end

local KINDS = {
	green = { Face = C.Green, Lip = C.GreenLip, Text = Color3.new(1, 1, 1) },
	red = { Face = C.Red, Lip = C.RedLip, Text = Color3.new(1, 1, 1) },
	gold = { Face = C.Gold, Lip = C.GoldLip, Text = C.Text },
	kraft = { Face = C.Kraft, Lip = C.KraftDark, Text = C.Text },
}

setTactileKind = function(face: TextButton, kind: string)
	local style = KINDS[kind] or KINDS.kraft
	tween(face, { BackgroundColor3 = style.Face, TextColor3 = style.Text }, SOFT)
	local lip = face.Parent and face.Parent:FindFirstChild("Lip")
	if lip and lip:IsA("Frame") then
		tween(lip, { BackgroundColor3 = style.Lip }, SOFT)
	end
	for _, child in face:GetChildren() do
		if child.Name == "Icon" then
			recolorIcon(child, style.Text)
		end
	end
end

-- เปลี่ยนไอคอนบนปุ่ม (เด้งนิดให้รู้ว่าเปลี่ยนแล้ว) ปุ่มที่ไม่มีตัวหนังสือ = ไอคอนอยู่กลางปุ่ม
local function setTactileIcon(face: TextButton, name: string, size: number)
	local old = face:FindFirstChild("Icon")
	if old then
		old:Destroy()
	end
	local i = icon(face, name, size, face.TextColor3)
	local pad = face:FindFirstChildOfClass("UIPadding") :: UIPadding
	if face.Text == "" then
		pad.PaddingLeft, pad.PaddingRight = UDim.new(), UDim.new()
		i.Position = UDim2.fromScale(0.5, 0.5)
	else
		pad.PaddingLeft, pad.PaddingRight = UDim.new(0, size + 18), UDim.new(0, 10)
		i.Position = UDim2.new(0, -size / 2 - 6, 0.5, 0)
	end
	if old then
		local pop = Instance.new("UIScale")
		pop.Scale = 0.6
		pop.Parent = i
		tween(pop, { Scale = 1 }, BOUNCE)
	end
end

-- ปุ่มเกม 3 ชั้นซ้อนกันในกรอบเดียว (ขอบเข้ม > ขอบล่าง > หน้าปุ่ม) ไม่ใช้ UIStroke จึงไม่มีเส้นล้นออกนอกปุ่ม
-- ชี้ = ลอยขึ้น, กด = หน้าปุ่มยุบลง, ปล่อย = เด้งกลับนุ่ม ๆ   ตัวห่อขนาดคงที่ ปุ่มข้าง ๆ ไม่ขยับตาม
local function tactile(parent: Instance, text: string, kind: string, size: UDim2, iconName: string?): (TextButton, Frame)
	local style = KINDS[kind] or KINDS.kraft
	local holder = Instance.new("Frame")
	holder.Name = "Tactile"
	holder.BackgroundTransparency = 1
	holder.Size = size
	holder.Parent = parent

	local shell = Instance.new("Frame")
	shell.Name = "Shell"
	shell.AnchorPoint = Vector2.new(0.5, 0.5)
	shell.Position = UDim2.fromScale(0.5, 0.5)
	shell.Size = UDim2.fromScale(1, 1)
	shell.BackgroundColor3 = C.Edge
	shell.Parent = holder
	corner(shell, 14)
	local scale = Instance.new("UIScale")
	scale.Parent = shell

	local lip = Instance.new("Frame")
	lip.Name = "Lip"
	lip.Position = UDim2.fromOffset(2, 2)
	lip.Size = UDim2.new(1, -4, 1, -4)
	lip.BackgroundColor3 = style.Lip
	lip.Parent = shell
	corner(lip, 12)

	local up, down = UDim2.fromOffset(2, 2), UDim2.fromOffset(2, 2 + LIP - 1)
	local face = Instance.new("TextButton")
	face.Name = "Face"
	face.AutoButtonColor = false
	face.Position = up
	face.Size = UDim2.new(1, -4, 1, -4 - LIP)
	face.BackgroundColor3 = style.Face
	face.TextColor3 = style.Text
	face.Font = FONT_TITLE
	face.TextSize = 19
	face.Text = text
	face.ZIndex = 2
	face.Parent = shell
	corner(face, 12)
	padding(face, 0, 10)
	if iconName then
		setTactileIcon(face, iconName, 24)
	end

	local hovering = false
	face.MouseEnter:Connect(function()
		hovering = true
		tween(scale, { Scale = 1.04 }, SOFT)
	end)
	face.MouseLeave:Connect(function()
		hovering = false
		tween(scale, { Scale = 1 }, SOFT)
		tween(face, { Position = up }, BOUNCE)
	end)
	face.MouseButton1Down:Connect(function()
		tween(face, { Position = down })
		tween(scale, { Scale = 0.97 })
	end)
	face.MouseButton1Up:Connect(function()
		tween(face, { Position = up }, BOUNCE)
		tween(scale, { Scale = if hovering then 1.04 else 1 }, BOUNCE)
	end)
	return face, holder
end

-- ชิปครีมนิ่ง ๆ (ป้ายบนจอ) ความกว้างตามเนื้อหา คืน (หน้า, ตัวห่อ)
local function chip(parent: Instance, height: number): (Frame, Frame)
	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.Size = UDim2.fromOffset(0, height)
	holder.AutomaticSize = Enum.AutomaticSize.X
	holder.Parent = parent
	local lip = Instance.new("Frame")
	lip.Name = "Lip"
	lip.Position = UDim2.fromOffset(0, 3)
	lip.Size = UDim2.new(1, 0, 1, -3)
	lip.BackgroundColor3 = C.Lip
	lip.Parent = holder
	corner(lip, 12)
	local face = Instance.new("Frame")
	face.Name = "Face"
	face.Size = UDim2.new(0, 0, 1, -3)
	face.AutomaticSize = Enum.AutomaticSize.X
	face.BackgroundColor3 = C.Cream
	face.Parent = holder
	corner(face, 12)
	stroke(face, C.Border, 2)
	creamGradient(face)
	padding(face, 0, 14)
	list(face, true, 8)
	return face, holder
end

-- ป้ายเล็กสีคราฟต์ เช่น "แขวนได้ 4 ชิ้น"
local function tag(parent: Instance, text: string, order: number?): TextLabel
	local t = label(parent, {
		LayoutOrder = order or 0,
		BackgroundTransparency = 0,
		BackgroundColor3 = C.Kraft,
		Font = FONT_BOLD,
		TextSize = 16,
		Text = text,
	})
	corner(t, 8)
	padding(t, 0, 8)
	return t
end

local function categoryOf(info: CardInfo): string
	return info.Category
end

-- กล่องครอบเฉพาะส่วนที่มองเห็น (ไม่นับกล่องล่องหน เช่น พื้นที่ต่อคิวหน้าเคาน์เตอร์) → รูปเต็มการ์ดพอดี
local function visibleBox(model: Model): (Vector3, Vector3)
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") and p.Transparency < 1 then
			local cf, half = p.CFrame, p.Size / 2
			local extent = Vector3.new(
				math.abs(cf.RightVector.X) * half.X + math.abs(cf.UpVector.X) * half.Y + math.abs(cf.LookVector.X) * half.Z,
				math.abs(cf.RightVector.Y) * half.X + math.abs(cf.UpVector.Y) * half.Y + math.abs(cf.LookVector.Y) * half.Z,
				math.abs(cf.RightVector.Z) * half.X + math.abs(cf.UpVector.Z) * half.Y + math.abs(cf.LookVector.Z) * half.Z
			)
			low, high = low:Min(cf.Position - extent), high:Max(cf.Position + extent)
		end
	end
	return (low + high) / 2, high - low
end

local function makePreview(def, parent: GuiObject, size: UDim2, position: UDim2, model: Model?): ViewportFrame
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "Preview"
	viewport.Size = size
	viewport.Position = position
	viewport.BackgroundColor3 = Color3.new(1, 1, 1)
	viewport.Ambient = Color3.fromRGB(205, 196, 186)
	viewport.LightColor = Color3.fromRGB(255, 244, 228)
	viewport.LightDirection = Vector3.new(-1, -1.5, 1)
	viewport.Parent = parent
	corner(viewport, 10)
	local g = Instance.new("UIGradient")
	g.Rotation = 90
	g.Color = ColorSequence.new(C.PreviewTop, C.Preview)
	g.Parent = viewport

	local shown = model or FurnitureBuilder.Build(def)
	shown.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = 35
	camera.Parent = viewport
	viewport.CurrentCamera = camera
	local center, box = visibleBox(shown)
	local radius = box.Magnitude / 2
	local distance = radius / math.tan(math.rad(17.5)) * 0.95
	local direction = Vector3.new(0.55, 0.35, -1).Unit -- มองจากด้านหน้า (-Z) เฉียง ๆ
	camera.CFrame = CFrame.lookAt(center + direction * distance, center)
	return viewport
end

-- ข้อมูลรองของชิ้น (อยู่ในป้ายข้อมูล ไม่อยู่บนการ์ด)
local function itemFacts(def): { string }
	local facts = {}
	table.insert(facts, if def.Surface == "Floor" then "วางพื้น" else "ติดผนัง")
	if def.Slots and def.Slots > 0 then
		table.insert(facts, ("แขวนได้ %d ชิ้น"):format(def.Slots))
	elseif def.Role == "Counter" then
		table.insert(facts, ("ลูกค้าพร้อมกัน %d คน"):format(def.MaxCustomers or 2))
		table.insert(facts, ("รอได้ %d วิ"):format(def.Patience or 45))
	elseif def.Role == "Washer" then
		table.insert(facts, ("ซักได้ %d ตัว"):format(def.Capacity or 1))
		table.insert(facts, ("รอบละ %d วิ"):format(def.Duration or 60))
	elseif def.SackCapacity then
		table.insert(facts, ("เก็บกระสอบ +%d ใบ"):format(def.SackCapacity))
	elseif def.ShirtCapacity then
		table.insert(facts, ("คลังเสื้อ +%d ตัว"):format(def.ShirtCapacity))
		table.insert(facts, "วางในห้องหลังร้าน คนจัดของไวขึ้น")
	end
	if def.PriceBonus and def.PriceBonus > 0 then
		table.insert(facts, ("ขายแพงขึ้น %d%%"):format(math.floor(def.PriceBonus * 100 + 0.5)))
	end
	local beauty = Furniture.BeautyOf(def)
	if beauty > 0 then
		table.insert(facts, ("ความสวย +%d"):format(beauty))
	end
	return facts
end

local function buildFacts(item): { string }
	local facts = { item.Group }
	if item.Hang then
		table.insert(facts, "ติดของได้")
	end
	if item.IsWall then
		table.insert(facts, if item.Finish == "None" then "ทาสีไม่ได้" elseif item.Finish == "Color" then "เลือกสีได้" else "เลือกวัสดุ+สีได้")
	end
	return facts
end

local function buildPriceText(item): string
	if item.Kind == "Land" or item.Kind == "Paint" then
		return "เริ่ม " .. Theme.FormatMoney(item.Price)
	end
	return Theme.FormatMoney(item.Price) .. " / ช่อง"
end

---------------------------------------------------------------------
-- ป้ายข้อมูลเหนือการ์ด
---------------------------------------------------------------------

local function hideTooltip()
	if tooltip then
		tooltip.Visible = false
	end
end

-- ของรางวัลดูที่ปลดล็อกหรือยัง ของอื่นดูที่เงิน
local function canAfford(info: CardInfo): boolean
	if info.Def.Reward then
		return Players.LocalPlayer:GetAttribute("Reward_" .. info.Def.Id) == true
	end
	return money() >= info.Price
end

local function showTooltip(info: CardInfo)
	local def = info.Def
	tooltipTitle.Text = def.DisplayName
	for _, child in tooltipTags:GetChildren() do
		if child:IsA("TextLabel") then
			child:Destroy()
		end
	end
	local facts = if info.IsBuild then buildFacts(def) else itemFacts(def)
	for index, fact in facts do
		tag(tooltipTags, fact, index)
	end
	tooltipDesc.Text = def.Description or ""
	local affordable = canAfford(info)
	if def.Reward then
		local category = ShirtCategories.Get(def.Reward)
		tooltipPrice.Text = if affordable then "ได้แล้ว วางฟรี" else ("เก็บอัลบั้มหมวด%sให้ครบ"):format(if category then category.Name else "นี้")
	else
		tooltipPrice.Text = (if info.IsBuild then buildPriceText(def) else Theme.FormatMoney(def.Price)) .. (if affordable then "" else "   เงินยังไม่พอ")
	end
	tooltipPrice.TextColor3 = if affordable then C.Green else C.Red
	local card = info.Card
	local view = workspace.CurrentCamera.ViewportSize
	local width = tooltip.AbsoluteSize.X
	local x = math.clamp(card.AbsolutePosition.X + card.AbsoluteSize.X / 2, width / 2 + MARGIN, view.X - width / 2 - MARGIN)
	tooltip.Position = UDim2.fromOffset(x, card.AbsolutePosition.Y - 14)
	if not tooltip.Visible then
		tooltipScale.Scale = tooltipBase * 0.9
		tween(tooltipScale, { Scale = tooltipBase }, BOUNCE)
	end
	tooltip.Visible = true
end

---------------------------------------------------------------------
-- กรอง / เรียงการ์ด
---------------------------------------------------------------------

local function paintCard(info: CardInfo, affordable: boolean)
	info.Card.BackgroundColor3 = if affordable then C.Card else C.CardDim
	info.NameLabel.TextColor3 = if affordable then C.Text else C.Text2
	info.PriceTag.BackgroundColor3 = if affordable then C.Green else C.Red
	if info.Preview then
		info.Preview.ImageTransparency = if affordable then 0 else 0.18
	end
end

-- แถบหมวดย่อยด้านซ้ายของแท่น (เฉพาะหมวดที่ของเยอะ)
local refreshCatalog: (boolean) -> ()

local function refreshRail(searching: boolean)
	local groups = nil
	for _, category in Furniture.Categories do
		if category.Id == currentCategory then
			groups = category.Groups
		end
	end
	local shown = groups ~= nil and not searching
	groupRail.Visible = shown
	catalogStrip.Position = UDim2.fromOffset(if shown then 18 + RAIL_W else 14, TAB_H + 6)
	catalogStrip.Size = UDim2.new(1, if shown then -(32 + RAIL_W) else -28, 0, BODY_H - 12)
	if not shown then
		return
	end
	if groupRail:GetAttribute("Category") ~= currentCategory then
		groupRail:SetAttribute("Category", currentCategory)
		groupRail.CanvasPosition = Vector2.zero
		for _, child in groupRail:GetChildren() do
			if child:IsA("GuiButton") then
				child:Destroy()
			end
		end
		local names = table.clone(groups :: { string })
		table.insert(names, 1, "")
		for index, name in names do
			local b = Instance.new("TextButton")
			b.Name = "Group" .. (index - 1)
			b:SetAttribute("Group", name)
			b.LayoutOrder = index
			b.AutoButtonColor = false
			b.Font = FONT_TITLE
			b.TextSize = 17
			b.Text = if name == "" then "ทั้งหมด" else name
			b.Parent = groupRail
			corner(b, 9)
			local pop = Instance.new("UIScale")
			pop.Parent = b
			b.MouseButton1Down:Connect(function()
				tween(pop, { Scale = 0.94 })
			end)
			b.MouseLeave:Connect(function()
				tween(pop, { Scale = 1 }, SOFT)
			end)
			b.Activated:Connect(function()
				tween(pop, { Scale = 1 }, BOUNCE)
				groupOf[currentCategory] = name
				refreshCatalog(true)
			end)
		end
	end
	for _, child in groupRail:GetChildren() do
		if child:IsA("TextButton") then
			local active = child:GetAttribute("Group") == (groupOf[currentCategory] or "")
			tween(child, { BackgroundColor3 = if active then C.Green else C.Kraft, TextColor3 = if active then Color3.new(1, 1, 1) else C.Text }, SOFT)
		end
	end
end

-- playIn = true ตอนเปลี่ยนหมวด/ค้นหา/เรียง: เลื่อนกลับไปต้นแถว แล้วการ์ดเด้งขึ้นไล่กัน
-- (เงินเปลี่ยนเฉย ๆ แค่เปลี่ยนสี ไม่ขยับตำแหน่งที่เลื่อนดูอยู่)
function refreshCatalog(playIn: boolean)
	if not catalogStrip then
		return
	end
	local query = string.lower(searchBox.Text or "")
	local searching = query:match("%S") ~= nil
	local visible: { CardInfo } = {}
	for _, info in cards do
		local affordable = canAfford(info)
		local match
		if searching then
			match = string.find(string.lower(info.Name), query, 1, true) ~= nil
		else
			local group = groupOf[currentCategory] or ""
			match = categoryOf(info) == currentCategory and (group == "" or info.Def.Group == group)
		end
		if affordOnly and not affordable then
			match = false
		end
		info.Cell.Visible = match
		paintCard(info, affordable)
		if match then
			table.insert(visible, info)
			if info.IsBuild then
				info.Cell.LayoutOrder = info.Order
			else
				info.Cell.LayoutOrder = if sortDescending then 1000000 - info.Price else info.Price
			end
		end
	end
	emptyLabel.Visible = #visible == 0
	emptyLabel.Text = if affordOnly
		then "ยังไม่มีชิ้นที่เงินพอซื้อ"
		elseif searching then "ไม่เจอของที่ชื่อ \"" .. searchBox.Text .. "\""
		else "ยังไม่มีของในหมวดนี้"
	if not playIn then
		return
	end

	for id, tab in tabs do
		local active = not searching and id == currentCategory
		tab.Active = active
		tween(tab.Holder, { BackgroundColor3 = if active then C.CreamTop else C.Kraft }, SOFT)
		tween(tab.Label, { TextColor3 = if active then C.Text else C.Text2 }, SOFT)
		recolorIcon(tab.Icon, if active then C.Text else C.Text2)
	end
	layoutTabs(true)
	refreshRail(searching)
	scrollTarget = 0
	catalogStrip.CanvasPosition = Vector2.zero
	hideTooltip()

	table.sort(visible, function(a, b)
		return a.Cell.LayoutOrder < b.Cell.LayoutOrder
	end)
	catalogRun += 1
	local run = catalogRun
	-- รูปของการ์ดที่ยังไม่เคยโผล่: ทยอยสร้างทีละ 6 ใบต่อเฟรม
	task.spawn(function()
		local built = 0
		for _, info in visible do
			if not info.Preview then
				info.Preview = info.MakePreview()
				paintCard(info, canAfford(info))
				built += 1
				if built % 6 == 0 then
					task.wait()
					if run ~= catalogRun then
						return
					end
				end
			end
		end
	end)
	for index, info in visible do
		if index > 14 then
			info.Scale.Scale = 1 -- นอกจอ ไม่ต้องเล่น
			continue
		end
		info.Scale.Scale = 0.82
		task.delay((index - 1) * 0.022, function()
			if run == catalogRun then
				tween(info.Scale, { Scale = 1 }, BOUNCE)
			end
		end)
	end
end

local function selectCategory(id: string)
	currentCategory = id
	if searchBox.Text ~= "" then
		searchBox.Text = "" -- Text changed เรียก refreshCatalog ให้แล้ว
		return
	end
	refreshCatalog(true)
end

local function dockPosition(): UDim2
	-- ย่อแล้วเลื่อนตัวแท่นลงไปใต้จอ เหลือแถวแท็บโผล่อยู่
	local drop = if catalogCollapsed then BODY_H * dockScale + MARGIN - 6 else 0 -- เหลือขอบแท่น 6px ให้แท็บมีฐาน
	return UDim2.new(0.5, 0, 1, -MARGIN + drop)
end

local function setCatalogCollapsed(collapsed: boolean)
	catalogCollapsed = collapsed
	local chevron = collapseButton:FindFirstChild("Icon")
	if chevron then
		tween(chevron, { Rotation = if collapsed then 180 else 0 }, BOUNCE)
	end
	tween(dock, { Position = dockPosition() }, SLIDE)
	hideTooltip()
end

---------------------------------------------------------------------
-- เปิด/ปิดแผงแบบเลื่อนนุ่ม ๆ (ปิด = เลื่อนออกก่อนแล้วค่อยซ่อน)
---------------------------------------------------------------------

local slideRun: { [Instance]: number } = {}
local slideShown: { [Instance]: boolean } = {}

local function slide(panel: GuiObject, shown: boolean, home: UDim2, away: UDim2)
	if (slideShown[panel] or false) == shown then
		return
	end
	slideShown[panel] = shown
	local run = (slideRun[panel] or 0) + 1
	slideRun[panel] = run
	if shown then
		if not panel.Visible then
			panel.Position = away
		end
		panel.Visible = true
		tween(panel, { Position = home }, SLIDE)
	else
		tween(panel, { Position = away }, SLIDE_OUT)
		task.delay(SLIDE_OUT.Time, function()
			if slideRun[panel] == run then
				panel.Visible = false
			end
		end)
	end
end

showDock = function(shown: boolean)
	hideTooltip()
	slide(dock, shown, dockPosition(), UDim2.new(0.5, 0, 1, DOCK_H * dockScale + 20))
end

showPlacementBar = function(shown: boolean)
	-- มีแผงวัสดุ/สีอยู่ขวา เลื่อนแถบไปกลางพื้นที่ที่เหลือ ไม่ให้ทับกัน
	local shift = if pickerOpen then -(BuildController.PaintPanelWidth() + 24) / 2 else 0
	slide(hintBar, shown, UDim2.new(0.5, shift, 1, -MARGIN), UDim2.new(0.5, shift, 1, 190))
end

showTopBar = function(shown: boolean)
	slide(topBar, shown, UDim2.new(), UDim2.fromOffset(0, -230))
end

popSelection = function()
	local scale = contextPanel:FindFirstChildOfClass("UIScale") :: UIScale
	scale.Scale = hudScale * 0.85
	tween(scale, { Scale = hudScale }, BOUNCE)
end

-- เริ่มเครื่องมือก่อสร้าง (ที่ดิน / ผนัง / ประตู / หลังคา จากการ์ด และทาสีจากปุ่มแปรงบนแถบบน)
local function startBuildTool(item)
	clearSelection()
	stopPlacing()
	BuildController.Stop()
	showDock(false)
	setPlacingTitle(item.DisplayName, if item.Kind == "Paint" then nil else buildPriceText(item))
	setPlacingThumb(item, true)
	BuildController.Start(item, {
		SetHint = setHint,
		Open = function(controls: string)
			setControls(controls)
			local rotateButton = hintBar:FindFirstChild("Rotate", true) :: GuiObject
			rotateButton.Visible = false
			painting = item.Kind == "Paint"
			pickerOpen = item.Kind ~= "Land" and item.Finish ~= "None"
			showPlacementBar(true)
			plotTag.Visible = not pickerOpen -- แผงวัสดุ/สีใช้ที่ตรงนี้
			if painting then
				setTactileKind(paintButton, "green")
			end
		end,
		Close = function()
			showPlacementBar(false)
			showDock(decorMode)
			pickerOpen = false
			plotTag.Visible = true
			if painting then
				painting = false
				setTactileKind(paintButton, "kraft")
			end
		end,
	})
end

---------------------------------------------------------------------
-- การ์ด: รูป / ชื่อ / ราคา เท่านั้น
---------------------------------------------------------------------

local function makeCard(def, isBuild: boolean, order: number): CardInfo
	local cell = Instance.new("Frame")
	cell.Name = def.Id
	cell.BackgroundTransparency = 1
	cell.Size = UDim2.fromOffset(CARD_W, CARD_H)
	cell.Parent = catalogStrip
	local card = Instance.new("TextButton")
	card.Name = "Card"
	card.AutoButtonColor = false
	card.Text = ""
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromScale(1, 1)
	card.BackgroundColor3 = C.Card
	card.Parent = cell
	corner(card, 16)
	local cardStroke = stroke(card, C.Border, 2)

	local function buildCardPreview(): ViewportFrame
		if isBuild then
			local model = StructureBuilder.BuildPreview(def.Kind)
			return makePreview(def, card, UDim2.new(1, -12, 0, 122), UDim2.fromOffset(6, 6), model)
		end
		return makePreview(def, card, UDim2.new(1, -12, 0, 122), UDim2.fromOffset(6, 6))
	end

	local name = label(card, {
		Position = UDim2.fromOffset(8, 131),
		Size = UDim2.new(1, -16, 0, 32),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Font = FONT_BOLD,
		TextSize = 19,
		Text = def.DisplayName,
	})

	local priceTag = Instance.new("Frame")
	priceTag.AnchorPoint = Vector2.new(0.5, 1)
	priceTag.Position = UDim2.new(0.5, 0, 1, -7)
	priceTag.Size = UDim2.new(1, -14, 0, 34)
	priceTag.BackgroundColor3 = C.Green
	priceTag.Parent = card
	corner(priceTag, 9)
	label(priceTag, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = FONT_TITLE,
		TextSize = 20,
		TextColor3 = Color3.new(1, 1, 1),
		Text = if isBuild then buildPriceText(def) elseif def.Reward then "รางวัลอัลบั้ม" else Theme.FormatMoney(def.Price),
	})

	local scale = Instance.new("UIScale")
	scale.Parent = card
	local info: CardInfo = {
		Cell = cell,
		Scale = scale,
		Card = card,
		Category = if isBuild then "Build" else def.Category,
		Name = def.DisplayName,
		Price = def.Price,
		Def = def,
		IsBuild = isBuild,
		NameLabel = name,
		PriceTag = priceTag,
		Preview = nil,
		MakePreview = buildCardPreview,
		Order = order,
	}

	local hovering = false
	card.MouseEnter:Connect(function()
		hovering = true
		tween(cardStroke, { Color = C.Edge }, SOFT)
		tween(scale, { Scale = 1.03 }, BOUNCE)
		showTooltip(info)
	end)
	card.MouseLeave:Connect(function()
		hovering = false
		tween(cardStroke, { Color = C.Border }, SOFT)
		tween(scale, { Scale = 1 }, SOFT)
		hideTooltip()
	end)
	card.MouseButton1Down:Connect(function()
		tween(scale, { Scale = 0.94 })
	end)
	card.MouseButton1Up:Connect(function()
		tween(scale, { Scale = if hovering then 1.03 else 1 }, BOUNCE)
	end)
	card.Activated:Connect(function()
		if isBuild then
			startBuildTool(def)
		else
			clearSelection()
			BuildController.Stop()
			startPlacing(def)
		end
	end)
	return info
end

---------------------------------------------------------------------
-- ชิปด้านบน + ป้ายแปลง
---------------------------------------------------------------------

-- ตัวเลขเงินบนชิป: เหรียญข้างหน้ามี ฿ อยู่แล้ว ไม่ต้องใส่ซ้ำ
local function chipMoney(): string
	return (Theme.FormatMoney(money()):gsub("฿", ""))
end

local function buildTopBar()
	topBar = Instance.new("Frame")
	topBar.Name = "DecorTopBar"
	topBar.BackgroundTransparency = 1
	topBar.Size = UDim2.fromScale(1, 1)
	topBar.Visible = false
	topBar.Parent = gui

	local left = Instance.new("Frame")
	left.Name = "Left"
	left.Position = UDim2.fromOffset(MARGIN, 10)
	left.Size = UDim2.fromOffset(0, HUD_H)
	left.AutomaticSize = Enum.AutomaticSize.X
	left.BackgroundTransparency = 1
	left.Parent = topBar
	list(left, true, 10)

	local right = Instance.new("Frame")
	right.Name = "Right"
	right.AnchorPoint = Vector2.new(1, 0)
	-- มุมขวาบนไม่มีปุ่มของ Roblox → ขึ้นไปใช้ที่ว่างข้างแถบ Roblox ได้เลย (ฝั่งซ้ายมีปุ่ม Roblox ต้องอยู่ใต้แถบ)
	local rightTop = MARGIN - Theme.TopInset
	right.Position = UDim2.new(1, -MARGIN, 0, rightTop)
	right.Size = UDim2.fromOffset(0, HUD_H)
	right.AutomaticSize = Enum.AutomaticSize.X
	right.BackgroundTransparency = 1
	right.Parent = topBar
	list(right, true, 10).HorizontalAlignment = Enum.HorizontalAlignment.Right

	-- ป้ายโหมด
	local mode, modeHolder = chip(left, HUD_H)
	modeHolder.LayoutOrder = 1
	mode.BackgroundColor3 = C.Kraft
	mode:FindFirstChildOfClass("UIGradient"):Destroy()
	modeHolder.Lip.BackgroundColor3 = C.KraftDark
	label(mode, { Font = FONT_TITLE, TextSize = 21, Text = "โหมดแต่งร้าน" })

	-- เงิน
	local cash, cashHolder = chip(left, HUD_H)
	cashHolder.LayoutOrder = 2
	local coin = label(cash, {
		Size = UDim2.fromOffset(36, 36),
		AutomaticSize = Enum.AutomaticSize.None,
		BackgroundTransparency = 0,
		BackgroundColor3 = C.Gold,
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = FONT_TITLE,
		TextSize = 29,
		Text = "฿",
	})
	corner(coin, 18)
	stroke(coin, C.GoldLip, 2)
	moneyText = label(cash, { Font = FONT_TITLE, TextSize = 25, Text = chipMoney() })

	-- จำนวนชิ้น
	local count, countHolder = chip(left, HUD_H)
	countHolder.LayoutOrder = 3
	countLabel = label(count, { Font = FONT_BOLD, TextSize = 20, Text = "" })

	-- ความสวยของร้าน
	local beauty, beautyHolder = chip(left, HUD_H)
	beautyHolder.Name = "Beauty"
	beautyHolder.LayoutOrder = 4
	local star = icon(beauty, "Star", 26, C.Gold)
	star.LayoutOrder = 1
	beautyLabel = label(beauty, { LayoutOrder = 2, Font = FONT_BOLD, TextSize = 19, Text = "" })
	updateBeautyLater = updateBeauty

	-- ทาสี (เครื่องมือ ไม่ใช่ของซื้อ) + ผนังโปร่ง + ออก
	local paintItem = BuildConfig.Get("Paint")
	local paintHolder
	paintButton, paintHolder = tactile(right, "ทาสี", "kraft", UDim2.fromOffset(124, HUD_H), "Brush")
	paintHolder.Name = "Paint"
	paintHolder.LayoutOrder = 0
	paintButton.Activated:Connect(function()
		if painting then
			BuildController.Stop() -- กดซ้ำ = เลิกทาสี
		else
			startBuildTool(paintItem)
		end
	end)
	local cutHolder
	cutawayButton, cutHolder = tactile(right, "ผนังโปร่ง", "gold", UDim2.fromOffset(170, HUD_H), "Eye")
	cutHolder.Name = "Cutaway"
	cutHolder.LayoutOrder = 1
	cutawayButton.Activated:Connect(function()
		cutaway = not cutaway
		applyView()
	end)
	local exit, exitHolder = tactile(right, "ออก [B]", "red", UDim2.fromOffset(140, HUD_H), "Close")
	exitHolder.LayoutOrder = 2
	exit.Activated:Connect(function()
		setDecorMode(false)
	end)

	-- ป้ายแปลง (ขวา ใต้ปุ่ม): 2 บรรทัด ชื่อเต็มไม่โดนตัด
	plotTag = Instance.new("Frame")
	plotTag.Name = "PlotTag"
	plotTag.AnchorPoint = Vector2.new(1, 0)
	plotTag.Size = UDim2.fromOffset(0, 0)
	plotTag.AutomaticSize = Enum.AutomaticSize.XY
	plotTag.BackgroundColor3 = C.Cream
	plotTag.Parent = topBar
	corner(plotTag, 12)
	stroke(plotTag, C.Border, 2)
	creamGradient(plotTag)
	-- แถบไม้ด้านซ้ายของป้าย
	local wood = Instance.new("Frame")
	wood.Name = "Wood"
	wood.Position = UDim2.fromOffset(6, 6)
	wood.Size = UDim2.new(0, 6, 1, -12)
	wood.BackgroundColor3 = C.Wood
	wood.Parent = plotTag
	corner(wood, 3)
	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Size = UDim2.fromOffset(0, 0)
	content.AutomaticSize = Enum.AutomaticSize.XY
	content.Parent = plotTag
	local contentPad = Instance.new("UIPadding")
	contentPad.PaddingTop = UDim.new(0, 6)
	contentPad.PaddingBottom = UDim.new(0, 8)
	contentPad.PaddingLeft = UDim.new(0, 22)
	contentPad.PaddingRight = UDim.new(0, 16)
	contentPad.Parent = content
	list(content, false, 0).VerticalAlignment = Enum.VerticalAlignment.Top
	plotTitle = label(content, { LayoutOrder = 1, Font = FONT_TITLE, TextSize = 21, Text = "" })
	plotOwner = label(content, { LayoutOrder = 2, Font = FONT_BOLD, TextSize = 18, TextColor3 = C.Text2, Text = "" })

	local scales = {}
	for _, object in { left, right, plotTag } do
		local s = Instance.new("UIScale")
		s.Parent = object
		table.insert(scales, s)
	end
	Theme.OnViewportChanged(function(v)
		hudScale = math.clamp(math.min(v.X / 1150, v.Y / 700), 0.62, 1.25)
		for _, s in scales do
			s.Scale = hudScale
		end
		plotTag.Position = UDim2.new(1, -MARGIN, 0, rightTop + (HUD_H + 12) * hudScale)
		if contextPanel then
			contextPanel.Position = UDim2.new(0.5, 0, 0, 10 + (HUD_H + 12) * hudScale)
		end
	end)
end

updatePlotTag = function()
	if not plotTag then
		return
	end
	local plot = getMyPlot()
	local id = plot and plot:GetAttribute("PlotId")
	plotTitle.Text = if id then ("แปลง %s"):format(tostring(id)) else "ร้านของคุณ"
	plotOwner.Text = "ร้านของ " .. player.DisplayName
end

---------------------------------------------------------------------
-- แท่นด้านล่าง
---------------------------------------------------------------------

local function makeTab(category, order: number): TabInfo
	-- แท็บ = กล่องมน 1 ชิ้น ที่ "สอดอยู่หลังแท่น" (มุมล่างถูกแท่นบังเอง ไม่ต้องปะขอบ)
	-- แท็บที่เลือกยกมาอยู่หน้าแท่น แล้วมีแผ่นสีเดียวกันปิดเส้นขอบตรงรอยต่อ
	local holder = Instance.new("TextButton")
	holder.Name = "Tab_" .. category.Id
	holder.LayoutOrder = order
	holder.AutoButtonColor = false
	holder.Text = ""
	holder.BackgroundColor3 = C.Kraft
	holder.ZIndex = 1
	holder.Parent = dock
	corner(holder, 14)
	local line = stroke(holder, C.Border, 2)

	local seam = Instance.new("Frame")
	seam.Name = "Seam"
	seam.BorderSizePixel = 0
	seam.BackgroundColor3 = C.CreamTop
	seam.ZIndex = 4
	seam.Visible = false
	seam.Parent = dock

	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Size = UDim2.new(1, 0, 0, TAB_H - 4)
	content.ZIndex = 2
	content.Parent = holder
	local pic = icon(content, category.Id, 26, C.Text2)
	local pop = Instance.new("UIScale")
	pop.Parent = pic
	local text = label(content, {
		AnchorPoint = Vector2.new(0, 0.5),
		TextSize = 21,
		Font = FONT_TITLE,
		TextColor3 = C.Text2,
		Text = category.DisplayName,
	})
	local textWidth = TextService:GetTextSize(category.DisplayName, 21, FONT_TITLE, Vector2.new(1000, 100)).X

	local tab: TabInfo = {
		Holder = holder, Seam = seam, Line = line, Icon = pic, Pop = pop, Label = text,
		TextWidth = textWidth, Order = order, Active = false, X = 0, Width = 0,
	}
	holder.MouseEnter:Connect(function()
		if not tab.Active then
			tween(holder, { Position = UDim2.fromOffset(tab.X, 2) }, BOUNCE)
			tween(text, { TextColor3 = C.Text }, SOFT)
			recolorIcon(pic, C.Text)
		end
	end)
	holder.MouseLeave:Connect(function()
		if not tab.Active then
			tween(holder, { Position = UDim2.fromOffset(tab.X, 7) }, SOFT)
			tween(text, { TextColor3 = C.Text2 }, SOFT)
			recolorIcon(pic, C.Text2)
		end
	end)
	holder.MouseButton1Down:Connect(function()
		tween(pop, { Scale = 0.8 })
	end)
	holder.MouseButton1Up:Connect(function()
		tween(pop, { Scale = 1 }, BOUNCE)
	end)
	holder.Activated:Connect(function()
		if catalogCollapsed then
			setCatalogCollapsed(false)
		end
		pop.Scale = 0.8
		tween(pop, { Scale = 1 }, BOUNCE)
		selectCategory(category.Id)
	end)
	return tab
end

-- จัดตำแหน่งแท็บตามที่ว่าง: พอ = รูป+ชื่อ, แคบ = ช่องไฟน้อยลง, แคบมาก (มือถือ) = เหลือรูป ยกเว้นแท็บที่เลือก
layoutTabs = function(animate: boolean)
	local count, text = 0, 0
	for _, tab in tabs do
		count += 1
		text += tab.TextWidth
	end
	local room = dock.Size.X.Offset - 24 - toolsWidth - 40
	local pad, gap, iconOnly = 16, 6, false
	if text + count * (pad * 2 + 34 + gap) > room then
		pad, gap = 9, 4
		iconOnly = text + count * (pad * 2 + 34 + gap) > room
	end
	local ordered = {}
	for _, tab in tabs do
		table.insert(ordered, tab)
	end
	table.sort(ordered, function(a, b)
		return a.Order < b.Order
	end)
	local x = 24
	for _, tab in ordered do
		local named = tab.Active or not iconOnly
		tab.X = x
		tab.Width = pad * 2 + 26 + (if named then 8 + tab.TextWidth else 0)
		tab.Label.Visible = named
		tab.Label.Position = UDim2.new(0, pad + 34, 0.5, 0)
		tab.Icon.Position = UDim2.new(0, pad + 13, 0.5, 0)
		x += tab.Width + gap

		tab.Holder.Size = UDim2.fromOffset(tab.Width, TAB_H + 20)
		tab.Holder.ZIndex = if tab.Active then 3 else 1
		local goal = UDim2.fromOffset(tab.X, if tab.Active then 0 else 7)
		if animate then
			tween(tab.Holder, { Position = goal }, if tab.Active then BOUNCE else SOFT)
		else
			tab.Holder.Position = goal
		end
		-- แท็บที่เลือกอยู่หน้าแท่น แผ่นปิด (สีเดียวกับแท่น) ซ่อนปลายล่างของมัน ขอบข้างจึงจบพอดีที่ขอบแท่น
		tab.Seam.Visible = tab.Active
		tab.Seam.Position = UDim2.fromOffset(tab.X - 4, TAB_H)
		tab.Seam.Size = UDim2.fromOffset(tab.Width + 8, 31)
	end
end

local function buildDock()
	local layoutTools: () -> () = function() end
	dock = Instance.new("Frame")
	dock.Name = "DecorCatalog"
	dock.AnchorPoint = Vector2.new(0.5, 1)
	dock.Position = UDim2.new(0.5, 0, 1, -MARGIN)
	dock.Size = UDim2.fromOffset(1200, DOCK_H)
	dock.BackgroundTransparency = 1
	dock.Visible = false
	dock.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = dock
	-- สูงราว 31% ของจอ (จอเตี้ยยอมสูงขึ้นนิด เพื่อให้ตัวหนังสืออ่านออก) แล้วขยายความกว้าง (หน่วยออกแบบ) ให้เต็มจอพอดีหลังย่อ
	Theme.OnViewportChanged(function(v)
		dockScale = math.clamp(v.Y * 0.31 / DOCK_H, if v.Y < 500 then 0.6 else 0.85, 1.25)
		scale.Scale = dockScale
		dock.Size = UDim2.fromOffset((v.X - MARGIN * 2) / dockScale, DOCK_H)
		if slideShown[dock] then
			dock.Position = dockPosition()
		end
		layoutTools()
	end)

	-- ตัวแท่น (ใต้แท็บ) + ขอบล่างหนาให้ดูเป็นชิ้นจับต้องได้
	local bodyLip = Instance.new("Frame")
	bodyLip.Name = "BodyLip"
	bodyLip.Position = UDim2.fromOffset(0, TAB_H + 5)
	bodyLip.Size = UDim2.new(1, 0, 0, BODY_H)
	bodyLip.BackgroundColor3 = C.Lip
	bodyLip.ZIndex = 1
	bodyLip.Parent = dock
	corner(bodyLip, 18)

	local body = Instance.new("Frame")
	body.Name = "Body"
	body.Position = UDim2.fromOffset(0, TAB_H)
	body.Size = UDim2.new(1, 0, 0, BODY_H)
	body.BackgroundColor3 = C.Cream
	body.ZIndex = 2
	body.Active = true -- คลิกที่ว่างบนแท่น ไม่ทะลุไปเลือกของในร้าน
	body.Parent = dock
	corner(body, 18)
	stroke(body, C.Border, 2)
	creamGradient(body)

	-- ค้นหา / ซื้อได้ / เรียงราคา / ย่อ (ชิดขวาของแถวแท็บ ลอยเหนือขอบแท่น)
	local tools = Instance.new("Frame")
	tools.Name = "Tools"
	tools.AnchorPoint = Vector2.new(1, 0)
	tools.Position = UDim2.new(1, -10, 0, -4)
	tools.Size = UDim2.fromOffset(560, 48)
	tools.BackgroundTransparency = 1
	tools.ZIndex = 5
	tools.Parent = dock
	list(tools, true, 8).HorizontalAlignment = Enum.HorizontalAlignment.Right

	local searchFrame = Instance.new("Frame")
	searchFrame.Name = "Search"
	searchFrame.LayoutOrder = 1
	searchFrame.Size = UDim2.fromOffset(200, 46)
	searchFrame.BackgroundColor3 = C.Border
	searchFrame.Parent = tools
	corner(searchFrame, 14)
	local searchInner = Instance.new("Frame")
	searchInner.Position = UDim2.fromOffset(2, 2)
	searchInner.Size = UDim2.new(1, -4, 1, -4)
	searchInner.BackgroundColor3 = C.CreamTop
	searchInner.Parent = searchFrame
	corner(searchInner, 12)
	local searchIcon = icon(searchInner, "Search", 22, C.Text2)
	searchIcon.Position = UDim2.new(0, 22, 0.5, 0)
	searchBox = Instance.new("TextBox")
	searchBox.Position = UDim2.fromOffset(42, 0)
	searchBox.Size = UDim2.new(1, -50, 1, 0)
	searchBox.BackgroundTransparency = 1
	searchBox.ClearTextOnFocus = false
	searchBox.ClipsDescendants = true
	searchBox.Font = FONT_BOLD
	searchBox.TextSize = 18
	searchBox.TextColor3 = C.Text
	searchBox.PlaceholderText = "ค้นหาของ"
	searchBox.PlaceholderColor3 = C.Text2
	searchBox.TextXAlignment = Enum.TextXAlignment.Left
	searchBox.Text = ""
	searchBox.Parent = searchInner
	searchBox.Focused:Connect(function()
		tween(searchFrame, { BackgroundColor3 = C.Green }, SOFT)
		recolorIcon(searchIcon, C.Green)
	end)
	searchBox.FocusLost:Connect(function()
		tween(searchFrame, { BackgroundColor3 = C.Border }, SOFT)
		recolorIcon(searchIcon, C.Text2)
	end)
	searchBox:GetPropertyChangedSignal("Text"):Connect(function()
		refreshCatalog(true)
	end)

	local affordHolder
	affordButton, affordHolder = tactile(tools, "ซื้อได้", "kraft", UDim2.fromOffset(122, 48), "Wallet")
	affordHolder.Name = "Afford"
	affordHolder.LayoutOrder = 2
	affordButton.Activated:Connect(function()
		affordOnly = not affordOnly
		setTactileKind(affordButton, if affordOnly then "green" else "kraft")
		refreshCatalog(true)
	end)

	local toolsCompact = false
	local sortHolder
	sortButton, sortHolder = tactile(tools, "ถูกก่อน", "kraft", UDim2.fromOffset(140, 48), "SortUp")
	sortHolder.Name = "Sort"
	sortHolder.LayoutOrder = 3
	local function drawSort()
		sortButton.Text = if toolsCompact then "" elseif sortDescending then "แพงก่อน" else "ถูกก่อน"
		setTactileIcon(sortButton, if sortDescending then "SortDown" else "SortUp", if toolsCompact then 30 else 24)
	end
	sortButton.Activated:Connect(function()
		sortDescending = not sortDescending
		drawSort()
		refreshCatalog(true)
	end)

	local collapseHolder
	collapseButton, collapseHolder = tactile(tools, "", "kraft", UDim2.fromOffset(54, 48), "Chevron")
	collapseHolder.Name = "Collapse"
	collapseHolder.LayoutOrder = 4
	collapseButton.Activated:Connect(function()
		setCatalogCollapsed(not catalogCollapsed)
	end)

	-- จอแคบ: ปุ่มกรอง/เรียงเหลือแต่ไอคอน ช่องค้นหาสั้นลง
	layoutTools = function()
		local room = dock.Size.X.Offset
		toolsCompact = room < 1440
		local searchWidth = if room < 1560 then 150 else 200
		local affordWidth = if toolsCompact then 54 else 122
		local sortWidth = if toolsCompact then 54 else 140
		searchFrame.Size = UDim2.fromOffset(searchWidth, 46)
		affordHolder.Size = UDim2.fromOffset(affordWidth, 48)
		sortHolder.Size = UDim2.fromOffset(sortWidth, 48)
		affordButton.Text = if toolsCompact then "" else "ซื้อได้"
		setTactileIcon(affordButton, "Wallet", if toolsCompact then 30 else 24)
		drawSort()
		toolsWidth = searchWidth + affordWidth + sortWidth + 54 + 24
		layoutTabs(false)
	end

	-- การ์ดทั้งหมด (สร้างครั้งเดียว แล้วซ่อน/แสดงตามตัวกรอง)
	catalogStrip = Instance.new("ScrollingFrame")
	catalogStrip.Name = "Items"
	catalogStrip.Position = UDim2.fromOffset(14, TAB_H + 6)
	catalogStrip.Size = UDim2.new(1, -28, 0, BODY_H - 12)
	catalogStrip.BackgroundTransparency = 1
	catalogStrip.BorderSizePixel = 0
	catalogStrip.ScrollingDirection = Enum.ScrollingDirection.X
	catalogStrip.AutomaticCanvasSize = Enum.AutomaticSize.X
	catalogStrip.CanvasSize = UDim2.new()
	catalogStrip.ScrollBarThickness = 8
	catalogStrip.ScrollBarImageColor3 = C.Border
	catalogStrip.HorizontalScrollBarInset = Enum.ScrollBarInset.ScrollBar
	catalogStrip.ZIndex = 5 -- เหนือแผ่นปิดรอยต่อของแท็บ
	catalogStrip.Parent = dock
	list(catalogStrip, true, 12).VerticalAlignment = Enum.VerticalAlignment.Top
	local stripPad = Instance.new("UIPadding")
	stripPad.PaddingLeft = UDim.new(0, 6)
	stripPad.PaddingTop = UDim.new(0, 8)
	stripPad.PaddingRight = UDim.new(0, 6)
	stripPad.Parent = catalogStrip

	groupRail = Instance.new("ScrollingFrame")
	groupRail.Name = "Groups"
	groupRail.Position = UDim2.fromOffset(12, TAB_H + 10)
	groupRail.Size = UDim2.fromOffset(RAIL_W, BODY_H - 20)
	groupRail.BackgroundTransparency = 1
	groupRail.BorderSizePixel = 0
	groupRail.ScrollingDirection = Enum.ScrollingDirection.Y
	groupRail.AutomaticCanvasSize = Enum.AutomaticSize.Y
	groupRail.CanvasSize = UDim2.new()
	groupRail.ScrollBarThickness = 5
	groupRail.ScrollBarImageColor3 = C.Border
	groupRail.ZIndex = 5
	groupRail.Visible = false
	groupRail.Parent = dock
	local railGrid = Instance.new("UIGridLayout")
	railGrid.CellSize = UDim2.fromOffset(115, 48)
	railGrid.CellPadding = UDim2.fromOffset(6, 7)
	railGrid.SortOrder = Enum.SortOrder.LayoutOrder
	railGrid.Parent = groupRail
	local railPad = Instance.new("UIPadding")
	railPad.PaddingLeft = UDim.new(0, 4)
	railPad.PaddingTop = UDim.new(0, 2)
	railPad.PaddingBottom = UDim.new(0, 2)
	railPad.Parent = groupRail

	emptyLabel = label(body, {
		Size = UDim2.new(1, 0, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = FONT_BOLD,
		TextSize = 22,
		TextColor3 = C.Text2,
		Text = "",
		Visible = false,
	})

	for index, category in Furniture.Categories do
		tabs[category.Id] = makeTab(category, index)
		if category.Id == "Build" then
			for itemIndex, item in BuildConfig.Items do
				if item.Kind ~= "Paint" then -- ทาสีเป็นเครื่องมือ ไม่ใช่ของซื้อ อยู่ที่ปุ่มแปรงบนแถบบน
					table.insert(cards, makeCard(item, true, itemIndex))
				end
			end
		else
			for _, def in Furniture.List do
				if def.Category == category.Id and not def.Hidden then
					table.insert(cards, makeCard(def, false, #cards + 1))
				end
			end
		end
	end

	-- ล้อเมาส์ = เลื่อนการ์ด/แท็บแนวนอน
	catalogStrip:GetPropertyChangedSignal("CanvasPosition"):Connect(hideTooltip)
	UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseWheel or not slideShown[dock] or catalogCollapsed then
			return
		end
		local mouse = UserInputService:GetMouseLocation() - Vector2.new(0, Theme.TopInset)
		local position, size = catalogStrip.AbsolutePosition, catalogStrip.AbsoluteSize
		if mouse.X < position.X or mouse.X > position.X + size.X or mouse.Y < position.Y or mouse.Y > position.Y + size.Y then
			return
		end
		local maxX = math.max(0, catalogStrip.AbsoluteCanvasSize.X - size.X)
		-- หมุนล้อรัว ๆ สะสมระยะต่อได้ แต่ถ้าเพิ่งลากแถบเลื่อนเอง ให้เริ่มนับจากตำแหน่งจริง
		local now = catalogStrip.CanvasPosition.X
		if math.abs(scrollTarget - now) > 600 then
			scrollTarget = now
		end
		scrollTarget = math.clamp(scrollTarget - input.Position.Z * (CARD_W + 12) * dockScale, 0, maxX)
		tween(catalogStrip, { CanvasPosition = Vector2.new(scrollTarget, 0) }, SLIDE)
	end)

	layoutTools()
	selectCategory(currentCategory)
end

local function buildTooltip()
	tooltip = Instance.new("Frame")
	tooltip.Name = "ItemTooltip"
	tooltip.AnchorPoint = Vector2.new(0.5, 1)
	tooltip.Size = UDim2.fromOffset(340, 0)
	tooltip.AutomaticSize = Enum.AutomaticSize.Y
	tooltip.BackgroundColor3 = C.Cream
	tooltip.Visible = false
	tooltip.ZIndex = 20
	tooltip.Parent = gui
	corner(tooltip, 14)
	stroke(tooltip, C.Edge, 2)
	creamGradient(tooltip)
	padding(tooltip, 12, 14)
	local scale = Instance.new("UIScale")
	scale.Parent = tooltip
	Theme.OnViewportChanged(function()
		tooltipBase = math.max(dockScale, 0.8)
		scale.Scale = tooltipBase
	end)
	tooltipScale = scale
	list(tooltip, false, 6).VerticalAlignment = Enum.VerticalAlignment.Top
	local function line(order: number, props): TextLabel
		props.LayoutOrder = order
		props.Size = UDim2.new(1, 0, 0, 0)
		props.AutomaticSize = Enum.AutomaticSize.Y
		props.TextWrapped = true
		props.ZIndex = 21
		local l = label(tooltip, props)
		local p = Instance.new("UIPadding")
		p.PaddingTop = UDim.new(0, 2)
		p.PaddingBottom = UDim.new(0, 2)
		p.Parent = l
		return l
	end
	tooltipTitle = line(1, { Font = FONT_TITLE, TextSize = 22, Text = "" })
	tooltipTags = Instance.new("Frame")
	tooltipTags.LayoutOrder = 2
	tooltipTags.Size = UDim2.new(1, 0, 0, 26)
	tooltipTags.AutomaticSize = Enum.AutomaticSize.Y
	tooltipTags.BackgroundTransparency = 1
	tooltipTags.Parent = tooltip
	list(tooltipTags, true, 6).Wraps = true -- ป้ายเยอะ ขึ้นบรรทัดใหม่ได้
	tooltipDesc = line(3, { Font = FONT_BODY, TextSize = 17, TextColor3 = C.Text2, Text = "" })
	tooltipPrice = line(4, { Font = FONT_TITLE, TextSize = 22, TextColor3 = C.Green, Text = "" })
	line(5, { Font = FONT_BODY, TextSize = 15, TextColor3 = C.Text2, Text = "คลิกเพื่อเริ่มวาง" })
end

---------------------------------------------------------------------
-- แถบวางของ
---------------------------------------------------------------------

-- ปุ่มลัดเป็นแป้นคีย์เล็ก ๆ: "คลิก:วาง|R:หมุน|Q:ยกเลิก"
setControls = function(spec: string)
	if not keyRow then
		return
	end
	for _, child in keyRow:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local order = 0
	for pair in string.gmatch(spec, "[^|]+") do
		local key, action = string.match(pair, "^(.-):(.*)$")
		if key then
			order += 1
			local group = Instance.new("Frame")
			group.LayoutOrder = order
			group.BackgroundTransparency = 1
			group.Size = UDim2.fromOffset(0, 26)
			group.AutomaticSize = Enum.AutomaticSize.X
			group.Parent = keyRow
			list(group, true, 5)
			local cap = label(group, {
				LayoutOrder = 1,
				BackgroundTransparency = 0,
				BackgroundColor3 = C.Kraft,
				Font = FONT_TITLE,
				TextSize = 15,
				Text = key,
			})
			cap.Size = UDim2.fromOffset(0, 24)
			corner(cap, 6)
			stroke(cap, C.Border, 1.5)
			padding(cap, 0, 7)
			label(group, { LayoutOrder = 2, Font = FONT_BODY, TextSize = 16, TextColor3 = C.Text2, Text = action })
		end
	end
end

setPlacingTitle = function(title: string, price: string?)
	hintTitle.Text = title
	hintPrice.Text = price or ""
	hintPrice.Visible = price ~= nil and price ~= ""
end

local function buildHintBar()
	hintBar = Instance.new("Frame")
	hintBar.Name = "PlacementBar"
	hintBar.AnchorPoint = Vector2.new(0.5, 1)
	hintBar.Position = UDim2.new(0.5, 0, 1, -MARGIN)
	hintBar.Size = UDim2.fromOffset(760, 118)
	hintBar.BackgroundTransparency = 1
	hintBar.Visible = false
	hintBar.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Parent = hintBar
	Theme.OnViewportChanged(function(v)
		scale.Scale = math.clamp(math.min((v.X - 24) / 760, v.Y * 0.18 / 118), 0.6, 1.25)
	end)
	local lip = Instance.new("Frame")
	lip.Position = UDim2.fromOffset(0, 5)
	lip.Size = UDim2.new(1, 0, 1, -5)
	lip.BackgroundColor3 = C.Lip
	lip.Parent = hintBar
	corner(lip, 18)
	local face = Instance.new("Frame")
	face.Name = "Face"
	face.Size = UDim2.new(1, 0, 1, -5)
	face.BackgroundColor3 = C.Cream
	face.Active = true
	face.Parent = hintBar
	corner(face, 18)
	stroke(face, C.Border, 2)
	creamGradient(face)

	-- รูปของ (ใส่ตอนเริ่มวาง)
	local thumbFrame = Instance.new("Frame")
	thumbFrame.Name = "Thumb"
	thumbFrame.Position = UDim2.fromOffset(14, 14)
	thumbFrame.Size = UDim2.fromOffset(84, 84)
	thumbFrame.BackgroundTransparency = 1
	thumbFrame.Parent = face

	local titleRow = Instance.new("Frame")
	titleRow.Position = UDim2.fromOffset(112, 10)
	titleRow.Size = UDim2.new(1, -270, 0, 32)
	titleRow.BackgroundTransparency = 1
	titleRow.Parent = face
	list(titleRow, true, 10)
	hintTitle = label(titleRow, { LayoutOrder = 1, Font = FONT_TITLE, TextSize = 22, Text = "" })
	hintPrice = tag(titleRow, "", 2)
	hintPrice.BackgroundColor3 = C.Green
	hintPrice.TextColor3 = Color3.new(1, 1, 1)
	hintPrice.Font = FONT_TITLE
	hintPrice.TextSize = 17

	hintStatus = label(face, {
		Position = UDim2.fromOffset(112, 44),
		Size = UDim2.new(1, -270, 0, 26),
		Font = FONT_BOLD,
		TextSize = 19,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = "",
	})
	keyRow = Instance.new("Frame")
	keyRow.Position = UDim2.fromOffset(112, 76)
	keyRow.Size = UDim2.new(1, -270, 0, 28)
	keyRow.BackgroundTransparency = 1
	keyRow.ClipsDescendants = true
	keyRow.Parent = face
	list(keyRow, true, 11)

	local buttons = Instance.new("Frame")
	buttons.AnchorPoint = Vector2.new(1, 0.5)
	buttons.Position = UDim2.new(1, -14, 0.5, 0)
	buttons.Size = UDim2.fromOffset(140, 100)
	buttons.BackgroundTransparency = 1
	buttons.Parent = face
	list(buttons, false, 8)

	local rotate, rotateHolder = tactile(buttons, "หมุน", "kraft", UDim2.fromOffset(140, 46), "Rotate")
	rotateHolder.Name = "Rotate"
	rotateHolder.LayoutOrder = 1
	rotate.Activated:Connect(function()
		if placing then
			placing.Rot = (placing.Rot + 1) % 4
		end
	end)
	local cancel, cancelHolder = tactile(buttons, "ยกเลิก", "red", UDim2.fromOffset(140, 46), "Close")
	cancelHolder.LayoutOrder = 2
	cancel.Activated:Connect(function()
		BuildController.Stop()
		stopPlacing()
	end)
end

-- รูปของที่กำลังวาง (มุมซ้ายแถบวางของ)
setPlacingThumb = function(def, isBuild: boolean?)
	if hintThumb then
		hintThumb:Destroy()
	end
	local holder = hintBar:FindFirstChild("Thumb", true) :: Frame
	if isBuild then
		local model = StructureBuilder.BuildPreview(def.Kind)
		hintThumb = makePreview(def, holder, UDim2.fromScale(1, 1), UDim2.new(), model)
	else
		hintThumb = makePreview(def, holder, UDim2.fromScale(1, 1), UDim2.new())
	end
end

---------------------------------------------------------------------
-- แผงของที่เลือก
---------------------------------------------------------------------

local function buildContextPanel()
	contextPanel = Instance.new("Frame")
	contextPanel.Name = "FurnitureActions"
	contextPanel.AnchorPoint = Vector2.new(0.5, 0)
	contextPanel.Position = UDim2.new(0.5, 0, 0, 70)
	contextPanel.Size = UDim2.fromOffset(0, 0)
	contextPanel.AutomaticSize = Enum.AutomaticSize.XY
	contextPanel.BackgroundColor3 = C.Cream
	contextPanel.Visible = false
	contextPanel.Parent = gui
	corner(contextPanel, 16)
	stroke(contextPanel, C.Edge, 2)
	creamGradient(contextPanel)
	padding(contextPanel, 10, 14)
	local scale = Instance.new("UIScale")
	scale.Parent = contextPanel
	Theme.OnViewportChanged(function()
		scale.Scale = hudScale
	end)
	list(contextPanel, true, 10)

	contextTitle = label(contextPanel, { LayoutOrder = 1, Font = FONT_TITLE, TextSize = 22, Text = "" })
	local gap = Instance.new("Frame")
	gap.LayoutOrder = 2
	gap.BackgroundTransparency = 1
	gap.Size = UDim2.fromOffset(6, 10)
	gap.Parent = contextPanel

	local moveHolder
	moveButton, moveHolder = tactile(contextPanel, "ย้าย", "green", UDim2.fromOffset(122, 54), "Move")
	moveHolder.LayoutOrder = 3
	moveButton.Activated:Connect(function()
		if selected then
			local s = selected
			clearSelection()
			startPlacing(s.Def, s.Id, s.Model)
		end
	end)

	local removeHolder
	removeButton, removeHolder = tactile(contextPanel, "ขายคืน", "red", UDim2.fromOffset(238, 54), "Trash")
	removeHolder.LayoutOrder = 4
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

	local close, closeHolder = tactile(contextPanel, "", "kraft", UDim2.fromOffset(58, 54), "Close")
	closeHolder.LayoutOrder = 5
	close.Activated:Connect(clearSelection)
end

onMoneyChanged = function()
	if moneyText then
		moneyText.Text = chipMoney()
	end
	refreshCatalog(false)
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

function DecorController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "DecorGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 8
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- ซ้อนตามพี่น้องในกรอบเดียวกัน (แท็บอยู่หลัง/หน้าแท่นได้ถูกต้อง)
	gui.Parent = player:WaitForChild("PlayerGui")

	buildTopBar()
	buildHintBar()
	buildDock()
	buildTooltip()
	buildContextPanel()
	applyView()

	local _, setActive = HudController:AddButton(2, "Decor", "ตกแต่ง", Enum.KeyCode.B, Color3.fromRGB(76, 152, 98), function()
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
