-- PurchaseService: ของที่ซื้อด้วย Robux
--
-- ซื้อ 1 ครั้ง = ได้ "สิทธิ์" เก็บในข้อมูลผู้เล่น แล้วค่อยใช้ทีหลัง
-- ใบเสร็จมาช้า หลุดกลางทาง หรือฉากจบไปก่อน สิทธิ์ก็ยังอยู่ ใช้กับกระสอบใบหน้าได้
-- ตอบ Roblox ว่า "ให้ของแล้ว" หลังเซฟลง DataStore สำเร็จเท่านั้น ไม่งั้น Roblox จะส่งใบเสร็จมาใหม่
-- (รหัสใบเสร็จเซฟไปพร้อมสิทธิ์ในก้อนเดียวกัน จึงไม่ให้ซ้ำ)

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Products = require(ReplicatedStorage.Shared.Config.Products)
local DataService = require(script.Parent.DataService)

local PurchaseService = {}

local KEEP_RECEIPTS = 50

local function sync(player: Player)
	local data = DataService:GetData(player)
	if data then
		player:SetAttribute("SkipTickets", data.SkipTickets)
	end
end

-- ให้ของตามสินค้า (ห้าม yield)
local grants: { [string]: (Player, any) -> () } = {
	SkipOpening = function(player, data)
		data.SkipTickets += 1
		sync(player)
	end,
}

function PurchaseService.HandleReceipt(receipt): Enum.ReceiptDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	local grant = grants[Products.KeyOf(receipt.ProductId) or ""]
	if not grant then
		warn(("[PurchaseService] ไม่รู้จักสินค้า %s ยังไม่ปิดใบเสร็จ"):format(tostring(receipt.ProductId)))
		return Enum.ReceiptDecision.NotProcessedYet
	end
	local data = player and DataService:WaitForData(player)
	if not player or not data then
		return Enum.ReceiptDecision.NotProcessedYet
	end

	if not table.find(data.Receipts, receipt.PurchaseId) then
		table.insert(data.Receipts, receipt.PurchaseId)
		while #data.Receipts > KEEP_RECEIPTS do
			table.remove(data.Receipts, 1)
		end
		grant(player, data)
	end

	for attempt = 1, 3 do
		if DataService:SaveNow(player) then
			return Enum.ReceiptDecision.Processed
		end
		if attempt < 3 then
			task.wait(2)
		end
	end
	return Enum.ReceiptDecision.NotProcessedYet
end

-- client ขอใช้สิทธิ์ข้าม 1 ครั้ง คืน true ถ้าหักสิทธิ์แล้ว
local function onSkip(player: Player): boolean
	local data = DataService:GetData(player)
	if not data or data.SkipTickets < 1 then
		return false
	end
	data.SkipTickets -= 1
	sync(player)
	return true
end

function PurchaseService:Init()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:FindFirstChild("SkipOpening")
	if not remote then
		-- ปกติ Rojo สร้างให้ (default.project.json) อันนี้กันไว้ตอนยังไม่ได้ sync
		remote = Instance.new("RemoteFunction")
		remote.Name = "SkipOpening"
		remote.Parent = remotes
	end
	(remote :: RemoteFunction).OnServerInvoke = onSkip
end

function PurchaseService:Start()
	MarketplaceService:BindReceiptHandler(Enum.ReceiptType.DeveloperProduct, PurchaseService.HandleReceipt)
	DataService.ProfileLoaded:Connect(sync)
	for _, player in Players:GetPlayers() do
		sync(player)
	end
end

return PurchaseService
