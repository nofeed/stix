defmodule Stix.CanonicalJSON do
  @moduledoc false
  # The JSON Canonicalization Scheme (RFC 8785): one text for each JSON value.
  # Deterministic identifiers are computed from it.

  @spec encode(term()) :: String.t()
  def encode(value), do: value |> text() |> IO.iodata_to_binary()

  defp text(value) when value in [nil, true, false], do: JSON.encode!(value)
  defp text(value) when is_binary(value), do: [?", for(<<byte <- value>>, do: escape(byte)), ?"]
  defp text(value) when is_float(value), do: number(value)

  defp text(value) when is_integer(value) do
    # Numbers are 64-bit floats, which have every integer only up to 2^53. Those
    # beyond the largest float have no canonical form, so all their digits stay.
    if abs(value) <= 2 ** 53 or abs(value) > Float.max_finite(),
      do: Integer.to_string(value),
      else: number(String.to_float("#{value}.0"))
  end

  defp text(value) when is_list(value), do: [?[, value |> Enum.map(&text/1) |> commas(), ?]]

  defp text(%{} = value) do
    members =
      value
      |> Enum.sort_by(fn {name, _value} -> :unicode.characters_to_binary(name, :utf8, :utf16) end)
      |> Enum.map(fn {name, value} -> [text(name), ?:, text(value)] end)

    [?{, commas(members), ?}]
  end

  defp commas(texts), do: Enum.intersperse(texts, ?,)

  # `JSON` writes control characters with upper-case digits, RFC 8785 with lower.
  defp escape(byte) when byte < 0x20 and byte not in ~c"\b\t\n\f\r",
    do: ["\\u00", Base.encode16(<<byte>>, case: :lower)]

  defp escape(byte) when byte < 0x20 or byte in ~c(\\"),
    do: <<byte>> |> JSON.encode!() |> binary_slice(1..-2//1)

  defp escape(byte), do: byte

  # As in ECMAScript. `digits` are those of the number without the point, which
  # goes after the first `point` of them.
  defp number(value) when value == 0, do: "0"
  defp number(value) when value < 0, do: [?-, number(-value)]

  defp number(value) do
    [mantissa | exponent] = value |> :erlang.float_to_binary([:short]) |> String.split("e")
    [whole, fraction] = String.split(mantissa, ".")
    exponent = exponent |> Enum.map(&String.to_integer/1) |> Enum.sum()

    digits = String.trim_leading(whole <> fraction, "0")
    point = byte_size(digits) - byte_size(fraction) + exponent
    place(String.trim_trailing(digits, "0"), point)
  end

  defp place(digits, point) when point > 21 or point < -5 do
    {first, rest} = String.split_at(digits, 1)
    sign = if point > 0, do: "+", else: "-"
    [first, if(rest != "", do: [?., rest], else: []), ?e, sign, "#{abs(point - 1)}"]
  end

  defp place(digits, point) when point <= 0, do: ["0.", String.duplicate("0", -point), digits]

  defp place(digits, point) when point >= byte_size(digits),
    do: String.pad_trailing(digits, point, "0")

  defp place(digits, point) do
    {whole, fraction} = String.split_at(digits, point)
    [whole, ?., fraction]
  end
end
