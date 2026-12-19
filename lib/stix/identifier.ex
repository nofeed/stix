defmodule Stix.Identifier do
  @moduledoc """
  STIX identifiers: `<object-type>--<UUID>` (STIX 2.1 section 2.9).

  Generated identifiers use UUIDv4. Validation accepts every RFC 4122 version,
  because the specification only says that UUIDv4 SHOULD be used.
  """

  @type t :: String.t()

  # "--" plus the 36 characters of a UUID.
  @suffix_size 38

  @doc """
  Generates an identifier with a random UUIDv4.

      iex> "indicator--" <> uuid = Stix.Identifier.generate("indicator")
      iex> byte_size(uuid)
      36
  """
  @spec generate(String.t()) :: t()
  def generate(type) do
    <<a::48, _::4, b::12, _::2, c::62>> = :crypto.strong_rand_bytes(16)
    hex = Base.encode16(<<a::48, 4::4, b::12, 2::2, c::62>>, case: :lower)

    <<p1::binary-8, p2::binary-4, p3::binary-4, p4::binary-4, p5::binary-12>> = hex
    "#{type}--#{p1}-#{p2}-#{p3}-#{p4}-#{p5}"
  end

  @doc """
  Returns the object type of a valid identifier, or `:error`.

      iex> Stix.Identifier.type("indicator--8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f")
      {:ok, "indicator"}
      iex> Stix.Identifier.type("indicator--1")
      :error
  """
  @spec type(term()) :: {:ok, String.t()} | :error
  def type(id) when is_binary(id) and byte_size(id) > @suffix_size do
    with <<type::binary-size(byte_size(^id) - @suffix_size), "--", uuid::binary>> <- id,
         true <- type_name?(type) and uuid?(uuid) do
      {:ok, type}
    else
      _ -> :error
    end
  end

  def type(_id), do: :error

  # Section 3.1: lowercase words separated by single hyphens, 3 to 250 characters.
  defp type_name?(<<first, rest::binary>> = type) when first in ?a..?z,
    do: byte_size(type) in 3..250 and words?(rest)

  defp type_name?(_type), do: false

  # Binary matching, because a regular expression is much slower here and every
  # reference in every object passes through it.
  defp words?(<<?-, char, rest::binary>>) when char in ?a..?z or char in ?0..?9, do: words?(rest)
  defp words?(<<char, rest::binary>>) when char in ?a..?z or char in ?0..?9, do: words?(rest)
  defp words?(rest), do: rest == ""

  defp uuid?(
         <<a::binary-8, "-", b::binary-4, "-", version, c::binary-3, "-", variant, d::binary-3,
           "-", e::binary-12>>
       )
       when version in ?1..?5 and variant in ~c"89abAB" do
    Base.valid16?(a <> b <> c <> d <> e, case: :mixed)
  end

  defp uuid?(_uuid), do: false
end
