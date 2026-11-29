-- TrainController: ขยับขบวนรถไฟสินค้า (workspace.Map.Railway.FreightTrain) ตามตารางใน TrainSchedule
--   โมเดลอยู่ในแมพ จอดค้างที่สถานีฝั่ง server ส่วนการวิ่งทำบน client ล้วน (ลื่น ไม่กินเน็ต)
--   แต่ละตู้เป็น assembly เดียว (Root anchored) ล้อหมุนด้วย Motor6D ชื่อ AxleMotor
--   ตอนรถวิ่ง ชิ้นส่วนรถไม่ชนผู้เล่น (กันโดนดีดกระเด็น) จอดนิ่งแล้วจึงชนได้ ขึ้นตู้ได้

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local TrainConfig = require(ReplicatedStorage.Shared.Config.TrainConfig)
local TrainSchedule = require(ReplicatedStorage.Shared.Train.TrainSchedule)

local player = Players.LocalPlayer

local WHEEL_ANIMATE_DISTANCE = 300 -- ไกลกว่านี้ไม่ต้องหมุนล้อ
local SMOKE_RATE = { Arriving = 12, Stopped = 3, Departing = 28, Away = 0 }

local TrainController = {}

type Car = {
	Model: Model,
	Root: BasePart,
	Offset: number,
	Length: number,
	HalfBogie: number,
	Motors: { { Motor: Motor6D, Base: CFrame } },
	Collidable: { BasePart },
	Smoke: ParticleEmitter?,
	Visible: boolean,
	Solid: boolean,
}

---------------------------------------------------------------------
-- แนวราง
---------------------------------------------------------------------

