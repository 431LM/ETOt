--!strict
-- Leitfaden: eine Kette klarer Aufgaben, die neue Spieler durch alle Kernsysteme führt.
-- kind: gather (Item gesammelt) | craft (Rezept) | build (Bauteil) | kill (Kreatur) | tame | eat | drink | level
-- target: ID oder "any". guide: wohin der Pfeil zeigt (Ressourcentyp, Kreatur oder "camp").
local Quests = {}

export type Quest = { id: string, title: string, text: string, kind: string, target: string, amount: number, xp: number, guide: string?, chapter: string }

Quests.List = {
	{ id = "q_wood", chapter = "Erwachen", title = "Holz sammeln", text = "Schlage mit ANGRIFF auf einen Baum. Sammle 8 Holz.", kind = "gather", target = "wood", amount = 8, xp = 20, guide = "tree" },
	{ id = "q_stone", chapter = "Erwachen", title = "Stein sammeln", text = "Schlage auf Felsen. Sammle 8 Stein.", kind = "gather", target = "stone", amount = 8, xp = 20, guide = "rock" },
	{ id = "q_fiber", chapter = "Erwachen", title = "Fasern zupfen", text = "Halte E (oder tippe) an einem Busch. Sammle 6 Faser.", kind = "gather", target = "fiber", amount = 6, xp = 20, guide = "bush" },
	{ id = "q_hatchet", chapter = "Erwachen", title = "Das erste Werkzeug", text = "Öffne HERSTELLEN und baue ein Steinbeil.", kind = "craft", target = "stone_hatchet", amount = 1, xp = 40 },
	{ id = "q_pick", chapter = "Erwachen", title = "Spitzhacke", text = "Stelle eine Steinspitzhacke her – sie baut Eisenerz ab.", kind = "craft", target = "stone_pickaxe", amount = 1, xp = 40 },
	{ id = "q_fire", chapter = "Überleben", title = "Ein Feuer im Wald", text = "Öffne BAUEN und setze ein Lagerfeuer außerhalb des Lagers.", kind = "build", target = "campfire", amount = 1, xp = 40 },
	{ id = "q_hunt", chapter = "Überleben", title = "Die Jagd", text = "Erlege einen Waldhirsch auf der Lichtung.", kind = "kill", target = "deer", amount = 1, xp = 50, guide = "deer" },
	{ id = "q_cook", chapter = "Überleben", title = "Etwas Warmes", text = "Brate am Lagerfeuer Fleisch und iss es.", kind = "eat", target = "cooked_meat", amount = 1, xp = 40 },
	{ id = "q_drink", chapter = "Überleben", title = "Durst", text = "Stell dich in den Fluss und drücke TRINKEN.", kind = "drink", target = "any", amount = 1, xp = 30, guide = "water" },
	{ id = "q_found", chapter = "Festung", title = "Grundstein", text = "Baue 4 Fundamente nebeneinander.", kind = "build", target = "foundation", amount = 4, xp = 60 },
	{ id = "q_walls", chapter = "Festung", title = "Mauern hoch", text = "Setze 6 Wände auf die Fundamentkanten.", kind = "build", target = "wall", amount = 6, xp = 60 },
	{ id = "q_door", chapter = "Festung", title = "Nur für dich", text = "Baue einen Türrahmen und setze eine Tür hinein.", kind = "build", target = "door", amount = 1, xp = 60 },
	{ id = "q_bench", chapter = "Festung", title = "Werkstatt", text = "Baue eine Werkbank und eine Schlafstelle.", kind = "build", target = "bed", amount = 1, xp = 80 },
	{ id = "q_iron", chapter = "Eisenzeit", title = "Eisenerz", text = "Baue mit der Spitzhacke 10 Eisenerz an den rostroten Felsen ab.", kind = "gather", target = "iron_ore", amount = 10, xp = 70, guide = "iron" },
	{ id = "q_forge", chapter = "Eisenzeit", title = "Die Schmiede", text = "Baue eine Schmiede und schmelze 5 Eisenbarren.", kind = "craft", target = "iron_ingot", amount = 5, xp = 90 },
	{ id = "q_sword", chapter = "Eisenzeit", title = "Klinge der Wanderer", text = "Schmiede ein Eisenschwert (ab Stufe 4).", kind = "craft", target = "iron_sword", amount = 1, xp = 120 },
	{ id = "q_wolf", chapter = "Bändiger", title = "Ein treuer Gefährte", text = "Schwäche einen Wolf, bis er erschöpft zusammenbricht. Dann füttere ihn mit rohem Fleisch.", kind = "tame", target = "wolf", amount = 1, xp = 150, guide = "wolf" },
	{ id = "q_fiend", chapter = "Bändiger", title = "Dornen in der Nacht", text = "Besiege einen Dornschlinger bei den Ruinen.", kind = "kill", target = "thorn_fiend", amount = 1, xp = 150, guide = "thorn_fiend" },
	{ id = "q_troll", chapter = "Bändiger", title = "Der Moostroll", text = "Besiege einen Moostroll in den Hügeln (am besten mit Freunden).", kind = "kill", target = "troll", amount = 1, xp = 250, guide = "troll" },
	{ id = "q_crystal", chapter = "Tiefen", title = "Mondkristalle", text = "Finde die Höhle im Hügel und baue 4 Mondkristalle ab (Eisenspitzhacke).", kind = "gather", target = "crystal", amount = 4, xp = 200, guide = "crystal" },
	{ id = "q_staff", chapter = "Tiefen", title = "Glut in der Hand", text = "Stelle an der Werkbank einen Glutstab her.", kind = "craft", target = "ember_staff", amount = 1, xp = 300 },
} :: { Quest }

Quests.ById = {} :: { [string]: Quest }
for _, q in Quests.List do
	Quests.ById[q.id] = q
end

return Quests
