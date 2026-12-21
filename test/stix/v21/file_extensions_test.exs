defmodule Stix.V21.FileExtensionsTest do
  use ExUnit.Case, async: true

  import Stix.Examples, only: [assert_error: 3, minimal: 1, round_trip: 1]

  alias Stix.V21
  alias Stix.V21.File, as: StixFile
  alias Stix.V21.Vocabulary

  alias Stix.V21.File.{
    AlternateDataStream,
    ArchiveExt,
    NTFSExt,
    PDFExt,
    RasterImageExt,
    WindowsPEBinaryExt,
    WindowsPEOptionalHeader,
    WindowsPESection
  }

  @examples "test/fixtures/spec-observables.json" |> File.read!() |> JSON.decode!()

  defp file(extensions), do: Map.put(minimal("file"), "extensions", extensions)

  test "the examples of the specification decode to structs and back" do
    examples = for %{"type" => "file", "extensions" => _} = json <- @examples, do: json
    assert length(examples) >= 5

    modules =
      for json <- examples, {key, _} <- json["extensions"], uniq: true do
        {:ok, file} = V21.decode(json)
        assert round_trip(file) == json
        {key, file.extensions[key].__struct__}
      end

    assert Enum.sort(modules) == [
             {"archive-ext", ArchiveExt},
             {"ntfs-ext", NTFSExt},
             {"pdf-ext", PDFExt},
             {"raster-image-ext", RasterImageExt},
             {"windows-pebinary-ext", WindowsPEBinaryExt}
           ]
  end

  test "nested types are structs" do
    {:ok, file} =
      V21.decode(
        file(%{
          "ntfs-ext" => %{"alternate_data_streams" => [%{"name" => "a"}]},
          "windows-pebinary-ext" => %{
            "pe_type" => "exe",
            "optional_header" => %{"magic_hex" => "010b"},
            "sections" => [%{"name" => "CODE", "entropy" => 0.5}]
          }
        })
      )

    assert [%AlternateDataStream{name: "a"}] =
             file.extensions["ntfs-ext"].alternate_data_streams

    pe = file.extensions["windows-pebinary-ext"]
    assert %WindowsPEOptionalHeader{magic_hex: "010b"} = pe.optional_header
    assert [%WindowsPESection{name: "CODE", entropy: 0.5}] = pe.sections
  end

  test "other extensions stay as they are" do
    others = %{
      "x-acme-ext" => %{"a" => 1},
      "extension-definition--#{uuid()}" => %{"extension_type" => "property-extension"}
    }

    assert {:ok, %StixFile{extensions: ^others}} = V21.decode(file(others))
  end

  test "need at least one property, besides pe_type" do
    for {key, ext, names} <- [
          {"ntfs-ext", %{}, "sid, alternate_data_streams"},
          {"pdf-ext", %{"x_a" => 1}, "version, is_optimized"},
          {"raster-image-ext", %{}, "image_height, image_width"},
          {"windows-pebinary-ext", %{"pe_type" => "dll"}, "imphash, machine_hex"}
        ] do
      assert {:error, error} = V21.decode(file(%{key => ext}))
      assert error.path == ["extensions", key]
      assert {:any_of, [_ | _]} = error.reason
      assert Exception.message(error) =~ names
    end

    header = %{"pe_type" => "dll", "optional_header" => %{}}

    assert_error(
      file(%{"windows-pebinary-ext" => header}),
      {:any_of, Enum.map(WindowsPEOptionalHeader.__properties__(), &elem(&1, 3))},
      ["extensions", "windows-pebinary-ext", "optional_header"]
    )
  end

  test "values are checked, also when decoding" do
    pe = %{"pe_type" => "exe"}

    for {key, ext, reason, path} <- [
          {"archive-ext", %{"contains_refs" => ["ipv4-addr--#{uuid()}"]},
           {:expected, {:identifier, {:only, ["file", "directory"]}}}, ["contains_refs", 0]},
          {"archive-ext", %{"comment" => "a"}, :required, ["contains_refs"]},
          {"ntfs-ext", %{"alternate_data_streams" => [%{"size" => 1}]}, :required,
           ["alternate_data_streams", 0, "name"]},
          {"ntfs-ext", %{"alternate_data_streams" => [%{"name" => "a", "size" => -1}]},
           {:expected, :non_negative_integer}, ["alternate_data_streams", 0, "size"]},
          {"pdf-ext", %{"document_info_dict" => %{"Title" => 1}}, {:expected, :string},
           ["document_info_dict", "Title"]},
          {"pdf-ext", %{"document_info_dict" => %{}}, :empty, ["document_info_dict"]},
          {"raster-image-ext", %{"exif_tags" => %{"XResolution" => 1.5}},
           {:expected, {:any, [:string, :integer]}}, ["exif_tags", "XResolution"]},
          {"windows-pebinary-ext", Map.put(pe, "time_date_stamp", "2016-01-22T12:31:12.5Z"),
           {:expected, :second_timestamp}, ["time_date_stamp"]},
          {"windows-pebinary-ext", Map.put(pe, "machine_hex", "xyz"), {:expected, :hex},
           ["machine_hex"]},
          {"windows-pebinary-ext", Map.put(pe, "sections", [%{"name" => "a", "entropy" => "1"}]),
           {:expected, :float}, ["sections", 0, "entropy"]},
          {"windows-pebinary-ext", %{"imphash" => "a"}, :required, ["pe_type"]}
        ] do
      assert_error(file(%{key => ext}), reason, ["extensions", key | path])
    end
  end

  test "time_date_stamp has whole seconds" do
    {:ok, file} =
      StixFile.new(
        name: "a.exe",
        extensions: %{
          "windows-pebinary-ext" => %{
            "pe_type" => "exe",
            "time_date_stamp" => "2016-01-22T12:31:12Z"
          }
        }
      )

    assert to_string(file.extensions["windows-pebinary-ext"].time_date_stamp) ==
             "2016-01-22T12:31:12Z"
  end

  test "building takes structs or maps, and gives the same identifier" do
    pdf = %{"version" => "1.7"}
    {:ok, from_map} = StixFile.new(name: "a.pdf", extensions: %{"pdf-ext" => pdf})

    {:ok, from_struct} =
      StixFile.new(name: "a.pdf", extensions: %{"pdf-ext" => PDFExt.new!(version: "1.7")})

    assert from_map == from_struct
    assert round_trip(from_map)["extensions"] == %{"pdf-ext" => pdf}
  end

  test "values outside the vocabularies are listed" do
    {:ok, file} =
      V21.decode(
        file(%{
          "windows-pebinary-ext" => %{
            "pe_type" => "elf",
            "file_header_hashes" => %{"x_hash" => "a"},
            "sections" => [%{"name" => "a", "hashes" => %{"x_other" => "b"}}]
          }
        })
      )

    assert Vocabulary.non_suggested(file) == [
             {["extensions", "windows-pebinary-ext", "pe_type"], "elf"},
             {["extensions", "windows-pebinary-ext", "file_header_hashes", "x_hash"], "x_hash"},
             {["extensions", "windows-pebinary-ext", "sections", 0, "hashes", "x_other"],
              "x_other"}
           ]
  end

  test "custom properties in an extension are checked when building" do
    pdf = PDFExt.new!(version: "1")

    assert {:error, error} =
             StixFile.new(
               name: "a",
               extensions: %{"pdf-ext" => %{pdf | custom: %{"x_a" => {:not, :json}}}}
             )

    assert error.path == ["extensions", "pdf-ext", "custom", "x_a"]
  end

  defp uuid, do: "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"
end
