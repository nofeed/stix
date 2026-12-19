defmodule Stix.V21.Sighting do
  @moduledoc """
  The belief that something, such as an indicator or malware, was seen (section 5.2).

  An absent `summary` is `nil` and means `false`.

      iex> sighting =
      ...>   Stix.V21.Sighting.new!(
      ...>     sighting_of_ref: "indicator--8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f",
      ...>     count: 50
      ...>   )
      iex> sighting.count
      50
  """

  alias Stix.V21.{ObjectTypes, Schema}

  use Stix.V21.Object,
    type: "sighting",
    required: [
      sighting_of_ref:
        {:identifier, {:except, ObjectTypes.non_core() ++ ObjectTypes.observables()}}
    ],
    optional: [
      description: :string,
      first_seen: :timestamp,
      last_seen: :timestamp,
      count: {:integer, 0..999_999_999},
      observed_data_refs: {:list, {:identifier, {:only, ["observed-data"]}}},
      where_sighted_refs: {:list, {:identifier, {:only, ["identity", "location"]}}},
      summary: :boolean
    ]

  @impl true
  def validate(%__MODULE__{} = sighting), do: Schema.not_before(sighting, :last_seen, :first_seen)
end
