defmodule Stix.V21.File.PDFExt do
  @moduledoc """
  The `pdf-ext` extension of a file (section 6.7.4). It has at least one property.
  """

  alias Stix.V21.Schema

  use Stix.V21.Schema,
    optional: [
      version: :string,
      is_optimized: :boolean,
      document_info_dict: {:dictionary, :string},
      pdfid0: :string,
      pdfid1: :string
    ]

  @impl true
  def validate(ext), do: Schema.check_any_optional(ext)
end
