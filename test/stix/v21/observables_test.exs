defmodule Stix.V21.ObservablesTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  import Stix.Examples,
    only: [
      assert_error: 3,
      assert_handles_any_value: 2,
      minimal: 1,
      observables: 0,
      round_trip: 1
    ]

  doctest Stix.V21.DomainName
  doctest Stix.V21.EmailAddr
  doctest Stix.V21.File
  doctest Stix.V21.IPv4Addr
  doctest Stix.V21.IPv6Addr
  doctest Stix.V21.Observable
  doctest Stix.V21.URL

  alias Stix.{Error, Generators, Identifier, Pattern, V21}
  alias Stix.V21.{Bundle, IPv4Addr, Observable, Vocabulary}

  @uuid "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"
  @examples "test/fixtures/spec-observables.json" |> File.read!() |> JSON.decode!()

  # No choice of properties, order or format gives these printed identifiers. The
  # specification says that some may not be accurate (section 3.4).
  @wrong ~w(
    email-addr--9b7e29b3-fd8d-562e-b3f0-8fc8134f5dda
    file--1b40e321-ae73-5637-bd97-33c35a86b80d
    file--39643577-13b7-5f21-9584-df7e7c33f357
    file--9a1f834d-2506-5367-baec-7aa63996ac43
    file--ba8965d8-e4ec-5f9c-a4df-1c460994ca58
  )

  # Attributes for `new/1` of an object, without its identifier.
  defp attributes(object), do: object |> Map.from_struct() |> Map.delete(:id)

  describe "the examples in the specification" do
    test "round-trip unchanged" do
      for json <- @examples do
        assert {:ok, object} = V21.decode(json)
        assert object.custom == %{}
        assert round_trip(object) == json
      end

      assert @examples |> Enum.map(& &1["type"]) |> Enum.uniq() |> Enum.sort() ==
               for({type, _, _} <- observables(), do: type)
    end

    test "have the identifiers that building computes" do
      for %{"id" => id} = json <- @examples, id not in @wrong do
        %module{} = object = V21.decode!(json)
        assert module.new!(attributes(object)).id == id
        assert Vocabulary.non_suggested(object) == []
      end
    end

    test "with a wrong identifier are kept and listed, and cannot be built" do
      wrong = for %{"id" => id} = json <- @examples, id in @wrong, do: json
      assert length(wrong) == length(@wrong)

      for %{"id" => id} = json <- wrong do
        %module{} = object = V21.decode!(json)
        assert Vocabulary.non_suggested(object) == [{["id"], id}]
        %{id: computed} = module.new!(attributes(object))

        assert module.new(Map.from_struct(object)) ==
                 {:error, %Error{reason: {:expected, {:const, computed}}, path: ["id"]}}

        bundle = Bundle.new!(objects: [object])
        assert Vocabulary.non_suggested(bundle) == [{["objects", 0, "id"], id}]
      end
    end
  end

  for {type, module, specific} <- observables() do
    describe type do
      test "decodes with only required properties, without adding any" do
        module = unquote(module)
        json = minimal(unquote(type))
        assert {:ok, %{__struct__: ^module, spec_version: nil} = object} = V21.decode(json)
        assert round_trip(object) == json
        assert V21.decode(object) == {:ok, object}
        assert Vocabulary.non_suggested(object) == []
      end

      test "requires its properties" do
        json = minimal(unquote(type))
        assert_error(Map.delete(json, "id"), :required, ["id"])

        {reason, path} =
          if unquote(type) == "file",
            do: {{:any_of, ~w(hashes name)}, []},
            else: {:required, ["value"]}

        assert_error(Map.drop(json, unquote(Map.keys(specific))), reason, path)
      end

      test "validates the common properties" do
        for {name, invalid} <- [
              {"spec_version", "2.0"},
              {"id", "tool--#{@uuid}"},
              {"defanged", "true"},
              {"object_marking_refs", ["tool--#{@uuid}"]},
              {"granular_markings", [%{"lang" => "en", "selectors" => ["nothing"]}]},
              {"extensions", %{}}
            ] do
          json = Map.put(minimal(unquote(type)), name, invalid)
          assert {:error, %Error{path: [^name | _]}} = V21.decode(json)
        end
      end

      test "keeps and lists reserved names when decoding, and rejects them when building" do
        for name <- ~w(created modified created_by_ref revoked labels confidence lang
                       external_references severity username phone_numbers action) do
          json = Map.put(minimal(unquote(type)), name, 1)
          assert {:ok, object} = V21.decode(json)
          assert round_trip(object) == json
          assert Vocabulary.non_suggested(object) == [{["custom", name], name}]
          assert {:ok, _} = Bundle.new(objects: [object])

          assert unquote(module).new(Map.from_struct(object)) ==
                   {:error, %Error{reason: :reserved, path: ["custom", name]}}
        end
      end

      test "defanged is a property" do
        assert {:ok, %{defanged: true} = object} =
                 V21.decode(Map.put(minimal(unquote(type)), "defanged", true))

        assert Vocabulary.non_suggested(object) == []
        assert {:ok, %{defanged: true}} = unquote(module).new(attributes(object))
      end

      test "gets its identifier and spec_version when built" do
        attributes = attributes(V21.decode!(minimal(unquote(type))))
        assert {:ok, %{spec_version: "2.1", id: id} = object} = unquote(module).new(attributes)
        assert Identifier.version(id) == 5
        assert Vocabulary.non_suggested(object) == []
        assert unquote(module).new!(Map.put(attributes, :custom, %{"x_acme" => 1})).id == id
        assert Stix.decode(Stix.encode!(object)) == {:ok, object}

        for given <- [id, upper(id), "#{unquote(type)}--#{@uuid}"] do
          assert {:ok, %{id: ^given} = object} =
                   unquote(module).new(Map.put(attributes, :id, given))

          assert Vocabulary.non_suggested(object) == []
        end

        other = Identifier.generate(unquote(type), "other")

        assert unquote(module).new(Map.put(attributes, :id, other)) ==
                 {:error, %Error{reason: {:expected, {:const, id}}, path: ["id"]}}
      end

      test "returns an error, never raises, for any JSON value in any property" do
        assert_handles_any_value(minimal(unquote(type)), unquote(module))
      end

      test "has no versions" do
        object = V21.decode!(minimal(unquote(type)))
        assert_raise Protocol.UndefinedError, fn -> Stix.revoke(object) end
      end

      property "any valid content can be built, and always gives the same identifier" do
        check all json <- Generators.json_object(unquote(module)) do
          attributes = %{attributes(V21.decode!(json)) | custom: %{}}
          assert {:ok, object} = unquote(module).new(attributes)
          assert unquote(module).new(attributes) == {:ok, object}
          refute List.keymember?(Vocabulary.non_suggested(object), ["id"], 0)
        end
      end

      property "changing properties that do not contribute to the identifier keeps it" do
        contributing =
          if unquote(type) == "file",
            do: [:hashes, :name, :extensions, :parent_directory_ref],
            else: [:value]

        # The value of a defanged object may not be valid in one that is not.
        check all json <- Generators.json_object(unquote(module)),
                  json["defanged"] != true,
                  other <- Generators.json_object(unquote(module)) do
          attributes = %{attributes(V21.decode!(json)) | custom: %{}}
          others = other |> V21.decode!() |> attributes() |> Map.drop([:custom | contributing])

          assert unquote(module).new!(Map.merge(attributes, others)).id ==
                   unquote(module).new!(attributes).id
        end
      end

      property "each value is whole in its own pattern, and builds an object back" do
        check all json <- Generators.json_object(unquote(module)) do
          {:ok, object} = unquote(module).new(%{attributes(V21.decode!(json)) | custom: %{}})

          for {type, path, value} <- Observable.values(object) do
            text = Pattern.encode({:observation, {:compare, {type, path}, :eq, value}})
            assert {:ok, pattern} = Pattern.parse(text)
            assert Pattern.values(pattern) == [{type, path, value, false}]

            assert {:ok, built} = Observable.new(type, path, value)

            case path do
              ["hashes", name] -> assert built.hashes == %{name => object.hashes[name]}
              ["value"] -> assert built.id == object.id
            end
          end
        end
      end
    end
  end

  defp upper(id) do
    [type, uuid] = String.split(id, "--")
    "#{type}--#{String.upcase(uuid)}"
  end

  describe "Observable" do
    test "values/1 is empty for objects that do not stand for a value" do
      unsupported =
        V21.decode!(%{"type" => "x-thing", "id" => "x-thing--#{@uuid}", "value" => "a.example"})

      assert %V21.Unsupported{} = unsupported
      favorite = Stix.FavoriteSCO.new!(name: "a")
      indicator = V21.decode!(minimal("indicator"))

      for object <- [unsupported, favorite, indicator, V21.decode!(minimal("file"))] do
        assert Observable.values(object) == [], inspect(object)
      end
    end

    test "values/1 is empty for each defanged type with a value" do
      for {type, _module, _specific} <- observables(), type != "file" do
        object = V21.decode!(Map.put(minimal(type), "defanged", true))
        assert Observable.values(object) == []
        assert [_value] = Observable.values(%{object | defanged: false})
      end
    end

    test "values/1 gives the hashes of a defanged file" do
      md5 = String.duplicate("a", 32)
      file = V21.File.new!(hashes: %{"MD5" => md5}, defanged: true)
      assert Observable.values(file) == [{"file", ["hashes", "MD5"], md5}]
    end

    test "values/1 lists the preferred hashes first, then the others in sorted order" do
      hashes = %{
        "TLSH" => "T1" <> String.duplicate("A", 70),
        "SHA-512" => String.duplicate("a", 128),
        "SHA-1" => String.duplicate("b", 40),
        "SSDEEP" => "3:a:b",
        "x_custom" => "c",
        "ABC" => "d",
        "MD5" => String.duplicate("e", 32)
      }

      file = V21.File.new!(hashes: hashes)

      assert Observable.values(file) ==
               for(
                 name <- ~w(MD5 SHA-1 SHA-512 ABC SSDEEP TLSH x_custom),
                 do: {"file", ["hashes", name], hashes[name]}
               )
    end

    test "new/3 builds only from a value or a file hash, and checks it" do
      for {type, path} <- [
            {"file", ["name"]},
            {"file", ["hashes"]},
            {"file", ["hashes", "MD5", "x"]},
            {"url", ["path"]},
            {"artifact", ["hashes", "MD5"]},
            {"x-thing", ["value"]}
          ] do
        assert Observable.new(type, path, "a") ==
                 {:error, %Error{reason: :unsupported_value, path: [type | path]}}
      end

      assert {:error, %Error{path: ["value"]}} = Observable.new("ipv4-addr", ["value"], "a")

      assert {:error, %Error{path: ["hashes" | _]}} =
               Observable.new("file", ["hashes", "MD5"], "a")
    end
  end

  describe "values" do
    @long String.duplicate("a", 63)

    for {type, expected, valid, invalid} <- [
          {"ipv4-addr", :ipv4_address,
           ~w(0.0.0.0 255.255.255.255 198.51.100.0/0 10.2.4.5/24 198.51.100.3/32),
           ~w(256.0.0.1 1.2.3 1.2.3.4.5 01.2.3.4 1.2.3.4/33 1.2.3.4/ 1.2.3.4/08 1.2.3.4/1/2 1.2.3.-4
              +1.2.3.4 1..2.3 0x1.2.3.4 ::1 a) ++ ["", " 1.2.3.4", "1.2.3.4\n"]},
          {"ipv6-addr", :ipv6_address,
           ~w(:: ::1 2001:0db8:85a3:0000:0000:8a2e:0370:7334 2001:DB8::/128 ::ffff:1.2.3.4 ::/0),
           ~w(1.2.3.4 1::2::3 12345:: 1:2:3:4:5:6:7 ::/129 ::/ fe80::1%eth0 [::1] ::g) ++
             ["", "::1 ", "é"]},
          {"domain-name", :domain_name,
           ~w(example.com localhost example.com. _dmarc.example.com xn--bcher-kva.example 1.2
              bücher.example 例え.テスト) ++
             [
               @long,
               String.duplicate("é", 60) <> ".example",
               "col·legi.cat",
               "·.example",
               "می\u200Cخواهم.example",
               "क्\u200Dष.example",
               "#{@long}.#{@long}.#{@long}.#{String.duplicate("a", 61)}."
             ],
           ~w(. a..b .a a.. a,b http://a a/b a:1 a[.]b) ++
             [
               "",
               "a b",
               "a\n",
               "é é",
               "é\u00A0.b",
               "é\u0085",
               "http://bücher.example",
               "bü/cher.example",
               "a@ü.example",
               "ü:8080.example",
               "ü<script>.com",
               @long <> "a",
               "#{@long}.#{@long}.#{@long}.#{String.duplicate("a", 62)}"
             ]},
          {"url", :url, ["https://example.com/a?b=c#d", "ftp://[2001:db8::1]/", "mailto:a@b"],
           ["", "example.com", "http://a b", "http://a/%zz", "hxxp://a[.]b"]},
          {"email-addr", :email_address,
           [
             "a@b",
             "john.smith+x@example.com",
             "\"a@b\"@example.com",
             "\"a\\\"@\"@b",
             "é@bücher.example"
           ],
           [
             "",
             "a",
             "@",
             "a@",
             "@b",
             "a@b@c",
             "a b@c",
             "\"a b\"@c",
             "John <a@b>",
             "<a@b>",
             "\"a@b",
             "a@b\n"
           ]}
        ] do
      test "of #{type} have a format, unless they are defanged" do
        type = unquote(type)
        {:ok, module} = Map.fetch(V21.modules(), type)
        put = &Map.put(minimal(type), "value", &1)

        for value <- unquote(valid) do
          assert {:ok, %{value: ^value}} = V21.decode(put.(value))
          assert {:ok, %{value: ^value}} = module.new(value: value, defanged: false)
        end

        for value <- unquote(invalid) do
          error = %Error{reason: {:expected, unquote(expected)}, path: ["value"]}

          for json <- [put.(value), Map.put(put.(value), "defanged", false)],
              do: assert({value, V21.decode(json)} == {value, {:error, error}})

          assert module.new(value: value) == {:error, error}

          if value != "" do
            assert {:ok, %{value: ^value}} = V21.decode(Map.put(put.(value), "defanged", true))
            assert {:ok, %{value: ^value}} = module.new(value: value, defanged: true)
          end
        end

        assert_error(Map.put(put.(""), "defanged", true), :empty, ["value"])
        assert_error(Map.put(put.(1), "defanged", true), {:expected, :string}, ["value"])
      end
    end
  end

  test "references only point to allowed types" do
    for {type, name, valid, invalid} <- [
          {"ipv4-addr", "resolves_to_refs", ~w(mac-addr), ~w(ipv4-addr x-acme)},
          {"ipv4-addr", "belongs_to_refs", ~w(autonomous-system), ~w(identity)},
          {"ipv6-addr", "resolves_to_refs", ~w(mac-addr), ~w(ipv6-addr)},
          {"ipv6-addr", "belongs_to_refs", ~w(autonomous-system), ~w(identity)},
          {"domain-name", "resolves_to_refs", ~w(ipv4-addr ipv6-addr domain-name), ~w(url)},
          {"file", "contains_refs", ~w(file url x-acme windows-registry-key),
           ~w(malware relationship bundle marking-definition course-of-action)}
        ] do
      ids = for t <- valid, do: "#{t}--#{@uuid}"
      assert {:ok, _} = V21.decode(Map.put(minimal(type), name, ids))
      assert_error(Map.put(minimal(type), name, []), :empty, [name])

      for t <- invalid do
        json = Map.put(minimal(type), name, ids ++ ["#{t}--#{@uuid}"])
        index = length(ids)
        assert {:error, %Error{path: [^name, ^index]}} = V21.decode(json)
      end
    end

    for {type, name, valid} <- [
          {"email-addr", "belongs_to_ref", "user-account"},
          {"file", "parent_directory_ref", "directory"},
          {"file", "content_ref", "artifact"}
        ] do
      json = Map.put(minimal(type), name, "#{valid}--#{@uuid}")
      assert {:ok, _} = V21.decode(json)
      expected = {:expected, {:identifier, {:only, [valid]}}}
      assert_error(%{json | name => "file--#{@uuid}"}, expected, [name])
    end
  end

  describe "files" do
    test "check the format of their properties" do
      for {name, valid, invalid} <- [
            {"size", [0, 2 ** 53 - 1], [-1, 2 ** 53, 1.5, "1"]},
            {"magic_number_hex", ["504B0304", "ffd8"], ["", "f", "zz"]},
            {"mtime", ["2016-01-01T00:00:00Z"], ["2016-01-01"]},
            {"hashes", [%{"x_foo" => "a"}], [%{}, %{"MD5" => "a"}]}
          ] do
        for value <- valid,
            do: assert({:ok, _} = V21.decode(Map.put(minimal("file"), name, value)))

        for value <- invalid,
            do:
              assert(
                {:error, %Error{path: [^name | _]}} =
                  V21.decode(Map.put(minimal("file"), name, value))
              )
      end
    end

    test "list custom hash names" do
      file = V21.File.new!(hashes: %{"x_foo" => "a"})
      assert Vocabulary.non_suggested(file) == [{["hashes", "x_foo"], "x_foo"}]
    end

    test "get their identifier from the preferred hash" do
      hashes = %{
        "MD5" => String.duplicate("a", 32),
        "SHA-1" => String.duplicate("b", 40),
        "SHA-256" => String.duplicate("c", 64),
        "SHA-512" => String.duplicate("d", 128),
        "SHA3-256" => String.duplicate("e", 64),
        "SSDEEP" => "3:a:b"
      }

      id = &V21.File.new!(hashes: &1).id

      Enum.reduce(["MD5", "SHA-1", "SHA-256", "SHA-512", "SHA3-256", "SSDEEP"], hashes, fn name,
                                                                                           left ->
        assert id.(left) == id.(Map.take(hashes, [name]))
        Map.delete(left, name)
      end)
    end

    test "get their identifier from all of the content that contributes, but nothing else" do
      extensions = %{
        "ntfs-ext" => %{"sid" => "1"},
        "x-acme-ext" => [1.0e30, %{"b" => 1, "a" => nil}]
      }

      directory = "directory--#{@uuid}"

      name =
        ~s({"extensions":{"ntfs-ext":{"sid":"1"},"x-acme-ext":[1e+30,{"a":null,"b":1}]},) <>
          ~s("hashes":{"x_foo":"a"},"name":"é","parent_directory_ref":"#{directory}"})

      file =
        V21.File.new!(
          name: "é",
          hashes: %{"x_foo" => "a"},
          extensions: extensions,
          parent_directory_ref: directory,
          size: 1,
          mime_type: "a/b",
          defanged: true
        )

      assert file.id == Identifier.generate("file", name)
    end

    test "with values that are not JSON are errors, and have no expected identifier" do
      attributes = [name: "a", extensions: %{"x-acme-ext" => {1}}]
      path = ["extensions", "x-acme-ext"]

      assert V21.File.new(attributes) ==
               {:error, %Error{reason: {:expected, :json_value}, path: path}}

      json = %{"extensions" => %{"x-acme-ext" => {1}}, "id" => Identifier.generate("file", "x")}

      assert [] =
               minimal("file") |> Map.merge(json) |> V21.decode!() |> Vocabulary.non_suggested()
    end
  end

  test "an identifier in upper case is the same UUID, and is kept as written" do
    id = upper("ipv4-addr--28bb3599-77cd-5a82-a950-b5bc3caf07c4")
    address = V21.decode!(%{minimal("ipv4-addr") | "id" => id})
    assert address.id == id
    assert Vocabulary.non_suggested(address) == []

    changed = %{address | value: "198.51.100.4"}
    assert Vocabulary.non_suggested(changed) == [{["id"], id}]
  end

  test "spec_version can be given, and nil means 2.1" do
    assert IPv4Addr.new!(value: "1.2.3.4", spec_version: nil).spec_version == "2.1"

    assert {:error, %Error{path: ["spec_version"]}} =
             IPv4Addr.new(value: "1.2.3.4", spec_version: "2.0")
  end
end
