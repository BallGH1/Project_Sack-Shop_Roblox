-- SewService: ร้านเย็บผ้า ซ่อมรอยขาด / ผ้ายืด ด้วยมินิเกมเย็บ (ตัดสินผลบน server)
--
-- จักรเย็บผ้าในร้าน = Model ที่มี Attribute SewStation = true (สร้างด้วย Modules/TailorShopBuilder)
--   ต้องมี Part ชื่อ PromptAnchor (ที่วางปุ่ม E) / Needle + HandWheel ใช้ทำแอนิเมชันบน client
--   server ใส่ Tag "SewStation" + Attribute SewActive (มีคนกำลังเย็บ) ให้ client ขยับเข็ม
--
-- ขั้นตอน:
--   1. กด E ที่จักร → OpenSewMenu(stationName) เปิดหน้าต่างเลือกเสื้อ
--   2. SewAction("Start", stationName, shirtId, defectId) → จองจักร เริ่มมินิเกม (ยังไม่หักเงิน)
--   3. SewAction("Finish", quality 0..1) → หักเงิน ซ่อมตำหนิ สภาพดีขึ้นตามคุณภาพการเย็บ (ซ่อมสำเร็จเสมอ)
--      SewAction("Cancel") → ยกเลิก ไม่เสียเงิน
--   ราคาและจำนวนเข็มคำนวณจาก ShirtRules.RepairQuote (ความแรร์ + ขนาดความเสียหาย)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local ShirtRules = require(ReplicatedStorage.Shared.Config.ShirtRules)
local DataService = require(script.Parent.DataService)
local ShirtCare = require(script.Parent.Parent.Modules.ShirtCare)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local InventoryService = require(script.Parent.InventoryService)

local CONFIG = GameConfig.Tailor
local TAG = "SewStation"

local SewService = {}

type Session = {
	Station: Model,
	ShirtId: string,
	Defect: string,
	Quote: ShirtRules.RepairQuote,
	StartedAt: number,
}

