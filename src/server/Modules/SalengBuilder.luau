-- SalengBuilder: สร้างโมเดลซาเล้งขนกระสอบ (สามล้อ กระบะไม้อยู่หน้า คนขับนั่งหลัง)
--
-- จุดอ้างอิง: พื้นถนน y = 0, หน้ารถ = -Z
--   Root (PrimaryPart) กล่องล่องหน ใช้ชนกับโลกชิ้นเดียว ลอยพ้นพื้น 1 stud (ขึ้นขอบฟุตบาทได้) ชิ้นอื่นเชื่อมติด Root
--   Seat                VehicleSeat ของเจ้าของ
--   BedSpot1..N         จุดวางกระสอบบนกระบะ (กลางก้นกระสอบ) SackService ใช้
--   WheelFL/FR/R, Steer ชิ้นที่ client หมุนเพื่อความสวยงาม (Weld ชื่อเดียวกับชิ้น อยู่ใน Root)

local SalengBuilder = {}

SalengBuilder.RootHeight = 2 -- ระยะกลาง Root ถึงพื้นถนน

local C = {
	Frame = Color3.fromRGB(44, 120, 116),
	Wood = Color3.fromRGB(158, 116, 76),
	WoodDark = Color3.fromRGB(116, 82, 54),
	Rust = Color3.fromRGB(132, 88, 62),
	Tire = Color3.fromRGB(38, 38, 42),
	Rim = Color3.fromRGB(186, 190, 196),
	Saddle = Color3.fromRGB(62, 44, 36),
	Red = Color3.fromRGB(206, 72, 58),
	Cream = Color3.fromRGB(240, 226, 196),
	Light = Color3.fromRGB(255, 236, 180),
}
local M = Enum.Material

