-- Kit: UI-Bausteine der Designsprache „Cosmic Christmas Nightmare“.
--
-- Formensprache
--   * Flächen: tiefes Mitternachtsblau, leicht transparent, kaum gerundet (4 px) – präzise statt bonbonhaft
--   * Kanten:  1-px-Haarlinien in der Akzentfarbe statt dicker Glow-Ränder
--   * Akzente: kleine Rauten als wiederkehrendes Ornament
--   * Knöpfe:  dunkle Fläche + Haarlinie + Beschriftung in Akzentfarbe; nur die Hauptaktion ist gefüllt
--   * Schrift: Michroma (Beschriftung, Werte) · Fondamento (Namen, Titel) · Gotham (Fließtext)
--   * Icons:   eigene Glyphen aus Frames (Münze, Flocke, Kugel, Komet …), keine Emoji
-- Alle Pixelgrößen gehen durch Kit.px(), das mit der Bildschirmgröße skaliert.
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Theme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Theme"))

local Kit = {}
local PAL = Theme.Palette
Kit.Theme = Theme
Kit.Palette = PAL

Kit.Font = Theme.Fonts.Label
Kit.FontBody = Theme.Fonts.Body
Kit.FontStrong = Theme.Fonts.Strong
Kit.FontDisplay = Theme.Fonts.Display

Kit.Colors = {
	Panel = PAL.Midnight,
	PanelLight = PAL.Dusk,
	Card = Color3.fromRGB(14, 14, 20),
	Night = PAL.Night,
	Text = PAL.Ice,
	Muted = PAL.Frost,
	Coin = PAL.Gold,
	Snow = PAL.Cyan,
	Power = PAL.Cyan,
	Level = PAL.Aurora,
	Good = Color3.fromRGB(90, 200, 150),
	Bad = PAL.Red,
	Accent = PAL.Cyan,
	Gold = PAL.Gold,
	Purple = PAL.Nebula,
}

Kit.Scale = 1

function Kit.SetScale(s: number)
	Kit.Scale = s
end

function Kit.px(n: number): number
	return math.floor(n * Kit.Scale + 0.5)
end

function Kit.size(w: number, h: number): UDim2
	return UDim2.fromOffset(Kit.px(w), Kit.px(h))
end

function Kit.new(className: string, props: { [string]: any }?, children: { Instance }?): any
	local inst = Instance.new(className)
	local parent = nil
	if props then
		for k, v in props do
			if k == "Parent" then
				parent = v
			else
				(inst :: any)[k] = v
			end
		end
	end
	if children then
		for _, child in children do
			child.Parent = inst
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end
local new = Kit.new

function Kit.corner(r: number): UICorner
	return new("UICorner", { CornerRadius = UDim.new(0, Kit.px(r)) })
end

function Kit.round(): UICorner
	return new("UICorner", { CornerRadius = UDim.new(0.5, 0) })
end

