defmodule OuterBrain.Persistence.CanonicalRepoTestSupport do
  @moduledoc false

  alias Ecto.Adapters.SQL.Sandbox
  alias OuterBrain.Persistence.{PostgresContainer, Repo}

  @spec start!(String.t()) :: %{container: map(), repo: module()}
  def start!(label) when is_binary(label) do
    container = PostgresContainer.start!(label)
    {:ok, pid} = Repo.start_link(PostgresContainer.repo_config(container.port))
    Process.unlink(pid)

    PostgresContainer.run_migrations!(Repo)
    Sandbox.mode(Repo, :manual)

    %{container: container, repo: Repo}
  end

  @spec stop!(%{container: map(), repo: module()}) :: :ok
  def stop!(%{container: container, repo: repo}) do
    stop_repo(repo)
    PostgresContainer.stop!(container)
  end

  defp stop_repo(repo) do
    case Process.whereis(repo) do
      nil -> :ok
      pid -> GenServer.stop(pid)
    end
  end
end
