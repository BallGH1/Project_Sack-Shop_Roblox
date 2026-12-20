-- PathCheck: ลูกค้า NPC ยังเดินจากนอกแปลงเข้ามาถึงเคาน์เตอร์ได้ไหม (ใช้ทั้ง client เงาแดง และ server ตัดสินจริง)
--
-- วิธี: ตารางช่องละ 1 stud ครอบแปลง (+ ขอบนอกอีกนิด) ในพิกัด local ของแปลง
--   ช่องที่ทับชิ้นส่วนที่ชนได้ (CanCollide) ในช่วงความสูงที่คนเดิน = ทางตัน (ขยายออกเท่ารัศมีตัว NPC)
--   แล้วไล่ BFS จากขอบนอกสุด (ทางเท้า/สนามรอบแปลง) ว่าไปถึงจุดยืนจ่ายเงิน (CheckoutSpot1) ได้ไหม
-- คำนวณทันทีไม่มี yield → server ตรวจแล้วหักเงินต่อได้เลยโดยไม่มีจังหวะแทรก
-- เข้มกว่า PathfindingService นิดหน่อย (ทางแคบเกือบพอดีตัวจะนับว่าตัน) จึงไม่มีกรณีผ่านตรงนี้แต่ NPC เดินไม่ได้จริง

local Shared = script.Parent.Parent
local BuildConfig = require(Shared.Config.BuildConfig)
local ShopGrid = require(script.Parent.ShopGrid)

local PathCheck = {}

local MARGIN = 4 -- ขอบนอกแปลงที่นับเป็นทางเดิน
local EXTENT = ShopGrid.Half + MARGIN
local N = EXTENT * 2 -- ช่องต่อแถว
local CLEARANCE = 1.5 -- ผ่านได้เฉพาะช่องกว้าง ≥ 4..5 studs (NPC AgentRadius 1.4 ต้องการ ≥ 4 วัดจาก PathfindingService จริง)
local EPS = 0.01 -- เศษทศนิยมจากการแปลงพิกัด ไม่ให้ขอบที่ตรงเส้นกริดพอดีกินช่องข้าง ๆ (เคยทำให้ประตูกว้าง 5 ถูกนับว่าตัน)
local GOAL_RADIUS = 1.6 -- ถึงจุดยืนจ่ายเงินในระยะนี้ถือว่าถึง
local BAND_LOW = BuildConfig.FloorTop + 0.3 -- ของที่เตี้ยกว่านี้ (พรม เทปพื้น) เดินข้ามได้
local BAND_HIGH = BuildConfig.FloorTop + 5 -- ความสูงตัว NPC

PathCheck.BlockedMessage = "วางแล้วลูกค้าจะเดินไปเคาน์เตอร์ไม่ได้ ต้องเหลือทางเดินจากประตู"

-- หาเคาน์เตอร์ (ของตกแต่งที่มี Register + CheckoutSpot1)
local function findCounter(plot: Instance, ignore: { [Instance]: boolean }): Model?
	local folder = plot:FindFirstChild("Furniture")
	if not folder then
		return nil
	end
	for _, model in folder:GetChildren() do
		if model:IsA("Model") and not ignore[model] and model:FindFirstChild("CheckoutSpot1") then
			return model
		end
	end
	return nil
end

local function isIgnored(p: Instance, ignore: { [Instance]: boolean }): boolean
	local x: Instance? = p
	while x do
		if ignore[x] then
			return true
		end
		x = x.Parent
	end
	return false
end

