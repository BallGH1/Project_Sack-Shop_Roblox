-- PlacementRules: กติกาการวางของตกแต่งและผนัง ใช้ร่วมกันทั้ง client (เงาเขียว/แดง) และ server (ตัดสินจริง)
--
-- ตำแหน่งที่ส่งไป server ไม่ใช่ CFrame แต่เป็นค่าเทียบกับแปลง (server คำนวณ CFrame เอง กันโกง):
--   ของวางพื้น : { X, Z, Rot }           X/Z = ตำแหน่ง local ของแปลง (ดู ShopGrid), Rot = 0..3 (หมุนทีละ 90°)
--   ของติดผนัง : { Wall, Side, U, V }    Wall = key ของขอบผนัง, Side = ±1 (ฝั่งไหนของผนัง)
--                                         U = แนวนอนตามผนัง, V = ความสูงกลางชิ้นจากพื้นในร้าน
--
-- กติกา:
--   ของวางพื้น  ทุกส่วนต้องอยู่บนช่องที่เป็นเจ้าของ ไม่ทับผนัง/ช่องประตู/ของอื่น
--   ของติดผนัง  ต้องติดผนังทึบ (BuildConfig.CanHang) ของร้านเรา ฝั่งไหนก็ได้ (ป้ายหน้าร้านติดด้านนอกได้) ไม่เลยขอบผนัง
--   ผนัง        ขอบต้องติดช่องที่เป็นเจ้าของอย่างน้อย 1 ฝั่ง ไม่ทับของ

local Shared = script.Parent.Parent
local BuildConfig = require(Shared.Config.BuildConfig)
local ShopGrid = require(script.Parent.ShopGrid)

local PlacementRules = {}

PlacementRules.Grid = 0.5

local FLOOR_TOP = BuildConfig.FloorTop
local T = BuildConfig.WallThickness
local CELL = BuildConfig.CellSize
local TOP = BuildConfig.FloorTop + BuildConfig.WallHeight
local POST_CLEAR = BuildConfig.PostSize / 2

local function snap(value: number): number
	return math.round(value / PlacementRules.Grid) * PlacementRules.Grid
end
PlacementRules.Snap = snap

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and math.abs(n) < 1000
end

-- ความสูงพื้นในร้าน (world Y)
function PlacementRules.FloorY(plot: Instance): number?
	local frame = ShopGrid.GetFrame(plot)
	return if frame then frame.Y + FLOOR_TOP else nil
end

-- กรอบของผนังที่หันไปฝั่ง side: -Z ของ CFrame ชี้ออกจากผนัง, X = แนวผนัง, Y = 0 ที่พื้นในร้าน
function PlacementRules.WallFaceFrame(plot: Instance, key: string, side: number): CFrame?
	local frame = ShopGrid.GetFrame(plot)
	local edge = ShopGrid.EdgeCFrame(key)
	if not (frame and edge) then
		return nil
	end
	local turn = if side > 0 then CFrame.Angles(0, math.pi, 0) else CFrame.identity
	return frame * edge * turn * CFrame.new(0, FLOOR_TOP, 0)
end

function PlacementRules.FloorCFrame(plot: Instance, def, x: number, z: number, rot: number): CFrame?
	local frame = ShopGrid.GetFrame(plot)
	if not frame then
		return nil
	end
	return frame * CFrame.new(snap(x), FLOOR_TOP + def.Size.Y / 2, snap(z)) * CFrame.Angles(0, (rot % 4) * math.pi / 2, 0)
end

function PlacementRules.WallCFrame(plot: Instance, def, key: string, side: number, u: number, v: number): CFrame?
	local face = PlacementRules.WallFaceFrame(plot, key, side)
	if not face then
		return nil
	end
	-- ด้านหลังชิ้น (+Z) แนบผิวผนังพอดี
	return face * CFrame.new(snap(u), snap(v), -(T / 2 + def.Size.Z / 2))
end

