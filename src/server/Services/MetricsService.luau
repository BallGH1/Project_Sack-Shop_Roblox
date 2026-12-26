-- MetricsService: นับสถิติรายวันของทั้งเกม ไว้ดูในหน้าหลังบ้าน (AdminService)
--   แต่ละเซิร์ฟนับใส่ตัวแปรก่อน แล้วรวมเข้า DataStore "AdminMetrics_v1" ทุก 2 นาที (key = "d:YYYY-MM-DD" เวลาไทย)
--   ใน Studio ที่ยังไม่เปิดสิทธิ์ DataStore จะนับแค่ในเซิร์ฟนี้ (หายตอนปิด)
--   ไม่เก็บชื่อหรือข้อมูลส่วนตัว เก็บแค่ตัวเลขรวม
--
-- ชื่อตัวนับ
--   Joins เข้าเกม (ครั้ง) · Players คนไม่ซ้ำในวันนั้น · New คนใหม่ · D1 / D7 คนใหม่เมื่อวาน / 7 วันก่อนที่กลับมา
--   Tut:Start, Tut:<ขั้น>, Tut:Done, Tut:Skip ทูทอเรียล
--   Quit:<ขั้น> ตอนออกเกมอยู่ขั้นไหน (ดู TutorialService:StageOf)
--   Len:<ช่วง> เล่นนานเท่าไหร่ต่อครั้ง · Minutes นาทีรวม
--   Sold ขายได้ (ตัว) · SoldBaht · Delivered · Opened · Sack:<แบบ> ซื้อกระสอบ · Spent เงินที่ใช้
--   Max:Server คนในเซิร์ฟเดียวสูงสุด

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")

local DataService = require(script.Parent.DataService)
local TutorialService = require(script.Parent.TutorialService)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)

local MetricsService = {}

local STORE_NAME = "AdminMetrics_v1"
local FLUSH_EVERY = 120
local CACHE_TIME = 60
local DAY = 86400
local TZ = 7 * 3600

local LENGTHS = { { 2, "0-2" }, { 5, "2-5" }, { 15, "5-15" }, { 30, "15-30" }, { 60, "30-60" }, { math.huge, "60+" } }
MetricsService.Lengths = LENGTHS

local store: DataStore? = nil
local memory: { [string]: { [string]: number } } = {} -- ใช้แทน DataStore ตอนเทสใน Studio
local pending: { [string]: { [string]: number } } = {}
local cache: { [string]: { At: number, Counts: { [string]: number } } } = {}
local joinedAt: { [Player]: number } = {}

function MetricsService.DayKey(time: number?): string
	return os.date("!%Y-%m-%d", (time or os.time()) + TZ) :: string
end

local function add(name: string, amount: number?)
	local day = MetricsService.DayKey()
	local bucket = pending[day]
	if not bucket then
		bucket = {}
		pending[day] = bucket
	end
	bucket[name] = (bucket[name] or 0) + (amount or 1)
end

local function setMax(name: string, value: number)
	local day = MetricsService.DayKey()
	pending[day] = pending[day] or {}
	pending[day][name] = math.max(pending[day][name] or 0, value)
end

local function merge(into: { [string]: number }, from: { [string]: number })
	for name, value in from do
		if name:sub(1, 4) == "Max:" then
			into[name] = math.max(into[name] or 0, value)
		else
			into[name] = (into[name] or 0) + value
		end
	end
end

local function flush()
	local batch = pending
	pending = {}
	for day, counts in batch do
		if store then
			local ok, err = pcall(function()
				(store :: DataStore):UpdateAsync("d:" .. day, function(old)
					local total = type(old) == "table" and old or {}
					merge(total, counts)
					return total
				end)
			end)
			if not ok then
				warn("[MetricsService] เซฟสถิติไม่ได้ จะลองใหม่รอบหน้า: " .. tostring(err))
				pending[day] = pending[day] or {}
				merge(pending[day], counts)
			end
		else
			memory[day] = memory[day] or {}
			merge(memory[day], counts)
		end
		cache[day] = nil
	end
end

---------------------------------------------------------------------
-- อ่าน (หน้าหลังบ้าน)
---------------------------------------------------------------------

