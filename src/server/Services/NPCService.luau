-- NPCService: คนเดินผ่านหน้าร้าน → เลี้ยวเข้า → ดูเสื้อ → ซื้อ → ต่อคิวจ่ายเงิน (ตัดสินบน server ทั้งหมด)
-- ตัวเลขทุกตัวอยู่ใน Config/CustomerConfig
--
-- คนเดินผ่าน: ทุกแปลงที่มีเจ้าของมีคนเดินผ่านเท่ากัน โอกาสเลี้ยวเข้ามาจากความน่าเข้าของร้าน (ShopScoreService)
--   ถ้าไม่มีใครอยู่ใกล้ ๆ จะไม่สร้างตัวคนที่แค่เดินผ่าน สร้างเฉพาะคนที่จะเข้าร้าน
--
-- ตัดสินใจซื้อ (GDD ข้อ 7.2)
--   perceivedValue = trueValue            (เสื้อส่งเกรดแล้ว)
--                  = trueValue × 0.8–1.0  (ยังไม่ส่งเกรด NPC ไม่ค่อยไว้ใจ)
--   ratio = ราคาที่ตั้ง / perceivedValue
--     ≤ 0.8     ซื้อแน่นอน
--     0.8–1.0   95% → 70%
--     1.0–1.2   70% → 30%
--     1.2–1.5   30% → 5%
--     > 1.5     ไม่ซื้อ ("แพงไป!")
--   คำบ่นเรื่องราคาถูกจำไว้กับเสื้อ ช่วยบีบช่วงราคาให้เจ้าของ (ShopService:RecordReaction)
--
-- ลูกค้าส่วนใหญ่มีหมวดที่อยากได้ เจอของตรงใจจ่ายเพิ่มจากป้าย · เสื้อหมวดเทรนด์ก็จ่ายเพิ่ม (TrendService)
-- ที่เคาน์เตอร์: เจ้าของกด "คิดเงิน" หรือคุยราคากับคนที่ขอต่อ (Remotes.OpenHaggle / HaggleAction)
--   รอนานเกินความอดทน ลูกค้าวางเสื้อคืนแล้วเดินออก และคะแนนบริการของร้านลด
-- แต่ละร้านต้องมีจุด Fixtures/NpcSpawn (ทางเท้าหน้าแปลง) ที่เหลือหาทางเดินเอง
-- เคาน์เตอร์เป็นของตกแต่ง (Furniture Role = "Counter") ในโมเดลมี Register, CheckoutSpot1..N
--   เคาน์เตอร์ดีขึ้น = ลูกค้าพร้อมกันได้มากขึ้น (MaxCustomers) และรอได้นานขึ้น (Patience)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local ShirtCategories = require(ReplicatedStorage.Shared.Config.ShirtCategories)
local StaffConfig = require(ReplicatedStorage.Shared.Config.StaffConfig)
local ShirtTemplates = require(ReplicatedStorage.Shared.Config.ShirtTemplates)
local ShopGrid = require(ReplicatedStorage.Shared.Building.ShopGrid)
local PlotService = require(script.Parent.PlotService)
local ShopService = require(script.Parent.ShopService)
local ShopScoreService = require(script.Parent.ShopScoreService)
local TrendService = require(script.Parent.TrendService)
local RushService = require(script.Parent.RushService)
local LedgerService = require(script.Parent.LedgerService)
local DataService = require(script.Parent.DataService)
local Notify = require(script.Parent.Parent.Modules.Notify)
local NpcKit = require(script.Parent.Parent.Modules.NpcKit)

local PASSER = CustomerConfig.Passer
local REGISTER_DISTANCE = 9

local NPCService = {}

local rng = Random.new()
local haggleRemote: RemoteEvent
local customers: { [Player]: { [Model]: boolean } } = {} -- ทุกคนหน้าร้านและในร้าน
local inside: { [Player]: { [Model]: boolean } } = {} -- เฉพาะคนที่เข้าร้านแล้ว
local nextPasser: { [Player]: number } = {}

---------------------------------------------------------------------
-- Buy decision
---------------------------------------------------------------------

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function buyChance(ratio: number): number
	if ratio <= 0.8 then
		return 1
	elseif ratio <= 1.0 then
		return lerp(0.95, 0.70, (ratio - 0.8) / 0.2)
	elseif ratio <= 1.2 then
		return lerp(0.70, 0.30, (ratio - 1.0) / 0.2)
	elseif ratio <= 1.5 then
		return lerp(0.30, 0.05, (ratio - 1.2) / 0.3)
	end
	return 0
end

local function reactionText(ratio: number): string
	if ratio <= 0.8 then
		return "ถูกจัง!"
	elseif ratio <= 1.0 then
		return "ราคาดีนะ..."
	elseif ratio <= 1.2 then
		return "ก็พอได้ ขอคิดดูก่อน"
	elseif ratio <= 1.5 then
		return "แพงไปหน่อย"
	end
	return "แพงไป!"
end

local function evaluate(listing): number
	local shirt = listing.Shirt
	local perceived = if shirt.IsGraded then shirt.TrueValue else shirt.TrueValue * rng:NextNumber(0.8, 1.0)
	-- ตู้โชว์ / กรอบรูป ทำให้เสื้อดูมีค่ากว่า ลูกค้ายอมจ่ายเพิ่ม
	perceived *= 1 + (listing.Bonus or 0)
	return listing.Price / math.max(perceived, 1)
end

