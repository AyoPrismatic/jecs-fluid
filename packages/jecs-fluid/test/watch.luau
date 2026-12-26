--!strict
--!optimize 2

-- Subscriptions of src/watch: order, and subscribing or stopping while a change is dispatched.
-- From packages/jecs-fluid: `lune run test/watch`. SRC=<dir> tests another copy of the source.

local process = require("@lune/process")
local H = require("./harness")
local test, eq, deepEq = H.test, H.eq, H.deepEq

H.globals.script = nil
H.globals._G = { __DEV__ = process.env.DEV ~= nil }

local packages = H.tree("Packages", "Packages", H.services.ReplicatedStorage)
local root = H.tree(process.env.SRC or "src", "jecs-fluid", packages)
local watch = H.require(root.watch)
local jecs = H.require(packages.jecs)

-- One entity with a component. `sub(name, fn)` watches it, a change logs the name and then runs fn.
local function setup()
	local world = jecs.world()
	local A, e = world:component(), world:entity()
	world:set(e, A, 0)
	local t = { world = world, A = A, e = e, log = {} :: { string }, stops = {} :: { [string]: () -> () } }
	function t.sub(name: string, fn: (() -> ())?)
		t.stops[name] = watch(world, e, A, function()
			table.insert(t.log, name)
			if fn then
				fn()
			end
		end, function()
			table.insert(t.log, "-" .. name)
		end)
	end
	-- changes the value and returns who was called, in order
	function t.fire()
		t.log = {}
		world:set(e, A, world:get(e, A) + 1)
		return t.log
	end
	return t
end

test("order/subscription-order-survives-stops", function()
	local t = setup()
	local names = { "a", "b", "c", "d", "e", "f", "g" }
	for _, name in names do
		t.sub(name)
	end
	deepEq(t.fire(), names)
	t.stops.a()
	t.stops.d()
	t.stops.g()
	deepEq(t.fire(), { "b", "c", "e", "f" })
	t.stops.c()
	t.stops.f()
	t.stops.f() -- a second call does nothing
	t.sub("h")
	t.sub("a")
	deepEq(t.fire(), { "b", "e", "h", "a" })
	t.log = {}
	t.world:remove(t.e, t.A)
	deepEq(t.log, { "-b", "-e", "-h", "-a" })
end)

test("reentry/a-new-hook-waits-for-the-next-change", function()
	local t = setup()
	local added = false
	t.sub("a", function()
		if not added then
			added = true
			t.sub("c")
		end
	end)
	t.sub("b")
	deepEq(t.fire(), { "a", "b" })
	deepEq(t.fire(), { "a", "b", "c" })
end)

test("reentry/stops-during-a-dispatch", function()
	local t = setup()
	local once = false
	t.sub("a")
	t.sub("b", function()
		if not once then
			once = true
			-- an earlier one, itself and most of the later ones
			for _, name in { "a", "b", "c", "d", "f" } do
				t.stops[name]()
			end
			t.sub("g")
		end
	end)
	for _, name in { "c", "d", "e", "f" } do
		t.sub(name)
	end
	deepEq(t.fire(), { "a", "b", "e" })
	deepEq(t.fire(), { "e", "g" })
end)

test("reentry/stop-all-and-subscribe-again", function()
	local t = setup()
	local once = false
	t.sub("a", function()
		if not once then
			once = true
			t.stops.a()
			t.stops.b()
			t.sub("c") -- the listeners of the component are new too
		end
	end)
	t.sub("b")
	deepEq(t.fire(), { "a" })
	deepEq(t.fire(), { "c" })
end)

test("nested/inner-dispatch-reads-the-newest-hooks", function()
	local t = setup()
	local depth = 0
	t.sub("a", function()
		depth += 1
		if depth == 1 then
			t.stops.b()
			t.sub("d")
			t.world:set(t.e, t.A, 100)
			t.sub("e")
		end
	end)
	t.sub("b")
	t.sub("c")
	-- outer a, the whole inner dispatch, then the rest of the outer one
	deepEq(t.fire(), { "a", "a", "c", "d", "c" })
	deepEq(t.fire(), { "a", "c", "d", "e" })
end)

test("nested/caught-error-keeps-outer-bound-and-inner-edits", function()
	local t = setup()
	local first = true
	t.sub("a", function()
		if first then
			first = false
			t.sub("d")
			H.throws(function()
				t.world:set(t.e, t.A, 100)
			end, "inner failure")
		end
	end)
	t.sub("b", function()
		if t.stops.c then
			t.stops.c()
			t.stops.c = nil
			t.sub("e")
			error("inner failure")
		end
	end)
	t.sub("c")
	deepEq(t.fire(), { "a", "a", "b", "b" })
	deepEq(t.fire(), { "a", "b", "d", "e" })
end)

test("errors/a-throwing-hook-ends-only-its-dispatch", function()
	local t = setup()
	local broken = true
	t.sub("a")
	t.sub("b", function()
		if broken then
			error("boom")
		end
	end)
	t.sub("c")
	H.throws(t.fire, "boom")
	deepEq(t.log, { "a", "b" })
	broken = false
	t.stops.a()
	t.sub("d")
	deepEq(t.fire(), { "b", "c", "d" })
end)

test("release/stopped-hooks-keep-no-callbacks-alive", function()
	local t = setup()
	t.sub("a")
	t.sub("b")
	t.sub("c") -- one stopped out of four stays in the list
	local weak = setmetatable({}, { __mode = "v" })
	local stop
	do
		local captured = {}
		weak[1] = captured
		stop = watch(t.world, t.e, t.A, function()
			return captured
		end, function() end)
	end
	stop()
	stop = nil -- the stop function holds its hook
	H.collect()
	eq(weak[1], nil)
	deepEq(t.fire(), { "a", "b", "c" })
end)

H.finish()
