local function displayPair(config, screens)
	if #screens ~= 2 or type(config) ~= "table" or (config.main or "") ~= "" then
		return
	end
	local a, b = screens[1], screens[2]
	if a == b or a == "" or b == "" then
		return
	end
	for _, secondary in ipairs({ config.secondary, config.secondaryFallback }) do
		if secondary == a then
			return b, a
		elseif secondary == b then
			return a, b
		end
	end
end

return function(config, screens, saved)
	local targets, changes = {}, {}
	if #screens == 1 then
		for workspace in pairs(saved) do
			targets[workspace] = screens[1]
		end
		return targets, changes
	end

	local main, secondary = displayPair(config, screens)
	if not main then
		return targets, changes
	end
	for i = 1, 10 do
		local workspace = tostring(i)
		local current = saved[workspace]
		if current then
			local target = i <= 5 and main or secondary
			targets[workspace] = target
			if current ~= target then
				changes[workspace] = target
			end
		end
	end
	return targets, changes
end
