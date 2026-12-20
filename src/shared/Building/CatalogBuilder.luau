-- CatalogBuilder: โมเดลของทุกชิ้นใน Config/FurnitureCatalog (FurnitureBuilder เรียกใช้ ชื่อฟังก์ชัน = Id)
--
-- พิกัด: ของวางพื้น y = ความสูงจากพื้น · ของติดผนัง y = เทียบกับกลางชิ้น, ด้านหลัง (+Z) แนบผนัง
--        หน้าของชิ้น = -Z
-- ทุกชิ้นส่วนเป็นภาพอย่างเดียว (ไม่ชน ไม่รับคลิก) การชนใช้กล่องล่องหนกล่องเดียวจาก k.solid()
--   → ลูกค้าหาทางเดินเร็ว และเกมเบา แม้วางของเต็มร้าน

local CatalogBuilder = {}

return function(kit)
	local part, hidden, slot, C, M = kit.part, kit.hidden, kit.slot, kit.C, kit.M
	local rgb, rad, v = Color3.fromRGB, math.rad, Vector3.new
	local AXIS_Y = CFrame.Angles(0, 0, math.pi / 2)
	local AXIS_Z = CFrame.Angles(0, math.pi / 2, 0)

	local WHITE, BLACK, CREAM = rgb(244, 242, 236), rgb(36, 37, 42), rgb(238, 226, 200)
	local RED, BLUE, GREEN, YELLOW = rgb(204, 62, 56), rgb(62, 112, 190), rgb(86, 146, 84), rgb(240, 196, 70)
	local ORANGE, PINK, PURPLE, TEAL = rgb(232, 126, 56), rgb(240, 130, 170), rgb(132, 92, 180), rgb(74, 160, 156)
	local OAK, WALNUT, PINE = rgb(176, 126, 80), rgb(92, 62, 44), rgb(206, 166, 116)
	local GOLD, STEEL, IRON, SILVER = rgb(216, 170, 70), rgb(160, 166, 174), rgb(50, 52, 58), rgb(196, 200, 208)
	local TERRA, LEAF, LEAF2, DIRT = rgb(184, 104, 72), rgb(84, 146, 70), rgb(58, 116, 60), rgb(84, 60, 44)
	local GRASS = M.Plastic -- ใบไม้ผิวเรียบสีสด เข้ากับต้นไม้ในแมพ (LeafyGrass ลายมืดและรก)
	local MARBLE = kit.material("Marble")
	local LEATHER = kit.material("Leather")
	local CARPET = kit.material("Carpet")
	local SLATE = kit.material("Slate")
	local SMOOTH, WOOD, PLANKS, METAL, GLASS, NEON, FABRIC = M.Plastic, M.Wood, M.Planks, M.Metal, M.Glass, M.Neon, M.Fabric
	local BRIGHT = { RED, YELLOW, BLUE, GREEN, PINK, ORANGE, PURPLE, TEAL }

	local items: { [string]: (any) -> () } = {}

	-- ชุดเครื่องมือของ 1 ชิ้น
	local function makeTools(model: Model, size: Vector3, onWall: boolean)
		local base = if onWall then 0 else -size.Y / 2
		local k = { W = size.X, H = size.Y, D = size.Z, Model = model }

		local function finish(p: Part): Part
			p.CanCollide = false
			p.CanQuery = false
			local s = p.Size
			if s.X * s.Y * s.Z < 0.6 then
				p.CastShadow = false
			end
			return p
		end
		-- กล่อง: กลางชิ้นที่ (x, y, z) · rot = CFrame หมุน (ไม่ใส่ก็ได้)
		function k.b(x, y, z, sx, sy, sz, color, mat, rot): Part
			return finish(part(model, "Part", v(sx, sy, sz), CFrame.new(x, base + y, z) * (rot or CFrame.identity), color, mat or SMOOTH, false))
		end
		-- ทรงกระบอก ตั้ง (c) / หันหน้า (cz) / นอนขวาง (cx): d = เส้นผ่านศูนย์กลาง, h = ความยาว
		local function cylinder(x, y, z, d, h, color, mat, rot, axis): Part
			local p = finish(part(model, "Part", v(h, d, d), CFrame.new(x, base + y, z) * (rot or CFrame.identity) * axis, color, mat or SMOOTH, false))
			p.Shape = Enum.PartType.Cylinder
			return p
		end
		function k.c(x, y, z, d, h, color, mat, rot): Part
			return cylinder(x, y, z, d, h, color, mat, rot, AXIS_Y)
		end
		function k.cz(x, y, z, d, h, color, mat, rot): Part
			return cylinder(x, y, z, d, h, color, mat, rot, AXIS_Z)
		end
		function k.cx(x, y, z, d, h, color, mat, rot): Part
			return cylinder(x, y, z, d, h, color, mat, rot, CFrame.identity)
		end
		function k.s(x, y, z, d, color, mat): Part
			local p = finish(part(model, "Part", v(d, d, d), CFrame.new(x, base + y, z), color, mat or SMOOTH, false))
			p.Shape = Enum.PartType.Ball
			return p
		end
		-- แท่งจากจุด a ไป b (หนา t)
		function k.rod(a: Vector3, b: Vector3, t, color, mat): Part
			local from, to = a + v(0, base, 0), b + v(0, base, 0)
			return finish(part(model, "Part", v(t, t, (to - from).Magnitude), CFrame.lookAt((from + to) / 2, to), color, mat or METAL, false))
		end
		function k.glass(p: Part, transparency): Part
			p.Transparency = transparency
			p.CastShadow = false
			return p
		end
		function k.light(p: Part, color, range, brightness)
			local l = Instance.new("PointLight")
			l.Color, l.Range, l.Brightness = color, range, (brightness or 1) * 0.65
			l.Parent = p
		end
		-- ตัวหนังสือบนหน้า -Z ของชิ้น
		function k.text(p: Part, text, color, font, face)
			local gui = Instance.new("SurfaceGui")
			gui.Face = face or Enum.NormalId.Front
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 50
			gui.LightInfluence = if p.Material == NEON then 0 else 0.6
			gui.Parent = p
			local label = Instance.new("TextLabel")
			label.Size = UDim2.fromScale(0.92, 0.86)
			label.Position = UDim2.fromScale(0.04, 0.07)
			label.BackgroundTransparency = 1
			label.Text = text
			label.TextScaled = true
			label.Font = font or Enum.Font.GothamBlack
			label.TextColor3 = color
			label.Parent = gui
		end
		-- กล่องชน (ไม่ใส่ขนาด = เต็ม Size)
		function k.solid(sx, sy, sz, x, z)
			sx, sy, sz = sx or size.X, sy or size.Y, sz or size.Z
			local p = hidden(model, "Solid", v(sx, sy, sz), CFrame.new(x or 0, base + sy / 2, z or 0))
			p.CanCollide = true
			p.CastShadow = false
		end
		function k.legs(w, d, h, t, color, mat)
			for _, x in { -w / 2, w / 2 } do
				for _, z in { -d / 2, d / 2 } do
					k.b(x, h / 2, z, t, h, t, color, mat or WOOD)
				end
			end
		end
		-- กรอบสี่เหลี่ยมตั้ง (แกน XY) กลางที่ (x, y, z)
		function k.frame(x, y, z, w, h, t, depth, color, mat)
			k.b(x, y + h / 2 - t / 2, z, w, t, depth, color, mat)
			k.b(x, y - h / 2 + t / 2, z, w, t, depth, color, mat)
			k.b(x - w / 2 + t / 2, y, z, t, h - t * 2, depth, color, mat)
			k.b(x + w / 2 - t / 2, y, z, t, h - t * 2, depth, color, mat)
		end
		function k.pot(x, z, d, h, color)
			k.c(x, h / 2, z, d, h, color or TERRA, SMOOTH)
			k.c(x, h - 0.12, z, d + 0.3, 0.3, (color or TERRA):Lerp(Color3.new(1, 1, 1), 0.12), SMOOTH)
			k.c(x, h + 0.03, z, d - 0.2, 0.1, DIRT, SMOOTH)
		end
		-- ช่องแขวนเสื้อใต้ราวสูง barY: side = ตั้งฉากราว / ไม่ใส่ = หันหน้าออก
		function k.hang(index, x, barY, z, yaw, fit)
			slot(model, index, CFrame.new(x, base + barY - 1.66, z) * CFrame.Angles(0, yaw or 0, 0), 1.66, fit)
		end
		function k.show(index, x, y, fit)
			slot(model, index, CFrame.new(x, base + y, 0), nil, fit)
		end
		function k.browse(x, z)
			hidden(model, "BrowsePoint", Vector3.one, CFrame.new(x or 0, if onWall then 0 else base + 0.5, z or -(size.Z / 2 + 2.1)))
		end
		return k
	end

	local SIDE = math.pi / 2

	-----------------------------------------------------------------
	-- ราวแขวน
	-----------------------------------------------------------------
	local function simpleRack(k, color, mat, slots, gap)
		local x = k.W / 2 - 0.3
		for _, sx in { -x, x } do
			k.b(sx, 0.2, 0, 0.35, 0.3, k.D, color, mat)
			k.b(sx, 3.3, 0, 0.25, 6.4, 0.25, color, mat)
		end
		k.cx(0, 6.45, 0, 0.24, x * 2, color, mat)
		k.cx(0, 1.1, 0, 0.16, x * 2, color, mat)
		for i = 1, slots do
			k.hang(i, (i - (slots + 1) / 2) * gap, 6.45, 0, SIDE)
		end
		k.solid(k.W, 6.6, 1.4)
		k.browse()
	end
	function items.ShortRack(k)
		simpleRack(k, STEEL, METAL, 2, 1.5)
	end
	function items.LongRack(k)
		simpleRack(k, IRON, METAL, 6, 1.5)
		k.b(0, 3.3, 0, 0.2, 6.2, 0.2, IRON, METAL)
	end
	function items.WoodRack(k)
		simpleRack(k, OAK, WOOD, 4, 1.45)
		k.b(0, 1.2, 0, 5.8, 0.2, 2.2, PINE, PLANKS)
		k.b(-1.4, 1.5, 0, 1.6, 0.4, 1.3, BLUE, FABRIC)
		k.b(1.2, 1.5, 0, 1.6, 0.4, 1.3, CREAM, FABRIC)
	end
	function items.DoubleRack(k)
		for i, z in { -1.45, 1.45 } do
			k.cx(0, 6.45, z, 0.22, 6.3, STEEL, METAL)
			for n = 1, 4 do
				k.hang((i - 1) * 4 + n, (n - 2.5) * 1.5, 6.45, z, SIDE)
			end
		end
		for _, x in { -3.1, 3.1 } do
			k.b(x, 0.2, 0, 0.3, 0.3, 5.4, IRON, METAL)
			k.b(x, 3.3, 0, 0.3, 6.2, 0.3, STEEL, METAL)
			k.b(x, 6.45, 0, 0.22, 0.22, 3.1, STEEL, METAL)
		end
		k.solid(6.6, 6.6, 4.4)
		k.browse()
	end
	function items.RoundRack(k)
		k.c(0, 0.15, 0, 3.4, 0.3, IRON, METAL)
		k.c(0, 3.2, 0, 0.35, 6, STEEL, METAL)
		-- วงราว = 8 เหลี่ยม
		for i = 0, 7 do
			local a = i * math.pi / 4
			local r = 2.2
			k.b(math.cos(a) * r, 6.2, math.sin(a) * r, 0.2, 0.2, 1.9, STEEL, METAL, CFrame.Angles(0, -a, 0))
			k.hang(i + 1, math.cos(a) * r, 6.2, math.sin(a) * r, -a + math.pi)
			if i % 2 == 0 then
				k.rod(v(0, 6.2, 0), v(math.cos(a) * r, 6.2, math.sin(a) * r), 0.14, STEEL, METAL)
			end
		end
		k.solid(5, 6.4, 5)
		k.browse()
	end
	function items.PipeRack(k)
		for _, x in { -3.8, 3.8 } do
			k.c(x, 0.1, 0, 1.2, 0.2, IRON, METAL)
			k.c(x, 3.5, 0, 0.36, 6.8, IRON, METAL)
			k.s(x, 6.75, 0, 0.6, IRON, METAL)
		end
		k.cx(0, 6.75, 0, 0.36, 7.6, IRON, METAL)
		k.b(0, 1, 0, 7.9, 0.35, 2.4, WALNUT, PLANKS)
		k.b(-2, 1.45, 0, 1.8, 0.55, 1.4, CREAM, FABRIC)
		k.b(1.8, 1.4, 0, 1.8, 0.45, 1.4, TEAL, FABRIC)
		for i = 1, 5 do
			k.hang(i, (i - 3) * 1.45, 6.75, 0, SIDE)
		end
		k.solid(8.2, 7, 1.8)
		k.browse()
	end
	function items.GoldRack(k)
		for _, x in { -3, 3 } do
			k.b(x, 0.25, 0, 1.1, 0.5, 2.4, WHITE, MARBLE)
			k.c(x, 3.7, 0, 0.26, 6.5, GOLD, METAL).Reflectance = 0.15
			k.s(x, 7.05, 0, 0.55, GOLD, METAL).Reflectance = 0.15
		end
		k.cx(0, 6.7, 0, 0.26, 6, GOLD, METAL).Reflectance = 0.15
		for i = 1, 4 do
			k.hang(i, (i - 2.5) * 1.4, 6.7, 0, SIDE)
		end
		k.solid(6.6, 7, 1.8)
		k.browse()
	end
	function items.BoutiqueIsland(k)
		k.b(0, 0.5, 0, 9.6, 1, 4.2, WHITE, MARBLE)
		k.b(0, 1.05, 0, 9.8, 0.1, 4.4, GOLD, METAL)
		for _, x in { -4.4, 0, 4.4 } do
			k.b(x, 4.4, 0, 0.25, 6.6, 0.25, GOLD, METAL).Reflectance = 0.15
		end
		k.b(0, 7.9, 0, 9.4, 0.4, 1.6, WHITE, MARBLE)
		local strip = k.b(0, 7.65, 0, 8.6, 0.1, 0.5, C.Light, NEON)
		k.light(strip, C.Light, 14, 1.4)
		k.cx(0, 7.1, 0, 0.22, 8.8, GOLD, METAL)
		for i, x in { -3.6, -2.2, -0.9, 0.9, 2.2, 3.6 } do
			k.hang(i, x, 7.1, 0, SIDE)
		end
		k.solid()
		k.browse()
	end

	-----------------------------------------------------------------
	-- ตู้โชว์
	-----------------------------------------------------------------
	function items.TeeStand(k)
		k.c(0, 0.12, 0, 1.9, 0.24, IRON, METAL)
		k.c(0, 3, 0, 0.2, 5.6, STEEL, METAL)
		k.cx(0, 5.8, 0, 0.2, 2, STEEL, METAL)
		k.rod(v(0, 5.8, 0), v(0, 5.8, -0.5), 0.14, STEEL, METAL)
		k.hang(1, 0, 5.8, -0.5)
		k.solid(1.6, 5.8, 1.6)
		k.browse()
	end
	function items.Pedestal(k)
		k.c(0, 0.4, 0, 3.8, 0.8, WALNUT, WOOD)
		k.c(0, 1.05, 0, 3, 0.5, CREAM, SMOOTH)
		k.light(k.c(0, 0.82, 0, 3.3, 0.06, C.Light, NEON), C.Light, 8, 0.8)
		k.c(0, 3.9, 0.3, 0.2, 5.3, GOLD, METAL)
		k.rod(v(0, 6.5, 0.3), v(0, 6.5, -0.2), 0.16, GOLD, METAL)
		k.hang(1, 0, 6.5, -0.1)
		k.solid(3.6, 6, 3.6)
		k.browse()
	end
	-- ตู้กระจก: แท่นล่าง + กระจก + ฝาบน + ไฟ (ใช้ร่วมกันหลายแบบ)
	local function case(k, look)
		local w, h, d = k.W, k.H, k.D
		local foot = look.Foot or 1.2
		k.b(0, foot / 2, 0, w, foot, d, look.Base, look.BaseMat or WOOD)
		k.b(0, h - 0.3, 0, w, 0.6, d, look.Base, look.BaseMat or WOOD)
		k.glass(k.b(0, (foot + h - 0.6) / 2, 0, w - 0.2, h - 0.6 - foot, d - 0.2, C.Glass, GLASS), look.Glass or 0.78)
		if look.Back then
			k.b(0, (foot + h - 0.6) / 2, d / 2 - 0.2, w - 0.3, h - 0.6 - foot, 0.1, look.Back, FABRIC)
		end
		for _, x in { -w / 2 + 0.12, w / 2 - 0.12 } do
			for _, z in { -d / 2 + 0.12, d / 2 - 0.12 } do
				local post = k.b(x, (foot + h - 0.6) / 2, z, 0.22, h - 0.6 - foot, 0.22, look.Post, look.PostMat or METAL)
				if look.PostMat ~= NEON then
					post.Reflectance = look.Shine or 0
				end
			end
		end
		local strip = k.b(0, h - 0.66, -d / 4, w - 0.6, 0.1, 0.3, look.Light or C.Light, NEON)
		k.light(strip, look.Light or C.Light, 10, 1.3)
		k.cx(0, h - 1.3, 0, 0.12, w - 0.3, look.Post, METAL)
		local n = look.Slots or 1
		local cell = (w - 0.2) / n
		for i = 1, n do
			k.hang(i, (i - (n + 1) / 2) * cell, h - 1.3, 0, 0, Vector2.new(cell - 0.35, h - foot - 2.4))
			if i > 1 then
				k.glass(k.b((i - 1 - n / 2) * cell, (foot + h - 0.6) / 2, 0, 0.1, h - 0.6 - foot, d - 0.3, C.Glass, GLASS), 0.6)
			end
		end
		k.solid()
		k.browse()
	end
	function items.TowerCase(k)
		case(k, { Base = BLACK, BaseMat = SMOOTH, Post = IRON, Foot = 1.4 })
	end
	function items.WideCase(k)
		case(k, { Base = WALNUT, Post = GOLD, Slots = 2 })
	end
	function items.TripleCase(k)
		case(k, { Base = WHITE, BaseMat = MARBLE, Post = GOLD, Slots = 3, Shine = 0.1 })
	end
	function items.NeonCase(k)
		case(k, { Base = BLACK, BaseMat = SMOOTH, Post = PINK, PostMat = NEON, Light = rgb(120, 210, 255), Back = rgb(40, 30, 60) })
		k.b(0, 1.25, -k.D / 2 + 0.02, k.W - 0.2, 0.12, 0.12, rgb(90, 210, 255), NEON)
	end
	function items.GoldCase(k)
		case(k, { Base = GOLD, BaseMat = METAL, Post = GOLD, Back = rgb(120, 26, 40), Shine = 0.2, Foot = 1.3 })
		k.s(0, k.H - 0.02, 0, 0.5, GOLD, METAL).Reflectance = 0.2
		k.b(0, 0.65, -k.D / 2 - 0.02, 1.6, 0.5, 0.06, rgb(120, 26, 40), SMOOTH)
	end
	function items.VaultCase(k)
		case(k, { Base = rgb(84, 90, 100), BaseMat = kit.material("DiamondPlate"), Post = STEEL, Back = BLACK, Foot = 1.5, Glass = 0.7 })
		for _, x in { -1, 1 } do
			for _, y in { 1.7, k.H - 0.9 } do
				k.cz(x * (k.W / 2 - 0.15), y, -k.D / 2, 0.45, 0.3, SILVER, METAL)
			end
		end
		k.cz(0, 0.75, -k.D / 2 - 0.1, 1, 0.2, SILVER, METAL)
		k.cz(0, 0.75, -k.D / 2 - 0.22, 0.4, 0.1, RED, NEON)
	end

	-----------------------------------------------------------------
	-- ติดผนัง (โชว์เสื้อ)
	-----------------------------------------------------------------
	function items.WallHook(k)
		local back = k.D / 2
		k.b(0, 1.5, back - 0.08, 2.4, 0.4, 0.16, OAK, WOOD)
		k.rod(v(0, 1.5, back), v(0, 1.5, -0.05), 0.12, IRON, METAL)
		k.show(1, 0, -0.15, Vector2.new(2.5, 2.9))
		k.browse(0, -4.2)
	end
	function items.WallRail(k)
		local back = k.D / 2
		k.cx(0, 1.65, -0.1, 0.18, 7.8, IRON, METAL)
		for _, x in { -3.7, 0, 3.7 } do
			k.rod(v(x, 1.65, back), v(x, 1.65, -0.1), 0.16, IRON, METAL)
			k.b(x, 1.65, back - 0.05, 0.5, 0.5, 0.1, IRON, METAL)
		end
		for i = 1, 3 do
			k.show(i, (i - 2) * 2.6, -0.15, Vector2.new(2.4, 3))
		end
		k.browse(0, -4.2)
	end
	local function shirtFrame(k, color, mat, backing, t, shine, slots)
		local back = k.D / 2
		k.b(0, 0, back - 0.05, k.W - 0.2, k.H - 0.2, 0.1, backing, FABRIC)
		for _, piece in { { 0, k.H / 2 - t / 2, k.W, t }, { 0, -k.H / 2 + t / 2, k.W, t }, { -k.W / 2 + t / 2, 0, t, k.H - t * 2 }, { k.W / 2 - t / 2, 0, t, k.H - t * 2 } } do
			k.b(piece[1], piece[2], 0, piece[3], piece[4], k.D, color, mat).Reflectance = shine or 0
		end
		local n = slots or 1
		local cell = (k.W - t * 2) / n
		for i = 1, n do
			k.show(i, (i - (n + 1) / 2) * cell, -0.05, Vector2.new(cell - 0.25, k.H - t * 2 - 0.25))
		end
		k.browse(0, -4.2)
	end
	function items.WoodFrame(k)
		shirtFrame(k, OAK, WOOD, CREAM, 0.25)
	end
	function items.SilverFrame(k)
		shirtFrame(k, SILVER, METAL, rgb(38, 42, 58), 0.3, 0.15)
	end
	function items.DoubleFrame(k)
		shirtFrame(k, WALNUT, WOOD, rgb(60, 74, 66), 0.28, 0, 2)
		k.b(0, 0, 0, 0.2, k.H - 0.5, k.D, WALNUT, WOOD)
	end
	function items.LightFrame(k)
		local back = k.D / 2
		k.b(0, -0.3, back - 0.06, k.W - 0.1, 4, 0.12, rgb(52, 36, 34), FABRIC)
		k.frame(0, -0.3, back - 0.2, k.W, 4.2, 0.26, 0.4, WALNUT, WOOD)
		k.rod(v(0, 2, back), v(0, 2.2, -0.3), 0.12, GOLD, METAL)
		k.cx(0, 2.2, -0.3, 0.34, 2, GOLD, METAL)
		k.light(k.cx(0, 2.04, -0.3, 0.16, 1.8, C.Light, NEON), C.Light, 9, 1.4)
		k.show(1, 0, -0.35, Vector2.new(k.W - 0.8, 3.4))
		k.browse(0, -4.2)
	end
	function items.NeonFrame(k)
		local back = k.D / 2
		k.b(0, 0, back - 0.06, k.W, k.H, 0.12, rgb(28, 24, 44), SMOOTH)
		k.frame(0, 0, back - 0.2, k.W - 0.3, k.H - 0.3, 0.14, 0.14, rgb(90, 220, 255), NEON)
		k.frame(0, 0, back - 0.2, k.W - 0.75, k.H - 0.75, 0.1, 0.1, rgb(255, 90, 180), NEON)
		k.light(k.b(0, k.H / 2 - 0.2, back - 0.25, 1, 0.05, 0.05, rgb(90, 220, 255), NEON), rgb(160, 170, 255), 9, 1)
		k.show(1, 0, 0, Vector2.new(k.W - 1.1, k.H - 1.1))
		k.browse(0, -4.2)
	end
	function items.GoldFrame(k)
		shirtFrame(k, GOLD, METAL, rgb(112, 24, 38), 0.45, 0.2)
		for _, x in { -1, 1 } do
			for _, y in { -1, 1 } do
				k.s(x * (k.W / 2 - 0.25), y * (k.H / 2 - 0.25), -0.15, 0.75, GOLD, METAL).Reflectance = 0.2
			end
		end
		k.b(0, -k.H / 2 + 0.2, -k.D / 2 - 0.02, 1.4, 0.35, 0.06, WHITE, MARBLE)
	end

	-----------------------------------------------------------------
	-- เคาน์เตอร์: ตัวโต๊ะอยู่ z = 1.5 ด้านหน้า (-Z) เป็นที่ต่อคิว
	-----------------------------------------------------------------
	local ZC = 1.5
	local QUEUE = { { 0, -3.6 }, { 0, -6.8 }, { 3.2, -6.8 }, { -3.2, -6.8 }, { 3.4, -3.6 } } -- คนที่ 1..5 (เทียบกลางโต๊ะ)
	local function counterBase(k, width, queue, topY)
		k.solid(width, topY, 3.4, 0, ZC)
		local bottom = -k.H / 2
		hidden(k.Model, "Register", v(1.6, 1, 1.2), CFrame.new(width / 2 - 2, bottom + topY + 0.5, ZC))
		for i = 1, queue do
			hidden(k.Model, "CheckoutSpot" .. i, Vector3.one, CFrame.new(QUEUE[i][1], bottom + 0.5, ZC + QUEUE[i][2]))
		end
		hidden(k.Model, "CashierSpot", Vector3.one, CFrame.new(0, bottom + 0.5, ZC + 3.6))
	end
	local function register(k, x, y, color, accent)
		k.b(x, y + 0.3, ZC, 1.5, 0.6, 1.2, color, SMOOTH)
		k.b(x, y + 0.85, ZC - 0.1, 1.3, 0.7, 0.25, color, SMOOTH, CFrame.Angles(rad(-18), 0, 0))
		k.b(x, y + 0.9, ZC + 0.06, 1.05, 0.45, 0.06, accent, NEON, CFrame.Angles(rad(-18), 0, 0))
		k.b(x, y + 0.62, ZC + 0.4, 1, 0.08, 0.5, rgb(210, 212, 216), SMOOTH)
	end
	function items.WoodCounter(k)
		k.b(0, 1.55, ZC, 7.6, 3.1, 2.8, OAK, PLANKS)
		k.b(0, 3.2, ZC, 8, 0.25, 3.2, WALNUT, WOOD)
		k.b(0, 0.2, ZC, 7.8, 0.4, 3, WALNUT, WOOD)
		register(k, 2, 3.33, rgb(70, 74, 82), rgb(120, 230, 160))
		k.b(-2.4, 3.5, ZC, 1.4, 0.35, 1, CREAM, FABRIC)
		counterBase(k, 8, 2, 3.4)
	end
	function items.GlassCounter(k)
		k.b(0, 0.4, ZC, 8.8, 0.8, 3, BLACK, SMOOTH)
		k.glass(k.b(0, 1.95, ZC, 8.7, 2.3, 2.9, C.Glass, GLASS), 0.7)
		k.b(0, 1.9, ZC, 8.5, 0.1, 2.6, WHITE, SMOOTH)
		for i, color in { RED, CREAM, BLUE, YELLOW } do
			k.b(-4.6 + i * 1.9, 1, ZC - 0.5, 1.2, 0.35, 1, color, FABRIC)
		end
		k.light(k.b(0, 3, ZC - 1.2, 8.4, 0.08, 0.2, C.Light, NEON), C.Light, 8, 1)
		k.b(0, 3.2, ZC, 9, 0.25, 3.2, BLACK, SMOOTH)
		register(k, 2.5, 3.33, WHITE, rgb(120, 200, 255))
		counterBase(k, 9, 3, 3.4)
	end
	function items.RetroCounter(k)
		k.b(0, 1.6, ZC, 9.6, 3.2, 2.8, RED, SMOOTH)
		for _, y in { 0.5, 1.6, 2.7 } do
			k.b(0, y, ZC - 1.42, 9.6, 0.2, 0.1, SILVER, METAL).Reflectance = 0.25
		end
		k.b(0, 3.3, ZC, 10, 0.3, 3.3, WHITE, SMOOTH)
		k.b(0, 3.3, ZC - 1.66, 10, 0.32, 0.06, SILVER, METAL).Reflectance = 0.25
		register(k, 3, 3.45, TEAL, rgb(255, 220, 120))
		k.c(-3.4, 3.9, ZC, 0.9, 0.9, rgb(255, 236, 200), GLASS)
		k.light(k.b(0, 0.12, ZC - 1.5, 9.2, 0.1, 0.1, PINK, NEON), PINK, 8, 0.9)
		counterBase(k, 10, 3, 3.5)
	end
	function items.MarbleCounter(k)
		k.b(0, 1.6, ZC, 9.6, 3.2, 2.8, WHITE, MARBLE)
		k.b(0, 3.35, ZC, 10, 0.35, 3.3, BLACK, MARBLE)
		k.b(0, 0.15, ZC, 9.8, 0.3, 3, GOLD, METAL)
		for _, x in { -3.2, 0, 3.2 } do
			k.frame(x, 1.75, ZC - 1.43, 2.6, 2, 0.12, 0.08, GOLD, METAL)
		end
		register(k, 3, 3.53, BLACK, rgb(255, 214, 130))
		k.c(-3.6, 4, ZC, 0.7, 0.9, WHITE, MARBLE)
		k.s(-3.6, 4.75, ZC, 1, LEAF, GRASS)
		counterBase(k, 10, 4, 3.5)
	end
	function items.GoldCounter(k)
		k.b(0, 1.6, ZC, 9.6, 3.2, 2.8, GOLD, METAL).Reflectance = 0.2
		k.b(0, 1.7, ZC - 1.42, 8.8, 2.2, 0.1, rgb(112, 24, 38), FABRIC)
		k.b(0, 3.35, ZC, 10, 0.4, 3.4, WHITE, MARBLE)
		k.light(k.b(0, 0.1, ZC - 1.5, 9.4, 0.12, 0.12, rgb(255, 220, 140), NEON), rgb(255, 214, 140), 10, 1.2)
		k.cz(0, 1.75, ZC - 1.5, 1.5, 0.12, GOLD, METAL).Reflectance = 0.25
		register(k, 3, 3.55, GOLD, rgb(255, 250, 220))
		for _, x in { -4.7, 4.7 } do
			k.c(x, 2, ZC - 1.3, 0.5, 4, WHITE, MARBLE)
			k.s(x, 4.3, ZC - 1.3, 0.8, GOLD, METAL).Reflectance = 0.25
		end
		counterBase(k, 10, 5, 3.6)
	end

	-----------------------------------------------------------------
	-- ต้นไม้
	-----------------------------------------------------------------
	function items.Cactus(k)
		k.pot(0, 0, 1.1, 0.8)
		k.c(0, 1.6, 0, 0.55, 1.6, LEAF2, GRASS)
		k.s(0, 2.35, 0, 0.55, LEAF2, GRASS)
		k.cx(0.4, 1.5, 0, 0.3, 0.6, LEAF2, GRASS)
		k.c(0.62, 1.75, 0, 0.3, 0.6, LEAF2, GRASS)
		k.s(0, 2.6, 0, 0.22, PINK)
		k.solid(1.2, 2.4, 1.2)
	end
	function items.FlowerPot(k)
		k.pot(0, 0, 1.5, 1.1)
		k.s(0, 1.6, 0, 1.6, LEAF, GRASS)
		for i, color in { RED, YELLOW, PINK, WHITE, PURPLE } do
			local a = i * 1.257
			k.s(math.cos(a) * 0.6, 2 + (i % 2) * 0.3, math.sin(a) * 0.6, 0.5, color)
		end
		k.solid(1.8, 2.4, 1.8)
	end
	function items.SnakePlant(k)
		k.pot(0, 0, 1.4, 1.2, WHITE)
		for i = 0, 5 do
			local a = i * 1.05
			local h = 2.2 + (i % 3) * 0.35
			k.b(math.cos(a) * 0.32, 1.1 + h / 2, math.sin(a) * 0.32, 0.45, h, 0.1, if i % 2 == 0 then LEAF2 else rgb(120, 160, 80), GRASS, CFrame.Angles(math.sin(a) * 0.12, -a, -math.cos(a) * 0.12))
		end
		k.solid(1.5, 3.6, 1.5)
	end
	function items.HangingIvy(k)
		local back = k.D / 2
		k.b(0, 0.9, back - 0.45, 2.4, 0.8, 0.9, WHITE, SMOOTH)
		k.b(0, 1.35, back - 0.45, 2.6, 0.5, 1, LEAF, GRASS)
		for i, x in { -1.1, -0.5, 0.1, 0.7, 1.2 } do
			local h = 1.2 + (i * 7 % 5) * 0.3
			k.b(x, 1.2 - h / 2, -0.35, 0.4, h, 0.2, if i % 2 == 0 then LEAF else LEAF2, GRASS)
		end
	end
	function items.FlowerVase(k)
		k.b(0, 1.3, 0, 1.5, 2.6, 1.5, WALNUT, WOOD)
		k.b(0, 2.65, 0, 1.8, 0.15, 1.8, OAK, WOOD)
		k.c(0, 3.3, 0, 0.8, 1.2, rgb(90, 130, 170), GLASS)
		k.s(0, 4.2, 0, 1.2, LEAF, GRASS)
		for i, color in { RED, PINK, WHITE, YELLOW } do
			local a = i * 1.57
			k.s(math.cos(a) * 0.45, 4.6 + (i % 2) * 0.3, math.sin(a) * 0.45, 0.55, color)
		end
		k.solid(1.6, 4.6, 1.6)
	end
	function items.Monstera(k)
		k.pot(0, 0, 1.8, 1.4, rgb(90, 92, 98))
		for i = 0, 7 do
			local a = i * 0.8
			local r, y = 0.9 + (i % 2) * 0.35, 2.6 + (i % 4) * 0.6
			k.rod(v(0, 1.4, 0), v(math.cos(a) * r, y, math.sin(a) * r), 0.1, LEAF2, GRASS)
			k.c(math.cos(a) * r, y, math.sin(a) * r, 1.5, 0.1, if i % 2 == 0 then LEAF else LEAF2, GRASS, CFrame.Angles(math.sin(a) * 0.6, 0, -math.cos(a) * 0.6))
		end
		k.solid(2.2, 4, 2.2)
	end
	function items.PlanterBox(k)
		k.b(0, 0.7, 0, 6.4, 1.4, 2, PINE, PLANKS)
		k.b(0, 1.42, 0, 6, 0.1, 1.6, DIRT)
		for i = 0, 5 do
			k.s(-2.5 + i, 1.8, 0, 1.2, if i % 2 == 0 then LEAF else LEAF2, GRASS)
			k.s(-2.5 + i, 2.35, -0.3, 0.55, BRIGHT[i + 1])
		end
		k.solid(6.4, 2.4, 2)
	end
	function items.PalmPot(k)
		k.pot(0, 0, 2.2, 1.8, rgb(170, 128, 80))
		k.c(0, 4.1, 0, 0.45, 4.8, rgb(134, 100, 66), WOOD, CFrame.Angles(0, 0, rad(3)))
		for i = 0, 7 do
			local a = i * math.pi / 4
			k.b(math.cos(a) * 1.25, 6.9 + (i % 2) * 0.5, math.sin(a) * 1.25, 2.6, 0.1, 0.7, if i % 2 == 0 then LEAF else LEAF2, GRASS, CFrame.Angles(0, -a, 0) * CFrame.Angles(0, 0, rad(-22)))
		end
		k.s(0, 6.8, 0, 0.8, LEAF2, GRASS)
		k.solid(2.4, 6, 2.4)
	end
	function items.Bonsai(k)
		k.b(0, 1.5, 0, 3.2, 0.25, 2.4, WALNUT, WOOD)
		k.legs(2.8, 2, 1.4, 0.25, WALNUT)
		k.b(0, 1.95, 0, 2, 0.6, 1.4, rgb(60, 96, 110), SMOOTH)
		k.rod(v(0, 2.2, 0), v(0.5, 3.3, 0), 0.35, DIRT, WOOD)
		k.rod(v(0.5, 3.2, 0), v(-0.4, 4.2, 0), 0.26, DIRT, WOOD)
		for _, s in { { -0.6, 4.6, 0, 1.6 }, { 0.9, 4, 0.1, 1.3 }, { -0.2, 5, 0, 1.1 }, { -1.1, 3.8, -0.1, 0.9 } } do
			k.s(s[1], s[2], s[3], s[4], LEAF2, GRASS)
		end
		k.solid(3.2, 4.6, 2.4)
	end
	function items.WallGarden(k)
		local back = k.D / 2
		k.b(0, 0, back - 0.1, 7, 5.6, 0.2, WALNUT, PLANKS)
		for ix = 0, 5 do
			for iy = 0, 4 do
				local n = (ix * 5 + iy * 3) % 7
				k.s(-2.9 + ix * 1.16, -2.2 + iy * 1.1, back - 0.35, 1.15 + (n % 3) * 0.12, if n % 2 == 0 then LEAF else LEAF2, GRASS)
			end
		end
		for i, p in { { -2, 1 }, { 1.2, 1.8 }, { 2.4, -0.8 }, { -1, -1.4 }, { 0.4, 0 } } do
			k.s(p[1], p[2], -0.35, 0.4, BRIGHT[i])
		end
	end

	-----------------------------------------------------------------
	-- แสงไฟ
	-----------------------------------------------------------------
	local WARM = rgb(255, 206, 140)
	function items.Lantern(k)
		k.c(0, 0.15, 0, 1.2, 0.3, IRON, METAL)
		k.glass(k.c(0, 0.95, 0, 0.9, 1.3, C.Glass, GLASS), 0.6)
		k.light(k.s(0, 0.9, 0, 0.45, rgb(255, 170, 80), NEON), rgb(255, 170, 80), 11, 1.2)
		k.c(0, 1.7, 0, 1.1, 0.25, IRON, METAL)
		k.frame(0, 1.9, 0, 0.8, 0.6, 0.08, 0.08, IRON, METAL)
		k.solid(1, 1.8, 1)
	end
	function items.PaperLamp(k)
		k.c(0, 0.12, 0, 1.4, 0.24, WALNUT, WOOD)
		local shade = k.c(0, 2.5, 0, 2, 4, rgb(255, 238, 206), NEON)
		shade.Transparency = 0.15
		for _, y in { 0.9, 1.9, 2.9, 3.9 } do
			k.c(0, y, 0, 2.06, 0.08, OAK, WOOD)
		end
		k.light(shade, WARM, 15, 1.1)
		k.solid(1.8, 4.4, 1.8)
	end
	function items.StringLights(k)
		local last = nil
		for i = 0, 8 do
			local x = -4 + i
			local y = 0.6 - math.sin(i / 8 * math.pi) * 0.9
			local p = v(x, y, 0)
			if last then
				k.rod(last, p, 0.06, IRON, SMOOTH)
			end
			last = p
			if i > 0 and i < 8 then
				local bulb = k.s(x, y - 0.25, 0, 0.36, rgb(255, 214, 140), NEON)
				if i == 2 or i == 6 then
					k.light(bulb, WARM, 10, 0.8)
				end
			end
		end
	end
	function items.LavaLamp(k)
		k.c(0, 0.5, 0, 1.3, 1, IRON, METAL)
		local glass = k.c(0, 2.1, 0, 0.95, 2.2, PURPLE, GLASS)
		k.glass(glass, 0.35)
		for _, s in { { 0.05, 1.4, 0.6 }, { -0.1, 2.1, 0.45 }, { 0.1, 2.7, 0.35 } } do
			k.s(s[1], s[2], 0, s[3], rgb(255, 110, 170), NEON)
		end
		k.c(0, 3.4, 0, 0.8, 0.5, IRON, METAL)
		k.light(glass, rgb(210, 110, 255), 10, 1)
		k.solid(1.2, 3.6, 1.2)
	end
	function items.SpotRail(k)
		local back = k.D / 2
		k.b(0, 0.6, back - 0.1, 6.4, 0.2, 0.2, BLACK, METAL)
		for _, x in { -2.3, 0, 2.3 } do
			k.rod(v(x, 0.6, back), v(x, 0.3, -0.1), 0.12, BLACK, METAL)
			local head = k.c(x, -0.1, -0.2, 0.7, 0.9, BLACK, METAL, CFrame.Angles(rad(25), 0, 0))
			local lens = k.c(x, -0.55, 0, 0.5, 0.06, C.Light, NEON, CFrame.Angles(rad(25), 0, 0))
			local spot = Instance.new("SpotLight")
			spot.Face = Enum.NormalId.Left
			spot.Angle, spot.Range, spot.Brightness, spot.Color = 70, 14, 1.1, C.Light
			spot.Parent = lens
			head.CastShadow = false
		end
	end
	-- นีออนเส้น: ต่อจุดเป็นเส้น แล้วมีไฟดวงเดียว
	local function neon(k, points, color, closed)
		local z = k.D / 2 - 0.2
		local first
		for i = 1, #points - (if closed then 0 else 1) do
			local a, b = points[i], points[i % #points + 1]
			local p = k.rod(v(a[1], a[2], z), v(b[1], b[2], z), 0.16, color, NEON)
			p.Size += v(0, 0, 0.12)
			first = first or p
		end
		k.light(first, color, 12, 1.1)
	end
	function items.NeonHeart(k)
		neon(k, { { 0, -1.35 }, { -1.4, 0.15 }, { -1.35, 0.95 }, { -0.75, 1.3 }, { 0, 0.7 }, { 0.75, 1.3 }, { 1.35, 0.95 }, { 1.4, 0.15 } }, rgb(255, 90, 150), true)
	end
	function items.NeonBolt(k)
		neon(k, { { 0.3, 1.85 }, { -0.95, -0.2 }, { -0.05, -0.2 }, { -0.4, -1.85 }, { 0.95, 0.45 }, { 0.1, 0.45 }, { 0.9, 1.85 } }, rgb(255, 220, 70), true)
	end
	function items.NeonTee(k)
		neon(k, { { -0.6, 1.6 }, { -1.85, 0.9 }, { -1.4, 0.1 }, { -0.95, 0.35 }, { -0.95, -1.6 }, { 0.95, -1.6 }, { 0.95, 0.35 }, { 1.4, 0.1 }, { 1.85, 0.9 }, { 0.6, 1.6 }, { 0, 1.2 } }, rgb(100, 210, 255), true)
	end
	function items.ArcLamp(k)
		k.c(-2, 0.2, 0, 1.8, 0.4, WHITE, MARBLE)
		local points = { v(-2, 0.4, 0), v(-2.1, 4.5, 0), v(-1.5, 6.6, 0), v(-0.1, 7.7, 0), v(1.6, 7.2, 0) }
		for i = 1, #points - 1 do
			k.rod(points[i], points[i + 1], 0.16, GOLD, METAL)
		end
		k.s(1.7, 6.8, 0, 1.7, GOLD, METAL).Reflectance = 0.1
		k.light(k.c(1.7, 6.1, 0, 1.2, 0.3, C.Light, NEON), WARM, 18, 1.4)
		k.solid(1.8, 5, 1.8, -2)
	end
	function items.StudioLight(k)
		for i = 0, 2 do
			local a = i * math.pi * 2 / 3
			k.rod(v(math.cos(a) * 1.2, 0, math.sin(a) * 1.2), v(0, 2.4, 0), 0.12, BLACK, METAL)
		end
		k.c(0, 3.6, 0, 0.16, 3.4, IRON, METAL)
		local tilt = CFrame.Angles(rad(12), 0, 0)
		k.b(0, 6, 0, 2.6, 2.2, 0.7, BLACK, SMOOTH, tilt)
		k.light(k.b(0, 5.92, -0.4, 2.3, 1.9, 0.08, WHITE, NEON, tilt), WHITE, 16, 1.3)
		k.solid(1.8, 6.4, 1.8)
	end
	function items.Candelabra(k)
		k.c(0, 0.15, 0, 1.2, 0.3, GOLD, METAL).Reflectance = 0.1
		k.c(0, 2.8, 0, 0.24, 5, GOLD, METAL).Reflectance = 0.1
		k.cx(0, 4.8, 0, 0.16, 2.4, GOLD, METAL)
		for i = -2, 2 do
			local x, y = i * 0.6, if i == 0 then 5.3 else 4.85
			k.c(x, y + 0.45, 0, 0.22, 0.8, WHITE, SMOOTH)
			local flame = k.s(x, y + 1, 0, 0.24, rgb(255, 190, 90), NEON)
			if i == 0 then
				k.light(flame, rgb(255, 180, 90), 15, 1.3)
			end
		end
		k.solid(1.2, 5, 1.2)
	end
	function items.DiscoBall(k)
		k.c(0, 0.2, 0, 2.2, 0.4, BLACK, SMOOTH)
		k.c(0, 2.6, 0, 0.25, 4.6, SILVER, METAL)
		local ball = k.s(0, 6, 0, 2.6, rgb(220, 226, 236), METAL)
		ball.Reflectance = 0.45
		for i = 0, 7 do
			local a = i * 0.785
			k.b(math.cos(a) * 1.22, 6 + (i % 3 - 1) * 0.5, math.sin(a) * 1.22, 0.3, 0.3, 0.12, BRIGHT[i + 1], NEON, CFrame.Angles(0, -a + math.pi / 2, 0))
		end
		for i, color in { PINK, rgb(110, 200, 255) } do
			k.light(k.s((i - 1.5) * 1.6, 0.6, -0.4, 0.4, color, NEON), color, 14, 1.1)
		end
		k.solid(2, 7, 2)
	end

	-----------------------------------------------------------------
	-- เฟอร์นิเจอร์
	-----------------------------------------------------------------
	function items.PlasticChair(k)
		k.legs(1.4, 1.4, 1.5, 0.2, RED, SMOOTH)
		k.b(0, 1.55, 0, 1.8, 0.2, 1.7, RED)
		k.b(0, 2.3, 0.8, 1.8, 1.3, 0.18, RED, SMOOTH, CFrame.Angles(rad(8), 0, 0))
		k.solid(1.7, 1.7, 1.7)
	end
	function items.WoodStool(k)
		k.legs(1, 1, 1.95, 0.2, OAK)
		k.c(0, 2.05, 0, 1.6, 0.25, PINE, WOOD)
		k.solid(1.4, 2, 1.4)
	end
	function items.FoldTable(k)
		k.b(0, 2.7, 0, 5.4, 0.2, 2.6, WHITE)
		for _, x in { -2, 2 } do
			k.rod(v(x - 0.6, 0, -0.9), v(x + 0.6, 2.6, -0.9), 0.14, STEEL)
			k.rod(v(x + 0.6, 0, 0.9), v(x - 0.6, 2.6, 0.9), 0.14, STEEL)
		end
		k.solid(5.2, 2.8, 2.4)
	end
	function items.IroningBoard(k)
		k.b(0.2, 2.9, 0, 4, 0.2, 1.3, rgb(120, 160, 200), FABRIC)
		k.c(-1.8, 2.9, 0, 1.3, 0.2, rgb(120, 160, 200), FABRIC)
		k.rod(v(-1.4, 0, 0), v(1.4, 2.8, 0), 0.14, STEEL)
		k.rod(v(1.4, 0, 0), v(-1.4, 2.8, 0), 0.14, STEEL)
		k.b(1.2, 3.15, 0, 1, 0.3, 0.6, SILVER, METAL)
		k.b(1.2, 3.45, 0, 0.7, 0.3, 0.25, BLUE)
		k.solid(4.4, 3, 1.3)
	end
	function items.Ottoman(k)
		k.c(0, 0.85, 0, 2.3, 1.3, rgb(190, 120, 110), FABRIC)
		k.c(0, 1.55, 0, 2.15, 0.25, rgb(208, 142, 130), FABRIC)
		k.c(0, 0.1, 0, 1.8, 0.2, WALNUT, WOOD)
		k.solid(2, 1.6, 2)
	end
	function items.CoffeeTable(k)
		k.b(0, 1.5, 0, 4.6, 0.25, 2.6, OAK, PLANKS)
		k.legs(4, 2, 1.4, 0.25, WALNUT)
		k.b(-1.1, 1.68, 0.1, 1.2, 0.12, 0.9, RED, SMOOTH, CFrame.Angles(0, 0.3, 0))
		k.b(-1.1, 1.78, 0.1, 1.2, 0.1, 0.9, CREAM, SMOOTH, CFrame.Angles(0, 0.1, 0))
		k.c(1.1, 1.8, -0.2, 0.45, 0.35, WHITE)
		k.solid(4.4, 1.6, 2.4)
	end
	function items.CafeSet(k)
		k.c(0, 2.6, 0, 2.6, 0.2, WHITE, MARBLE)
		k.c(0, 1.3, 0, 0.25, 2.5, IRON, METAL)
		k.c(0, 0.08, 0, 1.5, 0.16, IRON, METAL)
		for _, side in { -1, 1 } do
			k.c(side * 2.2, 1.6, 0, 1.4, 0.18, OAK, WOOD)
			k.c(side * 2.2, 0.8, 0, 0.16, 1.5, IRON, METAL)
			k.c(side * 2.2, 0.06, 0, 1, 0.12, IRON, METAL)
			k.b(side * 2.85, 2.7, 0, 0.14, 1.4, 1.3, OAK, WOOD)
		end
		k.solid(5.6, 2.6, 2.4)
	end
	function items.Bookshelf(k)
		k.b(0, 3.7, 0.65, 4.4, 7.4, 0.15, WALNUT, WOOD)
		for _, x in { -2.1, 2.1 } do
			k.b(x, 3.7, 0, 0.2, 7.4, 1.5, WALNUT, WOOD)
		end
		for i = 0, 4 do
			k.b(0, 0.15 + i * 1.78, 0, 4.2, 0.18, 1.4, WALNUT, WOOD)
			if i < 4 then
				-- หนังสือเป็นตั้ง ตั้งละหลายเล่ม
				for n = 0, 3 do
					local h = 1.1 + ((i * 3 + n) % 3) * 0.14
					k.b(-1.5 + n * 0.98, 0.24 + i * 1.78 + h / 2, 0.1, 0.86, h, 0.95, BRIGHT[(i * 3 + n) % 8 + 1]:Lerp(WALNUT, 0.3), FABRIC)
				end
			end
		end
		k.solid()
	end
	function items.Dresser(k)
		k.b(0, 2.05, 0, 4.4, 3.3, 1.9, OAK, WOOD)
		k.b(0, 3.78, 0, 4.6, 0.2, 2, WALNUT, WOOD)
		k.legs(4, 1.5, 0.4, 0.3, WALNUT)
		for i = 0, 2 do
			for _, x in { -1.08, 1.08 } do
				k.b(x, 0.95 + i * 1.08, -0.97, 2, 0.95, 0.06, PINE, WOOD)
				k.s(x, 0.95 + i * 1.08, -1.05, 0.2, GOLD, METAL)
			end
		end
		k.solid()
	end
	function items.ShoeShelf(k)
		for _, x in { -2.5, 2.5 } do
			k.b(x, 2.5, 0, 0.2, 5, 1.5, IRON, METAL)
		end
		for i = 0, 2 do
			local y = 0.8 + i * 1.6
			k.b(0, y, 0, 4.8, 0.14, 1.5, PINE, WOOD, CFrame.Angles(rad(-12), 0, 0))
			for n = 0, 2 do
				local color = BRIGHT[(i * 3 + n) % 8 + 1]
				for _, dx in { -0.28, 0.28 } do
					k.b(-1.6 + n * 1.6 + dx, y + 0.28, -0.05, 0.4, 0.3, 1, color, SMOOTH, CFrame.Angles(rad(-12), 0, 0))
				end
			end
		end
		k.solid(5.2, 4.8, 1.5)
	end
	function items.Wardrobe(k)
		local teak = rgb(128, 78, 46)
		k.b(0, 4.1, 0.1, 4.6, 7.6, 2.1, teak, WOOD)
		k.b(0, 8.1, 0.05, 4.8, 0.5, 2.3, WALNUT, WOOD)
		k.b(0, 0.2, 0.05, 4.8, 0.4, 2.3, WALNUT, WOOD)
		k.b(-1.12, 4.2, -1, 2.1, 7, 0.1, teak:Lerp(Color3.new(1, 1, 1), 0.1), WOOD)
		local mirror = k.b(1.12, 4.2, -1, 2.1, 7, 0.1, rgb(214, 228, 236), GLASS)
		mirror.Reflectance = 0.5
		for _, x in { -0.15, 0.15 } do
			k.b(x, 4.2, -1.1, 0.1, 0.9, 0.12, GOLD, METAL)
		end
		k.solid()
	end
	local function sofa(k, color, mat, cushions, wood)
		local w, d = k.W, k.D
		local dark = color:Lerp(Color3.new(0, 0, 0), 0.14)
		k.b(0, 0.75, 0, w - 0.4, 0.9, d - 0.3, dark, mat)
		k.b(0, 2.1, d / 2 - 0.45, w - 0.4, 2.5, 0.8, color, mat, CFrame.Angles(rad(6), 0, 0))
		for _, x in { -w / 2 + 0.4, w / 2 - 0.4 } do
			k.b(x, 1.3, 0, 0.75, 1.9, d - 0.2, dark, mat)
			k.cz(x, 2.25, 0, 0.8, d - 0.2, color, mat)
		end
		local inner = w - 1.6
		for i = 1, cushions do
			k.b((i - (cushions + 1) / 2) * inner / cushions, 1.4, -0.25, inner / cushions - 0.08, 0.5, d - 1.1, color:Lerp(Color3.new(1, 1, 1), 0.07), mat)
		end
		k.legs(w - 0.9, d - 0.8, 0.35, 0.3, wood or WALNUT)
		k.solid(w, 2.2, d)
	end
	function items.Armchair(k)
		sofa(k, rgb(214, 162, 62), FABRIC, 1)
	end
	function items.Sofa(k)
		sofa(k, rgb(96, 130, 138), FABRIC, 2)
		k.b(-1.9, 2, -0.1, 1.1, 1.1, 0.4, rgb(232, 180, 90), FABRIC, CFrame.Angles(rad(15), 0, rad(12)))
	end
	function items.LeatherSofa(k)
		sofa(k, rgb(112, 62, 40), LEATHER, 3, GOLD)
		for i = -3, 3 do
			k.s(i * 1.05, 2.4, 0.72, 0.16, GOLD, METAL)
		end
	end
	function items.FittingRoom(k)
		local w, h, d = k.W, k.H, k.D
		for _, x in { -w / 2 + 0.1, w / 2 - 0.1 } do
			k.b(x, h / 2, 0, 0.2, h, d, OAK, PLANKS)
		end
		k.b(0, h / 2, d / 2 - 0.1, w, h, 0.2, OAK, PLANKS)
		k.b(0, h - 0.15, 0, w, 0.3, d, WALNUT, WOOD)
		k.b(0, h - 0.8, -d / 2 + 0.1, w, 1, 0.2, WALNUT, WOOD)
		k.text(k.b(0, h - 0.8, -d / 2 - 0.02, 3.6, 0.7, 0.06, CREAM), "ห้องลอง", WALNUT)
		for i = 0, 2 do
			k.b(-2 + i * 0.5, 3.6, -d / 2 + 0.25, 0.46, 6.8, 0.3 - (i % 2) * 0.12, rgb(150, 40, 52), FABRIC)
		end
		local mirror = k.b(0, 4, d / 2 - 0.25, 2.2, 5, 0.1, rgb(214, 228, 236), GLASS)
		mirror.Reflectance = 0.5
		k.light(k.s(0, h - 0.6, 0.6, 0.4, C.Light, NEON), WARM, 9, 0.9)
		k.solid()
	end

	-----------------------------------------------------------------
	-- รูปและป้าย
	-----------------------------------------------------------------
	local function poster(k, color)
		k.b(0, 0, 0.02, k.W, k.H, 0.1, CREAM)
		k.b(0, 0, -0.04, k.W - 0.16, k.H - 0.16, 0.04, color)
	end
	function items.PosterTee(k)
		poster(k, TEAL)
		k.b(0, 0.1, -0.07, 0.9, 1.3, 0.03, WHITE)
		k.b(0, 0.55, -0.07, 1.6, 0.4, 0.03, WHITE)
		k.text(k.b(0, -1.1, -0.065, 1.9, 0.5, 0.02, TEAL), "SECOND HAND", WHITE)
	end
	function items.PosterSun(k)
		poster(k, rgb(246, 176, 96))
		k.cz(0.3, 0.6, -0.07, 1.1, 0.03, rgb(236, 92, 70))
		k.b(0, -0.5, -0.07, 2.04, 0.7, 0.03, rgb(60, 130, 170))
		k.b(0, -1.05, -0.075, 2.04, 0.6, 0.03, rgb(232, 206, 150))
		k.b(-0.6, 0.1, -0.085, 0.1, 1.3, 0.03, WALNUT)
		k.b(-0.6, 0.8, -0.09, 0.9, 0.22, 0.03, LEAF2)
	end
	function items.PosterMusic(k)
		poster(k, PURPLE)
		k.cz(0, 0.35, -0.07, 1.5, 0.03, BLACK)
		k.cz(0, 0.35, -0.09, 0.5, 0.03, YELLOW)
		k.text(k.b(0, -1.05, -0.065, 1.9, 0.7, 0.02, PURPLE), "LIVE", YELLOW, Enum.Font.Bangers)
	end
	function items.Bunting(k)
		k.b(0, 0.7, 0.05, 8.4, 0.08, 0.06, CREAM, FABRIC)
		for i = 0, 7 do
			k.b(-3.68 + i * 1.05, 0.28, 0, 0.62, 0.62, 0.05, BRIGHT[i + 1], FABRIC, CFrame.Angles(0, 0, math.pi / 4))
		end
	end
	function items.SaleSign(k)
		local board = k.b(0, 0, 0, 3.4, 2.2, 0.16, RED)
		k.frame(0, 0, -0.06, 3.2, 2, 0.1, 0.1, WHITE)
		k.text(board, "SALE", WHITE)
	end
	function items.WallClock(k)
		k.cz(0, 0, 0.02, 2.2, 0.24, BLACK)
		k.cz(0, 0, -0.06, 1.9, 0.14, WHITE)
		for i = 0, 3 do
			local a = i * math.pi / 2
			k.b(math.sin(a) * 0.78, math.cos(a) * 0.78, -0.14, 0.1, 0.22, 0.03, BLACK, SMOOTH, CFrame.Angles(0, 0, -a))
		end
		k.b(0.18, 0.15, -0.15, 0.1, 0.55, 0.03, BLACK, SMOOTH, CFrame.Angles(0, 0, rad(-50)))
		k.b(0, 0.32, -0.15, 0.07, 0.75, 0.03, RED)
	end
	function items.WallShelf(k)
		k.b(0, -0.9, 0, 4.4, 0.2, 1.2, OAK, WOOD)
		for _, x in { -1.6, 1.6 } do
			k.b(x, -1.1, 0.35, 0.16, 0.3, 0.5, IRON, METAL)
		end
		k.c(-1.5, -0.45, 0, 0.6, 0.7, TERRA)
		k.s(-1.5, 0.1, 0, 0.8, LEAF, GRASS)
		for i = 0, 3 do
			k.b(-0.4 + i * 0.28, -0.3, 0.05, 0.24, 1, 0.75, BRIGHT[i + 1]:Lerp(WALNUT, 0.25), FABRIC)
		end
		k.b(1.5, -0.35, 0, 0.8, 0.9, 0.12, GOLD, METAL, CFrame.Angles(rad(8), 0, 0))
	end
	function items.VinylWall(k)
		for ix = 0, 2 do
			for iy = 0, 1 do
				local x, y = -1.8 + ix * 1.8, 0.95 - iy * 1.9
				k.cz(x, y, 0.03, 1.7, 0.1, rgb(24, 24, 28)).Reflectance = 0.08
				k.cz(x, y, -0.03, 0.6, 0.05, BRIGHT[ix + iy * 3 + 1])
			end
		end
	end
	function items.Painting(k)
		k.frame(0, 0, 0, 4.4, 3.2, 0.25, 0.3, WALNUT, WOOD)
		k.b(0, 0, 0.05, 4, 2.8, 0.1, rgb(160, 206, 230))
		k.b(-0.8, -0.35, -0.02, 1.6, 1.6, 0.04, rgb(98, 120, 150), SMOOTH, CFrame.Angles(0, 0, math.pi / 4))
		k.b(0.9, -0.55, -0.03, 1.3, 1.3, 0.04, rgb(78, 100, 130), SMOOTH, CFrame.Angles(0, 0, math.pi / 4))
		k.b(0, -1, -0.06, 4, 0.85, 0.04, LEAF2)
		k.cz(1.2, 0.9, -0.02, 0.6, 0.04, YELLOW)
	end
	function items.SkateWall(k)
		for i, look in { { RED, YELLOW }, { BLACK, TEAL }, { PINK, WHITE } } do
			local x = (i - 2) * 1.5
			k.b(x, 0, 0.05, 1.1, 3.4, 0.14, look[1], WOOD)
			for _, y in { -1.7, 1.7 } do
				k.cz(x, y, 0.05, 1.1, 0.14, look[1], WOOD)
			end
			k.b(x, 0, -0.04, 0.5, 2.4, 0.05, look[2], SMOOTH, CFrame.Angles(0, 0, rad(18)))
			for _, y in { -1.3, 1.3 } do
				k.cx(x, y, -0.12, 0.3, 1.2, WHITE)
			end
		end
	end
	function items.RoundMirror(k)
		k.cz(0, 0, 0.03, 3.6, 0.2, GOLD, METAL).Reflectance = 0.1
		k.cz(0, 0, -0.06, 3.2, 0.1, rgb(214, 228, 236), GLASS).Reflectance = 0.6
	end
	function items.BigPainting(k)
		k.b(0, 0, 0.05, 7.4, 4.6, 0.2, CREAM)
		for i, b in { { -2.2, 0.6, 2.4, 2.8, RED }, { 0.6, -0.8, 3.2, 1.8, BLUE }, { 2.4, 1.1, 1.6, 1.6, YELLOW }, { -1.6, -1.6, 2, 0.9, BLACK }, { 2.7, -1.2, 1.2, 1.6, TEAL } } do
			k.b(b[1], b[2], -0.06 - i * 0.012, b[3], b[4], 0.03, b[5])
		end
		k.cz(0.2, 1, -0.14, 1.4, 0.03, ORANGE)
		k.frame(0, 0, 0, 7.4, 4.6, 0.14, 0.3, BLACK, WOOD)
	end
	function items.ArrowSign(k)
		k.b(-0.7, 0, 0.1, 3.8, 1.4, 0.4, RED, METAL)
		k.b(1.5, 0, 0.1, 1.9, 1.9, 0.4, RED, METAL, CFrame.Angles(0, 0, math.pi / 4))
		k.text(k.b(-0.8, 0, -0.12, 3.2, 1, 0.06, RED, SMOOTH), "SHOP", CREAM)
		local lit
		for i = 0, 4 do
			for _, y in { -0.58, 0.58 } do
				lit = k.s(-2.4 + i * 0.85, y, -0.2, 0.24, rgb(255, 226, 150), NEON)
			end
		end
		for _, p in { { 2.6, 0 }, { 2.1, 0.55 }, { 2.1, -0.55 }, { 1.6, 1.05 }, { 1.6, -1.05 } } do
			k.s(p[1], p[2], -0.2, 0.24, rgb(255, 226, 150), NEON)
		end
		k.light(lit, WARM, 12, 1)
	end
	function items.ShopSign(k)
		local board = k.b(0, -0.1, 0.1, 8.4, 2, 0.3, WALNUT, PLANKS)
		k.frame(0, -0.1, 0, 8.4, 2, 0.16, 0.4, GOLD, METAL)
		k.text(board, "VINTAGE", CREAM, Enum.Font.Antique)
		for _, x in { -2.6, 2.6 } do
			k.rod(v(x, 0.9, 0.2), v(x, 1.15, -0.2), 0.1, GOLD, METAL)
			k.light(k.s(x, 1.05, -0.22, 0.3, C.Light, NEON), WARM, 9, 1)
		end
	end
	function items.GoldPainting(k)
		k.frame(0, 0, 0, 5.4, 6.4, 0.6, 0.5, GOLD, METAL)
		k.frame(0, 0, -0.1, 4.4, 5.4, 0.14, 0.4, rgb(170, 124, 44), METAL)
		k.b(0, 0, 0.12, 4.2, 5.2, 0.1, rgb(70, 50, 40))
		k.b(0, -1.5, 0.04, 2.8, 2.2, 0.06, rgb(120, 30, 44), FABRIC)
		k.b(0, -0.6, 0.02, 0.9, 0.9, 0.06, WHITE, FABRIC)
		k.cz(0, 0.7, 0, 1.5, 0.06, rgb(232, 190, 154))
		k.b(0, 1.45, -0.03, 1.6, 0.5, 0.06, rgb(60, 40, 30))
		for _, x in { -2.5, 2.5 } do
			for _, y in { -3, 3 } do
				k.s(x, y, -0.1, 0.7, GOLD, METAL).Reflectance = 0.2
			end
		end
	end

	-----------------------------------------------------------------
	-- พรม (เดินทับได้ ไม่มีกล่องชน)
	-----------------------------------------------------------------
	local function mat(k, x, z, sx, sz, level, color, material)
		local p = k.b(x, 0.03 + level * 0.015, z, sx, 0.06, sz, color, material or CARPET)
		p.CastShadow = false
		return p
	end
	function items.DoorMat(k)
		mat(k, 0, 0, 4, 2.4, 0, rgb(120, 88, 58))
		local face = mat(k, 0, 0, 3.6, 2, 1, rgb(160, 122, 82))
		k.text(face, "สวัสดี", rgb(70, 48, 34), nil, Enum.NormalId.Top)
	end
	function items.RoundRug(k)
		for i, look in { { 6, TEAL }, { 4.8, CREAM }, { 3.6, TEAL }, { 1.8, ORANGE } } do
			k.c(0, 0.03 + i * 0.015, 0, look[1], 0.06, look[2], CARPET).CastShadow = false
		end
	end
	function items.StripeRug(k)
		for i, color in { RED, CREAM, ORANGE, CREAM, YELLOW, CREAM, TEAL, CREAM } do
			mat(k, -4 + (i - 0.5), 0, 1, 5, 0, color)
		end
	end
	function items.CheckRug(k)
		mat(k, 0, 0, 7, 7, 0, CREAM)
		for ix = 0, 4 do
			for iz = 0, 4 do
				if (ix + iz) % 2 == 0 then
					mat(k, -2.8 + ix * 1.4, -2.8 + iz * 1.4, 1.4, 1.4, 1, rgb(64, 62, 70))
				end
			end
		end
	end
	function items.ShagRug(k)
		local rug = k.b(0, 0.1, 0, 7, 0.2, 5, WHITE, CARPET)
		rug.CastShadow = false
		for i = 0, 6 do
			mat(k, -3 + i, (i % 2) * 1.6 - 0.8, 0.8, 1.6, 10, rgb(232, 228, 220))
		end
	end
	function items.RedCarpet(k)
		mat(k, 0, 0, 4.4, 10, 0, GOLD, FABRIC)
		mat(k, 0, 0, 3.9, 10, 1, rgb(168, 26, 40))
	end
	function items.PersianRug(k)
		mat(k, 0, 0, 9.4, 7, 0, rgb(110, 24, 36))
		mat(k, 0, 0, 8.7, 6.3, 1, GOLD)
		mat(k, 0, 0, 8.3, 5.9, 2, rgb(38, 54, 92))
		mat(k, 0, 0, 6.9, 4.5, 3, rgb(150, 40, 48))
		local spin = CFrame.Angles(0, math.pi / 4, 0)
		for i, look in { { 2.6, GOLD }, { 2.2, rgb(38, 54, 92) }, { 1.2, CREAM } } do
			k.b(0, 0.03 + (3 + i) * 0.015, 0, look[1], 0.06, look[1], look[2], CARPET, spin).CastShadow = false
		end
		for _, x in { -2.6, 2.6 } do
			for _, z in { -1.5, 1.5 } do
				k.b(x, 0.09, z, 0.8, 0.06, 0.8, GOLD, CARPET, spin).CastShadow = false
			end
		end
		for _, x in { -4.85, 4.85 } do
			mat(k, x, 0, 0.3, 6.8, 0, rgb(232, 206, 150), FABRIC)
		end
	end

	-----------------------------------------------------------------
	-- ของโชว์
	-----------------------------------------------------------------
	function items.LaundryBasket(k)
		k.b(0, 0.8, 0, 2.2, 1.6, 1.8, rgb(196, 154, 100), FABRIC)
		k.b(0, 1.62, 0, 2.4, 0.18, 2, rgb(160, 120, 74), WOOD)
		for i, p in { { -0.5, 0.2 }, { 0.5, -0.2 }, { 0, 0.3 }, { 0.1, -0.5 } } do
			k.s(p[1], 1.75, p[2], 1, BRIGHT[i], FABRIC)
		end
		k.solid(2.2, 1.8, 1.8)
	end
	function items.SuitcaseStack(k)
		for i, look in { { 3.6, 1.3, rgb(112, 70, 44) }, { 3.1, 1.2, rgb(60, 86, 92) }, { 2.6, 1.1, rgb(178, 128, 74) } } do
			local y = ({ 0.65, 1.95, 3.15 })[i]
			local spin = CFrame.Angles(0, (i - 2) * 0.12, 0)
			k.b(0, y, 0, look[1], look[2], 1.9, look[3], LEATHER, spin)
			for _, x in { -0.3, 0.3 } do
				k.b(x * look[1], y, 0, 0.25, look[2] + 0.04, 1.96, look[3]:Lerp(Color3.new(0, 0, 0), 0.35), LEATHER, spin)
			end
			k.b(0, y + 0.1, -1, 0.8, 0.16, 0.16, GOLD, METAL, spin)
		end
		k.solid(3.4, 3.7, 1.8)
	end
	function items.Globe(k)
		k.legs(0.9, 0.9, 1.6, 0.18, WALNUT)
		k.c(0, 1.65, 0, 1.7, 0.2, WALNUT, WOOD)
		k.c(0, 1.95, 0, 0.16, 0.5, GOLD, METAL)
		k.s(0, 3, 0, 1.8, rgb(70, 130, 180))
		for _, s in { { -0.45, 3.3, -0.5, 0.75 }, { 0.5, 2.8, -0.5, 0.7 }, { 0.3, 3.5, 0.4, 0.7 }, { -0.4, 2.6, 0.5, 0.75 } } do
			k.s(s[1], s[2], s[3], s[4], LEAF)
		end
		k.cz(0, 3, 0, 2.05, 0.1, GOLD, METAL).Transparency = 0.6
		k.solid(1.6, 3.8, 1.6)
	end
	function items.RetroTV(k)
		k.legs(2.6, 1.6, 1.3, 0.2, WALNUT)
		k.b(0, 2.4, 0, 3.4, 2.4, 2.2, OAK, WOOD)
		k.b(-0.35, 2.45, -1.12, 2.3, 1.9, 0.06, BLACK)
		k.light(k.b(-0.35, 2.45, -1.16, 2.05, 1.6, 0.04, rgb(150, 200, 220), NEON), rgb(150, 200, 220), 7, 0.6)
		for i = 0, 1 do
			k.cz(1.3, 2.9 - i * 0.7, -1.15, 0.4, 0.14, GOLD, METAL)
		end
		k.rod(v(0, 3.6, 0), v(-0.7, 4.6, 0), 0.06, SILVER)
		k.rod(v(0, 3.6, 0), v(0.7, 4.6, 0), 0.06, SILVER)
		k.solid(3.2, 3.6, 2)
	end
	function items.Gumball(k)
		k.c(0, 0.15, 0, 1.5, 0.3, RED, METAL)
		k.c(0, 1.2, 0, 0.35, 2, RED, METAL)
		k.b(0, 2.6, 0, 1.2, 1, 1.2, RED, METAL)
		k.cz(0, 2.65, -0.65, 0.5, 0.12, SILVER, METAL)
		k.glass(k.s(0, 3.85, 0, 1.75, C.Glass, GLASS), 0.65)
		for i = 0, 6 do
			local a = i * 0.9
			k.s(math.cos(a) * 0.42, 3.4 + (i % 3) * 0.22, math.sin(a) * 0.42, 0.42, BRIGHT[i % 8 + 1])
		end
		k.c(0, 4.75, 0, 0.8, 0.3, RED, METAL)
		k.solid(1.4, 4.6, 1.4)
	end
	function items.RecordPlayer(k)
		k.b(0, 1.3, 0, 3.2, 2.6, 2.2, WALNUT, WOOD)
		k.b(0, 2.68, 0, 3.4, 0.16, 2.4, OAK, WOOD)
		k.c(-0.3, 2.82, 0, 1.9, 0.1, BLACK)
		k.c(-0.3, 2.89, 0, 0.6, 0.05, RED)
		k.rod(v(1.2, 2.8, 0.7), v(1.1, 3.7, 0.5), 0.14, GOLD)
		for i = 0, 3 do
			local t = i / 3
			k.cz(1.05 - t * 0.5, 3.9 + t * 0.35, 0.4 - t * 1.1, 0.4 + t * 1.5, 0.4, GOLD, METAL, CFrame.Angles(rad(18), rad(22), 0)).Reflectance = 0.1
		end
		k.solid(3.2, 4.4, 2.2)
	end
	function items.GuitarStand(k)
		for i = 0, 2 do
			local a = i * math.pi * 2 / 3 + 0.5
			k.rod(v(math.cos(a) * 0.9, 0, math.sin(a) * 0.7), v(0, 1, 0.2), 0.1, BLACK)
		end
		local tilt = CFrame.Angles(rad(8), 0, 0)
		k.cz(0, 1.2, -0.1, 1.9, 0.3, RED, SMOOTH, tilt)
		k.cz(0, 2.15, 0.03, 1.5, 0.3, RED, SMOOTH, tilt)
		k.b(0, 1.6, -0.22, 0.9, 1.1, 0.08, WHITE, SMOOTH, tilt)
		k.b(0, 3.4, 0.16, 0.3, 2.4, 0.16, PINE, WOOD, tilt)
		k.b(0, 4.7, 0.35, 0.5, 0.6, 0.14, RED, WOOD, tilt)
		for _, y in { 1.35, 1.8 } do
			k.b(0, y, -0.27, 0.7, 0.14, 0.06, BLACK, SMOOTH, tilt)
		end
		k.solid(1.8, 4.4, 1.2)
	end
	function items.SewingAntique(k)
		k.b(0, 2.6, 0, 4, 0.22, 2, WALNUT, WOOD)
		for _, x in { -1.6, 1.6 } do
			k.frame(x, 1.3, 0, 0.16, 2.4, 0.16, 1.4, IRON, METAL)
			k.rod(v(x, 0.1, -0.7), v(x, 2.4, 0.7), 0.12, IRON)
		end
		k.cx(1.5, 1.3, 0, 1.6, 0.12, IRON, METAL)
		k.b(0, 0.35, 0, 2, 0.12, 1.1, IRON, METAL)
		k.b(0.1, 2.85, 0, 2.4, 0.25, 0.8, BLACK, METAL)
		k.b(1, 3.5, 0, 0.6, 1.2, 0.6, BLACK, METAL)
		k.b(0, 4, 0, 2.4, 0.5, 0.5, BLACK, METAL)
		k.b(-1, 3.5, 0, 0.35, 0.9, 0.4, BLACK, METAL)
		k.cx(1.45, 3.9, 0, 0.9, 0.16, GOLD, METAL)
		k.b(0, 4, -0.27, 1.6, 0.14, 0.04, GOLD, METAL)
		k.solid(3.8, 4.2, 1.8)
	end
	function items.TrophyStand(k)
		k.b(0, 1.3, 0, 2, 2.6, 2, BLACK, MARBLE)
		k.b(0, 1.4, -1.02, 1.2, 0.5, 0.05, GOLD, METAL)
		k.c(0, 2.75, 0, 1.2, 0.3, GOLD, METAL)
		k.c(0, 3.2, 0, 0.3, 0.7, GOLD, METAL)
		k.c(0, 4.3, 0, 1.4, 1.5, GOLD, METAL).Reflectance = 0.2
		k.c(0, 5.1, 0, 1.6, 0.16, GOLD, METAL).Reflectance = 0.2
		for _, x in { -0.95, 0.95 } do
			k.frame(x, 4.4, 0, 0.6, 0.9, 0.14, 0.14, GOLD, METAL)
		end
		k.solid(2, 5, 2)
	end
	function items.GiantTeddy(k)
		local fur, light = rgb(170, 116, 72), rgb(226, 186, 138)
		k.s(0, 1.9, 0.2, 3.4, fur, FABRIC)
		k.s(0, 1.9, -0.55, 2.4, light, FABRIC)
		k.s(0, 4.2, 0, 2.5, fur, FABRIC)
		for _, side in { -1, 1 } do
			k.s(side * 0.95, 5.2, 0.1, 0.95, fur, FABRIC)
			k.s(side * 1.1, 0.75, -1.2, 1.5, fur, FABRIC)
			k.s(side * 1.1, 0.75, -1.65, 0.8, light, FABRIC)
			k.s(side * 1.65, 2.5, -0.5, 1.2, fur, FABRIC)
			k.s(side * 0.45, 4.5, -1.1, 0.26, BLACK)
		end
		k.s(0, 3.95, -1, 1, light, FABRIC)
		k.s(0, 4.15, -1.45, 0.34, BLACK)
		k.b(0, 3.05, -1.1, 1.3, 0.5, 0.3, RED, FABRIC)
		k.solid(3.6, 5, 3.2)
	end
	function items.VendingMachine(k)
		k.b(0, 3.8, 0.1, 4, 7.6, 3, RED, METAL)
		k.light(k.b(-0.45, 4.5, -1.42, 2.7, 4.6, 0.06, rgb(226, 240, 250), NEON), rgb(210, 230, 255), 10, 0.9)
		for iy = 0, 3 do
			for ix = 0, 3 do
				k.c(-1.45 + ix * 0.66, 2.85 + iy * 1.1, -1.52, 0.42, 0.75, BRIGHT[(ix + iy * 3) % 8 + 1], METAL)
			end
		end
		k.b(1.4, 4.2, -1.45, 0.8, 2.4, 0.1, BLACK)
		k.b(1.4, 4.9, -1.52, 0.5, 0.35, 0.05, rgb(110, 230, 150), NEON)
		k.b(-0.3, 1.2, -1.45, 2.6, 0.8, 0.1, BLACK)
		k.text(k.b(0, 7.15, -1.44, 3.6, 0.6, 0.06, RED), "DRINKS", WHITE)
		k.solid()
	end
	function items.ArcadeCabinet(k)
		local body = rgb(54, 44, 96)
		k.b(0, 1.5, 0.2, 3, 3, 3, body)
		k.b(0, 5, 0.75, 3, 4.2, 1.9, body)
		for _, x in { -1.52, 1.52 } do
			k.b(x, 3.6, 0.35, 0.12, 7.2, 2.8, PINK)
		end
		k.b(0, 3.2, -0.8, 3, 0.3, 1.5, BLACK, SMOOTH, CFrame.Angles(rad(-10), 0, 0))
		k.light(k.b(0, 4.75, -0.22, 2.5, 2, 0.08, rgb(70, 220, 230), NEON, CFrame.Angles(rad(12), 0, 0)), rgb(90, 220, 255), 9, 0.9)
		for _, p in { { -0.4, 5.1 }, { 0.5, 4.6 }, { -0.1, 4.3 } } do
			k.b(p[1], p[2], -0.3, 0.3, 0.3, 0.06, YELLOW, NEON)
		end
		k.text(k.b(0, 6.65, -0.3, 2.9, 0.9, 0.2, YELLOW, NEON), "ARCADE", body, Enum.Font.Bangers)
		for _, x in { -0.8, 0.5 } do
			k.c(x, 3.6, -0.9, 0.1, 0.5, SILVER, METAL)
			k.s(x, 3.9, -0.9, 0.32, RED)
			k.c(x + 0.5, 3.42, -0.95, 0.26, 0.12, BLUE, NEON)
		end
		k.b(0, 1.3, -1.35, 1.1, 1.3, 0.08, BLACK, METAL)
		k.solid()
	end
	function items.Aquarium(k)
		k.b(0, 1.2, 0, 6.2, 2.4, 2.4, WALNUT, WOOD)
		k.b(0, 2.6, 0, 6.2, 0.4, 2.3, rgb(226, 202, 150), kit.material("Sand"))
		k.glass(k.b(0, 4, 0, 6.2, 2.6, 2.4, rgb(90, 180, 220), GLASS), 0.6)
		k.b(0, 5.5, 0, 6.4, 0.4, 2.6, BLACK)
		k.light(k.b(0, 5.28, 0, 5.8, 0.06, 1, rgb(190, 235, 255), NEON), rgb(130, 210, 255), 12, 1.1)
		for i, p in { { -2, 3.8 }, { -0.4, 4.5 }, { 0.9, 3.6 }, { 2.1, 4.4 } } do
			local color = ({ ORANGE, YELLOW, PINK, RED })[i]
			k.b(p[1], p[2], (i % 2) * 0.8 - 0.4, 0.6, 0.34, 0.14, color)
			k.b(p[1] + 0.38, p[2], (i % 2) * 0.8 - 0.4, 0.24, 0.24, 0.08, color, SMOOTH, CFrame.Angles(0, 0, math.pi / 4))
		end
		for i, x in { -2.5, -1.2, 1.6, 2.6 } do
			k.b(x, 3.3, 0.5, 0.2, 1.2, 0.2, if i % 2 == 0 then LEAF else rgb(220, 110, 130), GRASS)
		end
		k.solid()
	end
	function items.Jukebox(k)
		k.b(0, 2.5, 0.1, 3.6, 5, 2.4, WALNUT, WOOD)
		k.cz(0, 5, 0.1, 3.6, 2.4, WALNUT, WOOD)
		for i, color in { ORANGE, YELLOW, rgb(255, 110, 150) } do
			local w = 3.5 - (i - 1) * 0.42
			for _, x in { -w / 2 + 0.09, w / 2 - 0.09 } do
				k.b(x, 2.7, -1.14, 0.18, 4.6, 0.12, color, NEON)
			end
			k.cz(0, 5, -1.1 - i * 0.01, w, 0.06, color, NEON)
		end
		k.cz(0, 5, -1.16, 2.2, 0.06, rgb(60, 36, 28))
		k.b(0, 3.4, -1.15, 2.2, 3.2, 0.06, rgb(60, 36, 28))
		k.cz(0, 4.7, -1.22, 1.4, 0.06, BLACK)
		k.cz(0, 4.7, -1.26, 0.4, 0.04, RED)
		k.b(0, 1.4, -1.2, 2.4, 1.8, 0.08, GOLD, METAL)
		k.light(k.b(0, 3, -1.22, 1.8, 0.5, 0.05, rgb(255, 230, 170), NEON), rgb(255, 170, 110), 12, 1.2)
		k.solid()
	end
	function items.ClawMachine(k)
		k.b(0, 1.5, 0, 4.4, 3, 4.4, PINK)
		k.b(0, 7.8, 0, 4.4, 1.2, 4.4, PINK)
		k.glass(k.b(0, 5.1, 0, 4.2, 4.2, 4.2, C.Glass, GLASS), 0.78)
		for _, x in { -2.1, 2.1 } do
			for _, z in { -2.1, 2.1 } do
				k.b(x, 5.1, z, 0.2, 4.2, 0.2, WHITE, METAL)
			end
		end
		for i = 0, 8 do
			k.s(-1.2 + (i % 3) * 1.2, 3.45 + (i % 2) * 0.35, -1.2 + (i // 3) * 1.2, 1, BRIGHT[i % 8 + 1], FABRIC)
		end
		k.c(0.4, 6.4, 0.2, 0.1, 1.4, SILVER, METAL)
		k.s(0.4, 5.7, 0.2, 0.5, SILVER, METAL)
		k.light(k.b(0, 7.15, 0, 3.8, 0.08, 3.8, rgb(255, 220, 240), NEON), rgb(255, 170, 210), 12, 1.1)
		k.text(k.b(0, 7.85, -2.22, 3.8, 0.9, 0.06, WHITE), "CLAW", PINK, Enum.Font.FredokaOne)
		k.b(0.8, 2.9, -2.4, 1.6, 0.2, 0.6, WHITE)
		k.s(0.6, 3.3, -2.4, 0.35, RED)
		k.solid()
	end
	function items.KnightArmor(k)
		k.b(0, 0.25, 0, 3, 0.5, 2.4, WALNUT, WOOD)
		local steel = rgb(170, 176, 186)
		for _, x in { -0.5, 0.5 } do
			k.b(x, 1.9, 0, 0.75, 2.8, 0.8, steel, METAL)
			k.b(x, 0.65, -0.25, 0.8, 0.35, 1.3, steel, METAL)
			k.b(x * 2.5, 4.4, 0, 0.6, 2.3, 0.7, steel, METAL)
			k.s(x * 2.4, 5.6, 0, 1.1, steel, METAL).Reflectance = 0.12
		end
		k.b(0, 4.5, 0, 1.9, 2.4, 1.1, steel, METAL).Reflectance = 0.1
		k.b(0, 3.2, 0, 1.9, 0.35, 1.15, rgb(120, 70, 44), LEATHER)
		k.c(0, 6.45, 0, 1.15, 1.2, steel, METAL)
		k.s(0, 7.05, 0, 1.15, steel, METAL)
		k.b(0, 6.5, -0.56, 0.8, 0.14, 0.12, BLACK)
		k.b(0, 7.6, 0.1, 0.2, 0.7, 1, RED, FABRIC)
		k.b(1.25, 2.3, -0.75, 0.3, 3.6, 0.1, SILVER, METAL).Reflectance = 0.2
		k.b(1.25, 4.1, -0.75, 1.1, 0.2, 0.25, GOLD, METAL)
		k.solid(2.8, 7.4, 2)
	end
	function items.GoldStatue(k)
		k.b(0, 0.6, 0, 4, 1.2, 4, WHITE, MARBLE)
		k.b(0, 1.5, 0, 3.2, 0.6, 3.2, BLACK, MARBLE)
		k.b(0, 0.65, -2.02, 2, 0.5, 0.06, GOLD, METAL)
		local function gold(p: Part)
			p.Reflectance = 0.25
		end
		for _, x in { -0.42, 0.42 } do
			gold(k.b(x, 2.9, 0, 0.7, 2.2, 0.75, GOLD, METAL))
			gold(k.b(x * 2.4, 6.4, 0, 0.5, 2, 0.5, GOLD, METAL, CFrame.Angles(0, 0, if x < 0 then rad(10) else rad(-10))))
		end
		gold(k.b(0, 5, 0, 1.6, 2.1, 0.9, GOLD, METAL))
		gold(k.s(0, 6.75, 0, 1.2, GOLD, METAL))
		-- เสื้อที่ชูเหนือหัว
		gold(k.b(0, 8, 0, 1.4, 1.5, 0.2, GOLD, METAL))
		gold(k.b(0, 8.45, 0, 2.5, 0.55, 0.2, GOLD, METAL))
		k.light(k.c(0, 1.84, 0, 3, 0.06, rgb(255, 224, 150), NEON), rgb(255, 214, 130), 14, 1.4)
		k.solid(3.8, 8, 3.8)
	end
	function items.DiamondCase(k)
		k.b(0, 1.5, 0, 3.6, 3, 3.6, BLACK, MARBLE)
		k.b(0, 0.15, 0, 4, 0.3, 4, GOLD, METAL).Reflectance = 0.2
		k.b(0, 3.1, 0, 4, 0.25, 4, GOLD, METAL).Reflectance = 0.2
		k.c(0, 3.6, 0, 1.4, 0.7, rgb(90, 20, 60), FABRIC)
		k.glass(k.b(0, 5.2, 0, 3.4, 4, 3.4, C.Glass, GLASS), 0.82)
		k.b(0, 7.25, 0, 3.6, 0.2, 3.6, GOLD, METAL).Reflectance = 0.2
		local gem = rgb(150, 230, 255)
		for _, spin in { 0, math.pi / 4 } do
			local p = k.b(0, 5.1, 0, 1.15, 1.15, 1.15, gem, GLASS, CFrame.Angles(rad(45), spin, rad(35)))
			p.Transparency, p.Reflectance = 0.15, 0.3
		end
		k.light(k.s(0, 5.1, 0, 0.7, rgb(220, 250, 255), NEON), gem, 18, 2)
		for _, x in { -1.6, 1.6 } do
			for _, z in { -1.6, 1.6 } do
				k.light(k.s(x, 3.35, z, 0.22, C.Light, NEON), C.Light, 5, 0.5)
			end
		end
		k.solid(3.8, 7, 3.8)
	end

	-----------------------------------------------------------------
	-- นอกร้าน
	-----------------------------------------------------------------
	function items.TrafficCone(k)
		k.b(0, 0.1, 0, 1.5, 0.2, 1.5, ORANGE)
		for i = 0, 4 do
			k.c(0, 0.4 + i * 0.4, 0, 1 - i * 0.18, 0.42, if i == 2 then WHITE else ORANGE)
		end
		k.solid(1.1, 2, 1.1)
	end
	function items.TireStack(k)
		for i = 0, 3 do
			k.c((i % 2) * 0.12, 0.35 + i * 0.7, 0, 2.6, 0.64, rgb(40, 40, 44), kit.material("Rubber"))
			k.c((i % 2) * 0.12, 0.35 + i * 0.7, 0, 1.3, 0.67, rgb(24, 24, 26))
		end
		k.solid(2.5, 2.8, 2.5)
	end
	function items.TrashBin(k)
		k.c(0, 1.5, 0, 1.8, 3, LEAF2, METAL)
		k.c(0, 3.1, 0, 2, 0.25, rgb(46, 92, 50), METAL)
		k.b(0, 2.5, -0.86, 0.9, 0.35, 0.2, BLACK)
		k.solid(1.8, 3.2, 1.8)
	end
	function items.ChalkSign(k)
		for _, side in { -1, 1 } do
			local tilt = CFrame.Angles(side * rad(-12), 0, 0)
			k.b(0, 2, side * 0.5, 2.5, 3.9, 0.12, OAK, WOOD, tilt)
			local board = k.b(0, 2.15, side * 0.57, 2.1, 3, 0.1, rgb(44, 54, 50), SLATE, tilt)
			k.text(board, "เสื้อมือสอง\nลดทั้งร้าน", CREAM, nil, if side < 0 then Enum.NormalId.Front else Enum.NormalId.Back)
		end
		k.solid(2.4, 3.8, 1.6)
	end
	function items.Mailbox(k)
		k.b(0, 1.5, 0, 0.35, 3, 0.35, WALNUT, WOOD)
		k.b(0, 3.4, 0, 1.3, 1, 1.9, RED, METAL)
		k.cz(0, 3.9, 0, 1.3, 1.9, RED, METAL)
		k.b(0.72, 4, 0.2, 0.08, 0.8, 0.2, YELLOW, METAL)
		k.b(0, 3.5, -0.97, 0.9, 0.12, 0.05, BLACK)
		k.solid(1.2, 4.2, 1.6)
	end
	function items.Bicycle(k)
		local frame = rgb(70, 150, 150)
		for _, x in { -1.75, 1.75 } do
			k.cz(x, 1, 0, 2, 0.14, BLACK)
			k.cz(x, 1, 0, 1.65, 0.16, rgb(206, 210, 216), METAL).Transparency = 0.6
			k.cz(x, 1, 0, 0.3, 0.3, SILVER, METAL)
		end
		k.rod(v(-1.75, 1, 0), v(-0.7, 2.4, 0), 0.14, frame)
		k.rod(v(-1.75, 1, 0), v(-0.2, 0.9, 0), 0.14, frame)
		k.rod(v(-0.2, 0.9, 0), v(-0.75, 2.5, 0), 0.16, frame)
		k.rod(v(-0.2, 0.9, 0), v(1.35, 2.4, 0), 0.16, frame)
		k.rod(v(1.75, 1, 0), v(1.25, 3, 0), 0.14, frame)
		k.b(-0.8, 2.65, 0, 1, 0.2, 0.5, rgb(120, 76, 46), LEATHER)
		k.b(1.2, 3.1, 0, 0.14, 0.14, 1.4, SILVER, METAL)
		k.b(2, 2.6, 0, 1, 0.8, 1.1, rgb(190, 146, 92), FABRIC)
		k.solid(5, 2.8, 0.8)
	end
	function items.ParasolSet(k)
		k.c(0, 2.6, 0, 3.6, 0.2, WHITE)
		k.c(0, 4, 0, 0.22, 8, OAK, WOOD)
		k.c(0, 0.15, 0, 1.8, 0.3, IRON, METAL)
		for i = 0, 7 do
			local a = (i + 0.5) * math.pi / 4
			k.b(math.cos(a) * 1.55, 7.1, math.sin(a) * 1.55, 3.1, 0.1, 2.5, if i % 2 == 0 then RED else WHITE, FABRIC, CFrame.Angles(0, -a, 0) * CFrame.Angles(0, 0, rad(-20)))
		end
		k.s(0, 8, 0, 0.4, RED)
		for i = 0, 1 do
			local x = (i * 2 - 1) * 2.4
			k.c(x, 1.5, 0, 1.3, 0.2, OAK, WOOD)
			k.c(x, 0.75, 0, 0.2, 1.4, IRON, METAL)
		end
		k.solid(5.4, 2.6, 3.4)
	end
	function items.FlagPole(k)
		k.c(-1.3, 0.3, 0, 1.4, 0.6, rgb(150, 148, 144), kit.material("Concrete"))
		k.c(-1.3, 7, 0, 0.26, 13.4, SILVER, METAL)
		k.s(-1.3, 13.8, 0, 0.5, GOLD, METAL)
		local flag = k.b(0.25, 10, 0, 2.8, 6, 0.1, RED, FABRIC)
		k.b(0.25, 6.9, 0, 2.8, 0.3, 0.14, YELLOW, FABRIC)
		k.text(flag, "S\nH\nO\nP", WHITE)
		k.text(flag, "S\nH\nO\nP", WHITE, nil, Enum.NormalId.Back)
		k.solid(1.2, 8, 1.2, -1.3)
	end
	function items.BalloonArch(k)
		for i = 0, 14 do
			local a = math.pi * i / 14
			local x, y = -math.cos(a) * 4.1, 1 + math.sin(a) * 7.6
			k.s(x, y, (i % 2) * 0.5 - 0.25, 1.35 + (i % 3) * 0.12, BRIGHT[i % 8 + 1]).Reflectance = 0.06
		end
		for _, x in { -4.1, 4.1 } do
			k.s(x, 0.6, -0.3, 1.2, PINK)
			k.solid(1.2, 4, 1.2, x, 0)
		end
	end
	function items.PushCart(k)
		k.b(0, 2.4, 0, 5.6, 1.8, 2.8, OAK, PLANKS)
		k.b(0, 3.4, 0, 6, 0.2, 3.2, PINE, WOOD)
		for _, x in { -1.8, 1.8 } do
			for _, z in { -1.5, 1.5 } do
				k.cz(x, 1, z, 2, 0.2, WALNUT, WOOD)
				k.cz(x, 1, z, 0.5, 0.3, GOLD, METAL)
			end
		end
		for _, x in { -2.8, 2.8 } do
			for _, z in { -1.3, 1.3 } do
				k.b(x, 5.3, z, 0.18, 3.8, 0.18, WALNUT, WOOD)
			end
		end
		for i = 0, 5 do
			k.b(-2.8 + i * 1.12, 7.4, 0, 1.12, 0.14, 3.5, if i % 2 == 0 then TEAL else WHITE, FABRIC)
		end
		for i, color in { RED, YELLOW, BLUE, PINK } do
			k.b(-3.2 + i * 1.25, 3.75, -0.3, 1, 0.5, 1.2, color, FABRIC)
		end
		k.solid(6.2, 3.6, 3.2)
	end
	function items.PhoneBooth(k)
		k.b(0, 0.2, 0, 3.6, 0.4, 3.6, rgb(150, 30, 34), METAL)
		k.b(0, 8.3, 0, 3.6, 0.9, 3.6, RED, METAL)
		for _, x in { -1.65, 1.65 } do
			for _, z in { -1.65, 1.65 } do
				k.b(x, 4.2, z, 0.3, 7.8, 0.3, RED, METAL)
			end
		end
		k.b(0, 4.2, 1.7, 3.2, 7.6, 0.12, RED, METAL)
		for _, side in { { -1.7, 0, 0.1, 3 }, { 1.7, 0, 0.1, 3 }, { 0, -1.7, 3, 0.1 } } do
			k.glass(k.b(side[1], 4.2, side[2], side[3], 7.4, side[4], C.Glass, GLASS), 0.65)
			for _, y in { 2.4, 4.3, 6.2 } do
				k.b(side[1], y, side[2], side[3] + 0.04, 0.12, side[4] + 0.04, RED, METAL)
			end
		end
		k.b(0, 4.4, 1.4, 1.2, 1.8, 0.5, BLACK, METAL)
		k.light(k.b(0, 7.75, 0, 2, 0.1, 2, C.Light, NEON), WARM, 9, 0.9)
		k.text(k.b(0, 8.35, -1.82, 3, 0.55, 0.05, WHITE), "TELEPHONE", BLACK)
		k.solid()
	end
	function items.ParkingSpace(k)
		-- แผ่นพื้นเตี้ย ๆ เดินข้ามได้ (ไม่มีกล่องชน) หน้า -Z = ฝั่งถนน
		k.b(0, 0.06, 0, 9, 0.12, 18, rgb(84, 86, 92), kit.material("Asphalt"))
		for _, x in { -4.35, 4.35 } do
			k.b(x, 0.13, 0.4, 0.28, 0.06, 16.4, WHITE)
		end
		k.b(0, 0.13, 8.6, 8.98, 0.06, 0.28, WHITE)
		k.b(0, 0.3, 7.4, 5, 0.4, 0.6, YELLOW)
		for _, x in { -1.5, 1.5 } do
			k.b(x, 0.31, 7.4, 0.7, 0.42, 0.62, BLACK)
		end
		local mark = k.b(0, 0.13, -1, 3.4, 0.05, 3.4, rgb(84, 86, 92))
		k.text(mark, "P", WHITE, nil, Enum.NormalId.Top)
		hidden(k.Model, "ParkingSpot", Vector3.one, CFrame.new(0, -2.4, -0.6))
	end
	function items.Fountain(k)
		local stone, water = rgb(190, 184, 172), rgb(110, 190, 220)
		k.c(0, 0.8, 0, 8, 1.6, stone, kit.material("Limestone"))
		k.c(0, 1.62, 0, 7.2, 0.1, water, GLASS).Transparency = 0.2
		k.c(0, 2.6, 0, 1.2, 2.4, stone, kit.material("Limestone"))
		k.c(0, 3.9, 0, 4, 0.5, stone, kit.material("Limestone"))
		k.c(0, 4.17, 0, 3.5, 0.08, water, GLASS).Transparency = 0.2
		k.c(0, 5, 0, 0.7, 1.6, stone, kit.material("Limestone"))
		k.c(0, 5.9, 0, 1.9, 0.35, stone, kit.material("Limestone"))
		for i = 0, 7 do
			local a = i * math.pi / 4
			k.b(math.cos(a) * 1.95, 2.9, math.sin(a) * 1.95, 0.16, 2.4, 0.5, water, GLASS, CFrame.Angles(0, -a, 0)).Transparency = 0.45
		end
		local top = k.s(0, 6.3, 0, 0.8, water, GLASS)
		top.Transparency = 0.25
		local spray = Instance.new("ParticleEmitter")
		spray.Texture = "rbxasset://textures/particles/smoke_main.dds"
		spray.Color = ColorSequence.new(rgb(220, 244, 255))
		spray.Size = NumberSequence.new(0.35, 0.1)
		spray.Transparency = NumberSequence.new(0.35, 1)
		spray.Lifetime = NumberRange.new(0.7, 1)
		spray.Rate = 18
		spray.Speed = NumberRange.new(4, 6)
		spray.SpreadAngle = Vector2.new(22, 22)
		spray.Acceleration = v(0, -14, 0)
		spray.Parent = top
		k.light(top, water, 12, 0.7)
		k.solid(7.6, 1.7, 7.6)
		k.solid(1.6, 6, 1.6)
	end

	-----------------------------------------------------------------
	-- ของอวดรวย
	-----------------------------------------------------------------
	local function shiny(p: Part): Part
		p.Reflectance = 0.22
		return p
	end
	local function spray(p: Part, rate, speed, size)
		local e = Instance.new("ParticleEmitter")
		e.Texture = "rbxasset://textures/particles/smoke_main.dds"
		e.Color = ColorSequence.new(rgb(220, 244, 255))
		e.Size = NumberSequence.new(size, size * 0.3)
		e.Transparency = NumberSequence.new(0.35, 1)
		e.Lifetime = NumberRange.new(0.8, 1.2)
		e.Rate = rate
		e.Speed = NumberRange.new(speed, speed * 1.3)
		e.SpreadAngle = Vector2.new(16, 16)
		e.Acceleration = v(0, -18, 0)
		e.Parent = p
	end
	function items.GrandFountain(k)
		local water = rgb(110, 200, 235)
		local y = 0
		for _, tier in { { 14, 1.8 }, { 8, 1 }, { 4.6, 0.8 } } do
			local d, h = tier[1], tier[2]
			k.c(0, y + h / 2, 0, d, h, WHITE, MARBLE)
			shiny(k.c(0, y + h, 0, d + 0.3, 0.3, GOLD, METAL))
			k.c(0, y + h + 0.12, 0, d - 1, 0.1, water, GLASS).Transparency = 0.15
			y += h
			if d > 5 then
				shiny(k.c(0, y + 1.5, 0, 1.6, 3, GOLD, METAL))
				y += 3
			end
		end
		for ring = 0, 1 do
			local radius, height, from = 4.3 - ring * 1.9, 3, 3.3 + ring * 4
			for i = 0, 11 do
				local a = i * math.pi / 6
				k.b(math.cos(a) * radius, from, math.sin(a) * radius, 0.14, height, 0.5, water, GLASS, CFrame.Angles(0, -a, 0)).Transparency = 0.5
			end
		end
		shiny(k.s(0, y + 0.9, 0, 1.4, GOLD, METAL))
		spray(k.s(0, y + 1.6, 0, 0.5, water, GLASS), 40, 8, 0.6)
		for i = 0, 5 do
			local a = i * math.pi / 3
			k.light(k.s(math.cos(a) * 6, 2, math.sin(a) * 6, 0.45, rgb(255, 226, 150), NEON), rgb(255, 214, 130), 9, 0.9)
		end
		k.solid(13.6, 2, 13.6)
		k.solid(7.6, 7, 7.6)
	end
	function items.NeonGiant(k)
		for _, x in { -6, 6 } do
			k.b(x, 5, 0.6, 1, 10, 1, IRON, METAL)
			k.b(x, 0.4, 0.4, 2.6, 0.8, 3.2, rgb(130, 130, 134), kit.material("Concrete"))
		end
		k.b(0, 14, 0.5, 15.6, 8, 1, rgb(28, 26, 36), METAL)
		for i, color in { PINK, YELLOW } do
			k.frame(0, 14, -0.1 - i * 0.05, 15.8 - i * 0.7, 8.2 - i * 0.7, 0.22, 0.2, color, NEON)
		end
		local board = k.b(0, 13.1, -0.06, 14, 4.6, 0.1, rgb(28, 26, 36))
		k.text(board, "THRIFT KING", rgb(255, 120, 190), Enum.Font.FredokaOne)
		local label = board:FindFirstChildWhichIsA("TextLabel", true)
		label.Name = "OwnerName" -- DecorService ใส่ชื่อเจ้าของร้านให้
		label.Parent.LightInfluence = 0
		label.Parent.Brightness = 2
		local top = k.b(0, 16.6, -0.06, 10, 1.8, 0.1, rgb(28, 26, 36))
		k.text(top, "ร้านเสื้อของ", rgb(120, 225, 255), Enum.Font.FredokaOne)
		local topGui = top:FindFirstChildWhichIsA("SurfaceGui")
		topGui.LightInfluence = 0
		topGui.Brightness = 2
		for i = 0, 8 do
			k.s(-7.2 + i * 1.8, 18.3, 0.3, 0.6, if i % 2 == 0 then YELLOW else PINK, NEON)
		end
		k.light(k.b(0, 10, -0.1, 14, 0.2, 0.2, PINK, NEON), PINK, 26, 1.8)
		k.solid(2, 10, 2, -6, 0.5)
		k.solid(2, 10, 2, 6, 0.5)
	end
	function items.OwnerStatue(k)
		k.b(0, 0.6, 0, 9, 1.2, 9, WHITE, MARBLE)
		k.b(0, 2.4, 0, 7, 2.4, 7, BLACK, MARBLE)
		shiny(k.b(0, 3.75, 0, 7.4, 0.3, 7.4, GOLD, METAL))
		local plate = shiny(k.b(0, 2.4, -3.54, 5, 1.5, 0.1, GOLD, METAL))
		k.text(plate, "เจ้าของร้าน", rgb(70, 44, 10))
		plate:FindFirstChildWhichIsA("TextLabel", true).Name = "OwnerName"
		-- หุ่นทองชั่วคราว (DecorService เปลี่ยนเป็นตัวละครเจ้าของจริง)
		local before = #k.Model:GetChildren()
		for _, x in { -0.9, 0.9 } do
			shiny(k.b(x, 6.2, 0, 1.7, 4.6, 1.8, GOLD, METAL))
			shiny(k.b(x * 3, 11, 0, 1.6, 4.4, 1.7, GOLD, METAL))
		end
		shiny(k.b(0, 10.8, 0, 3.7, 4.6, 1.9, GOLD, METAL))
		shiny(k.s(0, 14.6, 0, 2.8, GOLD, METAL))
		for index, child in k.Model:GetChildren() do
			if index > before then
				child.Name = "Placeholder"
			end
		end
		hidden(k.Model, "StatueSpot", Vector3.one, CFrame.new(0, -k.H / 2 + 3.9, 0))
		for _, x in { -3.9, 3.9 } do
			k.light(k.s(x, 1.5, -3.9, 0.5, C.Light, NEON), rgb(255, 214, 130), 16, 1.2)
		end
		k.solid(9, 4, 9)
		k.solid(4, 15, 3)
	end

	-----------------------------------------------------------------
	-- รางวัลอัลบั้ม
	-----------------------------------------------------------------
	function items.MannequinTrio(k)
		k.b(0, 0.25, 0, 8, 0.5, 3.4, OAK, PLANKS)
		for i, color in { rgb(130, 190, 240), WHITE, rgb(250, 135, 120) } do
			local x = (i - 2) * 2.5
			local z = if i == 2 then -0.4 else 0.2
			k.c(x, 1.6, z, 0.2, 2.4, IRON, METAL)
			k.b(x, 4.1, z, 1.5, 2.4, 0.9, color, FABRIC)
			for _, side in { -1, 1 } do
				k.b(x + side * 0.95, 4.75, z, 0.7, 0.9, 0.8, color, FABRIC, CFrame.Angles(0, 0, side * rad(24)))
			end
			k.c(x, 5.5, z, 0.5, 0.6, CREAM)
			k.s(x, 6.4, z, 1.3, CREAM)
		end
		for i, x in { -3.6, 3.6 } do
			k.light(k.s(x, 0.7, -1.4, 0.3, C.Light, NEON), C.Light, 8, 0.8)
		end
		k.solid()
	end
	function items.BalloonRide(k)
		for i = 0, 11 do
			local a = i * math.pi / 6
			k.b(math.cos(a) * 1.6, 11.6, math.sin(a) * 1.6, 3.2, 6.4, 1.7, if i % 2 == 0 then RED else CREAM, FABRIC, CFrame.Angles(0, -a, 0))
		end
		k.s(0, 12.4, 0, 6.3, ORANGE, FABRIC)
		k.c(0, 7.9, 0, 2.6, 1.2, BLUE, FABRIC)
		for _, x in { -1, 1 } do
			for _, z in { -1, 1 } do
				k.rod(v(x * 0.95, 5.2, z * 0.95), v(x * 1.2, 8.2, z * 1.2), 0.08, WALNUT, WOOD)
			end
		end
		k.b(0, 4.4, 0, 2.4, 1.8, 2.4, rgb(184, 132, 78), FABRIC)
		k.b(0, 5.35, 0, 2.6, 0.2, 2.6, WALNUT, WOOD)
		k.light(k.s(0, 6.6, 0, 0.5, ORANGE, NEON), ORANGE, 12, 1)
		k.rod(v(0, 0.4, 0), v(0, 3.6, 0), 0.1, CREAM, FABRIC)
		k.b(0, 0.3, 0, 1.4, 0.6, 1.4, rgb(130, 130, 134), kit.material("Concrete"))
		k.solid(1.6, 6, 1.6)
	end
	function items.GiantYarn(k)
		local yarn = rgb(224, 110, 130)
		k.s(0, 3, 0, 5.6, yarn, FABRIC)
		for i = 0, 5 do
			k.c(0, 3, 0, 5.7, 0.28, yarn:Lerp(WHITE, 0.25), FABRIC, CFrame.Angles(rad(i * 30), 0, rad(25 + i * 12)))
		end
		k.rod(v(-3, 6.4, -1), v(2.2, 1.6, 1.6), 0.34, PINE, WOOD)
		k.rod(v(3, 6.6, -1), v(-2, 1.4, 1.6), 0.34, PINE, WOOD)
		k.s(-3, 6.4, -1, 0.7, RED)
		k.s(3, 6.6, -1, 0.7, RED)
		k.rod(v(1.5, 0.2, -2), v(3.4, 0.2, -2.8), 0.28, yarn, FABRIC)
		k.solid(5, 5.6, 5)
	end
	function items.HoopStand(k)
		k.b(0, 0.5, 1.4, 4, 1, 2.2, BLUE, METAL)
		k.b(0, 5.5, 1.6, 0.6, 9.6, 0.6, IRON, METAL)
		k.b(0, 9.8, 0.6, 0.4, 0.4, 2, IRON, METAL)
		k.b(0, 10.6, -0.4, 6, 4, 0.2, WHITE)
		k.frame(0, 10.6, -0.52, 6, 4, 0.22, 0.08, RED)
		k.frame(0, 10, -0.54, 2, 1.5, 0.16, 0.08, RED)
		for i = 0, 11 do
			local a = i * math.pi / 6
			k.b(math.cos(a) * 0.95, 9.1, -1.6 + math.sin(a) * 0.95, 0.16, 0.16, 0.56, ORANGE, METAL, CFrame.Angles(0, -a, 0))
			k.b(math.cos(a) * 0.8, 8.3, -1.6 + math.sin(a) * 0.8, 0.06, 1.5, 0.06, WHITE, FABRIC)
		end
		k.s(1.2, 1, -1.4, 1.5, rgb(222, 118, 52), LEATHER)
		k.text(k.b(0, 11.8, -0.54, 4, 0.8, 0.06, WHITE), "ROLLERS 23", BLUE)
		k.solid(4, 10, 2.2, 0, 1.4)
	end
	function items.CampusClock(k)
		local brick = rgb(168, 84, 66)
		k.b(0, 0.4, 0, 5, 0.8, 5, rgb(190, 184, 172), kit.material("Limestone"))
		k.b(0, 6, 0, 3.6, 10.4, 3.6, brick, kit.material("Brick"))
		k.b(0, 11.4, 0, 4.4, 0.5, 4.4, CREAM)
		k.b(0, 9, -1.84, 2.4, 2.4, 0.06, CREAM)
		k.cz(0, 9, -1.9, 2.4, 0.1, WHITE)
		k.b(0, 9.4, -1.98, 0.14, 0.9, 0.04, BLACK)
		k.b(0.3, 9, -1.98, 0.7, 0.14, 0.04, BLACK)
		k.b(0, 2.3, -1.84, 1.6, 2.8, 0.08, WALNUT, WOOD)
		for _, x in { -1.5, 1.5 } do
			for _, z in { -1.5, 1.5 } do
				k.b(x, 12.6, z, 0.4, 2, 0.4, CREAM)
			end
		end
		k.s(0, 12.7, 0, 1.2, GOLD, METAL).Reflectance = 0.2
		for i = 0, 3 do
			k.b(0, 13.8 + i * 0.5, 0, 4.4 - i * 1.1, 0.5, 4.4 - i * 1.1, rgb(62, 92, 84), SLATE)
		end
		k.solid(4.6, 12, 4.6)
	end
	function items.RobotHero(k)
		for _, x in { -1.2, 1.2 } do
			k.b(x, 0.5, -0.3, 1.8, 1, 2.8, RED, METAL)
			k.b(x, 2.6, 0, 1.4, 3.4, 1.5, WHITE, METAL)
			k.b(x * 2.3, 8.9, 0, 1.8, 1.4, 2, BLUE, METAL)
		end
		k.b(0, 4.7, 0, 3.4, 1.2, 2, BLUE, METAL)
		k.b(0, 7.2, 0, 4.2, 4, 2.6, WHITE, METAL)
		k.b(0, 7.8, -1.35, 2.6, 1.6, 0.2, RED, METAL)
		k.s(0, 7.8, -1.4, 0.9, rgb(120, 235, 255), NEON)
		-- แขนขวาชูขึ้น แขนซ้ายเท้าเอว
		k.b(2.9, 10.6, 0, 1.1, 2.6, 1.2, WHITE, METAL)
		k.b(2.9, 12.1, 0, 1.4, 1, 1.5, RED, METAL)
		k.b(-2.9, 7, -0.2, 1.1, 2.6, 1.2, WHITE, METAL)
		k.b(-2.5, 5.6, -0.6, 1.4, 1, 1.5, RED, METAL)
		k.b(0, 10.3, 0, 2, 1.9, 2, WHITE, METAL)
		k.light(k.b(0, 10.4, -1.04, 1.5, 0.4, 0.1, rgb(120, 235, 255), NEON), rgb(120, 235, 255), 12, 1)
		for _, x in { -0.7, 0.7 } do
			k.b(x, 11.7, -0.2, 0.25, 1.4, 0.25, YELLOW, METAL, CFrame.Angles(0, 0, -x * 0.6))
		end
		k.solid(5, 11, 2.8)
	end
	function items.ConcertStage(k)
		k.b(0, 0.6, 0, 14, 1.2, 8, rgb(40, 38, 46), WOOD)
		k.b(0, 1.22, 0, 13.6, 0.06, 7.6, rgb(80, 60, 50), PLANKS)
		for _, x in { -6.6, 6.6 } do
			k.b(x, 5.6, 3.4, 0.5, 8.8, 0.5, STEEL, METAL)
			for i = 0, 1 do
				k.b(x * 0.9, 2.2 + i * 1.9, 1.9, 1.7, 1.8, 1.6, BLACK)
				k.cz(x * 0.9, 2.2 + i * 1.9, 1.06, 1.3, 0.1, rgb(80, 82, 90))
			end
		end
		k.b(0, 9.8, 3.4, 13.7, 0.5, 0.5, STEEL, METAL)
		for i, color in { PINK, TEAL, YELLOW, PURPLE } do
			local x = -5 + (i - 1) * 3.3
			k.light(k.cz(x, 9.2, 2.9, 0.8, 0.6, color, NEON), color, 14, 1.2)
		end
		local back = k.b(0, 5.8, 3.6, 12.4, 7, 0.2, rgb(30, 26, 44), FABRIC)
		k.text(back, "RUSTY SACKS", rgb(255, 170, 70), Enum.Font.Bangers)
		-- กลองชุด
		k.cz(0, 2.6, 1.2, 2.6, 1.6, RED)
		k.cz(0, 2.6, 0.36, 2.2, 0.08, WHITE)
		for _, x in { -1.6, 1.6 } do
			k.c(x, 2.9, 0.6, 1.4, 0.9, RED)
			k.c(x * 1.5, 4.4, 1, 1.8, 0.08, GOLD, METAL)
			k.c(x * 1.5, 2.8, 1, 0.1, 3.2, STEEL, METAL)
		end
		-- กีตาร์กับไมค์
		k.b(-3.8, 2.6, -0.6, 1.3, 1.7, 0.3, rgb(60, 130, 200), nil, CFrame.Angles(0, 0, rad(14)))
		k.b(-4.35, 4.6, -0.6, 0.28, 2.8, 0.16, WALNUT, WOOD, CFrame.Angles(0, 0, rad(14)))
		k.c(1.8, 3, -2.4, 0.12, 3.6, STEEL, METAL)
		k.s(1.8, 5, -2.4, 0.5, BLACK, METAL)
		k.solid(14, 1.2, 8)
		k.solid(13, 8, 3, 0, 2.2)
	end
	function items.TreasureVault(k)
		k.b(0, 0.3, 0, 8, 0.6, 6, BLACK, MARBLE)
		k.b(0, 1.9, 0.2, 6, 2.6, 4, rgb(122, 72, 38), PLANKS)
		for _, x in { -2.85, 0, 2.85 } do
			shiny(k.b(x, 1.95, 0.2, 0.5, 2.8, 4.2, GOLD, METAL))
		end
		shiny(k.b(0, 3.2, 0.2, 6.3, 0.3, 4.3, GOLD, METAL))
		k.b(0, 5.2, 2, 6, 3.2, 1, rgb(122, 72, 38), PLANKS, CFrame.Angles(rad(-18), 0, 0))
		k.frame(0, 5.2, 1.45, 6.2, 3.3, 0.35, 0.3, GOLD, METAL)
		shiny(k.b(0, 2.2, -1.95, 1, 1.1, 0.2, GOLD, METAL))
		for i = 0, 17 do
			local a = i * 2.4
			local r = 0.4 + (i % 6) * 0.36
			k.c(math.cos(a) * r * 1.3, 3.4 + (i % 3) * 0.18, 0.1 + math.sin(a) * r * 0.8, 0.8, 0.14, GOLD, METAL, CFrame.Angles(rad((i * 37) % 50 - 25), 0, rad((i * 53) % 50 - 25)))
		end
		for i, color in { rgb(150, 230, 255), rgb(255, 110, 150), rgb(130, 240, 160), rgb(200, 140, 255) } do
			local gem = k.b(-2.1 + (i - 1) * 1.4, 4, -0.2 + (i % 2) * 0.5, 0.75, 0.75, 0.75, color, GLASS, CFrame.Angles(rad(45), 0, rad(35)))
			gem.Transparency, gem.Reflectance = 0.1, 0.3
		end
		k.light(k.s(0, 3.5, 0, 0.6, rgb(255, 236, 170), NEON), rgb(255, 220, 130), 20, 2)
		k.solid(7, 6, 5)
	end

	-----------------------------------------------------------------
	function CatalogBuilder.Build(model: Model, def): boolean
		local builder = items[def.Id]
		if not builder then
			return false
		end
		builder(makeTools(model, def.Size, def.Surface == "Wall"))
		return true
	end
	return CatalogBuilder
end
