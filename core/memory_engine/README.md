# OuterBrain Memory Engine

Durable facade for the demanded working and episodic memory classes.
`OuterBrain.Persistence.Store` owns PostgreSQL truth, immutable retrieval
snapshots, deletion facts, and rebuildable index state. There is no in-memory
production adapter or fallback.

## Persistence Documentation

See `docs/persistence.md` for tiers, defaults, adapters, unsupported selections, config examples, restart claims, durability claims, debug sidecar behavior, redaction guarantees, migration or preflight behavior, and no-bypass scope when applicable.
