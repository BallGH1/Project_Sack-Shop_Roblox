-- Products: ของที่ขายด้วย Robux (Developer Product ซื้อซ้ำได้)
-- Id เอามาจาก Creator Hub > Monetization > Developer Products · ราคาตั้งที่นั่น เกมดึงมาแสดงเอง
-- Id = 0 คือยังไม่ได้สร้าง ปุ่มซื้อจะไม่โผล่ในเกม

local Products = {}

Products.List = {
	-- ข้ามฉากเปิดกระสอบ 1 ใบ ไปดูผลเลย (เสื้อที่ได้เหมือนเดิม ไม่เกี่ยวกับการสุ่ม)
	SkipOpening = { Id = 3752691239 }, -- 15 Robux
}

-- รหัสสินค้า → ชื่อใน List
function Products.KeyOf(productId: number): string?
	for key, product in Products.List do
		if product.Id ~= 0 and product.Id == productId then
			return key
		end
	end
	return nil
end

return Products
