defmodule Stix.V21.ObjectTest do
  use ExUnit.Case, async: true

  alias Stix.Error
  alias Stix.V21.KillChainPhase

  # Defined while the test runs: a new type needs only its module to get
  # validation, encoding and versioning.
  test "a new object type only needs its own module" do
    defmodule Gadget do
      use Stix.V21.Object,
        type: "x-acme-gadget",
        required: [
          size: {:integer, 1..10},
          target_ref: {:identifier, {:except, ["file"]}}
        ],
        optional: [
          seen: :timestamp,
          active: :boolean,
          kind: {:open_vocab, "malware-type-ov"},
          phases: {:list, {:struct, Stix.V21.KillChainPhase}},
          hashes: :hashes
        ]
    end

    ref = Stix.Identifier.generate("tool")
    phase = KillChainPhase.new!(kill_chain_name: "foo", phase_name: "bar")

    assert {:ok, gadget} = Gadget.new(size: 3, target_ref: ref, active: true, phases: [phase])
    assert "x-acme-gadget--" <> _ = gadget.id
    assert {:ok, ^gadget} = gadget |> Stix.encode!() |> JSON.decode!() |> Gadget.decode()

    assert {:error, %Error{reason: :required, path: ["size"]}} = Gadget.new(target_ref: ref)
    assert {:error, %Error{path: ["size"]}} = Gadget.new(size: 11, target_ref: ref)

    assert {:error, %Error{path: ["target_ref"]}} =
             Gadget.new(size: 1, target_ref: Stix.Identifier.generate("file"))

    assert {:ok, bigger} = Stix.new_version(gadget, size: 4)
    assert Stix.compare_versions!(bigger, gadget) == :gt
    assert_raise ArgumentError, ~r/:size/, fn -> struct!(Gadget, target_ref: ref) end
  end
end
