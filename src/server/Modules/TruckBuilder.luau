-- TruckBuilder: รถกระบะสองประตูมือสอง กระบะท้ายวางกระสอบได้ 8 ใบ (2 x 2 ซ้อนสองชั้น)
-- โครงสร้างของรถ (Root, Seat, BedSpot, ล้อ) ดู VehicleKit

local VehicleKit = require(script.Parent.VehicleKit)

local TruckBuilder = {}

local C = {
	Body = Color3.fromRGB(58, 118, 168),
	Cream = Color3.fromRGB(240, 228, 200),
	Dark = Color3.fromRGB(42, 44, 50),
	Chrome = Color3.fromRGB(196, 200, 206),
	Glass = Color3.fromRGB(150, 200, 220),
	Wood = Color3.fromRGB(150, 112, 74),
	Light = Color3.fromRGB(255, 236, 180),
	Tail = Color3.fromRGB(214, 58, 48),
	Saddle = Color3.fromRGB(84, 58, 44),
}
local M = Enum.Material

function TruckBuilder.Build(capacity: number): Model
	local kit = VehicleKit.New("Truck", Vector3.new(6.2, 2.6, 14))
	local box = kit.Box
	local function body(name: string, size: Vector3, cframe: CFrame, color: Color3): Part
		return box(name, size, cframe, color, M.SmoothPlastic)
	end

	-- แชสซีและหัวรถ (หน้า = -Z)
	body("Chassis", Vector3.new(5.4, 0.6, 13.6), CFrame.new(0, 1.5, 0), C.Dark)
	body("Hood", Vector3.new(5.8, 1.5, 3.2), CFrame.new(0, 2.55, -5.2), C.Body)
	body("HoodTop", Vector3.new(4.6, 0.24, 2.9), CFrame.new(0, 3.4, -5.2), C.Body)
	body("Grille", Vector3.new(4, 0.9, 0.12), CFrame.new(0, 2.6, -6.84), C.Dark)
	body("Stripe", Vector3.new(5.84, 0.3, 10.2), CFrame.new(0, 2.2, 1.6), C.Cream)
	box("BumperFront", Vector3.new(6.1, 0.5, 0.5), CFrame.new(0, 1.55, -6.95), C.Chrome, M.Metal)
	box("BumperBack", Vector3.new(6.1, 0.5, 0.4), CFrame.new(0, 1.55, 6.95), C.Chrome, M.Metal)
	for _, side in { -1, 1 } do
		kit.Tube("Headlight", 0.72, Vector3.new(side * 2.4, 2.75, -6.8), Vector3.new(side * 2.4, 2.75, -6.95), C.Light, M.Neon)
		box("TailLight", Vector3.new(0.5, 0.6, 0.12), CFrame.new(side * 2.6, 2.6, 6.86), C.Tail, M.Neon)
	end

	-- ห้องโดยสาร
	body("CabLower", Vector3.new(5.8, 1.6, 3.8), CFrame.new(0, 2.6, -1.7), C.Body)
	body("CabFloor", Vector3.new(5.2, 0.2, 3.4), CFrame.new(0, 1.9, -1.7), C.Dark)
	body("Roof", Vector3.new(5.2, 0.28, 3), CFrame.new(0, 6.6, -1.3), C.Cream)
	local wind = box("Windshield", Vector3.new(4.9, 3.2, 0.12), CFrame.new(0, 4.95, -3.1) * CFrame.Angles(math.rad(-16), 0, 0), C.Glass, M.Glass)
	wind.Transparency = 0.55
	local back = box("BackGlass", Vector3.new(4.6, 2.8, 0.12), CFrame.new(0, 5, 0.1), C.Glass, M.Glass)
	back.Transparency = 0.55
	for _, side in { -1, 1 } do
		body("PillarBack", Vector3.new(0.3, 3.2, 0.4), CFrame.new(side * 2.5, 4.95, 0), C.Body)
		box("PillarFront", Vector3.new(0.2, 3.3, 0.2), CFrame.new(side * 2.5, 4.95, -3.05) * CFrame.Angles(math.rad(-16), 0, 0), C.Body, M.SmoothPlastic)
		box("Handle", Vector3.new(0.1, 0.14, 0.6), CFrame.new(side * 2.95, 3, -0.8), C.Chrome, M.Metal)
		box("Mirror", Vector3.new(0.5, 0.5, 0.16), CFrame.new(side * 3.2, 3.9, -3), C.Dark, M.SmoothPlastic)
	end

	-- กระบะท้าย
	local bedTop = 2.35
	for i = 0, 4 do
		box("BedPlank", Vector3.new(1.04, 0.2, 6.4), CFrame.new(-2.12 + i * 1.06, bedTop - 0.1, 3.6), C.Wood, M.WoodPlanks)
	end
	for _, side in { -1, 1 } do
		body("BedSide", Vector3.new(0.3, 1.5, 6.6), CFrame.new(side * 2.8, bedTop + 0.55, 3.6), C.Body)
		box("BedRail", Vector3.new(0.34, 0.16, 6.6), CFrame.new(side * 2.8, bedTop + 1.36, 3.6), C.Chrome, M.Metal)
	end
	body("BedFront", Vector3.new(5.6, 1.5, 0.24), CFrame.new(0, bedTop + 0.55, 0.42), C.Body)
	body("Tailgate", Vector3.new(5.5, 1.4, 0.24), CFrame.new(0, bedTop + 0.5, 6.78), C.Body)

	-- พวงมาลัย
	local steer = Instance.new("Part")
	steer.Shape = Enum.PartType.Cylinder
	steer.Size = Vector3.new(0.16, 1.2, 1.2)
	kit.Style(steer, "SteeringWheel", CFrame.new(-1.2, 3.7, -2.5) * CFrame.Angles(math.rad(-30), 0, 0) * CFrame.Angles(0, math.pi / 2, 0), C.Dark, M.SmoothPlastic)
	kit.Hinge(steer)

	for _, side in { -1, 1 } do
		kit.Wheel(if side < 0 then "WheelFL" else "WheelFR", Vector3.new(side * 2.75, 1.3, -4.7), 2.6, 0.9)
		kit.Wheel(if side < 0 then "WheelRL" else "WheelRR", Vector3.new(side * 2.75, 1.3, 4.2), 2.6, 0.9)
	end
	kit.Seat(Vector3.new(-1.2, 2.1, -1), C.Saddle)

	local spots = {}
	for layer = 0, 1 do
		for _, z in { 2.1, 5.1 } do
			for _, x in { -1.3, 1.3 } do
				table.insert(spots, CFrame.new(x, bedTop + layer * 2.57, z) * CFrame.Angles(0, math.pi / 2, 0))
			end
		end
	end
	kit.BedSpots(spots, capacity)
	return kit.Model
end

return TruckBuilder
