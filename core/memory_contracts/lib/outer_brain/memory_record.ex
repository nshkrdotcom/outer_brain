defmodule OuterBrain.MemoryRecord do
  @moduledoc """
  Durable source-of-truth record for demanded working and episodic memory.

  Content remains in the immutable artifact named by `content_artifact_ref`.
  This record carries its digest and provenance, never the raw body.
  """

  alias OuterBrain.{MemoryContracts.Validator, MemoryProvenance}

  @classes [:working, :episodic]

  @enforce_keys [
    :memory_ref,
    :tenant_ref,
    :subject_ref,
    :class,
    :content_artifact_ref,
    :content_digest,
    :provenance,
    :recorded_at
  ]
  defstruct @enforce_keys ++ [:supersedes_ref, :deleted_at, :index_revision]

  @type memory_class :: :working | :episodic
  @type t :: %__MODULE__{
          memory_ref: String.t(),
          tenant_ref: String.t(),
          subject_ref: String.t(),
          class: memory_class(),
          content_artifact_ref: String.t(),
          content_digest: String.t(),
          provenance: MemoryProvenance.t(),
          recorded_at: DateTime.t(),
          supersedes_ref: String.t() | nil,
          deleted_at: DateTime.t() | nil,
          index_revision: pos_integer() | nil
        }

  @spec classes() :: [memory_class()]
  def classes, do: @classes

  @spec new(map() | t()) :: {:ok, t()} | {:error, term()}
  def new(%__MODULE__{} = record), do: record |> Map.from_struct() |> new()

  def new(attrs) when is_map(attrs) do
    with :ok <- Validator.reject_raw_payload(attrs),
         {:ok, memory_ref} <- Validator.required_string(attrs, :memory_ref),
         {:ok, tenant_ref} <- Validator.required_string(attrs, :tenant_ref),
         {:ok, subject_ref} <- Validator.required_string(attrs, :subject_ref),
         {:ok, class} <- memory_class(attrs),
         {:ok, content_artifact_ref} <-
           Validator.required_string(attrs, :content_artifact_ref),
         {:ok, content_digest} <- sha256_digest(attrs, :content_digest),
         {:ok, provenance} <-
           attrs |> Validator.fetch_value(:provenance) |> MemoryProvenance.new(),
         {:ok, recorded_at} <- datetime(attrs, :recorded_at, required?: true),
         :ok <- Validator.bounded_optional_refs(attrs, [:supersedes_ref]),
         {:ok, deleted_at} <- datetime(attrs, :deleted_at),
         {:ok, index_revision} <- optional_positive_integer(attrs, :index_revision),
         :ok <-
           reject_self_supersession(memory_ref, Validator.optional_string(attrs, :supersedes_ref)) do
      {:ok,
       %__MODULE__{
         memory_ref: memory_ref,
         tenant_ref: tenant_ref,
         subject_ref: subject_ref,
         class: class,
         content_artifact_ref: content_artifact_ref,
         content_digest: content_digest,
         provenance: provenance,
         recorded_at: recorded_at,
         supersedes_ref: Validator.optional_string(attrs, :supersedes_ref),
         deleted_at: deleted_at,
         index_revision: index_revision
       }}
    end
  end

  def new(_attrs), do: {:error, :invalid_memory_record}

  defp memory_class(attrs) do
    case Validator.fetch_value(attrs, :class) do
      value when value in @classes -> {:ok, value}
      value when is_binary(value) -> string_class(value)
      _other -> {:error, {:invalid_field, :class}}
    end
  end

  defp string_class("working"), do: {:ok, :working}
  defp string_class("episodic"), do: {:ok, :episodic}
  defp string_class(_other), do: {:error, {:invalid_field, :class}}

  defp sha256_digest(attrs, field) do
    with {:ok, digest} <- Validator.required_string(attrs, field),
         true <- Regex.match?(~r/^sha256:[0-9a-f]{64}$/, digest) do
      {:ok, digest}
    else
      _other -> {:error, {:invalid_field, field}}
    end
  end

  defp datetime(attrs, field, opts \\ []) do
    value = Validator.fetch_value(attrs, field)

    cond do
      match?(%DateTime{}, value) -> {:ok, normalize_datetime(value)}
      is_nil(value) and not Keyword.get(opts, :required?, false) -> {:ok, nil}
      true -> {:error, {:invalid_field, field}}
    end
  end

  defp optional_positive_integer(attrs, field) do
    case Validator.fetch_value(attrs, field) do
      nil -> {:ok, nil}
      value when is_integer(value) and value > 0 -> {:ok, value}
      _other -> {:error, {:invalid_field, field}}
    end
  end

  defp reject_self_supersession(memory_ref, memory_ref),
    do: {:error, {:invalid_field, :supersedes_ref}}

  defp reject_self_supersession(_memory_ref, _supersedes_ref), do: :ok

  defp normalize_datetime(%DateTime{microsecond: {microsecond, _precision}} = value),
    do: %{value | microsecond: {microsecond, 6}}
end
