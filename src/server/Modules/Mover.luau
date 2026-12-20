-- Mover: สั่งให้โมเดล (Anchored) วิ่งตามเส้นทาง โดยให้ client เป็นคนขยับให้ลื่น (MoverController)
--   server แค่ตั้ง attribute MovePath / MoveStart / MoveTime แล้วย้ายโมเดลไปปลายทางเมื่อครบเวลา
-- โมเดลต้องอยู่ใน workspace.Movers · หน้าของโมเดล = -Z · จุดหมุนของโมเดล = พื้น

local HttpService = game:GetService("HttpService")

local Mover = {}

local folder: Folder? = nil

function Mover.Folder(): Folder
	if not folder then
		local f = Instance.new("Folder")
		f.Name = "Movers"
		f.Parent = workspace
		folder = f
	end
	return folder :: Folder
end

-- พื้นใต้จุดนี้ (มองจากข้างบนลงมา ไม่สนของที่เดินทะลุได้)
function Mover.Ground(position: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = { Mover.Folder() }
	for _, name in { "NPCs", "Vehicles", "Sacks" } do
		local f = workspace:FindFirstChild(name)
		if f then
			table.insert(exclude, f)
		end
	end
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	local hit = workspace:Raycast(position + Vector3.new(0, 12, 0), Vector3.new(0, -40, 0), params)
	return if hit then hit.Position else position
end

-- วิ่งผ่านทุกจุด (yield จนถึง) คืน false ถ้าโมเดลหายไปก่อน · reverse = ถอยหลัง
function Mover.Drive(model: Model, points: { Vector3 }, speed: number, reverse: boolean?): boolean
	local length = 0
	local path = {}
	for i, point in points do
		if i > 1 then
			length += (point - points[i - 1]).Magnitude
		end
		table.insert(path, { math.round(point.X * 100) / 100, math.round(point.Y * 100) / 100, math.round(point.Z * 100) / 100 })
	end
	local duration = math.max(length / speed, 0.1)
	model:SetAttribute("MovePath", HttpService:JSONEncode(path))
	model:SetAttribute("MoveReverse", reverse == true)
	model:SetAttribute("MoveTime", duration)
	model:SetAttribute("MoveStart", workspace:GetServerTimeNow())
	task.wait(duration)
	if not model.Parent then
		return false
	end
	local last, before = points[#points], points[#points - 1]
	local direction = (last - before) * Vector3.new(1, 0, 1) * (if reverse then -1 else 1)
	model:PivotTo(CFrame.lookAt(last, last + direction))
	model:SetAttribute("MoveStart", nil)
	return true
end

return Mover
