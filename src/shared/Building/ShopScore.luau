-- ShopScore: สูตรความน่าเข้า → ดาว → โอกาสที่คนเดินผ่านจะเลี้ยวเข้าร้าน (client ใช้โชว์ server ใช้ตัดสินจริง)

local Shared = script.Parent.Parent
local CustomerConfig = require(Shared.Config.CustomerConfig)

local SCORE = CustomerConfig.Score
local STARS = CustomerConfig.Stars

local ShopScore = {}

-- แต้มความสวย 0..SCORE.Beauty (ยิ่งสวยยิ่งได้เพิ่มช้าลง)
function ShopScore.BeautyPoints(beauty: number): number
	return SCORE.Beauty * beauty / (beauty + SCORE.BeautyHalf)
end

function ShopScore.StarsOf(score: number): number
	local stars = 1
	for index, tier in STARS do
		if score >= tier.Score then
			stars = index
		end
	end
	return stars
end

-- โอกาสที่คนเดินผ่านจะเลี้ยวเข้า (0..1) ไล่ขึ้นเรื่อย ๆ ระหว่างดาว ไม่ได้กระโดดเป็นขั้น
function ShopScore.EnterChance(score: number): number
	local stars = ShopScore.StarsOf(score)
	local tier, nextTier = STARS[stars], STARS[stars + 1]
	local topScore = if nextTier then nextTier.Score else 100
	local topChance = if nextTier then nextTier.Chance else CustomerConfig.MaxChance
	local t = math.clamp((score - tier.Score) / (topScore - tier.Score), 0, 1)
	return tier.Chance + (topChance - tier.Chance) * t
end

return ShopScore
