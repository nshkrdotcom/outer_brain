defmodule OuterBrain.Persistence.Repo.Migrations.AddDemandedMemoryRecords do
  use Ecto.Migration

  def up do
    create table(:outer_brain_memory_index_revisions, primary_key: false) do
      add(:tenant_ref, :string, primary_key: true)
      add(:subject_ref, :string, primary_key: true)
      add(:revision, :bigint, null: false, default: 0)

      timestamps(type: :utc_datetime_usec)
    end

    create(
      constraint(:outer_brain_memory_index_revisions, :memory_index_revision_non_negative,
        check: "revision >= 0"
      )
    )

    create table(:outer_brain_memory_records, primary_key: false) do
      add(:memory_ref, :string, primary_key: true)
      add(:tenant_ref, :string, null: false)
      add(:subject_ref, :string, null: false)
      add(:class, :string, null: false)
      add(:content_artifact_ref, :string, null: false)
      add(:content_digest, :string, null: false)
      add(:provenance, :map, null: false)
      add(:recorded_at, :utc_datetime_usec, null: false)
      add(:supersedes_ref, :string)
      add(:index_revision, :bigint, null: false)
      add(:record_digest, :string, null: false)

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create(
      unique_index(
        :outer_brain_memory_records,
        [:tenant_ref, :subject_ref, :memory_ref],
        name: :outer_brain_memory_records_scoped_ref_idx
      )
    )

    create(
      index(
        :outer_brain_memory_records,
        [:tenant_ref, :subject_ref, :class, :recorded_at, :memory_ref],
        name: :outer_brain_memory_records_retrieval_idx
      )
    )

    create(
      constraint(:outer_brain_memory_records, :memory_record_class_valid,
        check: "class IN ('working', 'episodic')"
      )
    )

    create(
      constraint(:outer_brain_memory_records, :memory_record_index_revision_positive,
        check: "index_revision > 0"
      )
    )

    execute("""
    CREATE FUNCTION outer_brain_reject_memory_record_mutation()
    RETURNS trigger AS $$
    BEGIN
      RAISE EXCEPTION 'outer_brain memory records are immutable';
    END;
    $$ LANGUAGE plpgsql
    """)

    execute("""
    CREATE TRIGGER outer_brain_memory_records_immutable
    BEFORE UPDATE OR DELETE ON outer_brain_memory_records
    FOR EACH ROW EXECUTE FUNCTION outer_brain_reject_memory_record_mutation()
    """)

    create table(:outer_brain_memory_tombstones, primary_key: false) do
      add(:tombstone_ref, :string, primary_key: true)
      add(:tenant_ref, :string, null: false)
      add(:subject_ref, :string, null: false)

      add(
        :memory_ref,
        references(:outer_brain_memory_records,
          column: :memory_ref,
          type: :string,
          on_delete: :restrict
        ),
        null: false
      )

      add(:reason, :string, null: false)
      add(:authority_ref, :string, null: false)
      add(:trace_ref, :string, null: false)
      add(:deleted_at, :utc_datetime_usec, null: false)
      add(:tombstone_digest, :string, null: false)

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create(
      unique_index(
        :outer_brain_memory_tombstones,
        [:tenant_ref, :subject_ref, :memory_ref],
        name: :outer_brain_memory_tombstones_scoped_memory_idx
      )
    )

    create(
      constraint(:outer_brain_memory_tombstones, :memory_tombstone_reason_valid,
        check:
          "reason IN ('operator_deleted', 'retention_expired', 'superseded', 'tenant_revoked')"
      )
    )

    execute("""
    CREATE FUNCTION outer_brain_reject_memory_tombstone_mutation()
    RETURNS trigger AS $$
    BEGIN
      RAISE EXCEPTION 'outer_brain memory tombstones are immutable';
    END;
    $$ LANGUAGE plpgsql
    """)

    execute("""
    CREATE TRIGGER outer_brain_memory_tombstones_immutable
    BEFORE UPDATE OR DELETE ON outer_brain_memory_tombstones
    FOR EACH ROW EXECUTE FUNCTION outer_brain_reject_memory_tombstone_mutation()
    """)

    create table(:outer_brain_memory_index_entries, primary_key: false) do
      add(:memory_ref, :string, primary_key: true)
      add(:tenant_ref, :string, null: false)
      add(:subject_ref, :string, null: false)
      add(:class, :string, null: false)
      add(:content_digest, :string, null: false)
      add(:index_revision, :bigint, null: false)
      add(:recorded_at, :utc_datetime_usec, null: false)
      add(:indexed_at, :utc_datetime_usec, null: false)
    end

    create(
      index(
        :outer_brain_memory_index_entries,
        [:tenant_ref, :subject_ref, :class, :recorded_at, :memory_ref],
        name: :outer_brain_memory_active_lookup_idx
      )
    )

    create(
      constraint(:outer_brain_memory_index_entries, :memory_index_entry_class_valid,
        check: "class IN ('working', 'episodic')"
      )
    )

    create(
      constraint(:outer_brain_memory_index_entries, :memory_index_entry_revision_positive,
        check: "index_revision > 0"
      )
    )

    create table(:outer_brain_retrieval_snapshots, primary_key: false) do
      add(:snapshot_ref, :string, primary_key: true)
      add(:tenant_ref, :string, null: false)
      add(:subject_ref, :string, null: false)
      add(:query_digest, :string, null: false)
      add(:request_digest, :string, null: false)
      add(:memory_refs, {:array, :string}, null: false)
      add(:index_revision, :bigint, null: false)
      add(:created_at, :utc_datetime_usec, null: false)
      add(:snapshot_digest, :string, null: false)

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create(
      unique_index(
        :outer_brain_retrieval_snapshots,
        [:tenant_ref, :subject_ref, :snapshot_ref],
        name: :outer_brain_retrieval_snapshots_scoped_ref_idx
      )
    )

    create(
      index(
        :outer_brain_retrieval_snapshots,
        [:tenant_ref, :subject_ref, :created_at],
        name: :outer_brain_retrieval_snapshots_created_idx
      )
    )

    create(
      constraint(:outer_brain_retrieval_snapshots, :retrieval_snapshot_revision_positive,
        check: "index_revision > 0"
      )
    )

    execute("""
    CREATE FUNCTION outer_brain_reject_retrieval_snapshot_mutation()
    RETURNS trigger AS $$
    BEGIN
      RAISE EXCEPTION 'outer_brain retrieval snapshots are immutable';
    END;
    $$ LANGUAGE plpgsql
    """)

    execute("""
    CREATE TRIGGER outer_brain_retrieval_snapshots_immutable
    BEFORE UPDATE OR DELETE ON outer_brain_retrieval_snapshots
    FOR EACH ROW EXECUTE FUNCTION outer_brain_reject_retrieval_snapshot_mutation()
    """)
  end

  def down do
    execute(
      "DROP TRIGGER outer_brain_retrieval_snapshots_immutable ON outer_brain_retrieval_snapshots"
    )

    execute("DROP FUNCTION outer_brain_reject_retrieval_snapshot_mutation()")
    drop(table(:outer_brain_retrieval_snapshots))

    drop(table(:outer_brain_memory_index_entries))

    execute(
      "DROP TRIGGER outer_brain_memory_tombstones_immutable ON outer_brain_memory_tombstones"
    )

    execute("DROP FUNCTION outer_brain_reject_memory_tombstone_mutation()")
    drop(table(:outer_brain_memory_tombstones))

    execute("DROP TRIGGER outer_brain_memory_records_immutable ON outer_brain_memory_records")
    execute("DROP FUNCTION outer_brain_reject_memory_record_mutation()")
    drop(table(:outer_brain_memory_records))
    drop(table(:outer_brain_memory_index_revisions))
  end
end
