defmodule Stix.V21.File.AlternateDataStream do
  @moduledoc "An NTFS alternate data stream (section 6.7.3.2)."

  use Stix.V21.Schema,
    required: [name: :string],
    optional: [hashes: :hashes, size: :non_negative_integer]
end
