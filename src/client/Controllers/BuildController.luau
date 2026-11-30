-- BuildController: โหมดก่อสร้างในแผงตกแต่ง (หมวด "ก่อสร้าง")
--   ซื้อที่ดิน : ช่องสีเขียว = ซื้อได้ (ติดกับที่ดินเดิม) คลิกเพื่อซื้อ
--   ผนัง      : กดค้างที่จุดตัดกริด แล้วลากเป็นเส้นตรง ปล่อยเมาส์ = สร้าง
--   ประตู/ประตูใหญ่/หน้าต่าง : ชี้ขอบกริด คลิกเพื่อวาง (วางทับผนังเดิม = เปลี่ยนชนิด)
--   หลังคา    : กดค้างแล้วลากเป็นสี่เหลี่ยมคลุมช่อง · เริ่มลากบนหลังคาเดิม = รื้อ
--   ทาสี      : เลือก ผนัง/พื้น/หลังคา + วัสดุ + สี ในแผงขวา แล้วคลิกหรือลากผ่านชิ้นที่จะทา
--
-- DecorController เป็นคนเรียก (เริ่ม/หยุด, ส่ง input, อัปเดตทุกเฟรม) ส่วน server ตัดสินซ้ำเสมอ (BuildService)
-- ผนังที่ทำให้ลูกค้าเดินไปเคาน์เตอร์ไม่ได้ เงาจะเป็นสีแดง (Shared/Building/PathCheck แบบเดียวกับ server)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BuildConfig = require(Shared:WaitForChild("Config"):WaitForChild("BuildConfig"))
local ShopGrid = require(Shared:WaitForChild("Building"):WaitForChild("ShopGrid"))
local PlacementRules = require(Shared.Building:WaitForChild("PlacementRules"))
local PathCheck = require(Shared.Building:WaitForChild("PathCheck"))
local StructureBuilder = require(Shared.Building:WaitForChild("StructureBuilder"))
local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))
local ShopView = require(script.Parent:WaitForChild("ShopView"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local BuildController = {}

local player = Players.LocalPlayer

export type UI = {
	SetHint: (text: string, ok: boolean) -> (),
	Open: (controls: string) -> (),
	Close: () -> (),
}

local OK_COLOR = Color3.fromRGB(80, 220, 110)
local BAD_COLOR = Color3.fromRGB(235, 70, 60)
local WALL_KINDS = { Wall = true, Door = true, BigDoor = true, Window = true }
local ROOF_PREVIEW_FADE = 0.55 -- หลังคาจาง ๆ ตอนใช้เครื่องมือหลังคา/ทาสีหลังคา

local item: BuildConfig.BuildItem? = nil
local ui: UI? = nil
local plot: Model? = nil
local preview: Folder? = nil
local busy = false
local connections: { RBXScriptConnection } = {}

-- ซื้อที่ดิน
local landTiles: { [string]: BasePart } = {}
local hoverCell: string? = nil

-- ผนัง
local vertexMarker: BasePart? = nil
local dragStart: Vector2? = nil
local ghostKeys: { string } = {}
local ghostSignature = ""
local ghostValid: { [string]: boolean } = {}
local ghostReason: string? = nil
local ghostPathOk = true

-- หลังคา
local roofStart: Vector2? = nil -- ช่องที่เริ่มลาก (cx, cz)
local roofRemoving = false
local roofKeys: { string } = {}
local roofSignature = ""

-- ทาสี
local paintTarget = "Wall"
local paintStyle: { [string]: string } = { Wall = BuildConfig.DefaultStyle.Wall, Floor = BuildConfig.DefaultStyle.Floor, Roof = BuildConfig.DefaultStyle.Roof }
local paintColor: { [string]: number } = { Wall = 0, Floor = 0, Roof = 0 }
local painting = false
local paintKeys: { string } = {}
local paintSet: { [string]: SelectionBox } = {}
local hoverBox: SelectionBox? = nil
local paintGui: ScreenGui? = nil
local paintPanel: Frame? = nil
local refreshPaintPanel: () -> () = function() end

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function getMyPlot(): Model?
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, p in plots:GetChildren() do
		if p:GetAttribute("OwnerUserId") == player.UserId then
			return p :: Model
		end
	end
	return nil
end

local function money(): number
	return player:GetAttribute("Money") or 0
end

local function invoke(...): (boolean, string)
	local remote = Remotes:WaitForChild("BuildAction") :: RemoteFunction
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

-- จุดที่เมาส์ชี้บนระนาบแนวนอนความสูง y (local ของแปลง)
local function mouseOnPlane(target: Model, y: number): Vector3?
	local frame = ShopGrid.GetFrame(target)
	if not frame then
		return nil
	end
	local ray = mouseRay()
	local origin = frame:PointToObjectSpace(ray.Origin)
	local direction = frame:VectorToObjectSpace(ray.Direction)
	if direction.Y >= -1e-4 then
		return nil
	end
	local t = (y - origin.Y) / direction.Y
	if t < 0 or t > 2000 then
		return nil
	end
	return origin + direction * t
end

local function mouseOnFloor(target: Model): Vector3?
	return mouseOnPlane(target, BuildConfig.FloorTop)
end

local function setHint(text: string, ok: boolean)
	if ui then
		ui.SetHint(text, ok)
	end
end

local function tint(model: Instance, color: Color3)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.Name ~= "DoorClear" then
			d.Color = color
		end
	end
end

local function makeGhost(kind: string): Model
	local model = StructureBuilder.BuildSegment(kind)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
			d.Material = Enum.Material.SmoothPlastic
			d.MaterialVariant = ""
			if d.Name ~= "DoorClear" then
				d.Transparency = 0.45
			end
		end
	end
	return model
end

local function clearChildren(name: string)
	local folder = preview and preview:FindFirstChild(name)
	if folder then
		folder:ClearAllChildren()
	end
end

local function subFolder(name: string): Folder
	local folder = (preview :: Folder):FindFirstChild(name)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = name
		folder.Parent = preview
	end
	return folder :: Folder
end

-- แผ่นสีบาง ๆ ทับช่อง (ซื้อที่ดิน / เงาหลังคา)
local function tile(frame: CFrame, cx: number, cz: number, y: number, color: Color3, transparency: number, thickness: number?): Part
	local x, z = ShopGrid.CellCenter(cx, cz)
	local t = Instance.new("Part")
	t.Name = ShopGrid.CellKey(cx, cz)
	t.Anchored = true
	t.CanCollide = false
	t.CanQuery = false
	t.CanTouch = false
	t.CastShadow = false
	t.Material = Enum.Material.Neon
	t.Color = color
	t.Transparency = transparency
	local h = thickness or 0.1
	t.Size = Vector3.new(ShopGrid.Cell - 0.6, h, ShopGrid.Cell - 0.6)
	t.CFrame = frame * CFrame.new(x, y + h / 2, z)
	return t
end

---------------------------------------------------------------------
-- ซื้อที่ดิน
---------------------------------------------------------------------

local function refreshLand()
	clearChildren("Land")
	table.clear(landTiles)
	hoverCell = nil
	local target = plot
	local frame = target and ShopGrid.GetFrame(target)
	if not (target and frame and preview) then
		return
	end
	local folder = subFolder("Land")
	for cx = 0, ShopGrid.Count - 1 do
		for cz = 0, ShopGrid.Count - 1 do
			if ShopGrid.CanBuyCell(target, cx, cz) then
				local t = tile(frame, cx, cz, BuildConfig.FloorTop, OK_COLOR, 0.75)
				t.Parent = folder
				landTiles[t.Name] = t
			end
		end
	end
end

local function updateLand(target: Model)
	local point = mouseOnFloor(target)
	local key = nil
	if point then
		local cx, cz = ShopGrid.CellAt(point.X, point.Z)
		key = ShopGrid.CellKey(cx, cz)
		if not landTiles[key] then
			key = nil
		end
	end
	if key ~= hoverCell then
		if hoverCell and landTiles[hoverCell] then
			landTiles[hoverCell].Transparency = 0.75
		end
		hoverCell = key
		if key then
			landTiles[key].Transparency = 0.25
		end
	end
	local price = BuildConfig.LandPrice(ShopGrid.CountOwned(target))
	if not key then
		setHint(("ชี้ช่องสีเขียวที่ติดกับร้าน · ช่องละ %s"):format(Theme.FormatMoney(price)), next(landTiles) ~= nil)
	elseif money() < price then
		setHint("เงินไม่พอ (" .. Theme.FormatMoney(price) .. ")", false)
	else
		setHint("ซื้อช่องนี้ · " .. Theme.FormatMoney(price), true)
	end
end

local function clickLand()
	local key = hoverCell
	if not key or busy then
		return
	end
	busy = true
	local ok, message = invoke("BuyLand", key)
	busy = false
	NotificationController:Show(message, if ok then "success" else "error")
end

---------------------------------------------------------------------
-- ผนัง / ประตู / หน้าต่าง
---------------------------------------------------------------------

-- ผนังชุดนี้ทำให้ลูกค้าเดินไปเคาน์เตอร์ไม่ได้ไหม (ใช้โมเดลจริงที่ชนได้ ไม่ใช่เงา)
local function checkWallPath(target: Model, kind: string, keys: { string }): boolean
	local frame = ShopGrid.GetFrame(target)
	if not frame or #keys == 0 then
		return true
	end
	local add, ignore = {}, {}
	for _, key in keys do
		local edge = ShopGrid.EdgeCFrame(key)
		local existing = ShopGrid.GetWall(target, key)
		if edge and existing then
			table.insert(ignore, existing)
		end
		if edge then
			local model = StructureBuilder.BuildSegment(kind)
			model:PivotTo(frame * edge)
			table.insert(add, model)
		end
	end
	local ok = PathCheck.Allows(target, { Add = add, Ignore = ignore })
	for _, model in add do
		model:Destroy()
	end
	return ok
end

local function setGhosts(target: Model, kind: string, keys: { string })
	local signature = table.concat(keys, "|")
	local frame = ShopGrid.GetFrame(target)
	if not frame then
		return
	end
	if signature ~= ghostSignature then
		ghostSignature = signature
		ghostKeys = keys
		clearChildren("Ghosts")
		local folder = subFolder("Ghosts")
		for _, key in keys do
			local edge = ShopGrid.EdgeCFrame(key)
			if edge then
				local ghost = makeGhost(kind)
				ghost.Name = key
				ghost:PivotTo(frame * edge * CFrame.new(0, 0.02, 0))
				ghost.Parent = folder
			end
		end
		-- ตรวจทางเดินลูกค้าเฉพาะตอนชุดผนังเปลี่ยน (หนักกว่าตรวจปกติ)
		local valid = {}
		for _, key in keys do
			if PlacementRules.ValidateEdge(target, key, kind) then
				table.insert(valid, key)
			end
		end
		ghostPathOk = checkWallPath(target, kind, valid)
	end
	-- ตรวจทุกเฟรม (ของในร้านอาจเปลี่ยน)
	table.clear(ghostValid)
	ghostReason = nil
	local folder = subFolder("Ghosts")
	for _, key in keys do
		local ok, reason = PlacementRules.ValidateEdge(target, key, kind)
		if ok and not ghostPathOk then
			ok, reason = false, PathCheck.BlockedMessage
		end
		ghostValid[key] = ok
		if not ok then
			ghostReason = ghostReason or reason
		end
		local ghost = folder:FindFirstChild(key)
		if ghost then
			tint(ghost, if ok then OK_COLOR else BAD_COLOR)
		end
	end
end

local function validCount(): number
	local count = 0
	for _, key in ghostKeys do
		if ghostValid[key] then
			count += 1
		end
	end
	return count
end

local function showMarker(target: Model, vertex: Vector2?)
	local frame = ShopGrid.GetFrame(target)
	if not vertexMarker then
		local marker = Instance.new("Part")
		marker.Name = "VertexMarker"
		marker.Shape = Enum.PartType.Cylinder
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker.CanTouch = false
		marker.CastShadow = false
		marker.Material = Enum.Material.Neon
		marker.Color = Color3.fromRGB(255, 220, 90)
		marker.Size = Vector3.new(0.3, 2.2, 2.2)
		marker.Parent = preview
		vertexMarker = marker
	end
	local marker = vertexMarker :: BasePart
	if vertex and frame then
		local x, z = ShopGrid.VertexPosition(vertex)
		marker.CFrame = frame * CFrame.new(x, BuildConfig.FloorTop + 0.15, z) * CFrame.Angles(0, 0, math.pi / 2)
		marker.Transparency = 0.1
	else
		marker.Transparency = 1
	end
end

-- จุดปลายของเส้นที่ลาก: ยึดแนวที่ลากไกลกว่า และยาวไม่เกิน MaxWallBatch ช่อง
local function dragEnd(start: Vector2, point: Vector3): Vector2
	local cell = ShopGrid.Cell
	local sx, sz = ShopGrid.VertexPosition(start)
	local dx, dz = point.X - sx, point.Z - sz
	local limit = BuildConfig.MaxWallBatch
	if math.abs(dx) >= math.abs(dz) then
		local steps = math.clamp(math.round(dx / cell), -limit, limit)
		return Vector2.new(math.clamp(start.X + steps, 0, ShopGrid.Count), start.Y)
	end
	local steps = math.clamp(math.round(dz / cell), -limit, limit)
	return Vector2.new(start.X, math.clamp(start.Y + steps, 0, ShopGrid.Count))
end

local function updateWall(target: Model, kind: string)
	local point = mouseOnFloor(target)
	local price = BuildConfig.PriceOf(kind)
	if kind == "Wall" then
		if not point then
			showMarker(target, nil)
			setGhosts(target, kind, {})
			setHint("ชี้เมาส์ไปที่พื้นแปลงของคุณ", false)
			return
		end
		local start = dragStart
		if not start then
			showMarker(target, ShopGrid.NearestVertex(point.X, point.Z))
			setGhosts(target, kind, {})
			setHint(("กดค้างที่จุดตัดกริดแล้วลากเพื่อสร้างผนัง · ช่องละ %s"):format(Theme.FormatMoney(price)), true)
			return
		end
		local finish = dragEnd(start, point)
		showMarker(target, finish)
		setGhosts(target, kind, ShopGrid.EdgesBetween(start, finish))
	else
		showMarker(target, nil)
		local key = point and ShopGrid.NearestEdge(point.X, point.Z)
		setGhosts(target, kind, if key then { key } else {})
		if not key then
			setHint("ชี้เมาส์ไปที่เส้นกริดในแปลงของคุณ", false)
			return
		end
	end

	local count = validCount()
	local cost = count * price
	if #ghostKeys == 0 then
		setHint("ลากต่อเพื่อสร้างผนัง", true)
	elseif count == 0 then
		setHint("วางไม่ได้: " .. (ghostReason or "ตำแหน่งนี้"), false)
	elseif money() < cost then
		setHint("เงินไม่พอ (" .. Theme.FormatMoney(cost) .. ")", false)
	elseif count < #ghostKeys then
		setHint(("วางได้ %d/%d ช่อง · %s · %s"):format(count, #ghostKeys, Theme.FormatMoney(cost), ghostReason or ""), true)
	else
		setHint(("วางได้ %d ช่อง · %s"):format(count, Theme.FormatMoney(cost)), true)
	end
end

local function commitWalls(kind: string)
	local keys = {}
	for _, key in ghostKeys do
		if ghostValid[key] then
			table.insert(keys, key)
		end
	end
	if #keys == 0 then
		if #ghostKeys > 0 then
			NotificationController:Show("วางไม่ได้: " .. (ghostReason or "ตำแหน่งนี้"), "error")
		end
		return
	end
	busy = true
	local ok, message = invoke("PlaceWalls", kind, keys)
	busy = false
	NotificationController:Show(message, if ok then "success" else "error")
	ghostSignature = "" -- วาดเงาใหม่หลังของจริงขึ้น
end

---------------------------------------------------------------------
-- หลังคา
---------------------------------------------------------------------

local function hasRoof(target: Model, key: string): boolean
	local roofs = target:FindFirstChild("Roofs")
	return roofs ~= nil and roofs:FindFirstChild(key) ~= nil
end

-- ช่องที่เมาส์ชี้ โดยมองที่ระนาบความสูง y (หลังคา) · กล้องต่ำกว่าหลังคา (ยิงไม่ถึงระนาบ) → ใช้ระนาบพื้นแทน
local function cellUnderMouse(target: Model, y: number): (number?, number?)
	local point = mouseOnPlane(target, y) or mouseOnPlane(target, BuildConfig.FloorTop)
	if not point then
		return nil, nil
	end
	local cx, cz = ShopGrid.CellAt(point.X, point.Z)
	if not ShopGrid.InRange(cx, cz) then
		return nil, nil
	end
	return cx, cz
end

local function setRoofGhosts(target: Model, cells: { Vector2 }, removing: boolean)
	local frame = ShopGrid.GetFrame(target)
	if not frame then
		return
	end
	-- ช่องที่ทำได้จริง: มุง = เป็นเจ้าของและยังไม่มีหลังคา, รื้อ = มีหลังคา
	local keys = {}
	local parts = {}
	for _, c in cells do
		local key = ShopGrid.CellKey(c.X, c.Y)
		local owned = ShopGrid.Owns(target, c.X, c.Y)
		local roofed = hasRoof(target, key)
		local ok = if removing then roofed else owned and not roofed
		if ok then
			table.insert(keys, key)
		end
		if ok or (not removing and not owned) then
			table.insert(parts, { c = c, ok = ok })
		end
	end
	local signature = (if removing then "-" else "+") .. table.concat(keys, "|") .. "#" .. #parts
	roofKeys = keys
	if signature == roofSignature then
		return
	end
	roofSignature = signature
	clearChildren("Roof")
	local folder = subFolder("Roof")
	for _, entry in parts do
		local color = if not entry.ok then BAD_COLOR elseif removing then BAD_COLOR else OK_COLOR
		local t = tile(frame, entry.c.X, entry.c.Y, BuildConfig.RoofBottom, color, if removing then 0.35 else 0.5, BuildConfig.RoofThickness + 0.1)
		t.Material = Enum.Material.SmoothPlastic
		t.Parent = folder
	end
end

local function updateRoof(target: Model)
	local price = BuildConfig.PriceOf("Roof")
	local refund = math.floor(price * 0.5)
	local cx, cz = cellUnderMouse(target, BuildConfig.RoofTop)
	if not roofStart then
		if not (cx and cz) then
			setRoofGhosts(target, {}, false)
			setHint("ชี้เมาส์ไปเหนือที่ดินของร้าน", false)
			return
		end
		local key = ShopGrid.CellKey(cx :: number, cz :: number)
		local removing = hasRoof(target, key)
		setRoofGhosts(target, { Vector2.new(cx :: number, cz :: number) }, removing)
		if removing then
			setHint(("กดค้างแล้วลาก = รื้อหลังคา · คืนช่องละ %s"):format(Theme.FormatMoney(refund)), true)
		elseif ShopGrid.Owns(target, cx :: number, cz :: number) then
			setHint(("กดค้างแล้วลากเป็นสี่เหลี่ยมเพื่อมุงหลังคา · ช่องละ %s"):format(Theme.FormatMoney(price)), true)
		else
			setHint("มุงได้เฉพาะช่องในที่ดินของร้าน", false)
		end
		return
	end
	local start = roofStart :: Vector2
	local endX, endZ = cx or start.X, cz or start.Y
	local cells = {}
	for x = math.min(start.X, endX), math.max(start.X, endX) do
		for z = math.min(start.Y, endZ), math.max(start.Y, endZ) do
			table.insert(cells, Vector2.new(x, z))
		end
	end
	if #cells > BuildConfig.MaxBatch then
		setRoofGhosts(target, {}, roofRemoving)
		setHint(("ลากได้ครั้งละไม่เกิน %d ช่อง"):format(BuildConfig.MaxBatch), false)
		return
	end
	setRoofGhosts(target, cells, roofRemoving)
	local count = #roofKeys
	if count == 0 then
		setHint(if roofRemoving then "ไม่มีหลังคาให้รื้อในกรอบนี้" else "ไม่มีช่องที่มุงได้ในกรอบนี้", false)
	elseif roofRemoving then
		setHint(("รื้อหลังคา %d ช่อง · ได้คืน %s"):format(count, Theme.FormatMoney(refund * count)), true)
	elseif money() < price * count then
		setHint("เงินไม่พอ (" .. Theme.FormatMoney(price * count) .. ")", false)
	else
		setHint(("มุงหลังคา %d ช่อง · %s"):format(count, Theme.FormatMoney(price * count)), true)
	end
end

local function commitRoof()
	local keys = roofKeys
	local removing = roofRemoving
	roofStart = nil
	roofSignature = ""
	if #keys == 0 then
		return
	end
	busy = true
	local ok, message = invoke(if removing then "RemoveRoofs" else "PlaceRoofs", keys)
	busy = false
	NotificationController:Show(message, if ok then "success" else "error")
end

---------------------------------------------------------------------
-- ทาสี
---------------------------------------------------------------------

local TARGETS = {
	{ Id = "Wall", Name = "ผนัง", Folder = "Walls" },
	{ Id = "Floor", Name = "พื้น", Folder = "Cells" },
	{ Id = "Roof", Name = "หลังคา", Folder = "Roofs" },
}

local function currentStyle(): BuildConfig.Style
	return BuildConfig.ResolveStyle(paintTarget, paintStyle[paintTarget])
end

-- ชิ้นที่เมาส์ชี้ (key, instance ที่ใช้ไฮไลต์)
local function pieceUnderMouse(target: Model): (string?, Instance?)
	if paintTarget == "Wall" then
		local walls = target:FindFirstChild("Walls")
		if not walls then
			return nil, nil
		end
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { walls }
		local ray = mouseRay()
		local result = workspace:Raycast(ray.Origin, ray.Direction * 600, params)
		if not result then
			return nil, nil
		end
		local segment: Instance = result.Instance
		while segment.Parent and segment.Parent ~= walls do
			segment = segment.Parent
		end
		if segment.Parent ~= walls then
			return nil, nil
		end
		return segment.Name, segment
	end
	local y = if paintTarget == "Floor" then BuildConfig.FloorTop else BuildConfig.RoofTop
	local cx, cz = cellUnderMouse(target, y)
	if not (cx and cz) then
		return nil, nil
	end
	local key = ShopGrid.CellKey(cx :: number, cz :: number)
	local folder = target:FindFirstChild(if paintTarget == "Floor" then "Cells" else "Roofs")
	local inst = folder and folder:FindFirstChild(key)
	if not inst then
		return nil, nil
	end
	return key, inst
end

-- ชิ้นนี้เป็นแบบ+สีที่เลือกอยู่แล้วไหม (ทาซ้ำไม่คิดเงิน)
local function alreadyPainted(inst: Instance): boolean
	return inst:GetAttribute("Style") == currentStyle().Id and (inst:GetAttribute("Color") or 0) == paintColor[paintTarget]
end

local function makeBox(inst: Instance?, color: Color3, thickness: number): SelectionBox
	local box = Instance.new("SelectionBox")
	box.Adornee = inst :: any
	box.Color3 = color
	box.LineThickness = thickness
	box.SurfaceColor3 = color
	box.SurfaceTransparency = 0.7
	box.Parent = preview
	return box
end

local function clearPaintSelection()
	for _, box in paintSet do
		box:Destroy()
	end
	table.clear(paintSet)
	table.clear(paintKeys)
end

local function paintColorPreview(): Color3
	return BuildConfig.ResolveColor(currentStyle(), paintColor[paintTarget])
end

local function chargeable(target: Model): number
	local count = 0
	local folderName = if paintTarget == "Wall" then "Walls" elseif paintTarget == "Floor" then "Cells" else "Roofs"
	local folder = target:FindFirstChild(folderName)
	for _, key in paintKeys do
		local inst = folder and folder:FindFirstChild(key)
		if inst and not alreadyPainted(inst) then
			count += 1
		end
	end
	return count
end

local function updatePaint(target: Model)
	local key, inst = pieceUnderMouse(target)
	local style = currentStyle()
	if hoverBox then
		hoverBox.Adornee = inst :: any
		hoverBox.Color3 = paintColorPreview()
		hoverBox.SurfaceColor3 = paintColorPreview()
	end
	if painting and key and inst and not paintSet[key] and #paintKeys < BuildConfig.MaxBatch then
		paintSet[key] = makeBox(inst, paintColorPreview(), 0.08)
		table.insert(paintKeys, key)
	end
	local targetName = if paintTarget == "Wall" then "ผนัง" elseif paintTarget == "Floor" then "พื้น" else "หลังคา"
	if painting then
		local count = chargeable(target)
		local cost = count * style.Price
		if count == 0 then
			setHint("ลากผ่าน" .. targetName .. "ที่จะทา (ชิ้นที่เป็นแบบนี้แล้วไม่คิดเงิน)", #paintKeys > 0)
		elseif money() < cost then
			setHint("เงินไม่พอ (" .. Theme.FormatMoney(cost) .. ")", false)
		else
			setHint(("ทา%s %d ชิ้น · %s"):format(targetName, count, Theme.FormatMoney(cost)), true)
		end
	elseif inst then
		if alreadyPainted(inst) then
			setHint(targetName .. "นี้เป็น" .. style.Name .. "สีนี้อยู่แล้ว", false)
		else
			setHint(("คลิกหรือลากเพื่อทา%s · %s · ชิ้นละ %s"):format(targetName, style.Name, Theme.FormatMoney(style.Price)), money() >= style.Price)
		end
	else
		local where = if paintTarget == "Roof" then "หลังคาของร้าน (มุงหลังคาก่อน)" else targetName .. "ในร้านของคุณ"
		setHint("ชี้เมาส์ไปที่" .. where, false)
	end
end

local function commitPaint(target: Model)
	painting = false
	local keys = table.clone(paintKeys)
	local count = chargeable(target)
	clearPaintSelection()
	if #keys == 0 then
		return
	end
	if count == 0 then
		NotificationController:Show("ชิ้นที่เลือกเป็นแบบนี้อยู่แล้ว", "error")
		return
	end
	busy = true
	local ok, message = invoke("Paint", paintTarget, currentStyle().Id, paintColor[paintTarget], keys)
	busy = false
	NotificationController:Show(message, if ok then "success" else "error")
end

-- แผงเลือก ผนัง/พื้น/หลังคา + วัสดุ + สี (ด้านขวาของจอ แทนที่แผงตกแต่งระหว่างทาสี)
local function buildPaintPanel()
	local gui = Instance.new("ScreenGui")
	gui.Name = "PaintGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 9
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")
	paintGui = gui

	local panel = Instance.new("Frame")
	panel.Name = "PaintPanel"
	panel.AnchorPoint = Vector2.new(1, 0.5)
	panel.Position = UDim2.new(1, -16, 0.5, 0)
	panel.Size = UDim2.fromOffset(340, 470)
	panel.BackgroundColor3 = Theme.Colors.Panel
	panel.Parent = gui
	paintPanel = panel
	Theme.Corner(panel, 18)
	Theme.Stroke(panel, Theme.Colors.Stroke, 3)
	Theme.AutoScale(panel, function(v)
		-- ย่อแบบเดียวกับแผงตกแต่ง: พอดีความสูงจอ ไม่เล็กเกินอ่าน
		return math.clamp(math.min(1, v.Y * 0.85 / 470), 0.5, 1)
	end)

	Theme.Text(panel, {
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.new(1, -32, 0, 28),
		Font = Theme.Fonts.Title,
		TextSize = 22,
		TextColor3 = Theme.Colors.Accent,
		Text = "🎨 ทาสี / เปลี่ยนวัสดุ",
	})

	-- เลือกว่าจะทาอะไร
	local tabs = Instance.new("Frame")
	tabs.Position = UDim2.fromOffset(16, 48)
	tabs.Size = UDim2.new(1, -32, 0, 40)
	tabs.BackgroundTransparency = 1
	tabs.Parent = panel
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 8)
	tabLayout.Parent = tabs
	local tabButtons: { [string]: TextButton } = {}
	for _, t in TARGETS do
		local b = Theme.Button(tabs, t.Name, "secondary", UDim2.fromOffset(96, 40))
		b.TextSize = 17
		tabButtons[t.Id] = b
		b.Activated:Connect(function()
			paintTarget = t.Id
			clearPaintSelection()
			ShopView.SetRoofOverride(if t.Id == "Roof" then ROOF_PREVIEW_FADE else nil)
			refreshPaintPanel()
		end)
	end

	Theme.Text(panel, {
		Position = UDim2.fromOffset(16, 98),
		Size = UDim2.new(1, -32, 0, 20),
		TextSize = 15,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = "วัสดุ (ราคาต่อชิ้น)",
	})
	local styleGrid = Instance.new("Frame")
	styleGrid.Position = UDim2.fromOffset(16, 122)
	styleGrid.Size = UDim2.new(1, -32, 0, 150)
	styleGrid.BackgroundTransparency = 1
	styleGrid.Parent = panel
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(148, 44)
	grid.CellPadding = UDim2.fromOffset(12, 8)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = styleGrid

	Theme.Text(panel, {
		Position = UDim2.fromOffset(16, 282),
		Size = UDim2.new(1, -32, 0, 20),
		TextSize = 15,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = "สี",
	})
	local swatches = Instance.new("Frame")
	swatches.Position = UDim2.fromOffset(16, 306)
	swatches.Size = UDim2.new(1, -32, 0, 100)
	swatches.BackgroundTransparency = 1
	swatches.Parent = panel
	local swatchGrid = Instance.new("UIGridLayout")
	swatchGrid.CellSize = UDim2.fromOffset(38, 38)
	swatchGrid.CellPadding = UDim2.fromOffset(6, 8)
	swatchGrid.SortOrder = Enum.SortOrder.LayoutOrder
	swatchGrid.Parent = swatches

	local info = Theme.Text(panel, {
		Position = UDim2.fromOffset(16, 414),
		Size = UDim2.new(1, -32, 0, 44),
		TextWrapped = true,
		TextSize = 14,
		Font = Theme.Fonts.Body,
		TextColor3 = Theme.Colors.Muted,
		Text = "",
	})

	local swatchButtons: { [number]: TextButton } = {}
	for index = 0, #BuildConfig.Palette do
		local b = Instance.new("TextButton")
		b.LayoutOrder = index
		b.AutoButtonColor = false
		b.Text = if index == 0 then "เดิม" else ""
		b.Font = Theme.Fonts.Bold
		b.TextSize = 13
		b.TextColor3 = Color3.new(1, 1, 1)
		b.TextStrokeTransparency = 0.3
		b.BackgroundColor3 = if index == 0 then Theme.Colors.PanelLighter else BuildConfig.Palette[index]
		b.Parent = swatches
		Theme.Corner(b, 19)
		Theme.Stroke(b, Theme.Colors.Stroke, 2)
		swatchButtons[index] = b
		b.Activated:Connect(function()
			paintColor[paintTarget] = index
			refreshPaintPanel()
		end)
	end

	refreshPaintPanel = function()
		for id, b in tabButtons do
			Theme.SetButtonVariant(b, if id == paintTarget then "primary" else "secondary")
		end
		for _, child in styleGrid:GetChildren() do
			if child:IsA("GuiButton") then
				child:Destroy()
			end
		end
		for order, style in BuildConfig.Styles[paintTarget] do
			local b = Instance.new("TextButton")
			b.LayoutOrder = order
			b.AutoButtonColor = false
			b.Text = ("%s  %s"):format(style.Name, Theme.FormatMoney(style.Price))
			b.Font = Theme.Fonts.Bold
			b.TextSize = 15
			b.TextColor3 = Color3.new(1, 1, 1)
			b.TextStrokeTransparency = 0.2
			b.BackgroundColor3 = style.Color:Lerp(Color3.new(0, 0, 0), 0.25)
			b.Parent = styleGrid
			Theme.Corner(b, 10)
			local selected = style.Id == paintStyle[paintTarget]
			Theme.Stroke(b, if selected then Theme.Colors.Accent else Theme.Colors.Stroke, if selected then 4 else 2)
			b.Activated:Connect(function()
				paintStyle[paintTarget] = style.Id
				refreshPaintPanel()
			end)
		end
		for index, b in swatchButtons do
			local stroke = b:FindFirstChildOfClass("UIStroke")
			local selected = index == paintColor[paintTarget]
			if stroke then
				stroke.Color = if selected then Theme.Colors.Accent else Theme.Colors.Stroke
				stroke.Thickness = if selected then 4 else 2
			end
		end
		local swatch = swatchButtons[0]
		swatch.BackgroundColor3 = currentStyle().Color
		info.Text = ("%s · ชิ้นละ %s · คลิกหรือลากบน%sในร้าน"):format(currentStyle().Name, Theme.FormatMoney(currentStyle().Price), if paintTarget == "Wall" then "ผนัง" elseif paintTarget == "Floor" then "พื้น" else "หลังคา")
		if hoverBox then
			hoverBox.Color3 = paintColorPreview()
		end
	end
	refreshPaintPanel()
end

---------------------------------------------------------------------
-- Public (DecorController เรียก)
---------------------------------------------------------------------

function BuildController.IsActive(): boolean
	return item ~= nil
end

function BuildController.Stop()
	if not item then
		return
	end
	item = nil
	dragStart = nil
	ghostKeys = {}
	ghostSignature = ""
	ghostPathOk = true
	vertexMarker = nil
	roofStart = nil
	roofKeys = {}
	roofSignature = ""
	painting = false
	clearPaintSelection()
	hoverBox = nil
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)
	if preview then
		preview:Destroy()
		preview = nil
	end
	table.clear(landTiles)
	if paintGui then
		paintGui.Enabled = false
	end
	ShopView.SetRoofOverride(nil)
	local current = ui
	ui = nil
	if current then
		current.Close()
	end
end

function BuildController.Start(newItem: BuildConfig.BuildItem, newUi: UI)
	BuildController.Stop()
	plot = getMyPlot()
	if not plot then
		NotificationController:Show("ยังไม่มีร้าน เลือกแปลงก่อนนะ", "error")
		newUi.Close()
		return
	end
	item = newItem
	ui = newUi
	preview = Instance.new("Folder")
	preview.Name = "BuildPreview"
	preview.Parent = workspace

	if newItem.Kind == "Land" then
		newUi.Open("คลิกซ้าย: ซื้อช่อง   ·   Q: เลิก")
		refreshLand()
		-- ซื้อแล้ว (ช่องใหม่มาจาก server) → วาดช่องที่ซื้อได้ใหม่
		local cells = (plot :: Model):FindFirstChild("Cells")
		if cells then
			table.insert(connections, cells.ChildAdded:Connect(function()
				task.defer(refreshLand)
			end))
		end
	elseif newItem.Kind == "Wall" then
		newUi.Open("กดค้าง + ลาก: สร้างผนัง   ·   Q: เลิก   ·   ทุบผนัง: ออกจากโหมดนี้แล้วคลิกผนัง")
	elseif newItem.Kind == "Roof" then
		ShopView.SetRoofOverride(ROOF_PREVIEW_FADE)
		newUi.Open("กดค้าง + ลาก: มุงหลังคา (เริ่มบนหลังคาเดิม = รื้อ)   ·   Q: เลิก")
		local roofs = (plot :: Model):FindFirstChild("Roofs")
		if roofs then
			-- หลังคาเปลี่ยน (มุง/รื้อเสร็จ) → วาดเงาใหม่
			table.insert(connections, roofs.ChildAdded:Connect(function()
				roofSignature = ""
			end))
			table.insert(connections, roofs.ChildRemoved:Connect(function()
				roofSignature = ""
			end))
		end
	elseif newItem.Kind == "Paint" then
		if not paintGui then
			buildPaintPanel()
		end
		refreshPaintPanel()
		ShopView.SetRoofOverride(if paintTarget == "Roof" then ROOF_PREVIEW_FADE else nil)
		hoverBox = makeBox(nil, paintColorPreview(), 0.05)
		local gui = paintGui :: ScreenGui
		gui.Enabled = true
		newUi.Open("คลิก/ลาก: ทา   ·   เลือกวัสดุกับสีในแผงขวา   ·   Q: เลิก")
	else
		newUi.Open("คลิกซ้ายที่เส้นกริด: วาง (ทับผนังเดิมได้)   ·   Q: เลิก")
	end
end

function BuildController.Update()
	local current = item
	local target = plot
	if not current or not target then
		return
	end
	if target:GetAttribute("OwnerUserId") ~= player.UserId then
		BuildController.Stop()
		return
	end
	if current.Kind == "Land" then
		updateLand(target)
	elseif current.Kind == "Roof" then
		updateRoof(target)
	elseif current.Kind == "Paint" then
		updatePaint(target)
	elseif WALL_KINDS[current.Kind] then
		updateWall(target, current.Kind)
	end
end

function BuildController.MouseDown()
	local current = item
	local target = plot
	if not current or not target or busy then
		return
	end
	if current.Kind == "Land" then
		task.spawn(clickLand)
	elseif current.Kind == "Wall" then
		local point = mouseOnFloor(target)
		if point then
			dragStart = ShopGrid.NearestVertex(point.X, point.Z)
		end
	elseif current.Kind == "Roof" then
		local cx, cz = cellUnderMouse(target, BuildConfig.RoofTop)
		if cx and cz then
			roofStart = Vector2.new(cx, cz)
			roofRemoving = hasRoof(target, ShopGrid.CellKey(cx, cz))
			roofSignature = ""
		end
	elseif current.Kind == "Paint" then
		clearPaintSelection()
		painting = true
	else
		task.spawn(commitWalls, current.Kind)
	end
end

function BuildController.MouseUp()
	local current = item
	local target = plot
	if not current or not target then
		return
	end
	if current.Kind == "Wall" and dragStart then
		dragStart = nil
		task.spawn(commitWalls, current.Kind)
	elseif current.Kind == "Roof" and roofStart then
		updateRoof(target) -- เก็บช่องล่าสุดก่อนปล่อย
		task.spawn(commitRoof)
	elseif current.Kind == "Paint" and painting then
		updatePaint(target)
		task.spawn(commitPaint, target)
	end
end

return BuildController
