--!strict
-- DefectShapes: สร้างอัตโนมัติโดย art/generate_defects.py — ห้ามแก้มือ (แก้ที่สคริปต์แล้วรันใหม่)
-- Tears[level][pos] = เส้นกลางรอยขาด (พิกัด px ด้านหน้าของ texture 1024x512) ตรงกับรูป tear_<level>_<pos>.png
-- มินิเกมเย็บผ้าวางจุดเย็บตามเส้นนี้ → เย็บตรงรอยขาดที่เห็นบนเสื้อจริง

local DefectShapes = {
	TearPositions = { "a", "b", "c" },
	StainCount = 4,
	Tears = {
		[1] = {
			a = { Vector2.new(282.6, 196.6), Vector2.new(290.8, 195.3), Vector2.new(295.5, 187.8), Vector2.new(303.2, 185.7), Vector2.new(308.9, 180.0), Vector2.new(315.5, 175.8), Vector2.new(322.7, 172.8), Vector2.new(330.9, 171.8), Vector2.new(337.4, 167.4) },
			b = { Vector2.new(169.3, 230.4), Vector2.new(176.2, 233.8), Vector2.new(183.0, 237.8), Vector2.new(191.3, 237.8), Vector2.new(197.1, 244.2), Vector2.new(204.3, 247.1), Vector2.new(211.3, 250.4), Vector2.new(219.3, 251.5), Vector2.new(226.7, 253.6) },
			c = { Vector2.new(281.3, 340.3), Vector2.new(289.0, 339.4), Vector2.new(296.5, 336.8), Vector2.new(304.5, 338.6), Vector2.new(312.3, 337.8), Vector2.new(319.8, 335.8), Vector2.new(326.9, 330.9), Vector2.new(334.8, 331.2), Vector2.new(342.7, 331.7) },
		},
		[2] = {
			a = { Vector2.new(269.4, 203.6), Vector2.new(279.1, 197.3), Vector2.new(290.4, 194.2), Vector2.new(298.7, 185.3), Vector2.new(311.5, 184.8), Vector2.new(320.7, 177.6), Vector2.new(328.2, 167.3), Vector2.new(341.4, 167.6), Vector2.new(350.6, 160.4) },
			b = { Vector2.new(155.3, 224.8), Vector2.new(167.3, 225.9), Vector2.new(177.2, 232.0), Vector2.new(188.5, 234.9), Vector2.new(197.7, 242.7), Vector2.new(207.9, 248.1), Vector2.new(219.2, 250.8), Vector2.new(229.9, 255.3), Vector2.new(240.7, 259.2) },
			c = { Vector2.new(266.4, 342.4), Vector2.new(277.9, 341.0), Vector2.new(289.3, 339.7), Vector2.new(300.3, 335.1), Vector2.new(312.5, 339.6), Vector2.new(323.6, 335.6), Vector2.new(334.8, 332.6), Vector2.new(346.5, 333.5), Vector2.new(357.6, 329.6) },
		},
		[3] = {
			a = { Vector2.new(257.0, 210.2), Vector2.new(267.9, 198.6), Vector2.new(284.9, 198.8), Vector2.new(299.0, 193.2), Vector2.new(308.4, 178.9), Vector2.new(323.1, 174.7), Vector2.new(339.0, 172.7), Vector2.new(347.8, 157.2), Vector2.new(363.0, 153.8) },
			b = { Vector2.new(142.4, 219.5), Vector2.new(155.1, 228.0), Vector2.new(168.9, 234.0), Vector2.new(182.4, 240.5), Vector2.new(197.9, 242.1), Vector2.new(213.5, 243.7), Vector2.new(226.3, 252.2), Vector2.new(239.1, 260.4), Vector2.new(253.6, 264.5) },
			c = { Vector2.new(252.6, 344.4), Vector2.new(267.2, 340.8), Vector2.new(282.0, 337.8), Vector2.new(297.1, 337.7), Vector2.new(312.7, 341.3), Vector2.new(326.6, 331.9), Vector2.new(341.6, 330.9), Vector2.new(356.9, 331.9), Vector2.new(371.4, 327.6) },
		},
	},
}

return DefectShapes
