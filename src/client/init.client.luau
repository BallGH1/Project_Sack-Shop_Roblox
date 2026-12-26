-- Client bootstrap: โหลด Controllers (UI / เอฟเฟกต์ฝั่ง client) แล้วเรียก Start()
-- client ห้ามตัดสินอะไรเอง ทุกอย่างส่ง request ไป server ผ่าน ReplicatedStorage.Remotes

local ControllersFolder = script:WaitForChild("Controllers")

local LOAD_ORDER = {
	"NotificationController",
	"SoundController", -- เสียงสั้น ๆ ในร้าน
	"MenuController", -- หน้าเมนูเริ่ม + เลือกแปลงร้าน (มาก่อน HUD: ซ่อน UI อื่นไว้จนกว่าจะเลือกแปลง)
	"HudController", -- ต้องมาก่อน controller ที่เพิ่มปุ่มแถบซ้าย
	"SackOpenController",
	"InventoryController",
	"DisplayController",
	"DecorController",
	"WashController", -- เครื่องซักผ้า: แอนิเมชัน + หน้าต่างเลือกเสื้อ
	"SewController", -- ร้านเย็บผ้า: เลือกเสื้อ + มินิเกมเย็บ + แอนิเมชันจักร
	"FountainController", -- น้ำพุวงเวียน: ไฟเปลี่ยนสี + จังหวะน้ำ
	"AlbumController",
	"ShopReportController", -- ดาวร้าน + เทรนด์ + หน้าต่างร้านของฉัน
	"ManageController", -- พนักงาน โฆษณา สรุปยอด ช่วงคนแห่
	"DeliveryController", -- งานส่งของ + หมุดปลายทาง
	"QuestController", -- ภารกิจรายวัน + อันดับร้าน
	"GuideController", -- แถบเป้าหมายต่อไป ทูทอเรียล คำแนะนำ
	"MoverController", -- ขยับรถลูกค้า/ไรเดอร์ให้ลื่น
	"HaggleController", -- ต่อราคากับลูกค้าที่เคาน์เตอร์
	"VehicleController", -- ขับซาเล้ง + ปุ่มเรียกรถ
	"TrainController", -- รถไฟสินค้าวิ่งเข้าจอดสถานี (ภาพล้วน)
	"AdminController", -- หน้าหลังบ้าน (ขึ้นเฉพาะแอดมิน)
}

for _, name in LOAD_ORDER do
	local controller = require(ControllersFolder:WaitForChild(name))
	if controller.Start then
		controller:Start()
	end
end
