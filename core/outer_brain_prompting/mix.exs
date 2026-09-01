if bootstrap = System.get_env("MIX_WORKSPACE_OPS_BOOTSTRAP"), do: Code.require_file(bootstrap)

defmodule OuterBrain.Prompting.MixProject do
  use Mix.Project

  @repo_root Path.expand("../..", __DIR__)

  def project do
    [
      app: :outer_brain_prompting,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      docs: docs(),
      dialyzer: dialyzer(),
      name: "OuterBrain Prompting",
      description: "Prompt packs, strategy profiles, and manifest gating for OuterBrain"
    ]
  end

  def application do
    [
      extra_applications: [:logger],
      mod: {OuterBrain.Prompting.Application, []}
    ]
  end

  def cli do
    [preferred_envs: [dialyzer: :test]]
  end

  defp deps do
    [
      workspace_dep({:ground_plane_contracts, "~> 0.1.0"}),
      {:outer_brain_context_abi, path: "../context_abi"},
      {:outer_brain_contracts, path: "../outer_brain_contracts"},
      {:outer_brain_core, path: "../outer_brain_core"},
      {:outer_brain_journal, path: "../outer_brain_journal"},
      {:outer_brain_token_meter, path: "../token_meter"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40.1", only: :dev, runtime: false}
    ]
  end

  defp workspace_dep(committed) do
    if function_exported?(MixWorkspaceOpsBootstrap, :dep, 2),
      do: apply(MixWorkspaceOpsBootstrap, :dep, [committed, @repo_root]),
      else: committed
  end

  defp docs do
    [main: "readme", extras: ["README.md"]]
  end

  defp dialyzer do
    [plt_add_deps: :apps_direct]
  end
end
