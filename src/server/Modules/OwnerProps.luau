-- OwnerProps: ของแต่งร้านที่มีชื่อหรือรูปร่างของเจ้าของร้าน (ป้ายนีออนยักษ์ / รูปปั้นเจ้าของร้าน)
--   TextLabel ชื่อ "OwnerName" → ใส่ชื่อผู้เล่น
--   Part ชื่อ "StatueSpot"     → วางรูปปั้นทองจากตัวละครจริงของผู้เล่น (โหลดไม่ได้ก็ใช้หุ่น "Placeholder" ต่อไป)

local Players = game:GetService("Players")

local GOLD = Color3.fromRGB(216, 170, 70)
local STATUE_HEIGHT = 11.5

local OwnerProps = {}

local statues: { [number]: Model } = {} -- [userId] = ต้นแบบรูปปั้น (โหลดครั้งเดียวต่อเซิร์ฟ)

local function makeStatue(userId: number): Model?
	if statues[userId] then
		return statues[userId]
	end
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromUserIdAsync(math.max(userId, 1))
	end)
	if not ok or not model then
		return nil
	end
	for _, d in model:GetDescendants() do
		if d:IsA("MeshPart") then
			d.TextureID = ""
		elseif d:IsA("SpecialMesh") then
			d.TextureId = ""
		end
		if d:IsA("BasePart") then
			d.Color = GOLD
			d.Material = Enum.Material.Metal
			d.Reflectance = 0.18
			d.Anchored = true
			d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
		elseif d:IsA("SurfaceAppearance") or d:IsA("Decal") or d:IsA("Clothing") or d:IsA("ShirtGraphic") or d:IsA("BodyColors") or d:IsA("LuaSourceContainer") then
			d:Destroy()
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:Destroy()
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.Transparency = 1
	end
	model:ScaleTo(STATUE_HEIGHT / math.max(model:GetExtentsSize().Y, 1))
	model.Name = "Statue"
	statues[userId] = model
	return model
end

function OwnerProps.Apply(player: Player, model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("TextLabel") and d.Name == "OwnerName" then
			d.Text = player.DisplayName
		end
	end
	local spot = model:FindFirstChild("StatueSpot")
	if not spot or not spot:IsA("BasePart") then
		return
	end
	task.spawn(function()
		local template = makeStatue(player.UserId)
		if not template or not model.Parent then
			return
		end
		local statue = template:Clone()
		local box, size = statue:GetBoundingBox()
		local offset = statue:GetPivot():ToObjectSpace(box)
		statue:PivotTo(spot.CFrame * CFrame.new(0, size.Y / 2, 0) * offset:Inverse())
		for _, child in model:GetChildren() do
			if child.Name == "Placeholder" then
				child:Destroy()
			end
		end
		statue.Parent = model
	end)
end

Players.PlayerRemoving:Connect(function(player)
	local statue = statues[player.UserId]
	if statue then
		statues[player.UserId] = nil
		statue:Destroy()
	end
end)

return OwnerProps
