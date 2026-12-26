-- MenuController: หน้าเมนูเริ่มเกม + เลือกแปลงเปิดร้าน (ขึ้นทุกครั้งที่เข้าเกม)
--
--   1. หน้าเมนู  : โลโก้ + ปุ่ม เริ่มเล่น / วิธีเล่น / ตั้งค่า / เครดิต
--                  เบื้องหลังกล้องวนโชว์จุดสำคัญในแมพ (MenuConfig.Shots) มีเพลงประกอบ
--   2. เลือกแปลง : กล้องขึ้นไปดูแผนที่รวม มีหมุดทั้ง 6 แปลง (คลิกหมุด / แถบเลขแปลงด้านล่าง / ลูกศร)
--                  → กล้องบินไปที่แปลงนั้น การ์ดบอกทำเล ระยะไปโกดัง/ร้านซักผ้า/ร้านเย็บผ้า และสถานะ ว่าง/มีเจ้าของ
--                  → "เปิดร้านที่นี่" ส่ง Remotes.PlotAction("Claim", plotId) ให้ server ตัดสิน (คนอื่นจองตัดหน้าได้)
--   3. เข้าเกม   : จอมืด → รอตัวละครไปถึงร้าน → คืนกล้อง/UI/ปุ่มควบคุม → จอสว่าง
--                  เพลงเล่นต่อ + เพิ่มปุ่ม "เสียง" (M) ในแถบซ้าย เปิดหน้าต่างตั้งค่าเสียงตัวเดียวกับในเมนู
--   เสียง        : เปิด/ปิด + ความดัง ส่งไปเก็บใน Data.Settings (Remotes.SaveSettings) เข้าเกมครั้งหน้าใช้ค่าเดิม
--
-- ระหว่างอยู่ในเมนู: ซ่อน ScreenGui อื่นทั้งหมด, ปิด CoreGui, ปิดปุ่ม E (ProximityPrompt), ล็อกการเดิน
--   และตั้ง player attribute "InMenu" = true (HudController ใช้กันปุ่มลัด)

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local StarterGui = game:GetService("StarterGui")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local Theme = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Theme"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))
local HudController = require(script.Parent:WaitForChild("HudController")) -- ใช้หลังเข้าร้าน (ตอนนั้น HUD Start แล้ว)
local MenuConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("MenuConfig"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local MenuController = {}

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local C = Theme.Colors
local D = Theme.Dark -- ตัวหนังสือที่ลอยอยู่บนภาพฉากมืด

local DESIGN = Vector2.new(1180, 680) -- ขนาดจอที่ออกแบบไว้ (เล็กลง = UI ใหญ่ขึ้นบนจอจริง)
local SMOOTH = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local HINT_OVERVIEW = "คลิกหมุดบนแผนที่ หรือเลขแปลงด้านล่าง เพื่อดูทำเลใกล้ ๆ"
local RED = C.Danger

type PlotEntry = {
	Id: number,
	Model: Model,
	Base: BasePart,
	Pin: BillboardGui?,
	PinStatus: TextLabel?,
	PinDot: Frame?,
	Chip: TextButton?,
}

local mode = "title" -- "title" | "picker" | "entering" | "done"
local gui: ScreenGui
local fade: Frame -- จอมืดทั้งจอ (ตอนเปิดเกม / ตอนเข้าร้าน)
local sceneFade: Frame -- มืดเฉพาะภาพฉากหลัง (ตอนเปลี่ยนช็อต) ปุ่ม/โลโก้ยังเห็นปกติ
local sceneFadeTween: Tween? = nil
local titleScreen: Frame
local pickerScreen: Frame
local captionTitle: TextLabel
local captionSub: TextLabel
local captionFrame: Frame
local dots: { Frame } = {}
local startButton: TextButton
local statusLabel: TextLabel

local renderConnection: RBXScriptConnection? = nil
local flyThread: thread? = nil
local currentShot: MenuConfig.Shot? = nil
local shotStart = 0
local fadeTween: Tween? = nil

local camCF: CFrame? = nil
local focusIndex: number? = nil -- nil = แผนที่รวม
local focusStart = 0
local plots: { PlotEntry } = {}
local plotById: { [number]: PlotEntry } = {}
local highlight: Highlight? = nil

local music: Sound? = nil
-- ค่าเสียง: server ส่งค่าที่ผู้เล่นเคยตั้งไว้มาทาง attribute MusicOn / MusicVolume ตอนโหลดข้อมูล
local settings = {
	MusicVolume = MenuConfig.MusicVolume,
	MusicOn = true,
	SfxOn = true,
}
local refreshSoundUI: () -> () = function() end -- หน้าต่างตั้งค่าเสียงใส่ฟังก์ชันจริงตอนสร้าง

-- ของที่ปิดไว้ตอนอยู่ในเมนู (คืนตอนออก)
local hiddenGuis: { [LayerCollector]: boolean } = {}
local guiAddedConnection: RBXScriptConnection? = nil
local savedAtmosphere: { Density: number, Haze: number }? = nil
local controls: any = nil
local connections: { RBXScriptConnection } = {}

-- picker UI
local headerCount: TextLabel
local card: Frame
local cardNumber: TextLabel
local cardStatus: TextLabel
local cardName: TextLabel
local cardBlurb: TextLabel
local cardDistances: Frame
local cardError: TextLabel
local claimButton: TextButton
local overviewButton: TextButton
local overviewHolder: Frame
local hintLabel: TextLabel
local busy = false
local confirm: () -> () -- ประกาศไว้ก่อน (ปุ่มในการ์ดถูกสร้างก่อนฟังก์ชันนี้)

---------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------

local function scaleFor(v: Vector2): number
	return math.clamp(math.min(v.X / DESIGN.X, v.Y / DESIGN.Y), 0.55, 1.4)
end

local function fullViewport(): Vector2
	local cam = workspace.CurrentCamera
	return if cam then cam.ViewportSize else Vector2.new(1280, 720)
end

-- UIScale ตามจอเต็ม (gui นี้ IgnoreGuiInset)
local function autoScale(object: GuiObject, height: number?)
	local scale = Instance.new("UIScale")
	scale.Parent = object
	local function update()
		local v = fullViewport()
		scale.Scale = if height then math.min(scaleFor(v), v.Y * 0.95 / height) else scaleFor(v) -- height = ความสูงเต็มที่ต้องไม่ล้นจอ
	end
	update()
	Theme.OnViewportChanged(update)
end

local function frame(parent: Instance, props: { [string]: any }): Frame
	local f = Instance.new("Frame")
	f.BackgroundTransparency = 1
	f.BorderSizePixel = 0
	for k, v in props do
		(f :: any)[k] = v
	end
	f.Parent = parent
	return f
end

-- ปุ่มในเมนู: hover ขยายเด้ง ๆ แบบ Theme.Button (ขยาย 4% / กดยุบ 5%) แต่ต้องขยายจากกลางปุ่ม
--   UIScale ขยายโดยยึด AnchorPoint ของปุ่ม ปุ่มที่ยึดมุมซ้ายจึงขยายไปทางขวาจนล้นกรอบ
--   → ใส่ปุ่มในกรอบใส (holder) แล้วตรึงปุ่มไว้กลางกรอบ ปุ่มจะขยายออกสองข้างเท่ากัน
--   ตำแหน่ง/ขนาด/ลำดับใน layout ตั้งที่ holder ส่วนสี/ตัวหนังสือตั้งที่ปุ่ม
local function menuButton(parent: Instance, text: string, variant: string, size: UDim2): (TextButton, Frame)
	local holder = Instance.new("Frame")
	holder.Name = "ButtonHolder"
	holder.BackgroundTransparency = 1
	holder.BorderSizePixel = 0
	holder.Size = size
	holder.Parent = parent
	local button = Theme.Button(holder, text, variant, UDim2.fromScale(1, 1))
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	button.Position = UDim2.fromScale(0.5, 0.5)
	return button, holder
end

-- เปลี่ยนความมนของปุ่ม
local function roundButton(button: GuiButton, radius: number)
	local corner = button:FindFirstChildOfClass("UICorner")
	if corner then
		corner.CornerRadius = UDim.new(0, radius)
	end
end

local function textStroke(label: TextLabel, color: Color3, thickness: number)
	local s = Instance.new("UIStroke")
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	s.Color = color
	s.Thickness = thickness
	s.Parent = label
end

local function setFade(target: number, duration: number)
	if fadeTween then
		fadeTween:Cancel()
	end
	fadeTween = TweenService:Create(fade, TweenInfo.new(duration, Enum.EasingStyle.Sine), { BackgroundTransparency = target })
	fadeTween:Play()
end

local function setSceneFade(target: number, duration: number)
	if sceneFadeTween then
		sceneFadeTween:Cancel()
	end
	sceneFadeTween = TweenService:Create(sceneFade, TweenInfo.new(duration, Enum.EasingStyle.Sine), { BackgroundTransparency = target })
	sceneFadeTween:Play()
end

local function formatMeters(studs: number): string
	local meters = studs * MenuConfig.MetersPerStud
	return ("≈%d ม."):format(math.max(10, math.floor(meters / 10 + 0.5) * 10))
end

local function findPath(path: { string }): Instance?
	local node: Instance? = workspace
	for _, name in path do
		node = node and node:FindFirstChild(name)
	end
	return node
end

local function pivotPosition(instance: Instance): Vector3?
	if instance:IsA("Model") then
		return instance:GetPivot().Position
	elseif instance:IsA("BasePart") then
		return instance.Position
	end
	local sum, n = Vector3.zero, 0
	for _, d in instance:GetDescendants() do
		if d:IsA("BasePart") then
			sum += d.Position
			n += 1
			if n >= 200 then
				break
			end
		end
	end
	return if n > 0 then sum / n else nil
end

---------------------------------------------------------------------
-- ซ่อน/คืน ของในเกมระหว่างอยู่ในเมนู
---------------------------------------------------------------------

local function hideLayer(layer: Instance)
	if layer == gui or not layer:IsA("LayerCollector") then
		return
	end
	if layer:GetAttribute("MenuUI") then
		return
	end
	if layer.Enabled then
		layer.Enabled = false
		hiddenGuis[layer] = true
	end
end

-- streaming: ขอให้ server ส่งแมพรอบจุดที่กล้องจะไปดูมาก่อน (กล้องอยู่ไกลตัวละคร)
local function streamAround(position: Vector3)
	if not workspace.StreamingEnabled then
		return
	end
	task.spawn(pcall, player.RequestStreamAroundAsync, player, position, 5)
end

local labelWatch: RBXScriptConnection? = nil
local function hideLabel(d: Instance)
	if d:IsA("BillboardGui") and d.Enabled then
		d.Enabled = false
		d:SetAttribute("MenuHidden", true)
	end
end

local function setWorldLabels(visible: boolean)
	if labelWatch then
		labelWatch:Disconnect()
		labelWatch = nil
	end
	if not visible then
		-- ป้ายที่เพิ่งโหลดเข้ามาทีหลัง (streaming) อาจมาหลังตัวแมพเอง จึงฟังทั้ง workspace
		labelWatch = workspace.DescendantAdded:Connect(function(d)
			if d:IsA("BillboardGui") and (d:FindFirstAncestor("Map") or d:FindFirstAncestor("Factory")) then
				hideLabel(d)
			end
		end)
	end
	-- ป้ายลอยชื่อสถานที่/แปลงในแมพ บังภาพตอนวนกล้อง ซ่อนไว้ก่อน (เฉพาะเครื่องเรา)
	for _, root in { workspace:FindFirstChild("Map"), workspace:FindFirstChild("Factory") } do
		if root then
			for _, d in root:GetDescendants() do
				if d:IsA("BillboardGui") then
					if not visible then
						hideLabel(d)
					elseif d:GetAttribute("MenuHidden") then
						d.Enabled = true
						d:SetAttribute("MenuHidden", nil)
					end
				end
			end
		end
	end
end

local function setCoreGui(enabled: boolean)
	for _ = 1, 10 do
		local ok = pcall(function()
			StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, enabled)
		end)
		if ok then
			return
		end
		task.wait(0.2)
	end
