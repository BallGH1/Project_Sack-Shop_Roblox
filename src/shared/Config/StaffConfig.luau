--!strict
-- StaffConfig: พนักงาน โฆษณา และช่วงคนแห่ (ตัวเลขทั้งหมดของเฟส 3 อยู่ที่ไฟล์นี้)
--
-- พนักงาน: จ้างครั้งเดียว ไม่มีเงินเดือน หัก % เฉพาะชิ้นที่พนักงานคนนั้นลงมือทำ
--   แคชเชียร์หักจากบิลที่คิดเงินให้ · คนจัดของหักจากตัวที่แขวนให้ · คนซักซ่อมหักจากตัวที่ซักหรือเย็บให้
--   เจ้าของทำเองไม่โดนหัก ยังทำงานต่อแม้เจ้าของไม่อยู่ร้าน
-- เลเวล 1..5 ราคาเพิ่มเลเวลละ PriceGrowth เท่า อัปครบ 4 คนราว ฿5.7 ล้าน

export type StaffRole = {
	Id: string,
	Name: string,
	Icon: string,
	Color: Color3, -- สีชุด
	Pants: Color3,
	HirePrice: number,
	Cut: number, -- หักกี่ส่วนจากชิ้นที่ทำ
	CutText: string,
	Description: string,
	Stats: { { [string]: number } }, -- ค่าต่อเลเวล 1..5
	StatText: string, -- ข้อความอธิบายเลเวล: {ชื่อค่า} แทนด้วยตัวเลข
}

local StaffConfig = {}

StaffConfig.MaxLevel = 5
StaffConfig.PriceGrowth = 3

StaffConfig.Roles = {
	{
		Id = "Cashier",
		Name = "แคชเชียร์",
		Icon = "🧾",
		Color = Color3.fromRGB(206, 72, 58),
		Pants = Color3.fromRGB(44, 46, 56),
		HirePrice = 800,
		Cut = 0.03,
		CutText = "3% ของบิลที่คิดเงินให้",
		Description = "ยืนหลังเคาน์เตอร์ คิดเงินให้เอง ลูกค้าต่อราคาเท่าไหร่ก็รับเลย ถ้าคุณคิดเงินเองจะต่อรองได้และได้ทิป",
		Stats = { { Time = 3 }, { Time = 2.4 }, { Time = 1.8 }, { Time = 1.3 }, { Time = 0.9 } },
		StatText = "คิดเงินคนละ {Time} วิ",
	},
	{
		Id = "Stocker",
		Name = "คนจัดของ",
		Icon = "🧺",
		Color = Color3.fromRGB(62, 124, 190),
		Pants = Color3.fromRGB(96, 82, 62),
		HirePrice = 5000,
		Cut = 0.03,
		CutText = "3% ของตัวที่แขวนให้",
		Description = "เอาเสื้อจากคลังขึ้นราวที่ว่าง ตั้งราคาตามระดับที่คุณเลือก ไม่แตะตัวหายากและเสื้อป้ายทอง",
		Stats = { { Rest = 9, Carry = 1 }, { Rest = 7, Carry = 2 }, { Rest = 5, Carry = 3 }, { Rest = 3.5, Carry = 4 }, { Rest = 2, Carry = 6 } },
		StatText = "รอบละ {Carry} ตัว พัก {Rest} วิ",
	},
	{
		Id = "Rider",
		Name = "ไรเดอร์",
		Icon = "🛵",
		Color = Color3.fromRGB(64, 160, 92),
		Pants = Color3.fromRGB(40, 42, 48),
		HirePrice = 12000,
		Cut = 0.15,
		CutText = "15% ของออเดอร์ที่ไปส่ง",
		Description = "รับออเดอร์จากกระดานไปส่งให้เองทีละงาน ไม่แตะตัวหายาก คุณส่งเองได้โบนัสความไว และรับได้ทีละ 3 งาน",
		Stats = { { Time = 110 }, { Time = 90 }, { Time = 72 }, { Time = 56 }, { Time = 42 } },
		StatText = "ไปกลับราว {Time} วิต่องาน",
	},
	{
		Id = "Cleaner",
		Name = "คนซักซ่อม",
		Icon = "🧵",
		Color = Color3.fromRGB(150, 104, 190),
		Pants = Color3.fromRGB(70, 66, 80),
		HirePrice = 30000,
		Cut = 0.04,
		CutText = "4% ของตัวที่ซักหรือเย็บให้",
		Description = "ซักคราบด้วยเครื่องที่ร้านมี และเย็บรอยขาดให้ฟรี คุณเย็บเองยังได้สภาพดีกว่า มีห้องหลังร้านจะไปทำงานในนั้น",
		Stats = { { Sew = 24, Quality = 0 }, { Sew = 18, Quality = 0.1 }, { Sew = 13, Quality = 0.2 }, { Sew = 9, Quality = 0.3 }, { Sew = 6, Quality = 0.4 } },
		StatText = "เย็บตัวละ {Sew} วิ",
	},
} :: { StaffRole }

