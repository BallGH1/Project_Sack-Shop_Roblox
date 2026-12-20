--!strict
-- UIIcons: รูปไอคอนของปุ่ม UI (ไฟล์อยู่ที่ art/icons/png/<ชื่อไฟล์>.png)
-- อัปโหลดผ่าน Asset Manager แล้วเอาเลข id มาใส่ Id / ถ้า Id = 0 จะใช้อิโมจิแทนไปก่อน

export type Icon = { Id: number, Emoji: string, File: string }

local UIIcons: { [string]: Icon } = {
	Inventory = { Id = 105139585695294, Emoji = "👕", File = "hud_inventory" },
	Decor = { Id = 81707135665722, Emoji = "🔨", File = "hud_decor" },
	Album = { Id = 98369569214695, Emoji = "📖", File = "hud_album" },
	DropRate = { Id = 124057690230732, Emoji = "🎲", File = "hud_droprate" },
	CatRacks = { Id = 94234241526579, Emoji = "🧺", File = "cat_racks" },
	CatCases = { Id = 108712082896366, Emoji = "🗄️", File = "cat_cases" },
	CatWall = { Id = 105592850094521, Emoji = "🖼️", File = "cat_wall" },
	CatCounter = { Id = 0, Emoji = "🧾", File = "cat_counter" }, -- ยังไม่มีไฟล์รูป ใช้อิโมจิไปก่อน
	CatBuild = { Id = 0, Emoji = "🏗️", File = "cat_build" },
	CatDecor = { Id = 0, Emoji = "🌿", File = "cat_decor" },
	CatStorage = { Id = 0, Emoji = "📦", File = "cat_storage" },
	Saleng = { Id = 0, Emoji = "🛺", File = "hud_saleng" }, -- ปุ่มเรียกซาเล้ง ยังไม่มีไฟล์รูป
	Delivery = { Id = 0, Emoji = "📦", File = "hud_delivery" }, -- ยังไม่มีไฟล์รูป
	Quest = { Id = 0, Emoji = "🏆", File = "hud_quest" }, -- ยังไม่มีไฟล์รูป
	Manage = { Id = 0, Emoji = "🧑‍💼", File = "hud_manage" }, -- ยังไม่มีไฟล์รูป
	CatMachines = { Id = 0, Emoji = "🧼", File = "cat_machines" },
	Sound = { Id = 0, Emoji = "🎵", File = "hud_sound" }, -- ปุ่มตั้งค่าเสียง (MenuController) ยังไม่มีไฟล์รูป
}

return UIIcons