end

local function setControls(enabled: boolean)
	if not controls then
		local ok, module = pcall(function()
			return require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule", 10))
		end)
		if ok and module then
			controls = module:GetControls()
		end
	end
	if controls then
		if enabled then
			controls:Enable()
		else
			controls:Disable()
		end
	end
end

local function enterMenuState()
	player:SetAttribute("InMenu", true)
	for _, child in playerGui:GetChildren() do
		hideLayer(child)
	end
	guiAddedConnection = playerGui.ChildAdded:Connect(function(child)
		-- controller อื่นสร้าง gui ทีหลัง: รอให้ตั้งค่าเสร็จก่อนค่อยซ่อน
		task.defer(hideLayer, child)
	end)
	task.spawn(setCoreGui, false)
	ProximityPromptService.Enabled = false
	task.spawn(setControls, false)
	setWorldLabels(false)
end

local function leaveMenuState()
	if guiAddedConnection then
		guiAddedConnection:Disconnect()
		guiAddedConnection = nil
	end
	for layer in hiddenGuis do
		if layer.Parent then
			layer.Enabled = true
		end
	end
	table.clear(hiddenGuis)
	task.spawn(setCoreGui, true)
	ProximityPromptService.Enabled = true
	setControls(true)
	setWorldLabels(true)
	player:SetAttribute("InMenu", nil)
end

local function setAtmosphere(clear: boolean)
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if not atmosphere then
		return
	end
	if clear then
		if not savedAtmosphere then
			savedAtmosphere = { Density = atmosphere.Density, Haze = atmosphere.Haze }
		end
		TweenService:Create(atmosphere, TweenInfo.new(1.6, Enum.EasingStyle.Sine), {
			Density = MenuConfig.Overview.AtmosphereDensity,
			Haze = MenuConfig.Overview.AtmosphereHaze,
		}):Play()
	elseif savedAtmosphere then
		TweenService:Create(atmosphere, TweenInfo.new(1.2, Enum.EasingStyle.Sine), savedAtmosphere):Play()
		savedAtmosphere = nil
	end
end

---------------------------------------------------------------------
-- เพลง
---------------------------------------------------------------------

local function startMusic()
	if MenuConfig.MusicId <= 0 then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = "MenuMusic"
	sound.SoundId = "rbxassetid://" .. MenuConfig.MusicId
	sound.Looped = true
	sound.Volume = 0
	sound.Parent = SoundService
	music = sound
	if settings.MusicOn then
		sound:Play()
		TweenService:Create(sound, TweenInfo.new(2.5), { Volume = settings.MusicVolume }):Play()
	end
end

-- ปรับเพลงตามค่าปัจจุบัน (ปิดเพลง = ค่อย ๆ เบาลงแล้วหยุดไว้ เปิดใหม่เล่นต่อจากเดิม)
local musicTween: Tween? = nil
local function applyMusicVolume()
	local sound = music
	if not sound then
		return
	end
	if musicTween then
		musicTween:Cancel()
	end
	local target = if settings.MusicOn then settings.MusicVolume else 0
	if target > 0 and not sound.IsPlaying then
		if sound.TimePosition > 0 then
			sound:Resume()
		else
			sound:Play()
		end
	end
	local tween = TweenService:Create(sound, TweenInfo.new(0.4), { Volume = target })
	musicTween = tween
	tween.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed and target == 0 and sound.IsPlaying then
			sound:Pause()
		end
	end)
	tween:Play()
end

