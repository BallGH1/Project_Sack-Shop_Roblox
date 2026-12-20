-- ShirtModel: สร้างโมเดลเสื้อ 3D จากข้อมูลเสื้อ 1 ตัว (ใช้ร่วมกัน: เสื้อบนราวในร้าน / หน้าดูรายละเอียดในคลัง)
--
-- Build(shirt, fit?) → (Model, shirtSize)
--   โมเดลวางที่จุดกำเนิด (0,0,0) ด้านลายหันไปทาง -Z  (PrimaryPart = "Body")
--   ผู้เรียกย้ายไปวางเองด้วย model:PivotTo(target * model:GetPivot())
--   fit = ขนาดสูงสุด (กว้าง, สูง) ที่ยอมให้เสื้อใหญ่ได้ เช่นกรอบติดผนัง (ไม่ใส่ = ขนาดปกติ)
--
-- เลือกวิธีแสดงเสื้อตามของที่อัปโหลดไว้ (ดีสุด → สำรอง)
--   0) โมเดลตามทรง (GarmentShapes) + รูปเสื้อหน้า/หลัง (TextureId) + ตำหนิเป็นชั้นทับ (DefectOverlays)
--   1) โมเดลเสื้อ 3D เดิม (TeeMeshId) + รูปเสื้อทั้งตัว (ShirtImageId)
--   2) รูปเสื้อทั้งตัวแปะบนแผ่นล่องหน (cut-out)
--   3) บล็อกสีตาม rarity + ลายหน้าอก (GraphicId)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local Rarities = require(Config:WaitForChild("Rarities"))
local ShirtTemplates = require(Config:WaitForChild("ShirtTemplates"))
local GarmentShapes = require(Config:WaitForChild("GarmentShapes"))
local ShirtRules = require(Config:WaitForChild("ShirtRules"))
local DefectOverlays = require(Config:WaitForChild("DefectOverlays"))

local CONFIG = GameConfig.Shop
local TEE_SIZE = Vector3.new(2.4, 2.86, 0.12) -- ขนาดโมเดลเสื้อเดิม (ตรงกับ art/shirts/mesh/tee.obj)

local ShirtModel = {}

