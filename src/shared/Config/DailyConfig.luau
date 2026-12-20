--!strict
-- DailyConfig: ภารกิจรายวัน วันละ 3 ข้อ ครบแล้วได้ช่วงคนแห่ ทำติดกันหลายวันได้กระสอบ
--   Event = ชื่อเหตุการณ์ใน GameEvents · Count = นับทีละ 1 หรือนับจาก info.Amount

export type Task = { Id: string, Event: string, Icon: string, Text: string, Goals: { number }, ByAmount: boolean?, Easy: boolean? }

local DailyConfig = {}

DailyConfig.DayOffset = 7 * 3600 -- ขึ้นวันใหม่ตอนเที่ยงคืนเวลาไทย
DailyConfig.PerDay = 3

DailyConfig.Tasks = {
	{ Id = "Sell", Event = "Sold", Icon = "🏷️", Text = "ขายเสื้อ %s ตัว", Goals = { 8, 12, 16 }, Easy = true },
	{ Id = "Open", Event = "SackOpened", Icon = "✂️", Text = "เปิดกระสอบ %s ใบ", Goals = { 2, 3, 4 }, Easy = true },
	{ Id = "Hang", Event = "Displayed", Icon = "👕", Text = "แขวนเสื้อขายเอง %s ตัว", Goals = { 6, 10 }, Easy = true },
	{ Id = "Earn", Event = "Sold", Icon = "💰", Text = "ขายเสื้อได้เงินรวม ฿%s", Goals = { 1000, 2000, 3000 }, ByAmount = true, Easy = true },
	{ Id = "Deliver", Event = "Delivered", Icon = "📦", Text = "ส่งของ %s งาน", Goals = { 1, 2, 3 } },
	{ Id = "Wash", Event = "Washed", Icon = "🧺", Text = "ซักเสื้อ %s ตัว", Goals = { 3, 5 }, ByAmount = true },
	{ Id = "Sew", Event = "Sewn", Icon = "🧵", Text = "เย็บซ่อมเสื้อ %s ตัว", Goals = { 1, 2 }, ByAmount = true },
} :: { Task }

-- ทำครบติดกันกี่วันได้กระสอบอะไร (วนใหม่ทุก 7 วัน)
DailyConfig.Streak = {
	{ Days = 3, Sack = "RawCotton" },
	{ Days = 7, Sack = "Import" },
}
DailyConfig.StreakCycle = 7

local ById: { [string]: Task } = {}
for _, task in DailyConfig.Tasks do
	ById[task.Id] = task
end
function DailyConfig.Get(id: string): Task?
	return ById[id]
end

return DailyConfig
