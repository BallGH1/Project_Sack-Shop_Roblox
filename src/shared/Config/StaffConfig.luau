--!strict
-- StaffConfig: พนักงาน โฆษณา และช่วงคนแห่ (ตัวเลขทั้งหมดของเฟส 3 อยู่ที่ไฟล์นี้)
--
-- พนักงาน: จ้างครั้งเดียว ไม่มีเงินเดือน หัก % เฉพาะชิ้นที่พนักงานคนนั้นลงมือทำ
--   แคชเชียร์หักจากบิลที่คิดเงินให้ · คนจัดของหักจากตัวที่แขวนให้ · คนซักซ่อมหักจากตัวที่ซักหรือเย็บให้
--   เจ้าของทำเองไม่โดนหัก ยังทำงานต่อแม้เจ้าของไม่อยู่ร้าน
-- เลเวล 1..5 ราคาเพิ่มเลเวลละ PriceGrowth เท่า อัปครบ 4 คนราว ฿5.7 ล้าน

-- ชุด: Pants = กางเกงแบบพิมพ์ลาย · Wear = เสื้อผ้า 3D เรียงจากชั้นในไปชั้นนอก Tint = ย้อมสี · Helmet = ใส่หมวกกันน็อก (ซ่อนผม)
export type Uniform = { Pants: number?, Wear: { { Id: number, Type: string, Tint: Color3? } }, Helmet: boolean? }

export type StaffRole = {
	Id: string,
	Name: string,
	Icon: string,
	Color: Color3, -- สีชุด
	Pants: Color3,
	Uniform: Uniform, -- ชุดจริงที่สวมทับตัว (NpcLooks) · Color/Pants ใช้ตอนโหลดชุดไม่ได้
	HirePrice: number,
	Cut: number, -- หักกี่ส่วนจากชิ้นที่ทำ
	CutText: string,
	Description: string,
	Stats: { { [string]: number } }, -- ค่าต่อเลเวล 1..5
	StatText: string, -- ข้อความอธิบายเลเวล: {ชื่อค่า} แทนด้วยตัวเลข
	Needs: string, -- ร้านต้องมีอะไรถึงจะทำงานได้
	Spot: boolean?, -- เจ้าของเลือกที่ยืนให้ได้
	Orders: { Order }, -- คำสั่งที่เจ้าของตั้งได้ (หน้าต่างจัดการร้าน)
}

-- คำสั่ง 1 ข้อ: เลือกได้ 1 ตัวเลือก
export type Order = { Id: string, Name: string, Default: string, Options: { { Id: string, Name: string } } }

local StaffConfig = {}

local TEE = 9112474888 -- Basic T-Shirt (Roblox)
local APRON = 9342708334 -- Apron - White
local JACKET = 8516620262 -- Hooded Jacket (Roblox)
local CARGO = 6984740059 -- Cargo Pants (Roblox)
local JEANS = 382537569 -- Black Jeans (Roblox)
local CREAM = Color3.fromRGB(255, 250, 238)

-- ระดับที่ห้ามแตะ (ตั้งแยกกันได้แต่ละคน) · เสื้อป้ายทองกับเสื้อที่ล็อกไว้ไม่มีใครแตะไม่ว่าตั้งยังไง
local function keep(default: string): Order
	return {
		Id = "Keep",
		Name = "ห้ามแตะเสื้อตั้งแต่",
		Default = default,
		Options = { { Id = "Rare", Name = "Rare" }, { Id = "Epic", Name = "Epic" }, { Id = "Legendary", Name = "Legendary" }, { Id = "None", Name = "แตะได้หมด" } },
	}
end

StaffConfig.MaxLevel = 5
StaffConfig.PriceGrowth = 3

