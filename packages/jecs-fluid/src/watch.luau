--!strict
--!optimize 2

-- Subscriptions of the entity hooks. jecs calls every listener of a component for every entity that has it, so
-- here is one listener per world and component, and it finds the hooks of the entity.
local jecs = require(script.Parent.jecs)
local jecs_utils = require(script.Parent.jecs_utils)

local IS_PAIR, FIRST, SECOND = jecs.IS_PAIR, jecs.ECS_PAIR_FIRST, jecs.ECS_PAIR_SECOND
local Wildcard = jecs.Wildcard

-- `id` is the id that is watched, nil matches every pair of the component, false marks a stopped hook
type Callback = () -> ()
type Watcher = { id: jecs.Id? | false, changed: Callback, removed: Callback }
type Hub = {
	watchers: { [jecs.Entity]: { Watcher } },
	dead: { [jecs.Entity]: number? },
	count: number,
	disconnects: { Callback },
}

local worlds: { [jecs.World]: { [jecs.Id]: Hub? } } = {}

local function nothing() end

local function subscribe(world: jecs.World, component: jecs.Id, entity: jecs.Entity, watcher: Watcher): () -> ()
	local components = worlds[world]
	if not components then
		components = {}
		worlds[world] = components
	end

	local existing = components[component]
	local hub: Hub
	if existing then
		hub = existing
	else
		local watchers: { [jecs.Entity]: { Watcher } } = {}

		@native
		local function dispatch(removing: boolean, subject: jecs.Entity, id: jecs.Id)
			local list = watchers[subject]
			if not list then
				return
			end
			if not list[2] then
				local only = list[1]
				if only.id == id or (only.id == nil and IS_PAIR(id)) then
					(if removing then only.removed else only.changed)()
				end
				return
			end
			-- Each dispatch snapshots its own upper bound, including nested changes.
			local length = #list
			for i, other in list do
				if i > length then
					break
				end
				if other.id == id or (other.id == nil and IS_PAIR(id)) then
					if removing then
						other.removed()
					else
						other.changed()
					end
				end
			end
		end
		local function changed(subject: jecs.Entity, id: jecs.Id)
			dispatch(false, subject, id)
		end

		-- `dead` counts the stopped hooks that are still in a list
		local disconnects = table.create(3) :: { Callback }
		hub = { watchers = watchers, dead = {}, count = 0, disconnects = disconnects }
		components[component] = hub
		disconnects[1] = world:added(component, changed)
		disconnects[2] = world:changed(component, changed)
		disconnects[3] = world:removed(component, function(subject, id)
			dispatch(true, subject, id)
		end)
	end

	local list = hub.watchers[entity]
	if not list then
		list = {}
		hub.watchers[entity] = list
	end
	table.insert(list, watcher)
	hub.count += 1

	return function()
		if watcher.id == false then
			return
		end
		watcher.id = false
		watcher.changed, watcher.removed = nothing, nothing -- frees what they hold while it is still listed
		hub.count -= 1

		-- a running dispatch keeps its list, so never remove in place: rebuild once over a quarter has stopped
		local listed = hub.watchers[entity]
		if not listed[2] then
			hub.watchers[entity] = nil
		else
			local dead = (hub.dead[entity] or 0) + 1
			if dead * 4 <= #listed then
				hub.dead[entity] = dead
			else
				local rest = table.create(#listed - dead) :: { Watcher }
				for _, other in listed do
					if other.id ~= false then
						table.insert(rest, other)
					end
				end
				hub.watchers[entity] = rest
				hub.dead[entity] = nil
			end
		end

		if hub.count == 0 then
			for _, disconnect in hub.disconnects do
				disconnect()
			end
			components[component] = nil
			if next(components) == nil then
				worlds[world] = nil
			end
		end
	end
end

--- Calls `changed` when `id` is added to the entity or changed, and `removed` before it is removed. `id` can be a
--- pair, also with a wildcard. Returns a function that stops.
local function watch(
	world: jecs.World,
	entity: jecs.Entity,
	id: jecs.Id,
	changed: Callback,
	removed: Callback
): () -> ()
	if not IS_PAIR(id) then
		return subscribe(world, id, entity, { id = id, changed = changed, removed = removed })
	elseif FIRST(id) ~= Wildcard then
		local exact = if SECOND(id) == Wildcard then nil else id
		local relation = jecs.pair_first(world, id)
		return subscribe(world, relation, entity, { id = exact, changed = changed, removed = removed })
	end

	-- pair(Wildcard, target): the relations are not known before the entity has them
	local target = SECOND(id)
	local stops: { () -> () } = {}
	local known: { [jecs.Id]: true } = {}

	local function discover()
		if not world:contains(entity) then
			return
		end
		for _, actual in jecs.record(world, entity).archetype.types do
			if IS_PAIR(actual) and SECOND(actual) == target and not known[actual] then
				known[actual] = true
				local relation = jecs.pair_first(world, actual)
				table.insert(
					stops,
					subscribe(world, relation, entity, {
						id = actual,
						changed = nothing, -- the observer sees those
						removed = removed,
					})
				)
			end
		end
	end

	local observer = jecs_utils.observer(world:query(id), function(subject)
		if subject == entity then
			discover()
			changed()
		end
	end)
	discover()

	return function()
		observer.disconnect()
		for _, stop in stops do
			stop()
		end
		table.clear(stops)
	end
end

return watch
