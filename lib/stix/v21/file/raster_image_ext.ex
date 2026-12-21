defmodule Stix.V21.File.RasterImageExt do
  @moduledoc """
  The `raster-image-ext` extension of a file (section 6.7.5). It has at least one
  property. EXIF tags are integers or strings.
  """

  alias Stix.V21.Schema

  use Stix.V21.Schema,
    optional: [
      image_height: :integer,
      image_width: :integer,
      bits_per_pixel: :integer,
      exif_tags: {:dictionary, {:any, [:string, :integer]}}
    ]

  @impl true
  def validate(ext), do: Schema.check_any_optional(ext)
end
