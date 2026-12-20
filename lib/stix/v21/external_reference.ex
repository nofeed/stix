defmodule Stix.V21.ExternalReference do
  @moduledoc """
  A pointer to information outside STIX (section 2.5).

      iex> Stix.V21.ExternalReference.new!(source_name: "capec", external_id: "CAPEC-163").external_id
      "CAPEC-163"
  """

  alias Stix.Error

  use Stix.V21.Schema,
    required: [source_name: :string],
    optional: [description: :string, url: :url, hashes: :hashes, external_id: :string]

  @impl true
  def validate(%__MODULE__{description: nil, url: nil, external_id: nil}),
    do: Error.new({:any_of, ["description", "url", "external_id"]})

  def validate(%__MODULE__{}), do: :ok

  @doc false
  # Every reference with the given source name needs an id in that source's format.
  @spec check_ids([t()] | nil, String.t(), (String.t() | nil -> boolean()), Error.expected()) ::
          :ok | {:error, Error.t()}
  def check_ids(references, source, valid?, expected) do
    invalid? = &(&1.source_name == source and not valid?.(&1.external_id))

    case Enum.find_index(references || [], invalid?) do
      nil -> :ok
      index -> Error.new({:expected, expected}, ["external_references", index, "external_id"])
    end
  end
end
