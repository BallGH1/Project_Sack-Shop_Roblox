-- ParkingService: ลูกค้าขับรถมาจอดที่ "ที่จอดรถลูกค้า" (ของตกแต่ง Role = "Parking") ลงมาซื้อของแล้วขับกลับ
-- ตัวเลขอยู่ใน CustomerConfig.Parking / CustomerConfig.Driver · ตัวลูกค้าเดินซื้อของใช้ NPCService

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local NPCService = require(script.Parent.NPCService)
local PlotService = require(script.Parent.PlotService)
local CarBuilder = require(script.Parent.Parent.Modules.CarBuilder)
local Mover = require(script.Parent.Parent.Modules.Mover)

local CONFIG = CustomerConfig.Parking

local ParkingService = {}

local rng = Random.new()
local nextVisit: { [Model]: number } = {} -- [โมเดลที่จอดรถ] = เวลาที่จะลุ้นครั้งต่อไป (math.huge = มีรถจอดอยู่)

local function visit(player: Player, plot: Model, pad: Model, frame: CFrame)
	local car = CarBuilder.Sedan(rng)
	local spot = (pad:FindFirstChild("ParkingSpot") :: BasePart).Position
	local rel = frame:PointToObjectSpace(spot)
	local side = if rng:NextNumber() < 0.5 then -1 else 1
	local function at(x: number, z: number): Vector3
		return Mover.Ground(frame:PointToWorldSpace(Vector3.new(x, 1, z)))
	end
	local z = CONFIG.RoadZ
	local start = at(CONFIG.RoadX * side, z)
	-- เข้าจอด: วิ่งบนถนน เลี้ยวโค้ง แล้วเข้าช่อง
	local arrive = { start, at(rel.X + 12 * side, z), at(rel.X + 4 * side, z + 4), at(rel.X, z + 14), spot }
	car:PivotTo(CFrame.lookAt(start, arrive[2]))
	car.Parent = Mover.Folder()
	if Mover.Drive(car, arrive, CONFIG.Speed) and pad.Parent and player.Parent then
		NPCService:VisitFromCar(player, plot, car:GetPivot() * Vector3.new(-5.2, 0.2, 2), spot)
		-- ถอยออกมาบนถนน แล้วขับไปทางเดิม
		local out = at(rel.X - 12 * side, z)
		if car.Parent and Mover.Drive(car, { spot, at(rel.X, z + 14), at(rel.X - 4 * side, z + 4), out }, CONFIG.Speed * 0.6, true) then
			Mover.Drive(car, { out, at(rel.X, z), at(CONFIG.RoadX * side, z) }, CONFIG.Speed)
		end
	end
	car:Destroy()
end

local function update(player: Player, plot: Model)
	local folder = plot:FindFirstChild("Furniture")
	local frame = ShopGrid.GetFrame(plot)
	if not folder or not frame then
		return
	end
	for _, pad in folder:GetChildren() do
		if not pad:IsA("Model") or not pad:FindFirstChild("ParkingSpot") then
			continue
		end
		local now = os.clock()
		if not nextVisit[pad] then
			nextVisit[pad] = now + rng:NextNumber(5, 15)
			pad.Destroying:Once(function()
				nextVisit[pad] = nil
			end)
		elseif now >= nextVisit[pad] then
			if NPCService:WantsToDriveIn(player, plot) then
				nextVisit[pad] = math.huge
				task.spawn(function()
					local ok, err = pcall(visit, player, plot, pad, frame)
					if not ok then
						warn("[ParkingService] รถลูกค้าสะดุด: " .. tostring(err))
					end
					if pad.Parent then
						nextVisit[pad] = os.clock() + rng:NextNumber(CONFIG.Interval[1], CONFIG.Interval[2])
					end
				end)
			else
				nextVisit[pad] = now + rng:NextNumber(CONFIG.Interval[1], CONFIG.Interval[2]) / 2
			end
		end
	end
end

function ParkingService:Init()
	Mover.Folder()
end

function ParkingService:Start()
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				local plot = PlotService:GetPlot(player)
				if plot and plot:GetAttribute("Restored") then
					update(player, plot)
				end
			end
		end
	end)
end

return ParkingService