function Kit.stroke(color: Color3, thickness: number?, transparency: number?): UIStroke
	return new("UIStroke", {
		Color = color,
		Thickness = math.max(1, Kit.px(thickness or 1)),
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Kit.gradient(a: Color3, b: Color3, rotation: number?): UIGradient
	return new("UIGradient", { Color = ColorSequence.new(a, b), Rotation = rotation or 90 })
end

function Kit.padding(all: number): UIPadding
	local p = UDim.new(0, Kit.px(all))
	return new("UIPadding", { PaddingLeft = p, PaddingRight = p, PaddingTop = p, PaddingBottom = p })
end

function Kit.list(direction: Enum.FillDirection, gap: number, hAlign: Enum.HorizontalAlignment?, vAlign: Enum.VerticalAlignment?): UIListLayout
	return new("UIListLayout", {
		FillDirection = direction,
		Padding = UDim.new(0, Kit.px(gap)),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = hAlign or Enum.HorizontalAlignment.Left,
		VerticalAlignment = vAlign or Enum.VerticalAlignment.Top,
	})
end

----------------------------------------------------------------------
-- Text
----------------------------------------------------------------------
function Kit.text(props: { [string]: any }): TextLabel
	local maxSize = props.MaxText or 28
	props.MaxText = nil
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		Font = Kit.FontBody,
		TextColor3 = PAL.Ice,
		TextScaled = true,
		TextStrokeTransparency = 1,
		TextWrapped = true,
	}
	for k, v in props do
		defaults[k] = v
	end
	local label = new("TextLabel", defaults)
	new("UITextSizeConstraint", { MaxTextSize = math.max(8, Kit.px(maxSize)), MinTextSize = 6, Parent = label })
	return label
end

-- Beschriftung in kosmischen Großbuchstaben (Kategorien, Werte-Titel)
function Kit.label(props: { [string]: any }): TextLabel
	props.Font = props.Font or Kit.Font
	props.TextColor3 = props.TextColor3 or PAL.Frost
	props.Text = string.upper(props.Text or "")
	props.MaxText = props.MaxText or 11
	return Kit.text(props)
end

-- Name/Titel in der märchenhaften Schrift
function Kit.display(props: { [string]: any }): TextLabel
	props.Font = Kit.FontDisplay
	props.MaxText = props.MaxText or 30
	return Kit.text(props)
end

-- Zahl/Wert
function Kit.value(props: { [string]: any }): TextLabel
	props.Font = Theme.Fonts.Number
	props.MaxText = props.MaxText or 18
	return Kit.text(props)
end

----------------------------------------------------------------------
-- Ornamente
----------------------------------------------------------------------
function Kit.diamond(parent: Instance, size: number, color: Color3, props: { [string]: any }?): Frame
	local d = new("Frame", {
		Size = Kit.size(size, size),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Rotation = 45,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Parent = parent,
	})
	if props then
		for k, v in props do
			(d :: any)[k] = v
		end
	end
	return d
end

-- Haarlinie mit Raute in der Mitte (Trenner unter Titeln)
function Kit.divider(parent: Instance, color: Color3, props: { [string]: any }?): Frame
	local holder = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, Kit.px(8)) })
	if props then
		for k, v in props do
			(holder :: any)[k] = v
		end
	end
	for _, side in { 0, 1 } do
		new("Frame", {
			AnchorPoint = Vector2.new(side, 0.5),
			Position = UDim2.new(side, 0, 0.5, 0),
			Size = UDim2.new(0.5, -Kit.px(8), 0, 1),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			ZIndex = holder.ZIndex,
			Parent = holder,
		}, { new("UIGradient", { Transparency = NumberSequence.new(if side == 0 then 1 else 0.2, if side == 0 then 0.2 else 1) }) })
	end
	Kit.diamond(holder, 6, color, { Position = UDim2.fromScale(0.5, 0.5), ZIndex = holder.ZIndex })
	holder.Parent = parent
	return holder
end

-- Eckmarken: vier kleine Winkel an den Ecken (für Premium-Flächen)
function Kit.cornerMarks(frame: GuiObject, color: Color3, len: number?)
	local l = Kit.px(len or 10)
	for _, c in { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } } do
		local anchor = Vector2.new(c[1], c[2])
		local pos = UDim2.fromScale(c[1], c[2])
		new("Frame", { AnchorPoint = anchor, Position = pos, Size = UDim2.fromOffset(l, Kit.px(2)), BackgroundColor3 = color, BorderSizePixel = 0, ZIndex = frame.ZIndex + 2, Parent = frame })
		new("Frame", { AnchorPoint = anchor, Position = pos, Size = UDim2.fromOffset(Kit.px(2), l), BackgroundColor3 = color, BorderSizePixel = 0, ZIndex = frame.ZIndex + 2, Parent = frame })
	end
end

----------------------------------------------------------------------
-- Flächen
----------------------------------------------------------------------
function Kit.panel(props: { [string]: any }, accent: Color3?): Frame
	local defaults: { [string]: any } = {
		BackgroundColor3 = PAL.Midnight,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
	}
	for k, v in props do
		defaults[k] = v
	end
	local frame = new("Frame", defaults)
	Kit.corner(4).Parent = frame
	Kit.stroke(accent or Color3.fromRGB(58, 58, 70), 1, if accent then 0.45 else 0.7).Parent = frame
	new("UIGradient", {
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 160)),
		Rotation = 90,
		Parent = frame,
	})
	return frame
end

----------------------------------------------------------------------
-- Knöpfe
----------------------------------------------------------------------
-- Stil eines Knopfs: "outline" (Standard), "filled" (Hauptaktion) oder "muted" (gesperrt/erledigt)
function Kit.tone(b: GuiButton, color: Color3, style: string?)
	local s = style or "outline"
	local stroke = b:FindFirstChild("Edge") :: UIStroke?
	local label = b :: any
	b:SetAttribute("Tone", s)
	b:SetAttribute("Accent", color)
	if s == "filled" then
		b.BackgroundColor3 = color
		b.BackgroundTransparency = 0
		if stroke then
			stroke.Color = color:Lerp(Color3.new(1, 1, 1), 0.4)
			stroke.Transparency = 0.2
		end
		if label:IsA("TextButton") then
			label.TextColor3 = PAL.Night
		end
	elseif s == "muted" then
		b.BackgroundColor3 = PAL.Night
		b.BackgroundTransparency = 0.35
		if stroke then
			stroke.Color = Color3.fromRGB(50, 50, 60)
			stroke.Transparency = 0.4
		end
		if label:IsA("TextButton") then
			label.TextColor3 = Color3.fromRGB(100, 100, 112)
		end
	else
		b.BackgroundColor3 = PAL.Night
		b.BackgroundTransparency = 0.2
		if stroke then
			stroke.Color = color
			stroke.Transparency = 0.15
		end
		if label:IsA("TextButton") then
			label.TextColor3 = color:Lerp(PAL.Ice, 0.25)
		end
	end
