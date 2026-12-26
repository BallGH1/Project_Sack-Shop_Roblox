-- Glyph: ไอคอนสีเดียววาดจาก Frame (ไม่ต้องอัปโหลดรูป คมทุกขนาด) ชุดเดียวกับโหมดแต่งร้าน
--   ออกแบบบนตาราง 24x24
--   {"r", x, y, w, h, มุม}  สี่เหลี่ยมทึบ     {"o", x, y, w, h, มุม, หนา}  กรอบ     {"l", x1, y1, x2, y2, หนา}  เส้น

local Glyph = {}

Glyph.Shapes = {
	Shirt = {
		{ "r", 7, 6, 10, 15, 2 },
		{ "l", 8, 7, 3.5, 11.5, 3.4 },
		{ "l", 16, 7, 20.5, 11.5, 3.4 },
		{ "r", 6.5, 4.4, 4, 3.6, 1.4 },
		{ "r", 13.5, 4.4, 4, 3.6, 1.4 },
	},
	Decor = { { "r", 6.5, 15, 11, 7, 1.8 }, { "r", 10.8, 8, 2.4, 8, 1 }, { "r", 3, 6, 8.6, 6.4, 3.2 }, { "r", 12.4, 2.5, 8.6, 6.4, 3.2 } },
	Shop = {
		{ "r", 2, 3.5, 20, 6.5, 2 },
		{ "l", 5, 10, 5, 20.5, 2.6 },
		{ "l", 19, 10, 19, 20.5, 2.6 },
		{ "l", 3, 20.5, 21, 20.5, 2.6 },
		{ "r", 9.5, 13, 5, 7.5, 1 },
	},
	Box = {
		{ "o", 3.5, 7, 17, 14, 2, 2.6 },
		{ "r", 2.5, 4, 19, 5, 1.6 },
		{ "r", 9, 11, 6, 2.6, 1.3 },
	},
	Trophy = {
		{ "r", 7, 3, 10, 9.5, 4 },
		{ "o", 2.5, 4, 7, 7, 3.5, 2.2 },
		{ "o", 14.5, 4, 7, 7, 3.5, 2.2 },
		{ "r", 10.8, 11.5, 2.4, 5, 1 },
		{ "r", 6.5, 16, 11, 4.5, 1.6 },
	},
	Book = {
		{ "o", 2.5, 4, 19, 16.5, 2.5, 2.6 },
		{ "l", 12, 4.5, 12, 20, 2.4 },
		{ "l", 5.5, 9, 9, 9, 2 },
		{ "l", 15, 9, 18.5, 9, 2 },
		{ "l", 5.5, 13, 9, 13, 2 },
	},
	Trike = {
		{ "o", 1.5, 12.5, 8.5, 8.5, 4.25, 2.4 },
		{ "o", 14, 12.5, 8.5, 8.5, 4.25, 2.4 },
		{ "r", 10.5, 6, 11, 6, 1.4 },
		{ "l", 5.8, 16.8, 11, 9, 2.4 },
		{ "l", 4, 6, 8, 6, 2.4 },
		{ "l", 6, 6, 8.5, 12, 2.4 },
	},
	Note = {
		{ "r", 14, 3, 2.8, 14, 1.4 },
		{ "r", 8, 13.5, 9, 7, 3.5 },
		{ "l", 15.5, 4, 20.5, 7, 2.8 },
	},
	Chart = { { "r", 3, 13, 4.6, 8, 1.2 }, { "r", 9.7, 8, 4.6, 13, 1.2 }, { "r", 16.4, 3, 4.6, 18, 1.2 } },
	Coin = { { "o", 2, 2, 20, 20, 10, 2.6 }, { "l", 12, 6, 12, 18, 2.4 }, { "o", 7.5, 7, 9, 5, 2.5, 2.2 }, { "o", 7.5, 12, 9, 5, 2.5, 2.2 } },
	Close = { { "l", 5.5, 5.5, 18.5, 18.5, 3.6 }, { "l", 18.5, 5.5, 5.5, 18.5, 3.6 } },
	Star = {
		{ "l", 12, 3, 14.6, 9.2, 2.6 }, { "l", 14.6, 9.2, 21, 9.6, 2.6 }, { "l", 21, 9.6, 16.2, 14, 2.6 }, { "l", 16.2, 14, 17.8, 20.4, 2.6 },
		{ "l", 17.8, 20.4, 12, 17, 2.6 }, { "l", 12, 17, 6.2, 20.4, 2.6 }, { "l", 6.2, 20.4, 7.8, 14, 2.6 }, { "l", 7.8, 14, 3, 9.6, 2.6 },
		{ "l", 3, 9.6, 9.4, 9.2, 2.6 }, { "l", 9.4, 9.2, 12, 3, 2.6 }, { "r", 8.6, 8.6, 6.8, 7.4, 3 },
	},
	Tag = { { "o", 3, 3, 18, 18, 4, 2.6 }, { "r", 6.5, 6.5, 4, 4, 2 } },
	Hanger = { { "l", 2.5, 18, 12, 10, 2.6 }, { "l", 12, 10, 21.5, 18, 2.6 }, { "l", 2.5, 18, 21.5, 18, 2.6 }, { "l", 12, 10, 12, 7, 2.4 }, { "o", 9.5, 2.5, 5, 5, 2.5, 2 } },
	Eye = { { "o", 1, 5.5, 22, 13, 7, 2.6 }, { "r", 8.6, 8.6, 6.8, 6.8, 4 } },
	Back = { { "l", 15, 4.5, 7.5, 12, 3.4 }, { "l", 7.5, 12, 15, 19.5, 3.4 } },
	Undo = { { "l", 4, 9, 9, 4, 2.8 }, { "l", 4, 9, 9, 14, 2.8 }, { "l", 4.5, 9, 15, 9, 2.8 }, { "l", 15, 9, 19, 13, 2.8 }, { "l", 19, 13, 15, 19, 2.8 }, { "l", 15, 19, 9, 19, 2.8 } },
}

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

