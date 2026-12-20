-- AlbumService: รางวัลอัลบั้ม และประกาศของหายากให้คนทั้งเซิร์ฟรู้
--   เก็บเสื้อครบทุกแบบในหมวด ทั้งช่องธรรมดาและช่องสภาพดี → ปลดของแต่งร้านพิเศษ (FurnitureCatalog: Reward)
--   ของที่ปลดแล้วอยู่ใน Data.Rewards และบอก client ผ่าน attribute "Reward_<furnitureId>" ของผู้เล่น

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Furniture = require(ReplicatedStorage.Shared.Config.Furniture)
local ShirtCategories = require(ReplicatedStorage.Shared.Config.ShirtCategories)
local ShirtTemplates = require(ReplicatedStorage.Shared.Config.ShirtTemplates)
local DataService = require(script.Parent.DataService)
local GameEvents = require(script.Parent.Parent.Modules.GameEvents)
local Notify = require(script.Parent.Parent.Modules.Notify)

local AlbumService = {}

local function isComplete(data, categoryId: string): boolean
	for _, template in ShirtTemplates.ByCategory[categoryId] or {} do
		local page = data.Album[template.Id]
		if not data.Collection[template.Id] or not page or not page.Fine then
			return false
		end
	end
	return true
end

local function check(player: Player)
	local data = DataService:GetData(player)
	if not data then
		return
	end
	for _, def in Furniture.List do
		if def.Reward then
			if not data.Rewards[def.Id] and isComplete(data, def.Reward) then
				data.Rewards[def.Id] = true
				local category = ShirtCategories.Get(def.Reward)
				Notify(player, ("อัลบั้มหมวด%sครบแล้ว! ได้ %s ไปวางได้ฟรีในโหมดตกแต่ง"):format(if category then category.Name else "", def.DisplayName), "success")
				GameEvents.Fire(player, "AlbumReward", { Id = def.Id })
			end
			player:SetAttribute("Reward_" .. def.Id, data.Rewards[def.Id] == true)
		end
	end
end

-- เปิดได้ Mythic หรือป้ายทอง: คนอื่นในเซิร์ฟเห็นทันที (เจ้าตัวยังลุ้นอยู่หน้าเปิดกระสอบ ไม่สปอยล์)
function AlbumService:Announce(player: Player, shirts)
	for _, shirt in shirts do
		if shirt.Gold or shirt.Rarity == "Mythic" then
			local template = ShirtTemplates.Get(shirt.TemplateId)
			local name = if template then template.DisplayName else shirt.TemplateId
			for _, other in Players:GetPlayers() do
				if other ~= player then
					Notify(other, ("%s เปิดได้ %s %s!"):format(player.DisplayName, name, if shirt.Gold then "ป้ายทอง" else "(Mythic)"), "success")
				end
			end
		end
	end
end

function AlbumService:Start()
	GameEvents.Connect(function(player, name)
		if name == "AlbumNew" then
			check(player)
		end
	end)
	local function setup(player: Player)
		if DataService:WaitForData(player) then
			check(player)
		end
	end
	Players.PlayerAdded:Connect(setup)
	for _, player in Players:GetPlayers() do
		task.spawn(setup, player)
	end
end

return AlbumService
