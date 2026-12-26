--!strict
--!optimize 2

local jecs = require(script.Parent.jecs)

-- Jecs stores these fields on the query at runtime but omits them from its public Query type.
type Query = jecs.Query<...any>
type InternalQuery = Query & { world: jecs.World, fini: (() -> ())?, compatible_archetypes: { jecs.Archetype }? }

--- A copy of a query with its own iteration: the matches in the order of the query, without moving the cursor of
--- the original. A query that is not cached keeps the archetypes of its first use, the copy looks again.
return function(original: Query): Query
	local query = original :: InternalQuery
	local copy = query.world:query(table.unpack(query.ids)) :: InternalQuery
	copy.filter_with = query.filter_with
	copy.filter_without = query.filter_without
	if query.fini then
		-- cached: its list is current, and has the order in which the query iterates
		copy.compatible_archetypes = query:archetypes()
	end
	return copy
end
