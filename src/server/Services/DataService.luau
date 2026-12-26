-- DataService: โหลด/บันทึกข้อมูลผู้เล่น + ระบบเงิน (server เท่านั้น)
--
-- ทำอะไรให้บ้าง
--   * โหลดข้อมูลตอนเข้าเกม, autosave ทุก N วินาที, เซฟตอนออก และตอนเซิร์ฟปิด (BindToClose)
--   * Session lock: ถ้าผู้เล่นย้ายเซิร์ฟเร็ว ๆ เซิร์ฟใหม่จะรอให้เซิร์ฟเก่าเซฟเสร็จก่อน
--     กันปัญหาข้อมูลเก่าเขียนทับข้อมูลใหม่ / ของเบิ้ล (สำคัญมากเมื่อมีระบบเทรดใน Phase 3)
--   * ถ้าเทสใน Studio แล้วยังไม่ได้เปิด API Services จะใช้ที่เก็บในหน่วยความจำแทน (ข้อมูลไม่ถูกเซฟ)
--
-- ระบบอื่นต้องแก้เงินผ่าน AddMoney / TrySpend เท่านั้น ห้ามแก้ leaderstats ตรง ๆ

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local BuildConfig = require(ReplicatedStorage.Shared.Config.BuildConfig)

local DATA_CONFIG = GameConfig.Data
local CURRENT_VERSION = 1

local DataService = {}

type Profile = {
	Data: { [string]: any },
	MoneyValue: IntValue?,
}

local store -- GlobalDataStore จริง หรือ mock
local usingMock = false
local profiles: { [Player]: Profile } = {}
local leftDuringLoad: { [Player]: boolean } = {}
local activeSaves = 0

local profileLoadedEvent = Instance.new("BindableEvent")
-- ระบบอื่น connect ได้: DataService.ProfileLoaded:Connect(function(player) ... end)
DataService.ProfileLoaded = profileLoadedEvent.Event

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function deepCopy<T>(value: T): T
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in value :: any do
		copy[k] = deepCopy(v)
	end
	return copy :: any
end

