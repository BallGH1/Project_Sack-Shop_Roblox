-- Server bootstrap: โหลดทุก Service ตามลำดับ แล้วเรียก Init() ทั้งหมดก่อน ค่อยเรียก Start()
--   Init  = เตรียมของ (ห้ามพึ่ง service อื่นที่ยังไม่ Init)
--   Start = เริ่มฟัง event / loop (ตอนนี้ทุก service Init เสร็จแล้ว เรียกหากันได้)
-- เพิ่ม service ใหม่: สร้างไฟล์ใน src/server/Services แล้วใส่ชื่อในลิสต์ข้างล่าง

local ServicesFolder = script:WaitForChild("Services")

local LOAD_ORDER = {
	"DataService",
	"PlotService",
	"DevService", -- บัญชีทดสอบ: วิ่งเร็ว + เงินเยอะ
	"SackService",
	"LedgerService", -- จดว่าร้านขายได้เท่าไหร่ ใครทำอะไร ลูกค้าหายเพราะอะไร
	"WorldService", -- ต้องอยู่หลัง Plot/Sack (สร้างเมืองรอบร้านและโรงงาน)
	"InventoryService",
	"PurchaseService", -- ของที่ซื้อด้วย Robux (ใบเสร็จ + สิทธิ์ข้ามฉากเปิดกระสอบ)
	"AlbumService", -- รางวัลอัลบั้ม ประกาศของหายาก
	"SackOpenService",
	"ShopService",
	"BuildService", -- ที่ดิน/ผนังของร้าน (DecorService เรียกสร้างก่อนวางของ)
	"DecorService", -- ต้องอยู่หลัง ShopService (วางของตกแต่ง แล้วให้ ShopService วาดเสื้อ)
	"StockService", -- ชั้นเก็บเสื้อที่เห็นของจริง และห้องหลังร้าน
	"WashService", -- เครื่องซักผ้า (ของตกแต่ง + ร้านซักผ้าในเมือง)
	"SewService", -- ร้านเย็บผ้า: ซ่อมรอยขาด/ผ้ายืดด้วยมินิเกม
	"TrendService", -- เทรนด์ของเมือง (หมวดเสื้อขายดี)
	"ShopScoreService", -- ความน่าเข้า ดาวร้าน และเหตุผลที่ลูกค้าหาย
	"RushService", -- ช่วงคนแห่ (แจกฟรีเป็นครั้งคราว)
	"BuddyService", -- จำว่าเล่นกับเพื่อนคนไหนบ่อย (สกินเพื่อนใน NpcLooks)
	"NPCService", -- คนเดินผ่าน ลูกค้า คิดเงิน ต่อราคา
	"TownsfolkService", -- คนประจำที่ในเมือง (ผู้โดยสารสถานี พนักงานร้านต่าง ๆ) ใช้สกินชุดเดียวกับลูกค้า
	"StaffService", -- พนักงานที่เดินทำงานในร้าน
	"DeliveryService", -- กระดานงานส่งของ คนรับของ ไรเดอร์
	"ManageService", -- จ้างคน ตั้งคำสั่งพนักงาน โฆษณา ป้ายเปิดปิดร้าน สรุปยอด
	"ParkingService", -- ลูกค้าขับรถมาจอดหน้าร้าน
	"DailyService", -- ภารกิจรายวัน
	"RankService", -- อันดับร้าน ไปเที่ยวร้านคนอื่น
	"TutorialService", -- สอนเล่น เป้าหมายต่อไป คำแนะนำ
	"StatsService", -- สถิติเข้า Analytics ของ Roblox
	"MetricsService", -- นับสถิติรายวันไว้ดูในหน้าหลังบ้าน (ใครหลุดตรงไหน)
	"AdminService", -- หน้าหลังบ้านของแอดมิน: เพิ่มเงิน ให้กระสอบ ดูสถิติ
	"VehicleService", -- ซาเล้งขนกระสอบ (หลัง SackService และ NPCService: ใช้ collision group ของลูกค้า)
}

local services = {}
for _, name in LOAD_ORDER do
	services[name] = require(ServicesFolder:WaitForChild(name))
end

-- service ไหนพัง ให้ตัวอื่นยังทำงานต่อ และบอกชัดๆ ใน Output ว่าตัวไหนพังเพราะอะไร
local failed = {}
local function run(name: string, method: string)
	local service = services[name]
	if failed[name] or not service[method] then
		return
	end
	local ok, err = xpcall(function()
		service[method](service)
	end, debug.traceback)
	if not ok then
		failed[name] = true
		warn(("[Server] %s:%s() พัง -> %s"):format(name, method, tostring(err)))
	end
end

for _, name in LOAD_ORDER do
	run(name, "Init")
end
for _, name in LOAD_ORDER do
	run(name, "Start")
end

if next(failed) then
	local names = {}
	for name in failed do
		table.insert(names, name)
	end
	warn("[Server] service ที่พัง: " .. table.concat(names, ", ") .. " (ดูข้อความด้านบนใน Output)")
else
	print("[Server] Services started:", table.concat(LOAD_ORDER, ", "))
end