function ShirtModel.Build(shirt, fit: Vector2?): (Model, Vector3)
	local rarity = Rarities.ByName[shirt.Rarity] or Rarities.List[1]
	local cloth = rarity.Color:Lerp(Color3.new(1, 1, 1), 0.25)

	local model = Instance.new("Model")
	model.Name = "DisplayShirt"

	local function piece(name: string, size: Vector3, offset: CFrame, color: Color3): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = offset
		p.Color = color
		p.Material = Enum.Material.Fabric
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Parent = model
		return p
	end

	local template = ShirtTemplates.Get(shirt.TemplateId)
	local shape = template and GarmentShapes[template.Shape]
	local textureId = if template and template.TextureId then template.TextureId else 0
	local imageId = if template and template.ShirtImageId then template.ShirtImageId else 0
	local graphicId = if template and template.GraphicId then template.GraphicId else 0
	local meshId = CONFIG.TeeMeshId
	-- ด้านลายของเสื้อหันไปทาง -Z (ด้านลายของโมเดลหลังนำเข้า Roblox คือ +Z ของ part → หมุน 180°)
	-- ถ้าเห็นลายอยู่ผิดด้าน สลับ GameConfig.Shop.TeeFacingFlip
	local facing = CFrame.Angles(0, if CONFIG.TeeFacingFlip then 0 else math.pi, 0)
	local body: Part

	-- ขนาดเสื้อที่เห็นจริง (โมเดล 3D ถูกขยายด้วย TeeMeshScale)
	local useShape = shape ~= nil and shape.MeshId > 0 and textureId > 0
	local useTeeMesh = not useShape and imageId > 0 and meshId > 0
	local scale = if useShape or useTeeMesh then CONFIG.TeeMeshScale else 1
	local baseSize = if useShape then shape.Size elseif imageId > 0 then TEE_SIZE else Vector3.new(3.5, 2.4, 0.3)
	if fit then
		scale *= math.min(1, fit.X / (baseSize.X * scale), fit.Y / (baseSize.Y * scale))
	end
	local shirtSize = baseSize * scale

	-- ตำหนิที่แสดงเป็นชั้นทับ (สติกเกอร์ใสซ้อนบนโมเดลเดียวกัน) — ดู Config/DefectOverlays
	local layers: { [string]: number } = {}
	if useShape then
		body = piece("Body", shirtSize, facing, Color3.new(1, 1, 1))
		body.Material = Enum.Material.SmoothPlastic
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.FileMesh
		mesh.MeshId = "rbxassetid://" .. shape.MeshId
		mesh.TextureId = "rbxassetid://" .. textureId
		if template.Tint then
			mesh.VertexColor = Vector3.new(template.Tint.R, template.Tint.G, template.Tint.B)
		end
		-- ผ้ายืด: ยืดโมเดลให้กว้างขึ้น/สั้นลง (หายไปหลังเย็บซ่อม)
		local stretch = if table.find(shirt.Defects or {}, "stretched") then DefectOverlays.StretchScale else Vector3.one
		mesh.Scale = Vector3.one * scale * stretch
		mesh.Parent = body
		-- ชั้นตำหนิ = Texture บนด้านลายของ part (Roblox ฉายลงผิวโมเดลจริงและรองรับส่วนโปร่งใส)
		-- (texture ของ SpecialMesh/MeshPart ไม่รองรับส่วนใส → ซ้อนโมเดลเป็นชั้นจะเป็นสีดำทั้งตัว)
		-- วางให้ตรงลาย: 1 px ของรูป = 0.0066 stud x ขนาดเสื้อ, จุดกลาง part = GarmentShapes.TexCenter
		layers = DefectOverlays.Layers(shirt)
		local printFace = if CONFIG.TeeFacingFlip then Enum.NormalId.Front else Enum.NormalId.Back
		local studsPerPx = Vector2.new(DefectOverlays.StudsPerPixel * scale * stretch.X, DefectOverlays.StudsPerPixel * scale * stretch.Y)
		for order, defectId in { "faded", "stain", "hole" } do
			local overlayId = layers[defectId]
			if overlayId then
				local texture = Instance.new("Texture")
				texture.Name = "Defect_" .. defectId
				texture.Face = printFace
				texture.Texture = "rbxassetid://" .. overlayId
				texture.StudsPerTileU = 1024 * studsPerPx.X
				texture.StudsPerTileV = 512 * studsPerPx.Y
				texture.OffsetStudsU = shape.TexCenter.X * studsPerPx.X - shirtSize.X / 2
				texture.OffsetStudsV = shape.TexCenter.Y * studsPerPx.Y - shirtSize.Y / 2
				texture.ZIndex = order
				texture.Parent = body
			end
		end
	elseif useTeeMesh then
		body = piece("Body", shirtSize, facing, Color3.new(1, 1, 1))
		body.Material = Enum.Material.SmoothPlastic
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.FileMesh
		mesh.MeshId = "rbxassetid://" .. meshId
		mesh.TextureId = "rbxassetid://" .. imageId
		mesh.Scale = Vector3.one * scale
		mesh.Parent = body
	elseif imageId > 0 then
		body = piece("Body", Vector3.new(shirtSize.X, shirtSize.Y, 0.05), facing, cloth)
		body.Transparency = 1
		for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
			local decal = Instance.new("Decal")
			decal.Name = "Tee"
			decal.Face = face
			decal.Texture = "rbxassetid://" .. imageId
			decal.Parent = body
		end
	else
		body = piece("Body", Vector3.new(2.2, 2.4, 0.3), CFrame.new(), cloth)
		piece("SleeveL", Vector3.new(0.7, 0.9, 0.3), CFrame.new(-1.4, 0.7, 0), cloth)
		piece("SleeveR", Vector3.new(0.7, 0.9, 0.3), CFrame.new(1.4, 0.7, 0), cloth)
		if graphicId > 0 then
			local decal = Instance.new("Decal")
			decal.Name = "Graphic"
			decal.Face = Enum.NormalId.Front
			decal.Texture = "rbxassetid://" .. graphicId
			decal.Parent = body
		end
	end

	-- คราบเปื้อนด้านหน้าเสื้อ (ด้านลาย = -Z) หายไปเองหลังซัก — แบบเดิม: ใช้เมื่อยังไม่มีชั้นทับ
	if table.find(shirt.Defects or {}, "stain") and not layers.stain then
		local front = body.Size.Z / 2 + 0.03
		for _, spot in ShirtRules.StainSpots(shirt.Id) do
			local diameter = spot.Size * body.Size.X
			local stain = piece("Stain", Vector3.new(0.02, diameter, diameter * 0.8), CFrame.new(spot.X * body.Size.X, spot.Y * body.Size.Y, -front) * CFrame.Angles(0, math.pi / 2, 0), spot.Color)
			stain.Shape = Enum.PartType.Cylinder
			stain.Material = Enum.Material.SmoothPlastic
			stain.Transparency = 0.25
			stain.CastShadow = false
		end
	end
	-- รอยขาดด้านหน้าเสื้อ (ขนาดตามความเสียหาย) หายไปหลังซ่อมที่ร้านเย็บผ้า — แบบเดิม
	if table.find(shirt.Defects or {}, "hole") and not layers.hole then
		local front = body.Size.Z / 2 + 0.04
		local spot = ShirtRules.HoleSpot(shirt.Id)
		local level = ShirtRules.DamageLevel(shirt.Condition)
		local width = body.Size.X * ({ 0.16, 0.24, 0.32 })[level]
		local at = CFrame.new(spot.X * body.Size.X, spot.Y * body.Size.Y, -front) * CFrame.Angles(0, 0, math.rad(spot.Angle))
		local fray = piece("HoleFray", Vector3.new(width * 1.15, width * 0.42, 0.02), at, cloth:Lerp(Color3.new(1, 1, 1), 0.5))
		fray.Material = Enum.Material.Fabric
		fray.CastShadow = false
		local hole = piece("Hole", Vector3.new(width, width * 0.24, 0.02), at * CFrame.new(0, 0, -0.012), Color3.fromRGB(22, 18, 16))
		hole.Material = Enum.Material.SmoothPlastic
		hole.CastShadow = false
	end

	-- ป้ายทองห้อยที่คอเสื้อ กับประกายรอบตัว
	if shirt.Gold then
		local tag = piece("GoldTag", Vector3.new(0.42, 0.6, 0.05) * scale, CFrame.new(shirtSize.X * 0.2, shirtSize.Y * 0.18, -shirtSize.Z / 2 - 0.1) * CFrame.Angles(0, 0, math.rad(-12)), ShirtRules.GoldColor)
		tag.Material = Enum.Material.Foil
		tag.Reflectance = 0.15
		tag.CastShadow = false
		local sparkle = Instance.new("ParticleEmitter")
		sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkle.Color = ColorSequence.new(ShirtRules.GoldColor)
		sparkle.Size = NumberSequence.new(0.22, 0)
		sparkle.Lifetime = NumberRange.new(0.8, 1.4)
		sparkle.Rate = 7
		sparkle.Speed = NumberRange.new(0.2, 0.6)
		sparkle.LightEmission = 0.8
		sparkle.Parent = body
	end

	model.PrimaryPart = body
	return model, shirtSize
end

return ShirtModel