-- ข้อมูลเริ่มต้นของผู้เล่นใหม่ เพิ่ม field ใหม่ตรงนี้แล้ว reconcile จะเติมให้ผู้เล่นเก่าอัตโนมัติ
local function newTemplate()
	return {
		Version = CURRENT_VERSION,
		Money = GameConfig.StartingMoney,
		LastPlotId = 0, -- แปลงร้านที่เลือกครั้งล่าสุด (หน้าเมนูเลือกไว้ให้ก่อน) 0 = ยังไม่เคยเลือก
		Settings = { -- ตั้งค่าเสียงของผู้เล่น (client ส่งมาทาง Remotes.SaveSettings) จำข้ามเซิร์ฟ
			SfxOn = true,
			MusicOn = true,
			MusicVolume = 0.5,
		},
		PendingSacks = {}, -- กระสอบที่เก็บในร้านแต่ยังไม่เปิด: { {Id, TypeId, F = furnitureId ที่เก็บ, I = ช่อง}, ... }
		Cargo = {}, -- กระสอบที่ซื้อแล้วแต่ยังไม่ถึงร้าน (บนหลัง / บนซาเล้ง): { {Id, TypeId}, ... }
		SkipTickets = 0, -- สิทธิ์ข้ามฉากเปิดกระสอบที่ซื้อแล้วยังไม่ได้ใช้ (PurchaseService)
		Receipts = {}, -- รหัสใบเสร็จ Robux ล่าสุดที่ให้ของไปแล้ว กันให้ซ้ำ (PurchaseService)
		Pity = {}, -- [sackTypeId] = เปิดติดกันกี่ใบแล้วที่ไม่เจอ Rare ขึ้นไป
		Land = {}, -- ช่องที่ดินที่เป็นเจ้าของ: ["cx,cz"] = { F = แบบพื้น } (ดู BuildService)
		Walls = {}, -- ผนัง/ประตู/หน้าต่าง: ["h:i,j" | "v:i,j"] = { K = ชนิด, S = แบบ, C = สี?, Free? }
		Roofs = {}, -- หลังคา: ["cx,cz"] = { S = แบบ, C = สี? }
		Furniture = {}, -- ของตกแต่งที่วางในร้าน: [furnitureId] = { Type, X, Z, Rot } หรือ { Type, Wall, Side, U, V } (เทียบกับแปลง)
		StarterGiven = false, -- ได้ร้านเริ่มต้น (ที่ดิน + ห้อง + ของเริ่มต้น) ไปแล้วหรือยัง
		Washing = {}, -- เสื้อที่อยู่ในเครื่องซักผ้า: [furnitureId | "city"] = { Shirts, EndsAt, Duration, Kind }
		Displayed = {}, -- เสื้อที่แขวนขาย: ["ช่อง"] = { ShirtId, Price } (key เป็น string เพราะ DataStore ไม่ชอบ array โหว่)
		Shirts = {}, -- [shirtId] = ShirtData (Phase 1 ข้อ 5) เก็บ trueValue ได้เพราะ DataStore อยู่ฝั่ง server
		Service = CustomerConfig.Score.ServiceStart, -- คะแนนบริการของร้าน 0..1 (ShopScoreService)
		BestStars = 1, -- ดาวสูงสุดที่ร้านเคยได้
		Staff = {}, -- พนักงานที่จ้างแล้ว: [roleId] = { Level, Off = true ตอนให้พัก, Spot = { X, Z } ที่ยืนที่เจ้าของเลือก (พิกัดแปลง) }
		StaffSettings = {}, -- คำสั่งของพนักงานแต่ละคน: [roleId] = { [คำสั่ง] = ตัวเลือก } ไม่มี = ค่าเริ่มต้น (อ่านผ่าน StaffConfig.Order)
		Ad = { Id = "", EndsAt = 0 }, -- โฆษณาที่ซื้อไว้ (os.time)
		RushStored = 0, -- ช่วงคนแห่ที่ได้มาแต่ยังไม่เริ่ม
		Vehicles = {}, -- [vehicleId] = true
		Vehicle = "Saleng", -- รถที่ใช้อยู่ (VehicleConfig)
		Deliveries = {}, -- ออเดอร์ที่รับไปส่งอยู่: { { Order, Shirt }, ... } เสื้อย้ายออกจาก Shirts ชั่วคราว
		Collection = {}, -- [templateId] = true
		Album = {}, -- [templateId] = { Fine = true?, Gold = true? } ช่องสภาพดีกับช่องป้ายทอง (ช่องธรรมดาดูที่ Collection)
		Rewards = {}, -- [furnitureId] = true ของรางวัลที่ปลดจากอัลบั้ม วางในร้านได้ฟรี
		Daily = { Day = 0, Tasks = {}, Streak = 0, LastDone = 0 }, -- ภารกิจรายวัน (DailyService)
		Tutorial = { Did = {}, Done = false, Sack = false, Hints = {} }, -- ขั้นที่ทำแล้ว / จบหรือข้าม / ได้กระสอบฟรีแล้ว / คำแนะนำที่เคยเห็นแล้ว (TutorialService)
		OpenedTypes = {}, -- [sackTypeId] = true กระสอบแบบที่เคยเปิด
		Buddies = {}, -- เพื่อนที่เล่นด้วยกัน: ["userId"] = { M = นาทีรวม, T = os.time ล่าสุด } (BuddyService)
		FirstSeen = 0, -- os.time ที่เข้าเกมครั้งแรก (0 = ผู้เล่นรุ่นก่อนมีช่องนี้) MetricsService ใช้นับคนกลับมาเล่น
		LastDay = "", -- วันล่าสุดที่เข้าเล่น (YYYY-MM-DD เวลาไทย)
		Stats = {
			TotalEarned = 0,
			SacksOpened = 0,
			ShirtsSold = 0,
			Delivered = 0,
			Likes = 0,
			PlayTime = 0, -- วินาที
		},
	}
