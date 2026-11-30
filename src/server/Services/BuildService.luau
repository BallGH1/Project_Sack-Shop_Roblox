-- BuildService: โครงสร้างร้านของผู้เล่น (ที่ดิน / ผนัง / ประตู / หน้าต่าง / หลังคา / ทาสี) ตัดสินบน server ทั้งหมด
--
-- Remotes.BuildAction (RemoteFunction):
--   ("BuyLand", cellKey)                       ซื้อช่อง "cx,cz" ที่ติดกับที่ดินเดิม
--   ("PlaceWalls", kind, { edgeKey })          ลากผนังหลายช่วงในครั้งเดียว (kind = Wall/Door/BigDoor/Window)
--                                              ขอบที่มีผนังชนิดอื่นอยู่แล้ว = เปลี่ยนชนิด (คืนเงินของเดิมตาม RefundRate, สีเดิมยังอยู่)
--   ("RemoveWall", edgeKey)                    ทุบผนัง คืนเงิน RefundRate (ห้องเริ่มต้นได้ฟรี ทุบแล้วไม่ได้เงิน)
--   ("PlaceRoofs", { cellKey })                มุงหลังคาช่องที่เป็นเจ้าของ
--   ("RemoveRoofs", { cellKey })               รื้อหลังคา คืนเงิน RefundRate
--   ("Paint", target, styleId, colorIndex, { key })  เปลี่ยนแบบ/สี target = "Wall" (edgeKey) | "Floor" | "Roof" (cellKey)
--
-- ข้อมูลผู้เล่น:
--   Data.Land[cellKey]  = { F = แบบพื้น, C = สี? }
--   Data.Walls[edgeKey] = { K = ชนิด, S = แบบ, C = สี?, Free = true? }
--   Data.Roofs[cellKey] = { S = แบบ, C = สี? }
--   สี = index ใน BuildConfig.Palette (ไม่มี/0 = สีเดิมของวัสดุ)
-- ทุกตำแหน่งเทียบกับแปลง (ShopGrid) ไม่ใช่พิกัดในแมพ → ได้แปลงไหนก็สร้างกลับได้เหมือนเดิม
--
-- กันร้านตัน: วาง/เปลี่ยนผนังที่ทำให้ลูกค้าเดินจากนอกร้านไปเคาน์เตอร์ไม่ได้ จะถูกปฏิเสธ (Shared/Building/PathCheck)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local BuildConfig = require(ReplicatedStorage.Shared.Config.BuildConfig)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local PlacementRules = require(ReplicatedStorage.Shared.Building.PlacementRules)
local PathCheck = require(ReplicatedStorage.Shared.Building.PathCheck)
local StructureBuilder = require(ReplicatedStorage.Shared.Building.StructureBuilder)
local DataService = require(script.Parent.DataService)
local PlotService = require(script.Parent.PlotService)

local BuildService = {}

local REFUND_RATE = GameConfig.Decor.RefundRate
local WALL_KINDS = { Wall = true, Door = true, BigDoor = true, Window = true }
local PAINT_TARGETS = { Wall = "Walls", Floor = "Land", Roof = "Roofs" } -- target → ชื่อตารางในข้อมูลผู้เล่น

local lastAction: { [Player]: number } = {}