local ById: { [string]: StaffRole } = {}
for _, role in StaffConfig.Roles do
	ById[role.Id] = role
end

function StaffConfig.Get(id: any): StaffRole?
	return if type(id) == "string" then ById[id] else nil
end

-- ราคาเพื่อไปถึงเลเวลนี้ (1 = ค่าจ้างครั้งแรก)
function StaffConfig.PriceOf(role: StaffRole, level: number): number
	return role.HirePrice * StaffConfig.PriceGrowth ^ (level - 1)
end

-- คนจัดของ/ไรเดอร์ไม่แตะเสื้อระดับนี้ขึ้นไป (เจ้าของเลือกได้)
StaffConfig.KeepOptions = { "Rare", "Epic", "Legendary" }
StaffConfig.DefaultKeep = "Epic"
StaffConfig.DefaultBand = "Fair" -- CustomerConfig.PriceButtons

-- เจ้าของคิดเงินเองไว ๆ (ภายใน CustomerConfig.Score.ServiceFastTime วินาที) ได้ทิป
StaffConfig.TipRate = 0.05

---------------------------------------------------------------------
-- โฆษณา: ซื้อได้ทีละอย่าง เพิ่มแค่โอกาสคนเดินเข้า ไม่เพิ่มดาว (ความสวยยังเป็นทางหลัก)
---------------------------------------------------------------------
StaffConfig.AdDuration = 600
StaffConfig.Ads = {
	{ Id = "Flyer", Name = "ใบปลิว", Icon = "📄", Points = 2, Price = 500, Description = "แจกใบปลิวแถวตลาด" },
	{ Id = "RoadSign", Name = "ป้ายริมถนน", Icon = "🚏", Points = 3, Price = 2000, Description = "ป้ายใหญ่ตรงแยก คนขับรถเห็นชัด" },
	{ Id = "Radio", Name = "วิทยุเมือง", Icon = "📻", Points = 5, Price = 5000, Description = "ดีเจพูดชื่อร้านทุกต้นชั่วโมง" },
}

---------------------------------------------------------------------
-- ช่วงคนแห่: แจกฟรีเป็นครั้งคราว ไม่มีขาย
---------------------------------------------------------------------
StaffConfig.Rush = {
	Warning = 30, -- บอกล่วงหน้ากี่วินาที
	Duration = 300,
	PasserSpeed = 2, -- คนเดินผ่านถี่ขึ้นกี่เท่า
	ChanceBoost = 1.5, -- โอกาสเลี้ยวเข้าคูณเท่านี้
	ChanceCap = 0.85,
	ExtraCustomers = 2, -- รับคนในร้านพร้อมกันได้เพิ่ม
	EveryMin = 25 * 60, -- สุ่มแจกทุกกี่วินาทีที่เล่น (Min..Max)
	EveryMax = 35 * 60,
	MaxStored = 3, -- เก็บรอบที่ยังไม่ได้ใช้ได้กี่รอบ
}

-- ออกไปไกลร้านเกินนี้ (studs) นานเกินนี้ (วินาที) กลับมาจะได้ใบสรุปว่าเกิดอะไรขึ้นบ้าง
StaffConfig.AwayDistance = 150
StaffConfig.AwayMinTime = 30

return StaffConfig