end

-- ร้านเริ่มต้น ให้ครั้งเดียวตอนเริ่มเกม: ลานหน้าร้าน + เพิงเก่า (BuildConfig.Starter*) + ของเริ่มต้น (Furniture.Starter)
-- ของพวกนี้ได้ฟรี (Free) ทุบ/เก็บแล้วไม่ได้เงินคืน
local function giveStarterShop(data: { [string]: any })
	if data.StarterGiven then
		return
	end
	data.StarterGiven = true
	for key, floor in BuildConfig.StarterFloors do
		data.Land[key] = { F = floor.S, C = floor.C }
	end
	for key, wall in BuildConfig.StarterWalls do
		data.Walls[key] = { K = wall.K, S = wall.S, C = wall.C, Free = true }
	end
	for key, roof in BuildConfig.StarterRoofs do
		data.Roofs[key] = { S = roof.S, C = roof.C, Free = true }
	end
	for _, item in Furniture.Starter do
		if data.Furniture[item.Key] == nil then
			data.Furniture[item.Key] = { Type = item.Type, X = item.X, Z = item.Z, Rot = item.Rot, Free = true }
		end
	end
end

-- เติม key ที่ขาดจาก template (ไม่ลบ/ไม่ทับของเดิม)
local function reconcile(data: { [any]: any }, template: { [any]: any })
	for key, defaultValue in template do
		if data[key] == nil then
			data[key] = deepCopy(defaultValue)
		elseif type(defaultValue) == "table" and type(data[key]) == "table" then
			reconcile(data[key], defaultValue)
		end
	end
end

local function isValidAmount(amount: any): boolean
	return type(amount) == "number"
		and amount == amount -- ไม่ใช่ NaN
		and amount > 0
		and amount < math.huge
		and amount % 1 == 0 -- จำนวนเต็มเท่านั้น
end

local function keyFor(player: Player): string
	return "Player_" .. player.UserId
end

local function createMockStore()
	local memory = {}
	return {
		UpdateAsync = function(_self, key: string, transform: (any) -> any)
			local result = transform(deepCopy(memory[key]))
			if result ~= nil then
				memory[key] = deepCopy(result)
			end
			return result
		end,
	}
end

local function setupStore()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(DATA_CONFIG.StoreName)
	end)

	if ok and RunService:IsStudio() then
		-- ใน Studio ทดลองอ่านดูก่อนว่าเปิด API access ไว้หรือยัง
		local probeOk, probeErr = pcall(function()
			result:GetAsync("__studio_probe")
		end)
		if not probeOk then
			ok = false
			result = probeErr
		end
	end

	if ok then
		store = result
	else
		store = createMockStore()
		usingMock = true
		warn(
			"[DataService] ใช้ DataStore ไม่ได้ -> ใช้ที่เก็บชั่วคราว (ข้อมูลจะไม่ถูกเซฟ). "
				.. "ถ้าอยากเซฟจริงใน Studio: Publish เกม แล้วเปิด Game Settings > Security > Enable Studio Access to API Services. Error: "
				.. tostring(result)
		)
	end
end

---------------------------------------------------------------------
-- Load / Save
---------------------------------------------------------------------