end

-- Knopf mit Hover-/Druck-Animation. props.Style = "outline" | "filled" | "muted"
function Kit.button(props: { [string]: any }, color: Color3, onClick: (() -> ())?): TextButton
	local maxSize = props.MaxText or 14
	local style = props.Style
	props.MaxText = nil
	props.Style = nil
	local defaults: { [string]: any } = {
		Font = Kit.Font,
		TextScaled = true,
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Text = "",
	}
	for k, v in props do
		defaults[k] = v
	end
	local b = new("TextButton", defaults)
	Kit.corner(3).Parent = b
	local edge = Kit.stroke(color, 1, 0.15)
	edge.Name = "Edge"
	edge.Parent = b
	new("UITextSizeConstraint", { MaxTextSize = math.max(8, Kit.px(maxSize)), MinTextSize = 6, Parent = b })
	new("UIPadding", { PaddingLeft = UDim.new(0, Kit.px(8)), PaddingRight = UDim.new(0, Kit.px(8)), PaddingTop = UDim.new(0, Kit.px(4)), PaddingBottom = UDim.new(0, Kit.px(4)), Parent = b })
	Kit.tone(b, color, style)
	local scale = new("UIScale", { Parent = b })
	b.MouseEnter:Connect(function()
		TweenService:Create(scale, Theme.Motion.Fast, { Scale = 1.03 }):Play()
		if b:GetAttribute("Tone") == "outline" then
			TweenService:Create(b, Theme.Motion.Fast, { BackgroundColor3 = PAL.Night:Lerp(b:GetAttribute("Accent") :: Color3, 0.22) }):Play()
		end
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, Theme.Motion.Fast, { Scale = 1 }):Play()
		if b:GetAttribute("Tone") == "outline" then
			TweenService:Create(b, Theme.Motion.Fast, { BackgroundColor3 = PAL.Night }):Play()
		end
	end)
	b.MouseButton1Down:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.06), { Scale = 0.96 }):Play()
	end)
	b.MouseButton1Up:Connect(function()
		TweenService:Create(scale, Theme.Motion.Normal, { Scale = 1 }):Play()
	end)
	if onClick then
		b.Activated:Connect(function()
			Kit.click()
			onClick()
		end)
	end
	return b
end

----------------------------------------------------------------------
-- Fortschritt
----------------------------------------------------------------------
-- Schmaler Balken: dunkle Spur, Füllung mit Verlauf und hellem „Kopf“; gibt Füllung, Text und Spur zurück
function Kit.bar(parent: Instance, props: { [string]: any }, a: Color3, b: Color3): (Frame, TextLabel, Frame)
	local defaults: { [string]: any } = { BackgroundColor3 = PAL.Void, BackgroundTransparency = 0.25, BorderSizePixel = 0, Parent = parent }
	for k, v in props do
		defaults[k] = v
	end
	local bg = new("Frame", defaults, { Kit.corner(2) })
	Kit.stroke(Color3.fromRGB(48, 48, 58), 1, 0.6).Parent = bg
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = bg.ZIndex, Parent = bg }, { Kit.corner(2), Kit.gradient(a, b, 0) })
	new("Frame", { Name = "Head", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.new(0, math.max(2, Kit.px(3)), 1, Kit.px(4)), BackgroundColor3 = PAL.Ice, BorderSizePixel = 0, ZIndex = bg.ZIndex + 1, Parent = fill })
	local text = Kit.label({ Size = UDim2.fromScale(1, 1), ZIndex = bg.ZIndex + 2, TextColor3 = PAL.Ice, MaxText = 11, Parent = bg })
	return fill, text, bg
end

function Kit.setBar(fill: Frame, ratio: number)
	local r = math.clamp(ratio, 0, 1)
	TweenService:Create(fill, Theme.Motion.Normal, { Size = UDim2.fromScale(r, 1) }):Play()
	fill.Visible = r > 0.001
end

