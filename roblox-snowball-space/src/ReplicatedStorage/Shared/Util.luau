local Util = {}

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx" }

-- 1234 -> "1.23K", 5600000 -> "5.6M"
function Util.Format(n: number): string
	n = math.floor(n)
	if n < 1000 then
		return tostring(n)
	end
	local value = n
	local i = 1
	while value >= 1000 and i < #SUFFIXES do
		value /= 1000
		i += 1
	end
	local pattern = if value < 10 then "%.2f%s" elseif value < 100 then "%.1f%s" else "%.0f%s"
	return string.format(pattern, value, SUFFIXES[i])
end

return Util
