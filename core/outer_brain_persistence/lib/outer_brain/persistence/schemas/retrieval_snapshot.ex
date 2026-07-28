defmodule OuterBrain.Persistence.Schemas.RetrievalSnapshot do
  @moduledoc false

  use Ecto.Schema

  import Ecto.Changeset

  @primary_key {:snapshot_ref, :string, autogenerate: false}

  schema "outer_brain_retrieval_snapshots" do
    field(:tenant_ref, :string)
    field(:subject_ref, :string)
    field(:query_digest, :string)
    field(:request_digest, :string)
    field(:memory_refs, {:array, :string})
    field(:index_revision, :integer)
    field(:created_at, :utc_datetime_usec)
    field(:snapshot_digest, :string)

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @fields ~w(
    snapshot_ref tenant_ref subject_ref query_digest request_digest memory_refs index_revision
    created_at snapshot_digest
  )a

  def changeset(schema, attrs) do
    schema
    |> cast(attrs, @fields)
    |> validate_required(@fields)
    |> validate_number(:index_revision, greater_than: 0)
    |> unique_constraint(:snapshot_ref)
    |> unique_constraint([:tenant_ref, :subject_ref, :snapshot_ref],
      name: :outer_brain_retrieval_snapshots_scoped_ref_idx
    )
  end
end
