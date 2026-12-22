local plan = dofile("home/dot_config/hammerspoon/workspace_displays.lua")
local config = { main = "", secondary = "Laptop", secondaryFallback = "Side" }
local cases = {
	{ { "Laptop" }, "Laptop", "Laptop" },
	{ { "Desk" }, "Desk", "Desk" },
	{ { "Side" }, "Side", "Side" },
	{ { "Laptop", "Desk" }, "Desk", "Laptop" },
	{ { "Laptop", "Side" }, "Side", "Laptop" },
	{ { "Desk", "Side" }, "Desk", "Side" },
	{ { "Laptop", "Projector" }, "Projector", "Laptop" },
}

local function check(saved, case)
	local screens, main, secondary = case[1], case[2], case[3]
	local targets, changes = plan(config, screens, saved)
	for i = 1, 10 do
		local workspace = tostring(i)
		local expected = i <= 5 and main or secondary
		local changed = #screens == 2 and saved[workspace] ~= expected
		assert(targets[workspace] == expected, workspace .. " on " .. table.concat(screens, ", "))
		assert(changes[workspace] == (changed and expected or nil))
	end
	for workspace, target in pairs(changes) do
		assert(saved[workspace] and workspace ~= "Other")
		saved[workspace] = target
	end
	local _, repeated = plan(config, screens, saved)
	assert(next(repeated) == nil)
end

for _, from in ipairs(cases) do
	for _, via in ipairs(cases) do
		local saved = { Other = "Custom" }
		for i = 1, 10 do
			saved[tostring(i)] = "Disconnected"
		end
		check(saved, from)
		check(saved, via)
		check(saved, from)
		local screens = from[1]
		if #screens == 2 then
			check(saved, { { screens[2], screens[1] }, from[2], from[3] })
		end
	end
end

local function unchanged(settings, screens)
	local targets, changes = plan(settings, screens, { ["1"] = "Old", ["6"] = "Old" })
	assert(next(targets) == nil and next(changes) == nil)
end

unchanged(config, {})
unchanged(config, { "Laptop", "Desk", "Side" })
unchanged(config, { "Desk", "Projector" })
unchanged(config, { "Laptop", "Laptop" })
unchanged(config, { "Laptop", "" })
unchanged({ main = "Fixed", secondary = "Laptop" }, { "Desk", "Laptop" })
unchanged(nil, { "Desk", "Laptop" })

local partial, changes = plan(config, { "Side", "Laptop" }, { ["6"] = "", Other = "Custom" })
assert(partial["6"] == "Laptop" and changes["6"] == "Laptop")
assert(not partial["1"] and not changes["1"] and not partial.Other and not changes.Other)
