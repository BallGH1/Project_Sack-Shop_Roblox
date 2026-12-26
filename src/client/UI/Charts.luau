-- Charts: กราฟวาดจาก Frame สำหรับหน้าหลังบ้าน (แท่งจิ๋ว แท่งซ้อน เส้นทางคนไหลผ่านขั้น แถบแบ่งส่วน) + กล่องตัวเลขตอนชี้
-- กติกา: แท่งบาง สีหนึ่งสีต่อหนึ่งความหมาย ตัวหนังสือใช้สีตัวหนังสือ แดงใช้กับ "มีปัญหา" เท่านั้น

local Theme = require(script.Parent:WaitForChild("Theme"))

local Charts = {}

local C = Theme.Colors
local CENTER = Enum.TextXAlignment.Center

Charts.Colors = {
	Main = Color3.fromRGB(200, 122, 24), -- ส้ม: คน / จำนวนหลัก
	Second = Color3.fromRGB(52, 116, 192), -- น้ำเงิน: คนใหม่
	Quiet = Color3.fromRGB(222, 205, 180), -- ช่วงที่ไม่ได้เน้น
	Bad = C.Danger,
	Good = C.Success,
	Card = Color3.fromRGB(255, 252, 246),
	Grid = Color3.fromRGB(232, 220, 201),
}
local P = Charts.Colors

function Charts.Box(parent: Instance, position: UDim2, size: UDim2, color: Color3?, radius: number?): Frame
	local frame = Instance.new("Frame")
	frame.Position = position
	frame.Size = size
	frame.BorderSizePixel = 0
	if color then
		frame.BackgroundColor3 = color
	else
		frame.BackgroundTransparency = 1
	end
	frame.Parent = parent
	if radius and radius > 0 then
		Theme.Corner(frame, radius)
	end
	return frame
end
local box = Charts.Box

---------------------------------------------------------------------
-- กล่องตัวเลขตอนชี้ (มีอันเดียวต่อหน้าต่าง)
---------------------------------------------------------------------

-- windowFrame = กรอบหน้าต่างที่มี UIScale · คืนฟังก์ชัน attach(ของที่ชี้, function() return { บรรทัด... } end)
function Charts.Tooltip(windowFrame: Frame): (GuiObject, () -> { string }) -> ()
	local tip = box(windowFrame, UDim2.new(), UDim2.fromOffset(0, 0), Color3.fromRGB(52, 38, 30), 10)
	tip.Name = "Tooltip"
	tip.AutomaticSize = Enum.AutomaticSize.XY
	tip.AnchorPoint = Vector2.new(0.5, 1)
	tip.ZIndex = 60
	tip.Visible = false
	Theme.Padding(tip, 8, 12)
	local label = Theme.Text(tip, {
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		TextSize = 16,
		LineHeight = 1.25,
		TextColor3 = Color3.fromRGB(255, 246, 230),
		ZIndex = 61,
	})
	local owner: GuiObject? = nil
	return function(target: GuiObject, lines: () -> { string })
		target.MouseEnter:Connect(function()
			owner = target
			label.Text = table.concat(lines(), "\n")
			local scale = windowFrame.AbsoluteSize.X / math.max(windowFrame.Size.X.Offset, 1)
			local at = (target.AbsolutePosition - windowFrame.AbsolutePosition) / scale
			local size = target.AbsoluteSize / scale
			tip.Position = UDim2.fromOffset(math.clamp(at.X + size.X / 2, 110, windowFrame.Size.X.Offset - 110), at.Y - 4)
			tip.Visible = true
		end)
		local function hide()
			if owner == target then
				owner = nil
				tip.Visible = false
			end
		end
		target.MouseLeave:Connect(hide)
		target.Destroying:Connect(hide)
	end
end

---------------------------------------------------------------------
-- แท่งจิ๋วในการ์ดตัวเลข: ช่วงที่เลือกเป็นสีเข้ม ก่อนหน้านั้นสีจาง
---------------------------------------------------------------------