-- บันทึกค่าเสียงลง server (รอให้ผู้เล่นเลื่อนเสร็จสักครู่ค่อยส่งครั้งเดียว)
local saveToken = 0
local function saveSettings()
	saveToken += 1
	local token = saveToken
	task.delay(0.8, function()
		if token ~= saveToken then
			return
		end
		local remote = Remotes:FindFirstChild("SaveSettings")
		if remote and remote:IsA("RemoteEvent") then
			remote:FireServer({ SfxOn = settings.SfxOn, MusicOn = settings.MusicOn, MusicVolume = settings.MusicVolume })
		end
	end)
end

-- ค่าที่ผู้เล่นเคยตั้งไว้ (server ใส่ attribute ก่อน DataLoaded)
local function loadSavedSettings()
	local on = player:GetAttribute("MusicOn")
	local volume = player:GetAttribute("MusicVolume")
	if type(on) == "boolean" then
		settings.MusicOn = on
	end
	settings.SfxOn = player:GetAttribute("SfxOn") ~= false
	if type(volume) == "number" then
		settings.MusicVolume = math.clamp(volume, 0, 1)
	end
	refreshSoundUI()
	applyMusicVolume()
end

---------------------------------------------------------------------
-- กล้อง
---------------------------------------------------------------------

local function shotCFrame(shot: MenuConfig.Shot, alpha: number): CFrame
	local e = alpha * alpha * (3 - 2 * alpha) * 0.6 + alpha * 0.4 -- เลื่อนสม่ำเสมอ เริ่ม/จบนุ่มนิดหน่อย
	return CFrame.lookAt(shot.From:Lerp(shot.To, e), shot.LookFrom:Lerp(shot.LookTo, e))
end

local function overviewCFrame(): CFrame
	return CFrame.lookAt(MenuConfig.Overview.Position, MenuConfig.Overview.LookAt)
end

local function plotCFrame(entry: PlotEntry, t: number): CFrame
	local base = entry.Base
	local center = base.Position
	local front = base.CFrame.LookVector -- หน้าร้าน = -Z ของ Base
	local yaw = math.sin(t * 0.22) * math.rad(14) -- ส่ายกล้องช้า ๆ ให้ภาพมีชีวิต
	local rotation = CFrame.Angles(0, yaw, 0)
	local dir = rotation:VectorToWorldSpace(front)
	local right = rotation:VectorToWorldSpace(base.CFrame.RightVector)
	local position = center + dir * 84 + right * 24 + Vector3.new(0, 52, 0)
	-- มองจุดหน้าร้าน (ระหว่างร้านกับกล้อง) ให้ตัวร้านอยู่ครึ่งบนของจอ ไม่โดนการ์ดด้านล่างบัง
	return CFrame.lookAt(position, center + front * 34 + Vector3.new(0, -4, 0))
end

local function onRender(dt: number)
	local cam = workspace.CurrentCamera
	if not cam or mode == "done" then
		return
	end
	cam.CameraType = Enum.CameraType.Scriptable
	if mode == "title" then
		if currentShot then
			local alpha = math.clamp((os.clock() - shotStart) / currentShot.Duration, 0, 1)
			camCF = shotCFrame(currentShot, alpha)
		end
	else
		local target
		if focusIndex and plotById[focusIndex] then
			target = plotCFrame(plotById[focusIndex], os.clock() - focusStart)
		else
			target = overviewCFrame()
		end
		local current = camCF or cam.CFrame
		camCF = current:Lerp(target, 1 - math.exp(-dt * 2.4))
	end
	if camCF then
		cam.CFrame = camCF
	end
end

---------------------------------------------------------------------
-- หน้าเมนู: วนโชว์แมพ
---------------------------------------------------------------------

local function setCaption(index: number, shot: MenuConfig.Shot)
	captionTitle.Text = shot.Title
	captionSub.Text = shot.Subtitle
	captionFrame.Position = UDim2.new(1, -36, 1, -26)
	captionFrame.GroupTransparency = 1
	TweenService:Create(captionFrame, TweenInfo.new(0.8, Enum.EasingStyle.Quad), {
		GroupTransparency = 0,
		Position = UDim2.new(1, -36, 1, -36),
	}):Play()
	for i, dot in dots do
		local active = i == index
		TweenService:Create(dot, SMOOTH, {
			Size = UDim2.fromOffset(if active then 26 else 8, 8),
			BackgroundTransparency = if active then 0 else 0.55,
		}):Play()
	end
end

local function flyover()
	local shots = MenuConfig.Shots
	local index = 1
	while mode == "title" do
		local shot = shots[index]
		currentShot = shot
		streamAround(shot.LookFrom:Lerp(shot.LookTo, 0.5))
		local nextShot = shots[index % #shots + 1]
		streamAround(nextShot.LookFrom:Lerp(nextShot.LookTo, 0.5))
		shotStart = os.clock()
		setCaption(index, shot)
		setSceneFade(1, MenuConfig.FadeTime)
		task.wait(math.max(0.5, shot.Duration - MenuConfig.FadeTime))
		if mode ~= "title" then
			break
		end
		setSceneFade(0, MenuConfig.FadeTime) -- มืดแค่ฉากหลัง ปุ่มยังกดได้
		task.wait(MenuConfig.FadeTime)
		index = index % #shots + 1
	end
end

---------------------------------------------------------------------
-- หน้าต่าง วิธีเล่น / ตั้งค่า / เครดิต
---------------------------------------------------------------------

local howToWindow, settingsWindow, creditsWindow

local function buildHowTo()
	howToWindow = Theme.Window(gui, {
		Name = "HowToWindow",
		Title = "วิธีเล่น",
		Subtitle = "จากกระสอบเก่า สู่ร้านมือสองในฝัน",
		Glyph = "Book",
		GlyphColor = Color3.fromRGB(64, 118, 190),
		DesignSize = Vector2.new(1108, 560),
	})
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(256, 206)
	grid.CellPadding = UDim2.fromOffset(12, 12)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.Parent = howToWindow.Body
	for i, step in MenuConfig.HowToPlay do
		local cell = frame(howToWindow.Body, {
			LayoutOrder = i,
			BackgroundTransparency = 0,
			BackgroundColor3 = C.PanelLight,
		})
		Theme.Corner(cell, 12)
		Theme.Stroke(cell, C.Stroke, 1.5)
		Theme.Padding(cell, 14)
		local num = Theme.Text(cell, {
			Size = UDim2.fromOffset(30, 30),
			BackgroundTransparency = 0,
			BackgroundColor3 = C.Accent,
			TextColor3 = Color3.fromRGB(46, 28, 8),
			Font = Theme.Fonts.Title,
			TextSize = 18,
			Text = tostring(i),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		Theme.Corner(num, 15)
		local badge = Kit.Badge(cell, UDim2.fromScale(1, 0), 46, step.Icon, C.PanelLighter)
		badge.AnchorPoint = Vector2.new(1, 0)
		Theme.Text(cell, {
			Position = UDim2.fromOffset(0, 50),
			Size = UDim2.new(1, 0, 0, 26),
			Font = Theme.Fonts.Title,
			TextSize = 21,
			TextColor3 = C.AccentDark,
			Text = step.Title,
		})
		Theme.Text(cell, {
			Position = UDim2.fromOffset(0, 82),
			Size = UDim2.new(1, 0, 1, -82),
			Font = Theme.Fonts.Body,
			TextSize = 17,
			TextColor3 = C.Text,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			Text = step.Text,
		})
	end
end

-- คืน setter ไว้ตั้งค่าใหม่จากโค้ด (เช่น ค่าที่โหลดจาก server) โดยไม่เรียก onChanged
local function makeSlider(parent: Instance, initial: number, onChanged: (number) -> ()): (number) -> ()
	local bar = frame(parent, {
		Size = UDim2.new(1, -70, 0, 10),
		Position = UDim2.new(0, 0, 0.5, -5),
		BackgroundTransparency = 0,
		BackgroundColor3 = C.PanelLighter,
		Active = true,
	})
	Theme.Corner(bar, 5)
	local fill = frame(bar, { BackgroundTransparency = 0, BackgroundColor3 = C.Accent, Size = UDim2.fromScale(initial, 1) })
	Theme.Corner(fill, 5)
	local knob = frame(bar, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(initial, 0.5),
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.new(1, 1, 1),
	})
	Theme.Corner(knob, 12)
	Theme.Stroke(knob, C.AccentDark, 2)
	local valueLabel = Theme.Text(parent, {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(56, 24),
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = ("%d%%"):format(initial * 100),
	})

	local dragging = false
	local function show(alpha: number)
		fill.Size = UDim2.fromScale(alpha, 1)
		knob.Position = UDim2.fromScale(alpha, 0.5)
		valueLabel.Text = ("%d%%"):format(alpha * 100)
	end
	local function update(x: number)
		local alpha = math.clamp((x - bar.AbsolutePosition.X) / math.max(1, bar.AbsoluteSize.X), 0, 1)
		alpha = math.floor(alpha * 20 + 0.5) / 20
		show(alpha)
		onChanged(alpha)
	end
	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			update(input.Position.X)
		end
	end)
	-- ไม่ใส่ใน connections: หน้าต่างเสียงยังใช้ต่อหลังเข้าร้าน
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			update(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	return show
end

local function settingRow(parent: Instance, order: number, title: string, subtitle: string): Frame
	local row = frame(parent, {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 76),
		BackgroundTransparency = 0,
		BackgroundColor3 = C.PanelLight,
	})
	Theme.Corner(row, 12)
	Theme.Padding(row, 12, 16)
	Theme.Text(row, { Size = UDim2.new(0.45, 0, 0, 28), TextSize = 22, Text = title })
	Theme.Text(row, {
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(0.45, 0, 0, 22),
		Font = Theme.Fonts.Body,
		TextSize = 16,
		TextColor3 = C.Muted,
		Text = subtitle,
	})
	return frame(row, { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0.52, 0, 1, 0) })
