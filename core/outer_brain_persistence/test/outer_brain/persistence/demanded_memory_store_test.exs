defmodule OuterBrain.Persistence.DemandedMemoryStoreTest do
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias OuterBrain.{MemoryRecord, MemoryTombstone}
  alias OuterBrain.Persistence.{PostgresContainer, Store}

  @tenant_a "tenant://memory/a"
  @tenant_b "tenant://memory/b"
  @subject_a "subject://synapse/a"
  @subject_b "subject://synapse/b"
  @restart_tenant "tenant://memory/restart"
  @restart_subject "subject://synapse/restart"

  defmodule DemandedMemoryRepo do
    use Ecto.Repo,
      otp_app: :outer_brain_persistence,
      adapter: Ecto.Adapters.Postgres
  end

  setup_all do
    container = PostgresContainer.start!("outer_brain_demanded_memory")
    repo_config = PostgresContainer.repo_config(container.port)
    {:ok, pid} = DemandedMemoryRepo.start_link(repo_config)
    Process.unlink(pid)

    PostgresContainer.run_migrations!(DemandedMemoryRepo)
    Sandbox.mode(DemandedMemoryRepo, :manual)

    on_exit(fn ->
      stop_repo_safely()
      PostgresContainer.stop!(container)
    end)

    {:ok, repo: DemandedMemoryRepo, repo_config: repo_config}
  end

  setup tags do
    if tags[:repo_restart] do
      Sandbox.mode(tags.repo, :auto)

      on_exit(fn ->
        if Process.whereis(tags.repo) == nil do
          {:ok, pid} = tags.repo.start_link(tags.repo_config)
          Process.unlink(pid)
        end

        Sandbox.mode(tags.repo, :manual)
      end)
    else
      :ok = Sandbox.checkout(tags.repo)
    end

    :ok
  end

  test "writes are durable, provenance-rich, idempotent, and scope isolated", %{repo: repo} do
    same_time = ~U[2026-07-28 12:00:00Z]
    episodic = memory!("scope-episodic", @tenant_a, @subject_a, :episodic, same_time)
    working = memory!("scope-working", @tenant_a, @subject_a, :working, same_time)
    other_subject = memory!("scope-other-subject", @tenant_a, @subject_b, :working, same_time)
    other_tenant = memory!("scope-other-tenant", @tenant_b, @subject_a, :working, same_time)

    assert {:ok, persisted_ep} = record(repo, episodic)
    assert {:ok, persisted_working} = record(repo, working)
    assert {:ok, _persisted_other_subject} = record(repo, other_subject)
    assert {:ok, _persisted_other_tenant} = record(repo, other_tenant)

    assert persisted_ep.index_revision > 0
    assert persisted_working.provenance.source_ref == "source://synapse/scope-working"
    assert {:ok, ^persisted_ep} = record(repo, episodic)

    conflicting = %{episodic | content_digest: digest("changed")}

    assert {:error, {:memory_record_conflict, memory_ref}} = record(repo, conflicting)
    assert memory_ref == episodic.memory_ref

    assert {:error, {:memory_record_tenant_mismatch, @tenant_b, @tenant_a}} =
             Store.record_memory(working,
               tenant_id: @tenant_b,
               repo: repo,
               indexed_at: same_time
             )

    assert {:ok, retrieval} =
             retrieve(repo, @tenant_a, @subject_a, "scope-a",
               snapshot_ref: "memory-snapshot://scope/a"
             )

    assert Enum.map(retrieval.memories, & &1.memory_ref) ==
             Enum.sort([episodic.memory_ref, working.memory_ref])

    assert {:ok, other_subject_retrieval} =
             retrieve(repo, @tenant_a, @subject_b, "scope-subject-b",
               snapshot_ref: "memory-snapshot://scope/subject-b"
             )

    assert Enum.map(other_subject_retrieval.memories, & &1.memory_ref) == [
             other_subject.memory_ref
           ]

    assert {:ok, other_tenant_retrieval} =
             retrieve(repo, @tenant_b, @subject_a, "scope-tenant-b",
               snapshot_ref: "memory-snapshot://scope/tenant-b"
             )

    assert Enum.map(other_tenant_retrieval.memories, & &1.memory_ref) == [
             other_tenant.memory_ref
           ]

    assert :error =
             Store.fetch_memory(@tenant_b, @subject_a, working.memory_ref, repo: repo)

    assert :error =
             Store.fetch_memory(@tenant_a, @subject_b, working.memory_ref, repo: repo)
  end

  test "retrieval snapshots stay pinned across later writes and reject drift", %{repo: repo} do
    first = memory!("snapshot-first", @tenant_a, @subject_a, :working, ~U[2026-07-28 12:01:00Z])
    later = memory!("snapshot-later", @tenant_a, @subject_a, :episodic, ~U[2026-07-28 12:02:00Z])

    assert {:ok, persisted_first} = record(repo, first)

    opts = [
      snapshot_ref: "memory-snapshot://pinned/a",
      created_at: ~U[2026-07-28 12:03:00Z]
    ]

    assert {:ok, original} =
             retrieve(repo, @tenant_a, @subject_a, "pinned-query", opts)

    assert original.snapshot.memory_refs == [persisted_first.memory_ref]
    assert {:ok, _persisted_later} = record(repo, later)

    assert {:ok, replayed} =
             retrieve(repo, @tenant_a, @subject_a, "pinned-query", opts)

    assert replayed.snapshot == original.snapshot
    assert Enum.map(replayed.memories, & &1.memory_ref) == original.snapshot.memory_refs

    assert {:ok, refreshed} =
             retrieve(repo, @tenant_a, @subject_a, "pinned-query",
               snapshot_ref: "memory-snapshot://pinned/b",
               created_at: ~U[2026-07-28 12:04:00Z]
             )

    assert Enum.map(refreshed.memories, & &1.memory_ref) == [
             later.memory_ref,
             first.memory_ref
           ]

    assert {:error, {:retrieval_snapshot_conflict, "memory-snapshot://pinned/a"}} =
             retrieve(repo, @tenant_a, @subject_a, "different-query", opts)
  end

  test "tombstones hide new recall, preserve prior snapshots, and rebuild the derived index", %{
    repo: repo
  } do
    deleted =
      memory!("delete-working", @tenant_a, @subject_a, :working, ~U[2026-07-28 12:05:00Z])

    retained =
      memory!("delete-episodic", @tenant_a, @subject_a, :episodic, ~U[2026-07-28 12:04:00Z])

    assert {:ok, _} = record(repo, deleted)
    assert {:ok, _} = record(repo, retained)

    assert {:ok, before_delete} =
             retrieve(repo, @tenant_a, @subject_a, "before-delete",
               snapshot_ref: "memory-snapshot://delete/before"
             )

    assert deleted.memory_ref in before_delete.snapshot.memory_refs

    tombstone =
      tombstone!(
        "delete-working",
        @tenant_a,
        @subject_a,
        deleted.memory_ref,
        ~U[2026-07-28 12:06:00Z]
      )

    assert {:ok, deletion} =
             Store.tombstone_memory(tombstone, tenant_id: @tenant_a, repo: repo)

    assert deletion.tombstone == tombstone

    assert {:ok, replayed_deletion} =
             Store.tombstone_memory(tombstone, tenant_id: @tenant_a, repo: repo)

    assert replayed_deletion.tombstone == tombstone

    assert {:ok, after_delete} =
             retrieve(repo, @tenant_a, @subject_a, "after-delete",
               snapshot_ref: "memory-snapshot://delete/after"
             )

    assert Enum.map(after_delete.memories, & &1.memory_ref) == [retained.memory_ref]

    assert {:ok, deleted_record} =
             Store.fetch_memory(@tenant_a, @subject_a, deleted.memory_ref, repo: repo)

    assert deleted_record.deleted_at == tombstone.deleted_at

    assert {:ok, historical} =
             Store.fetch_retrieval_snapshot(
               @tenant_a,
               @subject_a,
               before_delete.snapshot.snapshot_ref,
               repo: repo
             )

    assert historical.snapshot.memory_refs == before_delete.snapshot.memory_refs
    assert Enum.find(historical.memories, &(&1.memory_ref == deleted.memory_ref)).deleted_at

    repo.query!(
      "DELETE FROM outer_brain_memory_index_entries WHERE tenant_ref = $1 AND subject_ref = $2",
      [@tenant_a, @subject_a]
    )

    assert {:ok, empty_from_missing_index} =
             retrieve(repo, @tenant_a, @subject_a, "missing-index",
               snapshot_ref: "memory-snapshot://delete/missing-index"
             )

    assert empty_from_missing_index.memories == []

    assert {:ok, rebuild} =
             Store.rebuild_memory_index(@subject_a,
               tenant_id: @tenant_a,
               repo: repo,
               indexed_at: ~U[2026-07-28 12:07:00Z]
             )

    assert rebuild.indexed_count == 1

    assert {:ok, after_rebuild} =
             retrieve(repo, @tenant_a, @subject_a, "after-rebuild",
               snapshot_ref: "memory-snapshot://delete/rebuilt"
             )

    assert Enum.map(after_rebuild.memories, & &1.memory_ref) == [retained.memory_ref]
  end

  @tag :repo_restart
  test "records and immutable snapshots survive a killed repository process", %{
    repo: repo,
    repo_config: repo_config
  } do
    record =
      memory!(
        "restart",
        @restart_tenant,
        @restart_subject,
        :working,
        ~U[2026-07-28 12:08:00Z]
      )

    assert {:ok, _persisted} = record(repo, record)

    assert {:ok, before_restart} =
             retrieve(repo, @restart_tenant, @restart_subject, "restart-query",
               snapshot_ref: "memory-snapshot://restart/a",
               created_at: ~U[2026-07-28 12:09:00Z]
             )

    stop_repo_safely()
    {:ok, pid} = repo.start_link(repo_config)
    Process.unlink(pid)

    assert {:ok, after_restart} =
             Store.fetch_retrieval_snapshot(
               @restart_tenant,
               @restart_subject,
               before_restart.snapshot.snapshot_ref,
               repo: repo
             )

    assert after_restart.snapshot == before_restart.snapshot
    assert Enum.map(after_restart.memories, & &1.memory_ref) == [record.memory_ref]
    assert :ok = Store.preflight(profile: :durable_redacted, repo: repo)
  end

  test "database triggers reject mutation of canonical memory facts", %{repo: repo} do
    record =
      memory!("immutable", @tenant_a, @subject_a, :working, ~U[2026-07-28 12:10:00Z])

    assert {:ok, _persisted} = record(repo, record)

    assert_raise Postgrex.Error, ~r/memory records are immutable/, fn ->
      repo.query!(
        "UPDATE outer_brain_memory_records SET content_digest = $1 WHERE memory_ref = $2",
        [digest("changed"), record.memory_ref]
      )
    end
  end

  defp record(repo, %MemoryRecord{} = memory) do
    Store.record_memory(memory,
      tenant_id: memory.tenant_ref,
      repo: repo,
      indexed_at: memory.recorded_at
    )
  end

  defp retrieve(repo, tenant_ref, subject_ref, query, opts) do
    Store.retrieve_memories(
      subject_ref,
      digest(query),
      Keyword.merge(
        [
          tenant_id: tenant_ref,
          repo: repo,
          created_at: ~U[2026-07-28 12:30:00Z]
        ],
        opts
      )
    )
  end

  defp memory!(suffix, tenant_ref, subject_ref, class, recorded_at) do
    {:ok, memory} =
      MemoryRecord.new(%{
        memory_ref: "memory://#{suffix}",
        tenant_ref: tenant_ref,
        subject_ref: subject_ref,
        class: class,
        content_artifact_ref: "artifact://memory/#{suffix}",
        content_digest: digest("artifact-#{suffix}"),
        provenance: %{
          source_ref: "source://synapse/#{suffix}",
          producer_ref: "producer://outer-brain",
          authority_ref: "authority://citadel/memory/#{suffix}",
          trace_ref: "trace://memory/#{suffix}",
          causal_parent_refs: ["turn://synapse/#{suffix}"],
          recording_operation_ref: "operation://outer-brain/memory/write"
        },
        recorded_at: recorded_at
      })

    memory
  end

  defp tombstone!(suffix, tenant_ref, subject_ref, memory_ref, deleted_at) do
    {:ok, tombstone} =
      MemoryTombstone.new(%{
        tombstone_ref: "memory-tombstone://#{suffix}",
        tenant_ref: tenant_ref,
        subject_ref: subject_ref,
        memory_ref: memory_ref,
        reason: :operator_deleted,
        authority_ref: "authority://citadel/delete/#{suffix}",
        trace_ref: "trace://delete/#{suffix}",
        deleted_at: deleted_at
      })

    tombstone
  end

  defp digest(value) do
    "sha256:" <> (:crypto.hash(:sha256, value) |> Base.encode16(case: :lower))
  end

  defp stop_repo_safely do
    case Process.whereis(DemandedMemoryRepo) do
      pid when is_pid(pid) ->
        try do
          GenServer.stop(DemandedMemoryRepo)
        catch
          :exit, _reason -> :ok
        end

      nil ->
        :ok
    end
  end
end