function Charts.Mini(parent: Instance, position: UDim2, size: Vector2, values: { number }, strong: number)
	-- หลายวันเกินไปแท่งจะบางเป็นเส้นด้าย: เฉลี่ยรวมวันที่ติดกันให้เหลือไม่เกิน 15 แท่ง
	local pack = math.ceil(#values / 15)
	if pack > 1 then
		local packed = {}
		for last = #values, 1, -pack do
			local total, days = 0, 0
			for index = math.max(last - pack + 1, 1), last do
				total += values[index]
				days += 1
			end
			table.insert(packed, 1, total / days)
		end
		values, strong = packed, math.ceil(strong / pack)
	end
	local holder = box(parent, position, UDim2.fromOffset(size.X, size.Y))
	local top = 0
	for _, value in values do
		top = math.max(top, value)
	end
	local slot = size.X / #values
	for index, value in values do
		local height = if top > 0 then math.max(value / top * size.Y, 2) else 2
		box(
			holder,
			UDim2.fromOffset((index - 1) * slot, size.Y - height),
			UDim2.fromOffset(math.max(slot - 2, 1), height),
			if index > #values - strong then P.Main else P.Quiet,
			2
		)
	end
end

---------------------------------------------------------------------
-- แท่งตั้ง (ซ้อนได้หลายสี)
---------------------------------------------------------------------

export type Column = { Label: string, Parts: { number }, Cap: string?, Tip: { string }?, Quiet: boolean? }

-- เลขกลม ๆ สำหรับขีดบนสุดของแกน
local function niceTop(value: number): number
	if value <= 10 then
		return math.max(math.ceil(value / 2) * 2, 4)
	end
	local unit = 10 ^ math.floor(math.log10(value))
	for _, step in { 1.2, 1.6, 2, 3, 4, 5, 6, 8, 10 } do
		if unit * step >= value then
			return unit * step
		end
	end
	return value
end

function Charts.Columns(parent: Instance, position: UDim2, size: Vector2, columns: { Column }, colors: { Color3 }, axis: boolean, attach: (GuiObject, () -> { string }) -> ())
	local holder = box(parent, position, UDim2.fromOffset(size.X, size.Y))
	local left = if axis then 40 else 0
	local plotHeight = size.Y - 22 - 18 -- ล่าง = ป้ายวัน · บน = ตัวเลขบนแท่ง
	local top = 0
	for _, column in columns do
		local total = 0
		for _, value in column.Parts do
			total += value
		end
		top = math.max(top, total)
	end
	top = if axis then niceTop(top) else math.max(top, 1)
	if axis then
		for step = 0, 2 do
			local y = 18 + plotHeight * (1 - step / 2)
			box(holder, UDim2.fromOffset(left, y), UDim2.new(1, -left, 0, 1), P.Grid)
			Theme.Text(holder, {
				Position = UDim2.fromOffset(0, y - 9),
				Size = UDim2.fromOffset(left - 8, 18),
				TextXAlignment = Enum.TextXAlignment.Right,
				TextSize = 14,
				Font = Theme.Fonts.Body,
				TextColor3 = C.Muted,
				Text = tostring(top * step / 2),
			})
		end
	else
		box(holder, UDim2.fromOffset(0, 18 + plotHeight), UDim2.new(1, 0, 0, 1), P.Grid)
	end
	local slot = (size.X - left) / #columns
	local width = math.min(slot * 0.62, 26)
	for index, column in columns do
		local cell = box(holder, UDim2.fromOffset(left + (index - 1) * slot, 0), UDim2.fromOffset(slot, size.Y))
		cell.Active = true
		local y = 18 + plotHeight
		for part, value in column.Parts do
			if value > 0 then
				local height = math.max(value / top * plotHeight, 3)
				local gap = if part > 1 and y < 18 + plotHeight then 2 else 0
				y -= height
				box(cell, UDim2.fromOffset((slot - width) / 2, y), UDim2.fromOffset(width, math.max(height - gap, 1)), if column.Quiet then P.Quiet else colors[part], 3)
			end
		end
		if column.Cap then
			Theme.Text(cell, {
				Position = UDim2.new(0, -10, 0, y - 18),
				Size = UDim2.new(1, 20, 0, 17),
				TextXAlignment = CENTER,
				TextSize = 15,
				Text = column.Cap,
			})
		end
		Theme.Text(cell, {
			Position = UDim2.new(0, -10, 1, -19),
			Size = UDim2.new(1, 20, 0, 18),
			TextXAlignment = CENTER,
			TextSize = 14,
			Font = Theme.Fonts.Body,
			TextColor3 = C.Muted,
			Text = column.Label,
		})
		if column.Tip then
			local lines = column.Tip
			attach(cell, function()
				return lines
			end)
		end
	end
end

---------------------------------------------------------------------
-- เส้นทาง: แถบที่กว้างตามจำนวนคนที่ยังอยู่ แคบลงตรงไหน = คนหลุดตรงนั้น
---------------------------------------------------------------------

-- shares = สัดส่วนที่เหลือ (0..1) ต่อขั้น · bad = ช่วงหลังขั้นที่เท่านี้หลุดเยอะสุด (ทาแดง) nil = ไม่มี
function Charts.Flow(parent: Instance, position: UDim2, size: Vector2, shares: { number }, bad: number?): Frame
	local holder = box(parent, position, UDim2.fromOffset(size.X, size.Y))
	local slot = size.X / #shares
	local SLICE = 4
	local function heightAt(share: number): number
		return if share > 0 then math.max(share * size.Y, 4) else 2
	end
	local x = 0
	while x < size.X do
		-- ตำแหน่งนี้อยู่ระหว่างกลางช่องไหนกับช่องไหน (โค้งเฉพาะช่วงกลางระหว่างสองขั้น)
		local at = math.clamp((x + SLICE / 2) / slot + 0.5, 1, #shares)
		local from = math.min(math.floor(at), #shares - 1)
		local t = math.clamp((at - from - 0.25) / 0.5, 0, 1)
		t = t * t * (3 - 2 * t)
		local height = heightAt(shares[from]) + (heightAt(shares[from + 1]) - heightAt(shares[from])) * t
		local color = P.Main
		if bad and from == bad then
			color = P.Main:Lerp(P.Bad, math.sin(math.pi * math.clamp(at - from, 0, 1)))
		end
		local slice = box(holder, UDim2.fromOffset(x, (size.Y - height) / 2), UDim2.fromOffset(math.min(SLICE + 1, size.X - x), height), color)
		if shares[from] <= 0 and shares[from + 1] <= 0 then
			slice.BackgroundColor3 = P.Quiet
		end
		x += SLICE
	end
	return holder
end

---------------------------------------------------------------------
-- แถบแบ่งส่วน: ทั้งหมด 100% แบ่งเป็นกี่กลุ่ม
---------------------------------------------------------------------

function Charts.Split(parent: Instance, position: UDim2, width: number, parts: { { Name: string, Value: number, Color: Color3, Ink: Color3 } }, attach: (GuiObject, () -> { string }) -> ())
	local total = 0
	for _, part in parts do
		total += part.Value
	end
	local holder = box(parent, position, UDim2.fromOffset(width, 28))
	if total <= 0 then
		box(holder, UDim2.new(), UDim2.fromScale(1, 1), P.Quiet, 6)
		return
	end
	local shown = 0
	for _, part in parts do
		shown += if part.Value > 0 then 1 else 0
	end
	local x = 0
	for _, part in parts do
		if part.Value > 0 then
			local w = (width - (shown - 1) * 2) * part.Value / total
			local segment = box(holder, UDim2.fromOffset(x, 0), UDim2.fromOffset(w, 28), part.Color, 5)
			segment.Active = true
			local percent = ("%d%%"):format(math.floor(part.Value / total * 100 + 0.5))
			local text = part.Name .. "  " .. percent
			-- ชื่อไม่พอที่ก็เหลือแค่ตัวเลข ไม่พออีกก็ไม่ใส่ (ชี้ดูได้)
			local fitText = if w > 190 then text elseif w > 54 then percent else ""
			Theme.Text(segment, { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -12, 1, 0), TextSize = 16, TextColor3 = part.Ink, Text = fitText })
			attach(segment, function()
				return { part.Name, ("%d คน · %s"):format(part.Value, percent) }
			end)
			x += w + 2
		end
	end
end

return Charts
