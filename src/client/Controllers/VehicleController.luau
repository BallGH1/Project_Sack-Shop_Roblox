-- VehicleController: ขับรถขนกระสอบ + ปุ่มเรียกรถ + หมุนล้อให้เห็น
--
-- ตอนนั่ง server ยก network ownership ของรถให้เรา เราจึงตั้งความเร็วของ Root เองทุกเฟรมฟิสิกส์:
--   ยิง ray 4 มุมหาพื้น → ลอยที่ความสูงคงที่ (ขึ้นฟุตบาท/ทางลาดได้นุ่ม ๆ) + เอียงตามพื้น
--   คันเร่ง/เลี้ยวอ่านจาก VehicleSeat (คีย์บอร์ด จอย และปุ่มบนมือถือใช้ได้เหมือนกัน)
-- ล้อกับแฮนด์หมุนเฉพาะภาพ ทุกเครื่องคำนวณเองจากความเร็วรถ

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("GameConfig"))
local HudController = require(script.Parent:WaitForChild("HudController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))

local VehicleConfig = require(ReplicatedStorage.Shared.Config:WaitForChild("VehicleConfig"))

local CONFIG = GameConfig.Saleng
local player = Players.LocalPlayer

local MAX_STEP = 1.6 -- พื้นที่สูงกว่าล้อเกินนี้ = กำแพง ไม่ปีน
local VISUAL_RANGE = 220

local VehicleController = {}

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true
rayParams.IgnoreWater = true

type Visual = { Roll: number, Steer: number, Base: { [string]: CFrame } }
local visuals: { [Instance]: Visual } = {}
local speed = 0

-- พื้นใต้รถ: คืน (ระยะที่ต้องยกขึ้น, แนวตั้งฉากพื้น) หรือ nil ถ้าลอยอยู่กลางอากาศ
local function sampleGround(root: BasePart): (number?, Vector3)
	local points: { [number]: Vector3 } = {}
	local x, z, height = root.Size.X / 2 - 0.2, root.Size.Z / 2 - 0.6, root.Size.Y / 2 + 1
	local corners = { Vector3.new(-x, 0, -z), Vector3.new(x, 0, -z), Vector3.new(-x, 0, z), Vector3.new(x, 0, z) }
	local total, lift = 0, 0
	for index, corner in corners do
		local at = root.CFrame:PointToWorldSpace(corner)
		local hit = workspace:Raycast(at + Vector3.new(0, 1, 0), Vector3.new(0, -(height + 2.5), 0), rayParams)
		if hit then
			local rise = hit.Position.Y - (at.Y - height)
			if rise < MAX_STEP then
				points[index] = hit.Position
				total += 1
				lift += rise
			end
		end
	end
	if total < 2 then
		return nil, Vector3.yAxis
	end
	local normal = Vector3.yAxis
	if total == 4 then
		normal = (points[4] - points[1]):Cross(points[2] - points[3]).Unit
		if normal.Y < 0 then
			normal = -normal
		end
	end
	return lift / total, normal
end

local function moveToward(value: number, target: number, amount: number): number
	return if value < target then math.min(value + amount, target) else math.max(value - amount, target)
end

local function step(root: BasePart, seat: VehicleSeat, dt: number)
	local def = VehicleConfig.Get((root.Parent :: Instance):GetAttribute("VehicleId"))
	local throttle, steer = seat.ThrottleFloat, seat.SteerFloat
	local lift, normal = sampleGround(root)
	if not lift then
		return -- ลอยอยู่ ปล่อยให้ตกตามแรงโน้มถ่วง
	end
	local look = root.CFrame.LookVector
	local forward = (look - normal * look:Dot(normal)).Unit

	-- ชนของแล้วความเร็วจริงตก → เริ่มนับจากความเร็วจริง
	local actual = root.AssemblyLinearVelocity:Dot(forward)
	if math.abs(actual) < math.abs(speed) - 6 then
		speed = actual
	end
	local target = 0
	if throttle > 0 then
		target = throttle * def.MaxSpeed
	elseif throttle < 0 then
		target = throttle * CONFIG.ReverseSpeed
	end
	local rate = if speed * target < 0 then CONFIG.Braking else def.Acceleration
	speed = moveToward(speed, target, rate * dt)

	-- เลี้ยวได้เมื่อรถเคลื่อน เร็วมากเลี้ยวได้น้อยลง
	local amount = math.abs(speed)
	-- (กดคันเร่งค้างอยู่ยังหมุนหัวได้เสมอ ไม่งั้นชนมุมตึกแล้วติดแหง็ก)
	local grip = math.clamp(amount / 10, if throttle ~= 0 then 0.4 else 0, 1) * (1 - 0.45 * math.clamp(amount / def.MaxSpeed, 0, 1))
	local yaw = -steer * def.TurnSpeed * grip * (if speed < 0 or (speed == 0 and throttle < 0) then -1 else 1)
	local tilt = root.CFrame.UpVector:Cross(normal) * 9

	root.AssemblyLinearVelocity = forward * speed + Vector3.yAxis * math.clamp(lift * 14, -30, 30)
	root.AssemblyAngularVelocity = normal * yaw + tilt
end

local function currentVehicle(): (BasePart?, VehicleSeat?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	local model = seat and seat.Parent
	if seat and model and seat:IsA("VehicleSeat") and model:IsA("Model") and model:GetAttribute("OwnerUserId") == player.UserId then
		return model.PrimaryPart, seat
	end
	return nil, nil
end

-- ล้อหมุนตามระยะที่วิ่ง แฮนด์หันตามการเลี้ยว (ดูจากอัตราหมุนของรถ จึงเห็นเหมือนกันทุกเครื่อง)
local function updateVisual(model: Model, dt: number)
	local root = model.PrimaryPart
	local camera = workspace.CurrentCamera
	if not root or not camera or root.Anchored or (root.Position - camera.CFrame.Position).Magnitude > VISUAL_RANGE then
		return
	end
	local state = visuals[model]
	if not state then
		state = { Roll = 0, Steer = 0, Base = {} }
		visuals[model] = state
	end
	local velocity = root.AssemblyLinearVelocity:Dot(root.CFrame.LookVector)
	local turn = math.clamp(root.AssemblyAngularVelocity.Y * 0.35 * (if velocity < -0.5 then -1 else 1), -0.5, 0.5)
	state.Roll -= velocity / 1.3 * dt
	state.Steer += (turn - state.Steer) * math.min(1, dt * 10)
	for _, weld in root:GetChildren() do
		local name = weld.Name
		if weld:IsA("Weld") and (name == "Steer" or name:sub(1, 5) == "Wheel") then
			local base = state.Base[name] or weld.C0
			state.Base[name] = base
			weld.C0 = base * (if name == "Steer" then CFrame.Angles(0, state.Steer, 0) else CFrame.Angles(state.Roll, 0, 0))
		end
	end
end

-- ปุ่ม "ขับ/ขนลง" ของรถคนอื่นไม่ต้องขึ้นให้เราเห็น
local function onVehicleAdded(model: Instance)
	if not model:IsA("Model") or model:GetAttribute("OwnerUserId") == player.UserId then
		return
	end
	local function hide(d: Instance)
		if d:IsA("ProximityPrompt") then
			d.MaxActivationDistance = 0
		end
	end
	for _, d in model:GetDescendants() do
		hide(d)
	end
	model.DescendantAdded:Connect(hide)
end

local function summon()
	local remote = ReplicatedStorage.Remotes:WaitForChild("VehicleAction", 10) :: RemoteFunction?
	if not remote then
		return
	end
	local ok, success, message = pcall(function()
		return remote:InvokeServer("Summon")
	end)
	if ok then
		NotificationController:Show(message, if success then "success" else "error")
	end
end

function VehicleController:Start()
	HudController:AddButton(7, "Saleng", "เรียกรถ", Enum.KeyCode.V, Color3.fromRGB(38, 146, 140), summon)

	local lastRoot: BasePart? = nil
	RunService.PreSimulation:Connect(function(dt)
		local root, seat = currentVehicle()
		if root ~= lastRoot then
			lastRoot = root
			speed = 0
			if root then
				local exclude: { Instance } = { root.Parent :: Instance, player.Character :: Instance }
				for _, name in { "Sacks", "NPCs", "Vehicles" } do
					local folder = workspace:FindFirstChild(name)
					if folder then
						table.insert(exclude, folder)
					end
				end
				rayParams.FilterDescendantsInstances = exclude
			end
		end
		if root and seat and not root.Anchored then
			step(root, seat, dt)
		end
	end)

	task.spawn(function()
		local folder = workspace:WaitForChild("Vehicles", 30)
		if not folder then
			return
		end
		folder.ChildAdded:Connect(onVehicleAdded)
		folder.ChildRemoved:Connect(function(child)
			visuals[child] = nil
		end)
		for _, child in folder:GetChildren() do
			onVehicleAdded(child)
		end
		RunService.PreRender:Connect(function(dt)
			for _, model in folder:GetChildren() do
				if model:IsA("Model") then
					updateVisual(model, dt)
				end
			end
		end)
	end)
end

return VehicleController
