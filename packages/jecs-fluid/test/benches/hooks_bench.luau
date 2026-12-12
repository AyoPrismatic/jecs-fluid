--!nocheck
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

local function rows(impl, count)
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

local function mount_values(impl, state)
	state.destroy = impl.Fluid.root(function()
		for _, e in state.entities do
			impl.hooks.use_entity_get(e, state.A)
		end
	end)
end

local cases = {}
for _, count in { 100, 1000 } do
	table.insert(cases, {
		`mount and unmount {count} value hooks`,
		function(impl)
			return rows(impl, count)
		end,
		function(impl, state)
			mount_values(impl, state)
			state.destroy()
		end,
	})
	table.insert(cases, {
		`2000 writes with {count} value hooks`,
		function(impl)
			local state = rows(impl, count)
			mount_values(impl, state)
			return state
		end,
		function(_, state)
			local e = state.entities[1]
			for i = 1, 2000 do
				state.world:set(e, state.A, i)
			end
			state.destroy()
		end,
	})
end

-- Multiple UI bindings can read the same component of one entity.
for _, count in { 100, 1000, 3000 } do
	table.insert(cases, {
		`mount and unmount {count} shared hooks`,
		function(impl)
			local state = rows(impl, 1)
			state.entities = table.create(count, state.entities[1])
			return state
		end,
		function(impl, state)
			mount_values(impl, state)
			state.destroy()
		end,
	})
end

table.insert(cases, {
	"mount a query of 3000 rows",
	function(impl)
		return rows(impl, 3000)
	end,
	function(impl, state)
		local destroy = impl.Fluid.root(function()
			impl.hooks.use_query(state.world:query(state.A):cached())
		end)
		destroy()
	end,
})
table.insert(cases, {
	"500 rows leave a watched query of 1000",
	function(impl)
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
	function(_, state)
		for i = 1, 500 do
			state.world:remove(state.entities[i], state.A)
		end
		H.flush()
		state.destroy()
	end,
})
table.insert(cases, {
	"64 joins, first match, 1000 rows rejected",
	function(impl)
		local state = rows(impl, 1000)
		state.destroy = impl.Fluid.root(function()
			impl.hooks.use_query_first(state.world:query(state.A), function(_, value)
				return value < 0
			end)
		end)
		return state
	end,
	function(_, state)
		for i = 1, 64 do
			state.world:set(state.world:entity(), state.A, i)
		end
		H.flush()
		state.destroy()
	end,
})

H.bench(base, now, cases, 11)
