defmodule Stix.V21.File.NTFSExt do
  @moduledoc """
  The `ntfs-ext` extension of a file (section 6.7.3). It has at least one property.
  """

  alias Stix.V21.Schema

  use Stix.V21.Schema,
    optional: [
      sid: :string,
      alternate_data_streams: {:list, {:struct, Stix.V21.File.AlternateDataStream}}
    ]

  @impl true
  def validate(ext), do: Schema.check_any_optional(ext)
end
