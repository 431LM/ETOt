--!strict
local Util = {}

function Util.Format(n: number): string
	if n >= 1e6 then
		return string.format("%.1f Mio.", n / 1e6)
	elseif n >= 1e4 then
		return string.format("%.1fk", n / 1e3)
	end
	return tostring(math.floor(n))
end

function Util.FlatDist(a: Vector3, b: Vector3): number
	local d = a - b
	return math.sqrt(d.X * d.X + d.Z * d.Z)
end

function Util.CostText(cost: { [string]: number }, names: { [string]: any }): string
	local parts = {}
	for id, n in cost do
		local def = names[id]
		table.insert(parts, n .. "× " .. (if def then def.name else id))
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

return Util
