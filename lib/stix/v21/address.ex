defmodule Stix.V21.Address do
  @moduledoc false
  # The formats of the addresses and names in cyber-observables (section 6).

  # With an optional CIDR suffix, as in "10.2.4.5/24".
  @spec ipv4?(String.t()) :: boolean()
  def ipv4?(value), do: cidr?(value, 32, &ipv4_address?/1)

  @spec ipv6?(String.t()) :: boolean()
  def ipv6?(value), do: cidr?(value, 128, &ipv6_address?/1)

  # Labels of letters, digits, hyphens and underscores, with an optional final
  # dot. Letters and digits may be from any script, with their combining marks, and
  # the middle dot, zero-width non-joiner and zero-width joiner that IDNA2008
  # allows in context, without its rules for the context.
  # The limits of a label with other characters apply to its Punycode form, which
  # is not computed.
  @spec domain_name?(String.t()) :: boolean()
  def domain_name?(value) do
    name = String.replace_suffix(value, ".", "")
    byte_size(name) <= 253 and name |> String.split(".") |> Enum.all?(&label?/1)
  end

  # Text on both sides of one "@" outside quotes, without spaces or a display
  # name. The rest of RFC 5322 is not checked.
  @spec email?(String.t()) :: boolean()
  def email?(value) do
    with false <- value =~ ~r/[\p{Z}\p{Cc}]/u,
         [<<_, _::binary>>, <<_, _::binary>>] <- value |> unquoted("") |> String.split("@") do
      true
    else
      _ -> false
    end
  end

  defp cidr?(value, max, address?) do
    case String.split(value, "/") do
      [address] -> address?.(address)
      [address, size] -> address?.(address) and decimal?(size, max)
      _ -> false
    end
  end

  defp ipv4_address?(value) do
    parts = String.split(value, ".")
    length(parts) == 4 and Enum.all?(parts, &decimal?(&1, 255))
  end

  # The parser also takes zones, as in "fe80::1%eth0", which are not part of an
  # address in CIDR notation.
  defp ipv6_address?(value) do
    not String.contains?(value, "%") and
      match?({:ok, _}, value |> String.to_charlist() |> :inet.parse_ipv6strict_address())
  end

  # Without leading zeros, which some programs read as octal.
  defp decimal?("0", _max), do: true

  defp decimal?(<<first, _::binary>> = text, max) when first in ?1..?9 and byte_size(text) <= 3,
    do: match?({number, ""} when number <= max, Integer.parse(text))

  defp decimal?(_text, _max), do: false

  defp label?(label) do
    if label =~ ~r/[^\x00-\x7F]/,
      do: label =~ ~r/\A[\p{L}\p{M}\p{N}_\x{00B7}\x{200C}\x{200D}-]+\z/u,
      else: label =~ ~r/\A[A-Za-z0-9_-]{1,63}\z/
  end

  # The text with each quoted part replaced by one character. It is empty if a
  # quote is not closed, or if there are angle brackets around the address.
  defp unquoted(<<?", rest::binary>>, acc), do: quoted(rest, acc)
  defp unquoted(<<char, _::binary>>, _acc) when char in ~c"<>", do: ""
  defp unquoted(<<char, rest::binary>>, acc), do: unquoted(rest, <<acc::binary, char>>)
  defp unquoted("", acc), do: acc

  defp quoted(<<?\\, _, rest::binary>>, acc), do: quoted(rest, acc)
  defp quoted(<<?", rest::binary>>, acc), do: unquoted(rest, acc <> "q")
  defp quoted(<<_, rest::binary>>, acc), do: quoted(rest, acc)
  defp quoted("", _acc), do: ""
end