-- opts:
--   Add    = { Instance }  โมเดล/ชิ้นที่จะเพิ่ม (ยังไม่ได้วางจริง วาง CFrame ไว้แล้ว)
--   Ignore = { Instance }  ของที่จะหายไป (ย้าย/เปลี่ยนชนิด) ไม่นับว่าขวาง
--   Counter = Model?       เคาน์เตอร์ตัวใหม่ (ตอนวาง/ย้ายเคาน์เตอร์) แทนตัวในร้าน
-- คืน true ถ้าเดินถึง หรือร้านยังไม่มีเคาน์เตอร์ (ไม่มีอะไรต้องตรวจ)
function PathCheck.Reachable(plot: Instance, opts: { Add: { Instance }?, Ignore: { Instance }?, Counter: Model? }?): boolean
	local options = opts or {}
	local frame = ShopGrid.GetFrame(plot)
	if not frame then
		return true
	end
	local ignore: { [Instance]: boolean } = {}
	for _, inst in options.Ignore or {} do
		ignore[inst] = true
	end

	local counter = options.Counter or findCounter(plot, ignore)
	local spot = counter and counter:FindFirstChild("CheckoutSpot1")
	if not (spot and spot:IsA("BasePart")) then
		return true
	end

	-- 1) ตารางทางตัน
	local blocked = table.create(N * N, false)
	local function mark(p: BasePart)
		local cf = frame:ToObjectSpace(p.CFrame)
		local half = p.Size / 2
		-- กล่องครอบ (AABB) ของชิ้นในพิกัดแปลง
		local rx, ry, rz = cf.RightVector, cf.UpVector, cf.LookVector
		local ex = math.abs(rx.X) * half.X + math.abs(ry.X) * half.Y + math.abs(rz.X) * half.Z
		local ey = math.abs(rx.Y) * half.X + math.abs(ry.Y) * half.Y + math.abs(rz.Y) * half.Z
		local ez = math.abs(rx.Z) * half.X + math.abs(ry.Z) * half.Y + math.abs(rz.Z) * half.Z
		local c = cf.Position
		if c.Y + ey < BAND_LOW or c.Y - ey > BAND_HIGH then
			return
		end
		local x0 = math.max(0, math.floor(c.X - ex - CLEARANCE + EXTENT + EPS))
		local x1 = math.min(N - 1, math.ceil(c.X + ex + CLEARANCE + EXTENT - EPS) - 1)
		local z0 = math.max(0, math.floor(c.Z - ez - CLEARANCE + EXTENT + EPS))
		local z1 = math.min(N - 1, math.ceil(c.Z + ez + CLEARANCE + EXTENT - EPS) - 1)
		for ix = x0, x1 do
			local row = ix * N
			for iz = z0, z1 do
				blocked[row + iz + 1] = true
			end
		end
	end
	local function scan(root: Instance)
		if isIgnored(root, ignore) then
			return
		end
		if root:IsA("BasePart") and root.CanCollide then
			mark(root)
		end
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") and d.CanCollide and not isIgnored(d, ignore) then
				mark(d)
			end
		end
	end
	for _, name in { "Walls", "Posts", "Furniture" } do
		local folder = plot:FindFirstChild(name)
		if folder then
			for _, child in folder:GetChildren() do
				scan(child)
			end
		end
	end
	for _, inst in options.Add or {} do
		scan(inst)
	end

	-- 2) BFS จากขอบนอกทั้งหมด
	local goal = frame:PointToObjectSpace(spot.Position)
	local gx, gz = goal.X + EXTENT, goal.Z + EXTENT
	local queue = table.create(N * 4)
	local seen = table.create(N * N, false)
	local head = 1
	local function push(ix: number, iz: number)
		local id = ix * N + iz + 1
		if not seen[id] and not blocked[id] then
			seen[id] = true
			table.insert(queue, id)
		end
	end
	for i = 0, N - 1 do
		push(i, 0)
		push(i, N - 1)
		push(0, i)
		push(N - 1, i)
	end
	local r2 = GOAL_RADIUS * GOAL_RADIUS
	while head <= #queue do
		local id = queue[head]
		head += 1
		local ix = (id - 1) // N
		local iz = (id - 1) % N
		local dx, dz = ix + 0.5 - gx, iz + 0.5 - gz
		if dx * dx + dz * dz <= r2 then
			return true
		end
		if ix > 0 then
			push(ix - 1, iz)
		end
		if ix < N - 1 then
			push(ix + 1, iz)
		end
		if iz > 0 then
			push(ix, iz - 1)
		end
		if iz < N - 1 then
			push(ix, iz + 1)
		end
	end
	return false
end

-- ใช้กับการเปลี่ยนแปลง 1 ครั้ง: ห้ามเฉพาะกรณี "ก่อนหน้าเดินถึง แต่หลังเปลี่ยนเดินไม่ถึง"
-- (ถ้าร้านตันอยู่แล้ว ไม่ล็อกผู้เล่นไว้ ให้แก้ทางได้)
function PathCheck.Allows(plot: Instance, opts): boolean
	if PathCheck.Reachable(plot, opts) then
		return true
	end
	return not PathCheck.Reachable(plot, nil)
end

return PathCheck
