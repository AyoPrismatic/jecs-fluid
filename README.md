> **AI-improved fork.** This is `ayoprismatic/jecs-fluid`, a fork of [jecs-fluid](https://github.com/JonhDope/jecs-fluid) by JonhDope,
> which is a Fluid port of [jecs-vide](https://github.com/PepeElToro41/jecs-utils) by PepeElToro41. Published with JonhDope's permission.
> Its changes were made with AI assistance (Claude) and checked against an offline spec with the real jecs and Fluid
> (`packages/jecs-fluid/test/spec.luau`). It is not affiliated with or endorsed by the upstream authors.
>
> ```toml
> JecsFluid = "ayoprismatic/jecs-fluid@^1.0.1"
> ```
>
> Every change is listed in [CHANGELOG.md](packages/jecs-fluid/CHANGELOG.md), licensing is in [LICENSE](packages/jecs-fluid/LICENSE).

# Jecs Fluid

Hooks that turn [jecs](https://github.com/Ukendio/jecs) data into [Fluid](https://github.com/ffrostfall/fluid) sources.

```luau
JecsFluid.world(world)

Fluid.root(function()
	local coins = JecsFluid.use_entity_get(player, Coins)
end)
```

| Hook (also camelCase) | Source of |
|---|---|
| `use_entity_get(entity, id)` | the value of a component or pair, or nil |
| `use_entity_has(entity, id)` | whether the entity has a tag, component or pair |
| `use_target(entity, relation)` | the first target of a relation, or nil |
| `use_query(query)` | an array of all matching entities |
| `use_query_first(query, predicator?)` | the first matching entity, or nil |

Entities and queries can be values or sources. Ids can be pairs, also with `jecs.Wildcard`.

## Good to know

- The hooks need the same Fluid module as the code that calls them. With a second copy of Fluid they fail with "no
  parent scope" or never update.
- Additions and changes arrive at once, removals a moment later (`task.defer`).
- `use_query` keeps one array and changes it. Don't change or keep it.
- `use_query_first` selects again when entities enter or leave the query, and with a predicator also when their values
  or the Fluid sources it reads change. A move between two archetypes that both match does not, so another entity can be
  first in the query than the selected one. Predicators should not have side effects.
- `world` is one world for the entity hooks. Mounted hooks stay on the world they were mounted with.
