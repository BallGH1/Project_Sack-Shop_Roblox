-- SkipButton: ปุ่ม "ข้ามไปดูผล" ในฉากเปิดกระสอบ จ่ายเป็น Robux ครั้งละ 1 ใบ
--
-- มีสิทธิ์ที่ซื้อค้างไว้ → ใช้เลย ไม่เสียเพิ่ม · ไม่มี → เปิดหน้าซื้อของ Roblox (Roblox ถามยืนยันเอง)
-- ระหว่างหน้าซื้อเปิดอยู่ IsPaused() = true ให้ฉากหยุดรอ จะได้ไม่จ่ายแล้วฉากจบไปก่อน
-- ยังไม่ได้ตั้งรหัสสินค้า (Config/Products) หรือดึงราคาไม่ได้ = ไม่โชว์ปุ่ม

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Products = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Products"))
local Theme = require(script.Parent:WaitForChild("Theme"))

local SkipButton = {}

local ROBUX = utf8.char(0xE002) -- สัญลักษณ์ Robux ในฟอนต์ของ Roblox
local PROMPT_LIMIT = 90 -- วินาที: หน้าซื้อเงียบหายไป ฉากเดินต่อเอง
local RECEIPT_LIMIT = 15 -- วินาที: รอใบเสร็จหลังจ่าย นานกว่านี้เก็บสิทธิ์ไว้ใช้ใบหน้า

local player = Players.LocalPlayer
local product = Products.List.SkipOpening

local button: TextButton
local onSkip: () -> ()
local price: number? = nil
local active = false
local waiting = false
local session = 0

local function tickets(): number
	return player:GetAttribute("SkipTickets") or 0
end

local function refresh()
	button.Visible = active and (tickets() > 0 or price ~= nil)
	if waiting then
		button.Text = "รอสักครู่..."
	elseif tickets() > 0 then
		button.Text = ("ข้ามไปดูผล (เหลือ %d ครั้ง)"):format(tickets())
	elseif price then
		button.Text = ("ข้ามไปดูผล  %s%d"):format(ROBUX, price)
	end
end

local function loadPrice()
	if product.Id == 0 then
		return
	end
	for attempt = 1, 3 do
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfoAsync(product.Id, Enum.InfoType.Product)
		end)
		if ok and info then
			if info.IsForSale ~= false then
				price = info.PriceInRobux
			end
			break
		end
		task.wait(attempt * 3)
	end
	refresh()
end

-- เปิดหน้าซื้อ รอจนปิด คืน true ถ้าผู้เล่นจ่ายแล้ว
local function promptPurchase(): boolean
	local result: boolean? = nil
	local connection = MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId, productId, purchased)
		if userId == player.UserId and productId == product.Id then
			result = purchased
		end
	end)
	local ok = pcall(function()
		MarketplaceService:PromptProductPurchase(player, product.Id)
	end)
	local deadline = os.clock() + PROMPT_LIMIT
	while ok and result == nil and os.clock() < deadline do
		task.wait(0.1)
	end
	connection:Disconnect()
	return result == true
end

local function press()
	if waiting or not active then
		return
	end
	waiting = true
	refresh()
	local mine = session
	if tickets() == 0 and promptPurchase() then
		local deadline = os.clock() + RECEIPT_LIMIT
		while tickets() == 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end
	local skipped = false
	if tickets() > 0 and active and mine == session then
		local ok, used = pcall(function()
			return ReplicatedStorage.Remotes:WaitForChild("SkipOpening"):InvokeServer()
		end)
		skipped = ok and used == true
	end
	waiting = false
	refresh()
	if skipped and mine == session then
		onSkip()
	end
end

function SkipButton.Create(parent: Instance, callback: () -> ())
	onSkip = callback
	button = Theme.Button(parent, "", "secondary", UDim2.fromOffset(250, 46))
	button.Name = "Skip"
	button.AnchorPoint = Vector2.new(1, 1)
	button.Position = UDim2.new(1, -24, 1, -24)
	button.TextSize = 18
	button.ZIndex = 40
	button.Visible = false
	button.Activated:Connect(press)
	player:GetAttributeChangedSignal("SkipTickets"):Connect(refresh)
	task.spawn(loadPrice)
end

-- เปิด/ปิดปุ่มตามช่วงของฉาก
function SkipButton.SetActive(on: boolean)
	if on then
		session += 1
	end
	active = on
	refresh()
end

function SkipButton.IsPaused(): boolean
	return waiting
end

return SkipButton
