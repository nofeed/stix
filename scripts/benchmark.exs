# Prints how long a large bundle takes to decode, encode and list its
# non-suggested terms, next to plain JSON, and how long merging versions takes:
#
#     MIX_ENV=prod mix run scripts/benchmark.exs
#
# It has 20,000 indicators, every tenth with a granular marking, and 20,000
# relationships. The versions are 1,000 identities with 100 versions each,
# merged with half of them again. Each time is the median of five runs, after
# one to warm up.
count = 20_000
identity = Stix.Identifier.generate("identity")
marking = "marking-definition--613f2e26-407d-48c7-9eca-b8e91df99dc9"
granular = %{"marking_ref" => marking, "selectors" => ["description", "labels.[0]"]}

common = fn type ->
  %{
    "type" => type,
    "spec_version" => "2.1",
    "id" => Stix.Identifier.generate(type),
    "created" => "2016-04-06T20:03:48.000Z",
    "modified" => "2016-04-06T20:03:48.000Z",
    "created_by_ref" => identity,
    "object_marking_refs" => [marking]
  }
end

indicators =
  for n <- 1..count do
    indicator =
      Map.merge(common.("indicator"), %{
        "name" => "Indicator #{n}",
        "description" => "A file seen in campaign #{n}",
        "indicator_types" => ["malicious-activity"],
        "labels" => ["benchmark"],
        "pattern" => "[file:name = '#{n}.exe']",
        "pattern_type" => "stix",
        "valid_from" => "2016-01-01T00:00:00Z",
        "valid_until" => "2017-01-01T00:00:00Z",
        "external_references" => [
          %{"source_name" => "acme", "url" => "https://example.com/reports/#{n}"}
        ],
        "x_acme_score" => n
      })

    if rem(n, 10) == 0, do: Map.put(indicator, "granular_markings", [granular]), else: indicator
  end

relationships =
  for %{"id" => id} <- indicators do
    Map.merge(common.("relationship"), %{
      "relationship_type" => "indicates",
      "source_ref" => id,
      "target_ref" => Stix.Identifier.generate("malware")
    })
  end

bundle = %{
  "type" => "bundle",
  "id" => Stix.Identifier.generate("bundle"),
  "objects" => indicators ++ relationships
}

json = JSON.encode!(bundle)
object = Stix.decode!(json)

IO.puts("#{2 * count} objects, #{Float.round(byte_size(json) / 1.0e6, 1)} MB")

versions =
  for _ <- 1..1_000,
      first = Stix.V21.Identity.new!(name: "ACME", created: "2016-01-01T00:00:00.000Z"),
      n <- 1..100 do
    {:ok, modified} =
      Stix.Timestamp.parse("2016-01-01T00:00:01.#{String.pad_leading("#{n}", 3, "0")}Z")

    %{first | name: "ACME #{n}", modified: modified}
  end

again = Enum.take_every(versions, 2)

for {name, fun} <- [
      {"JSON.decode!/1", fn -> JSON.decode!(json) end},
      {"Stix.decode!/1", fn -> Stix.decode!(json) end},
      {"Stix.decode/2, partial", fn -> Stix.decode(json, mode: :partial) end},
      {"JSON.encode!/1", fn -> JSON.encode!(bundle) end},
      {"Stix.encode!/1", fn -> Stix.encode!(object) end},
      {"non_suggested/1", fn -> Stix.V21.Vocabulary.non_suggested(object) end},
      {"merge_versions/2", fn -> Stix.merge_versions(versions, again) end}
    ] do
  measure = fn ->
    # A new process for each run, so that none collects the garbage of another.
    fn -> fun |> :timer.tc() |> elem(0) end |> Task.async() |> Task.await(:infinity)
  end

  measure.()
  median = for(_ <- 1..5, do: measure.()) |> Enum.sort() |> Enum.at(2)
  IO.puts("#{String.pad_trailing(name, 24)}#{round(median / 1000)} ms")
end