end

local function buildSettings()
	settingsWindow = Theme.Window(gui, {
		Name = "SettingsWindow",
		Title = "ตั้งค่าเสียง",
		Subtitle = "ปรับแล้วจำไว้ให้ เข้าเกมครั้งหน้าก็ใช้ค่าเดิม",
		Glyph = "Note",
		GlyphColor = Color3.fromRGB(122, 94, 190),
		DesignSize = Vector2.new(620, 360),
	})
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 12)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = settingsWindow.Body

	local toggleSlot = settingRow(settingsWindow.Body, 1, "เพลงประกอบ", if MenuConfig.MusicId > 0 then "เปิด/ปิดเพลงทั้งในเมนูและในเกม" else "ยังไม่ได้ใส่เพลง")
	local toggle, toggleHolder = menuButton(toggleSlot, "", "secondary", UDim2.fromOffset(130, 44))
	toggleHolder.AnchorPoint = Vector2.new(1, 0.5)
	toggleHolder.Position = UDim2.new(1, -4, 0.5, 0) -- เว้นขอบนิดให้ตอนขยายไม่ชนขอบแถว

	local volumeSlot = settingRow(settingsWindow.Body, 2, "ความดังเพลง", "เลื่อนเพื่อปรับ")
	local setSlider = makeSlider(volumeSlot, settings.MusicVolume, function(value)
		settings.MusicVolume = value
		if value > 0 and not settings.MusicOn then
			settings.MusicOn = true -- เลื่อนเสียงขึ้น = เปิดเพลงให้เลย
		end
		refreshSoundUI()
		applyMusicVolume()
		saveSettings()
	end)

	local sfxSlot = settingRow(settingsWindow.Body, 3, "เสียงในร้าน", "คิดเงิน เปิดกระสอบ ของหายาก")
	local sfx, sfxHolder = menuButton(sfxSlot, "", "secondary", UDim2.fromOffset(130, 44))
	sfxHolder.AnchorPoint = Vector2.new(1, 0.5)
	sfxHolder.Position = UDim2.new(1, -4, 0.5, 0)
	sfx.Activated:Connect(function()
		settings.SfxOn = not settings.SfxOn
		player:SetAttribute("SfxOn", settings.SfxOn) -- มีผลทันที ไม่ต้องรอ server
		refreshSoundUI()
		saveSettings()
	end)

	refreshSoundUI = function()
		sfx.Text = if settings.SfxOn then "เปิดอยู่" else "ปิดอยู่"
		Theme.SetButtonVariant(sfx, if settings.SfxOn then "success" else "secondary")
		toggle.Text = if settings.MusicOn then "เปิดอยู่" else "ปิดอยู่"
		Theme.SetButtonVariant(toggle, if settings.MusicOn then "success" else "secondary")
		setSlider(settings.MusicVolume)
	end
	refreshSoundUI()
	toggle.Activated:Connect(function()
		settings.MusicOn = not settings.MusicOn
		if settings.MusicOn and settings.MusicVolume <= 0 then
			settings.MusicVolume = MenuConfig.MusicVolume
		end
		refreshSoundUI()
		applyMusicVolume()
		saveSettings()
	end)
end

local function buildCredits()
	creditsWindow = Theme.Window(gui, {
		Name = "CreditsWindow",
		Title = "เครดิต",
		Subtitle = MenuConfig.GameTitle .. " " .. MenuConfig.GameTitle2,
		Glyph = "Star",
		GlyphColor = Color3.fromRGB(226, 150, 46),
		DesignSize = Vector2.new(560, 420),
	})
	local scroll = Theme.Scroll(creditsWindow.Body)
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 16)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.Parent = scroll
	for i, entry in MenuConfig.Credits do
		local block = frame(scroll, { LayoutOrder = i, Size = UDim2.new(1, -12, 0, 0), AutomaticSize = Enum.AutomaticSize.Y })
		local inner = Instance.new("UIListLayout")
		inner.Padding = UDim.new(0, 4)
		inner.SortOrder = Enum.SortOrder.LayoutOrder
		inner.HorizontalAlignment = Enum.HorizontalAlignment.Center
		inner.Parent = block
		Theme.Text(block, {
			LayoutOrder = 0,
			Size = UDim2.new(1, 0, 0, 22),
			Font = Theme.Fonts.Bold,
			TextSize = 15,
			TextColor3 = C.AccentDark,
			TextXAlignment = Enum.TextXAlignment.Center,
			Text = entry.Role,
		})
		for j, name in entry.Names do
			Theme.Text(block, {
				LayoutOrder = j,
				Size = UDim2.new(1, 0, 0, 28),
				Font = Theme.Fonts.Title,
				TextSize = 22,
				TextXAlignment = Enum.TextXAlignment.Center,
				Text = name,
			})
		end
	end
end

---------------------------------------------------------------------
-- หน้าเมนู: layout
---------------------------------------------------------------------

