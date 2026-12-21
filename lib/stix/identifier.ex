defmodule Stix.Identifier do
  @moduledoc """
  STIX identifiers: `<object-type>--<UUID>` (STIX 2.1 section 2.9).

  Generated identifiers use UUIDv4, or UUIDv5 if they are computed from the content
  of a cyber-observable. Validation accepts every RFC 9562 version, because the
  specification only says that these SHOULD be used.
  """

  @type t :: String.t()

  # For the identifiers of cyber-observables.
  @namespace Base.decode16!("00abedb4aa42466c9c01fed23315a9b7", case: :lower)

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
    format(type, 4, :crypto.strong_rand_bytes(16))
  end

  @doc false
  # The UUIDv5 of `name`, the canonical JSON of the properties that contribute.
  @spec generate(String.t(), String.t()) :: t()
  def generate(type, name) do
    <<hash::binary-16, _::binary>> = :crypto.hash(:sha, @namespace <> name)
    format(type, 5, hash)
  end

  @doc false
  # The UUID version of a valid identifier.
  @spec version(t()) :: 1..8
  def version(id) do
    <<digit, _::binary>> = binary_part(id, byte_size(id), -22)
    digit - ?0
  end

  defp format(type, version, <<a::48, _::4, b::12, _::2, c::62>>) do
    hex = Base.encode16(<<a::48, version::4, b::12, 2::2, c::62>>, case: :lower)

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

  @doc false
  # Section 3.1: lowercase words separated by single hyphens, 3 to 250 characters.
  @spec type_name?(term()) :: boolean()
  def type_name?(<<first, rest::binary>> = type) when first in ?a..?z,
    do: byte_size(type) in 3..250 and words?(rest)

  def type_name?(_type), do: false

  # Binary matching, because a regular expression is much slower here and every
  # reference in every object passes through it.
  defp words?(<<?-, char, rest::binary>>) when char in ?a..?z or char in ?0..?9, do: words?(rest)
  defp words?(<<char, rest::binary>>) when char in ?a..?z or char in ?0..?9, do: words?(rest)
  defp words?(rest), do: rest == ""

  defp uuid?(
         <<a::binary-8, "-", b::binary-4, "-", version, c::binary-3, "-", variant, d::binary-3,
           "-", e::binary-12>>
       )
       when version in ?1..?8 and variant in ~c"89abAB" do
    Base.valid16?(a <> b <> c <> d <> e, case: :mixed)
  end

  defp uuid?(_uuid), do: false
end
