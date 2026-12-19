# Decodes every fixture and writes what this library encodes into a directory,
# so that the official validator can check it:
#
#     mix run scripts/reencode_fixtures.exs /tmp/stix
#     stix2_validator --version 2.1 /tmp/stix/*.json
[output] = System.argv()
File.mkdir_p!(output)

for path <- Path.wildcard("test/fixtures/oasis/*.json") do
  json = path |> File.read!() |> Stix.decode!() |> Stix.encode!()
  File.write!(Path.join(output, Path.basename(path)), json)
end

examples = "test/fixtures/spec-examples.json" |> File.read!() |> JSON.decode!()
bundle = Stix.V21.Bundle.new!(objects: Enum.map(examples, &Stix.V21.decode!/1))
File.write!(Path.join(output, "spec-examples.json"), Stix.encode!(bundle))
