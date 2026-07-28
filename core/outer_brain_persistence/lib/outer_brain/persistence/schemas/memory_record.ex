defmodule OuterBrain.Persistence.Schemas.MemoryRecord do
  @moduledoc false

  use Ecto.Schema

  import Ecto.Changeset

  @primary_key {:memory_ref, :string, autogenerate: false}

  schema "outer_brain_memory_records" do
    field(:tenant_ref, :string)
    field(:subject_ref, :string)
    field(:class, Ecto.Enum, values: [:working, :episodic])
    field(:content_artifact_ref, :string)
    field(:content_digest, :string)
    field(:provenance, :map)
    field(:recorded_at, :utc_datetime_usec)
    field(:supersedes_ref, :string)
    field(:index_revision, :integer)
    field(:record_digest, :string)

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @required_fields ~w(
    memory_ref tenant_ref subject_ref class content_artifact_ref content_digest provenance
    recorded_at index_revision record_digest
  )a

  def changeset(schema, attrs) do
    schema
    |> cast(attrs, @required_fields ++ [:supersedes_ref])
    |> validate_required(@required_fields)
    |> validate_number(:index_revision, greater_than: 0)
    |> unique_constraint(:memory_ref)
    |> unique_constraint([:tenant_ref, :subject_ref, :memory_ref],
      name: :outer_brain_memory_records_scoped_ref_idx
    )
  end
end