function Kit.pop(gui: GuiObject)
	local scale = gui:FindFirstChildOfClass("UIScale") or new("UIScale", { Parent = gui })
	scale.Scale = 1.08
	TweenService:Create(scale, Theme.Motion.Normal, { Scale = 1 }):Play()
end

----------------------------------------------------------------------
-- Glyphen: eigenes Icon-Set aus Frames (skaliert sauber, passt zur Formensprache)
----------------------------------------------------------------------
local function bar(parent: Instance, w: number, h: number, x: number, y: number, rot: number, color: Color3, z: number?): Frame
	return new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(w, h),
		Rotation = rot,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = z or 1,
		Parent = parent,
	})
end

local function ring(parent: Instance, w: number, h: number, x: number, y: number, color: Color3, thickness: number, fill: Color3?): Frame
	local f = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(x, y),
		Size = UDim2.fromScale(w, h),
		BackgroundColor3 = fill or color,
		BackgroundTransparency = if fill then 0 else 1,
		BorderSizePixel = 0,
		Parent = parent,
	}, { Kit.round() })
	Kit.stroke(color, thickness, 0).Parent = f
	return f
end

local function outlined(f: Frame, color: Color3, thickness: number): Frame
	Kit.stroke(color, thickness, 0).Parent = f
	return f
end

Kit.Glyphs = {
	coin = function(g, c)
		ring(g, 0.86, 0.86, 0.5, 0.5, c, 2, PAL.Night)
		ring(g, 0.48, 0.48, 0.5, 0.5, c, 1)
		bar(g, 0.14, 0.14, 0.5, 0.5, 45, c)
	end,
	snow = function(g, c)
		for _, r in { 0, 60, 120 } do
			bar(g, 0.1, 0.92, 0.5, 0.5, r, c)
		end
		bar(g, 0.26, 0.26, 0.5, 0.5, 45, PAL.Night, 2)
		bar(g, 0.16, 0.16, 0.5, 0.5, 45, c, 3)
	end,
	ball = function(g, c)
		ring(g, 0.86, 0.86, 0.5, 0.5, c, 2, PAL.Night)
		ring(g, 0.24, 0.24, 0.36, 0.34, c, 1, c)
	end,
	power = function(g, c)
		-- Komet: Kopf + drei Schweiflinien
		ring(g, 0.34, 0.34, 0.7, 0.3, c, 1, c)
		bar(g, 0.08, 0.66, 0.42, 0.58, 45, c)
		bar(g, 0.06, 0.42, 0.3, 0.5, 45, c).BackgroundTransparency = 0.45
		bar(g, 0.06, 0.42, 0.5, 0.72, 45, c).BackgroundTransparency = 0.45
	end,
	shop = function(g, c)
		-- geschliffener Edelstein
		local gem = bar(g, 0.6, 0.6, 0.5, 0.56, 45, c)
		gem.BackgroundTransparency = 0.78
		outlined(gem, c, 2)
		bar(g, 0.56, 0.06, 0.5, 0.34, 0, c)
	end,
	collection = function(g, c)
		-- Auge der Kreatur
		ring(g, 0.92, 0.52, 0.5, 0.5, c, 2)
		ring(g, 0.34, 0.34, 0.5, 0.5, c, 1, c)
		bar(g, 0.07, 0.26, 0.5, 0.5, 0, PAL.Night, 3)
	end,
	planets = function(g, c)
		ring(g, 0.56, 0.56, 0.5, 0.5, c, 2, PAL.Night)
		bar(g, 1, 0.08, 0.5, 0.5, -20, c, 2)
	end,
	quests = function(g, c)
		-- Expeditionsbuch mit rotem Lesezeichen
		local book = bar(g, 0.66, 0.82, 0.5, 0.5, 0, PAL.Night)
		outlined(book, c, 2)
		bar(g, 0.4, 0.05, 0.5, 0.38, 0, c, 2)
		bar(g, 0.4, 0.05, 0.5, 0.52, 0, c, 2)
		bar(g, 0.26, 0.05, 0.43, 0.66, 0, c, 2)
		bar(g, 0.1, 0.3, 0.7, 0.16, 0, PAL.Red, 3)
	end,
	weapons = function(g, c)
		-- alte Blitzkamera: Gehäuse, Objektiv, Blitz
		local body = bar(g, 0.86, 0.56, 0.5, 0.58, 0, c)
		body.BackgroundTransparency = 1
		outlined(body, c, 2)
		bar(g, 0.26, 0.12, 0.3, 0.24, 0, c)
		ring(g, 0.34, 0.34, 0.5, 0.58, c, 2)
		bar(g, 0.12, 0.08, 0.78, 0.4, 0, PAL.GoldBright)
	end,
	camera = function(g, c)
		local body = bar(g, 0.86, 0.56, 0.5, 0.58, 0, c)
		body.BackgroundTransparency = 1
		outlined(body, c, 2)
		bar(g, 0.26, 0.12, 0.3, 0.24, 0, c)
		ring(g, 0.34, 0.34, 0.5, 0.58, c, 2)
		bar(g, 0.12, 0.08, 0.78, 0.4, 0, PAL.GoldBright)
	end,
	base = function(g, c)
		-- Galerie-Tor: zwei Säulen, Sturz, Raute
		bar(g, 0.12, 0.6, 0.24, 0.6, 0, c)
		bar(g, 0.12, 0.6, 0.76, 0.6, 0, c)
		bar(g, 0.84, 0.1, 0.5, 0.26, 0, c)
		bar(g, 0.2, 0.2, 0.5, 0.56, 45, c)
	end,
	sword = function(g, c)
		bar(g, 0.1, 0.8, 0.52, 0.44, 45, c)
		bar(g, 0.44, 0.08, 0.32, 0.68, -45, c)
	end,
	hammer = function(g, c)
		bar(g, 0.1, 0.72, 0.52, 0.56, 35, c)
		bar(g, 0.52, 0.24, 0.4, 0.28, 35, c)
	end,
	bolt = function(g, c)
		bar(g, 0.12, 0.5, 0.56, 0.3, 25, c)
		bar(g, 0.46, 0.1, 0.5, 0.52, -10, c)
		bar(g, 0.12, 0.5, 0.44, 0.74, 25, c)
	end,
	dash = function(g, c)
		for i, y in { 0.3, 0.5, 0.7 } do
			bar(g, 0.66 - i * 0.12, 0.08, 0.42 + i * 0.05, y, 0, c).BackgroundTransparency = (i - 1) * 0.25
		end
		bar(g, 0.24, 0.24, 0.8, 0.5, 45, c)
	end,
	star = function(g, c)
		bar(g, 0.5, 0.5, 0.5, 0.5, 45, c)
		bar(g, 0.5, 0.5, 0.5, 0.5, 0, c)
		bar(g, 0.22, 0.22, 0.5, 0.5, 45, PAL.Night, 2)
	end,
	egg = function(g, c)
		ring(g, 0.62, 0.84, 0.5, 0.54, c, 2, PAL.Night)
		bar(g, 0.34, 0.06, 0.5, 0.5, -20, c, 2)
	end,
	lock = function(g, c)
		ring(g, 0.44, 0.44, 0.5, 0.36, c, 2)
		bar(g, 0.62, 0.46, 0.5, 0.68, 0, c, 2)
		bar(g, 0.08, 0.18, 0.5, 0.68, 0, PAL.Night, 3)
	end,
	close = function(g, c)
		bar(g, 0.08, 0.8, 0.5, 0.5, 45, c)
		bar(g, 0.08, 0.8, 0.5, 0.5, -45, c)
	end,
}

