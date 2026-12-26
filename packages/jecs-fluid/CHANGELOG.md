# Changelog

## ayoprismatic/jecs-fluid 1.0.2

- Enabled strict checking and optimization level 2 in the hooks, tests and benchmarks.
- Marked watcher dispatch and first-match predicate scans for native compilation.
- Skipped redundant cleanup registration for exact component and pair reads. Wildcard reads still cancel deferred refreshes on disposal.

## ayoprismatic/jecs-fluid 1.0.1

- Reduced subscription, cleanup and dispatch costs for hooks watching the same entity and component.
- Sped up predicate scans in `use_query_first` for queries with up to three terms.

## ayoprismatic/jecs-fluid 1.0.0

Fork of `jonhdope/jecs-fluid@0.1.6` (9409fce) on `ayoprismatic/jecs`, `fluid` and `jecs-utils`. Same public API. Every
fix has a test in `test/spec.luau` (`lune run test/spec`). Not tested in Studio.

### Fixed

- `use_query`: an entity that left and came back before the removal ran disappeared from the list.
- Removals of an earlier query or entity changed the current result, or wrote after unmount.
- `use_query_first`: value changes and sources read by the predicator are followed. Switching to an empty query clears
  the result. A throwing predicator no longer leaves a monitor behind. An entity that enters because an excluded
  component is removed is found.
- Changes made by readers while a hook binds are seen.
- Wildcard ids work in `use_entity_get`, pairs and wildcards in `use_entity_has`.
- Queries that are cached keep their iteration, queries that are not cached are not stale.
- Hooks stay on their world when `world` is called again, `__world` is set.
- With the `jecs-utils` fork: unmounting no longer damages other cached queries, queries without terms mount,
  predicators get every value, and deleting a relation leaves nothing behind.

### Faster (medians of offline Lune runs against 0.1.6 on the same forks)

- Entity hooks share one jecs listener per component: 2000 writes with 1000 mounted -96%, with 100 -81%, mounting and
  unmounting 1000 -70%.
- Removals of one moment are published once: 500 rows leaving a watched query of 1000 -87%.
- No listeners for a nil entity.
- Slower: mounting a query of 3000 rows +20% (0.2 ms), 64 joins of a query with a predicator +7%.

### Changed behaviour

- `use_query` publishes removals of the same moment together, not one by one.
- `use_query_first` with a predicator selects again a moment after values change.
- Listeners of other code on the same component can now run in another order relative to the hooks.
