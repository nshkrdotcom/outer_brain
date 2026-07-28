defmodule OuterBrain.Persistence.Schemas.MemoryIndexEntry do
  @moduledoc false

  use Ecto.Schema

  import Ecto.Changeset

  @primary_key {:memory_ref, :string, autogenerate: false}

  schema "outer_brain_memory_index_entries" do
    field(:tenant_ref, :string)
    field(:subject_ref, :string)
    field(:class, Ecto.Enum, values: [:working, :episodic])
    field(:content_digest, :string)
    field(:index_revision, :integer)
    field(:recorded_at, :utc_datetime_usec)
    field(:indexed_at, :utc_datetime_usec)
  end

  @fields ~w(
    memory_ref tenant_ref subject_ref class content_digest index_revision recorded_at indexed_at
  )a

  def changeset(schema, attrs) do
    schema
    |> cast(attrs, @fields)
    |> validate_required(@fields)
    |> validate_number(:index_revision, greater_than: 0)
    |> unique_constraint(:memory_ref)
  end
end