local openMenuRemote: RemoteEvent
local stations: { [string]: Model } = {}
local stationUser: { [Model]: Player } = {}
local sessions: { [Player]: Session } = {}
local lastAction: { [Player]: number } = {}

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function formatMoney(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "฿" .. (formatted:gsub("^,", ""))
end

local function ensureRemote(name: string, className: string): Instance
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:FindFirstChild(name)
	if not remote then
		remote = Instance.new(className)
		remote.Name = name
		remote.Parent = remotes
	end
	return remote
end

local function isNear(player: Player, model: Model): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root ~= nil and (root.Position - model:GetPivot().Position).Magnitude <= CONFIG.InteractDistance
end

local function isDisplayed(data, shirtId: string): boolean
	for _, entry in data.Displayed do
		if entry.ShirtId == shirtId then
			return true
		end
	end
	return false
end

local function release(player: Player)
	local session = sessions[player]
	sessions[player] = nil
	if session and stationUser[session.Station] == player then
		stationUser[session.Station] = nil
		session.Station:SetAttribute("SewActive", false)
		session.Station:SetAttribute("SewUser", nil)
	end
end

-- จักรว่างไหม (คนที่จองไว้ออกเกม/ค้างนานเกินไป ถือว่าว่าง)
local function stationFree(station: Model, player: Player): boolean
	local user = stationUser[station]
	if not user or user == player then
		return true
	end
	local session = sessions[user]
	if not user.Parent or not session or os.clock() - session.StartedAt > CONFIG.SessionTimeout then
		release(user)
		return true
	end
	return false
end

---------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------

local function start(player: Player, data, stationName: any, shirtId: any, defectId: any)
	local station = type(stationName) == "string" and stations[stationName]
	if not station then
		return false, "ไม่พบจักรเย็บผ้า"
	end
	if not isNear(player, station) then
		return false, "เดินเข้าไปใกล้จักรก่อน"
	end
	if not stationFree(station, player) then
		return false, "จักรนี้มีคนใช้อยู่ ลองตัวอื่น"
	end
	local shirt = type(shirtId) == "string" and data.Shirts[shirtId]
	if not shirt then
		return false, "ไม่พบเสื้อตัวนี้ในคลัง"
	end
	if isDisplayed(data, shirtId) then
		return false, "เสื้อที่แขวนขายอยู่ ต้องเก็บกลับคลังก่อนถึงจะซ่อมได้"
	end
	if type(defectId) ~= "string" or not table.find(ShirtRules.SewDefects, defectId) or not ShirtCare.HasDefect(shirt, defectId) then
		return false, "เสื้อตัวนี้ไม่มีตำหนิที่ร้านเย็บผ้าซ่อมได้"
	end
	local quote = ShirtRules.RepairQuote(shirt.Rarity, shirt.Condition)
	if (DataService:GetMoney(player) or 0) < quote.Price then
		return false, "เงินไม่พอ! ค่าซ่อม " .. formatMoney(quote.Price)
	end

	release(player)
	sessions[player] = {
		Station = station,
		ShirtId = shirtId,
		Defect = defectId,
		Quote = quote,
		StartedAt = os.clock(),
	}
	stationUser[station] = player
	station:SetAttribute("SewActive", true)
	station:SetAttribute("SewUser", player.UserId)
	return true, "เริ่มเย็บ", { Stitches = quote.Stitches, Price = quote.Price, MaxGain = quote.MaxGain, Level = quote.Level }
end

local function finish(player: Player, data, quality: any)
	local session = sessions[player]
	if not session then
		return false, "ยังไม่ได้เริ่มเย็บ"
	end
	if type(quality) ~= "number" or quality ~= quality then
		return false, "คำสั่งไม่ถูกต้อง"
	end
	if os.clock() - session.StartedAt < session.Quote.Stitches * CONFIG.MinSecondsPerStitch then
		return false, "เย็บเร็วเกินไป"
	end
	local shirt = data.Shirts[session.ShirtId]
	if not shirt or isDisplayed(data, session.ShirtId) or not ShirtCare.HasDefect(shirt, session.Defect) then
		release(player)
		return false, "เสื้อตัวนี้ซ่อมไม่ได้แล้ว"
	end
	local quote = session.Quote
	if not DataService:TrySpend(player, quote.Price, "TailorRepair") then
		release(player)
		return false, "เงินไม่พอ! ค่าซ่อม " .. formatMoney(quote.Price)
	end
	local oldMin, oldMax = ShirtRules.KnownRange(shirt)
	local before, after = ShirtCare.Sew(shirt, session.Defect, quote.MaxGain, quality)
	release(player)
	shirt.CleanedBy = nil -- เจ้าของลงมือเอง ไม่ต้องแบ่งคนซักซ่อม
	InventoryService:RecordAlbum(player, shirt)
	GameEvents.Fire(player, "Sewn", { Amount = 1 })
	local newMin, newMax = ShirtRules.KnownRange(shirt)
	local defectName = ShirtRules.Defects[session.Defect].Name
	return true, ("ซ่อม%sเรียบร้อย! สภาพ %d%% → %d%%"):format(defectName, before, after), {
		Before = before,
		After = after,
		OldPriceMin = oldMin,
		OldPriceMax = oldMax,
		PriceMin = newMin,
		PriceMax = newMax,
		Paid = quote.Price,
	}
end

local function handleAction(player: Player, action: any, a: any, b: any, c: any)
	local now = os.clock()
	if now - (lastAction[player] or 0) < 0.3 then
		return false, "กดเร็วเกินไป"
	end
	lastAction[player] = now
	local data = DataService:GetData(player)
	if not data then
		return false, "ยังโหลดข้อมูลไม่เสร็จ"
	end
	if action == "Start" then
		return start(player, data, a, b, c)
	elseif action == "Finish" then
		return finish(player, data, a)
	elseif action == "Cancel" then
		release(player)
		return true, "ยกเลิกแล้ว"
	end
	return false, "คำสั่งไม่ถูกต้อง"
end

---------------------------------------------------------------------
-- จักรในร้าน
---------------------------------------------------------------------

local function onPrompt(station: Model, player: Player)
	if not DataService:GetData(player) then
		return
	end
	if not stationFree(station, player) then
		return
	end
	openMenuRemote:FireClient(player, station.Name)
end

local function setupStation(station: Model)
	if stations[station.Name] then
		warn("[SewService] ชื่อจักรซ้ำ: " .. station:GetFullName() .. " (ตั้งชื่อ SewStation1, 2, ... ไม่ให้ซ้ำ)")
		return
	end
	stations[station.Name] = station
	station.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	CollectionService:AddTag(station, TAG)
	station:SetAttribute("SewActive", false)
	local anchor = station:FindFirstChild("PromptAnchor", true) or station.PrimaryPart or station:FindFirstChildWhichIsA("BasePart", true)
	if anchor then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SewPrompt"
		prompt.ObjectText = "จักรเย็บผ้า"
		prompt.ActionText = "ซ่อมเสื้อ"
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 8
		prompt.RequiresLineOfSight = false
		prompt.Parent = anchor
		prompt.Triggered:Connect(function(player)
			onPrompt(station, player)
		end)
	end
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

-- เจ้าของกำลังเย็บเสื้อตัวนี้อยู่ไหม (พนักงานจะได้ไม่หยิบไปแขวน)
function SewService:IsSewing(player: Player, shirtId: string): boolean
	local session = sessions[player]
	return session ~= nil and session.ShirtId == shirtId
end

function SewService:Init()
	openMenuRemote = ensureRemote("OpenSewMenu", "RemoteEvent") :: RemoteEvent
	ensureRemote("SewAction", "RemoteFunction")
end

function SewService:Start()
	local actionRemote = ReplicatedStorage.Remotes.SewAction :: RemoteFunction
	actionRemote.OnServerInvoke = handleAction

	for _, model in workspace:GetDescendants() do
		if model:IsA("Model") and model:GetAttribute("SewStation") == true then
			setupStation(model)
		end
	end
	if next(stations) == nil then
		warn("[SewService] ไม่พบจักรเย็บผ้าในแมพ (Model ที่มี Attribute SewStation = true)")
	end

	Players.PlayerRemoving:Connect(function(player)
		release(player)
		lastAction[player] = nil
	end)
end

return SewService
