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