local function loadData(player: Player): { [string]: any }?
	local key = keyFor(player)

	for attempt = 1, DATA_CONFIG.LoadRetries do
		local lockedByOther = false

		local ok, result = pcall(function()
			return store:UpdateAsync(key, function(old)
				lockedByOther = false -- transform อาจถูกเรียกซ้ำ ต้อง reset ทุกครั้ง
				local data = old or newTemplate()
				local lock = data.SessionLock
				if lock and lock.JobId ~= game.JobId and os.time() - lock.Time < DATA_CONFIG.SessionLockTimeout then
					lockedByOther = true
					return nil -- ยกเลิกการเขียน
				end
				data.SessionLock = { JobId = game.JobId, Time = os.time() }
				return data
			end)
		end)

		if ok and result and not lockedByOther then
			reconcile(result, newTemplate())
			giveStarterShop(result)
			result.Version = CURRENT_VERSION
			return result
		end

		if not ok then
			warn(("[DataService] โหลดข้อมูล %s ล้มเหลว (ครั้งที่ %d): %s"):format(player.Name, attempt, tostring(result)))
		elseif lockedByOther then
			warn(("[DataService] ข้อมูล %s ยังถูกเซิร์ฟเวอร์อื่นใช้อยู่ รอสักครู่... (ครั้งที่ %d)"):format(player.Name, attempt))
		end

		if player.Parent == nil then
			return nil
		end
		task.wait(DATA_CONFIG.RetryDelay)
	end

	return nil
end

-- คืน ok = ไม่มี error, wrote = ข้อมูลลง DataStore จริง (false ถ้าเซิร์ฟเวอร์อื่นยึดข้อมูลไปแล้ว)
local function saveData(player: Player, profile: Profile, release: boolean): (boolean, boolean)
	local key = keyFor(player)
	local wrote = false
	local ok, err = pcall(function()
		wrote = store:UpdateAsync(key, function(old)
			if not release and profiles[player] ~= profile then
				return nil -- ออกจากเกมไปแล้ว ปล่อยให้รอบเซฟตอนออกเขียน ไม่งั้นจะล็อกข้อมูลค้าง
			end
			if old and old.SessionLock and old.SessionLock.JobId ~= game.JobId then
				-- เซิร์ฟเวอร์อื่นยึดข้อมูลไปแล้ว (เช่น lock เราหมดอายุ) ห้ามเขียนทับของเขา
				return nil
			end
			profile.Data.SessionLock = if release then nil else { JobId = game.JobId, Time = os.time() }
			return profile.Data
		end) ~= nil
	end)
	if not ok then
		warn(("[DataService] เซฟข้อมูล %s ล้มเหลว: %s"):format(player.Name, tostring(err)))
	end
	return ok, wrote
end

local function saveWithRetry(player: Player, profile: Profile, release: boolean)
	activeSaves += 1
	for _ = 1, 3 do
		if saveData(player, profile, release) then
			break
		end
		task.wait(2)
	end
	activeSaves -= 1
end

---------------------------------------------------------------------
-- Money sync (leaderstats + attribute ให้ client อ่าน)
---------------------------------------------------------------------

local function syncMoney(player: Player, profile: Profile)
	local money = profile.Data.Money
	if profile.MoneyValue then
		profile.MoneyValue.Value = money
	end
	player:SetAttribute("Money", money)
end

---------------------------------------------------------------------
-- Player lifecycle
---------------------------------------------------------------------

local function onPlayerAdded(player: Player)
	local data = loadData(player)

	-- ผู้เล่นออกไปแล้วระหว่างรอโหลด -> ปล่อย lock ทันที
	if leftDuringLoad[player] or player.Parent == nil then
		leftDuringLoad[player] = nil
		if data then
			saveWithRetry(player, { Data = data }, true)
		end
		return
	end

	if not data then
		player:Kick("โหลดข้อมูลไม่สำเร็จ กรุณาเข้าเกมใหม่อีกครั้ง (Data failed to load, please rejoin)")
		return
	end

	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local moneyValue = Instance.new("IntValue")
	moneyValue.Name = "Money"
	moneyValue.Parent = leaderstats
	leaderstats.Parent = player

	local profile: Profile = { Data = data, MoneyValue = moneyValue }
	profiles[player] = profile
	syncMoney(player, profile)
	player:SetAttribute("LastPlotId", data.LastPlotId)
	player:SetAttribute("SfxOn", data.Settings.SfxOn)
	player:SetAttribute("MusicOn", data.Settings.MusicOn)
	player:SetAttribute("MusicVolume", data.Settings.MusicVolume)
	player:SetAttribute("DataLoaded", true)

	profileLoadedEvent:Fire(player)
