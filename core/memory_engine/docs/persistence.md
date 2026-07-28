# OuterBrain Memory Engine Persistence

## Scope

OuterBrain Memory Engine owns OuterBrain semantic, memory, authority, runtime, or restart persistence evidence owner. This document is package-local and is the persistence contract for `core/memory_engine` in `outer_brain`.

## Available Tiers

- `:durable_redacted`: the only production tier, backed by
  `OuterBrain.Persistence.Store` and its migrated PostgreSQL schema.

## Default Tier

There is no implicit default. The production host must compose the durable
OuterBrain repository and pass its preflight before memory operations run.

## Capture Levels

Supported capture levels are `:off`, `:metadata`, `:refs_only`, `:redacted_debug`, and `:full_debug` when the package explicitly supports full debug. Raw credentials, auth headers, token files, credential bodies, raw prompt bodies, raw provider payload bodies, native auth file content, private keys, session cookies, refresh tokens, access tokens, database URLs with credentials, and object-store signed URLs are always forbidden.

## Supported Adapters

`OuterBrain.Persistence.Store` is the sole production adapter. It persists
working/episodic records, immutable retrieval snapshots, tombstones, and a
derived index that can be rebuilt from canonical rows.

## Unsupported Adapters

Unsupported adapter selections fail before mutation. Silent fallback from durable selection to memory is invalid. Product code must not import lower store modules directly to compensate for a missing adapter.

## Configuration Precedence

Configuration is explicit caller data first, package option second, release profile third, and built-in default last. Governed flows do not read process environment, local credential files, provider defaults, singleton clients, or application configuration as authority unless this package names a standalone boot boundary.

## Example Config

```elixir
[profile: :durable_redacted, repo: OuterBrain.Persistence.Repo]
```

## Test Commands

```bash
cd core/memory_engine && mix test; root mix ci
```

## Lost-On-Restart Claims

No production memory truth is process-local. Caller-owned ETS recall caches
remain nonauthoritative and may be discarded on restart.

## Valid Durability Claims

Valid durability claims require explicit profile selection, adapter capability, migration or substrate preflight, redacted evidence, focused tests, repo QC, and a pushed commit. Durable refs may be carried as redacted evidence when outer_brain_persistence owns the backing rows.

## Invalid Durability Claims

Invalid claims include ambient provider credentials, default database reachability, default Temporal reachability, object-store availability without opt-in, network reachability, raw debug capture, raw prompt capture, raw provider payload capture, and product direct lower-store imports.

## Debug Sidecar Behavior

Debug sidecars are disabled by default. When enabled, they are read-only or append-only redacted evidence surfaces. Debug failure must be non-mutating and must not alter authority, lease, run, workflow, store, projection, or product state.

## Redaction Guarantees

Evidence stores opaque refs, stable redacted ids, hashes, bounded metadata, claim-check refs, capture tags, receipt refs, store refs without credentials, and partition refs without secrets. Raw secret and raw payload fields are rejected before persistence or export.

## Migration And Preflight Behavior

`outer_brain_persistence` owns the migrations and fails durable preflight when
the memory tables, active-lookup index, immutability triggers, or migration
versions are missing.
