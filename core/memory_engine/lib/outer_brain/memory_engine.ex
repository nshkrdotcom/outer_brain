defmodule OuterBrain.MemoryEngine do
  @moduledoc """
  Durable demanded-memory facade.

  Production memory truth is owned by `OuterBrain.Persistence.Store`. The
  engine exposes only working and episodic record, retrieval-snapshot,
  tombstone, and rebuild operations. It has no Map-backed store or memory
  fallback.
  """

  alias OuterBrain.{MemoryRecord, MemoryTombstone, RetrievalSnapshot}
  alias OuterBrain.MemoryContracts
  alias OuterBrain.Persistence.Store

  @spec posture() :: map()
  def posture do
    %{
      canonical_owner: Store,
      persistence: :postgres,
      supported_classes: MemoryRecord.classes(),
      immutable_retrieval_snapshots?: true,
      index_authoritative?: false,
      memory_fallback?: false
    }
  end

  @spec record(MemoryRecord.t(), keyword()) ::
          {:ok, MemoryRecord.t()} | {:error, term()}
  def record(%MemoryRecord{} = memory, opts \\ []), do: Store.record_memory(memory, opts)

  @spec fetch(String.t(), String.t(), String.t(), keyword()) ::
          {:ok, MemoryRecord.t()} | :error
  def fetch(tenant_ref, subject_ref, memory_ref, opts \\ []),
    do: Store.fetch_memory(tenant_ref, subject_ref, memory_ref, opts)

  @spec retrieve(String.t(), String.t(), keyword()) ::
          {:ok, %{snapshot: RetrievalSnapshot.t(), memories: [MemoryRecord.t()]}}
          | {:error, term()}
  def retrieve(subject_ref, query_digest, opts \\ []),
    do: Store.retrieve_memories(subject_ref, query_digest, opts)

  @spec fetch_snapshot(String.t(), String.t(), String.t(), keyword()) ::
          {:ok, %{snapshot: RetrievalSnapshot.t(), memories: [MemoryRecord.t()]}}
          | :error
          | {:error, term()}
  def fetch_snapshot(tenant_ref, subject_ref, snapshot_ref, opts \\ []),
    do: Store.fetch_retrieval_snapshot(tenant_ref, subject_ref, snapshot_ref, opts)

  @spec tombstone(MemoryTombstone.t(), keyword()) ::
          {:ok, %{tombstone: MemoryTombstone.t(), index_revision: pos_integer()}}
          | {:error, term()}
  def tombstone(%MemoryTombstone{} = tombstone, opts \\ []),
    do: Store.tombstone_memory(tombstone, opts)

  @spec reindex(String.t(), keyword()) ::
          {:ok, %{index_revision: pos_integer(), indexed_count: non_neg_integer()}}
          | {:error, term()}
  def reindex(subject_ref, opts \\ []), do: Store.rebuild_memory_index(subject_ref, opts)

  @spec candidate_from_evidence(map()) ::
          {:ok, MemoryContracts.MemoryCandidate.t()} | {:error, term()}
  def candidate_from_evidence(attrs) when is_map(attrs) do
    attrs
    |> Map.put_new(:status, :candidate)
    |> MemoryContracts.memory_candidate()
  end

  @spec promote_candidate(MemoryContracts.MemoryCandidate.t() | map(), map()) ::
          {:ok, MemoryContracts.MemoryCandidate.t()} | {:error, term()}
  def promote_candidate(candidate_or_attrs, attrs) when is_map(attrs) do
    with {:ok, candidate} <- MemoryContracts.memory_candidate(candidate_or_attrs),
         {:ok, promotion_ref} <- required_string(attrs, :promotion_ref),
         {:ok, citadel_authority_ref} <- required_string(attrs, :citadel_authority_ref),
         {:ok, eval_refs} <- non_empty_strings(attrs, :eval_evidence_refs) do
      MemoryContracts.memory_candidate(%{
        candidate
        | status: :promoted,
          promotion_ref: promotion_ref,
          authority_ref: citadel_authority_ref,
          eval_evidence_refs: eval_refs
      })
    else
      {:error, {:missing_ref, :eval_evidence_refs}} ->
        {:error, :memory_candidate_eval_gate_required}

      {:error, {:missing_ref, :citadel_authority_ref}} ->
        {:error, :memory_candidate_citadel_gate_required}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @spec rollback_candidate(MemoryContracts.MemoryCandidate.t() | map(), map()) ::
          {:ok, MemoryContracts.MemoryCandidate.t()} | {:error, term()}
  def rollback_candidate(candidate_or_attrs, attrs) when is_map(attrs) do
    with {:ok, candidate} <- MemoryContracts.memory_candidate(candidate_or_attrs),
         {:ok, rollback_ref} <- required_string(attrs, :rollback_ref),
         {:ok, citadel_authority_ref} <- required_string(attrs, :citadel_authority_ref) do
      MemoryContracts.memory_candidate(%{
        candidate
        | status: :rolled_back,
          rollback_ref: rollback_ref,
          authority_ref: citadel_authority_ref
      })
    else
      {:error, {:missing_ref, :citadel_authority_ref}} ->
        {:error, :memory_candidate_citadel_gate_required}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp required_string(attrs, field) do
    case Map.get(attrs, field) || Map.get(attrs, Atom.to_string(field)) do
      value when is_binary(value) and value != "" -> {:ok, value}
      _other -> {:error, {:missing_ref, field}}
    end
  end

  defp non_empty_strings(attrs, field) do
    case Map.get(attrs, field) || Map.get(attrs, Atom.to_string(field)) do
      values when is_list(values) and values != [] ->
        if Enum.all?(values, &(is_binary(&1) and String.trim(&1) != "")) do
          {:ok, Enum.uniq(values)}
        else
          {:error, {:missing_ref, field}}
        end

      _other ->
        {:error, {:missing_ref, field}}
    end
  end
end
