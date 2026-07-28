defmodule OuterBrain.RetrievalSnapshot do
  @moduledoc """
  Immutable record of the exact memory revisions admitted to one retrieval.
  """

  alias OuterBrain.MemoryContracts.Validator

  @enforce_keys [
    :snapshot_ref,
    :tenant_ref,
    :subject_ref,
    :query_digest,
    :memory_refs,
    :index_revision,
    :created_at
  ]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          snapshot_ref: String.t(),
          tenant_ref: String.t(),
          subject_ref: String.t(),
          query_digest: String.t(),
          memory_refs: [String.t()],
          index_revision: pos_integer(),
          created_at: DateTime.t()
        }

  @spec new(map() | t()) :: {:ok, t()} | {:error, term()}
  def new(%__MODULE__{} = snapshot), do: snapshot |> Map.from_struct() |> new()

  def new(attrs) when is_map(attrs) do
    with :ok <- Validator.reject_raw_payload(attrs),
         {:ok, snapshot_ref} <- Validator.required_string(attrs, :snapshot_ref),
         {:ok, tenant_ref} <- Validator.required_string(attrs, :tenant_ref),
         {:ok, subject_ref} <- Validator.required_string(attrs, :subject_ref),
         {:ok, query_digest} <- sha256_digest(attrs, :query_digest),
         {:ok, memory_refs} <- memory_refs(attrs),
         {:ok, index_revision} <- Validator.required_positive_integer(attrs, :index_revision),
         %DateTime{} = created_at <- Validator.fetch_value(attrs, :created_at) do
      {:ok,
       %__MODULE__{
         snapshot_ref: snapshot_ref,
         tenant_ref: tenant_ref,
         subject_ref: subject_ref,
         query_digest: query_digest,
         memory_refs: memory_refs,
         index_revision: index_revision,
         created_at: normalize_datetime(created_at)
       }}
    else
      nil -> {:error, {:invalid_field, :created_at}}
      {:error, reason} -> {:error, reason}
      _other -> {:error, {:invalid_field, :created_at}}
    end
  end

  def new(_attrs), do: {:error, :invalid_retrieval_snapshot}

  defp sha256_digest(attrs, field) do
    with {:ok, digest} <- Validator.required_string(attrs, field),
         true <- Regex.match?(~r/^sha256:[0-9a-f]{64}$/, digest) do
      {:ok, digest}
    else
      _other -> {:error, {:invalid_field, field}}
    end
  end

  defp memory_refs(attrs) do
    case Validator.fetch_value(attrs, :memory_refs) do
      refs when is_list(refs) ->
        if Enum.all?(refs, &(is_binary(&1) and String.trim(&1) != "")) and
             Enum.uniq(refs) == refs do
          {:ok, refs}
        else
          {:error, {:invalid_field, :memory_refs}}
        end

      _other ->
        {:error, {:invalid_field, :memory_refs}}
    end
  end

  defp normalize_datetime(%DateTime{microsecond: {microsecond, _precision}} = value),
    do: %{value | microsecond: {microsecond, 6}}
end