local function buildTitleScreen()
	titleScreen = frame(gui, { Name = "Title", Size = UDim2.fromScale(1, 1) })

	-- จอมืดตอนเปลี่ยนช็อต: ลูกตัวแรกของหน้าเมนู จึงอยู่ใต้โลโก้/ปุ่มทั้งหมด (มืดแค่ภาพฉาก)
	sceneFade = frame(titleScreen, {
		Name = "SceneFade",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.new(0, 0, 0),
	})

	-- เงามืดด้านซ้าย + ล่าง ให้ตัวหนังสืออ่านง่ายบนภาพแมพ
	local shadeLeft = frame(titleScreen, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 0, BackgroundColor3 = Color3.new(0, 0, 0) })
	local gl = Instance.new("UIGradient")
	gl.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.38, 0.55),
		NumberSequenceKeypoint.new(0.7, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	gl.Parent = shadeLeft
	local shadeBottom = frame(titleScreen, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 0, BackgroundColor3 = Color3.new(0, 0, 0) })
	local gb = Instance.new("UIGradient")
	gb.Rotation = 90
	gb.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.65, 1),
		NumberSequenceKeypoint.new(1, 0.35),
	})
	gb.Parent = shadeBottom

	-- คอลัมน์ซ้าย: โลโก้ + ปุ่ม
	local column = frame(titleScreen, {
		Name = "Column",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0.06, 0, 0.5, 0),
		Size = UDim2.fromOffset(540, 640),
	})
	autoScale(column, 640)

	local tag = Theme.Text(column, {
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 0.15,
		BackgroundColor3 = D.AccentDark,
		TextColor3 = D.Text,
		Font = Theme.Fonts.Bold,
		TextSize = 19,
		Text = "ร้านเสื้อมือสอง",
	})
	Theme.Corner(tag, 17)
	Theme.Padding(tag, 0, 14)

	local logo = frame(column, { Position = UDim2.fromOffset(0, 40), Size = UDim2.fromOffset(540, 170) })
	local title1 = Theme.Text(logo, {
		Size = UDim2.new(1, 0, 0, 86),
		Font = Theme.Fonts.Title,
		TextSize = 78,
		TextColor3 = D.Accent,
		Text = MenuConfig.GameTitle,
	})
	textStroke(title1, Color3.fromRGB(58, 30, 6), 4)
	local shine = Instance.new("UIGradient")
	shine.Rotation = 90
	shine.Color = ColorSequence.new(Color3.fromRGB(255, 236, 170), Color3.fromRGB(240, 150, 40))
	shine.Parent = title1
	local title2 = Theme.Text(logo, {
		Position = UDim2.fromOffset(4, 78),
		Size = UDim2.new(1, 0, 0, 74),
		Font = Theme.Fonts.Title,
		TextSize = 66,
		TextColor3 = D.Text,
		Text = MenuConfig.GameTitle2,
	})
	textStroke(title2, Color3.fromRGB(58, 30, 6), 4)
	-- โลโก้นิ่ง ๆ (เคยมีแอนิเมชันย่อ/ขยาย แต่ตัวหนังสือถูกวาดใหม่ทุกเฟรมเลยดูสั่น)

	Theme.Text(column, {
		Position = UDim2.fromOffset(2, 214),
		Size = UDim2.new(1, 0, 0, 30),
		Font = Theme.Fonts.Body,
		TextSize = 23,
		TextColor3 = D.Text,
		TextTransparency = 0.05,
		Text = MenuConfig.Tagline,
	})

	local buttons = frame(column, { Position = UDim2.fromOffset(0, 278), Size = UDim2.fromOffset(400, 340) })
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 12)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = buttons

	local startHolder
	startButton, startHolder = menuButton(buttons, "เริ่มเล่น", "primary", UDim2.fromOffset(400, 74))
	startHolder.LayoutOrder = 1
	startButton.Font = Theme.Fonts.Title
	startButton.TextSize = 34

	statusLabel = Theme.Text(buttons, {
		LayoutOrder = 2,
		Size = UDim2.fromOffset(400, 24),
		Font = Theme.Fonts.Body,
		TextSize = 18,
		TextColor3 = D.Muted,
		Text = "",
	})

	local function secondary(order: number, glyph: string, text: string, onClick: () -> ())
		local b, holder = menuButton(buttons, text, "secondary", UDim2.fromOffset(340, 58))
		holder.LayoutOrder = order
		b.TextSize = 23
		Theme.Padding(b, 0, 22)
		Theme.ButtonIcon(b, glyph, text, 26, true)
		b.Activated:Connect(onClick)
		return b
	end
	secondary(3, "Book", "วิธีเล่น", function()
		howToWindow:Toggle()
	end)
	secondary(4, "Gear", "ตั้งค่า", function()
		settingsWindow:Toggle()
	end)
	secondary(5, "Star", "เครดิต", function()
		creditsWindow:Toggle()
	end)

	-- ป้ายชื่อสถานที่ มุมขวาล่าง
	local captionHolder = frame(titleScreen, { Size = UDim2.fromScale(1, 1) })
	captionFrame = Instance.new("CanvasGroup")
	captionFrame.Name = "Caption"
	captionFrame.AnchorPoint = Vector2.new(1, 1)
	captionFrame.Position = UDim2.new(1, -36, 1, -36)
	captionFrame.Size = UDim2.fromOffset(520, 112)
	captionFrame.BackgroundTransparency = 1
	captionFrame.Parent = captionHolder
	autoScale(captionFrame)
	local bar = frame(captionFrame, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(6, 74),
		BackgroundTransparency = 0,
		BackgroundColor3 = D.Accent,
	})
	Theme.Corner(bar, 3)
	captionTitle = Theme.Text(captionFrame, {
		Size = UDim2.new(1, -22, 0, 44),
		Font = Theme.Fonts.Title,
		TextSize = 38,
		TextColor3 = D.Text,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "",
	})
	textStroke(captionTitle, Color3.new(0, 0, 0), 1.5)
	captionSub = Theme.Text(captionFrame, {
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, -22, 0, 26),
		Font = Theme.Fonts.Body,
		TextSize = 21,
		TextColor3 = D.Text,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "",
	})
	textStroke(captionSub, Color3.new(0, 0, 0), 1)
	local dotRow = frame(captionFrame, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -20, 1, 0),
		Size = UDim2.fromOffset(200, 8),
	})
	local dotLayout = Instance.new("UIListLayout")
	dotLayout.FillDirection = Enum.FillDirection.Horizontal
	dotLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	dotLayout.Padding = UDim.new(0, 6)
	dotLayout.Parent = dotRow
	for i = 1, #MenuConfig.Shots do
		local dot = frame(dotRow, {
			LayoutOrder = i,
			Size = UDim2.fromOffset(8, 8),
			BackgroundTransparency = 0.55,
			BackgroundColor3 = Color3.new(1, 1, 1),
		})
		Theme.Corner(dot, 4)
		table.insert(dots, dot)
	end

	Theme.Text(titleScreen, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.fromOffset(300, 20),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.Fonts.Body,
		TextSize = 16,
		TextColor3 = D.Muted,
		TextTransparency = 0.3,
		Text = "เวอร์ชัน " .. MenuConfig.Version,
	})
end

---------------------------------------------------------------------
-- หน้าเลือกแปลง
---------------------------------------------------------------------

local function isFree(entry: PlotEntry): boolean
	return (entry.Model:GetAttribute("OwnerUserId") or 0) == 0
end

local function plotStatusText(entry: PlotEntry): string
	if isFree(entry) then
		return "ว่าง"
	end
	local name = entry.Model:GetAttribute("OwnerName")
	return if name and name ~= "" then "ร้านของ " .. name else "มีเจ้าของแล้ว"
end

