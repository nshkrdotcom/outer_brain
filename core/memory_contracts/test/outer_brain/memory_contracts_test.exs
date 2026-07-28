defmodule OuterBrain.MemoryContractsTest do
  use ExUnit.Case, async: true

  alias OuterBrain.MemoryContracts

  test "write intents require tenant, authority, installation, idempotency, trace, redaction, and budget refs" do
    attrs = valid_write_intent()

    assert {:ok, intent} = MemoryContracts.write_intent(attrs)
    assert intent.tenant_ref == "tenant://a"

    for field <- [:tenant_ref, :authority_ref, :installation_ref, :idempotency_key, :trace_ref] do
      assert {:error, {:missing_required_ref, ^field}} =
               attrs
               |> Map.delete(field)
               |> MemoryContracts.write_intent()
    end
  end

  test "memory refs and evidence refs reject raw bodies" do
    assert {:error, {:raw_memory_body_forbidden, :body}} =
             valid_memory_ref()
             |> Map.put(:body, "raw")
             |> MemoryContracts.memory_ref()

    assert {:error, {:raw_memory_body_forbidden, "payload"}} =
             valid_evidence_ref()
             |> Map.put("payload", "raw")
             |> MemoryContracts.evidence_ref()
  end

  test "scope keys are bounded to declared refs" do
    assert {:ok, scope} = MemoryContracts.scope_key(valid_scope())
    assert scope.skill_ref == "skill://a"

    assert {:error, {:invalid_scope_ref, :run_ref}} =
             valid_scope()
             |> Map.put(:run_ref, :not_a_ref)
             |> MemoryContracts.scope_key()
  end

  test "memory refs require known tiers and positive revisions" do
    assert {:ok, ref} = MemoryContracts.memory_ref(valid_memory_ref())
    assert ref.tier == :episodic
    assert ref.revision == 1

    assert {:error, {:invalid_field, :tier}} =
             valid_memory_ref()
             |> Map.put(:tier, :archive)
             |> MemoryContracts.memory_ref()

    assert {:error, {:invalid_field, :revision}} =
             valid_memory_ref()
             |> Map.put(:revision, 0)
             |> MemoryContracts.memory_ref()
  end

  test "evidence refs require evidence owner, release manifest, and redaction refs" do
    assert {:ok, evidence_ref} = MemoryContracts.evidence_ref(valid_evidence_ref())
    assert evidence_ref.evidence_owner_ref == "owner://memory"

    for field <- [
          :evidence_hash,
          :evidence_owner_ref,
          :release_manifest_ref,
          :redaction_policy_ref
        ] do
      assert {:error, {:missing_field, ^field}} =
               valid_evidence_ref()
               |> Map.delete(field)
               |> MemoryContracts.evidence_ref()
    end
  end

  test "redaction levels, access reasons, and budget decisions use bounded vocabularies" do
    assert {:ok, _policy} = MemoryContracts.redaction_policy(:hash_only)

    assert {:ok, policy} =
             MemoryContracts.redaction_policy(%{
               level: :no_export,
               redaction_policy_ref: "policy://no-export"
             })

    assert policy.level == :no_export
    assert {:error, :invalid_memory_redaction_policy} = MemoryContracts.redaction_policy(:mask)

    assert {:ok, _reason} = MemoryContracts.access_reason(:hive_handoff)
    assert {:ok, mapped_reason} = MemoryContracts.access_reason(%{reason: :audit_recovery})
    assert mapped_reason.reason == :audit_recovery
    assert {:error, :unknown_memory_access_reason} = MemoryContracts.access_reason(:free_form)

    assert {:ok, _decision} =
             MemoryContracts.budget_decision(%{
               budget_ref: "budget://a",
               decision: :deny_exhausted,
               reason: :cumulative_overflow,
               requested_units: 10,
               granted_units: 0,
               residual_units: 0
             })

    assert {:error, :missing_budget_denial_reason} =
             MemoryContracts.budget_decision(%{
               budget_ref: "budget://a",
               decision: :deny_policy,
               requested_units: 10,
               granted_units: 0,
               residual_units: 0
             })
  end

  test "context budget refs require identity and trace refs" do
    assert {:ok, budget_ref} = MemoryContracts.budget_ref(valid_budget_ref())
    assert budget_ref.trace_ref == "trace://a"

    for field <- [:budget_ref, :tenant_ref, :authority_ref, :installation_ref, :trace_ref] do
      assert {:error, {:missing_field, ^field}} =
               valid_budget_ref()
               |> Map.delete(field)
               |> MemoryContracts.budget_ref()
    end
  end

  test "query intents reject raw query bodies and missing max results" do
    assert {:ok, intent} = MemoryContracts.query_intent(valid_query_intent())
    assert intent.max_results == 3

    assert {:error, {:raw_memory_body_forbidden, :content}} =
             valid_query_intent()
             |> Map.put(:content, "raw query")
             |> MemoryContracts.query_intent()

    assert {:error, {:invalid_field, :max_results}} =
             valid_query_intent()
             |> Map.put(:max_results, 0)
             |> MemoryContracts.query_intent()
  end

  test "memory candidates are ref-only and require bounded eval evidence" do
    assert {:ok, candidate} = MemoryContracts.memory_candidate(valid_memory_candidate())

    assert candidate.status == :candidate
    assert candidate.memory_ref.memory_id == "mem-1"
    assert candidate.evidence_ref.memory_id == "mem-1"
    assert candidate.eval_evidence_refs == ["eval://memory/a"]

    assert {:error, {:missing_candidate_ref, :eval_evidence_refs}} =
             valid_memory_candidate()
             |> Map.put(:eval_evidence_refs, [])
             |> MemoryContracts.memory_candidate()

    assert {:error, {:raw_memory_body_forbidden, :memory_body}} =
             valid_memory_candidate()
             |> Map.put(:memory_body, "raw")
             |> MemoryContracts.memory_candidate()
  end

  test "candidate status vocabulary distinguishes candidate, promoted, and rolled back" do
    assert MemoryContracts.memory_candidate_statuses() == [:candidate, :promoted, :rolled_back]

    assert {:error, {:invalid_candidate_status, :unknown}} =
             valid_memory_candidate()
             |> Map.put(:status, :unknown)
             |> MemoryContracts.memory_candidate()
  end

  test "durable records admit only demanded classes and preserve bounded provenance" do
    assert MemoryContracts.durable_memory_classes() == [:working, :episodic]
    assert {:ok, record} = MemoryContracts.memory_record(valid_durable_record())

    assert record.class == :working
    assert record.provenance.source_ref == "source://synapse/turn-1"
    assert record.provenance.causal_parent_refs == ["turn://synapse/1"]

    assert {:error, {:invalid_field, :class}} =
             valid_durable_record()
             |> Map.put(:class, :semantic)
             |> MemoryContracts.memory_record()

    assert {:error, {:raw_memory_body_forbidden, :body}} =
             valid_durable_record()
             |> Map.put(:body, "must remain in the artifact")
             |> MemoryContracts.memory_record()
  end

  test "retrieval snapshots and deletion facts are exact ref-only contracts" do
    assert {:ok, snapshot} =
             MemoryContracts.retrieval_snapshot(%{
               snapshot_ref: "memory-snapshot://synapse/turn-1",
               tenant_ref: "tenant://a",
               subject_ref: "subject://a",
               query_digest: digest("2"),
               memory_refs: ["memory://working/a", "memory://episodic/a"],
               index_revision: 3,
               created_at: ~U[2026-07-28 12:00:00Z]
             })

    assert snapshot.memory_refs == ["memory://working/a", "memory://episodic/a"]

    assert {:error, {:invalid_field, :memory_refs}} =
             snapshot
             |> Map.from_struct()
             |> Map.put(:memory_refs, ["memory://working/a", "memory://working/a"])
             |> MemoryContracts.retrieval_snapshot()

    assert {:ok, tombstone} =
             MemoryContracts.memory_tombstone(%{
               tombstone_ref: "memory-tombstone://working/a",
               tenant_ref: "tenant://a",
               subject_ref: "subject://a",
               memory_ref: "memory://working/a",
               reason: :operator_deleted,
               authority_ref: "authority://citadel/delete/a",
               trace_ref: "trace://delete/a",
               deleted_at: ~U[2026-07-28 12:01:00Z]
             })

    assert tombstone.reason == :operator_deleted
  end

  defp valid_write_intent do
    %{
      tenant_ref: "tenant://a",
      authority_ref: "authority://a",
      installation_ref: "installation://a",
      idempotency_key: "idem-1",
      trace_ref: "trace://a",
      scope_key: valid_scope(),
      content_class: "memory.note",
      content_hash: "sha256:abc",
      content_redacted_excerpt: "bounded",
      redaction_policy: %{level: :redacted_excerpt_only, redaction_policy_ref: "policy://redact"},
      ttl_class: "run",
      budget_ref: valid_budget_ref()
    }
  end

  defp valid_query_intent do
    %{
      tenant_ref: "tenant://a",
      authority_ref: "authority://a",
      installation_ref: "installation://a",
      idempotency_key: "idem-2",
      trace_ref: "trace://a",
      scope_key: valid_scope(),
      query_class: "semantic",
      query_text_hash: "sha256:def",
      query_redacted_excerpt: "bounded query",
      redaction_policy: %{level: :hash_only, redaction_policy_ref: "policy://hash"},
      max_results: 3,
      budget_ref: valid_budget_ref()
    }
  end

  defp valid_memory_ref do
    %{
      memory_id: "mem-1",
      scope_key: valid_scope(),
      tier: :episodic,
      revision: 1,
      tenant_ref: "tenant://a"
    }
  end

  defp valid_evidence_ref do
    %{
      memory_id: "mem-1",
      evidence_hash: "sha256:abc",
      evidence_owner_ref: "owner://memory",
      release_manifest_ref: "release://a",
      redaction_policy_ref: "policy://redact"
    }
  end

  defp valid_scope do
    %{
      tenant_ref: "tenant://a",
      installation_ref: "installation://a",
      subject_ref: "subject://a",
      run_ref: "run://a",
      agent_ref: "agent://a",
      skill_ref: "skill://a"
    }
  end

  defp valid_budget_ref do
    %{
      budget_ref: "budget://a",
      tenant_ref: "tenant://a",
      authority_ref: "authority://a",
      installation_ref: "installation://a",
      trace_ref: "trace://a"
    }
  end

  defp valid_memory_candidate do
    %{
      candidate_ref: "memory-candidate://tenant-a/a",
      tenant_ref: "tenant://a",
      memory_ref: valid_memory_ref(),
      evidence_ref: valid_evidence_ref(),
      eval_evidence_refs: ["eval://memory/a"],
      authority_ref: "authority://citadel/memory/a",
      trace_ref: "trace://a",
      redaction_policy_ref: "policy://redact",
      status: :candidate
    }
  end

  defp valid_durable_record do
    %{
      memory_ref: "memory://working/a",
      tenant_ref: "tenant://a",
      subject_ref: "subject://a",
      class: :working,
      content_artifact_ref: "artifact://memory/working/a",
      content_digest: digest("1"),
      provenance: %{
        source_ref: "source://synapse/turn-1",
        producer_ref: "producer://outer-brain",
        authority_ref: "authority://citadel/memory/a",
        trace_ref: "trace://memory/a",
        causal_parent_refs: ["turn://synapse/1"],
        recording_operation_ref: "operation://outer-brain/memory/write"
      },
      recorded_at: ~U[2026-07-28 11:59:00Z]
    }
  end

  defp digest(character), do: "sha256:" <> String.duplicate(character, 64)
end
