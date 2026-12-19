defmodule Stix.V21.ExternalReference do
  @moduledoc """
  A pointer to information outside STIX (section 2.5).

      iex> Stix.V21.ExternalReference.new!(source_name: "capec", external_id: "CAPEC-163").external_id
      "CAPEC-163"
  """

  use Stix.V21.Schema,
    required: [source_name: :string],
    optional: [description: :string, url: :url, hashes: :hashes, external_id: :string]

  @impl true
  def validate(%__MODULE__{description: nil, url: nil, external_id: nil}),
    do: Stix.Error.new({:any_of, ["description", "url", "external_id"]})

  def validate(%__MODULE__{}), do: :ok
end
