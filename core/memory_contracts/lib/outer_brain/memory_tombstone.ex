defmodule OuterBrain.MemoryTombstone do
  @moduledoc "Immutable deletion fact for one durable memory record."

  alias OuterBrain.MemoryContracts.Validator

  @reasons [:operator_deleted, :retention_expired, :superseded, :tenant_revoked]

  @enforce_keys [
    :tombstone_ref,
    :tenant_ref,
    :subject_ref,
    :memory_ref,
    :reason,
    :authority_ref,
    :trace_ref,
    :deleted_at
  ]
  defstruct @enforce_keys

  @type reason :: :operator_deleted | :retention_expired | :superseded | :tenant_revoked
  @type t :: %__MODULE__{}

  @spec reasons() :: [reason()]
  def reasons, do: @reasons

  @spec new(map() | t()) :: {:ok, t()} | {:error, term()}
  def new(%__MODULE__{} = tombstone), do: tombstone |> Map.from_struct() |> new()

  def new(attrs) when is_map(attrs) do
    with :ok <- Validator.reject_raw_payload(attrs),
         {:ok, tombstone_ref} <- Validator.required_string(attrs, :tombstone_ref),
         {:ok, tenant_ref} <- Validator.required_string(attrs, :tenant_ref),
         {:ok, subject_ref} <- Validator.required_string(attrs, :subject_ref),
         {:ok, memory_ref} <- Validator.required_string(attrs, :memory_ref),
         {:ok, reason} <- reason(attrs),
         {:ok, authority_ref} <- Validator.required_string(attrs, :authority_ref),
         {:ok, trace_ref} <- Validator.required_string(attrs, :trace_ref),
         %DateTime{} = deleted_at <- Validator.fetch_value(attrs, :deleted_at) do
      {:ok,
       %__MODULE__{
         tombstone_ref: tombstone_ref,
         tenant_ref: tenant_ref,
         subject_ref: subject_ref,
         memory_ref: memory_ref,
         reason: reason,
         authority_ref: authority_ref,
         trace_ref: trace_ref,
         deleted_at: normalize_datetime(deleted_at)
       }}
    else
      nil -> {:error, {:invalid_field, :deleted_at}}
      {:error, reason} -> {:error, reason}
      _other -> {:error, {:invalid_field, :deleted_at}}
    end
  end

  def new(_attrs), do: {:error, :invalid_memory_tombstone}

  defp reason(attrs) do
    case Validator.fetch_value(attrs, :reason) do
      value when value in @reasons -> {:ok, value}
      "operator_deleted" -> {:ok, :operator_deleted}
      "retention_expired" -> {:ok, :retention_expired}
      "superseded" -> {:ok, :superseded}
      "tenant_revoked" -> {:ok, :tenant_revoked}
      _other -> {:error, {:invalid_field, :reason}}
    end
  end

  defp normalize_datetime(%DateTime{microsecond: {microsecond, _precision}} = value),
    do: %{value | microsecond: {microsecond, 6}}
end
