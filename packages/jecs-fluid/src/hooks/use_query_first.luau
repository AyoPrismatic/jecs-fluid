local fluid = require(script.Parent.Parent.fluid)
local jecs = require(script.Parent.Parent.jecs)
local jecs_utils = require(script.Parent.Parent.jecs_utils)
local view = require(script.Parent.Parent.view)

local query_first = jecs_utils.query_first

local source = fluid.source
local read = fluid.read
local cleanup = fluid.cleanup
local effect = fluid.effect

local exports = {}

--- The first entity that matches a query and, if there is one, the predicator. It is selected again when entities
--- enter or leave the query, and with a predicator also when their values or the sources it reads change.
function use_query_first<T...>(query: fluid.UsedAs<jecs.Query<T...>?>, predicator: ((entity: jecs.Entity, T...) -> boolean)?)
	local current = source(nil :: jecs.Entity?)
	local version = source(0)
	local revision = 0
	local bound: any = nil

	local function select_again()
		revision += 1
		version(revision)
	end

	-- listens
	effect(function()
		local queried = read(query) :: any
		bound = queried

		if queried then
			local alive, pending = true, false
			local function later()
				if alive and not pending then
					pending = true
					task.defer(function()
						pending = false
						if alive then
							select_again()
						end
					end)
				end
			end

			local monitor = jecs_utils.monitor(queried)
			cleanup(function()
				alive = false
				monitor.disconnect()
			end)
			monitor.added(function(entity)
				if not alive then
					return
				end
				-- an excluded component that is being removed is still on the entity
				if queried:has(entity) then
					select_again()
				else
					later()
				end
			end)
			monitor.removed(later)

			if predicator then
				local observer = jecs_utils.observer(queried, later)
				cleanup(observer.disconnect)
			end
		end

		-- after listening, so that nothing between is missed
		select_again()
	end)

	-- selects. an effect of its own, so that what the predicator reads is tracked each time
	effect(function()
		version()
		local found = nil
		if bound then
			found = query_first(view(bound), predicator :: any)
		end
		current(found)
	end)

	return current
end

exports.use_query_first = use_query_first

return exports
