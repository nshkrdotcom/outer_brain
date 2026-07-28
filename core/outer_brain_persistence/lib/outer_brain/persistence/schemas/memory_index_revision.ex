defmodule OuterBrain.Persistence.Schemas.MemoryIndexRevision do
  @moduledoc false

  use Ecto.Schema

  import Ecto.Changeset

  @primary_key false

  schema "outer_brain_memory_index_revisions" do
    field(:tenant_ref, :string, primary_key: true)
    field(:subject_ref, :string, primary_key: true)
    field(:revision, :integer)

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(schema, attrs) do
    schema
    |> cast(attrs, [:tenant_ref, :subject_ref, :revision])
    |> validate_required([:tenant_ref, :subject_ref, :revision])
    |> validate_number(:revision, greater_than_or_equal_to: 0)
    |> unique_constraint([:tenant_ref, :subject_ref])
  end
end
