-- Kit: ชิ้นส่วน UI ที่หน้าต่างหลายอันใช้ซ้ำ (แผง แท็บ แถบความคืบหน้า เวลา เรียก server)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Glyph = require(script.Parent:WaitForChild("Glyph"))
local Theme = require(script.Parent:WaitForChild("Theme"))

local Kit = {}

function Kit.Clock(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return ("%d:%02d"):format(s // 60, s % 60)
end

function Kit.Panel(parent: Instance, position: UDim2, size: UDim2, color: Color3?, radius: number?): Frame
	local frame = Instance.new("Frame")
	frame.Position = position
	frame.Size = size
	frame.BackgroundColor3 = color or Theme.Colors.PanelLight
	frame.BorderSizePixel = 0
	frame.Parent = parent
	Theme.Corner(frame, radius or 12)
	return frame
end

-- ใส่ไอคอนกลางวงกลม (อีโมจิที่มีลายเส้นจะวาดเป็นลายเส้นให้ ตัวอื่นโชว์อีโมจิ)
function Kit.SetBadge(circle: Frame, icon: string)
	if circle:GetAttribute("Icon") == icon then
		return
	end
	circle:SetAttribute("Icon", icon)
	for _, child in circle:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local diameter = circle.Size.X.Offset
	local name = Glyph.FromEmoji(icon)
	if name then
		local _, saturation, value = circle.BackgroundColor3:ToHSV()
		local onColor = saturation > 0.35 or value < 0.6
		local glyph = Glyph.Draw(circle, name, math.round(diameter * 0.56), if onColor then Color3.new(1, 1, 1) else Theme.Colors.Muted)
		glyph.Position = UDim2.fromScale(0.5, 0.5)
		return
	end
	Theme.Text(circle, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = math.floor(diameter * 0.55),
		Text = icon,
	})
end

function Kit.Badge(parent: Instance, position: UDim2, diameter: number, icon: string, color: Color3): Frame
	local circle = Kit.Panel(parent, position, UDim2.fromOffset(diameter, diameter), color, diameter // 2)
	Kit.SetBadge(circle, icon)
	return circle
end

-- แถบความคืบหน้า คืนฟังก์ชันตั้งค่า 0..1
function Kit.Bar(parent: Instance, position: UDim2, size: UDim2, color: Color3): (number) -> ()
	local track = Kit.Panel(parent, position, size, Theme.Colors.Backdrop, 7)
	local fill = Kit.Panel(track, UDim2.new(), UDim2.fromScale(0, 1), color, 7)
	return function(value: number)
		TweenService:Create(fill, TweenInfo.new(0.25), { Size = UDim2.fromScale(math.clamp(value, 0, 1), 1) }):Play()
	end
end

-- แถวแท็บบนสุดของหน้าต่าง: items = { { Id, Name } } คืน (ฟังก์ชันเลือกแท็บ, หน้าของแต่ละแท็บ)
-- width = ความกว้างแถวแท็บ (ไม่ใส่ = เต็มหน้าต่าง) เหลือที่ด้านขวาไว้วางปุ่มอื่นได้
function Kit.Tabs(parent: Instance, items: { { Id: string, Name: string } }, onSelect: (string) -> (), width: number?): ((string) -> (), { [string]: Frame })
	local row = Instance.new("Frame")
	row.Size = if width then UDim2.fromOffset(width, 40) else UDim2.new(1, 0, 0, 40)
	row.BackgroundTransparency = 1
	row.Parent = parent
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row

	local buttons, pages = {}, {}
	local function select(id: string)
		for key, button in buttons do
			Theme.SetButtonVariant(button, if key == id then "primary" else "secondary")
			pages[key].Visible = key == id
		end
		onSelect(id)
	end
	for index, item in items do
		local button = Theme.Button(row, item.Name, "secondary", UDim2.new(1 / #items, -8, 1, 0))
		button.Name = item.Id
		button.LayoutOrder = index
		buttons[item.Id] = button
		local page = Instance.new("Frame")
		page.Name = item.Id
		page.Position = UDim2.fromOffset(0, 50)
		page.Size = UDim2.new(1, 0, 1, -50)
		page.BackgroundTransparency = 1
		page.Visible = false
		page.Parent = parent
		pages[item.Id] = page
		button.Activated:Connect(function()
			select(item.Id)
		end)
	end
	return select, pages
end

-- เรียก RemoteFunction แบบไม่ทำให้สคริปต์พังถ้าเน็ตหลุด
function Kit.Invoke(name: string, ...: any): (...any)
	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild(name, 10) :: RemoteFunction?
	if not remote then
		return nil
	end
	local result = table.pack(pcall(remote.InvokeServer, remote, ...))
	if not result[1] then
		return nil
	end
	return table.unpack(result, 2, result.n)
end

return Kit
