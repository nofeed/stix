defmodule Stix.V21.File.WindowsPEBinaryExt do
  @moduledoc """
  The `windows-pebinary-ext` extension of a file (section 6.7.6). It has at least
  one property besides `pe_type`. `time_date_stamp` has no fractions of a second.
  """

  alias Stix.V21.Schema

  use Stix.V21.Schema,
    required: [pe_type: {:open_vocab, "windows-pebinary-type-ov"}],
    optional: [
      imphash: :string,
      machine_hex: :hex,
      number_of_sections: :non_negative_integer,
      time_date_stamp: :second_timestamp,
      pointer_to_symbol_table_hex: :hex,
      number_of_symbols: :non_negative_integer,
      size_of_optional_header: :non_negative_integer,
      characteristics_hex: :hex,
      file_header_hashes: :hashes,
      optional_header: {:struct, Stix.V21.File.WindowsPEOptionalHeader},
      sections: {:list, {:struct, Stix.V21.File.WindowsPESection}}
    ]

  @impl true
  def validate(ext), do: Schema.check_any_optional(ext)
end
