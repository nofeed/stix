defmodule Stix.Gadget do
  @moduledoc false
  # A new object type needs only a module like this one.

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
      hashes: :hashes,
      phase: {:struct, Stix.V21.KillChainPhase}
    ]
end
