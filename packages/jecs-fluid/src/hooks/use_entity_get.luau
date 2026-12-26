--!strict
--!optimize 2

local fluid = require(script.Parent.Parent.fluid)
local jecs = require(script.Parent.Parent.jecs)
local watch = require(script.Parent.Parent.watch)

local source = fluid.source
local effect = fluid.effect
local read = fluid.read
local cleanup = fluid.cleanup

local exports = {
	world = (nil :: any) :: jecs.World,
}

--- The value of a component or pair of an entity, nil if it is missing.
local function use_entity_get<T>(entity: fluid.UsedAs<jecs.Entity?>, id: jecs.Id<T>): () -> T?
	local output = source() :: fluid.Source<T?>
	local wildcard = jecs.IS_PAIR(id)
		and (jecs.ECS_PAIR_FIRST(id) == jecs.Wildcard or jecs.ECS_PAIR_SECOND(id) == jecs.Wildcard)

	effect(function()
		local world = exports.world
		local subject = read(entity)
		if not subject then
			output(nil)
			return
		end

		local function update()
			output(if world:contains(subject) then world:get(subject, id) else nil)
		end

		local removed: () -> ()
		if wildcard then
			local alive, pending = true, false
			cleanup(function()
				alive = false
			end)
			-- another pair can match too, only after the removal is it known which
			function removed()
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
		else
			function removed()
				output(nil)
			end
		end

		-- listen first, who reads the value can change it right away
		cleanup(watch(world, subject, id, update, removed))
		update()
	end)

	return output
end

exports.use_entity_get = use_entity_get

return exports
