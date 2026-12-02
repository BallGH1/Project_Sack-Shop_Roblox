-- ShirtViewport: เสื้อ 3D หมุนได้ใน UI (ViewportFrame) — ใช้โมเดลเดียวกับเสื้อบนราว (Shared/Building/ShirtModel)
--
--   local view = ShirtViewport.new({ Interactive = true, AutoSpin = 25 })
--   view.Frame.Parent = somewhere
--   view:SetShirt(shirt)        -- เปลี่ยนเสื้อ
--   view:SetYaw(180, true)      -- หันด้านหลัง (องศา, 0 = ด้านหน้า) แล้วค้างไว้สักพัก
--   view:Destroy()
--
-- Interactive: ลากเมาส์/นิ้วเพื่อหมุน, ล้อเมาส์เพื่อซูม (ปล่อยมือ 2 วิ แล้วหมุนเองต่อ)
-- AutoSpin: องศาต่อวินาทีตอนหมุนเอง (0 = ไม่หมุน)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local ShirtModel = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Building"):WaitForChild("ShirtModel"))

local ShirtViewport = {}
ShirtViewport.__index = ShirtViewport

local FOV = 28
local PITCH_LIMIT = 40
local RESUME_AFTER = 2

export type Options = {
	Interactive: boolean?,
	AutoSpin: number?,
	Pitch: number?, -- ก้ม/เงยเริ่มต้น (องศา)
}

function ShirtViewport.new(options: Options?)
	local opts = options or {}
	local self = setmetatable({}, ShirtViewport)
	self.Interactive = opts.Interactive == true
	self.AutoSpin = opts.AutoSpin or 0
	self.Yaw = 0
	self.Pitch = opts.Pitch or 8
	self.Zoom = 1
	self.LastTouch = -math.huge
	self.Connections = {}

	local frame = Instance.new("ViewportFrame")
	frame.Name = "ShirtViewport"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundTransparency = 1
	frame.Ambient = Color3.fromRGB(200, 196, 190)
	frame.LightColor = Color3.fromRGB(255, 252, 245)
	frame.LightDirection = Vector3.new(-0.5, -0.8, 1) -- ไฟส่องจากด้านหน้าเฉียงบน (ฝั่งกล้อง)
	self.Frame = frame

	local camera = Instance.new("Camera")
	camera.FieldOfView = FOV
	camera.Parent = frame
	frame.CurrentCamera = camera
	self.Camera = camera

	-- หมุนเอง / อัปเดตมุมทุกเฟรม (เฉพาะตอนแสดงอยู่บนจอ)
	table.insert(self.Connections, RunService.RenderStepped:Connect(function(dt)
		if not self.Model or not frame.Visible or not frame:IsDescendantOf(game) then
			return
		end
		if self.AutoSpin ~= 0 and not self.Dragging and os.clock() - self.LastTouch > RESUME_AFTER then
			self.Yaw = (self.Yaw + self.AutoSpin * dt) % 360
			-- ค่อย ๆ คืนมุมก้มเงยกลับค่าเริ่มต้น
			self.Pitch += ((opts.Pitch or 8) - self.Pitch) * math.min(1, dt * 2)
		end
		self:_apply()
	end))

	if self.Interactive then
		local lastPos: Vector2? = nil
		table.insert(self.Connections, frame.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				self.Dragging = true
				lastPos = Vector2.new(input.Position.X, input.Position.Y)
				self.LastTouch = os.clock()
			end
		end))
		table.insert(self.Connections, UserInputService.InputChanged:Connect(function(input)
			if self.Dragging and lastPos and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
				local pos = Vector2.new(input.Position.X, input.Position.Y)
				local delta = pos - lastPos
				lastPos = pos
				self.Yaw = (self.Yaw + delta.X * 0.6) % 360
				self.Pitch = math.clamp(self.Pitch + delta.Y * 0.4, -PITCH_LIMIT, PITCH_LIMIT)
				self.LastTouch = os.clock()
			end
		end))
		table.insert(self.Connections, UserInputService.InputEnded:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				self.Dragging = false
				lastPos = nil
			end
		end))
		table.insert(self.Connections, frame.InputChanged:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseWheel then
				self.Zoom = math.clamp(self.Zoom - input.Position.Z * 0.12, 0.55, 1.4)
				self.LastTouch = os.clock()
			end
		end))
	end

	return self
end

function ShirtViewport:SetShirt(shirt)
	if self.Model then
		self.Model:Destroy()
		self.Model = nil
	end
	if not shirt then
		return
	end
	local model, size = ShirtModel.Build(shirt)
	-- จุดหมุน = กลางกล่องของโมเดล
	local boxCFrame, boxSize = model:GetBoundingBox()
	self.BasePivot = model:GetPivot()
	self.Center = boxCFrame.Position
	self.Size = boxSize
	self.ShirtSize = size
	model.Parent = self.Frame
	self.Model = model
	self:_apply()
end

-- hold = true: ค้างมุมนี้ไว้สักพักก่อนหมุนเองต่อ (เช่น กดปุ่ม "ด้านหลัง")
function ShirtViewport:SetYaw(degrees: number, hold: boolean?)
	self.Yaw = degrees % 360
	if hold then
		self.LastTouch = os.clock()
	end
	self:_apply()
end

function ShirtViewport:_apply()
	local model = self.Model
	if not model then
		return
	end
	-- หมุนโมเดลรอบจุดกลาง (กล้องอยู่นิ่งด้านหน้า = ฝั่ง -Z ที่เป็นด้านลาย)
	local rotation = CFrame.Angles(math.rad(-self.Pitch), 0, 0) * CFrame.Angles(0, math.rad(self.Yaw), 0)
	local center = self.Center
	model:PivotTo(rotation * CFrame.new(-center) * self.BasePivot)

	local size = self.Size
	local radius = math.max(size.X, size.Y) * 0.5
	local aspect = math.max(self.Frame.AbsoluteSize.X, 1) / math.max(self.Frame.AbsoluteSize.Y, 1)
	local half = math.rad(FOV / 2)
	-- ระยะที่เห็นทั้งตัวทั้งแนวตั้งและแนวนอน (+ขอบ 15%)
	local distV = (size.Y * 0.5) / math.tan(half)
	local distH = (size.X * 0.5) / (math.tan(half) * aspect)
	local dist = math.max(distV, distH, radius) * 1.15 * self.Zoom + size.Z
	self.Camera.CFrame = CFrame.lookAt(Vector3.new(0, 0, -dist), Vector3.zero)
end

function ShirtViewport:Destroy()
	for _, connection in self.Connections do
		connection:Disconnect()
	end
	table.clear(self.Connections)
	self.Frame:Destroy()
	self.Model = nil
end

return ShirtViewport