---------------------------------------------------------------------
-- NPC model
---------------------------------------------------------------------

local function pick<T>(list: { T }): T
	return list[rng:NextInteger(1, #list)]
end

local function createCustomer(player: Player, kind): Model?
	return NpcKit.Create({
		Owner = player,
		Label = if kind.Name then kind.Icon .. " " .. kind.Name else nil,
		LabelColor = kind.Color,
	})
end

local overhead, say = NpcKit.Overhead, NpcKit.Say
local walkTo, walkPath, faceTowards = NpcKit.WalkTo, NpcKit.WalkPath, NpcKit.Face

-- ป้ายบอกว่ามาหาอะไร (ขึ้นตอนเลี้ยวเข้าร้าน)
local function showWant(npc: Model, kind, want: string?)
	local label = overhead(npc, "Want")
	if not label then
		return
	end
	local category = ShirtCategories.Get(want)
	if kind.MinRarity then
		label.Text = "💎 หา " .. kind.MinRarity .. " ขึ้นไป"
	elseif category then
		label.Text = category.Icon .. " หา" .. category.Name
		label.BackgroundColor3 = category.Color:Lerp(Color3.new(0, 0, 0), 0.45)
	else
		return
	end
	label.Visible = true
end

local function hideWant(npc: Model)
	local label = overhead(npc, "Want")
	if label then
		label.Visible = false
	end
end

local function shuffle(list)
	for i = #list, 2, -1 do
		local j = rng:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

---------------------------------------------------------------------
-- Checkout queue
---------------------------------------------------------------------

type Pick = {
	Key: string, -- ช่องที่หยิบเสื้อมา
	ShirtId: string,
	Price: number, -- ป้ายราคา
	Bonus: number, -- จ่ายเพิ่มกี่ส่วน (ตรงใจ / เทรนด์)
	Matched: boolean,
	Trendy: boolean,
	Name: string,
}

type Haggle = {
	Offer: number,
	Max: number, -- ความลับ: ยอมจ่ายสูงสุด (ไม่ส่งให้ client)
	Mood: any,
	Line: string,
	Final: boolean, -- เสนอราคาสุดท้ายแล้ว สวนต่อไม่ได้
}

type QueueEntry = {
	Npc: Model,
	Items: { Pick },
	Total: number, -- ป้ายราคารวม
	Haggle: Haggle?,
	Arrived: boolean, -- ยืนถึงหน้าเคาน์เตอร์แล้ว
	Paid: boolean,
	Refused: boolean, -- คุยราคาไม่ลงตัว ไม่ซื้อแล้ว
	WaitingSince: number?, -- เวลาที่เริ่มยืนรอ
	ServedAt: number?, -- เวลาที่เจ้าของเริ่มคุยด้วย (หยุดนับเวลารอ)
	HoldUntil: number, -- กำลังคุยราคาอยู่ ยังไม่หมดความอดทนก่อนเวลานี้
}

local queues: { [Player]: { QueueEntry } } = {}
local registerPrompts: { [Model]: ProximityPrompt } = {}

-- เคาน์เตอร์ของร้าน (ของตกแต่งที่มี Register อยู่ข้างใน)
local function getCounter(plot: Model): Model?
	local folder = plot:FindFirstChild("Furniture")
	if not folder then
		return nil
	end
	for _, model in folder:GetChildren() do
		if model:IsA("Model") and model:FindFirstChild("Register") then
			return model
		end
	end
	return nil
end

local function counterPart(counter: Model?, name: string): BasePart?
	local part = counter and counter:FindFirstChild(name)
	return if part and part:IsA("BasePart") then part else nil
end

-- ค่าของเคาน์เตอร์ (MaxCustomers / Patience) ไม่มีเคาน์เตอร์ = ค่าปกติใน CustomerConfig
local function counterStat(plot: Model, name: string, default: number): number
	local counter = getCounter(plot)
	local value = counter and counter:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

-- ปุ่ม "คิดเงิน" อยู่ที่ Register ของเคาน์เตอร์ (สร้างใหม่ถ้าเคาน์เตอร์ถูกเก็บ/ซื้อใหม่)
local function getRegisterPrompt(plot: Model): ProximityPrompt?
	local register = counterPart(getCounter(plot), "Register")
	if not register then
		return nil
	end
	local prompt = registerPrompts[plot]
	if prompt and prompt.Parent == register then
		return prompt
	end
	if prompt then
		prompt:Destroy()
	end
	prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = "เครื่องคิดเงิน"
	prompt.ActionText = "คิดเงิน"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = REGISTER_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = register
	registerPrompts[plot] = prompt
	prompt.Triggered:Connect(function(player)
		if PlotService:GetOwner(plot) == player then
			NPCService:CheckoutNext(player)
		end
	end)
	return prompt
end

local function formatMoney(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "฿" .. (formatted:gsub("^,", ""))
end

-- ปัดให้เป็นเลขที่คนพูดกันจริง (90, 450, 1,250)
local function niceRound(amount: number): number
	local step = if amount < 100 then 1 elseif amount < 1000 then 5 elseif amount < 10000 then 50 else 100
	return math.max(1, math.round(amount / step) * step)
end

-- เงินที่จ่ายจริงต่อตัว: ราคาที่ตกลงกัน + ส่วนเพิ่มจากของตรงใจ/เทรนด์
local function payFor(item: Pick, dealRatio: number): number
	return math.max(1, math.round(item.Price * dealRatio * (1 + item.Bonus)))
end

local function payTotal(entry: QueueEntry, deal: number): number
	local sum = 0
	for _, item in entry.Items do
		sum += payFor(item, deal / entry.Total)
	end
	return sum
end

-- ปุ่มที่เคาน์เตอร์: เปิดเฉพาะตอนมีลูกค้ายืนรอคนแรกในคิว
local function updateRegister(player: Player)
	local plot = PlotService:GetPlot(player)
	local prompt = plot and getRegisterPrompt(plot)
	if not prompt then
		return
	end
	local first = queues[player] and queues[player][1]
	if first and first.Arrived and not first.Refused then
		prompt.Enabled = true
		if first.Haggle then
			prompt.ActionText = "คุยราคา " .. formatMoney(first.Haggle.Offer)
		else
			prompt.ActionText = "คิดเงิน " .. formatMoney(payTotal(first, first.Total))
		end
	else
		prompt.Enabled = false
	end
end

local function removeFromQueue(player: Player, entry: QueueEntry)
	local queue = queues[player]
	if not queue then
		return
	end
	local position = table.find(queue, entry)
	if position then
		table.remove(queue, position)
	end
	if entry.Haggle and player.Parent then
		haggleRemote:FireClient(player, nil) -- ปิดหน้าต่างต่อราคาถ้ายังเปิดอยู่
	end
	updateRegister(player)
end

-- เสื้อพับในมือลูกค้า (สีตาม rarity)
local function holdShirt(npc: Model, rarityName: string)
	if npc:FindFirstChild("HeldShirt") then
		return
	end
	local hand = npc:FindFirstChild("RightHand") or npc:FindFirstChild("Right Arm")
	if not hand or not hand:IsA("BasePart") then
		return
	end
	local rarity = Rarities.ByName[rarityName] or Rarities.List[1]
	local held = Instance.new("Part")
	held.Name = "HeldShirt"
	held.Size = Vector3.new(1.3, 0.35, 1)
	held.Color = rarity.Color:Lerp(Color3.new(1, 1, 1), 0.25)
	held.Material = Enum.Material.Fabric
	held.CanCollide = false
	held.CanQuery = false
	held.CanTouch = false
	held.Massless = true
	held.CFrame = hand.CFrame * CFrame.new(0, -0.5, -0.4)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = hand
	weld.Part1 = held
	weld.Parent = held
	held.Parent = npc
end

local function dropHeldShirt(npc: Model)
	local held = npc:FindFirstChild("HeldShirt")
	if held then
		held:Destroy()
	end
end

-- รับเงินลูกค้าคนนี้ที่ราคาตกลงรวม deal (ก่อนบวกส่วนเพิ่ม) byCashier = แคชเชียร์คิดให้ (หักส่วนแบ่ง ไม่มีทิป)
local function settle(player: Player, entry: QueueEntry, deal: number, byCashier: boolean?): boolean
	local ratio = deal / entry.Total
	local sold, sum, extra = 0, 0, 0
	local matched, trendy = false, false
	for _, item in entry.Items do
		local pay = payFor(item, ratio)
		local ok, net = ShopService:SellToNPC(player, item.Key, item.ShirtId, pay, byCashier)
		if ok then
			sold += 1
			sum += net or pay
			extra += pay - math.round(item.Price * ratio)
			matched = matched or item.Matched
			trendy = trendy or item.Trendy
		end
	end
	-- ขายไม่สำเร็จ (เสื้อหายไประหว่างทาง ไม่ควรเกิด) ก็ปล่อยลูกค้าออกไปเฉย ๆ
	entry.Paid = true
	removeFromQueue(player, entry)
	if sold > 0 then
		local text = if sold > 1 then ("ขายเหมา %d ตัว ได้ %s"):format(sold, formatMoney(sum)) else ("ขาย %s ได้ %s"):format(entry.Items[1].Name, formatMoney(sum))
		if extra > 0 then
			local why = if matched and trendy then "ตรงใจ + เทรนด์" elseif trendy then "เทรนด์" else "ตรงใจ"
			text ..= (" (%s +%s)"):format(why, formatMoney(extra))
		end
		-- เจ้าของมาคิดเงินเองไว ๆ ลูกค้าให้ทิป
		local waited = if entry.WaitingSince then (entry.ServedAt or os.clock()) - entry.WaitingSince else math.huge
		local tip = if byCashier or waited > CustomerConfig.Score.ServiceFastTime then 0 else math.floor(sum * StaffConfig.TipRate)
		if tip > 0 then
			DataService:AddMoney(player, tip, "Tip")
			LedgerService:Add(player, "Tips", tip)
			LedgerService:Add(player, "Money", tip)
			text ..= " ทิป +" .. formatMoney(tip)
		end
		Notify(player, text, "success")
		ShopScoreService:Record(player, "Bought")
	end
	return sold > 0
end

---------------------------------------------------------------------
-- ต่อราคา
---------------------------------------------------------------------

local function pickWeighted(list: { any }): any
	local total = 0
	for _, item in list do
		total += item.Weight
	end
	local roll = rng:NextNumber() * total
	for _, item in list do
		roll -= item.Weight
		if roll <= 0 then
			return item
		end
	end
	return list[#list]
end

local function rollHaggle(total: number): Haggle?
	local config = CustomerConfig.Haggle
	local offer = niceRound(total * rng:NextNumber(config.OfferMin, config.OfferMax))
	if offer >= total then
		return nil
	end
	local mood = pickWeighted(config.Moods)
	return {
		Offer = offer,
		Max = offer + (total - offer) * rng:NextNumber(mood.Max[1], mood.Max[2]),
		Mood = mood,
		Line = pick(mood.Lines),
		Final = false,
	}
end

local function midPrice(entry: QueueEntry): number
	local haggle = entry.Haggle :: Haggle
	return math.clamp(niceRound((haggle.Offer + entry.Total) / 2), haggle.Offer, entry.Total)
end

-- ข้อมูลที่ client ใช้วาดหน้าต่าง (ไม่มีราคาสูงสุดในใจลูกค้า)
local function haggleView(entry: QueueEntry)
	local haggle = entry.Haggle :: Haggle
	return {
		Offer = haggle.Offer,
		Mid = midPrice(entry),
		Total = entry.Total,
		Face = haggle.Mood.Face,
		Line = haggle.Line,
		Final = haggle.Final,
		Name = entry.Items[1].Name,
		Time = CustomerConfig.Haggle.AnswerTime,
	}
end

-- สวนราคา: "Sold" ตกลง · "Final" ลูกค้าเสนอราคาสุดท้าย · "Walked" เดินหนี (byCashier = แคชเชียร์เป็นคนคุย)
local function counterOffer(player: Player, entry: QueueEntry, action: string, byCashier: boolean?): string
	local haggle = entry.Haggle :: Haggle
	local npc = entry.Npc
	local ask = if action == "Full" then entry.Total else midPrice(entry)
	if ask <= haggle.Max then
		say(npc, if action == "Full" then "ก็ได้ ยอมแล้ว!" else "โอเค ตกลงกันตรงนี้")
		settle(player, entry, ask, byCashier)
		return "Sold"
	elseif ask - haggle.Max <= (entry.Total - haggle.Offer) * CustomerConfig.Haggle.NearMiss then
		-- เกินใจไปนิดเดียว: เสนอราคาสุดท้าย
		haggle.Offer = math.clamp(niceRound(haggle.Max), haggle.Offer, entry.Total)
		haggle.Final = true
		haggle.Line = "ให้ได้เท่านี้จริง ๆ ไม่ได้ก็ไม่เป็นไร"
		entry.HoldUntil = os.clock() + CustomerConfig.Haggle.AnswerTime + 1
		say(npc, "สุดท้ายแล้วนะ " .. formatMoney(haggle.Offer))
		updateRegister(player)
		return "Final"
	end
	entry.Refused = true
	say(npc, "แพงไป ไม่เอาแล้ว!")
	ShopScoreService:Record(player, "Haggle")
	updateRegister(player)
	return "Walked"
end

local function handleHaggle(player: Player, action: any): any
	local queue = queues[player]
	local entry = queue and queue[1]
	local haggle = entry and entry.Haggle
	if not entry or not haggle or not entry.Arrived or entry.Paid or entry.Refused then
		return { Done = true }
	end
	local plot = PlotService:GetPlot(player)
	local register = plot and counterPart(getCounter(plot), "Register")
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not register or not root or ((root :: BasePart).Position - register.Position).Magnitude > REGISTER_DISTANCE + 6 then
		return { Done = true }
	end

	local npc = entry.Npc
	if action == "Accept" then
		say(npc, "ขอบคุณนะ!")
		settle(player, entry, haggle.Offer)
		return { Done = true }
	elseif action == "Reject" then
		entry.Refused = true
		say(npc, "ไม่เป็นไร ไว้คราวหน้า")
		updateRegister(player)
		return { Done = true }
	elseif (action ~= "Mid" and action ~= "Full") or haggle.Final then
		return nil
	end

	local result = counterOffer(player, entry, action)
	return if result == "Final" then haggleView(entry) else { Done = true, Walked = result == "Walked" or nil }
end

-- เจ้าของกดคิดเงินลูกค้าคนแรกในคิว: ถ้าลูกค้ากำลังต่อราคา จะเปิดหน้าต่างคุยราคาให้ก่อน
function NPCService:CheckoutNext(player: Player): boolean
	local first = queues[player] and queues[player][1]
	if not first or not first.Arrived or first.Paid or first.Refused then
		return false
	end
	first.ServedAt = first.ServedAt or os.clock()
	if first.Haggle then
		first.HoldUntil = os.clock() + CustomerConfig.Haggle.AnswerTime + 1
		haggleRemote:FireClient(player, haggleView(first))
		return false
	end
	return settle(player, first, first.Total)
end

-- แคชเชียร์คิดเงินให้ (StaffService) style = คำสั่ง Haggle ของเจ้าของ คืน "Sold" | "Walked" | nil
--   ลูกค้าเสนอราคาสุดท้าย แคชเชียร์รับเลย (ดีกว่าปล่อยหลุด)
function NPCService:CashierCheckout(player: Player, style: string): string?
	local first = queues[player] and queues[player][1]
	if not first or not first.Arrived or first.Paid or first.Refused then
		return nil
	end
	first.ServedAt = first.ServedAt or os.clock()
	local haggle = first.Haggle
	if haggle and (style == "Mid" or style == "Full") and not haggle.Final then
		local result = counterOffer(player, first, style, true)
		if result ~= "Final" then
			return result
		end
	end
	return if settle(player, first, if haggle then haggle.Offer else first.Total, true) then "Sold" else nil
end

-- ลูกค้าที่ยืนรอคิดเงินอยู่ตอนนี้ (nil = ไม่มี หรือเจ้าของกำลังคุยราคาด้วย)
function NPCService:GetWaiting(player: Player): { Haggle: boolean, Waited: number }?
	local first = queues[player] and queues[player][1]
	if not first or not first.Arrived or first.Paid or first.Refused or os.clock() < first.HoldUntil then
		return nil
	end
	return { Haggle = first.Haggle ~= nil, Waited = os.clock() - (first.WaitingSince or os.clock()) }
end

local function ownerNearby(player: Player, plot: Model): boolean
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local base = plot.PrimaryPart
	return root ~= nil and base ~= nil and ((root :: BasePart).Position - base.Position).Magnitude <= CustomerConfig.Score.OwnerAwayDistance
end

-- ต่อคิวที่เคาน์เตอร์ แล้วรอจนกว่าจะได้คิดเงิน หรือหมดความอดทน
local function waitForCheckout(player: Player, plot: Model, npc: Model, entry: QueueEntry, stillValid: () -> boolean)
	local counter = getCounter(plot)
	local spot1 = counterPart(counter, "CheckoutSpot1")
	local register = counterPart(counter, "Register")
	if not spot1 then
		return
	end

	queues[player] = queues[player] or {}
	table.insert(queues[player], entry)

	local patience = counterStat(plot, "Patience", CustomerConfig.Visit.CheckoutPatience)
	local deadline = os.clock() + patience
	local waitingSince: number? = nil
	local warned = false
	local currentSpot: BasePart? = nil

	while stillValid() and not entry.Paid and not entry.Refused do
		local queue = queues[player]
		local position = if queue then table.find(queue, entry) else nil
		if not position then
			break
		end

		-- เดินไปตำแหน่งคิวของตัวเอง (คนแรก = หน้าเคาน์เตอร์, คนที่ n = CheckoutSpot<n> ถ้าไม่มีใช้จุดก่อนหน้า)
		local targetSpot = spot1
		for n = position, 2, -1 do
			local queueSpot = counterPart(counter, "CheckoutSpot" .. n)
			if queueSpot then
				targetSpot = queueSpot
				break
			end
		end
		if targetSpot ~= currentSpot then
			currentSpot = targetSpot
			entry.Arrived = false
			updateRegister(player)
			walkPath(npc, targetSpot.Position)
			if register then
				faceTowards(npc, register.Position)
			end
			waitingSince = waitingSince or os.clock()
			entry.WaitingSince = waitingSince
		end
		if position == 1 and not entry.Arrived then
			entry.Arrived = true
			updateRegister(player)
			if entry.Haggle then
				say(npc, ("ลดเหลือ %s ได้ไหม %s"):format(formatMoney(entry.Haggle.Offer), entry.Haggle.Mood.Face), 5)
			else
				say(npc, if #entry.Items > 1 then "เหมาหมดนี่เลย!" else "คิดเงินด้วย")
			end
		end

		local remaining = math.max(deadline, entry.HoldUntil) - os.clock()
		if remaining <= 0 then
			break
		elseif remaining <= 12 and not warned and not entry.ServedAt then
			warned = true
			say(npc, "เร็ว ๆ หน่อยได้ไหม...")
		end
		task.wait(0.25)
	end

	if not entry.Paid then
		removeFromQueue(player, entry)
	end
	if not stillValid() then
		return
	end

	-- คะแนนบริการจากเวลาที่ลูกค้ารอ
	local config = CustomerConfig.Score
	if entry.ServedAt and (entry.Paid or entry.Refused) then
		local waited = math.max(entry.ServedAt - (waitingSince or entry.ServedAt), 0)
		local slow = math.clamp((waited - config.ServiceFastTime) / math.max(patience - config.ServiceFastTime, 1), 0, 1)
		ShopScoreService:AddService(player, lerp(1, config.ServiceSlowScore, slow))
	elseif not entry.Paid and not entry.Refused then
		ShopScoreService:Record(player, "Wait")
		if ownerNearby(player, plot) then
			ShopScoreService:AddService(player, 0)
		end
	end
end

---------------------------------------------------------------------
-- Customer visit
---------------------------------------------------------------------

-- เลือกแบบลูกค้าตามดาวร้าน
local function rollKind(stars: number): CustomerConfig.CustomerKind
	local available = {}
	for _, kind in CustomerConfig.Kinds do
		if stars >= kind.Stars then
			table.insert(available, kind)
		end
	end
	return pickWeighted(available)
end

-- หมวดที่ลูกค้าอยากได้ (nil = เดินดูเฉย ๆ)
local function rollWant(kind: CustomerConfig.CustomerKind): string?
	local trend = TrendService:Get()
	if kind.FollowTrend then
		return trend
	elseif kind.MinRarity or rng:NextNumber() >= CustomerConfig.Want.Chance then
		return nil
	end
	local list = {}
	for _, category in ShirtCategories.List do
		if category.WantWeight > 0 then
			local weight = category.WantWeight * (if category.Id == trend then CustomerConfig.Want.TrendWeight else 1)
			table.insert(list, { Id = category.Id, Weight = weight })
		end
	end
	return pickWeighted(list).Id
end

local function categoryOf(shirt): string?
	local template = ShirtTemplates.Get(shirt.TemplateId)
	return template and template.Category
end

local function rarityAtLeast(rarityName: string, minimum: string?): boolean
	if not minimum then
		return true
	end
	local rarity, least = Rarities.ByName[rarityName], Rarities.ByName[minimum]
	return rarity ~= nil and least ~= nil and rarity.Order >= least.Order
end

-- มีของที่ลูกค้าแบบนี้สนใจวางขายอยู่ไหม (ก่อนเลี้ยวเข้า)
local function hasSomethingFor(player: Player, kind: CustomerConfig.CustomerKind): (boolean, string?)
	local listings = ShopService:GetListings(player)
	if #listings == 0 then
		return false, "Empty"
	end
	for _, listing in listings do
		if rarityAtLeast(listing.Shirt.Rarity, kind.MinRarity) then
			return true, nil
		end
	end
	return false, "NoRare"
end

-- เดินดูของ เลือก ต่อคิวจ่ายเงิน (ตัว npc อยู่ในโลกแล้ว)
local function visitShop(player: Player, plot: Model, npc: Model, kind: CustomerConfig.CustomerKind, want: string?, stillValid: () -> boolean)
	local picked: { Pick } = {}
	local sawExpensive, sawMatch = false, false

	-- 1) จัดกลุ่มเสื้อตามจุดที่ยืนดู (ราวเดียวกัน = ยืนดูที่เดียว) จุดที่มีของตรงใจไปก่อน
	local stops, stopList = {}, {}
	for _, listing in ShopService:GetListings(player) do
		local info = rarityAtLeast(listing.Shirt.Rarity, kind.MinRarity) and ShopService:GetBrowseInfo(player, listing.Key)
		if info then
			local stop = stops[info.StopId]
			if not stop then
				stop = { Point = info.Point, Match = {}, Other = {} }
				stops[info.StopId] = stop
				table.insert(stopList, stop)
			end
			local matches = kind.MinRarity ~= nil or (want ~= nil and categoryOf(listing.Shirt) == want)
			sawMatch = sawMatch or matches
			table.insert(if matches then stop.Match else stop.Other, {
				Key = listing.Key,
				ShirtId = listing.ShirtId,
				LookAt = info.LookAt,
				Matches = matches,
			})
		end
	end
	shuffle(stopList)
	table.sort(stopList, function(a, b)
		return #a.Match > #b.Match
	end)

	for stopIndex, stop in stopList do
		if stopIndex > CustomerConfig.Visit.MaxStops or #picked >= kind.MaxItems or not stillValid() then
			break
		end
		walkPath(npc, stop.Point)
		shuffle(stop.Match)
		shuffle(stop.Other)
		local items = stop.Match
		table.move(stop.Other, 1, #stop.Other, #items + 1, items)
		for _, item in items do
			if not stillValid() or #picked >= kind.MaxItems then
				break
			end
			faceTowards(npc, item.LookAt)
			task.wait(CustomerConfig.Visit.LookTime)
			if not stillValid() then
				break
			end
			-- อ่านข้อมูลล่าสุด แล้วตัดสินใจ + หยิบในจังหวะเดียว (ไม่มี yield คั่น)
			local listing = ShopService:GetListing(player, item.Key)
			if not listing or listing.ShirtId ~= item.ShirtId or listing.Reserved then
				continue
			end
			if not getCounter(plot) then
				say(npc, "อยากซื้อ แต่ไม่มีที่จ่ายเงินเลย...")
				ShopScoreService:Record(player, "NoCounter")
				return
			end
			local ratio = evaluate(listing)
			local chance = buyChance(ratio)
			if ratio <= 1.2 then
				chance += (if item.Matches then CustomerConfig.Want.MatchBuyBoost else 0) + (kind.BuyBoost or 0)
			end
			if player:GetAttribute("FirstCustomer") and ratio <= 1.5 then
				chance = 1
			end
			if rng:NextNumber() < chance then
				if ShopService:ReserveForNPC(player, listing.Key, listing.ShirtId) then
					local trendy = categoryOf(listing.Shirt) == TrendService:Get()
					table.insert(picked, {
						Key = listing.Key,
						ShirtId = listing.ShirtId,
						Price = listing.Price,
						Bonus = (if item.Matches then CustomerConfig.Want.MatchPay else 0) + (if trendy then CustomerConfig.Trend.Pay else 0),
						Matched = item.Matches,
						Trendy = trendy,
						Name = ShopService:GetShirtName(listing.Shirt),
					})
					holdShirt(npc, listing.Shirt.Rarity)
					say(npc, if item.Matches then "นี่แหละที่หาอยู่!" elseif trendy then "กำลังฮิตเลยตัวนี้!" else "เอาตัวนี้!")
				end
			else
				sawExpensive = sawExpensive or ratio > 1
				ShopService:RecordReaction(player, listing, ratio, reactionText(ratio))
				say(npc, reactionText(ratio))
			end
		end
	end
	task.wait(1)

	if #picked == 0 then
		if stillValid() then
			if want and not sawMatch then
				local category = ShirtCategories.Get(want)
				say(npc, ("ไม่มีแนว%sเลย"):format(if category then category.Name else want))
				ShopScoreService:Record(player, "NoWant")
			elseif sawExpensive then
				ShopScoreService:Record(player, "Price")
			end
			task.wait(0.6)
		end
		return
	end

	local function releaseAll()
		for _, item in picked do
			ShopService:ReleaseReservation(player, item.Key)
		end
		dropHeldShirt(npc)
	end
	if not stillValid() then
		releaseAll() -- เจ้าของออกเกมระหว่างทาง: ข้อมูลเสื้อยังอยู่บนราวตามเดิม
		return
	end

	-- 2) ถือเสื้อไปจ่ายเงินที่เคาน์เตอร์
	local total, anyMatch = 0, false
	for _, item in picked do
		total += item.Price
		anyMatch = anyMatch or item.Matched
	end
	local entry: QueueEntry = {
		Npc = npc,
		Items = picked,
		Total = total,
		Haggle = nil,
		Arrived = false,
		Paid = false,
		Refused = false,
		ServedAt = nil,
		HoldUntil = 0,
	}
	local config = CustomerConfig.Haggle
	if not player:GetAttribute("FirstCustomer") and not kind.NoHaggle and not anyMatch and total >= config.MinPrice and rng:NextNumber() < config.Chance then
		entry.Haggle = rollHaggle(total)
	end
	waitForCheckout(player, plot, npc, entry, stillValid)
	if entry.Paid then
		if not entry.Haggle then
			say(npc, "ขอบคุณ!")
		end
	else
		releaseAll()
		if stillValid() and not entry.Refused then
			say(npc, "รอนานจัง ไม่เอาแล้ว!")
		end
	end
	task.wait(1)
end

---------------------------------------------------------------------
-- คนเดินผ่านหน้าร้าน
---------------------------------------------------------------------

local function countKeys(set: { [any]: any }?): number
	local count = 0
	for _ in set or {} do
		count += 1
	end
	return count
end

local function roomInShop(player: Player, plot: Model): boolean
	local limit = counterStat(plot, "MaxCustomers", CustomerConfig.Visit.MaxPerShop)
	if RushService:IsActive(player) then
		limit += StaffConfig.Rush.ExtraCustomers
	end
	-- ที่จอดรถลูกค้าแต่ละช่องรับคนได้เพิ่ม 1 คน
	local folder = plot:FindFirstChild("Furniture")
	for _, model in if folder then folder:GetChildren() else {} do
		if model:FindFirstChild("ParkingSpot") then
			limit += 1
		end
	end
	return countKeys(inside[player]) < limit
end

-- โอกาสที่คนจะเข้าร้านตอนนี้ (รวมช่วงคนแห่ และป้ายปิดร้าน)
local function enterChance(player: Player): number
	local chance = ShopScoreService:GetChance(player)
	if player:GetAttribute("ShopClosed") then
		return 0
	elseif player:GetAttribute("FirstCustomer") then
		return 1 -- ทูทอเรียล: คนแรกเข้าร้านแน่ ๆ
	elseif RushService:IsActive(player) then
		return math.min(chance * StaffConfig.Rush.ChanceBoost, StaffConfig.Rush.ChanceCap)
	end
	return chance
end

-- มีใครเห็นทางเท้าหน้าร้านนี้ไหม
local function someoneNear(plot: Model): boolean
	local base = plot.PrimaryPart
	if not base then
		return false
	end
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and ((root :: BasePart).Position - base.Position).Magnitude <= PASSER.SeeDistance then
			return true
		end
	end
	return false
end

-- เข้าร้าน ซื้อของ จนเลิก (นับว่ากินที่ในร้านระหว่างนี้)
local function shopAround(player: Player, plot: Model, npc: Model, kind: CustomerConfig.CustomerKind, want: string?, stillValid: () -> boolean)
	inside[player] = inside[player] or {}
	inside[player][npc] = true
	ShopScoreService:Record(player, "Entered")
	showWant(npc, kind, want)
	local ok, err = pcall(visitShop, player, plot, npc, kind, want, stillValid)
	if not ok then
		warn("[NPCService] ลูกค้าสะดุด: " .. tostring(err))
	end
	if inside[player] then
		inside[player][npc] = nil -- ขาออกไม่นับว่ากินที่ในร้านแล้ว
	end
	hideWant(npc)
end

-- ลูกค้าขับรถมาจะเข้าร้านตอนนี้ไหม (ParkingService ถามก่อนส่งรถ)
function NPCService:WantsToDriveIn(player: Player, plot: Model): boolean
	return rng:NextNumber() < enterChance(player) * CustomerConfig.Parking.ChanceBoost
		and (hasSomethingFor(player, CustomerConfig.Driver))
		and roomInShop(player, plot)
end

-- ลงจากรถที่ position เข้าร้านซื้อของ แล้วเดินกลับมาที่รถ (yield จนเสร็จ)
function NPCService:VisitFromCar(player: Player, plot: Model, position: Vector3, lookAt: Vector3)
	local kind = CustomerConfig.Driver
	local npc = createCustomer(player, kind)
	if not npc then
		return
	end
	customers[player] = customers[player] or {}
	customers[player][npc] = true
	local function stillValid(): boolean
		return npc.Parent ~= nil and player.Parent ~= nil and PlotService:GetPlot(player) == plot
	end
	NpcKit.Spawn(npc, position, lookAt)
	ShopScoreService:Record(player, "Passed")
	if roomInShop(player, plot) then
		shopAround(player, plot, npc, kind, rollWant(kind), stillValid)
	else
		ShopScoreService:Record(player, "Full")
	end
	if stillValid() then
		walkPath(npc, position)
	end
	if customers[player] then
		customers[player][npc] = nil
	end
	npc:Destroy()
end

local function runPasser(player: Player, plot: Model)
	local frame = ShopGrid.GetFrame(plot)
	local spawnPoint = plot:FindFirstChild("NpcSpawn", true) :: BasePart?
	if not frame or not spawnPoint then
		return
	end
	local groundY = frame:PointToObjectSpace(spawnPoint.Position).Y
	local laneZ = rng:NextNumber(PASSER.SidewalkZ[2], PASSER.SidewalkZ[1])
	local side = if rng:NextNumber() < 0.5 then -1 else 1
	local function onSidewalk(x: number): Vector3
		return frame:PointToWorldSpace(Vector3.new(x, groundY, laneZ))
	end

	local kind = if player:GetAttribute("FirstCustomer") then CustomerConfig.Kinds[1] else rollKind(ShopScoreService:GetStars(player))
	local want = rollWant(kind)
	local interested = rng:NextNumber() < enterChance(player)
	local decideX = rng:NextNumber(PASSER.DecideX[1], PASSER.DecideX[2])
	local visible = someoneNear(plot)
	if not visible then
		-- ไม่มีใครดูอยู่: คนที่ไม่เข้าไม่ต้องสร้างตัว นับไว้เฉย ๆ
		ShopScoreService:Record(player, "Passed")
		if not interested or not hasSomethingFor(player, kind) or not roomInShop(player, plot) then
			return
		end
	end

	local npc = createCustomer(player, kind)
	if not npc then
		return
	end
	customers[player] = customers[player] or {}
	customers[player][npc] = true
	local function stillValid(): boolean
		return npc.Parent ~= nil and player.Parent ~= nil and PlotService:GetPlot(player) == plot
	end

	local x = if visible then PASSER.StartX * side else decideX
	NpcKit.Spawn(npc, onSidewalk(x), onSidewalk(x - side))

	-- เดินตรงไปตามทางเท้า (แบ่งช่วงเพื่อเช็กว่าร้านยังอยู่ เดินผ่านรอยต่อโดยไม่หยุด)
	local function strollTo(targetX: number)
		while stillValid() and math.abs(targetX - x) > 0.5 do
			x += math.clamp(targetX - x, -40, 40)
			walkTo(npc, onSidewalk(x), true)
		end
	end

	if visible then
		strollTo(decideX)
		if stillValid() then
			ShopScoreService:Record(player, "Passed")
		end
	end
	if interested and stillValid() then
		local ready, reason = hasSomethingFor(player, kind)
		if ready and not roomInShop(player, plot) then
			ready, reason = false, "Full"
		end
		if ready then
			shopAround(player, plot, npc, kind, want, stillValid)
			if stillValid() then
				walkPath(npc, onSidewalk(x))
			end
		elseif reason then
			ShopScoreService:Record(player, reason)
			say(npc, if reason == "Full" then "คนเยอะจัง ไว้มาใหม่" elseif reason == "NoRare" then "ไม่มีของหายากเลย" else "ยังไม่มีอะไรขายเลย")
			task.wait(0.8)
		end
	end
	if stillValid() and someoneNear(plot) then
		strollTo(-PASSER.StartX * side)
	end

	if customers[player] then
		customers[player][npc] = nil
	end
	npc:Destroy()
end

---------------------------------------------------------------------
-- Scheduler
---------------------------------------------------------------------

local function update()
	local now = os.clock()
	for _, player in Players:GetPlayers() do
		local plot = PlotService:GetPlot(player)
		if not plot then
			nextPasser[player] = nil
		elseif not nextPasser[player] then
			nextPasser[player] = now + rng:NextNumber(2, 4)
		elseif now >= nextPasser[player] then
			local pace = if RushService:IsActive(player) then StaffConfig.Rush.PasserSpeed else 1
			nextPasser[player] = now + rng:NextNumber(PASSER.IntervalMin, PASSER.IntervalMax) / pace
			if countKeys(customers[player]) - countKeys(inside[player]) < PASSER.MaxPerShop then
				task.spawn(runPasser, player, plot)
			end
		end
	end
end

-- มีลูกค้าต่อคิวจ่ายเงินอยู่ไหม (DecorService ใช้กันย้าย/เก็บเคาน์เตอร์ตอนมีคิว)
function NPCService:HasQueue(player: Player): boolean
	local queue = queues[player]
	return queue ~= nil and #queue > 0
end

local function clearCustomers(player: Player)
	nextPasser[player] = nil
	queues[player] = nil
	inside[player] = nil
	local list = customers[player]
	customers[player] = nil
	if list then
		for npc in list do
			npc:Destroy()
		end
	end
end

---------------------------------------------------------------------
-- Init / Start
---------------------------------------------------------------------

function NPCService:Init()
	NpcKit.Init()

	local remotes = ReplicatedStorage.Remotes
	local function ensure(className: string, name: string): any
		local remote = remotes:FindFirstChild(name)
		if not remote then
			remote = Instance.new(className)
			remote.Name = name
			remote.Parent = remotes
		end
		return remote
	end
	haggleRemote = ensure("RemoteEvent", "OpenHaggle")
	local action = ensure("RemoteFunction", "HaggleAction")
	action.OnServerInvoke = handleHaggle
end

function NPCService:Start()
	-- ปุ่ม "คิดเงิน" สร้างที่เคาน์เตอร์ตอนมีลูกค้ามาต่อคิว (getRegisterPrompt) เฉพาะเจ้าของร้านกดได้
	PlotService.PlotReleased:Connect(function(_player, plot)
		local prompt = registerPrompts[plot]
		if prompt then
			prompt.Enabled = false
		end
	end)

	Players.PlayerRemoving:Connect(clearCustomers)
	task.spawn(function()
		while true do
			task.wait(0.5)
			update()
		end
	end)
end

return NPCService
