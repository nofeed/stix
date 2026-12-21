defmodule Stix.V21.File.ArchiveExt do
  @moduledoc "The `archive-ext` extension of a file (section 6.7.2)."

  use Stix.V21.Schema,
    required: [contains_refs: {:list, {:identifier, {:only, ["file", "directory"]}}}],
    optional: [comment: :string]
end
