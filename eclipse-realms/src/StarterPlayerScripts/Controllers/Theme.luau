--!strict
-- Theme: dunkler Fantasy-Stil für alle Oberflächen. Große Tippflächen (Tablet zuerst), klare Kontraste.
local Theme = {}

local rgb = Color3.fromRGB

Theme.C = {
	bg = rgb(16, 14, 18),
	panel = rgb(26, 23, 28),
	panel2 = rgb(36, 32, 38),
	slot = rgb(44, 39, 46),
	slotSel = rgb(92, 72, 40),
	border = rgb(120, 96, 60),
	borderDim = rgb(70, 60, 52),
	gold = rgb(232, 196, 120),
	text = rgb(236, 228, 214),
	dim = rgb(160, 150, 140),
	bad = rgb(235, 110, 95),
	good = rgb(130, 215, 140),
	hp = rgb(196, 52, 52),
	stamina = rgb(222, 190, 70),
	hunger = rgb(212, 130, 60),
	thirst = rgb(70, 150, 230),
	mana = rgb(140, 110, 240),
	xp = rgb(180, 150, 255),
	ember = rgb(255, 130, 60),
}

Theme.Title = Enum.Font.Fantasy
Theme.Body = Enum.Font.GothamMedium
Theme.Bold = Enum.Font.GothamBold

function Theme.Corner(parent: Instance, r: number?)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 8)
	c.Parent = parent
end

function Theme.Stroke(parent: Instance, color: Color3?, thick: number?, transparency: number?)
	local s = Instance.new("UIStroke")
	s.Color = color or Theme.C.border
	s.Thickness = thick or 1.5
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

function Theme.Pad(parent: Instance, px: number)
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, px)
	p.PaddingRight = UDim.new(0, px)
	p.PaddingTop = UDim.new(0, px)
	p.PaddingBottom = UDim.new(0, px)
	p.Parent = parent
end

function Theme.List(parent: Instance, gap: number, horizontal: boolean?)
	local l = Instance.new("UIListLayout")
	l.Padding = UDim.new(0, gap)
	l.FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical
	l.SortOrder = Enum.SortOrder.LayoutOrder
	l.Parent = parent
	return l
end

function Theme.Frame(parent: Instance, size: UDim2, pos: UDim2?, color: Color3?, transparency: number?): Frame
	local f = Instance.new("Frame")
	f.Size = size
	f.Position = pos or UDim2.new()
	f.BackgroundColor3 = color or Theme.C.panel
	f.BackgroundTransparency = transparency or 0
	f.BorderSizePixel = 0
	f.Parent = parent
	return f
end

function Theme.Label(parent: Instance, text: string, size: UDim2, textSize: number?, color: Color3?, font: Enum.Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Text = text
	l.TextSize = textSize or 16
	l.TextColor3 = color or Theme.C.text
	l.Font = font or Theme.Body
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Parent = parent
	return l
end

-- Knopf mit Druck-Rückmeldung. onClick wird bei Tippen/Klicken aufgerufen.
function Theme.Button(parent: Instance, text: string, size: UDim2, onClick: () -> (), color: Color3?, textSize: number?): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.BackgroundColor3 = color or Theme.C.panel2
	b.AutoButtonColor = true
	b.Text = text
	b.TextColor3 = Theme.C.text
	b.TextSize = textSize or 17
	b.Font = Theme.Bold
	b.TextWrapped = true
	b.BorderSizePixel = 0
	b.Parent = parent
	Theme.Corner(b, 8)
	Theme.Stroke(b, Theme.C.borderDim, 1.5)
	b.Activated:Connect(onClick)
	return b
end

-- Balken mit Füllung und Text. Gibt eine Setz-Funktion zurück.
function Theme.Bar(parent: Instance, size: UDim2, color: Color3, label: string): (Frame, (number, number) -> ())
	local back = Theme.Frame(parent, size, nil, rgb(20, 18, 22), 0.15)
	Theme.Corner(back, 6)
	Theme.Stroke(back, Theme.C.borderDim, 1)
	local fill = Theme.Frame(back, UDim2.new(1, 0, 1, 0), nil, color)
	Theme.Corner(fill, 6)
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.18), color:Lerp(Color3.new(0, 0, 0), 0.25))
	grad.Rotation = 90
	grad.Parent = fill
	local txt = Theme.Label(back, label, UDim2.new(1, -10, 1, 0), 13, Theme.C.text, Theme.Bold)
	txt.Position = UDim2.new(0, 8, 0, 0)
	txt.TextStrokeTransparency = 0.5
	txt.ZIndex = 3
	local function set(v: number, max: number)
		local r = if max > 0 then math.clamp(v / max, 0, 1) else 0
		fill.Size = UDim2.new(r, 0, 1, 0)
		fill.Visible = r > 0.005
		txt.Text = label .. "  " .. math.floor(v + 0.5) .. " / " .. math.floor(max + 0.5)
	end
	return back, set
end

-- Fenster mit Titelleiste und Schließen-Knopf
function Theme.Window(parent: Instance, title: string, size: UDim2, onClose: () -> ()): (Frame, Frame)
	local w = Theme.Frame(parent, size, UDim2.new(0.5, 0, 0.5, 0), Theme.C.panel, 0.04)
	w.AnchorPoint = Vector2.new(0.5, 0.5)
	w.Visible = false
	w.ZIndex = 20
	Theme.Corner(w, 12)
	Theme.Stroke(w, Theme.C.border, 2)
	local grad = Instance.new("UIGradient")
	grad.Color = ColorSequence.new(rgb(40, 34, 40), rgb(20, 18, 22))
	grad.Rotation = 90
	grad.Parent = w
	local t = Theme.Label(w, title, UDim2.new(1, -80, 0, 44), 28, Theme.C.gold, Theme.Title)
	t.Position = UDim2.new(0, 18, 0, 4)
	local close = Theme.Button(w, "✕", UDim2.new(0, 44, 0, 44), onClose, rgb(70, 36, 36), 20)
	close.Position = UDim2.new(1, -52, 0, 6)
	local body = Theme.Frame(w, UDim2.new(1, -24, 1, -64), UDim2.new(0, 12, 0, 54), Theme.C.bg, 1)
	return w, body
end

function Theme.Scroll(parent: Instance, size: UDim2, pos: UDim2?): ScrollingFrame
	local s = Instance.new("ScrollingFrame")
	s.Size = size
	s.Position = pos or UDim2.new()
	s.BackgroundTransparency = 1
	s.BorderSizePixel = 0
	s.ScrollBarThickness = 6
	s.ScrollBarImageColor3 = Theme.C.border
	s.AutomaticCanvasSize = Enum.AutomaticSize.Y
	s.CanvasSize = UDim2.new()
	s.Parent = parent
	return s
end

return Theme