end

-- เรียกทันที (ไม่รอ) ตอนผู้เล่นออก ก่อนข้อมูลถูกตัดออกไปเซฟ: callback(player, data)
local releaseCallbacks: { (Player, any) -> () } = {}
function DataService:OnRelease(callback: (Player, any) -> ())
	table.insert(releaseCallbacks, callback)
end

local function onPlayerRemoving(player: Player)
	local profile = profiles[player]
	if not profile then
		leftDuringLoad[player] = true
		return
	end
	for _, callback in releaseCallbacks do
		local ok, err = pcall(callback, player, profile.Data)
		if not ok then
			warn("[DataService] OnRelease: " .. tostring(err))
		end
	end
	profiles[player] = nil -- ตัดออกก่อน ระบบอื่นจะได้แก้ข้อมูลไม่ได้ระหว่างเซฟ
	saveWithRetry(player, profile, true)
end

---------------------------------------------------------------------
-- Public API
---------------------------------------------------------------------

-- คืนตารางข้อมูลจริง (แก้ได้ แต่ระวัง) หรือ nil ถ้ายังโหลดไม่เสร็จ
-- เงินขยับ (player, จำนวน + / -, ยอดหลังขยับ, reason)
local moneyMoved = Instance.new("BindableEvent")
DataService.MoneyMoved = moneyMoved.Event

function DataService:GetData(player: Player): { [string]: any }?
	local profile = profiles[player]
	return profile and profile.Data
end

-- เซฟเดี๋ยวนี้แล้วรอผล คืน true เมื่อข้อมูลลง DataStore จริง (ใช้กับของที่ซื้อด้วย Robux)
function DataService:SaveNow(player: Player): boolean
	local profile = profiles[player]
	if not profile then
		return false
	end
	local ok, wrote = saveData(player, profile, false)
	return ok and wrote
end

-- ใช้ที่เก็บชั่วคราวอยู่ไหม (Studio ที่ยังไม่เปิดสิทธิ์ DataStore)
function DataService:IsMock(): boolean
	return usingMock
end

function DataService:IsLoaded(player: Player): boolean
	return profiles[player] ~= nil
end

-- รอจนโหลดเสร็จ คืน data หรือ nil ถ้าหมดเวลา/ผู้เล่นออก
function DataService:WaitForData(player: Player, timeout: number?): { [string]: any }?
	local deadline = os.clock() + (timeout or 30)
	while not profiles[player] and player.Parent ~= nil and os.clock() < deadline do
		task.wait(0.1)
	end
	return self:GetData(player)
end

function DataService:GetMoney(player: Player): number?
	local profile = profiles[player]
	return profile and profile.Data.Money
end

-- เงินที่ได้คืนจากของที่ซื้อไปแล้ว / แอดมินให้ ไม่นับเป็นรายได้ (ไม่งั้นซื้อ ขายคืน วนไปก็ขึ้นอันดับได้)
local REFUNDS = { SellFurniture = true, SellWall = true, SellRoof = true, BuildWallRefund = true, Admin = true }

-- เพิ่มเงิน (เช่น ขายเสื้อได้) คืน true ถ้าสำเร็จ
function DataService:AddMoney(player: Player, amount: number, reason: string?): boolean
	local profile = profiles[player]
	if not profile or not isValidAmount(amount) then
		return false
	end
	profile.Data.Money += amount
	if not REFUNDS[reason or ""] then
		profile.Data.Stats.TotalEarned += amount
	end
	syncMoney(player, profile)
	moneyMoved:Fire(player, amount, profile.Data.Money, reason or "Other")
	return true
