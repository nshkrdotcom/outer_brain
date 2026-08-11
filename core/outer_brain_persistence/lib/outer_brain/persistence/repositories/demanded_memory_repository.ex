defmodule OuterBrain.Persistence.DemandedMemoryRepository do
  @moduledoc false

  import Ecto.Query

  alias GroundPlane.Boundary.Codec
  alias OuterBrain.{MemoryRecord, MemoryTombstone, RetrievalSnapshot}
  alias OuterBrain.Persistence.MemoryMapper
  alias OuterBrain.Persistence.Schemas.MemoryIndexEntry
  alias OuterBrain.Persistence.Schemas.MemoryIndexRevision
  alias OuterBrain.Persistence.Schemas.MemoryRecord, as: MemoryRecordSchema
  alias OuterBrain.Persistence.Schemas.MemoryTombstone, as: MemoryTombstoneSchema
  alias OuterBrain.Persistence.Schemas.RetrievalSnapshot, as: RetrievalSnapshotSchema

  @type retrieval :: %{snapshot: RetrievalSnapshot.t(), memories: [MemoryRecord.t()]}

  @spec record(module(), String.t(), MemoryRecord.t(), DateTime.t()) ::
          {:ok, MemoryRecord.t()} | {:error, term()}
  def record(repo, tenant_ref, %MemoryRecord{} = record, %DateTime{} = indexed_at) do
    transact(repo, fn -> record_in_transaction(repo, tenant_ref, record, indexed_at) end)
  end

  defp record_in_transaction(repo, tenant_ref, record, indexed_at) do
    with :ok <- require_record_scope(record, tenant_ref),
         :ok <- require_owner_managed_fields(record) do
      case fetch_record_schema(repo, record.memory_ref, lock: true) do
        nil -> insert_record(repo, record, indexed_at)
        schema -> verify_record_replay(repo, schema, record)
      end
    end
  end

  @spec fetch(module(), String.t(), String.t(), String.t()) ::
          {:ok, MemoryRecord.t()} | :error
  def fetch(repo, tenant_ref, subject_ref, memory_ref) do
    MemoryRecordSchema
    |> where(
      [record],
      record.tenant_ref == ^tenant_ref and record.subject_ref == ^subject_ref and
        record.memory_ref == ^memory_ref
    )
    |> join(
      :left,
      [record],
      tombstone in MemoryTombstoneSchema,
      on:
        tombstone.tenant_ref == record.tenant_ref and
          tombstone.subject_ref == record.subject_ref and
          tombstone.memory_ref == record.memory_ref
    )
    |> select([record, tombstone], {record, tombstone.deleted_at})
    |> repo.one()
    |> case do
      nil -> :error
      {record, deleted_at} -> {:ok, MemoryMapper.record_from_schema(record, deleted_at)}
    end
  end

  @spec retrieve(
          module(),
          String.t(),
          String.t(),
          String.t(),
          String.t(),
          [MemoryRecord.memory_class()],
          pos_integer(),
          DateTime.t()
        ) :: {:ok, retrieval()} | {:error, term()}
  def retrieve(
        repo,
        tenant_ref,
        subject_ref,
        query_digest,
        snapshot_ref,
        classes,
        limit,
        %DateTime{} = created_at
      ) do
    request_digest =
      Codec.digest(%{
        tenant_ref: tenant_ref,
        subject_ref: subject_ref,
        query_digest: query_digest,
        classes: Enum.map(classes, &Atom.to_string/1),
        limit: limit
      })

    request = %{
      tenant_ref: tenant_ref,
      subject_ref: subject_ref,
      query_digest: query_digest,
      snapshot_ref: snapshot_ref,
      classes: classes,
      limit: limit
    }

    transact(repo, fn ->
      case fetch_snapshot_schema(repo, snapshot_ref, lock: true) do
        nil ->
          create_snapshot(repo, request, request_digest, created_at)

        snapshot ->
          verify_snapshot_replay(
            repo,
            snapshot,
            tenant_ref,
            subject_ref,
            request_digest
          )
      end
    end)
  end

  @spec fetch_snapshot(module(), String.t(), String.t(), String.t()) ::
          {:ok, retrieval()} | :error | {:error, term()}
  def fetch_snapshot(repo, tenant_ref, subject_ref, snapshot_ref) do
    RetrievalSnapshotSchema
    |> where(
      [snapshot],
      snapshot.tenant_ref == ^tenant_ref and snapshot.subject_ref == ^subject_ref and
        snapshot.snapshot_ref == ^snapshot_ref
    )
    |> repo.one()
    |> case do
      nil -> :error
      snapshot -> load_snapshot(repo, snapshot)
    end
  end

  @spec tombstone(module(), String.t(), MemoryTombstone.t()) ::
          {:ok, %{tombstone: MemoryTombstone.t(), index_revision: pos_integer()}}
          | {:error, term()}
  def tombstone(repo, tenant_ref, %MemoryTombstone{} = tombstone) do
    transact(repo, fn -> tombstone_in_transaction(repo, tenant_ref, tombstone) end)
  end

  defp tombstone_in_transaction(repo, tenant_ref, tombstone) do
    with :ok <- require_tombstone_scope(tombstone, tenant_ref),
         %MemoryRecordSchema{} <-
           fetch_scoped_record_schema(
             repo,
             tombstone.tenant_ref,
             tombstone.subject_ref,
             tombstone.memory_ref,
             lock: true
           ) do
      case fetch_tombstone_schema(repo, tombstone, lock: true) do
        nil -> insert_tombstone(repo, tombstone)
        schema -> verify_tombstone_replay(repo, schema, tombstone)
      end
    else
      nil -> {:error, :memory_record_not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  @spec rebuild_index(module(), String.t(), String.t(), DateTime.t()) ::
          {:ok, %{index_revision: pos_integer(), indexed_count: non_neg_integer()}}
          | {:error, term()}
  def rebuild_index(repo, tenant_ref, subject_ref, %DateTime{} = indexed_at) do
    transact(repo, fn ->
      revision = next_revision(repo, tenant_ref, subject_ref)
      records = canonical_active_records(repo, tenant_ref, subject_ref)

      _deleted =
        MemoryIndexEntry
        |> where(
          [entry],
          entry.tenant_ref == ^tenant_ref and entry.subject_ref == ^subject_ref
        )
        |> repo.delete_all()

      entries =
        Enum.map(records, &index_attrs(&1, revision, indexed_at))

      {count, nil} = repo.insert_all(MemoryIndexEntry, entries)
      %{index_revision: revision, indexed_count: count}
    end)
  end

  defp insert_record(repo, record, indexed_at) do
    with :ok <- require_supersedes_scope(repo, record),
         revision <- next_revision(repo, record.tenant_ref, record.subject_ref),
         attrs <- MemoryMapper.record_attrs(record, revision),
         {:ok, schema} <- insert(repo, MemoryRecordSchema, attrs),
         {:ok, _entry} <-
           insert(repo, MemoryIndexEntry, index_attrs(schema, revision, indexed_at)) do
      MemoryMapper.record_from_schema(schema)
    end
  end

  defp verify_record_replay(repo, schema, record) do
    if schema.record_digest == MemoryMapper.record_digest(record) do
      deleted_at = deleted_at(repo, schema.tenant_ref, schema.subject_ref, schema.memory_ref)
      MemoryMapper.record_from_schema(schema, deleted_at)
    else
      {:error, {:memory_record_conflict, record.memory_ref}}
    end
  end

  defp create_snapshot(repo, request, request_digest, created_at) do
    revision = positive_locked_revision(repo, request.tenant_ref, request.subject_ref)

    records =
      indexed_active_records(
        repo,
        request.tenant_ref,
        request.subject_ref,
        request.classes,
        request.limit
      )

    with {:ok, snapshot} <-
           RetrievalSnapshot.new(%{
             snapshot_ref: request.snapshot_ref,
             tenant_ref: request.tenant_ref,
             subject_ref: request.subject_ref,
             query_digest: request.query_digest,
             memory_refs: Enum.map(records, & &1.memory_ref),
             index_revision: revision,
             created_at: created_at
           }),
         {:ok, _schema} <-
           insert(
             repo,
             RetrievalSnapshotSchema,
             MemoryMapper.snapshot_attrs(snapshot, request_digest)
           ) do
      %{snapshot: snapshot, memories: Enum.map(records, &MemoryMapper.record_from_schema/1)}
    end
  end

  defp verify_snapshot_replay(repo, snapshot, tenant_ref, subject_ref, request_digest) do
    if snapshot.tenant_ref == tenant_ref and snapshot.subject_ref == subject_ref and
         snapshot.request_digest == request_digest do
      case load_snapshot(repo, snapshot) do
        {:ok, retrieval} -> retrieval
        {:error, reason} -> {:error, reason}
      end
    else
      {:error, {:retrieval_snapshot_conflict, snapshot.snapshot_ref}}
    end
  end

  defp load_snapshot(repo, snapshot) do
    with {:ok, memories} <-
           load_memory_refs(
             repo,
             snapshot.tenant_ref,
             snapshot.subject_ref,
             snapshot.memory_refs
           ) do
      {:ok,
       %{
         snapshot: MemoryMapper.snapshot_from_schema(snapshot),
         memories: memories
       }}
    end
  end

  defp load_memory_refs(_repo, _tenant_ref, _subject_ref, []), do: {:ok, []}

  defp load_memory_refs(repo, tenant_ref, subject_ref, memory_refs) do
    records =
      MemoryRecordSchema
      |> where(
        [record],
        record.tenant_ref == ^tenant_ref and record.subject_ref == ^subject_ref and
          record.memory_ref in ^memory_refs
      )
      |> join(
        :left,
        [record],
        tombstone in MemoryTombstoneSchema,
        on:
          tombstone.tenant_ref == record.tenant_ref and
            tombstone.subject_ref == record.subject_ref and
            tombstone.memory_ref == record.memory_ref
      )
      |> select([record, tombstone], {record, tombstone.deleted_at})
      |> repo.all()
      |> Map.new(fn {record, deleted_at} ->
        {record.memory_ref, MemoryMapper.record_from_schema(record, deleted_at)}
      end)

    Enum.reduce_while(memory_refs, {:ok, []}, fn memory_ref, {:ok, acc} ->
      case Map.fetch(records, memory_ref) do
        {:ok, record} -> {:cont, {:ok, [record | acc]}}
        :error -> {:halt, {:error, {:snapshot_memory_record_missing, memory_ref}}}
      end
    end)
    |> case do
      {:ok, reversed} -> {:ok, Enum.reverse(reversed)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp insert_tombstone(repo, tombstone) do
    with {:ok, schema} <-
           insert(repo, MemoryTombstoneSchema, MemoryMapper.tombstone_attrs(tombstone)) do
      _deleted =
        MemoryIndexEntry
        |> where(
          [entry],
          entry.tenant_ref == ^tombstone.tenant_ref and
            entry.subject_ref == ^tombstone.subject_ref and
            entry.memory_ref == ^tombstone.memory_ref
        )
        |> repo.delete_all()

      revision = next_revision(repo, tombstone.tenant_ref, tombstone.subject_ref)

      %{
        tombstone: MemoryMapper.tombstone_from_schema(schema),
        index_revision: revision
      }
    end
  end

  defp verify_tombstone_replay(repo, schema, tombstone) do
    if schema.tombstone_digest == MemoryMapper.tombstone_digest(tombstone) do
      %{
        tombstone: MemoryMapper.tombstone_from_schema(schema),
        index_revision: current_revision(repo, tombstone.tenant_ref, tombstone.subject_ref)
      }
    else
      {:error, {:memory_tombstone_conflict, tombstone.memory_ref}}
    end
  end

  defp indexed_active_records(repo, tenant_ref, subject_ref, classes, limit) do
    MemoryIndexEntry
    |> join(:inner, [entry], record in MemoryRecordSchema,
      on:
        record.tenant_ref == entry.tenant_ref and record.subject_ref == entry.subject_ref and
          record.memory_ref == entry.memory_ref
    )
    |> join(
      :left,
      [entry, record],
      tombstone in MemoryTombstoneSchema,
      on:
        tombstone.tenant_ref == record.tenant_ref and
          tombstone.subject_ref == record.subject_ref and
          tombstone.memory_ref == record.memory_ref
    )
    |> where(
      [entry, _record, tombstone],
      entry.tenant_ref == ^tenant_ref and entry.subject_ref == ^subject_ref and
        entry.class in ^classes and is_nil(tombstone.tombstone_ref)
    )
    |> order_by([_entry, record], desc: record.recorded_at, asc: record.memory_ref)
    |> limit(^limit)
    |> select([_entry, record], record)
    |> repo.all()
  end

  defp canonical_active_records(repo, tenant_ref, subject_ref) do
    MemoryRecordSchema
    |> join(
      :left,
      [record],
      tombstone in MemoryTombstoneSchema,
      on:
        tombstone.tenant_ref == record.tenant_ref and
          tombstone.subject_ref == record.subject_ref and
          tombstone.memory_ref == record.memory_ref
    )
    |> where(
      [record, tombstone],
      record.tenant_ref == ^tenant_ref and record.subject_ref == ^subject_ref and
        is_nil(tombstone.tombstone_ref)
    )
    |> order_by([record], desc: record.recorded_at, asc: record.memory_ref)
    |> repo.all()
  end

  defp fetch_record_schema(repo, memory_ref, opts) do
    query = where(MemoryRecordSchema, [record], record.memory_ref == ^memory_ref)
    query = if Keyword.get(opts, :lock, false), do: lock(query, "FOR UPDATE"), else: query
    repo.one(query)
  end

  defp fetch_scoped_record_schema(repo, tenant_ref, subject_ref, memory_ref, opts) do
    query =
      where(
        MemoryRecordSchema,
        [record],
        record.tenant_ref == ^tenant_ref and record.subject_ref == ^subject_ref and
          record.memory_ref == ^memory_ref
      )

    query = if Keyword.get(opts, :lock, false), do: lock(query, "FOR UPDATE"), else: query
    repo.one(query)
  end

  defp fetch_snapshot_schema(repo, snapshot_ref, opts) do
    query =
      where(RetrievalSnapshotSchema, [snapshot], snapshot.snapshot_ref == ^snapshot_ref)

    query = if Keyword.get(opts, :lock, false), do: lock(query, "FOR UPDATE"), else: query
    repo.one(query)
  end

  defp fetch_tombstone_schema(repo, tombstone, opts) do
    query =
      where(
        MemoryTombstoneSchema,
        [schema],
        schema.tombstone_ref == ^tombstone.tombstone_ref or
          schema.memory_ref == ^tombstone.memory_ref
      )

    query = if Keyword.get(opts, :lock, false), do: lock(query, "FOR UPDATE"), else: query
    repo.one(query)
  end

  defp deleted_at(repo, tenant_ref, subject_ref, memory_ref) do
    MemoryTombstoneSchema
    |> where(
      [tombstone],
      tombstone.tenant_ref == ^tenant_ref and tombstone.subject_ref == ^subject_ref and
        tombstone.memory_ref == ^memory_ref
    )
    |> select([tombstone], tombstone.deleted_at)
    |> repo.one()
  end

  defp require_record_scope(
         %MemoryRecord{tenant_ref: tenant_ref, subject_ref: subject_ref},
         tenant_ref
       )
       when is_binary(subject_ref) and subject_ref != "",
       do: :ok

  defp require_record_scope(%MemoryRecord{tenant_ref: record_tenant}, tenant_ref),
    do: {:error, {:memory_record_tenant_mismatch, tenant_ref, record_tenant}}

  defp require_owner_managed_fields(%MemoryRecord{deleted_at: nil}), do: :ok

  defp require_owner_managed_fields(%MemoryRecord{}),
    do: {:error, :memory_deletion_requires_tombstone}

  defp require_tombstone_scope(
         %MemoryTombstone{tenant_ref: tenant_ref, subject_ref: subject_ref},
         tenant_ref
       )
       when is_binary(subject_ref) and subject_ref != "",
       do: :ok

  defp require_tombstone_scope(%MemoryTombstone{tenant_ref: tombstone_tenant}, tenant_ref),
    do: {:error, {:memory_tombstone_tenant_mismatch, tenant_ref, tombstone_tenant}}

  defp require_supersedes_scope(_repo, %MemoryRecord{supersedes_ref: nil}), do: :ok

  defp require_supersedes_scope(repo, record) do
    case fetch_scoped_record_schema(
           repo,
           record.tenant_ref,
           record.subject_ref,
           record.supersedes_ref,
           lock: false
         ) do
      %MemoryRecordSchema{} -> :ok
      nil -> {:error, {:superseded_memory_not_found, record.supersedes_ref}}
    end
  end

  defp positive_locked_revision(repo, tenant_ref, subject_ref) do
    case locked_revision(repo, tenant_ref, subject_ref) do
      %MemoryIndexRevision{revision: 0} = row -> update_revision(repo, row, 1)
      %MemoryIndexRevision{revision: revision} -> revision
    end
  end

  defp next_revision(repo, tenant_ref, subject_ref) do
    row = locked_revision(repo, tenant_ref, subject_ref)
    update_revision(repo, row, row.revision + 1)
  end

  defp current_revision(repo, tenant_ref, subject_ref) do
    MemoryIndexRevision
    |> where(
      [revision],
      revision.tenant_ref == ^tenant_ref and revision.subject_ref == ^subject_ref
    )
    |> select([revision], revision.revision)
    |> repo.one()
  end

  defp locked_revision(repo, tenant_ref, subject_ref) do
    attrs = %{tenant_ref: tenant_ref, subject_ref: subject_ref, revision: 0}

    %MemoryIndexRevision{}
    |> MemoryIndexRevision.changeset(attrs)
    |> repo.insert(
      on_conflict: :nothing,
      conflict_target: [:tenant_ref, :subject_ref]
    )

    MemoryIndexRevision
    |> where(
      [revision],
      revision.tenant_ref == ^tenant_ref and revision.subject_ref == ^subject_ref
    )
    |> lock("FOR UPDATE")
    |> repo.one!()
  end

  defp update_revision(repo, row, revision) do
    row
    |> Ecto.Changeset.change(revision: revision)
    |> repo.update!()

    revision
  end

  defp index_attrs(record, revision, indexed_at) do
    %{
      memory_ref: record.memory_ref,
      tenant_ref: record.tenant_ref,
      subject_ref: record.subject_ref,
      class: record.class,
      content_digest: record.content_digest,
      index_revision: revision,
      recorded_at: record.recorded_at,
      indexed_at: indexed_at
    }
  end

  defp insert(repo, schema_module, attrs) do
    schema_module
    |> struct()
    |> schema_module.changeset(attrs)
    |> repo.insert()
  end

  defp transact(repo, fun) do
    repo.transaction(fn -> transaction_value(repo, fun) end)
    |> normalize_transaction()
  end

  defp transaction_value(repo, fun) do
    case fun.() do
      {:error, reason} -> repo.rollback(reason)
      result -> result
    end
  end

  defp normalize_transaction({:ok, result}), do: {:ok, result}
  defp normalize_transaction({:error, reason}), do: {:error, reason}
end
