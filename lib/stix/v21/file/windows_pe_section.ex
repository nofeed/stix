defmodule Stix.V21.File.WindowsPESection do
  @moduledoc "A section of a Windows PE binary (section 6.7.6.3)."

  use Stix.V21.Schema,
    required: [name: :string],
    optional: [size: :non_negative_integer, entropy: :float, hashes: :hashes]
end