-- วาดไอคอน: คืน Frame ชื่อ "Glyph" (AnchorPoint กลาง) ขนาด size x size
function Glyph.Draw(parent: Instance, name: string, size: number, color: Color3): Frame
	local holder = Instance.new("Frame")
	holder.Name = "Glyph"
	holder.BackgroundTransparency = 1
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Size = UDim2.fromOffset(size, size)
	local k = size / 24
	for _, s in Glyph.Shapes[name] or {} do
		local f = Instance.new("Frame")
		f.BorderSizePixel = 0
		f.BackgroundColor3 = color
		if s[1] == "l" then
			local a, b, thick = Vector2.new(s[2], s[3]), Vector2.new(s[4], s[5]), s[6]
			local mid, d = (a + b) / 2, b - a
			f.AnchorPoint = Vector2.new(0.5, 0.5)
			f.Position = UDim2.fromOffset(mid.X * k, mid.Y * k)
			f.Size = UDim2.fromOffset((d.Magnitude + thick) * k, thick * k)
			f.Rotation = math.deg(math.atan2(d.Y, d.X))
			corner(f, math.ceil(thick * k / 2))
		elseif s[1] == "o" then
			local t = s[7]
			f.BackgroundTransparency = 1
			-- เส้นขอบ UIStroke วาดออกนอกกรอบ → หดกรอบเข้าเท่าความหนา ให้ขอบนอกพอดีตาราง
			f.Position = UDim2.fromOffset((s[2] + t) * k, (s[3] + t) * k)
			f.Size = UDim2.fromOffset((s[4] - t * 2) * k, (s[5] - t * 2) * k)
			corner(f, s[6] * k)
			local stroke = Instance.new("UIStroke")
			stroke.Color = color
			stroke.Thickness = t * k
			stroke.Parent = f
		else
			f.Position = UDim2.fromOffset(s[2] * k, s[3] * k)
			f.Size = UDim2.fromOffset(s[4] * k, s[5] * k)
			corner(f, s[6] * k)
		end
		f.Parent = holder
	end
	holder.Parent = parent
	return holder
end

function Glyph.Recolor(holder: Instance, color: Color3)
	for _, d in holder:GetDescendants() do
		if d:IsA("UIStroke") then
			d.Color = color
		elseif d:IsA("Frame") then
			d.BackgroundColor3 = color
		end
	end
end

function Glyph.Has(name: string): boolean
	return Glyph.Shapes[name] ~= nil
end

return Glyph
