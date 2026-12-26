-- NpcLooks: หน้าตาของคน NPC ทั้งเกม (ลูกค้า คนรับของ พนักงาน) ทำจาก avatar จริงของ Roblox
--   ส่วนใหญ่ = คนทั่วไป: ชุดฟรีของ Roblox สลับหัว ผม สีผิว กับชุดข้ามกันไปมา
--   ส่วนน้อย = เพื่อนที่เล่นด้วยกันบ่อย (BuddyService ส่งรายชื่อมา) เต็มตัว หรือหน้าเพื่อนใส่ชุดคนทั่วไป
--   เพื่อนคนหนึ่งมีได้ทีละตัว และโผล่เฉพาะหน้าร้านของคนที่เป็นเพื่อนกัน · ไม่โชว์ชื่อเจ้าของสกินที่ไหน
--
-- ทำต้นแบบไว้ไม่กี่ตัว (PoolSize) แล้ว clone แจก: เครื่องผู้เล่นโหลดเสื้อผ้าแค่ชุดที่อยู่ในกองนี้ มือถือไม่หนัก
-- ค่อย ๆ เปลี่ยนต้นแบบทีละตัวทุก RotateEvery วินาที คนในเมืองเลยไม่ซ้ำเดิมตลอด
-- ดึงสกินไม่ได้เลย (API ล่ม) → Take คืน nil แล้ว NpcKit ใช้ตัวบล็อกธรรมดาแทน

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local CONFIG = CustomerConfig.Looks

local NpcLooks = {}

type Source = { UserId: number, Owner: Player?, Desc: HumanoidDescription } -- UserId 0 = คนทั่วไป (ชุดของ Roblox)
type Cast = { Model: Model, UserIds: { [number]: boolean }, Owner: Player? }

local rng = Random.new()
local house: { Source } = {}
local friends: { [Player]: { Source } } = {}
local cast: { Cast } = {}
local lastUsed: { [Cast]: number } = {}
local uniforms: { [Player]: { [string]: Model } } = {}
local prepare: (Model) -> () = function() end

local HEAD_WEAR = {
	[Enum.AccessoryType.Hair] = true,
	[Enum.AccessoryType.Face] = true,
	[Enum.AccessoryType.Eyebrow] = true,
	[Enum.AccessoryType.Eyelash] = true,
}
local HATS = { [Enum.AccessoryType.Hat] = true }
local COLORS = { "HeadColor", "TorsoColor", "LeftArmColor", "RightArmColor", "LeftLegColor", "RightLegColor" }

