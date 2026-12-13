-- Events: zeitlich begrenzte Inhalte. Ein neues Event = ein neuer Eintrag hier, ohne Umbau des Spiels.
-- Zeiten sind Unix-Zeitstempel in UTC (z. B. https://www.unixtimestamp.com).
local Events = {}

export type EventDef = {
	id: string,
	name: string,
	color: Color3,
	startsAt: number,
	endsAt: number,
	coinMult: number, -- Bonus auf alle Münzen
	boss: string?, -- Event-Boss (Config.Enemies)
	bossPlanet: number, -- in welcher Dimension er erscheint
	bossEverySeconds: number,
	bossEgg: string?, -- Ei, das jeder bekommt, der den Boss fotografiert und heimbringt
	desc: string,
}

Events.List = {
	{
		id = "christmas2026",
		name = "Die Rauhnächte",
		color = Color3.fromRGB(255, 70, 90),
		startsAt = 1796083200, -- 01.12.2026 00:00 UTC
		endsAt = 1799280000, -- 07.01.2027 00:00 UTC
		coinMult = 1.25,
		boss = "frost_golem",
		bossPlanet = 1,
		bossEverySeconds = 8 * 60,
		bossEgg = "christmas",
		desc = "+25 % Münzen · der Eis-Golem wandert über den Frostmond · Rauhnacht-Eier mit Fluch-Wichteln",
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
