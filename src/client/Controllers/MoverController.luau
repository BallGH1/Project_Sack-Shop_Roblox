-- MoverController: ขยับรถลูกค้าและมอเตอร์ไซค์ไรเดอร์ให้ลื่น (เส้นทางมาจาก server ดู Modules/Mover)

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local MoverController = {}

local SEE_DISTANCE = 600

type Path = { Key: string, Points: { Vector3 }, Lengths: { number }, Total: number }
local paths: { [Model]: Path } = {}

local function readPath(model: Model): Path?
	local key = model:GetAttribute("MovePath")
	if type(key) ~= "string" then
		return nil
	end
	local path = paths[model]
	if path and path.Key == key then
		return path
	end
	local points, lengths, total = {}, {}, 0
	for i, p in HttpService:JSONDecode(key) do
		points[i] = Vector3.new(p[1], p[2], p[3])
		if i > 1 then
			total += (points[i] - points[i - 1]).Magnitude
		end
		lengths[i] = total
	end
	path = { Key = key, Points = points, Lengths = lengths, Total = total }
	paths[model] = path :: Path
	return path
end

local function pointAt(path: Path, distance: number): Vector3
	for i = 2, #path.Points do
		if distance <= path.Lengths[i] or i == #path.Points then
			local span = math.max(path.Lengths[i] - path.Lengths[i - 1], 0.001)
			return path.Points[i - 1]:Lerp(path.Points[i], math.clamp((distance - path.Lengths[i - 1]) / span, 0, 1))
		end
	end
	return path.Points[1]
end

local function step()
	local folder = workspace:FindFirstChild("Movers")
	local camera = workspace.CurrentCamera
	if not folder or not camera then
		return
	end
	local now = workspace:GetServerTimeNow()
	for _, model in folder:GetChildren() do
		local startedAt, duration = model:GetAttribute("MoveStart"), model:GetAttribute("MoveTime")
		if not startedAt or not duration or not model:IsA("Model") then
			continue
		end
		local path = readPath(model)
		if not path or (model:GetPivot().Position - camera.CFrame.Position).Magnitude > SEE_DISTANCE then
			continue
		end
		-- ออกตัวและเบรกนุ่ม ๆ
		local t = math.clamp((now - startedAt) / duration, 0, 1)
		t = t + math.sin(t * 2 * math.pi) * -0.08
		local distance = t * path.Total
		-- หันหัวตามแนวระหว่างล้อหน้ากับล้อหลัง เลี้ยวจึงไม่หักมุม
		local at = pointAt(path, distance)
		local ahead, behind = pointAt(path, distance + 4), pointAt(path, distance - 4)
		local direction = (ahead - behind) * Vector3.new(1, 0, 1)
		if direction.Magnitude > 0.1 then
			if model:GetAttribute("MoveReverse") then
				direction = -direction
			end
			model:PivotTo(CFrame.lookAt(at, at + direction))
		end
	end
end

function MoverController:Start()
	RunService.PreRender:Connect(step)
	task.spawn(function()
		local folder = workspace:WaitForChild("Movers", 60)
		if folder then
			folder.ChildRemoved:Connect(function(child)
				paths[child :: Model] = nil
			end)
		end
	end)
end

return MoverController
