defmodule OuterBrain.Examples.ConsoleChatTest do
  use ExUnit.Case, async: false

  alias OuterBrain.Examples.ConsoleChat
  alias OuterBrain.Persistence.{CanonicalRepoTestSupport, Repo}

  setup_all do
    support = CanonicalRepoTestSupport.start!("outer_brain_console_chat")
    on_exit(fn -> CanonicalRepoTestSupport.stop!(support) end)

    {:ok, repo: Repo}
  end

  setup %{repo: repo} do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(repo)
    :ok
  end

  test "console chat example proves the semantic-session happy path" do
    assert %{
             lease_holder: "console_host",
             manifest_id: "manifest_console",
             publication_phase: :provisional
           } =
             ConsoleChat.run_demo()
  end
end
