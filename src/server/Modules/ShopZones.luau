-- ShopZones: ดูจากผนังที่ผู้เล่นสร้างเองว่าช่องไหนเป็น "หน้าร้าน" ช่องไหนเป็น "หลังร้าน"
--   ผนังเต็มความสูง ประตู และหน้าต่าง = กั้นห้อง · กำแพงเตี้ยกับรั้ว = ไม่กั้น (มองทะลุได้)
--   หน้าร้าน = ลานข้างนอก + ห้องที่มีเคาน์เตอร์ + ห้องที่มีของวางขาย · ห้องอื่นที่กั้นไว้ = หลังร้าน
-- ใช้คิดโบนัสหน้าร้านเรียบร้อย (ShopScoreService) และไว้ให้พนักงานในเฟส 3 รู้ว่าควรทำงานตรงไหน

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local BuildConfig = require(Shared.Config.BuildConfig)
local Furniture = require(Shared.Config.Furniture)
local ShopGrid = require(Shared.Building.ShopGrid)

local ShopZones = {}

local OUTSIDE = 0
local STEPS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }

-- ขอบระหว่างช่อง (cx,cz) กับช่องที่ติดกันทาง (dx,dz)
local function edgeBetween(cx: number, cz: number, dx: number, dz: number): string
	if dx ~= 0 then
		return ShopGrid.EdgeKey("v", if dx > 0 then cx + 1 else cx, cz)
	end
	return ShopGrid.EdgeKey("h", cx, if dz > 0 then cz + 1 else cz)
end

local function separates(wall: any): boolean
	local item = wall and BuildConfig.Get(wall.K)
	if not item then
		return false
	end
	return (item.Height or BuildConfig.WallHeight) > BuildConfig.LowHeight
end

-- ช่องที่ของชิ้นนี้ตั้งอยู่ (ของแขวนผนังใช้ช่องฝั่งที่แขวน)
local function cellOf(entry: any): (number?, number?)
	if entry.Wall then
		return ShopGrid.EdgeSideCell(entry.Wall, entry.Side or 1)
	elseif entry.X and entry.Z then
		return ShopGrid.CellAt(entry.X, entry.Z)
	end
	return nil, nil
end

export type Zones = {
	IsFront: (cx: number, cz: number) -> boolean,
	FurnitureInFront: (entry: any) -> boolean,
	InUsableRoom: (entry: any) -> boolean, -- อยู่ในห้องหลังร้านที่มีประตูเข้าได้
	HasBackRoom: boolean,
	BackCells: { { number } }, -- ช่องในห้องหลังร้าน { cx, cz }
}

function ShopZones.Build(data: any): Zones
	local room: { [string]: number } = {} -- ช่อง → หมายเลขห้อง (0 = ติดกับข้างนอก)
	local roomCount = 0
	local hasDoor: { [number]: boolean } = {} -- ห้องที่มีประตูอย่างน้อย 1 บาน

	for key in data.Land do
		if room[key] then
			continue
		end
		local sx, sz = ShopGrid.ParseCell(key)
		if not sx or not sz then
			continue
		end
		-- ไล่ช่องที่เดินถึงกันโดยไม่มีผนังเต็มความสูงกั้น
		local members = { { sx, sz } }
		local seen = { [key] = true }
		local outside, door = false, false
		local index = 1
		while index <= #members do
			local cx, cz = members[index][1], members[index][2]
			index += 1
			for _, step in STEPS do
				local nx, nz = cx + step[1], cz + step[2]
				local wall = data.Walls[edgeBetween(cx, cz, step[1], step[2])]
				if separates(wall) then
					door = door or BuildConfig.Doors[wall.K] ~= nil
					continue
				end
				local nextKey = ShopGrid.CellKey(nx, nz)
				if not data.Land[nextKey] then
					outside = true -- ติดที่ว่างนอกร้านโดยไม่มีผนัง
				elseif not seen[nextKey] then
					seen[nextKey] = true
					table.insert(members, { nx, nz })
				end
			end
		end
		local id = OUTSIDE
		if not outside then
			roomCount += 1
			id = roomCount
			hasDoor[id] = door
		end
		for memberKey in seen do
			room[memberKey] = id
		end
	end

	local front: { [number]: boolean } = { [OUTSIDE] = true }
	for _, entry in data.Furniture do
		local def = Furniture.Get(entry.Type)
		if def and (def.Role == "Counter" or def.Slots > 0) then
			local cx, cz = cellOf(entry)
			local id = cx and cz and room[ShopGrid.CellKey(cx, cz)]
			if id then
				front[id] = true
			end
		end
	end

	local function isFront(cx: number, cz: number): boolean
		local id = room[ShopGrid.CellKey(cx, cz)]
		return id == nil or front[id] == true
	end
	local backCells = {}
	for key, id in room do
		if not front[id] then
			local cx, cz = ShopGrid.ParseCell(key)
			table.insert(backCells, { cx :: number, cz :: number })
		end
	end

	return {
		IsFront = isFront,
		FurnitureInFront = function(entry: any): boolean
			local cx, cz = cellOf(entry)
			return cx ~= nil and cz ~= nil and isFront(cx, cz)
		end,
		InUsableRoom = function(entry: any): boolean
			local cx, cz = cellOf(entry)
			local id = cx and cz and room[ShopGrid.CellKey(cx, cz)]
			return id ~= nil and id ~= false and not front[id] and hasDoor[id] == true
		end,
		HasBackRoom = #backCells > 0,
		BackCells = backCells,
	}
end

return ShopZones
