defmodule OuterBrain.Persistence.MemoryMapper do
  @moduledoc false

  alias GroundPlane.Boundary.Codec
  alias OuterBrain.{MemoryProvenance, MemoryRecord, MemoryTombstone, RetrievalSnapshot}

  @spec record_attrs(MemoryRecord.t(), pos_integer()) :: map()
  def record_attrs(%MemoryRecord{} = record, index_revision) do
    record
    |> record_material()
    |> Map.merge(%{
      index_revision: index_revision,
      record_digest: record_digest(record)
    })
  end

  @spec record_digest(MemoryRecord.t()) :: String.t()
  def record_digest(%MemoryRecord{} = record) do
    record
    |> record_material()
    |> Map.update!(:recorded_at, &DateTime.to_iso8601/1)
    |> Codec.digest()
  end

  @spec record_from_schema(struct(), DateTime.t() | nil) :: MemoryRecord.t()
  def record_from_schema(schema, deleted_at \\ nil) do
    {:ok, record} =
      MemoryRecord.new(%{
        memory_ref: schema.memory_ref,
        tenant_ref: schema.tenant_ref,
        subject_ref: schema.subject_ref,
        class: schema.class,
        content_artifact_ref: schema.content_artifact_ref,
        content_digest: schema.content_digest,
        provenance: schema.provenance,
        recorded_at: schema.recorded_at,
        supersedes_ref: schema.supersedes_ref,
        deleted_at: deleted_at,
        index_revision: schema.index_revision
      })

    record
  end

  @spec tombstone_attrs(MemoryTombstone.t()) :: map()
  def tombstone_attrs(%MemoryTombstone{} = tombstone) do
    tombstone
    |> tombstone_material()
    |> Map.put(:tombstone_digest, tombstone_digest(tombstone))
  end

  @spec tombstone_digest(MemoryTombstone.t()) :: String.t()
  def tombstone_digest(%MemoryTombstone{} = tombstone) do
    tombstone
    |> tombstone_material()
    |> Map.update!(:deleted_at, &DateTime.to_iso8601/1)
    |> Codec.digest()
  end

  @spec tombstone_from_schema(struct()) :: MemoryTombstone.t()
  def tombstone_from_schema(schema) do
    {:ok, tombstone} =
      MemoryTombstone.new(%{
        tombstone_ref: schema.tombstone_ref,
        tenant_ref: schema.tenant_ref,
        subject_ref: schema.subject_ref,
        memory_ref: schema.memory_ref,
        reason: schema.reason,
        authority_ref: schema.authority_ref,
        trace_ref: schema.trace_ref,
        deleted_at: schema.deleted_at
      })

    tombstone
  end

  @spec snapshot_attrs(RetrievalSnapshot.t(), String.t()) :: map()
  def snapshot_attrs(%RetrievalSnapshot{} = snapshot, request_digest) do
    snapshot
    |> snapshot_material()
    |> Map.merge(%{
      request_digest: request_digest,
      snapshot_digest: snapshot_digest(snapshot)
    })
  end

  @spec snapshot_digest(RetrievalSnapshot.t()) :: String.t()
  def snapshot_digest(%RetrievalSnapshot{} = snapshot) do
    snapshot
    |> snapshot_material()
    |> Map.update!(:created_at, &DateTime.to_iso8601/1)
    |> Codec.digest()
  end

  @spec snapshot_from_schema(struct()) :: RetrievalSnapshot.t()
  def snapshot_from_schema(schema) do
    {:ok, snapshot} =
      RetrievalSnapshot.new(%{
        snapshot_ref: schema.snapshot_ref,
        tenant_ref: schema.tenant_ref,
        subject_ref: schema.subject_ref,
        query_digest: schema.query_digest,
        memory_refs: schema.memory_refs,
        index_revision: schema.index_revision,
        created_at: schema.created_at
      })

    snapshot
  end

  defp record_material(record) do
    %{
      memory_ref: record.memory_ref,
      tenant_ref: record.tenant_ref,
      subject_ref: record.subject_ref,
      class: Atom.to_string(record.class),
      content_artifact_ref: record.content_artifact_ref,
      content_digest: record.content_digest,
      provenance: provenance_map(record.provenance),
      recorded_at: record.recorded_at,
      supersedes_ref: record.supersedes_ref
    }
  end

  defp tombstone_material(tombstone) do
    %{
      tombstone_ref: tombstone.tombstone_ref,
      tenant_ref: tombstone.tenant_ref,
      subject_ref: tombstone.subject_ref,
      memory_ref: tombstone.memory_ref,
      reason: Atom.to_string(tombstone.reason),
      authority_ref: tombstone.authority_ref,
      trace_ref: tombstone.trace_ref,
      deleted_at: tombstone.deleted_at
    }
  end

  defp snapshot_material(snapshot) do
    %{
      snapshot_ref: snapshot.snapshot_ref,
      tenant_ref: snapshot.tenant_ref,
      subject_ref: snapshot.subject_ref,
      query_digest: snapshot.query_digest,
      memory_refs: snapshot.memory_refs,
      index_revision: snapshot.index_revision,
      created_at: snapshot.created_at
    }
  end

  defp provenance_map(%MemoryProvenance{} = provenance), do: Map.from_struct(provenance)
end
