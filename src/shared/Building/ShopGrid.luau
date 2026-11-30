--!strict
-- ShopGrid: คณิตของกริดแปลงร้าน ใช้ทั้ง client และ server
--
-- พิกัด "local ของแปลง" = เทียบกับ GetFrame(plot): กลางแปลง ระดับพื้นดิน, -Z = หน้าแปลง (ฝั่งถนน)
--   แปลงกว้าง 160 x 160 → x, z อยู่ในช่วง -80..80
--
-- โครงสร้างแปลงตอนเล่น (PlotService/BuildService สร้าง):
--   Plot<N> (Model)
--     Base       Part ล่องหนขนาดเท่าแปลง (ผิวล่าง = พื้นดิน) ใช้เป็นจุดอ้างอิง
--     Cells      Folder: พื้นของช่องที่เป็นเจ้าของ ชื่อ "cx,cz"
--     Walls      Folder: ผนัง/ประตู/หน้าต่าง Model ชื่อ = key ของขอบ, attribute Kind
--     Posts      Folder: เสามุม (ตกแต่งอย่างเดียว)
--     Furniture  Folder: ของตกแต่ง

local BuildConfig = require(script.Parent.Parent.Config.BuildConfig)

local ShopGrid = {}

local CELL = BuildConfig.CellSize
local COUNT = BuildConfig.GridCount
local HALF = CELL * COUNT / 2

ShopGrid.Cell = CELL
ShopGrid.Count = COUNT
ShopGrid.Half = HALF

local function isInt(n: any): boolean
	return type(n) == "number" and n == n and math.floor(n) == n
end

---------------------------------------------------------------------
-- ช่อง (cell)
---------------------------------------------------------------------

function ShopGrid.CellKey(cx: number, cz: number): string
	return ("%d,%d"):format(cx, cz)
end

function ShopGrid.InRange(cx: number, cz: number): boolean
	return cx >= 0 and cx < COUNT and cz >= 0 and cz < COUNT
end

function ShopGrid.ParseCell(key: any): (number?, number?)
	if type(key) ~= "string" then
		return nil, nil
	end
	local a, b = key:match("^(%d+),(%d+)$")
	local cx, cz = tonumber(a), tonumber(b)
	if cx and cz and isInt(cx) and isInt(cz) and ShopGrid.InRange(cx, cz) then
		return cx, cz
	end
	return nil, nil
end

-- กลางช่อง (local x, z)
function ShopGrid.CellCenter(cx: number, cz: number): (number, number)
	return -HALF + CELL * cx + CELL / 2, -HALF + CELL * cz + CELL / 2
end

-- ช่องที่ตำแหน่ง local x,z อยู่ (อาจอยู่นอกแปลง)
function ShopGrid.CellAt(x: number, z: number): (number, number)
	return math.floor((x + HALF) / CELL), math.floor((z + HALF) / CELL)
end

function ShopGrid.IsStartCell(cx: number, cz: number): boolean
	local s = BuildConfig.StartCells
	return cx >= s.MinX and cx <= s.MaxX and cz >= s.MinZ and cz <= s.MaxZ
end

---------------------------------------------------------------------
-- ขอบ (edge) = ที่วางผนัง 1 ช่วง ยาว 10 studs
---------------------------------------------------------------------

function ShopGrid.EdgeKey(dir: string, i: number, j: number): string
	return ("%s:%d,%d"):format(dir, i, j)
end

-- "h:i,j" = แนวนอนที่เส้น z=j จากมุม i ถึง i+1 · "v:i,j" = แนวตั้งที่เส้น x=i จากมุม j ถึง j+1
function ShopGrid.ParseEdge(key: any): (string?, number?, number?)
	if type(key) ~= "string" then
		return nil, nil, nil
	end
	local dir, a, b = key:match("^([hv]):(%d+),(%d+)$")
	local i, j = tonumber(a), tonumber(b)
	if not (dir and i and j) then
		return nil, nil, nil
	end
	if dir == "h" and i < COUNT and j <= COUNT then
		return dir, i, j
	elseif dir == "v" and i <= COUNT and j < COUNT then
		return dir, i, j
	end
	return nil, nil, nil
end

-- CFrame local ของกลางขอบ ระดับพื้นดิน: แกน X ของ CFrame = แนวผนัง, ด้าน -Z / +Z = สองฝั่งของผนัง
function ShopGrid.EdgeCFrame(key: string): CFrame?
	local dir, i, j = ShopGrid.ParseEdge(key)
	if not dir then
		return nil
	end
	if dir == "h" then
		return CFrame.new(-HALF + CELL * (i :: number) + CELL / 2, 0, -HALF + CELL * (j :: number))
	end
	return CFrame.new(-HALF + CELL * (i :: number), 0, -HALF + CELL * (j :: number) + CELL / 2) * CFrame.Angles(0, math.pi / 2, 0)
end

