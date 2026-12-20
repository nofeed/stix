defmodule Stix.CanonicalJSONTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Stix.{CanonicalJSON, Generators}

  test "writes the numbers of RFC 8785, appendix B" do
    for {bits, text} <- [
          {"0000000000000000", "0"},
          {"8000000000000000", "0"},
          {"0000000000000001", "5e-324"},
          {"8000000000000001", "-5e-324"},
          {"7fefffffffffffff", "1.7976931348623157e+308"},
          {"ffefffffffffffff", "-1.7976931348623157e+308"},
          {"4340000000000000", "9007199254740992"},
          {"c340000000000000", "-9007199254740992"},
          {"4430000000000000", "295147905179352830000"},
          {"44b52d02c7e14af5", "9.999999999999997e+22"},
          {"44b52d02c7e14af6", "1e+23"},
          {"44b52d02c7e14af7", "1.0000000000000001e+23"},
          {"444b1ae4d6e2ef4e", "999999999999999700000"},
          {"444b1ae4d6e2ef4f", "999999999999999900000"},
          {"444b1ae4d6e2ef50", "1e+21"},
          {"3eb0c6f7a0b5ed8c", "9.999999999999997e-7"},
          {"3eb0c6f7a0b5ed8d", "0.000001"},
          {"41b3de4355555553", "333333333.3333332"},
          {"41b3de4355555554", "333333333.33333325"},
          {"41b3de4355555555", "333333333.3333333"},
          {"41b3de4355555556", "333333333.3333334"},
          {"41b3de4355555557", "333333333.33333343"},
          {"becbf647612f3696", "-0.0000033333333333333333"},
          {"43143ff3c1cb0959", "1424953923781206.2"}
        ] do
      <<number::float>> = Base.decode16!(bits, case: :lower)
      assert CanonicalJSON.encode(number) == text
    end
  end

  test "writes integers as the 64-bit floats that they are in other programs" do
    for {integer, text} <- [
          {0, "0"},
          {-12, "-12"},
          {2 ** 53, "9007199254740992"},
          {2 ** 53 + 1, "9007199254740992"},
          {10 ** 21, "1e+21"},
          {-(10 ** 21), "-1e+21"},
          {10 ** 400, "1" <> String.duplicate("0", 400)}
        ] do
      assert CanonicalJSON.encode(integer) == text
    end
  end

  # Section 3.2.3: by UTF-16 code units, so U+1F600 goes before U+FB33.
  test "sorts names, and writes the text of RFC 8785" do
    names = ["\u20ac", "\r", "\ufb33", "1", "\u{1F600}", "\u0080", "\u00f6"]

    sorted =
      Enum.map_join(
        ["\\r", "1", "\u0080", "\u00f6", "\u20ac", "\u{1F600}", "\ufb33"],
        ",",
        &~s("#{&1}":0)
      )

    assert names |> Map.new(&{&1, 0}) |> CanonicalJSON.encode() == "{#{sorted}}"

    value = %{"b" => [nil, true, %{}, []], "a" => "\u20ac$\u000F\u001f\nA'B\"\\\\\"/\d\b\t\f\r"}
    text = ~S({"a":"€$\u000f\u001f\nA'B\"\\\\\"/|\b\t\f\r","b":[null,true,{},[]]})
    assert CanonicalJSON.encode(value) == String.replace(text, "|", "\d")
  end

  # Whole floats are read again as integers, so the values are compared as text.
  property "writes valid JSON, and the same text for what is read from it" do
    check all value <- Generators.json_value() do
      text = CanonicalJSON.encode(value)
      assert text |> JSON.decode!() |> CanonicalJSON.encode() == text
    end
  end
end
