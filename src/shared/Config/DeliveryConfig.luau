--!strict
-- DeliveryConfig: งานส่งของ (กระดานออเดอร์ จุดส่ง ค่าจ้าง)
--   ค่าเสื้อ = ราคากลางของระดับที่ขอ x ตัวคูณสภาพที่ขอ x PayRate + ค่าทางตามระยะ
--   ส่งไวได้เพิ่มสูงสุด FastBonus ส่งช้าไม่โดนหัก

export type Place = {
	Name: string,
	Icon: string,
	Position: Vector3, -- จุดที่คนรับยืน (ความสูงหาจากพื้นจริงอีกที)
	Face: Vector3, -- หันหน้าไปทางไหน
	People: { string },
}

local DeliveryConfig = {}

DeliveryConfig.OrderCount = 3
DeliveryConfig.Refresh = 240 -- กระดานเปลี่ยนงานใหม่ทั้งหมดทุกกี่วินาที
DeliveryConfig.MaxCarry = 3 -- รับไปส่งพร้อมกันได้กี่งาน
DeliveryConfig.PayRate = 1.4
DeliveryConfig.DistancePay = 0.08 -- บาทต่อ stud
DeliveryConfig.OwnedChance = 0.6 -- โอกาสที่งานใหม่จะตรงกับเสื้อที่มีอยู่แล้ว
DeliveryConfig.AcceptDistance = 130 -- ต้องอยู่แถวร้านตัวเองถึงจะหยิบเสื้อออกไปส่งได้
DeliveryConfig.MinDistance = 150 -- ไม่เอาจุดส่งที่ใกล้ร้านกว่านี้

DeliveryConfig.FastBonus = 0.20
DeliveryConfig.ParSpeed = 30 -- ขับเฉลี่ยเร็วเท่านี้ตลอดทาง = ได้โบนัสเต็ม
DeliveryConfig.ParBase = 18 -- วินาทีเผื่อขึ้นรถ
DeliveryConfig.SlowAfter = 2.4 -- เกินเวลามาตรฐานกี่เท่า โบนัสเหลือ 0

-- ระดับเสื้อที่คนสั่ง เลือกตามเงินที่ร้านเคยทำได้
DeliveryConfig.Tiers = {
	{ Earned = 0, Weights = { Common = 65, Uncommon = 35 } },
	{ Earned = 4000, Weights = { Common = 35, Uncommon = 45, Rare = 20 } },
	{ Earned = 40000, Weights = { Common = 10, Uncommon = 35, Rare = 40, Epic = 15 } },
	{ Earned = 400000, Weights = { Uncommon = 20, Rare = 40, Epic = 30, Legendary = 10 } },
}
DeliveryConfig.MaxRarity = "Legendary" -- ไม่มีใครกล้าสั่งตัว Mythic
DeliveryConfig.Conditions = { 20, 30, 40, 50, 60, 70 } -- สภาพขั้นต่ำที่สุ่มขอ

local v = Vector3.new
DeliveryConfig.Places = {
	{ Name = "วัดบนเขา", Icon = "🛕", Position = v(-120, 59, -936), Face = v(0, 0, 1), People = { "หลวงพี่", "ลุงมัคนายก" } },
	{ Name = "ท่าเรือสินค้า", Icon = "⚓", Position = v(-1082, 3, 484), Face = v(1, 0, 0), People = { "พี่คนเรือ", "นายท่า" } },
	{ Name = "สถานีรถไฟ", Icon = "🚉", Position = v(870, 4, 60), Face = v(-1, 0, 0), People = { "นายสถานี", "คนรอรถไฟ" } },
	{ Name = "ตลาด", Icon = "🧺", Position = v(0, 3, 815), Face = v(0, 0, -1), People = { "แม่ค้าผัก", "ป้าขายขนม" } },
	{ Name = "ลานน้ำพุ", Icon = "⛲", Position = v(178, 3, 219), Face = v(-1, 0, 0), People = { "นักดนตรีข้างถนน", "น้องสเก็ตบอร์ด" } },
	{ Name = "ท่าเฟอร์รี่", Icon = "⛴️", Position = v(-860, 3, -470), Face = v(1, 0, 0), People = { "นักท่องเที่ยว", "พนักงานท่าเรือ" } },
	{ Name = "ร้านขายรถ", Icon = "🚙", Position = v(600, 3, 133), Face = v(0, 0, -1), People = { "เซลส์ขายรถ", "ช่างยนต์" } },
	{ Name = "ร้านซักผ้า", Icon = "🫧", Position = v(-376, 3, 240), Face = v(0, 0, 1), People = { "เจ้าของร้านซัก" } },
	{ Name = "ร้านตัดเสื้อ", Icon = "✂️", Position = v(-26, 3, 567), Face = v(1, 0, 0), People = { "ช่างตัดเสื้อ" } },
	{ Name = "บ้านเมืองเก่า", Icon = "🏠", Position = v(-195, 3, 25), Face = v(0, 0, -1), People = { "ป้าศรี", "ลุงชัย" } },
	{ Name = "บ้านซอยหนึ่ง", Icon = "🏠", Position = v(-717, 3, 46), Face = v(-1, 0, 0), People = { "น้องมิ้นท์", "พี่ต้น" } },
	{ Name = "ตึกแถวถนนใหญ่", Icon = "🏢", Position = v(-305, 3, 238), Face = v(0, 0, 1), People = { "เจ๊หงส์", "พี่นัท" } },
	{ Name = "บ้านข้างวงเวียน", Icon = "🏠", Position = v(49, 3, 105), Face = v(0, 0, 1), People = { "คุณครูแนน", "น้องเจมส์" } },
	{ Name = "บ้านริมคลอง", Icon = "🏡", Position = v(-693, 3, -79), Face = v(0, 0, -1), People = { "ยายบุญมา", "พี่อาร์ต" } },
	{ Name = "ตึกหลังตลาดเก่า", Icon = "🏢", Position = v(-459, 3, 167), Face = v(-1, 0, 0), People = { "น้องฟ้า", "ลุงหมู" } },
} :: { Place }

DeliveryConfig.CarDealer = v(612, 5, 120) -- จุดกดดูรถหน้าร้านขายรถ

DeliveryConfig.Thanks = { "ตรงปกเป๊ะ ขอบคุณนะ!", "ไวมาก ไว้จะสั่งอีก", "โอ้โห สวยกว่าในรูป", "ขอบใจมากจ้ะ" }

return DeliveryConfig
