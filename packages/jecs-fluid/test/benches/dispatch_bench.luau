--!strict
--!optimize 2

-- Run with BASE=<original src directory> lune run test/benches/dispatch_bench.
local H = require("../harness")
local process = require("@lune/process")
H.globals.script = nil
H.globals._G = { __DEV__ = false }
local function load(dir)
	local packages = H.tree("Packages", "Packages", H.services.ReplicatedStorage)
	local root = H.tree(dir, "jecs-fluid", packages)
	return { watch = H.require(root.watch), jecs = H.require(packages.jecs) }
end
type Impl = typeof(load("src"))
local cases: { H.BenchCase<Impl, () -> ()> } = {}
local previousStops: { () -> () } = {}
for _, count in { 1, 10, 1000, 2000 } do
	table.insert(cases, {
		name = if count == 2000 then "dispatch 1000 of 2000 after stops" else `dispatch {count} active`,
		setup = function(impl)
			-- Dispose the previous sample outside the timed region.
			for _, stop in previousStops do
				stop()
			end
			local world = impl.jecs.world()
			local e, a = world:entity(), world:component()
			world:set(e, a, 0)
			local stops: { () -> () } = {}
			previousStops = stops
			local hits = 0
			local function hit()
				hits += 1
			end
			for i = 1, count do
				stops[i] = impl.watch(world, e, a, hit, hit)
			end
			if count == 2000 then
				for i = 1, count, 2 do
					stops[i]()
				end
			end
			local writes = if count == 1 then 5000 elseif count == 10 then 4000 else 100
			return function()
				for i = 1, writes do
					world:set(e, a, i)
				end
				assert(hits == writes * math.min(count, 1000))
			end
		end,
		run = function(_, run)
			run()
		end,
	})
end
H.bench(load(process.env.BASE or "src"), load(process.env.SRC or "src"), cases, 21)
