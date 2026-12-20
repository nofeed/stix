defmodule Stix.V21.Property do
  @moduledoc false
  # The STIX data types (section 2): how each is validated and typed.

  alias Stix.{Error, Identifier, Timestamp}

  @type type ::
          :string
          | :boolean
          | :timestamp
          | :millisecond_timestamp
          | :url
          | :language
          | :hashes
          | :extensions
          | :object
          | :selector
          | :relationship_type
          | {:const, String.t()}
          | {:integer, Range.t()}
          | {:open_vocab, String.t()}
          | {:identifier, {:only | :except, [String.t()]}}
          | {:struct, module()}
          | {:list, type()}

  # Validates a value, converting it to its Elixir representation.
  @spec cast(type(), term()) :: {:ok, term()} | {:error, Error.t()}
  def cast({:struct, module}, value), do: module.decode(value)
  def cast({:open_vocab, _name}, value), do: cast(:string, value)

  def cast({:list, _type}, []), do: Error.new(:empty)

  def cast({:list, type}, [_ | _] = values) do
    if List.improper?(values) do
      Error.new({:expected, :list})
    else
      values
      |> Enum.with_index(fn value, index -> {index, value} end)
      |> collect(&cast(type, &1))
    end
  end

  def cast({:list, _type}, _value), do: Error.new({:expected, :list})

  def cast(type, value) when type in [:hashes, :extensions, :object] and value == %{},
    do: Error.new(:empty)

  def cast(type, value) when type in [:hashes, :extensions, :object] do
    if string_keys?(value) do
      entries = for {key, _} = entry <- value, do: {key, entry}
      with {:ok, _entries} <- collect(entries, &entry(type, &1)), do: {:ok, value}
    else
      Error.new({:expected, :map_with_string_keys})
    end
  end

  def cast(:timestamp, %Timestamp{} = value), do: {:ok, value}
  def cast(:timestamp, %DateTime{} = value), do: Timestamp.from_datetime(value)
  def cast(:timestamp, value), do: Timestamp.parse(value)

  def cast(:millisecond_timestamp = type, value) do
    case cast(:timestamp, value) do
      {:ok, %{fraction: <<_::binary-3, _::binary>>} = timestamp} -> {:ok, timestamp}
      _ -> Error.new({:expected, type})
    end
  end

  def cast(type, value) do
    if valid?(type, value), do: {:ok, value}, else: Error.new({:expected, type})
  end

  # Applies `fun` to each value, stopping at the first error and adding that
  # value's key to the error's path.
  @spec collect([{String.t() | non_neg_integer(), value}], (value -> {:ok, result} | error)) ::
          {:ok, [result]} | error
        when value: term(), result: term(), error: {:error, Error.t()}
  def collect([], _fun), do: {:ok, []}

  def collect([{key, value} | rest], fun) do
    case fun.(value) do
      {:ok, result} -> with {:ok, results} <- collect(rest, fun), do: {:ok, [result | results]}
      {:error, error} -> Error.at(error, key)
    end
  end

  # False for structs, whose keys are atoms.
  @spec string_keys?(term()) :: boolean()
  def string_keys?(value), do: is_map(value) and Enum.all?(Map.keys(value), &is_binary/1)

  # Custom property names (section 3.1).
  @spec name?(String.t()) :: boolean()
  def name?(name), do: name =~ ~r/\A[a-z][a-z0-9_]{2,249}\z/

  # The typespec of a property, as quoted code.
  @spec typespec(type()) :: Macro.t()
  def typespec(:boolean), do: quote(do: boolean())
  def typespec({:integer, first..last//1}), do: quote(do: unquote(first)..unquote(last))
  def typespec({:struct, module}), do: quote(do: unquote(module).t())
  def typespec({:list, type}), do: quote(do: nonempty_list(unquote(typespec(type))))
  def typespec(:hashes), do: quote(do: %{String.t() => String.t()})
  def typespec(type) when type in [:extensions, :object], do: quote(do: %{String.t() => term()})

  def typespec(type) when type in [:timestamp, :millisecond_timestamp],
    do: quote(do: Stix.Timestamp.t())

  def typespec(_text), do: quote(do: String.t())

  defp valid?({:const, expected}, value), do: value == expected
  defp valid?(:string, value), do: is_binary(value) and String.valid?(value)
  defp valid?(:boolean, value), do: is_boolean(value)
  defp valid?({:integer, range}, value), do: is_integer(value) and value in range

  defp valid?({:identifier, constraint}, value) do
    case Identifier.type(value) do
      {:ok, type} -> allowed?(constraint, type)
      :error -> false
    end
  end

  defp valid?(type, value), do: valid?(:string, value) and format?(type, value)

  defp allowed?({:only, types}, type), do: type in types
  defp allowed?({:except, types}, type), do: type not in types

  # `URI.new/1` does not check percent-encoding.
  defp format?(:url, value) do
    match?({:ok, %URI{scheme: <<_, _::binary>>}}, URI.new(value)) and
      not (value =~ ~r/%(?![0-9a-fA-F]{2})/)
  end

  defp format?(:relationship_type, value), do: value =~ ~r/\A[a-z0-9-]+\z/

  # Section 7.2.3: property names, dictionary keys and `[n]` indexes joined by dots.
  # Indexes have at most nine digits, because huge ones cannot be parsed.
  defp format?(:selector, value),
    do: value =~ ~r/\A[a-z][a-z0-9_]*(\.([a-zA-Z0-9_-]+|\[[0-9]{1,9}\]))*\z/

  # A well-formed RFC 5646 language tag.
  defp format?(:language, value) do
    value =~
      ~r/\A(
        ([a-z]{2,3}(-[a-z]{3}){0,3}|[a-z]{4,8})         # language
        (-[a-z]{4})?                                    # script
        (-([a-z]{2}|[0-9]{3}))?                         # region
        (-([a-z0-9]{5,8}|[0-9][a-z0-9]{3}))*            # variants
        (-[0-9a-wy-z](-[a-z0-9]{2,8})+)*                # extensions
        (-x(-[a-z0-9]{1,8})+)?                          # private use
        | x(-[a-z0-9]{1,8})+
        | i-(ami|bnn|default|enochian|hak|klingon|lux|mingo|navajo|pwn|tao|tay|tsu)
        | en-gb-oed | sgn-(be-fr|be-nl|ch-de)           # irregular
      )\z/ix
  end

  defp entry(:hashes, {name, value}) do
    cond do
      not (name =~ ~r/\A[a-zA-Z0-9_-]{3,250}\z/) ->
        Error.new({:expected, :hash_name})

      valid?(:string, value) and hash?(name, value) ->
        {:ok, value}

      true ->
        Error.new({:expected, :hash})
    end
  end

  defp entry(:extensions, {"extension-definition--" <> _ = key, value}) do
    with {:ok, _key} <- cast({:identifier, {:only, ["extension-definition"]}}, key),
         do: {:ok, value}
  end

  defp entry(:extensions, {key, value}) do
    if key =~ ~r/\A[a-z][a-z0-9-]*-ext\z/,
      do: {:ok, value},
      else: Error.new({:expected, :extension_key})
  end

  defp entry(:object, {_key, value}), do: {:ok, value}

  defp hash?("MD5", value), do: hex?(value, 32)
  defp hash?("SHA-1", value), do: hex?(value, 40)
  defp hash?(name, value) when name in ["SHA-256", "SHA3-256"], do: hex?(value, 64)
  defp hash?(name, value) when name in ["SHA-512", "SHA3-512"], do: hex?(value, 128)
  defp hash?(_name, _value), do: true

  defp hex?(value, size),
    do: byte_size(value) == size and Base.valid16?(value, case: :mixed)
end
