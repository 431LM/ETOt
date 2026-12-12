-- Kit: kleine UI-Bibliothek (einheitlicher Stil, Hover-/Klick-Animationen, Größen passend zum Bildschirm).
-- Alle Pixelgrößen gehen durch Kit.px(), das mit der Bildschirmgröße skaliert. Bei Drehung des Geräts
-- wird die gesamte Oberfläche neu aufgebaut (siehe Client.client.luau), dadurch gibt es keine Überlappungen.
local TweenService = game:GetService("TweenService")

local Kit = {}

Kit.Font = Enum.Font.FredokaOne
Kit.FontBody = Enum.Font.GothamBold
Kit.Colors = {
	Panel = Color3.fromRGB(16, 20, 38),
	PanelLight = Color3.fromRGB(30, 37, 66),
	Card = Color3.fromRGB(36, 44, 78),
	Text = Color3.fromRGB(255, 255, 255),
	Muted = Color3.fromRGB(170, 182, 215),
	Coin = Color3.fromRGB(255, 212, 60),
	Snow = Color3.fromRGB(150, 220, 255),
	Power = Color3.fromRGB(255, 150, 80),
	Level = Color3.fromRGB(150, 255, 190),
	Good = Color3.fromRGB(70, 210, 110),
	Bad = Color3.fromRGB(235, 70, 80),
	Accent = Color3.fromRGB(110, 140, 255),
	Gold = Color3.fromRGB(255, 190, 40),
	Purple = Color3.fromRGB(160, 90, 255),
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
		Thickness = math.max(1, Kit.px(thickness or 2)),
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

-- Text mit automatischer Größe innerhalb des Rahmens (max. Schriftgröße begrenzt, damit nichts riesig wird)
function Kit.text(props: { [string]: any }): TextLabel
	local maxSize = props.MaxText or 28
	props.MaxText = nil
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		Font = Kit.Font,
		TextColor3 = Kit.Colors.Text,
		TextScaled = true,
		TextStrokeTransparency = 0.7,
		TextWrapped = true,
	}
	for k, v in props do
		defaults[k] = v
	end
	local label = new("TextLabel", defaults)
	new("UITextSizeConstraint", { MaxTextSize = math.max(8, Kit.px(maxSize)), MinTextSize = 7, Parent = label })
	return label
end

-- Panel: dunkel, leicht transparent, leuchtender Rand
function Kit.panel(props: { [string]: any }, glow: Color3?): Frame
	local defaults: { [string]: any } = {
		BackgroundColor3 = Kit.Colors.Panel,
		BackgroundTransparency = 0.18,
		BorderSizePixel = 0,
	}
	for k, v in props do
		defaults[k] = v
	end
	local frame = new("Frame", defaults)
	Kit.corner(14).Parent = frame
	Kit.stroke(glow or Color3.fromRGB(120, 150, 255), 2, if glow then 0.25 else 0.65).Parent = frame
	return frame
end

-- Knopf mit Hover- und Klick-Animation
function Kit.button(props: { [string]: any }, color: Color3, onClick: (() -> ())?): TextButton
	local maxSize = props.MaxText or 26
	props.MaxText = nil
	local defaults: { [string]: any } = {
		BackgroundColor3 = color,
		Font = Kit.Font,
		TextColor3 = Color3.new(1, 1, 1),
		TextScaled = true,
		AutoButtonColor = false,
		TextStrokeTransparency = 0.55,
		BorderSizePixel = 0,
		Text = "",
	}
	for k, v in props do
		defaults[k] = v
	end
	local b = new("TextButton", defaults)
	Kit.corner(12).Parent = b
	Kit.stroke(Color3.new(1, 1, 1), 2, 0.7).Parent = b
	Kit.gradient(Color3.new(1, 1, 1), Color3.fromRGB(190, 190, 190)).Parent = b
	new("UITextSizeConstraint", { MaxTextSize = math.max(8, Kit.px(maxSize)), MinTextSize = 7, Parent = b })
	new("UIPadding", { PaddingLeft = UDim.new(0, Kit.px(6)), PaddingRight = UDim.new(0, Kit.px(6)), PaddingTop = UDim.new(0, Kit.px(3)), PaddingBottom = UDim.new(0, Kit.px(3)), Parent = b })
	local scale = new("UIScale", { Parent = b })
	b.MouseEnter:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1.06 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12), { Scale = 1 }):Play()
	end)
	b.MouseButton1Down:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.06), { Scale = 0.92 }):Play()
	end)
	b.MouseButton1Up:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end)
	if onClick then
		b.Activated:Connect(function()
			Kit.click()
			onClick()
		end)
	end
	return b
end

-- Fortschrittsbalken; gibt Füll-Frame und Text zurück
function Kit.bar(parent: Instance, props: { [string]: any }, a: Color3, b: Color3): (Frame, TextLabel, Frame)
	local defaults: { [string]: any } = { BackgroundColor3 = Color3.fromRGB(8, 10, 22), BorderSizePixel = 0, Parent = parent }
	for k, v in props do
		defaults[k] = v
	end
	local bg = new("Frame", defaults, { Kit.round() })
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = bg }, { Kit.round(), Kit.gradient(a, b, 0) })
	local text = Kit.text({ Size = UDim2.fromScale(1, 1), ZIndex = (bg.ZIndex or 1) + 2, TextStrokeTransparency = 0.3, MaxText = 16, Parent = bg })
	return fill, text, bg
end

function Kit.setBar(fill: Frame, ratio: number)
	local r = math.clamp(ratio, 0, 1)
	TweenService:Create(fill, TweenInfo.new(0.25, Enum.EasingStyle.Quad), { Size = UDim2.fromScale(r, 1) }):Play()
	fill.Visible = r > 0.001
end

-- kurzes "Pop" (z. B. wenn sich Münzen ändern)
function Kit.pop(gui: GuiObject)
	local scale = gui:FindFirstChildOfClass("UIScale") or new("UIScale", { Parent = gui })
	scale.Scale = 1.15
	TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back), { Scale = 1 }):Play()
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
