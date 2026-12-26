--!strict
--!optimize 2

-- Jecs Fluid spec. Run from packages/jecs-fluid after `wally install`: `lune run test/spec` (optional arg: id filter).
-- SRC=<dir> tests another copy of the source. There is no upstream suite. Results: test/tests.json.

local process = require("@lune/process")
local H = require("./harness")
local fuzz = require("./fuzz")
local test, eq, deepEq = H.test, H.eq, H.deepEq

H.reflect()
H.env.server, H.env.client = false, true
H.globals.script = nil
H.globals._G = { __DEV__ = process.env.DEV ~= nil }

local packages = H.tree("Packages", "Packages", H.services.ReplicatedStorage)
local hooks = H.require(H.tree(process.env.SRC or "src", "jecs-fluid", packages))
local Fluid = H.require(packages.fluid)
local jecs = H.require(packages.jecs)
local pair, Wildcard = jecs.pair, jecs.Wildcard
local flush = H.flush

-- A world and a scope. `mount` runs hooks in a new root and returns its destructor and their results.
local function setup()
	H.takeErrors()
	local world = jecs.world()
	hooks.world(world)
	return world
end
local function mount(fn)
	return Fluid.root(function()
		return fn()
	end)
end
local function sorted(list)
	local copy = table.clone(list)
	table.sort(copy)
	return copy
