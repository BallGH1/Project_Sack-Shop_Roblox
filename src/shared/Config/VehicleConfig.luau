--!strict
-- VehicleConfig: รถขนกระสอบที่ผู้เล่นใช้ได้ (ซื้อ/สลับที่หน้าต่างจัดการร้าน แท็บรถ)
-- การขับร่วมกันทุกคัน (เบรก เลี้ยว เวลาเรียกรถ) อยู่ใน GameConfig.Saleng

export type Vehicle = {
	Id: string,
	Name: string,
	Icon: string,
	Price: number,
	Capacity: number, -- ขนกระสอบได้กี่ใบ
	MaxSpeed: number, -- studs/วินาที (เดินปกติ 16)
	Acceleration: number,
	TurnSpeed: number,
	ClearSize: Vector3, -- ที่ว่างที่ต้องมีรอบรถตอนวาง
	Description: string,
}

local List: { Vehicle } = {
	{
		Id = "Saleng",
		Name = "ซาเล้ง",
		Icon = "🛺",
		Price = 0,
		Capacity = 3,
		MaxSpeed = 42,
		Acceleration = 24,
		TurnSpeed = 2.1,
		ClearSize = Vector3.new(6, 4, 10.5),
		Description = "คู่ใจตั้งแต่วันแรก คันเล็กเลี้ยวง่าย",
	},
	{
		Id = "Truck",
		Name = "รถกระบะ",
		Icon = "🚚",
		Price = 45000,
		Capacity = 8,
		MaxSpeed = 56,
		Acceleration = 30,
		TurnSpeed = 1.8,
		ClearSize = Vector3.new(7, 5, 15),
		Description = "ขนทีเดียวเต็มร้าน วิ่งเร็วกว่า เหมาะกับไปส่งของไกล ๆ",
	},
	{
		Id = "GoldSaleng",
		Name = "ซาเล้งทอง",
		Icon = "👑",
		Price = 2000000,
		Capacity = 10,
		MaxSpeed = 66,
		Acceleration = 40,
		TurnSpeed = 2.2,
		ClearSize = Vector3.new(6, 4, 10.5),
		Description = "ซาเล้งคันแรกของคุณ หุ้มทองทั้งคัน เร็วที่สุดในเมือง",
	},
}

local ById: { [string]: Vehicle } = {}
for _, vehicle in List do
	ById[vehicle.Id] = vehicle
end

local VehicleConfig = { List = List, Default = "Saleng" }

function VehicleConfig.Get(id: any): Vehicle
	return (type(id) == "string" and ById[id]) or ById[VehicleConfig.Default]
end

function VehicleConfig.Exists(id: any): boolean
	return type(id) == "string" and ById[id] ~= nil
end

return VehicleConfig
