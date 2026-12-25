# Decodes every fixture and writes what this library encodes into a directory,
# so that the official validator can check it:
#
#     mix run scripts/reencode_fixtures.exs /tmp/stix
#     stix2_validator --version 2.1 /tmp/stix/*.json
[output] = System.argv()
File.mkdir_p!(output)

for path <- Path.wildcard("test/fixtures/{oasis,oasis-common}/*.json") do
  json = path |> File.read!() |> Stix.decode!() |> Stix.encode!()
  File.write!(Path.join(output, Path.basename(path)), json)
end

for name <- ["spec-examples.json", "spec-markings.json", "spec-observables.json"] do
  examples = Path.join("test/fixtures", name) |> File.read!() |> JSON.decode!()
  bundle = Stix.V21.Bundle.new!(objects: Enum.map(examples, &Stix.V21.decode!/1))
  File.write!(Path.join(output, name), Stix.encode!(bundle))
end

# Patterns with parentheses at both levels and with ISSUBSET, as feeds write
# them and as `Stix.Pattern.encode/1` writes them, in indicators that `parse/1`
# reads.
ip = &{:compare, {"ipv4-addr", ["value"]}, :eq, &1}
[a, b, c] = Enum.map(~w(198.51.100.1 198.51.100.2 198.51.100.3), ip)

patterns = [
  "[ipv4-addr:value = '8.8.8.8'] OR ([ipv4-addr:value = '8.8.8.8'] AND [file:name = 'a'])",
  "[(file:name = 'a' OR file:name = 'b') AND file:parent_directory_ref.path = 'c']",
  Stix.Pattern.encode({:and, {:or, {:observation, a}, {:observation, b}}, {:observation, c}}),
  Stix.Pattern.encode({:observation, {:and, a, {:or, b, {:and, b, c}}}}),
  Stix.Pattern.encode(
    {:or, {:observation, {:compare, {"ipv4-addr", ["value"]}, :issubset, "198.51.100.0/24"}},
     {:observation, {:compare, {"ipv6-addr", ["value"]}, :issubset, "2001:db8::/32"}}}
  ),
  "[ipv4-addr:value ISSUBSET '198.51.100.0/24' AND (ipv4-addr:value = '198.51.100.7')]"
]

indicators =
  for pattern <- patterns do
    {:ok, _parsed} = Stix.Pattern.parse(pattern)
    Stix.V21.Indicator.new!(
      name: "Pattern",
      description: "A pattern that Stix.Pattern.parse/1 reads",
      pattern: pattern,
      pattern_type: "stix",
      valid_from: "2016-01-01T00:00:00Z"
    )
  end

File.write!(Path.join(output, "patterns.json"), Stix.encode!(Stix.V21.Bundle.new!(objects: indicators)))
