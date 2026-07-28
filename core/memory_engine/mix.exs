defmodule OuterBrain.MemoryEngine.MixProject do
  use Mix.Project

  def project do
    [
      app: :outer_brain_memory_engine,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      docs: [main: "readme", extras: ["README.md"]],
      dialyzer: [plt_add_deps: :apps_tree],
      name: "OuterBrain Memory Engine",
      description: "Durable working and episodic memory facade"
    ]
  end

  def application do
    [
      extra_applications: [
        :logger,
        :outer_brain_memory_contracts,
        :outer_brain_persistence
      ]
    ]
  end

  def cli do
    [preferred_envs: [ci: :test]]
  end

  defp deps do
    [
      {:outer_brain_memory_contracts, path: "../memory_contracts"},
      {:outer_brain_persistence, path: "../outer_brain_persistence"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40.1", only: :dev, runtime: false}
    ]
  end
end
