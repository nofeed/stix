defmodule Stix.IdentifierTest do
  use ExUnit.Case, async: true

  doctest Stix.Identifier

  alias Stix.Identifier

  test "generates unique version 4 UUIDs" do
    ids = for _ <- 1..100, do: Identifier.generate("malware")
    assert ids == Enum.uniq(ids)

    for id <- ids do
      assert id =~
               ~r/\Amalware--[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/

      assert Identifier.type(id) == {:ok, "malware"}
    end
  end

  test "accepts UUID versions 1 to 8 and no others" do
    for version <- 1..8 do
      assert {:ok, "file"} =
               Identifier.type("file--28bb3599-77cd-#{version}a82-a950-b5bc3caf07c4")
    end

    for version <- [0, 9, "a"] do
      assert :error = Identifier.type("file--28bb3599-77cd-#{version}a82-a950-b5bc3caf07c4")
    end
  end

  test "rejects malformed identifiers" do
    uuid = "f431f809-377b-45e0-aa1c-6a4751cae5ff"

    for id <- [
          uuid,
          "--" <> uuid,
          "identity-" <> uuid,
          "identity---" <> uuid,
          "Identity--" <> uuid,
          "ab--" <> uuid,
          "x--y--" <> uuid,
          "identity--" <> String.replace(uuid, "f431", "g431"),
          "identity--" <> String.replace(uuid, "-aa1c-", "-ca1c-"),
          "identity--" <> uuid <> "\n",
          "",
          nil,
          7
        ] do
      assert Identifier.type(id) == :error, "accepted #{inspect(id)}"
    end
  end
end
