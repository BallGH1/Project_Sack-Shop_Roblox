--!strict
-- GameConfig: ค่าตั้งค่ารวมของเกม (ปรับตัวเลขที่นี่ที่เดียว)
-- อยู่ใน ReplicatedStorage เพราะไม่มีข้อมูลลับ client อ่านได้

local GameConfig = {
	MaxPlayers = 6, -- ต้องไปตั้ง Server Size = 6 ใน Creator Hub ด้วย (ดู README)
	StartingMoney = 500, -- เงินเริ่มต้นของผู้เล่นใหม่ (ซื้อกระสอบ Basic ได้ 2 ใบ)

	Data = {
		StoreName = "PlayerData_v3", -- เปลี่ยนชื่อ = ล้างข้อมูลทุกคน (ใช้ตอนเทส)
		AutosaveInterval = 90, -- วินาที
		SessionLockTimeout = 300, -- วินาที: lock เก่ากว่านี้ถือว่าเซิร์ฟเวอร์เดิมตายแล้ว ยึดได้
		LoadRetries = 6,
		RetryDelay = 3,
	},

	World = {
		-- true = ใช้แมพที่สร้างเองใน Studio (City / Plots หรือ ShopTemplate / Factory) ห้ามสคริปต์สร้างฉากซ้ำ
		-- false = สคริปต์สร้างเมือง/ร้าน/โรงงานให้เอง (ใช้ตอนเทสในไฟล์เปล่า)
		UseStudioMap = true,
	},

	Plots = {
		Count = 6, -- แปลงมาจาก Workspace.PlotLocations ในแมพ (ระบบก่อสร้างร้านดู Config/BuildConfig)
		-- ใช้เฉพาะ WorldService ตอน UseStudioMap = false (สร้างเมืองทดสอบด้วยโค้ด)
		PlaceholderRadius = 260,
		PlaceholderSize = 70,
	},

	Sacks = {
		SlotCount = 10, -- จุดวางกระสอบในโรงงาน (แบ่งให้กระสอบทุกแบบเท่า ๆ กัน มีของตลอด)
		RestockDelay = 5, -- วินาที: ซื้อไปแล้วมีใบใหม่แบบเดียวกันมาแทน
		BuyHoldDuration = 0.4, -- กด E ค้างกี่วินาทีถึงจะซื้อ
		BuyDistance = 8, -- studs
		CarryWalkSpeedMultiplier = 0.7, -- แบกแล้วเดินช้าลงเหลือ 70%
		MaxStored = 24, -- เก็บกระสอบในร้านได้สูงสุด รวมกรอบเทป (4) กับชั้นทุกอัน
		PityOpens = 5, -- เปิดแบบเดียวกันติดกันเท่านี้ใบไม่เจอ Rare ขึ้นไป ใบถัดไปการันตี 1 ตัว
		RescueCooldown = 60, -- วินาที: เว้นระยะการแจกกระสอบฟรีให้คนที่หมดตัว
		OpenHoldDuration = 0.8, -- กด E ค้างเพื่อเปิดกระสอบ
		-- โมเดลกระสอบอัดก้อน (art/sacks/Bale.obj) ใส่ ID หลังอัปโหลด / 0 = ใช้กล่องสีแบบเดิม
		-- texture แต่ละชนิดใส่ใน SackTypes.TextureId
		BaleMeshId = 73373257845940,
		BaleSize = Vector3.new(3.08, 2.57, 2.44), -- ขนาดจริงของ Bale.obj (stud)
	},

	Shirts = {
		InventoryCapacity = 60, -- จำนวนเสื้อในคลังตอนเริ่ม (เพิ่มด้วยตู้เก็บเสื้อ)
		MaxInventoryCapacity = 200,
	},

	-- ซาเล้งขนกระสอบ (ได้ฟรีทุกคน) ดู VehicleService / client VehicleController
	Saleng = {
		Capacity = 3, -- ขนกระสอบได้กี่ใบ
		MaxSpeed = 42, -- studs/วินาที (เดินปกติ 16)
		ReverseSpeed = 14,
		Acceleration = 24,
		Braking = 55,
		TurnSpeed = 2.1, -- เรเดียน/วินาที
		LoadDistance = 75, -- ซาเล้งจอดใกล้จุดขายไม่เกินนี้ ซื้อแล้วขึ้นรถให้เลย
		SummonCooldown = 4,
		FarDistance = 150, -- รถที่มีกระสอบอยู่ไกลกว่านี้ เรียกแล้วต้องรอ (กันรีเซ็ตตัวกลับร้านแล้วเรียกของตามมาทันที)
		FarDelay = 20,
	},

	Shop = {
		MaxPrice = 9999999, -- ราคาตั้งขายสูงสุด
		InteractDistance = 16, -- ต้องยืนใกล้ราวแค่ไหนถึงจะวาง/แก้ราคาได้
		TeeMeshId = 97741502367343, -- โมเดลเสื้อ 3D (อัปโหลด art/shirts/mesh/tee.obj แล้วใส่เลข id) 0 = ยังไม่มี
		TeeMeshScale = 1.2, -- ถ้าเสื้อบนราวใหญ่/เล็กเกินไปให้ปรับตรงนี้
		TeeFacingFlip = false, -- ถ้าลายเสื้อบนราวไปอยู่ด้านหลัง (หันเข้าผนัง/หลังร้าน) ให้เปลี่ยนเป็น true

		Customer = {
			IntervalMin = 15, -- วินาที: NPC เดินเข้าร้านทุก Min..Max
			IntervalMax = 30,
			PerShirtSpeedup = 0.15, -- เสื้อแขวนเพิ่มทีละตัว NPC มาถี่ขึ้น 15%
			MaxPerShop = 2, -- NPC ในร้านพร้อมกันสูงสุด
			WalkSpeed = 10,
			LookTime = 1.4, -- วินาทีที่ใช้ดูเสื้อแต่ละตัว
			MaxStops = 3, -- ลูกค้าเดินดูได้กี่จุด (ราว/ตู้/กรอบ) ต่อการมาหนึ่งครั้ง
			CheckoutPatience = 45, -- วินาทีที่ยอมรอให้คิดเงิน เกินนี้วางเสื้อคืนแล้วเดินออก
		},
	},

	-- ซักผ้า: เครื่องหยอดเหรียญที่ร้านซักผ้าในเมือง + กติกาการซัก (เครื่องที่ซื้อเองดู Config/Furniture หมวด Machines)
	Laundry = {
		CityPrice = 50, -- ค่าซักต่อรอบที่ร้านซักผ้าในเมือง
		CityCapacity = 3, -- ซักได้กี่ตัวต่อรอบ
		CityDuration = 45, -- วินาทีต่อรอบ
		ConditionGain = 15, -- ซักแล้วสภาพเสื้อดีขึ้นกี่ %
		InteractDistance = 14, -- ต้องยืนใกล้เครื่องแค่ไหนถึงจะสั่งซัก/เก็บผ้าได้
	},

	-- ร้านเย็บผ้า: ซ่อมรอยขาด / ผ้ายืด ด้วยมินิเกมเย็บ (ซ่อมสำเร็จเสมอ ยิ่งเย็บแม่นสภาพยิ่งขึ้นเยอะ)
	--   ขนาดความเสียหาย (เล็ก/กลาง/ใหญ่) ดูจากสภาพเสื้อ: ≤20% ใหญ่ · ≤35% กลาง · ที่เหลือเล็ก
	Tailor = {
		-- ค่าซ่อมพื้นฐานตามความแรร์ (× ตัวคูณขนาดความเสียหาย)
		BasePrice = { Common = 5, Uncommon = 20, Rare = 70, Epic = 300, Legendary = 1500, Mythic = 8000 },
		LevelPriceMultiplier = { 1, 1.5, 2.2 }, -- เล็ก / กลาง / ใหญ่
		LevelGain = { 16, 22, 28 }, -- สภาพที่ดีขึ้นสูงสุด (เย็บเพอร์เฟกต์ทุกเข็ม)
		LevelStitches = { 5, 7, 9 }, -- จำนวนเข็มในมินิเกม
		MinQuality = 0.5, -- เย็บพลาดทุกเข็มยังได้ครึ่งหนึ่งของสภาพที่เพิ่ม
		MinSecondsPerStitch = 0.3, -- กันโกง: เย็บเร็วกว่านี้ไม่ได้
		SessionTimeout = 180, -- วินาที: เปิดมินิเกมค้างไว้นานกว่านี้ จักรจะว่างให้คนอื่น
		InteractDistance = 12,
	},

	-- ตกแต่งร้าน (ของที่ขายดูใน Config/Furniture)
	Decor = {
		MaxFurniture = 100, -- วางของได้สูงสุดต่อร้าน (ไม่นับผนัง)
		-- ความสวยของร้าน (Furniture.ShopBeauty) → ลูกค้ามาถี่ขึ้นสูงสุด BeautyMaxSpeedup (0 = ปิดระบบนี้)
		BeautyMaxSpeedup = 0.6,
		BeautyHalf = 200, -- ความสวยเท่านี้ได้ครึ่งหนึ่งของโบนัสสูงสุด
		RefundRate = 0.5, -- ขายคืนได้เงินกลับกี่ %
	},

	-- บัญชีทดสอบ (ของคุณ) ได้สิทธิ์พิเศษไว้เทสเกม — ก่อนเปิดเกมจริงควรตั้ง OnlyInStudio = true
	Dev = {
		OnlyInStudio = false, -- true = ใช้ได้เฉพาะตอนเทสใน Studio
		UserIds = {}, -- ใส่ UserId (ตัวเลข) ปลอดภัยกว่าชื่อ เพราะชื่อเปลี่ยนได้
		Usernames = { "Ballmuangrod" }, -- ชื่อผู้ใช้ Roblox (ไม่ใช่ชื่อที่แสดง)
		WalkSpeed = 100, -- วิ่งเร็ว (ปกติ 16) ใส่ 0 = ปิด
		Money = 1000000, -- เข้าเกมทุกครั้งเติมเงินให้ไม่ต่ำกว่านี้ ใส่ 0 = ปิด
	},
}

return GameConfig
