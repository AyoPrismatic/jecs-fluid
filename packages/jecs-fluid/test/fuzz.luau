--!strict
--!optimize 2

-- Random changes to a world. After the deferred work every hook has to agree with the world.
type Check = { name: string, read: () -> unknown, expected: () -> unknown }
type View = {
	checks: { Check },
	list: () -> { number },
	raw: () -> { number },
	first: () -> number?,
	chosen: () -> number?,
}

return function(hooks: any, jecs: any, Fluid: any, flush: () -> (), seeds: number)
	local pair, W = jecs.pair, jecs.Wildcard
	local failures = {}

	for seed = 1, seeds do
		local x = seed * 7919
		local function rand(n: number)
			x = (x * 1103515245 + 12345) % 2147483648
			return (x // 65536) % n + 1
		end
		local world = jecs.world()
		hooks.world(world)
		local A, R = world:component(), world:component()
		local T, Hidden, E, X, Y = world:entity(), world:entity(), world:entity(), world:entity(), world:entity()
		world:add(E, jecs.Exclusive)
		local targets = { X, Y }

		local entities: { number } = {}
		for i = 1, 4 do
			entities[i] = world:entity()
		end

		local cached = world:query(A):without(Hidden):cached()
		local related = world:query(pair(R, W))
		local function big(_, value: number)
			return value >= 2
		end

		local values: { [string]: number } = { A = A, RX = pair(R, X), ["R*"] = pair(R, W), ["*X"] = pair(W, X) }
		local tags: { [string]: number } = { T = T, ["R*"] = pair(R, W), ["*Y"] = pair(W, Y), EX = pair(E, X) }
		local relations: { [string]: number } = { R = R, E = E }

		local function mount(): (() -> (), View)
			local watched = table.clone(entities)
			return Fluid.root(function()
				local checks: { Check } = {}
				for _, e in watched do
					for name, id in values do
						local got = hooks.use_entity_get(e, id)
						table.insert(checks, {
							name = `get {name} {e}`,
							read = got,
							expected = function()
								return if world:contains(e) then world:get(e, id) else nil
							end,
						})
					end
					for name, id in tags do
						table.insert(checks, {
							name = `has {name} {e}`,
							read = hooks.use_entity_has(e, id),
							expected = function()
								return world:contains(e) and world:has(e, id)
							end,
						})
					end
					for name, relation in relations do
						table.insert(checks, {
							name = `target {name} {e}`,
							read = hooks.use_target(e, relation),
							expected = function()
								return if world:contains(e) then world:target(e, relation) else nil
							end,
						})
					end
				end
				return {
					checks = checks,
					list = hooks.use_query(cached),
					raw = hooks.use_query(related),
					first = hooks.use_query_first(cached),
					chosen = hooks.use_query_first(cached, big),
				}
			end)
		end

		local destroy, view = mount()
		local log = {}
		local problem

		local function matches(query): { number }
			local found = {}
			for e in world:query(table.unpack(query.ids)):without(table.unpack(query.filter_without or {})) do
				table.insert(found, e)
			end
			table.sort(found)
			return found
		end
		local function same(list: { number }, query)
			local copy = table.clone(list)
			table.sort(copy)
			local expected = matches(query)
			if #copy ~= #expected then
				return false
			end
			for i, e in expected do
				if copy[i] ~= e then
					return false
				end
			end
			return true
		end
		local function check(): string?
			for _, case in view.checks do
				local got, expected = case.read(), case.expected()
				if got ~= expected then
					return `{case.name}: {got} instead of {expected}`
				end
			end
			if not same(view.list(), cached) then
				return "use_query differs"
			end
			if not same(view.raw(), related) then
				return "use_query of a wildcard differs"
			end
			local first = view.first()
			if (first == nil) ~= (#matches(cached) == 0) or (first and not cached:has(first)) then
				return `use_query_first: {first}`
			end
			local chosen = view.chosen()
			local any: boolean = false
			for _, e in matches(cached) do
				any = any or world:get(e, A) >= 2
			end
			if (chosen == nil) == any or (chosen and not (cached:has(chosen) and world:get(chosen, A) >= 2)) then
				return `use_query_first with a predicator: {chosen}`
			end
			return nil
		end

		local ok, err = pcall(function()
			for step = 1, 60 do
				local slot = rand(#entities)
				local e = entities[slot]
				local kind = rand(16)
				local target = targets[rand(2)]
				if not world:contains(e) then
					entities[slot] = world:entity()
				elseif kind <= 3 then
					local value = rand(4) - 1
					table.insert(log, `set A={value} {e}`)
					world:set(e, A, value)
				elseif kind == 4 then
					table.insert(log, `remove A {e}`)
					world:remove(e, A)
				elseif kind == 5 then
					table.insert(log, `toggle T {e}`)
					if world:has(e, T) then
						world:remove(e, T)
					else
						world:add(e, T)
					end
				elseif kind == 6 then
					table.insert(log, `toggle Hidden {e}`)
					if world:has(e, Hidden) then
						world:remove(e, Hidden)
					else
						world:add(e, Hidden)
					end
				elseif kind <= 8 then
					table.insert(log, `set (R,{target})={step} {e}`)
					world:set(e, pair(R, target), step)
				elseif kind == 9 then
					table.insert(log, `remove (R,{target}) {e}`)
					world:remove(e, pair(R, target))
				elseif kind == 10 then
					table.insert(log, `add (E,{target}) {e}`)
					world:add(e, pair(E, target))
				elseif kind == 11 then
					table.insert(log, `remove (E,{target}) {e}`)
					world:remove(e, pair(E, target))
				elseif kind == 12 then
					table.insert(log, `clear {e}`)
					world:clear(e)
				elseif kind == 13 and rand(3) == 1 then
					table.insert(log, `delete {e}`)
					world:delete(e)
				elseif kind == 14 and rand(3) == 1 then
					table.insert(log, "remount")
					destroy()
					destroy, view = mount()
				end
				if rand(3) == 1 then
					table.insert(log, "|")
					flush()
					problem = check()
					if problem then
						return
					end
				end
			end
			flush()
			problem = check()
		end)
		if not ok then
			problem = `ERROR {err}`
		end
		pcall(destroy)
		if problem then
			table.insert(failures, `seed {seed}: {problem}: {table.concat(log, "; ", math.max(1, #log - 8))}`)
		end
	end
	return failures
end