-- Glyphe in einem quadratischen Rahmen erzeugen
function Kit.glyph(kind: string, color: Color3, props: { [string]: any }?): Frame
	local g = new("Frame", { BackgroundTransparency = 1, Size = Kit.size(20, 20) })
	if props then
		for k, v in props do
			if k ~= "Parent" then
				(g :: any)[k] = v
			end
		end
	end
	local draw = Kit.Glyphs[kind] or Kit.Glyphs.star
	draw(g, color)
	local z = g.ZIndex
	for _, d in g:GetDescendants() do
		if d:IsA("GuiObject") then
			d.ZIndex = z + d.ZIndex
		end
	end
	if props and props.Parent then
		g.Parent = props.Parent
	end
	return g
end

----------------------------------------------------------------------
-- 3D-Vorschau
----------------------------------------------------------------------
function Kit.viewport(props: { [string]: any }): ViewportFrame
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(120, 135, 170),
		LightColor = Color3.fromRGB(235, 242, 255),
		LightDirection = Vector3.new(-0.4, -1, -0.6),
	}
	for k, v in props do
		defaults[k] = v
	end
	return new("ViewportFrame", defaults)
end

Kit.click = function() end -- wird vom Client mit einem Klick-Sound belegt

function Kit.formatTime(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 86400 then
		return string.format("%dT %dStd", seconds // 86400, (seconds % 86400) // 3600)
	elseif seconds >= 3600 then
		return string.format("%dStd %dMin", seconds // 3600, (seconds % 3600) // 60)
	end
	return string.format("%d:%02d", seconds // 60, seconds % 60)
end

return Kit