local function refreshPlots()
	if not headerCount then
		return -- หน้าเลือกแปลงยังสร้างไม่เสร็จ
	end
	local free = 0
	for _, entry in plots do
		local ok = isFree(entry)
		if ok then
			free += 1
		end
		if entry.PinStatus then
			entry.PinStatus.Text = if ok then "ว่าง" else "มีร้านแล้ว" -- สั้น ๆ ให้หมุดเล็ก (ชื่อเจ้าของดูในการ์ด)
			entry.PinStatus.TextColor3 = if ok then C.Success else C.Danger
		end
		if entry.PinDot then
			entry.PinDot.BackgroundColor3 = if ok then D.Accent else Color3.fromRGB(170, 158, 146)
		end
		if entry.Chip then
			local active = entry.Id == focusIndex
			Theme.SetButtonVariant(entry.Chip, if active then "primary" else "secondary")
			entry.Chip.TextTransparency = if ok or active then 0 else 0.5
		end
	end
	headerCount.Text = ("แปลงว่าง %d / %d"):format(free, #plots)
	if statusLabel and mode == "title" and player:GetAttribute("DataLoaded") then
		statusLabel.Text = ("แปลงร้านว่าง %d จาก %d · ผู้เล่น %d คน"):format(free, #plots, #Players:GetPlayers())
	end

	-- การ์ดแปลงที่กำลังดู
	local entry = focusIndex and plotById[focusIndex]
	if not entry then
		return
	end
	local info = MenuConfig.Plots[entry.Id] or { Name = "แปลง " .. entry.Id, Blurb = "" }
	cardNumber.Text = ("แปลง %d"):format(entry.Id)
	cardName.Text = info.Name
	cardBlurb.Text = info.Blurb
	local free = isFree(entry)
	local last = player:GetAttribute("LastPlotId") == entry.Id
	cardStatus.Text = plotStatusText(entry) .. (if last and free then "  ·  แปลงเดิมของคุณ" else "")
	cardStatus.BackgroundColor3 = if free then Color3.fromRGB(46, 120, 60) else Color3.fromRGB(130, 50, 46)
	if not busy then
		claimButton.Text = if free then "เปิดร้านที่นี่" else "มีคนเปิดร้านแล้ว"
		Theme.SetButtonVariant(claimButton, if free then "primary" else "secondary")
		claimButton.AutoButtonColor = false
	end
end

local function setFocus(index: number?)
	if index == focusIndex then
		return
	end
	focusIndex = index
	focusStart = os.clock()
	if index and plotById[index] then
		streamAround(plotById[index].Base.Position)
	else
		streamAround(MenuConfig.Overview.LookAt)
	end
	cardError.Text = ""
	local entry = index and plotById[index]
	if highlight then
		highlight.Adornee = if entry then entry.Model else nil
		highlight.Enabled = entry ~= nil
	end
	for _, e in plots do
		if e.Pin then
			e.Pin.Enabled = entry == nil
		end
	end
	card.Visible = entry ~= nil
	overviewHolder.Visible = entry ~= nil
	hintLabel.Text = if entry
		then "ปุ่มลูกศร หรือ A / D เลื่อนดูแปลงอื่น · Enter เปิดร้าน"
		else HINT_OVERVIEW

	if entry then
		-- ระยะไปสถานที่สำคัญ
		for _, child in cardDistances:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		for i, landmark in MenuConfig.Landmarks do
			local target = findPath(landmark.Path)
			local position = target and pivotPosition(target)
			if position then
				local distance = (position - entry.Base.Position) * Vector3.new(1, 0, 1)
				local chip = Theme.Text(cardDistances, {
					LayoutOrder = i,
					Size = UDim2.fromOffset(0, 32),
					AutomaticSize = Enum.AutomaticSize.X,
					BackgroundTransparency = 0,
					BackgroundColor3 = C.PanelLighter,
					Font = Theme.Fonts.Body,
					TextSize = 17,
					Text = ("%s %s"):format(landmark.Label, formatMeters(distance.Magnitude)),
				})
				Theme.Corner(chip, 14)
				Theme.Padding(chip, 0, 10)
			end
		end
	end
	refreshPlots()
end

local function stepFocus(delta: number)
	if #plots == 0 then
		return
	end
	local position: number? = nil
	for i, e in plots do
		if e.Id == focusIndex then
			position = i
		end
	end
	local from = position or (if delta > 0 then 0 else #plots + 1) -- จากแผนที่รวม: ไปแปลงแรก/สุดท้าย
	position = (from - 1 + delta) % #plots + 1
	setFocus(plots[position :: number].Id)
end

local function makePin(entry: PlotEntry)
	local pin = Instance.new("BillboardGui")
	pin.Name = "MenuPlotPin" .. entry.Id
	pin:SetAttribute("MenuUI", true)
	pin.ResetOnSpawn = false
	pin.Adornee = entry.Base
	pin.AlwaysOnTop = false -- มองจากมุมสูงไม่มีอะไรบัง (AlwaysOnTop จะไม่ติดในภาพ screen_capture ของ Studio)
	pin.Active = true
	pin.LightInfluence = 0
	-- หมุดแบบกะทัดรัด: วงกลมเลขแปลง + ป้ายสถานะสั้น ๆ (ชื่อทำเลขึ้นที่บรรทัดคำแนะนำตอนชี้)
	-- แปลงที่อยู่ใกล้กันบนจอเล็กจะได้ไม่ทับกันและไม่แย่งกันรับคลิก
	pin.Size = UDim2.fromOffset(110, 98)
	pin.SizeOffset = Vector2.new(0, 0.5)
	pin.StudsOffsetWorldSpace = Vector3.new(0, 40, 0)

	local button = Instance.new("TextButton")
	button.Text = ""
	button.AutoButtonColor = false
	button.BackgroundTransparency = 1
	button.Size = UDim2.fromScale(1, 1)
	button.Parent = pin

	local dot = frame(button, {
		AnchorPoint = Vector2.new(0.5, 0.5), -- ตรึงกลางวง ตอนชี้จะขยายออกรอบตัว
		Position = UDim2.new(0.5, 0, 0, 32),
		Size = UDim2.fromOffset(60, 60),
		BackgroundTransparency = 0,
		BackgroundColor3 = D.Accent,
	})
	Theme.Corner(dot, 30)
	local ring = Theme.Stroke(dot, Color3.fromRGB(46, 28, 8), 3)
	Theme.Text(dot, {
		Size = UDim2.fromScale(1, 1),
		Font = Theme.Fonts.Title,
		TextSize = 32,
		TextColor3 = Color3.fromRGB(46, 28, 8),
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = tostring(entry.Id),
	})
	local status = Theme.Text(button, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 68),
		Size = UDim2.fromOffset(0, 26),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 0.1,
		BackgroundColor3 = C.Panel,
		Font = Theme.Fonts.Bold,
		TextSize = 17,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
	})
	Theme.Corner(status, 13)
	Theme.Padding(status, 0, 10)

	-- ชี้ที่หมุด: วงกลมขยายนิด + ขอบเป็นสีขาว + บอกชื่อทำเลที่บรรทัดคำแนะนำ
	local info = MenuConfig.Plots[entry.Id]
	local dotScale = Instance.new("UIScale")
	dotScale.Parent = dot
	local pop = TweenInfo.new(0.15, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	button.MouseEnter:Connect(function()
		TweenService:Create(dotScale, pop, { Scale = 1.12 }):Play()
		ring.Color = Color3.new(1, 1, 1)
		if hintLabel and focusIndex == nil then
			hintLabel.Text = ("แปลง %d · %s — คลิกเพื่อดูใกล้ ๆ"):format(entry.Id, if info then info.Name else "")
		end
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(dotScale, pop, { Scale = 1 }):Play()
		ring.Color = Color3.fromRGB(46, 28, 8)
		if hintLabel and focusIndex == nil then
			hintLabel.Text = HINT_OVERVIEW
		end
	end)
	button.Activated:Connect(function()
		setFocus(entry.Id)
	end)
	pin.Enabled = false
	pin.Parent = playerGui
	entry.Pin = pin
	entry.PinStatus = status
	entry.PinDot = dot
end

local function buildPickerScreen()
	pickerScreen = frame(gui, { Name = "Picker", Size = UDim2.fromScale(1, 1), Visible = false })

	local shadeTop = frame(pickerScreen, { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 0, BackgroundColor3 = Color3.new(0, 0, 0) })
	local gt = Instance.new("UIGradient")
	gt.Rotation = 90
	gt.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(0.2, 1),
		NumberSequenceKeypoint.new(0.72, 1),
		NumberSequenceKeypoint.new(1, 0.3),
	})
	gt.Parent = shadeTop

	-- หัว
	local header = frame(pickerScreen, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 20),
		Size = UDim2.fromOffset(760, 100),
	})
	autoScale(header)
	local headerTitle = Theme.Text(header, {
		Size = UDim2.new(1, 0, 0, 52),
		Font = Theme.Fonts.Title,
		TextSize = 46,
		TextColor3 = D.Accent,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "เลือกทำเลเปิดร้าน",
	})
	textStroke(headerTitle, Color3.fromRGB(40, 22, 6), 3)
	headerCount = Theme.Text(header, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 58),
		Size = UDim2.fromOffset(0, 32),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 0,
		BackgroundColor3 = C.Panel,
		TextSize = 20,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
	})
	Theme.Corner(headerCount, 16)
	Theme.Padding(headerCount, 0, 16)

	-- ปุ่มกลับเมนู
	-- ใต้แถบปุ่มของ Roblox มุมซ้ายบน (gui นี้ IgnoreGuiInset จึงต้องเว้นเอง)
	local backHolder = frame(pickerScreen, { Position = UDim2.fromOffset(16, Theme.TopInset + 10), Size = UDim2.fromOffset(190, 56) })
	autoScale(backHolder)
	local back = menuButton(backHolder, "", "secondary", UDim2.fromOffset(180, 52))
	back.TextSize = 21
	Theme.ButtonIcon(back, "Back", "กลับเมนู", 20)
	back.Activated:Connect(function()
		MenuController:ShowTitle()
	end)

	-- ด้านล่าง: การ์ดแปลง + แถบเลขแปลง
	local bottom = frame(pickerScreen, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -18),
		Size = UDim2.fromOffset(900, 430),
	})
	autoScale(bottom)

	hintLabel = Theme.Text(bottom, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, 0),
		Size = UDim2.new(1, 0, 0, 26),
		Font = Theme.Fonts.Body,
		TextSize = 18,
		TextColor3 = D.Text,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "",
	})
	textStroke(hintLabel, Color3.new(0, 0, 0), 1)

	local strip = frame(bottom, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -34),
		Size = UDim2.fromOffset(0, 58),
		AutomaticSize = Enum.AutomaticSize.X,
	})
	local stripLayout = Instance.new("UIListLayout")
	stripLayout.FillDirection = Enum.FillDirection.Horizontal
	stripLayout.Padding = UDim.new(0, 10)
	stripLayout.SortOrder = Enum.SortOrder.LayoutOrder
	stripLayout.Parent = strip
	for _, entry in plots do
		local chip, chipHolder = menuButton(strip, tostring(entry.Id), "secondary", UDim2.fromOffset(58, 58))
		chipHolder.LayoutOrder = entry.Id
		chip.Font = Theme.Fonts.Title
		chip.TextSize = 26
		roundButton(chip, 29)
		chip.Activated:Connect(function()
			setFocus(entry.Id)
		end)
		entry.Chip = chip
	end
	overviewButton, overviewHolder = menuButton(strip, "", "secondary", UDim2.fromOffset(180, 58))
	overviewHolder.LayoutOrder = 100
	overviewButton.TextSize = 21
	Theme.ButtonIcon(overviewButton, "Map", "แผนที่รวม", 24)
	overviewButton.Activated:Connect(function()
		setFocus(nil)
	end)

	card = frame(bottom, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -106),
		Size = UDim2.fromOffset(680, 284),
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Visible = false,
	})
	Theme.Corner(card, 18)
	Theme.Stroke(card, C.Edge, 2)
	Theme.Gradient(card, C.CreamTop, C.CreamBottom)
	Theme.Padding(card, 16, 22)

	cardNumber = Theme.Text(card, {
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 0,
		BackgroundColor3 = C.Accent,
		TextColor3 = Color3.fromRGB(46, 28, 8),
		Font = Theme.Fonts.Title,
		TextSize = 21,
		Text = "",
	})
	Theme.Corner(cardNumber, 8)
	Theme.Padding(cardNumber, 0, 12)
	cardStatus = Theme.Text(card, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 0,
		TextSize = 18,
		TextColor3 = Color3.new(1, 1, 1),
		Text = "",
	})
	Theme.Corner(cardStatus, 8)
	Theme.Padding(cardStatus, 0, 12)
	cardName = Theme.Text(card, {
		Position = UDim2.fromOffset(0, 44),
		Size = UDim2.new(1, 0, 0, 40),
		Font = Theme.Fonts.Title,
		TextSize = 34,
		Text = "",
	})
	cardBlurb = Theme.Text(card, {
		Position = UDim2.fromOffset(0, 86),
		Size = UDim2.new(1, 0, 0, 26),
		Font = Theme.Fonts.Body,
		TextSize = 20,
		TextColor3 = C.Muted,
		Text = "",
	})
	cardDistances = frame(card, { Position = UDim2.fromOffset(0, 120), Size = UDim2.new(1, 0, 0, 32) })
	local distLayout = Instance.new("UIListLayout")
	distLayout.FillDirection = Enum.FillDirection.Horizontal
	distLayout.Padding = UDim.new(0, 8)
	distLayout.SortOrder = Enum.SortOrder.LayoutOrder
	distLayout.Parent = cardDistances

	cardError = Theme.Text(card, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -66),
		Size = UDim2.new(1, 0, 0, 22),
		Font = Theme.Fonts.Bold,
		TextSize = 18,
		TextColor3 = RED,
		Text = "",
	})

	-- กว้างเต็มการ์ด (ในขอบ padding 22) ขยาย 4% = ข้างละ ~13 px จึงยังอยู่ในการ์ด
	local claimHolder
	claimButton, claimHolder = menuButton(card, "", "primary", UDim2.new(1, 0, 0, 58))
	claimHolder.AnchorPoint = Vector2.new(0.5, 1)
	claimHolder.Position = UDim2.new(0.5, 0, 1, -2)
	claimButton.Font = Theme.Fonts.Title
	claimButton.TextSize = 28
	claimButton.Activated:Connect(function()
		task.spawn(confirm)
	end)

	-- ลูกศรซ้าย/ขวาข้างการ์ด
	for _, side in { -1, 1 } do
		local arrow, arrowHolder = menuButton(card, if side < 0 then "<" else ">", "secondary", UDim2.fromOffset(56, 56))
		arrowHolder.AnchorPoint = Vector2.new(0.5, 0.5)
		arrowHolder.Position = UDim2.new(if side < 0 then 0 else 1, side * 64, 0.5, 0)
		arrow.Font = Theme.Fonts.Title
		arrow.TextSize = 30
		roundButton(arrow, 28)
		arrow.Activated:Connect(function()
			stepFocus(side)
		end)
	end
