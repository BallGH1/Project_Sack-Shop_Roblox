-- SalengBuilder: สร้างโมเดลซาเล้งขนกระสอบ (สามล้อ กระบะไม้อยู่หน้า คนขับนั่งหลัง)
-- โครงสร้างของรถ (Root, Seat, BedSpot, ล้อ) ดู VehicleKit

local VehicleKit = require(script.Parent.VehicleKit)

local SalengBuilder = {}

local PLAIN = {
	Frame = Color3.fromRGB(44, 120, 116),
	Wood = Color3.fromRGB(158, 116, 76),
	WoodDark = Color3.fromRGB(116, 82, 54),
	Rust = Color3.fromRGB(132, 88, 62),
	Rim = Color3.fromRGB(186, 190, 196),
	Saddle = Color3.fromRGB(62, 44, 36),
	Red = Color3.fromRGB(206, 72, 58),
	Cream = Color3.fromRGB(240, 226, 196),
	Light = Color3.fromRGB(255, 236, 180),
}
local GOLD = {
	Frame = Color3.fromRGB(226, 176, 66),
	Wood = Color3.fromRGB(255, 214, 110),
	WoodDark = Color3.fromRGB(214, 160, 54),
	Rust = Color3.fromRGB(255, 232, 160),
	Rim = Color3.fromRGB(255, 240, 200),
	Saddle = Color3.fromRGB(122, 24, 36),
	Red = Color3.fromRGB(150, 24, 40),
	Cream = Color3.fromRGB(255, 220, 120),
	Light = Color3.fromRGB(255, 246, 210),
}
local M = Enum.Material

function SalengBuilder.Build(capacity: number, gold: boolean?): Model
	local C = if gold then GOLD else PLAIN
	local kit = VehicleKit.New("Saleng", Vector3.new(5, 2, 9.6))
	local box, tube, style, hinge, attachTo = kit.Box, kit.Tube, kit.Style, kit.Hinge, kit.AttachTo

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

	kit.Wheel("WheelFL", Vector3.new(-2.85, 1.3, bedZ), 2.6, 0.42, C.Frame)
	kit.Wheel("WheelFR", Vector3.new(2.85, 1.3, bedZ), 2.6, 0.42, C.Frame)
	kit.Wheel("WheelR", Vector3.new(0, 1.3, 3.8), 2.6, 0.42, C.Frame)

	kit.Seat(Vector3.new(0, 2.85, 3), C.Saddle)

	-- กระสอบ 2 ใบเรียงข้างกัน (หมุน 90°) ใบที่ 3 ซ้อนบน
	kit.BedSpots({
		CFrame.new(-1.25, bedTop, bedZ) * CFrame.Angles(0, math.pi / 2, 0),
		CFrame.new(1.25, bedTop, bedZ) * CFrame.Angles(0, math.pi / 2, 0),
		CFrame.new(0, bedTop + 2.5, bedZ),
		-- ตั้งแต่ใบที่ 4 (ซาเล้งทอง) ซ้อนเป็นกองสูง
		CFrame.new(-1.25, bedTop + 5, bedZ) * CFrame.Angles(0, math.pi / 2, 0),
		CFrame.new(1.25, bedTop + 5, bedZ) * CFrame.Angles(0, math.pi / 2, 0),
		CFrame.new(0, bedTop + 7.5, bedZ),
		CFrame.new(-1.25, bedTop + 10, bedZ) * CFrame.Angles(0, math.pi / 2, 0),
		CFrame.new(1.25, bedTop + 10, bedZ) * CFrame.Angles(0, math.pi / 2, 0),
		CFrame.new(0, bedTop + 12.5, bedZ),
		CFrame.new(0, bedTop + 15, bedZ),
	}, capacity)
	if gold then
		for _, part in kit.Model:GetDescendants() do
			if part:IsA("BasePart") and (part.Color == C.Frame or part.Color == C.Wood or part.Color == C.WoodDark or part.Color == C.Cream) then
				part.Material = M.Metal
				part.Reflectance = 0.18
			end
		end
		local sparkle = Instance.new("ParticleEmitter")
		sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkle.Color = ColorSequence.new(C.Wood)
		sparkle.Size = NumberSequence.new(0.35, 0)
		sparkle.Lifetime = NumberRange.new(0.6, 1.2)
		sparkle.Rate = 14
		sparkle.Speed = NumberRange.new(0.5, 1.5)
		sparkle.LightEmission = 0.8
		sparkle.Parent = kit.Root
	end
	return kit.Model
end

return SalengBuilder