StaffConfig.Roles = {
	{
		Id = "Cashier",
		Name = "แคชเชียร์",
		Icon = "🧾",
		Color = Color3.fromRGB(206, 72, 58),
		Pants = Color3.fromRGB(44, 46, 56),
		Uniform = { Pants = JEANS, Wear = { { Id = TEE, Type = "TShirt", Tint = CREAM }, { Id = APRON, Type = "DressSkirt", Tint = Color3.fromRGB(206, 72, 58) } } },
		HirePrice = 800,
		Cut = 0.03,
		CutText = "3% ของบิลที่คิดเงินให้",
		Description = "ยืนหลังเคาน์เตอร์ คิดเงินให้ตลอดแม้คุณไม่อยู่ สั่งได้ว่าลูกค้าต่อราคาแล้วให้ทำยังไง คุณคิดเงินเองไว ๆ ยังได้ทิปเหมือนเดิม",
		Needs = "เคาน์เตอร์ในร้าน",
		Orders = {
			{
				Id = "Haggle",
				Name = "ลูกค้าต่อราคา",
				Default = "Mid",
				Options = { { Id = "Accept", Name = "ลดให้เลย" }, { Id = "Mid", Name = "ขอครึ่งทาง" }, { Id = "Full", Name = "ไม่ลด" }, { Id = "Owner", Name = "รอฉันคุย" } },
			},
			{
				Id = "OwnerHere",
				Name = "ฉันอยู่ที่เคาน์เตอร์",
				Default = "Wait",
				Options = { { Id = "Wait", Name = "ให้ฉันคิดเอง" }, { Id = "Work", Name = "คิดต่อเลย" } },
			},
		},
		Stats = { { Time = 3 }, { Time = 2.4 }, { Time = 1.8 }, { Time = 1.3 }, { Time = 0.9 } },
		StatText = "คิดเงินคนละ {Time} วิ",
	},
	{
		Id = "Stocker",
		Name = "คนจัดของ",
		Icon = "🧺",
		Color = Color3.fromRGB(62, 124, 190),
		Pants = Color3.fromRGB(96, 82, 62),
		Uniform = { Wear = { { Id = CARGO, Type = "Pants" }, { Id = TEE, Type = "TShirt", Tint = Color3.fromRGB(62, 124, 190) } } },
		HirePrice = 5000,
		Cut = 0.03,
		CutText = "3% ของตัวที่แขวนให้",
		Description = "หยิบเสื้อจากชั้นเก็บไปขึ้นราวที่ว่าง ตั้งราคาให้ตามที่สั่ง และลดราคาตัวที่ลูกค้าบ่นว่าแพง ไม่แตะเสื้อที่คุณแขวนเอง",
		Needs = "ราวหรือตู้โชว์ที่มีช่องว่าง มีห้องหลังร้านจะไวขึ้น",
		Spot = true,
		Orders = {
			{ Id = "Band", Name = "ตั้งราคาแบบ", Default = "Fair", Options = { { Id = "Cheap", Name = "ถูก" }, { Id = "Fair", Name = "กลาง" }, { Id = "High", Name = "แพง" } } },
			{
				Id = "Pick",
				Name = "แขวนตัวไหนก่อน",
				Default = "Variety",
				Options = { { Id = "Variety", Name = "หลายแนว" }, { Id = "High", Name = "แพงก่อน" }, { Id = "Low", Name = "ถูกก่อน" }, { Id = "Trend", Name = "ตามเทรนด์" } },
			},
			{ Id = "Worn", Name = "เสื้อเปื้อนหรือขาด", Default = "Hang", Options = { { Id = "Hang", Name = "แขวนขายเลย" }, { Id = "Skip", Name = "เก็บไว้ก่อน" } } },
			{ Id = "Markdown", Name = "ลูกค้าบ่นว่าแพง", Default = "On", Options = { { Id = "On", Name = "ลดราคาให้" }, { Id = "Off", Name = "ไม่ต้องลด" } } },
			keep("Epic"),
		},
		Stats = { { Rest = 9, Carry = 1 }, { Rest = 7, Carry = 2 }, { Rest = 5, Carry = 3 }, { Rest = 3.5, Carry = 4 }, { Rest = 2, Carry = 6 } },
		StatText = "รอบละ {Carry} ตัว พัก {Rest} วิ",
	},
	{
		Id = "Rider",
		Name = "ไรเดอร์",
		Icon = "🛵",
		Color = Color3.fromRGB(64, 160, 92),
		Pants = Color3.fromRGB(40, 42, 48),
		Uniform = { Pants = JEANS, Wear = { { Id = TEE, Type = "TShirt", Tint = CREAM }, { Id = JACKET, Type = "Jacket", Tint = Color3.fromRGB(96, 214, 128) } }, Helmet = true },
		HirePrice = 12000,
		Cut = 0.15,
		CutText = "15% ของออเดอร์ที่ไปส่ง",
		Description = "รับออเดอร์จากกระดานไปส่งให้เองทีละงาน คุณส่งเองได้โบนัสความไว และรับได้ทีละ 3 งาน",
		Needs = "เสื้อในคลังที่ตรงกับงานบนกระดาน",
		Orders = {
			{ Id = "Take", Name = "รับงานแบบไหน", Default = "Profit", Options = { { Id = "Profit", Name = "คุ้มกว่าขาย" }, { Id = "All", Name = "ทุกงานที่ทำได้" } } },
			{ Id = "Leave", Name = "เหลืองานไว้ให้ฉัน", Default = "0", Options = { { Id = "0", Name = "ไม่ต้อง" }, { Id = "1", Name = "1 งาน" }, { Id = "2", Name = "2 งาน" } } },
			keep("Epic"),
		},
		Stats = { { Time = 110 }, { Time = 90 }, { Time = 72 }, { Time = 56 }, { Time = 42 } },
		StatText = "ไปกลับราว {Time} วิต่องาน",
	},
	{
		Id = "Cleaner",
		Name = "คนซักซ่อม",
		Icon = "🧵",
		Color = Color3.fromRGB(150, 104, 190),
		Pants = Color3.fromRGB(70, 66, 80),
		Uniform = { Pants = JEANS, Wear = { { Id = TEE, Type = "TShirt", Tint = Color3.fromRGB(150, 104, 190) }, { Id = APRON, Type = "DressSkirt", Tint = CREAM } } },
		HirePrice = 30000,
		Cut = 0.04,
		CutText = "4% ของตัวที่ซักหรือเย็บให้",
		Description = "ซักคราบด้วยเครื่องที่ร้านมี และเย็บรอยขาดให้ฟรี คุณเย็บเองยังได้สภาพดีกว่า มีห้องหลังร้านจะไปทำงานในนั้น",
		Needs = "เครื่องซักผ้า (เย็บอย่างเดียวไม่ต้องมี)",
		Spot = true,
		Orders = {
			{ Id = "Do", Name = "ให้ทำอะไร", Default = "Both", Options = { { Id = "Both", Name = "ซักและเย็บ" }, { Id = "Wash", Name = "ซักอย่างเดียว" }, { Id = "Sew", Name = "เย็บอย่างเดียว" } } },
			{ Id = "From", Name = "ทำตั้งแต่ระดับ", Default = "Common", Options = { { Id = "Common", Name = "ทุกตัว" }, { Id = "Uncommon", Name = "Uncommon" }, { Id = "Rare", Name = "Rare" } } },
			keep("Legendary"),
		},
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

-- ห้องหลังร้านที่มีชั้นเก็บเสื้อ (StockService): คนจัดของถือเพิ่มกี่ตัวต่อรอบ และพักเหลือกี่ส่วน
StaffConfig.StockRoom = { Carry = 1, Rest = 0.75 }

-- ค่าของเลเวลนี้ รวมโบนัสห้องหลังร้าน
function StaffConfig.StatsOf(role: StaffRole, level: number, stockRoom: boolean?): { [string]: number }
	local stats = role.Stats[math.clamp(level, 1, StaffConfig.MaxLevel)]
	if not stockRoom or role.Id ~= "Stocker" then
		return stats
	end
	return { Carry = stats.Carry + StaffConfig.StockRoom.Carry, Rest = math.round(stats.Rest * StaffConfig.StockRoom.Rest * 10) / 10 }
end

local function findOrder(roleId: any, orderId: any): Order?
	local role = StaffConfig.Get(roleId)
	for _, order in if role then role.Orders else {} do
		if order.Id == orderId then
			return order
		end
	end
	return nil
end

function StaffConfig.IsChoice(roleId: any, orderId: any, value: any): boolean
	local order = findOrder(roleId, orderId)
	for _, option in if order then order.Options else {} do
		if option.Id == value then
			return true
		end
	end
	return false
end

-- คำสั่งที่ใช้อยู่ตอนนี้ (settings = Data.StaffSettings) ยังไม่เคยตั้งหรือค่าเก่าใช้ไม่ได้แล้ว = ค่าเริ่มต้น
function StaffConfig.Order(settings: any, roleId: string, orderId: string): string
	local mine = type(settings) == "table" and settings[roleId]
	local value = type(mine) == "table" and mine[orderId]
	if value and StaffConfig.IsChoice(roleId, orderId, value) then
		return value
	end
	local order = findOrder(roleId, orderId)
	return if order then order.Default else ""
end

-- แคชเชียร์ที่ถูกสั่งให้รอเจ้าของ: ลูกค้ารอเกินกี่วินาทีแล้วคิดให้เลย (ไม่ปล่อยให้ลูกค้าเดินหนี)
StaffConfig.CashierWait = 15
StaffConfig.OwnerAtCounter = 11 -- studs: ใกล้เคาน์เตอร์แค่นี้ = เจ้าของอยู่ที่เคาน์เตอร์
StaffConfig.MarkdownRate = 0.92 -- คนจัดของลดราคาทีละเท่านี้ ไม่ต่ำกว่ามูลค่าต่ำสุดที่รู้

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
