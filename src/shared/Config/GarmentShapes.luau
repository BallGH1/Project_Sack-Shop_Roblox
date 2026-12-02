--!strict
-- GarmentShapes: ทรงเสื้อ 3D (1 ทรง = 1 โมเดล ใช้ร่วมกันทุกลาย)
-- ไฟล์โมเดลอยู่ที่ art/shirts/mesh/<ชื่อทรง>.obj (สร้างด้วย art/blender/build_garment.py)
-- นำเข้าด้วย ไฟล์ → นำเข้า 3D แล้วเอาเลข MeshContent มาใส่ MeshId / 0 = ยังไม่มี (ใช้แบบเดิมแทน)
-- Size = ขนาดโมเดล (studs) ใช้วางไม้แขวนให้พอดีหัวเสื้อ
-- TexCenter = พิกเซลของ texture (ด้านหน้า 0..512) ที่อยู่ตรงกลางกล่องโมเดล
--   ใช้วางชั้นตำหนิ (Texture) ให้ตรงลายบนโมเดลพอดี — คำนวณจาก .obj ถ้าปั้นโมเดลใหม่ต้องคำนวณใหม่

export type Shape = { MeshId: number, Size: Vector3, TexCenter: Vector2 }

local GarmentShapes: { [string]: Shape } = {
	-- ทุกทรง: โมเดลมีปริมาตรจาก Blender (art/blender/build_garment.py แบบ realistic)
	Tee = { MeshId = 87199720834647, Size = Vector3.new(2.37, 2.83, 0.67), TexCenter = Vector2.new(256, 227.0) },
	LongSleeve = { MeshId = 101694462820887, Size = Vector3.new(2.69, 2.89, 0.81), TexCenter = Vector2.new(256, 231.3) },
	Hoodie = { MeshId = 87968709815539, Size = Vector3.new(2.77, 3.14, 0.89), TexCenter = Vector2.new(256, 240.0) },
	-- Jacket: แจ็กเก็ตซิป (racing)
	Jacket = { MeshId = 124295563976641, Size = Vector3.new(2.72, 2.91, 0.83), TexCenter = Vector2.new(256, 233.4) },
	-- VarsityJacket: เส้นรอบรูป/texture เดียวกับ Jacket แต่เป็นสาบ + กระดุมแป๊ก (art/shirts/mesh/VarsityJacket.obj)
	VarsityJacket = { MeshId = 137566852353013, Size = Vector3.new(2.72, 2.91, 0.83), TexCenter = Vector2.new(256, 233.4) },
}

return GarmentShapes
