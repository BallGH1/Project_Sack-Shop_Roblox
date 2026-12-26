-- VehicleKit: เครื่องมือต่อโมเดลรถที่ขับได้ (ซาเล้ง SalengBuilder / รถกระบะ TruckBuilder ใช้ร่วมกัน)
--
-- พื้นถนน y = 0, หน้ารถ = -Z · Root (PrimaryPart) กล่องล่องหน ใช้ชนกับโลกชิ้นเดียว ชิ้นอื่นเชื่อมติด Root
--   Seat = VehicleSeat ของเจ้าของ · BedSpot1..N = จุดวางกระสอบ (กลางก้นกระสอบ)
--   ล้อชื่อ Wheel* (attribute Radius) และ Steer = ชิ้นที่ client หมุนเพื่อความสวยงาม (Weld ชื่อเดียวกับชิ้น อยู่ใน Root)

local VehicleKit = {}

VehicleKit.RootHeight = 2 -- ระยะกลาง Root ถึงพื้นถนน (VehicleController ใช้ค่านี้ด้วย)

local TIRE, RIM, HUB = Color3.fromRGB(38, 38, 42), Color3.fromRGB(186, 190, 196), Color3.fromRGB(132, 88, 62)
local M = Enum.Material

function VehicleKit.New(name: string, rootSize: Vector3)
	local model = Instance.new("Model")
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- streaming: โหลดทั้งคันพร้อมกัน

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = rootSize
	root.CFrame = CFrame.new(0, VehicleKit.RootHeight + (rootSize.Y - 2) / 2, 0)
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
	-- ล้อ: spoke = สีซี่ล้อจักรยาน (ไม่ใส่ = ล้อรถยนต์)
	local function wheel(name: string, position: Vector3, diameter: number, width: number, spoke: Color3?)
		local tire = Instance.new("Part")
		tire.Shape = Enum.PartType.Cylinder -- แกนทรงกระบอก = X = เพลาล้อ
		tire.Size = Vector3.new(width, diameter, diameter)
		style(tire, name, CFrame.new(position), TIRE, M.SmoothPlastic)
		tire:SetAttribute("Radius", diameter / 2)
		hinge(tire)
		local rim = if spoke then 2 / 2.6 else 0.58
		attachTo(tire, "Rim", Enum.PartType.Cylinder, Vector3.new(width + 0.04, diameter * rim, diameter * rim), CFrame.identity, RIM, M.Metal)
		attachTo(tire, "Hub", Enum.PartType.Cylinder, Vector3.new(width + 0.2, 0.5, 0.5), CFrame.identity, HUB, M.Metal)
		for i = 0, 2 do
			attachTo(tire, "Spoke", Enum.PartType.Block, Vector3.new(width + 0.08, diameter * rim * 0.95, 0.14), CFrame.Angles(math.rad(i * 60), 0, 0), spoke or TIRE, M.Metal)
		end
	end
	local function seat(position: Vector3, color: Color3)
		local s = Instance.new("VehicleSeat")
		s.Size = Vector3.new(1.2, 0.4, 1.4)
		s.HeadsUpDisplay = false
		s.Torque = 0
		s.MaxSpeed = 0
		style(s, "Seat", CFrame.new(position), color, M.SmoothPlastic)
		fix(root, s)
	end
	local function bedSpots(spots: { CFrame }, capacity: number)
		for index = 1, math.min(capacity, #spots) do
			local spot = box("BedSpot" .. index, Vector3.new(0.2, 0.2, 0.2), spots[index], TIRE, M.SmoothPlastic)
			spot.Transparency = 1
			spot:SetAttribute("SpotIndex", index)
		end
	end

	return {
		Model = model,
		Root = root,
		Style = style,
		Box = box,
		Tube = tube,
		Hinge = hinge,
		AttachTo = attachTo,
		Wheel = wheel,
		Seat = seat,
		BedSpots = bedSpots,
	}
end

return VehicleKit