local function pick<T>(list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local function shuffle(list)
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

---------------------------------------------------------------------
-- สร้างตัวจาก HumanoidDescription
---------------------------------------------------------------------

-- ตัวใหญ่/สูงผิดปกติเข้าประตูร้านไม่ได้ ย่อให้อยู่ในช่วงคนทั่วไป
local function clampScales(desc: HumanoidDescription)
	desc.HeightScale = math.clamp(desc.HeightScale, 0.9, 1.05)
	desc.WidthScale = math.clamp(desc.WidthScale, 0.7, 1)
	desc.DepthScale = math.clamp(desc.DepthScale, 0.7, 1)
	desc.HeadScale = math.clamp(desc.HeadScale, 0.95, 1)
	desc.BodyTypeScale = math.clamp(desc.BodyTypeScale, 0, 0.3)
end

local function sizeOf(model: Model, name: string): Vector3
	local part = model:FindFirstChild(name)
	return if part and part:IsA("BasePart") then part.Size else Vector3.zero
end

-- บางบอดี้ไม่ใช่รูปคน (วอลรัส รถถัง) เดินในร้านไม่ได้ · strict = พนักงาน ต้องหุ่นปกติ ชุดถึงจะลงตัว
local function fits(model: Model, strict: boolean?): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return false
	end
	local widest = 0
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			widest = math.max(widest, part.Size.X, part.Size.Y, part.Size.Z)
		end
	end
	local hip = humanoid.HipHeight
	if widest > 3.4 or hip < 0.9 or hip > 3.6 then
		return false
	end
	if strict then
		local torso, arm = sizeOf(model, "UpperTorso"), sizeOf(model, "LeftUpperArm")
		return hip >= 1.6 and torso.X >= 0.9 and torso.X <= 2.4 and arm.X <= 1.3 and arm.Z <= 1.5
	end
	return true
end

local function build(desc: HumanoidDescription, strict: boolean?): Model?
	clampScales(desc)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescriptionAsync(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		return nil
	end
	if not fits(model, strict) then
		model:Destroy()
		return nil
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BaseScript") or d:IsA("Sound") or d:IsA("ParticleEmitter") or d:IsA("Light") or d:IsA("Trail") or d:IsA("Beam") then
			d:Destroy()
		elseif d:IsA("Accessory") then
			-- ปีก ดาบ หรือของยักษ์ บังทั้งร้าน
			local handle = d:FindFirstChildWhichIsA("BasePart")
			if handle and not handle:FindFirstChildOfClass("WrapLayer") and math.max(handle.Size.X, handle.Size.Y, handle.Size.Z) > CONFIG.MaxAccessory then
				d:Destroy()
			end
		end
	end
	prepare(model)
	return model
end

---------------------------------------------------------------------
-- แหล่งสกิน
---------------------------------------------------------------------

local function fetch(userId: number, owner: Player?): Source?
	local ok, desc = pcall(function()
		return Players:GetHumanoidDescriptionFromUserIdAsync(userId)
	end)
	return if ok and desc then { UserId = userId, Owner = owner, Desc = desc } else nil
end

-- เพื่อนของเจ้าของร้านคนนี้มีใครบ้าง (เรียกซ้ำได้ โหลดเฉพาะคนใหม่) · yield
function NpcLooks.SetFriends(player: Player, userIds: { number })
	local old = friends[player]
	local kept: { [number]: Source } = {}
	for _, source in old or {} do
		kept[source.UserId] = source
	end
	local list: { Source } = {}
	for _, userId in userIds do
		local source = kept[userId]
		if not source then
			source = fetch(userId, player)
			task.wait(0.3) -- ไม่ยิงรัว
		end
		if source then
			table.insert(list, source)
		end
	end
	if player.Parent then
		friends[player] = list
	end
end

local function loadHouse()
	local ids = table.clone(CONFIG.HouseOutfits)
	shuffle(ids)
	for _, id in ids do
		local ok, desc = pcall(function()
			return Players:GetHumanoidDescriptionFromOutfitIdAsync(id)
		end)
		if ok and desc then
			table.insert(house, { UserId = 0, Desc = desc })
		end
		task.wait(0.2)
	end
end

-- เพื่อนที่ยังไม่มีตัวเดินอยู่ (สุ่มผู้เล่นก่อนค่อยสุ่มเพื่อน คนที่เพื่อนเยอะจะได้ไม่กินที่คนอื่น)
local function freeFriend(): Source?
	local walking = {}
	for _, item in cast do
		for id in item.UserIds do
			walking[id] = true
		end
	end
	local owners = {}
	for _, list in friends do
		local free = {}
		for _, source in list do
			if not walking[source.UserId] then
				table.insert(free, source)
			end
		end
		if #free > 0 then
			table.insert(owners, free)
		end
	end
	return if #owners > 0 then pick(pick(owners)) else nil
end

---------------------------------------------------------------------
-- กองต้นแบบลูกค้า
---------------------------------------------------------------------

-- ชุดกับตัวของ body + หัว ผม สีผิวของ face
local function mix(body: Source, face: Source): HumanoidDescription
	local desc = body.Desc:Clone()
	desc.Head = face.Desc.Head
	desc.Face = face.Desc.Face
	for _, name in COLORS do
		(desc :: any)[name] = (face.Desc :: any)[name]
	end
	local wear = {}
	for _, item in body.Desc:GetAccessories(true) do
		if not HEAD_WEAR[item.AccessoryType] and not HATS[item.AccessoryType] then
			table.insert(wear, item)
		end
	end
	for _, item in face.Desc:GetAccessories(true) do
		if HEAD_WEAR[item.AccessoryType] or HATS[item.AccessoryType] then
			table.insert(wear, item)
		end
	end
	desc:SetAccessories(wear, true)
	return desc
end

local function newCast(): Cast?
	if #house == 0 then
		return nil
	end
	local friend = if rng:NextNumber() < CONFIG.FriendShare then freeFriend() else nil
	local body, face = friend or pick(house), friend or pick(house)
	if friend and rng:NextNumber() < CONFIG.MixShare then
		body = pick(house) -- หน้าเพื่อน ใส่ชุดคนทั่วไป
	end
	local ok, desc = pcall(function()
		return if body ~= face then mix(body, face) else body.Desc:Clone()
	end)
	local model = if ok then build(desc) else nil
	if not model then
		return nil
	end
	return { Model = model, UserIds = if friend then { [friend.UserId] = true } else {}, Owner = friend and friend.Owner }
end

local function retire(index: number)
	local old = table.remove(cast, index)
	if old then
		lastUsed[old] = nil
		old.Model:Destroy()
	end
end

-- หยิบคนไปใช้ 1 คน (clone แล้ว) ไม่เอาเพื่อนของคนอื่น · เลือกคนที่ไม่ได้ออกมานานสุดในกลุ่มที่สุ่มได้
function NpcLooks.Take(ownerUserId: number?): Model?
	local best: Cast? = nil
	for _ = 1, 5 do
		local candidate = if #cast > 0 then pick(cast) else nil
		if candidate and (not candidate.Owner or candidate.Owner.UserId == ownerUserId) then
			if not best or (lastUsed[candidate] or 0) < (lastUsed[best] or 0) then
				best = candidate
			end
		end
	end
	if not best then
		return nil
	end
	lastUsed[best] = os.clock()
	return best.Model:Clone()
end

---------------------------------------------------------------------
-- พนักงาน: เพื่อนที่เล่นกับเจ้าของร้านบ่อย ถ้าไม่มีก็คนทั่วไป ใส่ยูนิฟอร์มประจำตำแหน่ง (StaffConfig.Roles[].Uniform)
---------------------------------------------------------------------

local function paint(model: Model, uniform)
	for _, accessory in model:GetChildren() do
		if accessory:IsA("Accessory") then
			for _, item in uniform.Wear do
				if item.Tint and accessory.AccessoryType == (Enum.AccessoryType :: any)[item.Type] then
					local surface = accessory:FindFirstChildWhichIsA("SurfaceAppearance", true)
					if surface then
						surface.Color = item.Tint
					end
				end
			end
		end
	end
end

local function dressUp(source: Source, uniform): Model?
	local ok, desc = pcall(function()
		local desc = source.Desc:Clone()
		desc.Shirt = 0
		desc.Pants = uniform.Pants or 0
		desc.GraphicTShirt = 0
		local wear = {}
		for _, item in source.Desc:GetAccessories(true) do
			if HEAD_WEAR[item.AccessoryType] and not (uniform.Helmet and item.AccessoryType == Enum.AccessoryType.Hair) then
				table.insert(wear, item)
			end
		end
		for order, item in uniform.Wear do
			table.insert(wear, {
				AssetId = item.Id,
				AccessoryType = (Enum.AccessoryType :: any)[item.Type],
				IsLayered = true,
				Order = order,
				Puffiness = 0.5,
			})
		end
		desc:SetAccessories(wear, true)
		return desc
	end)
	local model = if ok then build(desc, true) else nil
	if model then
		paint(model, uniform)
	end
	return model
end

-- yield ได้ (โหลดชุดครั้งแรก) · คนเดิมตลอดจนกว่าเจ้าของจะออกเกม
function NpcLooks.Staff(owner: Player, roleId: string, uniform): Model?
	local mine = uniforms[owner]
	if not mine then
		mine = {}
		uniforms[owner] = mine
	end
	if mine[roleId] then
		return mine[roleId]:Clone()
	end
	-- เพิ่งเข้าเกม: รอรายชื่อเพื่อนกับชุดคนทั่วไปมาแป๊บหนึ่ง
	local deadline = os.clock() + CONFIG.StaffWait
	while os.clock() < deadline and owner.Parent and (not friends[owner] or #house < 6) do
		task.wait(0.25)
	end
	local choices: { Source } = table.clone(friends[owner] or {})
	shuffle(choices)
	local spare = table.clone(house)
	shuffle(spare)
	table.move(spare, 1, #spare, #choices + 1, choices)
	-- ตำแหน่งอื่นใช้หน้าไหนไปแล้ว ข้าม
	local taken = {}
	for _, model in mine do
		taken[model:GetAttribute("LookId")] = true
	end
	local tries = 0
	for _, source in choices do
		local id = if source.UserId ~= 0 then tostring(source.UserId) else tostring(source.Desc.Torso) .. ":" .. tostring(source.Desc.Head)
		if not taken[id] then
			tries += 1
			local model = dressUp(source, uniform)
			if uniforms[owner] ~= mine then
				if model then
					model:Destroy()
				end
				return nil -- เจ้าของออกเกมระหว่างโหลด
			end
			if model then
				model:SetAttribute("LookId", id)
				mine[roleId] = model
				local copy = model:Clone()
				copy:SetAttribute("LookId", nil)
				return copy
			end
			if tries >= 6 then
				break
			end
		end
	end
	return nil
end

-- คนทำงานในเมือง (สถานี ร้านรถ ร้านซัก ร้านเย็บ): คนทั่วไป ใส่ยูนิฟอร์มของที่นั่น · yield
function NpcLooks.Worker(uniform): Model?
	for _ = 1, 4 do
		local model = if #house > 0 then dressUp(pick(house), uniform) else nil
		if model then
			return model
		end
	end
	return nil
end

-- มีคนในกองกี่ตัวแล้ว (รอให้พอก่อนค่อยเอาไปวางเป็นคนประจำที่)
function NpcLooks.Count(): number
	return #cast
end

---------------------------------------------------------------------
-- Init
---------------------------------------------------------------------

local started = false

-- setup(model) = ใส่ collision group / ป้ายบนหัว ให้ต้นแบบทุกตัว (NpcKit)
function NpcLooks.Init(setup: (Model) -> ())
	if started then
		return
	end
	started = true
	prepare = setup

	Players.PlayerRemoving:Connect(function(player)
		friends[player] = nil
		for _, model in uniforms[player] or {} do
			model:Destroy()
		end
		uniforms[player] = nil
		-- เพื่อนของคนที่ออกไปแล้วไม่ต้องอยู่ต่อ (เหลือไว้ให้พอมีคนเดินระหว่างทำตัวใหม่)
		for index = #cast, 1, -1 do
			if cast[index].Owner == player and #cast > 4 then
				retire(index)
			end
		end
	end)

	task.spawn(loadHouse)
	task.spawn(function()
		local rotateAt = os.clock() + CONFIG.RotateEvery
		while true do
			task.wait(0.5)
			local full = #cast >= CONFIG.PoolSize
			if (not full or os.clock() >= rotateAt) and #Players:GetPlayers() > 0 then
				local made = newCast()
				if made then
					table.insert(cast, made)
					if full then
						rotateAt = os.clock() + CONFIG.RotateEvery
						retire(1)
					end
				end
			end
		end
	end)
end

return NpcLooks
