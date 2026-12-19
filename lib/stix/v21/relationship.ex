defmodule Stix.V21.Relationship do
  @moduledoc """
  A link between two domain or cyber-observable objects (section 5.1).

      iex> {:ok, relationship} =
      ...>   Stix.V21.Relationship.new(
      ...>     relationship_type: "indicates",
      ...>     source_ref: "indicator--8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f",
      ...>     target_ref: "malware--31b940d4-6f7f-459a-80ea-9c1f17b5891b"
      ...>   )
      iex> relationship.relationship_type
      "indicates"
  """

  alias Stix.V21.{ObjectTypes, Schema}

  use Stix.V21.Object,
    type: "relationship",
    required: [
      relationship_type: :relationship_type,
      source_ref: {:identifier, {:except, ObjectTypes.non_core()}},
      target_ref: {:identifier, {:except, ObjectTypes.non_core()}}
    ],
    optional: [description: :string, start_time: :timestamp, stop_time: :timestamp]

  @impl true
  def validate(%__MODULE__{} = relationship),
    do: Schema.strictly_after(relationship, :stop_time, :start_time)
end
