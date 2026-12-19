defmodule Stix.V21.Report do
  @moduledoc """
  A collection of threat intelligence on one or more topics (section 4.16).

  `object_refs` can refer to any STIX Object, which a bundle is not.

      iex> {:ok, report} =
      ...>   Stix.V21.Report.new(
      ...>     name: "The Black Vine Cyberespionage Group",
      ...>     published: ~U[2016-01-20 17:00:00.000Z],
      ...>     object_refs: ["campaign--83422c77-904c-4dc1-aff5-5c38f3a2c55c"]
      ...>   )
      iex> to_string(report.published)
      "2016-01-20T17:00:00.000Z"
  """

  use Stix.V21.Object,
    type: "report",
    required: [
      name: :string,
      published: :timestamp,
      object_refs: {:list, {:identifier, {:except, ["bundle"]}}}
    ],
    optional: [description: :string, report_types: {:list, {:open_vocab, "report-type-ov"}}]
end
