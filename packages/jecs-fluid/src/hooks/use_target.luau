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

--- The first target of a relation of an entity.
local function use_target<T>(entity: fluid.UsedAs<jecs.Entity?>, relation: jecs.Id<T>)
	local output = source(nil :: jecs.Entity?)

	effect(function()
		local world = exports.world
		local subject = read(entity)
		if not subject then
			output(nil)
			return
		end

		local alive, pending = true, false
		local function update()
			output(if world:contains(subject) then world:target(subject, relation) else nil)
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
		cleanup(watch(world, subject, jecs.pair(relation :: any, jecs.Wildcard), update, removed))
		update()
	end)

	return output
end

exports.use_target = use_target

return exports
