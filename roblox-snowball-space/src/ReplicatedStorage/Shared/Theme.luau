-- Theme: die Design-Sprache „Cosmic Christmas Nightmare“.
-- Eine einzige Quelle für Farben, Schriften und Materialien. Welt (Server) und Oberfläche (Client) nutzen sie gemeinsam,
-- damit alles aus einem Guss wirkt.
--
-- Leitidee: Eine stille, wunderschöne Winternacht unter einem kosmischen Himmel, in der etwas nicht stimmt.
--   * Grundton:  tiefes Mitternachtsblau und dunkles Tannengrün (Nacht, Wald, Ruhe)
--   * Licht:     Eisweiß und magisches Cyan (Schnee, Sterne, Magie)
--   * Wert:      dezentes Gold (Münzen, Belohnungen, Seltenheit) – sparsam eingesetzt
--   * Gefahr:    gezieltes Rot (Krampus, Bosse, Warnungen) – nur dort, wo es etwas bedeutet
local Theme = {}

local rgb = Color3.fromRGB

Theme.Palette = {
	-- Grundflächen
	Night = rgb(9, 13, 30), -- tiefstes Mitternachtsblau (Hintergründe)
	Midnight = rgb(16, 24, 52), -- Panels
	Dusk = rgb(28, 40, 78), -- erhöhte Flächen, Karten
	Fir = rgb(16, 44, 38), -- dunkles Tannengrün
	FirLight = rgb(34, 82, 64),
	-- Licht
	Ice = rgb(236, 246, 255), -- Eisweiß (Text, Schnee)
	Frost = rgb(160, 190, 222), -- gedämpfter Text
	Cyan = rgb(96, 232, 255), -- magisches Cyan (Fortschritt, Magie, Schnee)
	CyanDeep = rgb(30, 150, 200),
	-- Wert & Gefahr
	Gold = rgb(232, 196, 110), -- dezentes Gold (Münzen, Rahmen, Seltenheit)
	GoldBright = rgb(255, 222, 140),
	Red = rgb(214, 48, 64), -- gezielte rote Akzente (Gefahr, Krampus, Kauf)
	RedDeep = rgb(120, 18, 34),
	-- Kosmos
	Void = rgb(4, 5, 14),
	Aurora = rgb(120, 255, 200),
	Nebula = rgb(150, 110, 255),
}

-- Jeder Bereich der Navigation hat eine eigene Signaturfarbe, aber dieselbe Formensprache.
local P = Theme.Palette
Theme.Sections = {
	Shop = { accent = P.Gold, tint = rgb(46, 26, 30), title = "Schatzkammer", sub = "SHOP" },
	Collection = { accent = P.Cyan, tint = rgb(14, 34, 54), title = "Bestiarium", sub = "SAMMLUNG" },
	Planets = { accent = rgb(150, 170, 255), tint = rgb(12, 14, 40), title = "Sternenkarte", sub = "PLANETEN" },
	Quests = { accent = rgb(130, 220, 160), tint = rgb(14, 36, 30), title = "Expeditionsbuch", sub = "QUESTS" },
	Weapons = { accent = P.Red, tint = rgb(40, 16, 24), title = "Arsenal", sub = "WAFFEN" },
	Base = { accent = P.GoldBright, tint = rgb(20, 30, 46), title = "Galerie", sub = "BASIS" },
}

-- Typografie: zwei Stimmen.
--   Display (Fondamento): märchenhaft-unheimliche Namen – Planeten, Monster, Fenstertitel.
--   Label   (Michroma):   kosmisch-technische Beschriftung in Großbuchstaben – Werte, Kategorien.
--   Body    (Gotham):     gut lesbarer Fließtext.
Theme.Fonts = {
	Display = Enum.Font.Fondamento,
	Label = Enum.Font.Michroma,
	Number = Enum.Font.Michroma,
	Body = Enum.Font.GothamMedium,
	Strong = Enum.Font.GothamBold,
}

-- Bewegung: kurze, weiche Übergänge, nie hüpfig-cartoonhaft.
Theme.Motion = {
	Fast = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Normal = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
	Slow = TweenInfo.new(0.6, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
	Breathe = TweenInfo.new(1.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
}

-- Abstände (in Basis-Pixeln, vor Skalierung): 4er-Raster.
Theme.Space = { xs = 4, s = 8, m = 12, l = 16, xl = 24 }

-- Welt-Materialien der Designsprache
Theme.World = {
	Obsidian = rgb(18, 20, 34), -- dunkler, polierter Stein (Galerie, Arenen)
	ObsidianMaterial = Enum.Material.Marble,
	Inlay = P.Gold, -- Goldintarsien
	IceCrystal = rgb(150, 230, 255),
	Snow = rgb(232, 240, 252),
	FirNeedle = rgb(20, 62, 48),
	Bark = rgb(46, 34, 30),
	Lantern = rgb(255, 196, 120), -- warmes Laternenlicht als Kontrast zur kalten Nacht
}

-- Seltenheit wird über Licht inszeniert, nicht über Bonbonfarben
Theme.RarityLight = {
	Common = { brightness = 0, particles = 0 },
	Uncommon = { brightness = 0.6, particles = 2 },
	Rare = { brightness = 1.2, particles = 5 },
	Epic = { brightness = 1.8, particles = 9 },
	Legendary = { brightness = 2.6, particles = 14 },
	Mythic = { brightness = 3.2, particles = 20 },
	Secret = { brightness = 3.2, particles = 24 },
}

return Theme