local function formatMoney(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "฿" .. (formatted:gsub("^,", ""))
end

local function countKeys(t): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- รายการ key จาก client: ต้องเป็น table ของ string ไม่ซ้ำ ไม่เกิน limit
local function cleanKeys(keys: any, limit: number): { string }?
	if type(keys) ~= "table" or #keys == 0 or #keys > limit then
		return nil
	end
	local list, seen = {}, {}
	for _, key in keys do
		if type(key) ~= "string" then
			return nil
		end
		if not seen[key] then
			seen[key] = true
			table.insert(list, key)
		end
	end
	return list
end

local function colorOrNil(colorIndex: number): number?
	return if colorIndex and colorIndex > 0 then colorIndex else nil
end

---------------------------------------------------------------------
-- วาดของจริงในแปลง
---------------------------------------------------------------------

local function spawnCell(plot: Model, key: string, entry)
	local cx, cz = ShopGrid.ParseCell(key)
	local frame = ShopGrid.GetFrame(plot)
	local cells = plot:FindFirstChild("Cells")
	if not (cx and cz and frame and cells) then
		return
	end
	local existing = cells:FindFirstChild(key)
	if existing and existing:IsA("BasePart") then
		StructureBuilder.ApplyFloor(existing, entry.F, entry.C)
		return
	end
	local x, z = ShopGrid.CellCenter(cx, cz)
	local floor = StructureBuilder.BuildFloor(key, entry.F, entry.C)
	floor.CFrame = frame * CFrame.new(x, BuildConfig.FloorTop - BuildConfig.FloorThickness / 2, z)
	floor.Parent = cells
end

local function segmentModel(plot: Model, key: string, entry): Model?
	local frame = ShopGrid.GetFrame(plot)
	local edge = ShopGrid.EdgeCFrame(key)
	if not (frame and edge) then
		return nil
	end
	local model = StructureBuilder.BuildSegment(entry.K, entry.S, entry.C)
	model.Name = key
	model:SetAttribute("Refund", if entry.Free then 0 else math.floor(BuildConfig.PriceOf(entry.K) * REFUND_RATE))
	model:PivotTo(frame * edge)
	return model
end

local function spawnWall(plot: Model, key: string, entry)
	local walls = plot:FindFirstChild("Walls")
	local model = walls and segmentModel(plot, key, entry)
	if not (walls and model) then
		return
	end
	local old = walls:FindFirstChild(key)
	if old then
		old:Destroy()
	end
	model.Parent = walls
end

-- เสามุม: ทุกจุดตัดที่มีผนังมาชน (สร้างใหม่ทั้งชุด ไม่กี่สิบชิ้น)
local function rebuildPosts(plot: Model)
	local posts = plot:FindFirstChild("Posts")
	local walls = plot:FindFirstChild("Walls")
	local frame = ShopGrid.GetFrame(plot)
	if not (posts and walls and frame) then
		return
	end
	posts:ClearAllChildren()
	local seen = {}
	for _, wall in walls:GetChildren() do
		for _, vertex in ShopGrid.EdgeVertices(wall.Name) do
			local id = vertex.X .. "," .. vertex.Y
			if not seen[id] then
				seen[id] = true
				local x, z = ShopGrid.VertexPosition(vertex)
				local post = StructureBuilder.BuildPost()
				post.CFrame = frame * CFrame.new(x, post.Size.Y / 2, z)
				post.Parent = posts
			end
		end
	end
end

-- หลังคาทั้งชุด (ไม้ปิดขอบขึ้นกับช่องข้าง ๆ จึงสร้างใหม่ทั้งหมดเมื่อเปลี่ยน)
local function rebuildRoofs(plot: Model, data)
	local roofs = plot:FindFirstChild("Roofs")
	local frame = ShopGrid.GetFrame(plot)
	if not (roofs and frame) then
		return
	end
	roofs:ClearAllChildren()
	for key, entry in data.Roofs do
		local cx, cz = ShopGrid.ParseCell(key)
		if cx and cz and data.Land[key] then
			local function has(dx: number, dz: number): boolean
				return data.Roofs[ShopGrid.CellKey(cx + dx, cz + dz)] ~= nil and data.Land[ShopGrid.CellKey(cx + dx, cz + dz)] ~= nil
			end
			local open = { ["-X"] = not has(-1, 0), ["+X"] = not has(1, 0), ["-Z"] = not has(0, -1), ["+Z"] = not has(0, 1) }
			local model = StructureBuilder.BuildRoof(entry.S, entry.C, open)
			model.Name = key
			local x, z = ShopGrid.CellCenter(cx, cz)
			model:PivotTo(frame * CFrame.new(x, 0, z))
			model.Parent = roofs
		end
	end
end

-- สร้างพื้น + ผนัง + หลังคาทั้งหมดตามข้อมูล (เรียกจาก DecorService ก่อนวางของตกแต่ง)
function BuildService:Render(player: Player, plot: Model)
	local data = DataService:GetData(player)
	if not data then
		return
	end
	for key, entry in data.Land do
		spawnCell(plot, key, entry)
	end
	for key, entry in data.Walls do
		if WALL_KINDS[entry.K] then
			spawnWall(plot, key, entry)
		end
	end
	rebuildPosts(plot)
	rebuildRoofs(plot, data)
end

---------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------

local function buyLand(player: Player, data, plot: Model, key: any): (boolean, string)
	local cx, cz = ShopGrid.ParseCell(key)
	if not (cx and cz) then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	if ShopGrid.Owns(plot, cx, cz) then
		return false, "ช่องนี้เป็นของคุณแล้ว"
	end
	if not ShopGrid.CanBuyCell(plot, cx, cz) then
		return false, "ต้องซื้อช่องที่ติดกับที่ดินเดิม"
	end
	local price = BuildConfig.LandPrice(countKeys(data.Land))
	if not DataService:TrySpend(player, price, "BuyLand") then
		return false, "เงินไม่พอ! ต้องใช้ " .. formatMoney(price)
	end
	local entry = { F = BuildConfig.DefaultStyle.Floor }
	data.Land[key] = entry
	spawnCell(plot, key, entry)
	return true, "ซื้อที่ดินเพิ่ม 1 ช่อง (" .. formatMoney(price) .. ")"
end

local function placeWalls(player: Player, data, plot: Model, kind: any, rawKeys: any): (boolean, string)
	if not (type(kind) == "string" and WALL_KINDS[kind]) then
		return false, "ไม่รู้จักของชิ้นนี้"
	end
	local keys = cleanKeys(rawKeys, BuildConfig.MaxWallBatch)
	if not keys then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	-- ตรวจทุกช่วงก่อน แล้วค่อยหักเงินรวดเดียว (ไม่มี yield ระหว่างนี้)
	local valid = {}
	local cost, refund = 0, 0
	local firstReason = nil
	for _, key in keys do
		local ok, reason = PlacementRules.ValidateEdge(plot, key, kind)
		if ok then
			table.insert(valid, key)
			cost += BuildConfig.PriceOf(kind)
			local old = data.Walls[key]
			if old and not old.Free then
				refund += math.floor(BuildConfig.PriceOf(old.K) * REFUND_RATE)
			end
		else
			firstReason = firstReason or reason
		end
	end
	if #valid == 0 then
		return false, firstReason or "วางตรงนี้ไม่ได้"
	end

	-- ผนังใหม่ต้องไม่ปิดทางลูกค้าไปเคาน์เตอร์ (ตรวจด้วยหน้าตาผนังจริงที่กำลังจะวาง)
	local add, ignore = {}, {}
	local entries = {}
	for _, key in valid do
		local old = data.Walls[key]
		local entry = { K = kind, S = if old then old.S else BuildConfig.DefaultStyle.Wall, C = if old then old.C else nil }
		entries[key] = entry
		local preview = segmentModel(plot, key, entry)
		if preview then
			table.insert(add, preview)
		end
		local existing = ShopGrid.GetWall(plot, key)
		if existing then
			table.insert(ignore, existing)
		end
	end
	local allowed = PathCheck.Allows(plot, { Add = add, Ignore = ignore })
	for _, preview in add do
		preview:Destroy()
	end
	if not allowed then
		return false, PathCheck.BlockedMessage
	end

	local net = cost - refund
	if net > 0 and not DataService:TrySpend(player, net, "BuildWall") then
		return false, "เงินไม่พอ! ต้องใช้ " .. formatMoney(net)
	elseif net < 0 then
		DataService:AddMoney(player, -net, "BuildWallRefund")
	end
	for _, key in valid do
		data.Walls[key] = entries[key]
		spawnWall(plot, key, entries[key])
	end
	rebuildPosts(plot)
	local item = BuildConfig.Get(kind)
	local message = ("สร้าง%s %d ช่อง (%s)"):format(item and item.DisplayName or kind, #valid, formatMoney(cost))
	if #valid < #keys then
		message ..= " · บางช่องวางไม่ได้: " .. tostring(firstReason)
	end
	return true, message
end

local function removeWall(player: Player, data, plot: Model, key: any): (boolean, string)
	local entry = type(key) == "string" and data.Walls[key]
	if not entry then
		return false, "ไม่พบผนังนี้"
	end
	if #PlacementRules.ItemsOnWall(plot, key) > 0 then
		return false, "เอาของที่ติดผนังนี้ออกก่อน"
	end
	data.Walls[key] = nil
	local model = ShopGrid.GetWall(plot, key)
	if model then
		model:Destroy()
	end
	rebuildPosts(plot)
	local refund = if entry.Free then 0 else math.floor(BuildConfig.PriceOf(entry.K) * REFUND_RATE)
	if refund > 0 then
		DataService:AddMoney(player, refund, "SellWall")
		return true, "ทุบแล้ว ได้คืน " .. formatMoney(refund)
	end
	return true, "ทุบแล้ว"
end

local function placeRoofs(player: Player, data, plot: Model, rawKeys: any): (boolean, string)
	local keys = cleanKeys(rawKeys, BuildConfig.MaxBatch)
	if not keys then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	local valid = {}
	for _, key in keys do
		if ShopGrid.ParseCell(key) and data.Land[key] and not data.Roofs[key] then
			table.insert(valid, key)
		end
	end
	if #valid == 0 then
		return false, "มุงได้เฉพาะช่องในที่ดินของร้านที่ยังไม่มีหลังคา"
	end
	local price = BuildConfig.PriceOf("Roof") * #valid
	if not DataService:TrySpend(player, price, "BuildRoof") then
		return false, "เงินไม่พอ! ต้องใช้ " .. formatMoney(price)
	end
	for _, key in valid do
		data.Roofs[key] = { S = BuildConfig.DefaultStyle.Roof }
	end
	rebuildRoofs(plot, data)
	return true, ("มุงหลังคา %d ช่อง (%s)"):format(#valid, formatMoney(price))
end

local function removeRoofs(player: Player, data, plot: Model, rawKeys: any): (boolean, string)
	local keys = cleanKeys(rawKeys, BuildConfig.MaxBatch)
	if not keys then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	local count = 0
	for _, key in keys do
		if data.Roofs[key] then
			data.Roofs[key] = nil
			count += 1
		end
	end
	if count == 0 then
		return false, "ไม่มีหลังคาให้รื้อ"
	end
	rebuildRoofs(plot, data)
	local refund = math.floor(BuildConfig.PriceOf("Roof") * REFUND_RATE) * count
	if refund > 0 then
		DataService:AddMoney(player, refund, "SellRoof")
	end
	return true, ("รื้อหลังคา %d ช่อง ได้คืน %s"):format(count, formatMoney(refund))
end

local function paint(player: Player, data, plot: Model, target: any, styleId: any, colorIndex: any, rawKeys: any): (boolean, string)
	local field = type(target) == "string" and PAINT_TARGETS[target]
	local style = field and BuildConfig.GetStyle(target, styleId)
	if not (field and style) or not BuildConfig.ValidColorIndex(colorIndex) then
		return false, "เลือกแบบไม่ถูกต้อง"
	end
	local keys = cleanKeys(rawKeys, BuildConfig.MaxBatch)
	if not keys then
		return false, "ตำแหน่งไม่ถูกต้อง"
	end
	local styleKey = if target == "Floor" then "F" else "S"
	local wanted = colorOrNil(colorIndex)
	local changed = {}
	for _, key in keys do
		local entry = data[field][key]
		if entry then
			local current = BuildConfig.ResolveStyle(target, entry[styleKey]).Id
			if current ~= style.Id or colorOrNil(entry.C or 0) ~= wanted then
				table.insert(changed, key)
			end
		end
	end
	if #changed == 0 then
		return false, "ชิ้นที่เลือกเป็นแบบนี้อยู่แล้ว"
	end
	local price = style.Price * #changed
	if not DataService:TrySpend(player, price, "Paint") then
		return false, "เงินไม่พอ! ต้องใช้ " .. formatMoney(price)
	end
	for _, key in changed do
		local entry = data[field][key]
		entry[styleKey] = style.Id
		entry.C = wanted
		if target == "Wall" then
			spawnWall(plot, key, entry)
		elseif target == "Floor" then
			spawnCell(plot, key, entry)
		end
	end
	if target == "Roof" then
		rebuildRoofs(plot, data)
	end
	return true, ("เปลี่ยนเป็น%s %d ชิ้น (%s)"):format(style.Name, #changed, formatMoney(price))
end

local function handleAction(player: Player, action: any, a: any, b: any, c: any, d: any): (boolean, string)
	local now = os.clock()
	if now - (lastAction[player] or 0) < 0.2 then
		return false, "กดเร็วเกินไป"
	end
	lastAction[player] = now

	local data = DataService:GetData(player)
	local plot = PlotService:GetPlot(player)
	if not data or not plot then
		return false, "ยังโหลดข้อมูลไม่เสร็จ"
	end
	if action == "BuyLand" then
		return buyLand(player, data, plot, a)
	elseif action == "PlaceWalls" then
		return placeWalls(player, data, plot, a, b)
	elseif action == "RemoveWall" then
		return removeWall(player, data, plot, a)
	elseif action == "PlaceRoofs" then
		return placeRoofs(player, data, plot, a)
	elseif action == "RemoveRoofs" then
		return removeRoofs(player, data, plot, a)
	elseif action == "Paint" then
		return paint(player, data, plot, a, b, c, d)
	end
	return false, "คำสั่งไม่ถูกต้อง"
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

function BuildService:Start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:FindFirstChild("BuildAction")
	if not remote then
		-- ปกติ Rojo สร้างให้ (default.project.json) อันนี้กันไว้ตอนยังไม่ได้ sync
		remote = Instance.new("RemoteFunction")
		remote.Name = "BuildAction"
		remote.Parent = remotes
	end
	(remote :: RemoteFunction).OnServerInvoke = handleAction

	PlotService.PlotReleased:Connect(function(player)
		lastAction[player] = nil
	end)
end

return BuildService
