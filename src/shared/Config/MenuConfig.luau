--!strict
-- MenuConfig: หน้าเมนูเริ่มเกม + หน้าเลือกแปลงร้าน (ใช้ใน client/Controllers/MenuController)
-- แก้ข้อความ / มุมกล้อง / เครดิต ได้ที่นี่ที่เดียว

export type Shot = {
	Title: string,
	Subtitle: string,
	From: Vector3, -- ตำแหน่งกล้องตอนเริ่มช็อต
	To: Vector3, -- ตำแหน่งกล้องตอนจบช็อต (กล้องเลื่อนช้า ๆ จาก From → To)
	LookFrom: Vector3, -- จุดที่กล้องมองตอนเริ่ม
	LookTo: Vector3, -- จุดที่กล้องมองตอนจบ
	Duration: number, -- วินาที
}

local MenuConfig = {
	GameTitle = "THRIFT SACK",
	GameTitle2 = "TYCOON",
	Tagline = "เปิดกระสอบ ลุ้นเสื้อแรร์ เปิดร้านมือสองของคุณเอง",
	Version = "alpha",

	-- เพลงหน้าเมนู (Roblox Audio ID) 0 = ไม่มีเพลง
	-- ค่าเริ่มต้น: "Happy Daze (b)" — APM Music (ฟรีใน Creator Store ใช้ในเกม Roblox ได้)
	MusicId = 1839993539,
	MusicVolume = 0.5, -- ความดังเริ่มต้น 0..1 ของผู้เล่นใหม่ (ปรับ/ปิดได้ในหน้าตั้งค่า แล้ว server จำไว้ใน Data.Settings)
	-- เพลงเล่นต่อหลังเลือกแปลง ปรับได้จากปุ่ม "เสียง" ในแถบซ้าย

	FadeTime = 0.7, -- วินาทีที่จอมืดตอนเปลี่ยนช็อต

	-- ฉากวนโชว์แมพหลังเมนู (เลือกมุมที่หันหนีแสงอาทิตย์ตอนเย็น ภาพจะไม่ขาวโพลน)
	Shots = {
		{
			Title = "ท่าเรือสินค้า",
			Subtitle = "เรือขนกระสอบเสื้อผ้ามือสองเข้าเมืองทุกวัน",
			From = Vector3.new(-1035, 82, 585),
			To = Vector3.new(-1085, 64, 525),
			LookFrom = Vector3.new(-1200, 15, 400),
			LookTo = Vector3.new(-1210, 15, 392),
			Duration = 10,
		},
		{
			Title = "โกดังกระสอบ",
			Subtitle = "ซื้อกระสอบ แบกกลับร้าน ลุ้นเสื้อหายาก",
			From = Vector3.new(-815, 62, 295),
			To = Vector3.new(-858, 48, 350),
			LookFrom = Vector3.new(-965, 20, 405),
			LookTo = Vector3.new(-975, 20, 410),
			Duration = 10,
		},
		{
			Title = "เมืองเก่า",
			Subtitle = "ถนนสายหลัก ร้านซักผ้า และร้านเย็บผ้า",
			From = Vector3.new(-565, 50, 352),
			To = Vector3.new(-470, 40, 300),
			LookFrom = Vector3.new(-300, 12, 220),
			LookTo = Vector3.new(-215, 12, 198),
			Duration = 10,
		},
		{
			Title = "สถานีเมืองท่า",
			Subtitle = "รถไฟสินค้าวิ่งเข้าจอดทุกรอบ",
			From = Vector3.new(1012, 31, -22),
			To = Vector3.new(998, 26, 22),
			LookFrom = Vector3.new(915, 20, 60),
			LookTo = Vector3.new(908, 18, 76),
			Duration = 10,
		},
		{
			Title = "ท่าเรือเฟอร์รี่",
			Subtitle = "ขับรถขึ้นเรือข้ามฟากได้จริง",
			From = Vector3.new(-1485, 56, -378),
			To = Vector3.new(-1440, 44, -432),
			LookFrom = Vector3.new(-1300, 15, -490),
			LookTo = Vector3.new(-1290, 15, -480),
			Duration = 10,
		},
	} :: { Shot },

	-- มุมกล้องตอนดูแผนที่รวม (เห็นทั้ง 6 แปลง) + ลดหมอกชั่วคราวให้มองไกลได้ชัด
	Overview = {
		Position = Vector3.new(-80, 830, 840), -- ถอยกล้องให้หมุดแปลง 6 (ใกล้กล้องสุด) ไม่ไปทับแถบเลขแปลงด้านล่าง
		LookAt = Vector3.new(-80, 0, 30),
		AtmosphereDensity = 0.12,
		AtmosphereHaze = 1,
	},

	-- ข้อมูลแปลงร้าน (เลขตรงกับ PlotLocation1..6 / Map.LandGrid.Land1..6)
	Plots = {
		[1] = { Name = "ย่านโกดัง ใกล้ท่าเรือ", Blurb = "ใกล้โกดังกระสอบที่สุด ซื้อแล้วแบกกลับร้านได้ไว" },
		[2] = { Name = "เมืองเก่า ถนนใหญ่", Blurb = "กลางเมืองเก่า เดินไปร้านซักผ้าได้ใกล้ ๆ" },
		[3] = { Name = "ใกล้สถานีรถไฟ", Blurb = "ริมถนนสายตะวันออก ติดร้านรถและสถานีรถไฟ" },
		[4] = { Name = "บ้านริมน้ำ ฝั่งเหนือ", Blurb = "ย่านเงียบริมแม่น้ำ ทางไปท่าเรือเฟอร์รี่" },
		[5] = { Name = "ทางขึ้นวัด ข้ามสะพาน", Blurb = "เชิงเขาใกล้ลานกลาง ทางขึ้นวัดบนเขา" },
		[6] = { Name = "ทางไปตลาด", Blurb = "ใกล้ร้านเย็บผ้าและตลาดนัด" },
	} :: { [number]: { Name: string, Blurb: string } },

	-- ระยะทางที่โชว์บนการ์ดแปลง (หาโมเดลตาม Path ใน workspace)
	Landmarks = {
		{ Label = "โกดังกระสอบ", Icon = "🏭", Path = { "Factory" } },
		{ Label = "ร้านซักผ้า", Icon = "🧼", Path = { "Map", "Places", "Laundromat" } },
		{ Label = "ร้านเย็บผ้า", Icon = "🧵", Path = { "Map", "Places", "Tailor" } },
	},
	MetersPerStud = 0.28,

	HowToPlay = {
		{ Icon = "🏭", Title = "ซื้อกระสอบ", Text = "ขับซาเล้งไปจอดใกล้โกดัง กด E ค้างที่กระสอบเพื่อซื้อ ขึ้นรถให้เลย ขนได้ทีละ 3 ใบ" },
		{ Icon = "🛺", Title = "ขนกลับร้าน", Text = "ขับกลับร้านแล้วกด F ค้างที่ซาเล้งเพื่อขนลง หารถไม่เจอกด V เรียกได้" },
		{ Icon = "🎁", Title = "เปิดกระสอบ", Text = "กด E ค้างที่กระสอบ ลุ้นเสื้อ 6 ระดับ ตั้งแต่ Common จนถึง Mythic" },
		{ Icon = "👕", Title = "แขวนขาย", Text = "กด E ที่ราว เลือกเสื้อแล้วกดราคา ถูก กลาง หรือแพง ลูกค้าแต่ละคนหาเสื้อคนละหมวด" },
		{ Icon = "💰", Title = "คิดเงิน", Text = "ลูกค้าถือเสื้อมาที่เคาน์เตอร์ กด E คิดเงิน บางคนขอต่อราคา ดูสีหน้าก่อนตอบ" },
		{ Icon = "✨", Title = "เพิ่มมูลค่า", Text = "ซักคราบที่ร้านซักผ้า เย็บรอยขาดที่ร้านเย็บผ้า เสื้อสภาพดีขายได้แพงขึ้น" },
	},

	Credits = {
		{ Role = "สร้างเกม", Names = { "Achirawin", "Ballmuangrod" } },
		{ Role = "เพลงหน้าเมนู", Names = { "\"Happy Daze\" — APM Music" } },
		{ Role = "ขอบคุณ", Names = { "ผู้เล่นทุกคนที่มาลองเปิดร้าน" } },
	},
}

return MenuConfig