end
local function quiet()
	local errors = H.takeErrors()
	eq(#errors, 0, tostring(errors[1]))
end

test("api/every-hook-has-both-names", function()
	local names: { [string]: string } = {
		use_entity_get = "useEntityGet",
		use_entity_has = "useEntityHas",
		use_query_first = "useQueryFirst",
		use_query = "useQuery",
		use_target = "useTarget",
	}
	for snake, camel in names do
		eq(type(hooks[snake]), "function")
		eq(hooks[camel], hooks[snake])
	end
	local world = setup()
	eq(hooks.__world, world)
end)

test("smoke/hooks-follow-the-world", function()
	local world = setup()
	local A, T, R = world:component(), world:entity(), world:component()
	local e, other = world:entity(), world:entity()
	local destroy, list, value, has, target, first = mount(function()
		return hooks.use_query(world:query(A):cached()),
			hooks.use_entity_get(e, A),
			hooks.use_entity_has(e, T),
			hooks.use_target(e, R),
			hooks.use_query_first(world:query(A):cached())
	end)
	eq(#list(), 0)
	eq(value(), nil)
	eq(has(), false)
	eq(target(), nil)
	eq(first(), nil)
	world:set(e, A, 5)
	world:add(e, T)
	world:add(e, pair(R, other))
	deepEq(list(), { e }, "additions are immediate")
	eq(value(), 5)
	eq(has(), true)
	eq(target(), other)
	eq(first(), e)
	world:set(e, A, 6)
	eq(value(), 6)
	world:remove(e, A)
	eq(value(), nil)
	world:remove(e, T)
	world:remove(e, pair(R, other))
	flush()
	eq(#list(), 0)
	eq(has(), false)
	eq(target(), nil)
	eq(first(), nil)
	destroy()
	world:set(e, A, 7)
	eq(value(), nil)
	quiet()
end)

test("smoke/delete-and-seeded-rows", function()
	local world = setup()
	local A = world:component()
	local made = {}
	for i = 1, 5 do
		made[i] = world:entity()
		world:set(made[i], A, i)
	end
	local destroy, list, value = mount(function()
		return hooks.use_query(world:query(A)), hooks.use_entity_get(made[3], A)
	end)
	deepEq(sorted(list()), made)
	eq(value(), 3)
	world:delete(made[3])
	world:delete(made[1])
	flush()
	deepEq(sorted(list()), { made[2], made[4], made[5] })
	eq(value(), nil)
	destroy()
	quiet()
end)

test("B01/back-before-the-removal-ran", function()
	local world = setup()
	local A, Hidden = world:component(), world:entity()
	local e = world:entity()
	world:set(e, A, 1)
	local destroy, list, shown = mount(function()
		return hooks.use_query(world:query(A):cached()), hooks.use_query(world:query(A):without(Hidden):cached())
	end)
	world:remove(e, A)
	world:set(e, A, 2)
	world:add(e, Hidden)
	world:remove(e, Hidden)
	flush()
	deepEq(list(), { e })
	deepEq(shown(), { e })
	world:remove(e, A)
	world:set(e, A, 3)
	world:remove(e, A)
	flush()
	eq(#list(), 0)
	destroy()
	quiet()
end)

test("B02/removals-end-with-their-subscription", function()
	local world = setup()
	local A, B, T, R = world:component(), world:component(), world:entity(), world:component()
	local e, other = world:entity(), world:entity()
	world:set(e, A, 1)
	world:set(e, B, 1)
	world:add(e, T)
	world:add(e, pair(R, other))
	local input = Fluid.source(world:query(A):cached())
	local destroy, list, first, has, target = mount(function()
		return hooks.use_query(input), hooks.use_query_first(input), hooks.use_entity_has(e, T), hooks.use_target(e, R)
	end)
	world:remove(e, A)
	input(world:query(B):cached())
	flush()
	deepEq(list(), { e }, "the removal of the first query must not touch the second")
	eq(first(), e)
	world:remove(e, B)
	input(nil)
	flush()
	eq(#list(), 0)
	eq(first(), nil)
	world:remove(e, T)
	world:remove(e, pair(R, other))
	destroy()
	flush()
	eq(has(), true, "nothing is written after unmount")
	eq(target(), other)
	quiet()
end)

test("B03/predicates-follow-values-and-sources", function()
	local world = setup()
	local Count = world:component()
	local e = world:entity()
	world:set(e, Count, 0)
	local wanted = Fluid.source(1)
	local destroy, first = mount(function()
		return hooks.use_query_first(world:query(Count):cached(), function(_, count)
			return count >= wanted()
		end)
	end)
	eq(first(), nil)
	world:set(e, Count, 1)
	flush()
	eq(first(), e)
	world:set(e, Count, 0)
	flush()
	eq(first(), nil)
	wanted(0)
	eq(first(), e)
	wanted(5)
	eq(first(), nil)
	destroy()
	quiet()
end)

test("B04/an-empty-query-clears-the-result", function()
	local world = setup()
	local A, B = world:component(), world:component()
	local e = world:entity()
	world:set(e, A, 1)
	local input = Fluid.source(world:query(A):cached())
	local destroy, first = mount(function()
		return hooks.use_query_first(input)
	end)
	eq(first(), e)
	input(world:query(B):cached())
	eq(first(), nil)
	destroy()
	quiet()
end)

test("B05/changes-made-while-publishing-are-seen", function()
	local world = setup()
	local A, T = world:component(), world:entity()
	local e, other = world:entity(), world:entity()
	world:set(e, A, 1)
	world:set(other, A, 2)
	world:add(other, T)
	local bound = Fluid.source(e)
	local destroy, value, has = mount(function()
		local value = hooks.use_entity_get(bound, A)
		local has = hooks.use_entity_has(bound, T)
		Fluid.effect(function()
			if value() == 2 then
				world:set(other, A, 3)
				world:remove(other, T)
			end
		end)
		return value, has
	end)
	bound(other)
	flush()
	eq(value(), 3)
	eq(has(), false)
	destroy()

	local B, C = world:component(), world:component()
	local x, y = world:entity(), world:entity()
	world:set(x, B, 1)
	local input = Fluid.source(world:query(C):cached())
	local added = false
	local destroy2, list = mount(function()
		local list = hooks.use_query(input)
		Fluid.effect(function()
			if #list() > 0 and not added then
				added = true
				world:set(y, B, 2)
			end
		end)
		return list
	end)
	input(world:query(B):cached())
	deepEq(sorted(list()), { x, y })
	destroy2()
	quiet()
end)

test("B05/first-result-changed-by-its-own-reader", function()
	local world = setup()
	local A = world:component()
	local e = world:entity()
	local destroy, first = mount(function()
		local first = hooks.use_query_first(world:query(A):cached())
		Fluid.effect(function()
			local winner = first()
			if winner then
				world:remove(winner, A)
			end
		end)
		return first
	end)
	world:set(e, A, 1)
	flush()
	eq(first(), nil)
	quiet()
	destroy()
end)

test("M01/a-throwing-predicate-leaks-nothing", function()
	local world = setup()
	local A = world:component()
	local e = world:entity()
	world:set(e, A, 1)
	local function observers()
		local total = 0
		for _, event in { jecs.ArchetypeCreate, jecs.ArchetypeDelete } do
			for _, list in world.observable[event] or {} do
				total += #list
			end
		end
		return total
	end
	local before = observers()
	local broken = true
	local destroy, first = mount(function()
		return hooks.use_query_first(world:query(A), function()
			if broken then
				error("boom")
			end
			return true
		end)
	end)
	eq(first(), nil)
	broken = false
	world:set(world:entity(), A, 2)
	flush()
	eq(first() ~= nil, true, "it selects again after an error")
	destroy()
	eq(observers(), before)
	H.takeErrors()
end)

test("C01/unmount-leaves-other-queries-alone", function()
	local world = setup()
	local A, B = world:component(), world:entity()
	local destroy = mount(function()
		return hooks.use_query(world:query(A))
	end)
	local cached = world:query(A):cached()
	destroy()
	local e = world:entity()
	world:set(e, A, 1)
	world:add(e, B)
	world:delete(e)
	world:cleanup()
	eq(#cached:archetypes(), 0)
	quiet()
end)

test("C03/queries-without-terms", function()
	local world = setup()
	local destroy, list, first = mount(function()
		return hooks.use_query(world:query()), hooks.use_query_first(world:query())
	end)
	world:entity()
	eq(#list(), 0)
	eq(first(), nil)
	destroy()
	quiet()
end)

test("C04/predicates-get-every-position", function()
	local world = setup()
	local A, T = world:component(), world:entity()
	local e = world:entity()
	world:set(e, A, 1)
	world:add(e, T)
	local arity
	local destroy = mount(function()
		return hooks.use_query_first(world:query(A, T), function(...)
			arity = select("#", ...)
			return true
		end)
	end)
	eq(arity, 3)
	destroy()
	quiet()
end)

test("C04/predicates-get-their-values-in-query-order", function()
	-- up to 3 terms have a loop of their own, more go through query_first
	for count = 0, 5 do
		local world = setup()
		local T = world:entity()
		local ids = {}
		for i = 1, count do
			ids[i] = world:component()
		end
		local entities = {}
		for n = 1, 4 do
			local e = world:entity()
			world:add(e, T)
			for i, id in ids do
				world:set(e, id, n * 10 + i)
			end
			entities[n] = e
		end
		local wanted = { [entities[2]] = true, [entities[3]] = true }
		local expected
		for e in world:query(table.unpack(ids)):with(T):iter() do
			if wanted[e] then
				expected = e
				break
			end
		end
		local seen = {}
		local destroy, first = mount(function()
			return hooks.use_query_first(world:query(table.unpack(ids)):with(T), function(e, ...)
				seen[e] = table.pack(...)
				return wanted[e] == true
			end)
		end)
		eq(first(), expected, `{count} terms`)
		eq(next(seen) ~= nil, true)
		for e, args in seen do
			local n = assert(table.find(entities, e))
			eq(args.n, count, `{count} terms`)
			for i = 1, count do
				eq(args[i], n * 10 + i)
			end
		end
		destroy()
		quiet()
	end
end)

test("C05/relation-deletion-with-mounted-hooks", function()
	for seed = 1, 20 do
		local world = setup()
		local x = seed * 7919
		local function rand(n: number)
			x = (x * 1103515245 + 12345) % 2147483648
			return (x // 65536) % n + 1
		end
		local R = world:component()
		local targets = {}
		for i = 1, 5 do
			targets[i] = world:entity()
		end
		local entities = {}
		for i = 1, 10 do
			entities[i] = world:entity()
		end
		local destroy, list = mount(function()
			for _, e in entities do
				hooks.use_entity_has(e, pair(R, Wildcard))
				hooks.use_target(e, R)
			end
			return hooks.use_query(world:query(pair(R, Wildcard)))
		end)
		for _, e in entities do
			for _, target in targets do
				if rand(2) == 1 then
					world:add(e, pair(R, target))
				end
			end
		end
		world:delete(R)
		flush()
		eq(#list(), 0)
		for _, archetype in world.archetypes do
			if #archetype.entities > 0 then
				for _, id in archetype.types do
					eq(jecs.IS_PAIR(id) and jecs.ECS_PAIR_FIRST(id) == jecs.ECS_ID(R), false, `seed {seed}`)
				end
			end
		end
		destroy()
		quiet()
	end
end)

test("B06/wildcard-values-follow-the-world", function()
	local world = setup()
	local R, S = world:component(), world:component()
	local a, b = world:entity(), world:entity()
	local e = world:entity()
	local destroy, by_relation, by_target = mount(function()
		return hooks.use_entity_get(e, pair(R, Wildcard)), hooks.use_entity_get(e, pair(Wildcard, a))
	end)
	world:set(e, pair(R, a), 11)
	world:set(e, pair(R, b), 22)
	eq(by_relation(), world:get(e, pair(R, Wildcard)))
	eq(by_target(), 11)
	world:remove(e, pair(R, a))
	flush()
	eq(by_relation(), 22)
	eq(by_target(), nil)
	world:set(e, pair(S, a), 33) -- a relation which did not use the target before
	eq(by_target(), 33)
	world:set(e, pair(S, a), 34)
	eq(by_target(), 34)
	world:remove(e, pair(S, a))
	world:remove(e, pair(R, b))
	flush()
	eq(by_target(), nil)
	eq(by_relation(), nil)

	-- Disposal must cancel a pending wildcard refresh, even if a new pair appears.
	world:set(e, pair(R, a), 42)
	world:remove(e, pair(R, a))
	destroy()
	world:set(e, pair(R, a), 43)
	flush()
	eq(by_target(), 42)
	eq(by_relation(), 42)
	quiet()
end)

test("B06/exact-pairs-ignore-other-targets", function()
	local world = setup()
	local R = world:component()
	local a, b = world:entity(), world:entity()
	local e = world:entity()
	local destroy, value = mount(function()
		return hooks.use_entity_get(e, pair(R, a))
	end)
	world:set(e, pair(R, a), 1)
	world:set(e, pair(R, b), 2)
	eq(value(), 1)
	world:remove(e, pair(R, b))
	eq(value(), 1)
	world:remove(e, pair(R, a))
	eq(value(), nil)
	world:set(e, pair(R, a), 3)
	destroy()
	world:remove(e, pair(R, a))
	flush()
	eq(value(), 3)
	quiet()
end)

test("B07/has-follows-pairs", function()
	local world = setup()
	local R = world:entity()
	local a, b = world:entity(), world:entity()
	local e = world:entity()
	local destroy, exact, any, by_target = mount(function()
		return hooks.use_entity_has(e, pair(R, a)),
			hooks.use_entity_has(e, pair(R, Wildcard)),
			hooks.use_entity_has(e, pair(Wildcard, a))
	end)
	world:add(e, pair(R, b))
	deepEq({ exact(), any(), by_target() }, { false, true, false })
	world:add(e, pair(R, a))
	deepEq({ exact(), any(), by_target() }, { true, true, true })
	world:remove(e, pair(R, a))
	flush()
	deepEq({ exact(), any(), by_target() }, { false, true, false })
	world:remove(e, pair(R, b))
	flush()
	eq(any(), false)
	destroy()
	quiet()
end)

test("target/exclusive-swap", function()
	local world = setup()
	local parents = { world:entity(), world:entity() }
	local e = world:entity()
	world:add(e, pair(jecs.ChildOf, parents[1]))
	local destroy, target = mount(function()
		return hooks.use_target(e, jecs.ChildOf)
	end)
	eq(target(), parents[1])
	world:add(e, pair(jecs.ChildOf, parents[2]))
	flush()
	eq(target(), parents[2])
	destroy()
	quiet()
end)

test("B08/hooks-do-not-reset-your-iteration", function()
	local world = setup()
	local A = world:component()
	for i = 1, 3 do
		world:set(world:entity(), A, i)
	end
	local query = world:query(A):cached()
	local seen, destroys = {}, {}
	for e in query do
		table.insert(seen, e)
		if #seen == 2 then
			table.insert(destroys, (mount(function()
				return hooks.use_query(query), hooks.use_query_first(query)
			end)))
		end
		if #seen > 3 then
			break
		end
	end
	eq(#seen, 3)
	for _, destroy in destroys do
		destroy()
	end
	quiet()
end)

test("B09/queries-used-before", function()
	local world = setup()
	local A, T = world:component(), world:entity()
	local query = world:query(A)
	for _ in query do
	end
	query:archetypes()
	local e = world:entity()
	world:set(e, A, 1)
	world:add(e, T)
	local destroy, list, first = mount(function()
		return hooks.use_query(query), hooks.use_query_first(query)
	end)
	deepEq(list(), { e })
	eq(first(), e)
	destroy()
	quiet()
end)

test("B10/first-follows-the-order-of-a-cached-query", function()
	local world = setup()
	local A = world:component()
	for i = 1, 3 do
		world:set(world:entity(), A, i)
	end
	local query = world:query(A):cached()
	local expected = query:iter()()
	local destroy, first = mount(function()
		return hooks.use_query_first(query)
	end)
	eq(first(), expected)
	destroy()
	quiet()
end)

test("exclusions/entering-by-a-removal", function()
	local world = setup()
	local A, Hidden = world:component(), world:entity()
	local e = world:entity()
	world:add(e, Hidden)
	world:set(e, A, 1)
	local destroy, list, first = mount(function()
		local query = world:query(A):without(Hidden):cached()
		return hooks.use_query(query), hooks.use_query_first(query)
	end)
	eq(first(), nil)
	world:remove(e, Hidden)
	flush()
	eq(first(), e)
	deepEq(list(), { e })
	destroy()
	quiet()
end)

test("B11/hooks-stay-on-their-world", function()
	local one = setup()
	local A, e = one:component(), one:entity()
	one:set(e, A, 1)
	local destroy, value = mount(function()
		return hooks.use_entity_get(e, A)
	end)
	local two = jecs.world()
	local B, other = two:component(), two:entity(e)
	eq(B, A)
	eq(other, e)
	hooks.world(two)
	eq(hooks.__world, two)
	two:set(other, B, 100)
	one:set(e, A, 2)
	eq(value(), 2)
	destroy()
	quiet()
end)

test("P01/many-hooks-share-listeners", function()
	local world = setup()
	local A = world:component()
	local entities, values, destroys = {}, {}, {}
	for i = 1, 50 do
		entities[i] = world:entity()
		local destroy, value, again = mount(function()
			return hooks.use_entity_get(entities[i], A), hooks.use_entity_get(entities[i], A)
		end)
		destroys[i], values[i] = destroy, { value, again }
	end
	for i, e in entities do
		world:set(e, A, i)
	end
	for i = 1, 50, 2 do
		destroys[i]()
	end
	for i, e in entities do
		world:set(e, A, -i)
	end
	for i = 1, 50 do
		local expected = if i % 2 == 1 then i else -i
		eq(values[i][1](), expected)
		eq(values[i][2](), expected)
	end
	for i = 2, 50, 2 do
		destroys[i]()
	end
	-- the last one disconnects, a new one connects again
	local destroy, value = mount(function()
		return hooks.use_entity_get(entities[1], A)
	end)
	world:set(entities[1], A, 5)
	eq(value(), 5)
	destroy()
	quiet()
end)

test("P01/unmounting-during-a-change", function()
	local world = setup()
	local A = world:component()
	local e = world:entity()
	local destroy, outer_value, second = mount(function()
		local value = hooks.use_entity_get(e, A)
		local inner_destroy, inner_value = mount(function()
			return hooks.use_entity_get(e, A)
		end)
		Fluid.effect(function()
			if value() == 1 then
				inner_destroy()
			end
		end)
		return value, inner_value
	end)
	world:set(e, A, 1)
	eq(outer_value(), 1)
	eq(second(), nil)
	destroy()
	quiet()
end)

test("P03/removals-of-one-moment-publish-once", function()
	local world = setup()
	local A = world:component()
	local made = {}
	for i = 1, 20 do
		made[i] = world:entity()
		world:set(made[i], A, i)
	end
	local runs = 0
	local destroy, list = mount(function()
		local list = hooks.use_query(world:query(A):cached())
		Fluid.effect(function()
			list()
			runs += 1
		end)
		return list
	end)
	runs = 0
	for i = 1, 10 do
		world:remove(made[i], A)
	end
	flush()
	eq(runs, 1)
	eq(#list(), 10)
	destroy()
	quiet()
end)

test("P04/no-entity-then-one", function()
	local world = setup()
	local A, T, R = world:component(), world:entity(), world:component()
	local e = world:entity()
	world:set(e, A, 1)
	local bound = Fluid.source(nil)
	local destroy, value, has, target = mount(function()
		return hooks.use_entity_get(bound, A), hooks.use_entity_has(bound, T), hooks.use_target(bound, R)
	end)
	deepEq({ value(), has(), target() }, { nil, false, nil })
	world:set(e, A, 2)
	eq(value(), nil)
	bound(e)
	eq(value(), 2)
	bound(nil)
	deepEq({ value(), has(), target() }, { nil, false, nil })
	destroy()
	quiet()
end)

test("fuzz/hooks-agree-with-the-world", function()
	local failures = fuzz(hooks, jecs, Fluid, flush, 150)
	local errors = H.takeErrors()
	eq(#errors, 0, tostring(errors[1]))
	eq(#failures, 0, #failures .. " seeds: " .. table.concat(failures, " || ", 1, math.min(#failures, 6)))
end)

H.finish("test/tests.json")
