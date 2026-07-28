defmodule OuterBrain.MemoryProvenance do
  @moduledoc """
  Bounded provenance for one durable working or episodic memory record.

  The contract carries only stable references. Raw source or model bodies are
  owned by the referenced artifact and are never accepted here.
  """

  alias OuterBrain.MemoryContracts.Validator

  @enforce_keys [:source_ref, :producer_ref, :authority_ref, :trace_ref]
  defstruct @enforce_keys ++ [causal_parent_refs: [], recording_operation_ref: nil]

  @type t :: %__MODULE__{
          source_ref: String.t(),
          producer_ref: String.t(),
          authority_ref: String.t(),
          trace_ref: String.t(),
          causal_parent_refs: [String.t()],
          recording_operation_ref: String.t() | nil
        }

  @spec new(map() | t()) :: {:ok, t()} | {:error, term()}
  def new(%__MODULE__{} = provenance), do: {:ok, provenance}

  def new(attrs) when is_map(attrs) do
    with :ok <- Validator.reject_raw_payload(attrs),
         {:ok, source_ref} <- Validator.required_string(attrs, :source_ref),
         {:ok, producer_ref} <- Validator.required_string(attrs, :producer_ref),
         {:ok, authority_ref} <- Validator.required_string(attrs, :authority_ref),
         {:ok, trace_ref} <- Validator.required_string(attrs, :trace_ref),
         {:ok, causal_parent_refs} <- causal_parent_refs(attrs),
         :ok <- Validator.bounded_optional_refs(attrs, [:recording_operation_ref]) do
      {:ok,
       %__MODULE__{
         source_ref: source_ref,
         producer_ref: producer_ref,
         authority_ref: authority_ref,
         trace_ref: trace_ref,
         causal_parent_refs: causal_parent_refs,
         recording_operation_ref: Validator.optional_string(attrs, :recording_operation_ref)
       }}
    end
  end

  def new(_attrs), do: {:error, :invalid_memory_provenance}

  defp causal_parent_refs(attrs) do
    case Validator.fetch_value(attrs, :causal_parent_refs) do
      nil ->
        {:ok, []}

      refs when is_list(refs) ->
        if Enum.all?(refs, &(is_binary(&1) and String.trim(&1) != "")) do
          {:ok, Enum.uniq(refs)}
        else
          {:error, {:invalid_field, :causal_parent_refs}}
        end

      _other ->
        {:error, {:invalid_field, :causal_parent_refs}}
    end
  end
end
