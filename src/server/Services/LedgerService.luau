-- LedgerService: จดว่าวันนี้ร้านขายได้เท่าไหร่ ใครทำอะไรไปบ้าง ลูกค้าหายไปเพราะอะไร
--   มี 2 เล่ม: Session (ตั้งแต่เข้าเกมรอบนี้) และ Away (ตั้งแต่เจ้าของออกไปไกลร้าน)
--   กลับถึงร้านแล้วส่งเล่ม Away ไปขึ้นจอ (Remotes.AwaySummary) แล้วเริ่มเล่มใหม่
-- ตัวนับ: Sold, Money, Cut, Tips, Lost_<เหตุผล>, <RoleId> (จำนวนงานของพนักงานแต่ละคน)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CustomerConfig = require(ReplicatedStorage.Shared.Config.CustomerConfig)
local StaffConfig = require(ReplicatedStorage.Shared.Config.StaffConfig)
local PlotService = require(script.Parent.PlotService)
local getRemote = require(script.Parent.Parent.Modules.Remote)

local LedgerService = {}

type Book = { [string]: number }
local session: { [Player]: Book } = {}
local away: { [Player]: { Since: number, Book: Book } } = {}

function LedgerService:Add(player: Player, key: string, amount: number?)
	local value = amount or 1
	local book = session[player]
	if not book then
		book = {}
		session[player] = book
	end
	book[key] = (book[key] or 0) + value
	local trip = away[player]
	if trip then
		trip.Book[key] = (trip.Book[key] or 0) + value
	end
end

function LedgerService:GetSession(player: Player): Book
	return session[player] or {}
end

local function distanceFromShop(player: Player): number?
	local plot = PlotService:GetPlot(player)
	local base = plot and plot.PrimaryPart
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not base or not root then
		return nil
	end
	return ((root :: BasePart).Position - base.Position).Magnitude
end

-- มีอะไรน่าเล่าไหม (ขายได้ หรือลูกค้าหาย หรือพนักงานทำงาน)
local function worthTelling(book: Book): boolean
	for key, value in book do
		if value > 0 and (key == "Sold" or key == "Delivered" or StaffConfig.Get(key) or (key:sub(1, 5) == "Lost_" and CustomerConfig.Reasons[key:sub(6)])) then
			return true
		end
	end
	return false
end

function LedgerService:Start()
	local remote = getRemote("RemoteEvent", "AwaySummary") :: RemoteEvent
	Players.PlayerRemoving:Connect(function(player)
		session[player] = nil
		away[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(1)
			for _, player in Players:GetPlayers() do
				local distance = distanceFromShop(player)
				if not distance then
					continue
				end
				local trip = away[player]
				if not trip and distance > StaffConfig.AwayDistance then
					away[player] = { Since = os.clock(), Book = {} }
				elseif trip and distance < StaffConfig.AwayDistance - 40 then
					away[player] = nil
					local elapsed = os.clock() - trip.Since
					if elapsed >= StaffConfig.AwayMinTime and worthTelling(trip.Book) then
						remote:FireClient(player, trip.Book, math.floor(elapsed))
					end
				end
			end
		end
	end)
end

return LedgerService
