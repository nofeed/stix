defmodule Stix.V21.File do
  @moduledoc """
  A file (section 6.7). It has `hashes`, a `name`, or both.

      iex> hash = "841a8921140aba50671ebb0770fecc4ee308c4952cfeff8de154ab14eeef4649"
      iex> {:ok, file} = Stix.V21.File.new(name: "quêry.dll", hashes: %{"SHA-256" => hash})
      iex> file.id
      "file--7d1e3a18-89e7-5bc5-be36-9879f5b7f5c8"

  Only one hash contributes to the identifier: the first of MD5, SHA-1, SHA-256
  and SHA-512 that it has, or else the one whose name sorts first.

  The contents of `extensions` are not checked.
  """

  alias Stix.Error
  alias Stix.V21.ObjectTypes

  use Stix.V21.Observable,
    type: "file",
    id_from: [:hashes, :name, :extensions, :parent_directory_ref],
    optional: [
      hashes: :hashes,
      size: {:integer, 0..9_007_199_254_740_991},
      name: :string,
      name_enc: :string,
      magic_number_hex: :hex,
      mime_type: :string,
      ctime: :timestamp,
      mtime: :timestamp,
      atime: :timestamp,
      parent_directory_ref: {:identifier, {:only, ["directory"]}},
      contains_refs:
        {:list, {:identifier, {:except, ObjectTypes.domain() ++ ObjectTypes.non_core()}}},
      content_ref: {:identifier, {:only, ["artifact"]}}
    ]

  @impl true
  def validate(%__MODULE__{hashes: nil, name: nil}), do: Error.new({:any_of, ["hashes", "name"]})
  def validate(%__MODULE__{}), do: :ok
end
