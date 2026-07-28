defmodule OuterBrain.MemoryEngineTest do
  use ExUnit.Case, async: true

  alias OuterBrain.MemoryEngine

  test "production posture is durable, bounded, and has no memory fallback" do
    assert %{
             canonical_owner: OuterBrain.Persistence.Store,
             persistence: :postgres,
             supported_classes: [:working, :episodic],
             immutable_retrieval_snapshots?: true,
             index_authoritative?: false,
             memory_fallback?: false
           } = MemoryEngine.posture()

    refute function_exported?(MemoryEngine, :new, 0)
    refute function_exported?(MemoryEngine, :write, 4)
    refute function_exported?(MemoryEngine, :query, 2)
    refute function_exported?(MemoryEngine, :evict, 3)
    refute function_exported?(MemoryEngine, :project, 2)
    refute function_exported?(MemoryEngine, :redact, 2)
  end

  test "retrieval refuses a request without a stable snapshot identity before dispatch" do
    assert {:error, {:missing_required_option, :snapshot_ref}} =
             MemoryEngine.retrieve(
               "subject://a",
               digest("query"),
               tenant_id: "tenant://a"
             )
  end

  test "candidate promotion and rollback remain bounded ref-only operations" do
    assert {:ok, candidate} = MemoryEngine.candidate_from_evidence(candidate_attrs())

    assert {:error, :memory_candidate_eval_gate_required} =
             MemoryEngine.promote_candidate(candidate, %{
               promotion_ref: "memory-promotion://a",
               citadel_authority_ref: "authority://citadel/promotion/a",
               eval_evidence_refs: []
             })

    assert {:ok, promoted} =
             MemoryEngine.promote_candidate(candidate, %{
               promotion_ref: "memory-promotion://a",
               citadel_authority_ref: "authority://citadel/promotion/a",
               eval_evidence_refs: ["eval://memory/a"]
             })

    assert promoted.status == :promoted

    assert {:ok, rolled_back} =
             MemoryEngine.rollback_candidate(promoted, %{
               rollback_ref: "memory-rollback://a",
               citadel_authority_ref: "authority://citadel/rollback/a"
             })

    assert rolled_back.status == :rolled_back
  end

  defp candidate_attrs do
    %{
      candidate_ref: "memory-candidate://a",
      tenant_ref: "tenant://a",
      memory_ref: %{
        memory_id: "memory://a",
        scope_key: scope(),
        tier: :working,
        revision: 1,
        tenant_ref: "tenant://a"
      },
      evidence_ref: %{
        memory_id: "memory://a",
        evidence_hash: digest("evidence"),
        evidence_owner_ref: "owner://outer-brain/memory",
        release_manifest_ref: "release://nshkr/p05",
        redaction_policy_ref: "redaction-policy://nshkr/p05"
      },
      eval_evidence_refs: ["eval://memory/a"],
      authority_ref: "authority://citadel/memory/a",
      trace_ref: "trace://a",
      redaction_policy_ref: "redaction-policy://nshkr/p05",
      status: :candidate
    }
  end

  defp scope do
    %{
      tenant_ref: "tenant://a",
      installation_ref: "installation://a",
      subject_ref: "subject://a",
      run_ref: "run://a",
      agent_ref: "agent://a",
      skill_ref: "skill://a"
    }
  end

  defp digest(value) do
    "sha256:" <> (:crypto.hash(:sha256, value) |> Base.encode16(case: :lower))
  end
end
