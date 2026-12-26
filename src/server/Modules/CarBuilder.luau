-- CarBuilder: รถเก๋งของลูกค้า และมอเตอร์ไซค์ของไรเดอร์ (ภาพอย่างเดียว ไม่ชนใคร จุดหมุน = พื้นใต้กลางรถ หน้า = -Z)

local CarBuilder = {}

local M = Enum.Material
local PAINTS = {
	Color3.fromRGB(196, 66, 56),
	Color3.fromRGB(70, 120, 180),
	Color3.fromRGB(232, 226, 212),
	Color3.fromRGB(66, 70, 78),
	Color3.fromRGB(92, 146, 96),
	Color3.fromRGB(226, 176, 72),
	Color3.fromRGB(150, 108, 168),
}
local DARK, CHROME = Color3.fromRGB(40, 42, 48), Color3.fromRGB(196, 200, 206)
local GLASS = Color3.fromRGB(140, 190, 212)

local function tools(name: string)
	local model = Instance.new("Model")
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model.WorldPivot = CFrame.identity
	local function box(size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		p.Shape = shape or Enum.PartType.Block
		p.Size = size
		p.CFrame = cframe
		p.Color = color
		p.Material = material or M.SmoothPlastic
		p.Anchored = true
		p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
		p.CastShadow = size.X * size.Y * size.Z > 2
		p.Parent = model
		return p
	end
	local function wheel(x: number, z: number, diameter: number, width: number)
		box(Vector3.new(width, diameter, diameter), CFrame.new(x, diameter / 2, z), DARK, nil, Enum.PartType.Cylinder)
		box(Vector3.new(width + 0.06, diameter * 0.55, diameter * 0.55), CFrame.new(x, diameter / 2, z), CHROME, M.Metal, Enum.PartType.Cylinder)
	end
	return model, box, wheel
end

function CarBuilder.Sedan(rng: Random): Model
	local model, box, wheel = tools("CustomerCar")
	local paint = PAINTS[rng:NextInteger(1, #PAINTS)]
	local v = Vector3.new
	box(v(5.6, 1.5, 12), CFrame.new(0, 1.65, 0), paint)
	box(v(5.2, 0.4, 11.4), CFrame.new(0, 2.55, 0), paint)
	box(v(5.7, 0.3, 12.1), CFrame.new(0, 1.15, 0), DARK)
	local cabin = box(v(4.8, 1.5, 5.4), CFrame.new(0, 3.4, 0.6), GLASS, M.Glass)
	cabin.Transparency = 0.35
	box(v(4.6, 0.25, 4.6), CFrame.new(0, 4.25, 0.7), paint)
	for _, x in { -1, 1 } do
		for _, z in { -1.9, 3 } do
			box(v(0.22, 1.6, 0.3), CFrame.new(x * 2.3, 3.4, z), paint)
		end
		box(v(1, 0.5, 0.12), CFrame.new(x * 2, 1.9, -6.03), Color3.fromRGB(255, 240, 200), M.Neon)
		box(v(1, 0.45, 0.12), CFrame.new(x * 2, 1.9, 6.03), Color3.fromRGB(210, 60, 50), M.Neon)
		wheel(x * 2.55, -3.7, 2.1, 0.8)
		wheel(x * 2.55, 3.7, 2.1, 0.8)
	end
	return model
end

-- มอเตอร์ไซค์ + กล่องส่งของ · Seat = จุดนั่ง (กลางสะโพกคนขับ)
function CarBuilder.Bike(color: Color3): Model
	local model, box, wheel = tools("RiderBike")
	local v = Vector3.new
	wheel(0, -2.1, 1.9, 0.4)
	wheel(0, 2, 1.9, 0.4)
	box(v(0.9, 0.9, 2.6), CFrame.new(0, 1.5, 0.9), color)
	box(v(0.8, 0.35, 2), CFrame.new(0, 2.15, 1), DARK)
	box(v(0.7, 0.3, 1.6), CFrame.new(0, 1.1, -0.6), DARK)
	box(v(0.9, 1.8, 0.4), CFrame.new(0, 2, -1.5) * CFrame.Angles(math.rad(18), 0, 0), color)
	box(v(2.2, 0.18, 0.18), CFrame.new(0, 3, -1.1), CHROME, M.Metal)
	box(v(0.6, 0.5, 0.2), CFrame.new(0, 2.7, -1.75), Color3.fromRGB(255, 240, 200), M.Neon)
	box(v(0.8, 0.14, 1.2), CFrame.new(0, 1.95, -2.1), color)
	local crate = box(v(2.2, 2, 1.9), CFrame.new(0, 3.35, 2.6), color)
	box(v(2.24, 0.3, 1.94), CFrame.new(0, 3.7, 2.6), Color3.fromRGB(244, 236, 218))
	crate.Name = "Crate"
	local seat = box(v(0.2, 0.2, 0.2), CFrame.new(0, 3.1, 0.75), DARK)
	seat.Name = "Seat"
	seat.Transparency = 1
	return model
end

return CarBuilder