end

---------------------------------------------------------------------
-- ยืนยันเลือกแปลง → เข้าเกม
---------------------------------------------------------------------

local function finish(entry: PlotEntry)
	mode = "entering"
	setFade(0, 0.6)
	task.wait(0.65)

	-- รอให้ server ย้ายตัวละครไปที่ร้าน
	local spawnPoint = entry.Model:FindFirstChild("SpawnPoint")
	local deadline = os.clock() + 6
	local root: BasePart? = nil
	repeat
		local character = player.Character
		root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local arrived = root
			and spawnPoint
			and spawnPoint:IsA("BasePart")
			and (root.Position - spawnPoint.Position).Magnitude < 30
		if arrived then
			break
		end
		task.wait(0.1)
	until os.clock() > deadline

	mode = "done"
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	for _, e in plots do
		if e.Pin then
			e.Pin:Destroy()
		end
	end
	if highlight then
		highlight:Destroy()
		highlight = nil
	end
	setAtmosphere(false)

	local cam = workspace.CurrentCamera
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if cam then
		if root then
			local look = root.CFrame.LookVector
			cam.CFrame = CFrame.lookAt(root.Position - look * 16 + Vector3.new(0, 7, 0), root.Position + Vector3.new(0, 2, 0))
		end
		if humanoid then
			cam.CameraSubject = humanoid
		end
		cam.CameraType = Enum.CameraType.Custom
	end
	titleScreen.Visible = false
	pickerScreen.Visible = false
	Theme.CloseAllWindows()
	leaveMenuState()
	for _, connection in connections do
		connection:Disconnect()
	end
	table.clear(connections)

	-- ปุ่ม "เสียง" ในแถบซ้าย เปิดหน้าต่างตั้งค่าเสียงตัวเดิม (เพลงเล่นต่อตามค่าที่ผู้เล่นตั้งไว้)
	local _, setSoundActive = HudController:AddButton(9, "Sound", "เสียง", Enum.KeyCode.M, Color3.fromRGB(122, 94, 190), function()
		settingsWindow:Toggle()
	end)
	settingsWindow.Opened:Connect(function()
		setSoundActive(true)
	end)
	settingsWindow.Closed:Connect(function()
		setSoundActive(false)
	end)

	setFade(1, 0.9)
	task.wait(0.4)
	NotificationController:Show(("ยินดีต้อนรับสู่ร้านของคุณ! ไปซื้อกระสอบที่โกดังกันเลย"), "success")
