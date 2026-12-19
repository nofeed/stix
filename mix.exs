defmodule Stix.MixProject do
  use Mix.Project

  @source_url "https://github.com/nofeed/stix"

  def project do
    [
      app: :stix,
      version: "0.1.0",
      elixir: "~> 1.20",
      description: "STIX 2.1 (Structured Threat Information Expression) for Elixir",
      # Tests define object types, which consolidated protocols would ignore.
      consolidate_protocols: Mix.env() != :test,
      start_permanent: Mix.env() == :prod,
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      package: package(),
      source_url: @source_url,
      docs: [main: "readme", extras: ["README.md", "SPEC_NOTES.md", "CHANGELOG.md", "LICENSE"]],
      dialyzer: [plt_local_path: "priv/plts"]
    ]
  end

  def application, do: [extra_applications: [:crypto]]

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  # `files` is explicit because Hex would otherwise include the PLTs in `priv`.
  defp package do
    [
      licenses: ["Apache-2.0"],
      links: %{"GitHub" => @source_url},
      files: ~w(lib .formatter.exs mix.exs README.md SPEC_NOTES.md CHANGELOG.md LICENSE)
    ]
  end

  defp deps do
    [
      {:stream_data, "~> 1.4", only: [:dev, :test]},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40", only: :dev, runtime: false}
    ]
  end
end