-- คำนวณ CFrame จากข้อมูลที่บันทึกไว้ คืน CFrame หรือ nil ถ้าใช้ไม่ได้
function PlacementRules.ResolveEntry(plot: Instance, def, entry): CFrame?
	if def.Surface == "Floor" then
		if type(entry.X) ~= "number" or type(entry.Z) ~= "number" or type(entry.Rot) ~= "number" then
			return nil
		end
		return PlacementRules.FloorCFrame(plot, def, entry.X, entry.Z, entry.Rot)
	end
	if not ShopGrid.ParseEdge(entry.Wall) or type(entry.U) ~= "number" or type(entry.V) ~= "number" then
		return nil
	end
	return PlacementRules.WallCFrame(plot, def, entry.Wall, if entry.Side == 1 then 1 else -1, entry.U, entry.V)
end

-- ตรวจ/ทำความสะอาดข้อมูลตำแหน่งที่ client ส่งมา คืน entry ใหม่ หรือ nil
function PlacementRules.Sanitize(def, payload: any)
	if type(payload) ~= "table" then
		return nil
	end
	if def.Surface == "Floor" then
		if not (isFinite(payload.X) and isFinite(payload.Z) and isFinite(payload.Rot)) then
			return nil
		end
		return { Type = def.Id, X = snap(payload.X), Z = snap(payload.Z), Rot = math.floor(payload.Rot) % 4 }
	end
	if not (ShopGrid.ParseEdge(payload.Wall) and (payload.Side == 1 or payload.Side == -1) and isFinite(payload.U) and isFinite(payload.V)) then
		return nil
	end
	return { Type = def.Id, Wall = payload.Wall, Side = payload.Side, U = snap(payload.U), V = snap(payload.V) }
end

local function folders(plot: Instance, names: { string }): { Instance }
	local list = {}
	for _, name in names do
		local container = plot:FindFirstChild(name)
		if container then
			table.insert(list, container)
		end
	end
	return list
end

-- ของที่ทับกล่องนี้ (ไม่นับ ignore) คืนชิ้นแรกที่เจอ
local function firstOverlap(cframe: CFrame, size: Vector3, include: { Instance }, ignore: Instance?): BasePart?
	if #include == 0 then
		return nil
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	local shrink = Vector3.new(0.1, 0.1, 0.1)
	for _, hit in workspace:GetPartBoundsInBox(cframe, size - shrink, params) do
		if not (ignore and hit:IsDescendantOf(ignore)) then
			return hit
		end
	end
	return nil
end

local function overlapReason(hit: BasePart): string
	if hit.Name == "DoorClear" then
		return "ตรงนี้ต้องเว้นทางเข้าประตู"
	end
	local walls = hit:FindFirstAncestor("Walls")
	if walls then
		return "ทับผนังอยู่"
	end
	return "ทับของอื่นอยู่"
end

-- ตรวจว่าวางของตกแต่งได้ไหม: entry = ข้อมูลตำแหน่ง (ผ่าน Sanitize แล้ว), ignore = โมเดลตัวเองตอนย้าย
function PlacementRules.Validate(plot: Instance, def, entry, cframe: CFrame, ignore: Instance?): (boolean, string?)
	if def.Surface == "Floor" then
		local hx, hz = def.Size.X / 2, def.Size.Z / 2
		if entry.Rot % 2 == 1 then
			hx, hz = hz, hx
		end
		local c0x, c0z = ShopGrid.CellAt(entry.X - hx + 0.01, entry.Z - hz + 0.01)
		local c1x, c1z = ShopGrid.CellAt(entry.X + hx - 0.01, entry.Z + hz - 0.01)
		for cx = c0x, c1x do
			for cz = c0z, c1z do
				if not ShopGrid.Owns(plot, cx, cz) then
					return false, "ต้องวางบนที่ดินของร้าน (ซื้อที่เพิ่มได้ในหมวดก่อสร้าง)"
				end
			end
		end
		if def.FrontEdge and (entry.Rot % 2 == 1 or entry.Z - hz > -ShopGrid.Half + 2) then
			return false, "ต้องวางติดถนนหน้าแปลง หันหัวออกถนน"
		end
		local hit = firstOverlap(cframe, def.Size, folders(plot, { "Furniture", "Walls" }), ignore)
		if hit then
			return false, overlapReason(hit)
		end
		return true, nil
	end

	-- ติดผนัง
	local wall = ShopGrid.GetWall(plot, entry.Wall)
	if not wall then
		return false, "ต้องติดบนผนังของร้าน"
	end
	if not BuildConfig.CanHang(wall:GetAttribute("Kind")) then
		return false, "ติดได้เฉพาะผนังทึบ (ไม่ใช่ประตู หน้าต่าง หรือรั้ว)"
	end
	if math.abs(entry.U) + def.Size.X / 2 > CELL / 2 - POST_CLEAR + 0.01 then
		return false, "เลยขอบผนัง"
	end
	if entry.V - def.Size.Y / 2 < 0.3 - 0.01 or entry.V + def.Size.Y / 2 > BuildConfig.WallHeight - 0.2 + 0.01 then
		return false, "เลยขอบผนัง"
	end
	local hit = firstOverlap(cframe, def.Size, folders(plot, { "Furniture" }), ignore)
	if hit then
		return false, overlapReason(hit)
	end
	return true, nil
