defmodule OuterBrain.Persistence.Schemas.MemoryTombstone do
  @moduledoc false

  use Ecto.Schema

  import Ecto.Changeset

  @primary_key {:tombstone_ref, :string, autogenerate: false}

  schema "outer_brain_memory_tombstones" do
    field(:tenant_ref, :string)
    field(:subject_ref, :string)
    field(:memory_ref, :string)

    field(:reason, Ecto.Enum,
      values: [:operator_deleted, :retention_expired, :superseded, :tenant_revoked]
    )

    field(:authority_ref, :string)
    field(:trace_ref, :string)
    field(:deleted_at, :utc_datetime_usec)
    field(:tombstone_digest, :string)

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end

  @fields ~w(
    tombstone_ref tenant_ref subject_ref memory_ref reason authority_ref trace_ref deleted_at
    tombstone_digest
  )a

  def changeset(schema, attrs) do
    schema
    |> cast(attrs, @fields)
    |> validate_required(@fields)
    |> unique_constraint(:tombstone_ref)
    |> unique_constraint([:tenant_ref, :subject_ref, :memory_ref],
      name: :outer_brain_memory_tombstones_scoped_memory_idx
    )
    |> foreign_key_constraint(:memory_ref)
  end
end
