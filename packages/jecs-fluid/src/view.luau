--!nonstrict
--- A copy of a query with its own iteration: the matches in the order of the query, without moving the cursor of
--- the original. A query that is not cached keeps the archetypes of its first use, the copy looks again.
return function(query)
	local copy = query.world:query(table.unpack(query.ids))
	copy.filter_with = query.filter_with
	copy.filter_without = query.filter_without
	if query.fini then
		-- cached: its list is current, and has the order in which the query iterates
		copy.compatible_archetypes = query:archetypes()
	end
	return copy
end