end

-- ของที่ติดอยู่บนผนังช่วงนี้ (อ่านจาก attribute WallKey ของโมเดล)
function PlacementRules.ItemsOnWall(plot: Instance, key: string): { Model }
	local list = {}
	local folder = plot:FindFirstChild("Furniture")
	if folder then
		for _, model in folder:GetChildren() do
			if model:IsA("Model") and model:GetAttribute("WallKey") == key then
				table.insert(list, model)
			end
		end
	end
	return list
end

-- กล่องของผนัง 1 ช่วง (world) สำหรับตรวจทับของ
function PlacementRules.SegmentBox(plot: Instance, key: string): (CFrame?, Vector3)
	local frame = ShopGrid.GetFrame(plot)
	local edge = ShopGrid.EdgeCFrame(key)
	if not (frame and edge) then
		return nil, Vector3.zero
	end
	return frame * edge * CFrame.new(0, TOP / 2, 0), Vector3.new(CELL - 0.2, TOP, T)
end

-- ตรวจว่าวางผนังชนิด kind ที่ขอบนี้ได้ไหม (ถ้ามีผนังชนิดอื่นอยู่แล้ว = เปลี่ยนชนิด)
function PlacementRules.ValidateEdge(plot: Instance, key: string, kind: string): (boolean, string?)
	if not ShopGrid.ParseEdge(key) then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	local ax, az = ShopGrid.EdgeSideCell(key, -1)
	local bx, bz = ShopGrid.EdgeSideCell(key, 1)
	local ownsA = ax ~= nil and ShopGrid.Owns(plot, ax :: number, az :: number)
	local ownsB = bx ~= nil and ShopGrid.Owns(plot, bx :: number, bz :: number)
	if not (ownsA or ownsB) then
		return false, "ต้องสร้างติดกับที่ดินของร้าน"
	end
	local existing = ShopGrid.GetWall(plot, key)
	if existing then
		if existing:GetAttribute("Kind") == kind then
			return false, "มีอยู่แล้ว"
		end
		if #PlacementRules.ItemsOnWall(plot, key) > 0 then
			return false, "เอาของที่ติดผนังนี้ออกก่อน"
		end
	end
	local furniture = folders(plot, { "Furniture" })
	local box, size = PlacementRules.SegmentBox(plot, key)
	if box then
		local hit = firstOverlap(box, size, furniture, nil)
		if hit then
			return false, "มีของขวางอยู่"
		end
	end
	local opening = BuildConfig.Doors[kind]
	if opening then
		local frame = ShopGrid.GetFrame(plot) :: CFrame
		local edge = ShopGrid.EdgeCFrame(key) :: CFrame
		local clear = frame * edge * CFrame.new(0, FLOOR_TOP + opening.Height / 2, 0)
		if firstOverlap(clear, Vector3.new(opening.Width - 0.4, opening.Height, 6), furniture, nil) then
			return false, "มีของขวางทางเข้าประตู"
		end
	end
	return true, nil
end

return PlacementRules
