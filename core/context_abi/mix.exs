defmodule OuterBrain.ContextABI.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/nshkrdotcom/outer_brain"

  def project do
    [
      app: :outer_brain_context_abi,
      version: @version,
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      docs: [
        main: "readme",
        source_ref: "v#{@version}",
        extras: ["README.md", "CHANGELOG.md", "LICENSE"]
      ],
      dialyzer: [plt_add_deps: :apps_direct],
      package: package(),
      source_url: @source_url,
      homepage_url: @source_url,
      name: "OuterBrain Context ABI",
      description: "Ref-only context packet contracts and deterministic Context ABI compiler"
    ]
  end

  def application do
    [extra_applications: [:crypto, :logger]]
  end

  def cli do
    [preferred_envs: [ci: :test]]
  end

  defp deps do
    [
      ground_plane_contracts_dep(),
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40.1", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      name: "outer_brain_context_abi",
      licenses: ["MIT"],
      maintainers: ["nshkrdotcom"],
      links: %{
        "Changelog" => "#{@source_url}/blob/main/core/context_abi/CHANGELOG.md",
        "GitHub" => @source_url
      },
      files: ["lib", "mix.exs", "README.md", "CHANGELOG.md", "LICENSE"]
    ]
  end

  defp ground_plane_contracts_dep do
    source_path = Path.expand("../../../ground_plane/core/ground_plane_contracts", __DIR__)

    if source_checkout?() and not package_task?() do
      {:ground_plane_contracts, path: source_path}
    else
      {:ground_plane_contracts, "~> 0.1.0"}
    end
  end

  defp source_checkout? do
    File.dir?(Path.expand("../../../ground_plane/core/ground_plane_contracts", __DIR__)) and
      "deps" not in Path.split(__DIR__)
  end

  defp package_task? do
    System.argv()
    |> Enum.map(&String.trim_leading(&1, "-"))
    |> Enum.any?(&(&1 in ["hex.build", "hex.publish"]))
  end
end
