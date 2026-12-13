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
	-- Grundflächen: fast schwarz, kaum Farbe – die Nacht verschluckt alles
	Night = rgb(5, 6, 10), -- tiefstes Schwarz (Hintergründe)
	Midnight = rgb(10, 11, 17), -- Panels
	Dusk = rgb(20, 21, 30), -- erhöhte Flächen, Karten
	Fir = rgb(10, 24, 20), -- dunkles Tannengrün
	FirLight = rgb(24, 52, 42),
	-- Licht: knochenweiß statt strahlend
	Ice = rgb(222, 220, 212), -- Text
	Frost = rgb(128, 132, 146), -- gedämpfter Text
	Cyan = rgb(120, 210, 225), -- kaltes Geisterlicht (Fortschritt, Schnee)
	CyanDeep = rgb(40, 110, 130),
	-- Wert & Gefahr
	Gold = rgb(214, 160, 80), -- Kerzenlicht (Münzen, Belohnung)
	GoldBright = rgb(246, 196, 110),
	Red = rgb(190, 28, 40), -- Blut-Rot (Gefahr, Jagd)
	RedDeep = rgb(70, 8, 16),
	-- Kosmos
	Void = rgb(1, 1, 4),
	Aurora = rgb(110, 230, 170),
	Nebula = rgb(130, 90, 220),
}

-- Jeder Bereich der Navigation hat eine eigene Signaturfarbe, aber dieselbe Formensprache.
local P = Theme.Palette
Theme.Sections = {
	Shop = { accent = P.Gold, tint = rgb(24, 12, 10), title = "Schatzkammer", sub = "SHOP" },
	Collection = { accent = P.Cyan, tint = rgb(6, 14, 18), title = "Fotoalbum", sub = "SAMMLUNG" },
	Planets = { accent = rgb(140, 120, 230), tint = rgb(8, 6, 20), title = "Die Risse", sub = "DIMENSIONEN" },
	Quests = { accent = rgb(200, 180, 140), tint = rgb(16, 12, 8), title = "Opas Tagebuch", sub = "STORY & AUFTRÄGE" },
	Weapons = { accent = rgb(235, 235, 220), tint = rgb(14, 14, 16), title = "Ausrüstung", sub = "SCHMIEDE · RÜSTUNG · KAMERA" },
	Base = { accent = P.Red, tint = rgb(20, 8, 8), title = "Spukscheune", sub = "BASIS" },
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
