--!strict
-- ShirtCategories: หมวดเสื้อ (ตรงกับ Category ใน ShirtTemplates)
-- ใช้บอกว่าลูกค้ากำลังหาแนวไหน เทรนด์ของเมืองตอนนี้คือหมวดอะไร และโชว์ไอคอนบนการ์ดเสื้อ
--
-- WantWeight  = โอกาสที่ลูกค้าทั่วไปจะมาหาหมวดนี้ (0 = ไม่มีใครถามหา)
-- TrendWeight = โอกาสที่หมวดนี้จะถูกเลือกเป็นเทรนด์ (0 = ไม่เคยขึ้นเทรนด์)

export type ShirtCategory = {
	Id: string,
	Name: string,
	Icon: string,
	Color: Color3,
	WantWeight: number,
	TrendWeight: number,
}

local List: { ShirtCategory } = {
	{ Id = "Basic", Name = "เสื้อเรียบ", Icon = "👕", Color = Color3.fromRGB(150, 160, 175), WantWeight = 3, TrendWeight = 2 },
	{ Id = "Band", Name = "วงดนตรี", Icon = "🎸", Color = Color3.fromRGB(214, 84, 84), WantWeight = 3, TrendWeight = 3 },
	{ Id = "Sport", Name = "กีฬา", Icon = "⚽", Color = Color3.fromRGB(76, 168, 96), WantWeight = 2, TrendWeight = 3 },
	{ Id = "College", Name = "มหาลัย", Icon = "🎓", Color = Color3.fromRGB(92, 124, 214), WantWeight = 2, TrendWeight = 3 },
	{ Id = "Knit", Name = "ไหมพรม", Icon = "🧶", Color = Color3.fromRGB(206, 138, 74), WantWeight = 2, TrendWeight = 3 },
	{ Id = "Travel", Name = "ของที่ระลึก", Icon = "✈️", Color = Color3.fromRGB(70, 168, 190), WantWeight = 1.5, TrendWeight = 2 },
	{ Id = "Cartoon", Name = "การ์ตูน", Icon = "📺", Color = Color3.fromRGB(190, 96, 196), WantWeight = 1, TrendWeight = 1 },
	{ Id = "Grail", Name = "ของหายากสุด", Icon = "💎", Color = Color3.fromRGB(120, 210, 230), WantWeight = 0, TrendWeight = 0 },
}

local ById: { [string]: ShirtCategory } = {}
for _, category in List do
	ById[category.Id] = category
end

local ShirtCategories = {
	List = List,
	ById = ById,
}

function ShirtCategories.Get(id: string?): ShirtCategory?
	return if id then ById[id] else nil
end

return ShirtCategories
