--!strict
--!optimize 2

local fluid = require(script.Parent.Parent.fluid)
local jecs = require(script.Parent.Parent.jecs)
local watch = require(script.Parent.Parent.watch)

local source = fluid.source
local read = fluid.read
local cleanup = fluid.cleanup
local effect = fluid.effect

local exports = {
	world = (nil :: any) :: jecs.World,
}

--- Whether an entity has a tag, component or pair.
local function use_entity_has(entity: fluid.UsedAs<jecs.Entity?>, id: jecs.Id<any>)
	local output = source(false)

	effect(function()
		local world = exports.world
		local subject = read(entity)
		if not subject then
			output(false)
			return
		end

		local alive, pending = true, false
		local function update()
			output(world:contains(subject) and world:has(subject, id))
		end
		local function removed()
			if not pending then
				pending = true
				task.defer(function()
					pending = false
					if alive then
						update()
					end
				end)
			end
		end

		cleanup(function()
			alive = false
		end)
		cleanup(watch(world, subject, id, update, removed))
		update()
	end)

	return output
end

exports.use_entity_has = use_entity_has

return exports