-- ช่องสองฝั่งของขอบ: side -1 = ฝั่ง -Z ของ EdgeCFrame, side +1 = ฝั่ง +Z (อาจอยู่นอกแปลง)
function ShopGrid.EdgeSideCell(key: string, side: number): (number?, number?)
	local dir, i, j = ShopGrid.ParseEdge(key)
	if not dir then
		return nil, nil
	end
	if dir == "h" then
		return i, if side > 0 then (j :: number) else (j :: number) - 1
	end
	-- v: หมุน 90° รอบแกน Y → local +Z ชี้ไปทาง world +X
	return if side > 0 then (i :: number) else (i :: number) - 1, j
end

-- มุมสองข้างของขอบ (เลขจุดตัดกริด)
function ShopGrid.EdgeVertices(key: string): { Vector2 }
	local dir, i, j = ShopGrid.ParseEdge(key)
	if not dir then
		return {}
	end
	if dir == "h" then
		return { Vector2.new(i :: number, j :: number), Vector2.new((i :: number) + 1, j :: number) }
	end
	return { Vector2.new(i :: number, j :: number), Vector2.new(i :: number, (j :: number) + 1) }
end

-- จุดตัดกริดที่ใกล้ตำแหน่ง local x,z ที่สุด (ถูกจำกัดให้อยู่ในแปลง)
function ShopGrid.NearestVertex(x: number, z: number): Vector2
	local i = math.clamp(math.round((x + HALF) / CELL), 0, COUNT)
	local j = math.clamp(math.round((z + HALF) / CELL), 0, COUNT)
	return Vector2.new(i, j)
end

function ShopGrid.VertexPosition(v: Vector2): (number, number)
	return -HALF + CELL * v.X, -HALF + CELL * v.Y
end

-- ขอบที่ใกล้ตำแหน่ง local x,z ที่สุด
function ShopGrid.NearestEdge(x: number, z: number): string?
	local gx, gz = (x + HALF) / CELL, (z + HALF) / CELL
	local fx, fz = gx - math.floor(gx), gz - math.floor(gz)
	local dx, dz = math.min(fx, 1 - fx), math.min(fz, 1 - fz)
	local key
	if dz <= dx then
		key = ShopGrid.EdgeKey("h", math.floor(gx), math.round(gz))
	else
		key = ShopGrid.EdgeKey("v", math.round(gx), math.floor(gz))
	end
	return if ShopGrid.ParseEdge(key) then key else nil
end

-- ขอบทั้งหมดบนเส้นตรงจากจุดตัด a ถึง b (ต้องอยู่แนวเดียวกัน)
function ShopGrid.EdgesBetween(a: Vector2, b: Vector2): { string }
	local edges = {}
	if a.Y == b.Y and a.X ~= b.X then
		for i = math.min(a.X, b.X), math.max(a.X, b.X) - 1 do
			table.insert(edges, ShopGrid.EdgeKey("h", i, a.Y))
		end
	elseif a.X == b.X and a.Y ~= b.Y then
		for j = math.min(a.Y, b.Y), math.max(a.Y, b.Y) - 1 do
			table.insert(edges, ShopGrid.EdgeKey("v", a.X, j))
		end
	end
	return edges
end

---------------------------------------------------------------------
-- แปลง
---------------------------------------------------------------------

-- กลางแปลง ระดับพื้นดิน (world)
function ShopGrid.GetFrame(plot: Instance): CFrame?
	local base = plot:FindFirstChild("Base")
	if not (base and base:IsA("BasePart")) then
		return nil
	end
	return base.CFrame * CFrame.new(0, -base.Size.Y / 2, 0)
end

function ShopGrid.Owns(plot: Instance, cx: number, cz: number): boolean
	if not ShopGrid.InRange(cx, cz) then
		return false
	end
	local cells = plot:FindFirstChild("Cells")
	return cells ~= nil and cells:FindFirstChild(ShopGrid.CellKey(cx, cz)) ~= nil
end

function ShopGrid.CountOwned(plot: Instance): number
	local cells = plot:FindFirstChild("Cells")
	return if cells then #cells:GetChildren() else 0
end

-- ซื้อช่องนี้ได้ไหม (ยังไม่เป็นเจ้าของ และติดกับช่องที่มี)
function ShopGrid.CanBuyCell(plot: Instance, cx: number, cz: number): boolean
	if not ShopGrid.InRange(cx, cz) or ShopGrid.Owns(plot, cx, cz) then
		return false
	end
	return ShopGrid.Owns(plot, cx - 1, cz)
		or ShopGrid.Owns(plot, cx + 1, cz)
		or ShopGrid.Owns(plot, cx, cz - 1)
		or ShopGrid.Owns(plot, cx, cz + 1)
end

function ShopGrid.GetWall(plot: Instance, key: string): Model?
	local walls = plot:FindFirstChild("Walls")
	local model = walls and walls:FindFirstChild(key)
	return if model and model:IsA("Model") then model else nil
end

-- แปลงตำแหน่ง world → local ของแปลง
function ShopGrid.ToLocal(plot: Instance, position: Vector3): Vector3?
	local frame = ShopGrid.GetFrame(plot)
	return if frame then frame:PointToObjectSpace(position) else nil
end

return ShopGrid
