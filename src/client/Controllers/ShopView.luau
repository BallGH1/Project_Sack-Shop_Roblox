-- ShopView: มุมมองร้านตัวเองระหว่างแต่งร้าน (เห็นเฉพาะเครื่องเรา ไม่กระทบผู้เล่นอื่น)
--   ผนัง/เสาโปร่ง (ไม่บังของในร้าน) และซ่อนหลังคา ตอนอยู่ในโหมดตกแต่ง
--   เครื่องมือหลังคา/ทาสีหลังคา ขอให้หลังคาโผล่แบบจาง ๆ ชั่วคราวได้ (SetRoofOverride)
-- ใช้ LocalTransparencyModifier → raycast/การชนไม่เปลี่ยน ของที่ server สร้างใหม่ระหว่างเปิดอยู่ก็ปรับให้เอง

local ShopView = {}

local plot: Model? = nil
local wallFade = 0
local roofFade = 0
local roofOverride: number? = nil
local connections: { RBXScriptConnection } = {}

local FADE_FOLDERS = { Walls = true, Posts = true, Roofs = true }

local function fadeFor(folderName: string): number
	if folderName == "Roofs" then
		return roofOverride or roofFade
	end
	return wallFade
end

local function applyTo(folder: Instance)
	local value = fadeFor(folder.Name)
	for _, d in folder:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = value
		end
	end
end

local function applyAll()
	if not plot then
		return
	end
	for name in FADE_FOLDERS do
		local folder = plot:FindFirstChild(name)
		if folder then
			applyTo(folder)
		end
	end
end

local function disconnect()
	for _, c in connections do
		c:Disconnect()
	end
	table.clear(connections)
end

-- เปิดมุมมองแต่งร้านกับแปลงนี้ (wall = ความโปร่งผนัง 0..1, roof = ความโปร่งหลังคา 0..1)
function ShopView.Apply(target: Model?, wall: number, roof: number)
	if target ~= plot then
		ShopView.Clear()
		plot = target
	end
	wallFade, roofFade = wall, roof
	if not plot then
		return
	end
	if #connections == 0 then
		for name in FADE_FOLDERS do
			local folder = plot:FindFirstChild(name)
			if folder then
				table.insert(connections, folder.DescendantAdded:Connect(function(d)
					if d:IsA("BasePart") then
						d.LocalTransparencyModifier = fadeFor(name)
					end
				end))
			end
		end
	end
	applyAll()
end

-- หลังคาชั่วคราว (เครื่องมือหลังคา): nil = กลับไปใช้ค่าปกติ
function ShopView.SetRoofOverride(value: number?)
	roofOverride = value
	if plot then
		local folder = plot:FindFirstChild("Roofs")
		if folder then
			applyTo(folder)
		end
	end
end

-- ปิดมุมมอง: ทุกอย่างกลับเป็นปกติ
function ShopView.Clear()
	disconnect()
	local old = plot
	wallFade, roofFade, roofOverride = 0, 0, nil
	if old then
		for name in FADE_FOLDERS do
			local folder = old:FindFirstChild(name)
			if folder then
				applyTo(folder)
			end
		end
	end
	plot = nil
end

return ShopView
