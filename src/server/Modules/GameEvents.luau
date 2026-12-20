-- GameEvents: บอกต่อกันในฝั่ง server ว่าผู้เล่นทำอะไรไป (ภารกิจ ทูทอเรียล และสถิติฟังจากที่นี่)
--   GameEvents.Fire(player, "Sold", { Amount = 120, ShirtId = ... })
--   GameEvents.Connect(function(player, name, info) ... end)
-- ชื่อเหตุการณ์: SackBought, SackStored, SackOpened, Displayed, Sold, Washed, Sewn, Delivered, Hired, AdBought,
--                RushStarted, FurniturePlaced, LandBought, VehicleBought, AlbumNew, AlbumReward, DailyDone,
--                TutorialStart, TutorialStep, TutorialDone, TutorialSkipped, CustomerLost, StorageFull

local GameEvents = {}

local listeners: { (Player, string, { [string]: any }) -> () } = {}

function GameEvents.Connect(callback: (Player, string, { [string]: any }) -> ())
	table.insert(listeners, callback)
end

function GameEvents.Fire(player: Player, name: string, info: { [string]: any }?)
	for _, callback in listeners do
		task.spawn(callback, player, name, info or {})
	end
end

return GameEvents
