Code.require_file("../../../core/outer_brain_persistence/test_support/bounded_await.ex", __DIR__)

Code.require_file(
  "../../../core/outer_brain_persistence/test_support/postgres_container.ex",
  __DIR__
)

Code.require_file("../../../core/outer_brain_persistence/test_support/canonical_repo.ex", __DIR__)

ExUnit.start()
