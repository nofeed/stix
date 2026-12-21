defmodule Stix.V21.File.WindowsPEOptionalHeader do
  @moduledoc """
  The optional header of a Windows PE binary (section 6.7.6.2). It has at least one
  property.
  """

  alias Stix.V21.Schema

  use Stix.V21.Schema,
    optional: [
      magic_hex: :hex,
      major_linker_version: :integer,
      minor_linker_version: :integer,
      size_of_code: :non_negative_integer,
      size_of_initialized_data: :non_negative_integer,
      size_of_uninitialized_data: :non_negative_integer,
      address_of_entry_point: :integer,
      base_of_code: :integer,
      base_of_data: :integer,
      image_base: :integer,
      section_alignment: :integer,
      file_alignment: :integer,
      major_os_version: :integer,
      minor_os_version: :integer,
      major_image_version: :integer,
      minor_image_version: :integer,
      major_subsystem_version: :integer,
      minor_subsystem_version: :integer,
      win32_version_value_hex: :hex,
      size_of_image: :non_negative_integer,
      size_of_headers: :non_negative_integer,
      checksum_hex: :hex,
      subsystem_hex: :hex,
      dll_characteristics_hex: :hex,
      size_of_stack_reserve: :non_negative_integer,
      size_of_stack_commit: :non_negative_integer,
      size_of_heap_reserve: :non_negative_integer,
      size_of_heap_commit: :non_negative_integer,
      loader_flags_hex: :hex,
      number_of_rva_and_sizes: :integer,
      hashes: :hashes
    ]

  @impl true
  def validate(header), do: Schema.check_any_optional(header)
end
