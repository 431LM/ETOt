-- Cameras: die Ausrüstung. Statt Waffen trägt man eine alte Blitzkamera.
-- focus: Tempo beim Scharfstellen (×), range: Reichweite (×), flash: Blendzeit (×)
local Cameras = {}

export type CameraDef = {
	id: string,
	name: string,
	desc: string,
	strength: string,
	focus: number,
	range: number,
	flash: number,
	price: number, -- Münzen (0 = nicht kaufbar)
	requiresPlanet: number,
	source: string, -- "start" | "shop" | "starter" | "drop"
	color: Color3, -- Farbe des Blitzes
	body: Color3,
	trim: Color3,
}

Cameras.List = {
	{
		id = "box", name = "Opas Box-Kamera", desc = "Schwer, laut, zuverlässig. Sie hat schon Schlimmeres gesehen.",
		strength = "Ausgewogen", focus = 1, range = 1, flash = 1, price = 0, requiresPlanet = 0, source = "start",
		color = Color3.fromRGB(255, 244, 220), body = Color3.fromRGB(40, 30, 26), trim = Color3.fromRGB(150, 120, 70),
	},
	{
		id = "polaroid", name = "Sofortbild", desc = "Das Bild kommt sofort heraus. Das Monster auch.",
		strength = "+25 % Fokus-Tempo", focus = 1.25, range = 1, flash = 1, price = 2500, requiresPlanet = 1, source = "shop",
		color = Color3.fromRGB(255, 250, 240), body = Color3.fromRGB(220, 214, 200), trim = Color3.fromRGB(30, 30, 34),
	},
	{
		id = "tele", name = "Teleobjektiv", desc = "Fotografiere aus sicherer Entfernung.",
		strength = "+35 % Reichweite", focus = 1.1, range = 1.35, flash = 1, price = 40000, requiresPlanet = 2, source = "shop",
		color = Color3.fromRGB(220, 240, 255), body = Color3.fromRGB(24, 24, 28), trim = Color3.fromRGB(190, 190, 200),
	},
	{
		id = "magnesium", name = "Magnesium-Blitz", desc = "Ein Blitz wie ein Sonnenaufgang. Monster bleiben länger stehen.",
		strength = "+60 % Blendzeit", focus = 1.15, range = 1.1, flash = 1.6, price = 450000, requiresPlanet = 3, source = "shop",
		color = Color3.fromRGB(255, 255, 255), body = Color3.fromRGB(70, 50, 30), trim = Color3.fromRGB(230, 200, 120),
	},
	{
		id = "aurora", name = "Polarlicht-Linse", desc = "Fängt das Licht des Nordens. Nur für Pioniere.",
		strength = "+30 % Fokus, +20 % Blendzeit", focus = 1.3, range = 1.1, flash = 1.2, price = 0, requiresPlanet = 0, source = "starter",
		color = Color3.fromRGB(140, 255, 210), body = Color3.fromRGB(20, 40, 44), trim = Color3.fromRGB(140, 255, 210),
	},
	{
		id = "ghost", name = "Geisterlinse", desc = "Sie zeigt, was niemand sehen will. Beute des Dunklen Weihnachtsmanns.",
		strength = "+60 % Fokus, +30 % Reichweite, +40 % Blendzeit", focus = 1.6, range = 1.3, flash = 1.4, price = 0, requiresPlanet = 4, source = "drop",
		color = Color3.fromRGB(190, 120, 255), body = Color3.fromRGB(14, 8, 24), trim = Color3.fromRGB(190, 120, 255),
	},
} :: { CameraDef }

Cameras.ById = {} :: { [string]: CameraDef }
for _, c in Cameras.List do
	Cameras.ById[c.id] = c
end
Cameras.Default = "box"

return Cameras
