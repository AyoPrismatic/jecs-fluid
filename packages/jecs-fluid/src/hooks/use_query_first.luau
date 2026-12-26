--!strict
--!optimize 2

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

-- query_first with a predicator, without its call and varargs for each row. The predicator gets the same arguments
@native
local function first_match(query: jecs.Query<...any>, predicator: (...any) -> boolean): jecs.Entity?
	local count = #query.ids
	if count > 3 then
		return (query_first(query, predicator))
	end
	local iterator = query:iter()
	if count == 0 then
		for entity in iterator do
			if predicator(entity) then
				return entity
			end
		end
	elseif count == 1 then
		for entity, a in iterator do
			if predicator(entity, a) then
				return entity
			end
		end
	elseif count == 2 then
		for entity, a, b in iterator do
			if predicator(entity, a, b) then
				return entity
			end
		end
	else
		for entity, a, b, c in iterator do
			if predicator(entity, a, b, c) then
				return entity
			end
		end
	end
	return nil
end

--- The first entity that matches a query and, if there is one, the predicator. It is selected again when entities
--- enter or leave the query, and with a predicator also when their values or the sources it reads change.
local function use_query_first<T...>(
	query: fluid.UsedAs<jecs.Query<T...>?>,
	predicator: ((entity: jecs.Entity, T...) -> boolean)?
)
	local current = source(nil :: jecs.Entity?)
	local version = source(0)
	local revision = 0
	local bound: jecs.Query<T...>? = nil

	local function select_again()
		revision += 1
		version(revision)
	end

	-- listens
	effect(function()
		local queried = read(query) :: jecs.Query<T...>?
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
			found = if predicator then first_match(view(bound), predicator :: any) else query_first(view(bound))
		end
		current(found)
	end)

	return current
end

exports.use_query_first = use_query_first

return exports