function SalengBuilder.Build(capacity: number): Model
	local model = Instance.new("Model")
	model.Name = "Saleng"

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(5, 2, 9.6)
	root.CFrame = CFrame.new(0, SalengBuilder.RootHeight, 0)
	root.Transparency = 1
	root.CustomPhysicalProperties = PhysicalProperties.new(1, 0, 0, 100, 100) -- ลื่น ไม่เกาะกำแพง
	root.CanQuery = false
	root.Parent = model
	model.PrimaryPart = root

	-- ลูกค้า NPC หาทางเดินผ่านรถที่จอดได้ (ตัวรถไม่ชนลูกค้า ดู VehicleService)
	local pass = Instance.new("PathfindingModifier")
	pass.PassThrough = true
	pass.Parent = root

	local function style(p: BasePart, name: string, cframe: CFrame, color: Color3, material: Enum.Material)
		p.Name = name
		p.CFrame = cframe
		p.Color = color
		p.Material = material
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.Massless = true
		p.Parent = model
	end
	local function fix(base: BasePart, p: BasePart)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = base
		weld.Part1 = p
		weld.Parent = p
	end
	-- ชิ้นหมุนได้: ใช้ Weld (มี C0) แทน WeldConstraint
	local function hinge(p: BasePart)
		local weld = Instance.new("Weld")
		weld.Name = p.Name
		weld.Part0 = root
		weld.Part1 = p
		weld.C0 = root.CFrame:ToObjectSpace(p.CFrame)
		weld.Parent = root
	end
	local function box(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
		local p = Instance.new("Part")
		p.Size = size
		style(p, name, cframe, color, material)
		fix(root, p)
		return p
	end
	local function tube(name: string, diameter: number, a: Vector3, b: Vector3, color: Color3, material: Enum.Material)
		local p = Instance.new("Part")
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new((b - a).Magnitude, diameter, diameter)
		local up = if math.abs((b - a).Unit.Y) > 0.99 then Vector3.zAxis else Vector3.yAxis
		style(p, name, CFrame.lookAt((a + b) / 2, b, up) * CFrame.Angles(0, math.pi / 2, 0), color, material)
		fix(root, p)
	end
	-- ชิ้นที่เกาะกับชิ้นหมุน (ซี่ล้อ ดุมล้อ แฮนด์) ให้หมุนตามไปด้วย
	local function attachTo(base: BasePart, name: string, shape: Enum.PartType, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material)
		local p = Instance.new("Part")
		p.Shape = shape
		p.Size = size
		style(p, name, base.CFrame * offset, color, material)
		fix(base, p)
	end
	local function wheel(name: string, position: Vector3)
		local tire = Instance.new("Part")
		tire.Shape = Enum.PartType.Cylinder -- แกนทรงกระบอก = X = เพลาล้อ
		tire.Size = Vector3.new(0.42, 2.6, 2.6)
		style(tire, name, CFrame.new(position), C.Tire, M.SmoothPlastic)
		hinge(tire)
		attachTo(tire, "Rim", Enum.PartType.Cylinder, Vector3.new(0.46, 2, 2), CFrame.identity, C.Rim, M.Metal)
		attachTo(tire, "Hub", Enum.PartType.Cylinder, Vector3.new(0.62, 0.5, 0.5), CFrame.identity, C.Rust, M.Metal)
		for i = 0, 2 do
			attachTo(tire, "Spoke", Enum.PartType.Block, Vector3.new(0.5, 1.9, 0.14), CFrame.Angles(math.rad(i * 60), 0, 0), C.Frame, M.Metal)
		end
	end

	-- กระบะไม้ด้านหน้า
	local bedTop = 2.2
	local bedZ = -2.3
	box("BedFrame", Vector3.new(5, 0.3, 5), CFrame.new(0, bedTop - 0.4, bedZ), C.Frame, M.Metal)
	for i = 0, 4 do
		box("BedPlank", Vector3.new(0.94, 0.25, 4.9), CFrame.new(-2 + i, bedTop - 0.125, bedZ), if i % 2 == 0 then C.Wood else C.WoodDark, M.WoodPlanks)
	end
	for _, side in { -1, 1 } do
		box("SideRail", Vector3.new(0.18, 0.5, 5), CFrame.new(side * 2.5, bedTop + 0.35, bedZ), C.Wood, M.WoodPlanks)
		box("SideRailTop", Vector3.new(0.2, 0.22, 5), CFrame.new(side * 2.5, bedTop + 0.95, bedZ), C.Frame, M.Metal)
		for _, z in { -2.4, 0, 2.4 } do
			box("RailPost", Vector3.new(0.22, 1.2, 0.22), CFrame.new(side * 2.5, bedTop + 0.45, bedZ + z), C.Frame, M.Metal)
		end
	end
	box("FrontBoard", Vector3.new(5, 0.75, 0.18), CFrame.new(0, bedTop + 0.4, bedZ - 2.5), C.Wood, M.WoodPlanks)
	box("FrontStripe", Vector3.new(5.04, 0.18, 0.2), CFrame.new(0, bedTop + 0.55, bedZ - 2.52), C.Red, M.SmoothPlastic)
	box("PatchPlate", Vector3.new(1.3, 0.6, 0.08), CFrame.new(1.4, bedTop + 0.32, bedZ - 2.64) * CFrame.Angles(0, 0, math.rad(5)), C.Rust, M.CorrodedMetal)
	for _, side in { -1, 1 } do
		tube("Headlight", 0.62, Vector3.new(side * 1.9, bedTop - 0.35, bedZ - 2.5), Vector3.new(side * 1.9, bedTop - 0.35, bedZ - 2.7), C.Light, M.Neon)
	end

	-- โครงจักรยานด้านหลัง
	local steer = Instance.new("Part")
	steer.Size = Vector3.new(0.26, 1.9, 0.26)
	style(steer, "Steer", CFrame.new(0, 3.1, 0.75), C.Frame, M.Metal)
	hinge(steer)
	attachTo(steer, "Handlebar", Enum.PartType.Block, Vector3.new(2.8, 0.2, 0.2), CFrame.new(0, 0.95, 0.15), C.Rim, M.Metal)
	for _, side in { -1, 1 } do
		attachTo(steer, "Grip", Enum.PartType.Block, Vector3.new(0.6, 0.28, 0.28), CFrame.new(side * 1.25, 0.95, 0.15), C.Saddle, M.SmoothPlastic)
	end
	tube("MainTube", 0.34, Vector3.new(0, 2, 0.4), Vector3.new(0, 1.5, 3.7), C.Frame, M.Metal)
	tube("SeatTube", 0.28, Vector3.new(0, 1.5, 2.9), Vector3.new(0, 2.7, 3.1), C.Frame, M.Metal)
	for _, side in { -0.4, 0.4 } do
		tube("Fork", 0.2, Vector3.new(side, 2.4, 3), Vector3.new(side, 1.3, 3.8), C.Frame, M.Metal)
	end
	box("Engine", Vector3.new(0.9, 0.9, 1.1), CFrame.new(0, 1.35, 1.9), C.Rust, M.CorrodedMetal)
	tube("Exhaust", 0.24, Vector3.new(0.6, 1.1, 2), Vector3.new(0.75, 1.15, 4.3), C.Rim, M.Metal)
	box("Mudguard", Vector3.new(0.7, 0.1, 1.9), CFrame.new(0, 2.72, 4.1) * CFrame.Angles(math.rad(12), 0, 0), C.Red, M.SmoothPlastic)

	-- ร่มผ้าใบเก่ากันแดดให้คนขับ
	tube("UmbrellaPole", 0.16, Vector3.new(0, 1.9, 4.3), Vector3.new(0, 8.7, 4.3), C.Rim, M.Metal)
	box("UmbrellaArm", Vector3.new(0.14, 0.14, 1.3), CFrame.new(0, 8.6, 3.7), C.Rim, M.Metal)
	for i = 0, 7 do
		local cframe = CFrame.new(0, 8.6, 3.1) * CFrame.Angles(0, i * math.pi / 4, 0) * CFrame.new(0, -0.3, -1.15) * CFrame.Angles(math.rad(-15), 0, 0)
		box("Umbrella", Vector3.new(2.1, 0.1, 2.5), cframe, if i % 2 == 0 then C.Red else C.Cream, M.SmoothPlastic)
	end

	wheel("WheelFL", Vector3.new(-2.85, 1.3, bedZ))
	wheel("WheelFR", Vector3.new(2.85, 1.3, bedZ))
	wheel("WheelR", Vector3.new(0, 1.3, 3.8))

	local seat = Instance.new("VehicleSeat")
	seat.Size = Vector3.new(1.2, 0.4, 1.4)
	seat.HeadsUpDisplay = false
	seat.Torque = 0
	seat.MaxSpeed = 0
	style(seat, "Seat", CFrame.new(0, 2.85, 3), C.Saddle, M.SmoothPlastic)
	fix(root, seat)

	-- กระสอบ 2 ใบเรียงข้างกัน (หมุน 90°) ใบที่ 3 ซ้อนบน
	local spots = {
		CFrame.new(-1.25, bedTop, bedZ) * CFrame.Angles(0, math.pi / 2, 0),
		CFrame.new(1.25, bedTop, bedZ) * CFrame.Angles(0, math.pi / 2, 0),
		CFrame.new(0, bedTop + 2.5, bedZ),
	}
	for index = 1, math.min(capacity, #spots) do
		local spot = box("BedSpot" .. index, Vector3.new(0.2, 0.2, 0.2), spots[index], C.Wood, M.SmoothPlastic)
		spot.Transparency = 1
		spot:SetAttribute("SpotIndex", index)
	end
	return model
end

return SalengBuilder