end

-- ตั้งเงินตรง ๆ (ใช้กับบัญชีทดสอบเท่านั้น ไม่นับเป็นรายได้ใน Stats)
function DataService:SetMoney(player: Player, amount: number): boolean
	local profile = profiles[player]
	if not profile or type(amount) ~= "number" or amount < 0 or amount % 1 ~= 0 then
		return false
	end
	profile.Data.Money = amount
	syncMoney(player, profile)
	return true
end

-- หักเงินถ้าพอ (เช่น ซื้อกระสอบ) คืน true ถ้าหักสำเร็จ
-- ทำงานแบบ atomic บน server: ไม่มี yield ระหว่างเช็คกับหัก จึงกดซื้อรัว ๆ ก็ติดลบไม่ได้
function DataService:TrySpend(player: Player, amount: number, reason: string?): boolean
	local profile = profiles[player]
	if not profile or not isValidAmount(amount) then
		return false
	end
	if profile.Data.Money < amount then
		return false
	end
	profile.Data.Money -= amount
	syncMoney(player, profile)
	moneyMoved:Fire(player, -amount, profile.Data.Money, reason or "Other")
	return true
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

function DataService:Init()
	setupStore()
end

-- ตั้งค่าเสียงจาก client: { MusicOn = boolean, MusicVolume = 0..1 } (ตรวจชนิดก่อนเก็บ ส่งรัว ๆ ได้แค่ทุก 0.5 วิ)
local lastSettingsSave: { [Player]: number } = {}
local function onSaveSettings(player: Player, payload: any)
	local profile = profiles[player]
	if not profile or type(payload) ~= "table" then
		return
	end
	local now = os.clock()
	if now - (lastSettingsSave[player] or 0) < 0.5 then
		return
	end
	lastSettingsSave[player] = now
	local settings = profile.Data.Settings
	if type(payload.MusicOn) == "boolean" then
		settings.MusicOn = payload.MusicOn
	end
	if type(payload.SfxOn) == "boolean" then
		settings.SfxOn = payload.SfxOn
	end
	local volume = payload.MusicVolume
	if type(volume) == "number" and volume == volume then
		settings.MusicVolume = math.clamp(math.floor(volume * 100 + 0.5) / 100, 0, 1)
	end
	player:SetAttribute("SfxOn", settings.SfxOn)
	player:SetAttribute("MusicOn", settings.MusicOn)
	player:SetAttribute("MusicVolume", settings.MusicVolume)
end

function DataService:Start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local saveSettings = remotes:FindFirstChild("SaveSettings")
	if not saveSettings then
		-- ปกติ Rojo สร้างให้ (default.project.json) อันนี้กันไว้ตอนยังไม่ได้ sync
		saveSettings = Instance.new("RemoteEvent")
		saveSettings.Name = "SaveSettings"
		saveSettings.Parent = remotes
	end
	(saveSettings :: RemoteEvent).OnServerEvent:Connect(onSaveSettings)
	Players.PlayerRemoving:Connect(function(player)
		lastSettingsSave[player] = nil
	end)

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	-- Autosave
	task.spawn(function()
		while true do
			task.wait(DATA_CONFIG.AutosaveInterval)
			for player, profile in profiles do
				task.spawn(saveWithRetry, player, profile, false)
			end
		end
	end)

	-- เซิร์ฟเวอร์ปิด: เซฟทุกคนแล้วรอให้เสร็จ (Roblox ให้เวลาสูงสุด ~30 วินาที)
	game:BindToClose(function()
		if usingMock then
			return
		end
		for player, profile in profiles do
			profiles[player] = nil
			task.spawn(saveWithRetry, player, profile, true)
		end
		local deadline = os.clock() + 25
		while activeSaves > 0 and os.clock() < deadline do
			task.wait(0.5)
		end
	end)
end

return DataService
