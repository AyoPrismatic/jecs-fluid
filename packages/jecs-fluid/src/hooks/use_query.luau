--!strict
--!optimize 2

local fluid = require(script.Parent.Parent.fluid)
local jecs = require(script.Parent.Parent.jecs)
local jecs_utils = require(script.Parent.Parent.jecs_utils)
local view = require(script.Parent.Parent.view)

local source = fluid.source
local read = fluid.read
local cleanup = fluid.cleanup
local effect = fluid.effect

local exports = {}

--- All entities that match a query. The source keeps one array and changes it, don't change or keep it.
local function use_query<T...>(query: fluid.UsedAs<jecs.Query<...any>?>?): () -> { jecs.Entity }
	local entities = {} :: { jecs.Entity }
	local rows = {} :: { [jecs.Entity]: number }

	local state = source(entities)

	local function insert(entity: jecs.Entity)
		table.insert(entities, entity)
		rows[entity] = #entities
	end

	local function take(entity: jecs.Entity)
		local row = rows[entity]
		rows[entity] = nil
		local last = table.remove(entities) :: jecs.Entity
		if last ~= entity then
			entities[row] = last
			rows[last] = row
		end
	end

	effect(function()
		local bound = read(query) :: jecs.Query<...any>?

		table.clear(entities)
		table.clear(rows)
		if not bound then
			state(entities)
			return
		end

		-- who left is taken out a moment later, together, and not at all if it came back
		local alive = true
		local queue = {} :: { jecs.Entity }
		local leaving = {} :: { [jecs.Entity]: true }

		local function flush()
			if not alive then
				return
			end
			local changed = false
			for _, entity in queue do
				if leaving[entity] then
					leaving[entity] = nil
					take(entity)
					changed = true
				end
			end
			table.clear(queue)
			if changed then
				state(entities)
			end
		end

		local monitor = jecs_utils.monitor(bound)
		cleanup(function()
			alive = false
			monitor.disconnect()
		end)

		monitor.added(function(entity)
			if not alive then
				return
			end
			if leaving[entity] then
				leaving[entity] = nil
			elseif not rows[entity] then
				insert(entity)
				state(entities)
			end
		end)

		monitor.removed(function(entity)
			if not alive or not rows[entity] or leaving[entity] then
				return
			end
			if #queue == 0 then
				task.defer(flush)
			end
			leaving[entity] = true
			table.insert(queue, entity)
		end)

		-- after listening, so that nothing between is missed
		for entity in view(bound):iter() do
			if not rows[entity] then
				insert(entity)
			end
		end
		state(entities)
	end)

	return state
end

exports.use_query = use_query

return exports
