defmodule Stix.V21.PropertyTest do
  use ExUnit.Case, async: true

  import Stix.Examples,
    only: [
      assert_error: 3,
      assert_reference_error: 3,
      minimal: 1,
      round_trip: 1,
      with_reference: 1
    ]

  doctest Stix.V21.ExternalReference
  doctest Stix.V21.GranularMarking
  doctest Stix.V21.KillChainPhase

  alias Stix.{Error, V21}

  @uuid "8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"

  test "external references need a description, url or external_id" do
    assert_reference_error(
      %{"source_name" => "a"},
      {:any_of, ["description", "url", "external_id"]},
      []
    )

    assert_reference_error(%{"external_id" => "a"}, :required, ["source_name"])

    assert_reference_error(%{"source_name" => "a", "url" => "no url"}, {:expected, :url}, [
      "url"
    ])
  end

  test "hashes accept custom names and check known formats" do
    reference = %{"source_name" => "a", "description" => "b"}
    md5 = String.duplicate("aB", 16)
    json = with_reference(Map.put(reference, "hashes", %{"MD5" => md5, "x_foo_hash" => "z"}))
    assert {:ok, object} = V21.decode(json)
    assert round_trip(object) == json

    for {hashes, path} <- [
          {%{}, []},
          {%{"MD5" => "abc"}, ["MD5"]},
          {%{"SHA-1" => md5}, ["SHA-1"]},
          {%{"SHA-256" => md5}, ["SHA-256"]},
          {%{"SHA3-512" => String.duplicate("g", 128)}, ["SHA3-512"]},
          {%{"ab" => "z"}, ["ab"]},
          {%{"x foo" => "z"}, ["x foo"]},
          {%{"x_foo" => 1}, ["x_foo"]}
        ] do
      path = ["external_references", 0, "hashes" | path]

      assert {:error, %Error{path: ^path}} =
               V21.decode(with_reference(Map.put(reference, "hashes", hashes)))
    end
  end

  test "kill chain phases need both names" do
    for {json, missing} <- [
          {%{"phase_name" => "a"}, "kill_chain_name"},
          {%{"kill_chain_name" => "a"}, "phase_name"}
        ] do
      object = Map.put(minimal("malware"), "kill_chain_phases", [json])
      assert_error(object, :required, ["kill_chain_phases", 0, missing])
    end
  end

  test "granular markings have either lang or marking_ref, and valid selectors" do
    ref = "marking-definition--#{@uuid}"
    reference = %{"source_name" => "a", "description" => "b"}

    identity =
      Map.merge(minimal("identity"), %{
        "external_references" => [reference],
        "extensions" => %{"x-acme-ext" => %{"Key" => nil}}
      })

    marking = &Map.put(identity, "granular_markings", [&1])

    selectors = [
      "name",
      "external_references.[0].source_name",
      "extensions.x-acme-ext.Key",
      "id"
    ]

    assert {:ok, _} = V21.decode(marking.(%{"lang" => "de", "selectors" => selectors}))
    assert {:ok, _} = V21.decode(marking.(%{"marking_ref" => ref, "selectors" => selectors}))

    for invalid <- [%{}, %{"lang" => "de", "marking_ref" => ref}] do
      json = marking.(Map.put(invalid, "selectors", ["name"]))
      assert_error(json, {:only_one_of, ["lang", "marking_ref"]}, ["granular_markings", 0])
    end

    for selector <- [
          "",
          "[0]",
          "labels[0]",
          "labels.[x]",
          "labels.",
          "labels.[-1]",
          "labels.[]",
          "labels.[1",
          "labels.[1]]",
          "labels..a",
          "Labels",
          "1a",
          "a-b",
          "name\n"
        ] do
      json = marking.(%{"lang" => "de", "selectors" => ["name", selector]})
      assert_error(json, {:expected, :selector}, ["granular_markings", 0, "selectors", 1])
    end
  end

  test "extensions pass through unchanged under valid keys" do
    extensions = %{
      "extension-definition--#{@uuid}" => %{"extension_type" => "anything", "Rank" => nil},
      "x-acme-ext" => 5
    }

    json = Map.put(minimal("identity"), "extensions", extensions)
    assert {:ok, object} = V21.decode(json)
    assert round_trip(object) == json

    for key <- ["extension-definition--1", "rank", "X-ext", "-ext", "a_b-ext", "a-ext\n"] do
      assert {:error, %Error{path: ["extensions", ^key]}} =
               V21.decode(Map.put(json, "extensions", %{key => %{}}))
    end
  end

  test "language tags" do
    json = minimal("identity")

    for lang <- ~w(en EN-us zh-Hant-TW de-CH-1996 sl-rozaj-biske es-419 x-private i-klingon) do
      assert {:ok, _} = V21.decode(Map.put(json, "lang", lang))
    end

    for lang <- ["", "e", "en_US", "en-", "english-language-of-sorts", "en-x"] do
      assert_error(Map.put(json, "lang", lang), {:expected, :language}, ["lang"])
    end
  end

  test "relationship types" do
    json = &Map.put(minimal("relationship"), "relationship_type", &1)
    for type <- ["a", "-", "derived-from", "1"], do: assert({:ok, _} = V21.decode(json.(type)))

    for type <- ["", "Uses", "a_b", "a b", "uses\n", "é", 1] do
      assert_error(json.(type), {:expected, :relationship_type}, ["relationship_type"])
    end
  end

  test "URLs need valid percent-encoding" do
    for {url, valid?} <- [
          {"http://a/%7Eb?c=%20", true},
          {"http://a/%", false},
          {"http://a/%zz", false},
          {"http://a/%2", false}
        ] do
      result = V21.decode(with_reference(%{"source_name" => "a", "url" => url}))
      assert match?({:ok, _}, result) == valid?
    end
  end
end