end

confirm = function()
	if busy or mode ~= "picker" or not focusIndex then
		return
	end
	local entry = plotById[focusIndex]
	if not entry or not isFree(entry) then
		return
	end
	busy = true
	cardError.Text = ""
	claimButton.Text = "กำลังเปิดร้าน..."
	local remote = Remotes:WaitForChild("PlotAction") :: RemoteFunction
	local callOk, success, message = pcall(function()
		return remote:InvokeServer("Claim", entry.Id)
	end)
	busy = false
	if callOk and success then
		finish(entry)
	else
		cardError.Text = if callOk then tostring(message) else "เชื่อมต่อเซิร์ฟเวอร์ไม่ได้ ลองอีกครั้งนะ"
		refreshPlots()
	end
end

---------------------------------------------------------------------
-- สลับหน้า
---------------------------------------------------------------------

function MenuController:ShowTitle()
	if mode ~= "picker" then
		return
	end
	mode = "title"
	setFocus(nil)
	for _, e in plots do
		if e.Pin then
			e.Pin.Enabled = false
		end
	end
	setAtmosphere(false)
	pickerScreen.Visible = false
	titleScreen.Visible = true
	camCF = nil
	flyThread = task.spawn(flyover)
end

local function showPicker()
	if mode ~= "title" then
		return
	end
	if not player:GetAttribute("DataLoaded") or not pickerScreen then
		return
	end
	mode = "picker"
	if flyThread then
		task.cancel(flyThread)
		flyThread = nil
	end
	Theme.CloseAllWindows()
	setFade(1, 0.4)
	titleScreen.Visible = false
	pickerScreen.Visible = true
	setAtmosphere(true)
	for _, e in plots do
		if e.Pin then
			e.Pin.Enabled = true
		end
	end
	focusIndex = -1 -- บังคับให้ setFocus ทำงาน
	setFocus(nil)
	-- เลือกแปลงเดิมไว้ให้ก่อน (ถ้ายังว่าง) หลังกล้องขึ้นไปเห็นแผนที่รวมสักพัก
	local last = player:GetAttribute("LastPlotId")
	task.delay(1.6, function()
		if mode == "picker" and focusIndex == nil and last and plotById[last] and isFree(plotById[last]) then
			setFocus(last)
		end
	end)
end

---------------------------------------------------------------------
-- Start
---------------------------------------------------------------------

local function collectPlots()
	local folder = workspace:WaitForChild("Plots", 60)
	if not folder then
		return
	end
	-- รอให้ล็อตถูก replicate ครบ
	local deadline = os.clock() + 10
	while os.clock() < deadline do
		local count = 0
		for _, m in folder:GetChildren() do
			if m:IsA("Model") and m:FindFirstChild("Base") then
				count += 1
			end
		end
		if count >= #MenuConfig.Plots then
			break
		end
		task.wait(0.2)
	end
	for _, m in folder:GetChildren() do
		local base = m:FindFirstChild("Base")
		local id = m:GetAttribute("PlotId")
		if m:IsA("Model") and base and base:IsA("BasePart") and id then
			local entry: PlotEntry = { Id = id, Model = m, Base = base }
			table.insert(plots, entry)
			plotById[id] = entry
			m:GetAttributeChangedSignal("OwnerUserId"):Connect(refreshPlots)
			m:GetAttributeChangedSignal("OwnerName"):Connect(refreshPlots)
		end
	end
	table.sort(plots, function(a, b)
		return a.Id < b.Id
	end)
end

function MenuController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "MenuGui"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 50
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = playerGui

	fade = frame(gui, {
		Name = "Fade",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.new(0, 0, 0),
		ZIndex = 100,
	})

	enterMenuState()
	buildTitleScreen()
	buildHowTo()
	buildSettings()
	buildCredits()

	startButton.Text = "กำลังโหลด..."
	Theme.SetButtonVariant(startButton, "secondary")
	statusLabel.Text = "กำลังโหลดข้อมูลร้านของคุณ"
	local function onDataLoaded()
		if player:GetAttribute("DataLoaded") and pickerScreen then
			startButton.Text = "เริ่มเล่น"
			Theme.SetButtonVariant(startButton, "primary")
			refreshPlots()
		end
	end
	player:GetAttributeChangedSignal("DataLoaded"):Connect(onDataLoaded)
	startButton.Activated:Connect(showPicker)

	-- ค่าเสียงที่ผู้เล่นเคยตั้งไว้ (โหลดครั้งเดียวตอนข้อมูลมาถึง)
	task.spawn(function()
		while not player:GetAttribute("DataLoaded") and player.Parent do
			player:GetAttributeChangedSignal("DataLoaded"):Wait()
		end
		loadSavedSettings()
	end)

	highlight = Instance.new("Highlight")
	highlight.Name = "MenuPlotHighlight"
	highlight.FillColor = C.Accent
	highlight.FillTransparency = 0.82
	highlight.OutlineColor = Color3.fromRGB(255, 220, 120)
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Enabled = false

	renderConnection = RunService.RenderStepped:Connect(onRender)
	startMusic()
	flyThread = task.spawn(flyover)
	setFade(1, 1.2) -- จอมืดตอนเปิดเกมค่อย ๆ หาย (หลังจากนี้เปลี่ยนช็อตจะมืดแค่ฉากหลัง)

	-- ของที่ต้องรอ replicate ทำทีหลัง (ไม่บล็อก controller อื่น)
	task.spawn(function()
		if workspace.CurrentCamera then
			highlight.Parent = workspace.CurrentCamera
		end
		collectPlots()
		for _, entry in plots do
			makePin(entry)
		end
		buildPickerScreen()
		onDataLoaded()
		refreshPlots()
	end)

	table.insert(connections, UserInputService.InputBegan:Connect(function(input, processed)
		if processed or mode ~= "picker" then
			return
		end
		local key = input.KeyCode
		if key == Enum.KeyCode.A or key == Enum.KeyCode.Left then
			stepFocus(-1)
		elseif key == Enum.KeyCode.D or key == Enum.KeyCode.Right then
			stepFocus(1)
		elseif key == Enum.KeyCode.Return or key == Enum.KeyCode.KeypadEnter then
			task.spawn(confirm)
		elseif key == Enum.KeyCode.Escape or key == Enum.KeyCode.Backspace then
			if focusIndex then
				setFocus(nil)
			else
				MenuController:ShowTitle()
			end
		end
	end))
	table.insert(connections, Players.PlayerAdded:Connect(refreshPlots))
	table.insert(connections, Players.PlayerRemoving:Connect(function()
		task.defer(refreshPlots)
	end))
end

return MenuController
