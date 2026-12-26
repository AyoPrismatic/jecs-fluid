--!strict
--!optimize 2

-- A/B bench, medians: BASE=<directory with another copy of src> vs src. From packages/jecs-fluid:
-- `BASE=<dir> lune run test/benches/hooks_bench [case filter]`.

local process = require("@lune/process")
local H = require("../harness")

H.reflect()
H.env.server, H.env.client = false, true
H.globals.script = nil
H.globals._G = { __DEV__ = false }

local function load(dir)
	local packages = H.tree("Packages", "Packages", H.services.ReplicatedStorage)
	return {
		hooks = H.require(H.tree(dir, "jecs-fluid", packages)),
		jecs = H.require(packages.jecs),
		Fluid = H.require(packages.fluid),
	}
end
local base, now = load(process.env.BASE or "src"), load("src")

type Impl = typeof(now)
type State = { world: any, A: number, T: number, entities: { number }, destroy: (() -> ())? }

local function rows(impl: Impl, count: number): State
	local world = impl.jecs.world()
	impl.hooks.world(world)
	local A, T = world:component(), world:entity()
	local entities = {}
	for i = 1, count do
		entities[i] = world:entity()
		world:set(entities[i], A, i)
	end
	return { world = world, A = A, T = T, entities = entities }
end

local function mount_values(impl: Impl, state: State)
	state.destroy = impl.Fluid.root(function()
		for _, e in state.entities do
			impl.hooks.use_entity_get(e, state.A)
		end
	end)
end

local cases: { H.BenchCase<Impl, State> } = {}
for _, count in { 100, 1000 } do
	table.insert(cases, {
		name = `mount and unmount {count} value hooks`,
		setup = function(impl: Impl)
			return rows(impl, count)
		end,
		run = function(impl: Impl, state: State)
			mount_values(impl, state)
			assert(state.destroy)()
		end,
	})
	table.insert(cases, {
		name = `2000 writes with {count} value hooks`,
		setup = function(impl: Impl)
			local state = rows(impl, count)
			mount_values(impl, state)
			return state
		end,
		run = function(_, state: State)
			local e = state.entities[1]
			for i = 1, 2000 do
				state.world:set(e, state.A, i)
			end
			assert(state.destroy)()
		end,
	})
end

-- Multiple UI bindings can read the same component of one entity.
for _, count in { 100, 1000, 3000 } do
	table.insert(cases, {
		name = `mount and unmount {count} shared hooks`,
		setup = function(impl: Impl)
			local state = rows(impl, 1)
			state.entities = table.create(count, state.entities[1])
			return state
		end,
		run = function(impl: Impl, state: State)
			mount_values(impl, state)
			assert(state.destroy)()
		end,
	})
end

table.insert(cases, {
	name = "mount a query of 3000 rows",
	setup = function(impl: Impl)
		return rows(impl, 3000)
	end,
	run = function(impl: Impl, state: State)
		local destroy = impl.Fluid.root(function()
			impl.hooks.use_query(state.world:query(state.A):cached())
		end)
		destroy()
	end,
})
table.insert(cases, {
	name = "500 rows leave a watched query of 1000",
	setup = function(impl: Impl)
		local state = rows(impl, 1000)
		state.destroy = impl.Fluid.root(function()
			local list = impl.hooks.use_query(state.world:query(state.A):cached())
			impl.Fluid.effect(function()
				local n = 0
				for _ in list() do
					n += 1
				end
			end)
		end)
		return state
	end,
	run = function(_, state: State)
		for i = 1, 500 do
			state.world:remove(state.entities[i], state.A)
		end
		H.flush()
		assert(state.destroy)()
	end,
})
table.insert(cases, {
	name = "64 joins, first match, 1000 rows rejected",
	setup = function(impl: Impl)
		local state = rows(impl, 1000)
		state.destroy = impl.Fluid.root(function()
			impl.hooks.use_query_first(state.world:query(state.A), function(_, value)
				return value < 0
			end)
		end)
		return state
	end,
	run = function(_, state: State)
		for i = 1, 64 do
			state.world:set(state.world:entity(), state.A, i)
		end
		H.flush()
		assert(state.destroy)()
	end,
})

H.bench(base, now, cases, 11)