local function readDay(day: string): { [string]: number }
	local counts: { [string]: number } = {}
	if store then
		local hit = cache[day]
		if hit and os.clock() - hit.At < CACHE_TIME then
			merge(counts, hit.Counts)
		else
			local ok, result = pcall(function()
				return (store :: DataStore):GetAsync("d:" .. day)
			end)
			local saved = if ok and type(result) == "table" then result else {}
			cache[day] = { At = os.clock(), Counts = saved }
			merge(counts, saved)
		end
	else
		merge(counts, memory[day] or {})
	end
	merge(counts, pending[day] or {}) -- ที่ยังไม่ได้ส่งของเซิร์ฟนี้
	return counts
end

-- คืนสถิติย้อนหลัง days วัน (เก่า → ใหม่) { { Day = "2026-12-21", Counts = {...} }, ... }
function MetricsService:Read(days: number)
	local result = {}
	local now = os.time()
	for i = days - 1, 0, -1 do
		local day = MetricsService.DayKey(now - i * DAY)
		table.insert(result, { Day = day, Counts = readDay(day) })
	end
	return result
end

function MetricsService:IsLive(): boolean
	return store ~= nil
end

---------------------------------------------------------------------
-- นับ
---------------------------------------------------------------------

local function onLoaded(player: Player)
	local data = DataService:GetData(player)
	if not data then
		return
	end
	joinedAt[player] = os.clock()
	local now = os.time()
	local today = MetricsService.DayKey(now)
	add("Joins")
	setMax("Max:Server", #Players:GetPlayers())

	local isNew = data.FirstSeen == 0 and data.Stats.PlayTime < 60 and not data.Tutorial.Done
	if data.FirstSeen == 0 then
		data.FirstSeen = if isNew then now else -1 -- -1 = ผู้เล่นรุ่นก่อน ไม่รู้วันแรก
	end
	if isNew then
		add("New")
	end
	if data.LastDay ~= today then
		add("Players")
		if data.FirstSeen > 0 then
			local firstDay = MetricsService.DayKey(data.FirstSeen)
			if firstDay == MetricsService.DayKey(now - DAY) then
				add("D1")
			elseif firstDay == MetricsService.DayKey(now - 7 * DAY) then
				add("D7")
			end
		end
	end
	data.LastDay = today
end

local function onRelease(player: Player, data)
	local started = joinedAt[player]
	joinedAt[player] = nil
	if not started then
		return
	end
	local minutes = (os.clock() - started) / 60
	add("Minutes", math.floor(minutes + 0.5))
	for _, bucket in LENGTHS do
		if minutes < bucket[1] then
			add("Len:" .. bucket[2])
			break
		end
	end
	local ok, stage = pcall(TutorialService.StageOf, TutorialService, data)
	add("Quit:" .. (if ok then stage else "?"))
end

local function onEvent(_player: Player, name: string, info)
	if name == "TutorialStart" then
		add("Tut:Start")
	elseif name == "TutorialStep" then
		add("Tut:" .. tostring(info.Id))
	elseif name == "TutorialDone" then
		add("Tut:Done")
	elseif name == "TutorialSkipped" then
		add("Tut:Skip")
	elseif name == "Sold" then
		add("Sold")
		add("SoldBaht", math.floor(tonumber(info.Amount) or 0))
	elseif name == "Delivered" then
		add("Delivered")
	elseif name == "SackOpened" then
		add("Opened")
	elseif name == "SackBought" then
		add("Sack:" .. tostring(info.TypeId))
	end
end

function MetricsService:Start()
	if not DataService:IsMock() then
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(STORE_NAME)
		end)
		store = if ok then result else nil
	end

	GameEvents.Connect(onEvent)
	DataService.MoneyMoved:Connect(function(_player, amount: number, _balance, reason: string)
		if amount < 0 then
			add("Spent", -amount)
		elseif reason == "Admin" then
			add("AdminBaht", amount)
		end
	end)
	DataService.ProfileLoaded:Connect(onLoaded)
	for _, player in Players:GetPlayers() do
		if DataService:IsLoaded(player) then
			task.spawn(onLoaded, player)
		end
	end
	DataService:OnRelease(onRelease)

	task.spawn(function()
		while true do
			task.wait(FLUSH_EVERY)
			flush()
		end
	end)
	game:BindToClose(function()
		for _, player in Players:GetPlayers() do
			local data = DataService:GetData(player)
			if data then
				onRelease(player, data)
			end
		end
		flush()
	end)
end

return MetricsService
