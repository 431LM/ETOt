-- Events: zeitlich begrenzte Inhalte. Ein neues Event = ein neuer Eintrag hier, ohne Umbau des Spiels.
-- Zeiten sind Unix-Zeitstempel in UTC (z. B. https://www.unixtimestamp.com).
local Events = {}

export type EventDef = {
	id: string,
	name: string,
	icon: string,
	color: Color3,
	startsAt: number,
	endsAt: number,
	coinMult: number, -- Bonus auf alle Münzen
	boss: string?, -- Event-Boss (Config.Enemies)
	bossPlanet: number, -- auf welchem Planeten er erscheint
	bossEverySeconds: number,
	bossEgg: string?, -- Ei, das jeder Teilnehmer beim Sieg bekommt
	desc: string,
}

Events.List = {
	{
		id = "christmas2026",
		name = "Horror-Weihnachten",
		icon = "🎄",
		color = Color3.fromRGB(255, 70, 90),
		startsAt = 1796083200, -- 01.12.2026 00:00 UTC
		endsAt = 1799280000, -- 07.01.2027 00:00 UTC
		coinMult = 1.25,
		boss = "frost_golem",
		bossPlanet = 1,
		bossEverySeconds = 8 * 60,
		bossEgg = "christmas",
		desc = "+25 % Münzen · Eis-Golem auf dem Frostmond · Weihnachts-Eier mit Fluch-Wichteln",
	},
} :: { EventDef }

function Events.Active(now: number): EventDef?
	for _, e in Events.List do
		if now >= e.startsAt and now < e.endsAt then
			return e
		end
	end
	return nil
end

return Events