-- จุดบนราง (Vector3Value เรียงตามชื่อ) → ฟังก์ชันแปลงระยะตามแนวรางเป็นตำแหน่งโลก
local function buildPath(folder: Instance): (number) -> Vector3
	local values = {}
	for _, value in folder:GetChildren() do
		if value:IsA("Vector3Value") then
			table.insert(values, value)
		end
	end
	table.sort(values, function(a, b)
		return a.Name < b.Name
	end)
	assert(#values >= 2, "TrainController: ไม่พบจุดแนวราง")

	local points, lengths = {}, { 0 }
	for i, value in values do
		points[i] = value.Value
		if i > 1 then
			lengths[i] = lengths[i - 1] + (points[i] - points[i - 1]).Magnitude
		end
	end

	return function(s: number): Vector3
		if s <= 0 then
			return points[1] + (points[2] - points[1]).Unit * s
		end
		local low, high = 1, #points
		if s >= lengths[high] then
			return points[high] + (points[high] - points[high - 1]).Unit * (s - lengths[high])
		end
		while high - low > 1 do
			local mid = (low + high) // 2
			if lengths[mid] <= s then
				low = mid
			else
				high = mid
			end
		end
		return points[low]:Lerp(points[high], (s - lengths[low]) / (lengths[high] - lengths[low]))
	end
end

---------------------------------------------------------------------
-- ตู้รถ
---------------------------------------------------------------------

local function readCar(model: Model): Car
	local root = model:WaitForChild("Root") :: BasePart
	local motors, collidable = {}, {}
	for _, item in model:GetDescendants() do
		if item:IsA("Motor6D") and item.Name == "AxleMotor" then
			table.insert(motors, { Motor = item, Base = item.C0 })
		elseif item:IsA("BasePart") and item.CanCollide then
			table.insert(collidable, item)
		end
	end
	return {
		Model = model,
		Root = root,
		Offset = model:GetAttribute("Offset"),
		Length = model:GetAttribute("Length"),
		HalfBogie = model:GetAttribute("HalfBogie"),
		Motors = motors,
		Collidable = collidable,
		Smoke = model:FindFirstChild("Smoke", true) :: ParticleEmitter?,
		Visible = true,
		Solid = true,
	}
end

local function setSolid(car: Car, solid: boolean)
	if car.Solid == solid then
		return
	end
	car.Solid = solid
	for _, part in car.Collidable do
		part.CanCollide = solid
	end
end

-- ผู้เล่นยืนซ้อนอยู่ในตัวรถไหม (ถ้าใช่ ยังไม่เปิดการชน ไม่งั้นจะโดนดีด)
local function overlapsPlayer(car: Car): boolean
	local character = player.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return false
	end
	local p = car.Root.CFrame:PointToObjectSpace(hrp.Position)
	return math.abs(p.X) < 5.4 and math.abs(p.Z) < car.Length / 2 + 2 and p.Y > -1 and p.Y < 13
end

---------------------------------------------------------------------
-- ไฟสัญญาณปลายชานชาลา: เขียว = รถกำลังเข้า/ออก, แดง = จอดอยู่หรือรางว่างรอรอบใหม่
---------------------------------------------------------------------

local function findSignals(map: Instance): { { Part: BasePart, Green: boolean, Color: Color3 } }
	local signals = {}
	local places = map:WaitForChild("Places", 10)
	local station = places and places:WaitForChild("Station", 10)
	local building = station and station:WaitForChild("Building", 10)
	local platform = building and building:WaitForChild("Platform", 10)
	if platform then
		for _, item in platform:GetDescendants() do
			if item:IsA("BasePart") and (item.Name == "SignalRed" or item.Name == "SignalGreen") then
				table.insert(signals, { Part = item, Green = item.Name == "SignalGreen", Color = item.Color })
			end
		end
	end
	return signals
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

local function run()
	local map = workspace:WaitForChild("Map", 30)
	local railway = map and map:WaitForChild("Railway", 30)
	local train = railway and railway:WaitForChild("FreightTrain", 30)
	local route = railway and railway:WaitForChild("Route", 30)
	if not (train and route) then
		warn("[TrainController] ไม่พบ Map.Railway.FreightTrain หรือ Route")
		return
	end

	local carCount = train:GetAttribute("CarCount")
	while #train:GetChildren() < carCount do
		train.ChildAdded:Wait()
	end

	local pointAt = buildPath(route)
	local cars: { Car } = {}
	local maxOffset = 0
	for _, model in train:GetChildren() do
		if model:IsA("Model") then
			local car = readCar(model)
			table.insert(cars, car)
			maxOffset = math.max(maxOffset, car.Offset)
		end
	end

	-- ตู้จะมองเห็นเฉพาะช่วงระหว่างปากอุโมงค์ (เผื่อความลึกเข้าไปข้างในจนมืด)
	local hideDepth = train:GetAttribute("HideDepth")
	local showFrom = train:GetAttribute("PortalInS") - hideDepth
	local showTo = train:GetAttribute("PortalOutS") + hideDepth
	local wheelRadius = train:GetAttribute("WheelRadius")
	local schedule = TrainSchedule.new(TrainConfig, showFrom - 1, train:GetAttribute("StopS"), showTo + maxOffset + 1)
	local signals = findSignals(map)

	local lastS: number? = nil
	local lastPhase: string? = nil

	RunService.PreRender:Connect(function()
		local s, _, phase = schedule:Sample(workspace:GetServerTimeNow())

		if phase ~= lastPhase then
			lastPhase = phase
			local proceed = phase == "Arriving" or phase == "Departing"
			for _, signal in signals do
				local lit = signal.Green == proceed
				signal.Part.Material = if lit then Enum.Material.Neon else Enum.Material.SmoothPlastic
				signal.Part.Color = if lit then signal.Color else signal.Color:Lerp(Color3.new(0, 0, 0), 0.75)
			end
			for _, car in cars do
				if car.Smoke then
					car.Smoke.Rate = SMOKE_RATE[phase]
				end
				if phase ~= "Stopped" then
					setSolid(car, false)
				end
			end
		end

		if s ~= lastS then
			lastS = s
			local camera = workspace.CurrentCamera
			local cameraPosition = if camera then camera.CFrame.Position else Vector3.zero
			for _, car in cars do
				local carS = s - car.Offset
				local visible = carS >= showFrom and carS <= showTo
				if visible then
					local front = pointAt(carS + car.HalfBogie)
					local rear = pointAt(carS - car.HalfBogie)
					local middle = (front + rear) / 2
					car.Root.CFrame = CFrame.lookAt(middle, middle + (front - rear))
					if (middle - cameraPosition).Magnitude < WHEEL_ANIMATE_DISTANCE then
						-- ล้อกลิ้งไปข้างหน้า (-Z) = หมุนรอบแกน X ทางลบ
						local spin = CFrame.Angles(-(carS / wheelRadius) % (math.pi * 2), 0, 0)
						for _, axle in car.Motors do
							axle.Motor.C0 = axle.Base * spin
						end
					end
				end
				if visible ~= car.Visible then
					car.Visible = visible
					car.Model.Parent = if visible then train else nil
				end
			end
		end

		if phase == "Stopped" then
			for _, car in cars do
				if not car.Solid and not overlapsPlayer(car) then
					setSolid(car, true)
				end
			end
		end
	end)
end

function TrainController:Start()
	task.spawn(run)
end

return TrainController
