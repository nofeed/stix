defmodule Stix.V21.Property do
  @moduledoc false
  # The STIX data types (section 2): how each is validated and typed.

  alias Stix.{Error, Identifier, Timestamp}
  alias Stix.V21.{Address, ObjectTypes}

  @type type ::
          :string
          | :boolean
          | :timestamp
          | :millisecond_timestamp
          | :url
          | :language
          | :hashes
          | :object
          | :float
          | :integer
          | :non_negative_integer
          | :second_timestamp
          | :property_name
          | :binary
          | :json_value
          | :selector
          | :relationship_type
          | :hex
          | :ipv4_address
          | :ipv6_address
          | :domain_name
          | :email_address
          | {:const, String.t()}
          | {:one_of, [String.t(), ...]}
          | {:integer, Range.t()}
          | {:open_vocab, String.t()}
          | {:identifier, {:only | :except, [String.t()]}}
          | {:struct, module()}
          | {:list, type()}
          | {:dictionary, type()}
          | {:any, [type(), ...]}
          | {:extensions, %{String.t() => module()}}

  # Integers that JSON parsers read exactly (section 2.7).
  @max_integer 9_007_199_254_740_991

  # Validates a value, converting it to its Elixir representation.
  @spec cast(type(), term()) :: {:ok, term()} | {:error, Error.t()}
  # The objects of a bundle, which applies its options to all of them. Called
  # like the others, through the module in the type.
  def cast({:struct, Stix.V21 = module}, value), do: module.decode_object(value)
  def cast({:struct, module}, value), do: module.decode(value)
  def cast({:open_vocab, _name}, value), do: cast(:string, value)

  def cast({:list, type}, values), do: list(values, &cast(type, &1))

  def cast({:any, types} = type, value) do
    if Enum.any?(types, &match?({:ok, _}, cast(&1, value))),
      do: {:ok, value},
      else: Error.new({:expected, type})
  end

  def cast(:second_timestamp = type, value) do
    case cast(:timestamp, value) do
      {:ok, %Timestamp{fraction: ""} = timestamp} -> {:ok, timestamp}
      _other -> Error.new({:expected, type})
    end
  end

  # Predefined extensions become structs, and the others stay as they are.
  def cast({:extensions, known}, value) do
    predefined =
      for {key, module} <- known,
          is_map(value),
          is_map_key(value, key),
          do: {key, {key, module, Map.fetch!(value, key)}}

    with {:ok, value} <- cast(:extensions, value),
         {:ok, structs} <- collect(predefined, &decode_extension/1),
         do: {:ok, Map.merge(value, Map.new(structs))}
  end

  def cast(type, value) when type in [:hashes, :extensions, :object], do: cast_map(type, value)
  def cast({:dictionary, _type} = type, value), do: cast_map(type, value)

  # `length/1` fails the guard for an improper list.
  def cast(:json_value = type, [_ | _] = values) when is_integer(length(values)),
    do: cast({:list, type}, values)

  def cast(:json_value = type, %{} = value) do
    if Enum.all?(Map.keys(value), &valid?(:string, &1)),
      do: with({:ok, _} <- collect(Map.to_list(value), &cast(type, &1)), do: {:ok, value}),
      else: Error.new({:expected, type})
  end

  def cast(:timestamp, %Timestamp{} = value), do: {:ok, value}
  def cast(:timestamp, %DateTime{} = value), do: Timestamp.from_datetime(value)
  def cast(:timestamp, value), do: Timestamp.parse(value)

  def cast(:millisecond_timestamp = type, %DateTime{microsecond: {value, precision}} = datetime)
      when precision < 3,
      do: cast(type, %{datetime | microsecond: {value, 3}})

  # Less precise ones are accepted here, and rejected when building.
  def cast(:millisecond_timestamp = type, value),
    do: with({:error, _error} <- cast(:timestamp, value), do: Error.new({:expected, type}))

  def cast(type, value) do
    if valid?(type, value), do: {:ok, value}, else: Error.new({:expected, type})
  end

  defp decode_extension({key, module, extension}),
    do: with({:ok, struct} <- module.decode(extension), do: {:ok, {key, struct}})

  defp cast_map(_type, value) when value == %{}, do: Error.new(:empty)

  defp cast_map(type, value) do
    if string_keys?(value) do
      entries = for {key, _} = entry <- value, do: {key, entry}
      with {:ok, _entries} <- collect(entries, &entry(type, &1)), do: {:ok, value}
    else
      Error.new({:expected, :map_with_string_keys})
    end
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

  # Validates a list, applying `fun` to each value.
  @spec list(term(), (term() -> {:ok, term()} | {:error, Error.t()})) ::
          {:ok, [term()]} | {:error, Error.t()}
  def list([], _fun), do: Error.new(:empty)

  def list([_ | _] = values, fun) do
    if List.improper?(values) do
      Error.new({:expected, :list})
    else
      values
      |> Enum.with_index(fn value, index -> {index, value} end)
      |> collect(fun)
    end
  end

  def list(_value, _fun), do: Error.new({:expected, :list})

  # False for structs, whose keys are atoms.
  @spec string_keys?(term()) :: boolean()
  def string_keys?(value), do: is_map(value) and Enum.all?(Map.keys(value), &is_binary/1)

  # Custom property names (section 3.1).
  @spec name?(String.t()) :: boolean()
  def name?(<<first, rest::binary>>) when first in ?a..?z and byte_size(rest) in 2..249,
    do: name_chars?(rest)

  def name?(_name), do: false

  # Binary matching, because a regular expression is much slower.
  defp name_chars?(<<char, rest::binary>>)
       when char in ?a..?z or char in ?0..?9 or char == ?_,
       do: name_chars?(rest)

  defp name_chars?(rest), do: rest == ""

  defp slug_chars?(<<char, rest::binary>>) when char in ?a..?z or char in ?0..?9 or char == ?-,
    do: slug_chars?(rest)

  defp slug_chars?(rest), do: rest == ""

  defp key_chars?(<<char, rest::binary>>)
       when char in ?a..?z or char in ?A..?Z or char in ?0..?9 or char in ~c"_-",
       do: key_chars?(rest)

  defp key_chars?(rest), do: rest == ""

  # The typespec of a property, as quoted code.
  @spec typespec(type()) :: Macro.t()
  def typespec(:boolean), do: quote(do: boolean())
  def typespec({:integer, first..last//1}), do: quote(do: unquote(first)..unquote(last))
  def typespec({:struct, module}), do: quote(do: unquote(module).t())
  def typespec({:list, type}), do: quote(do: nonempty_list(unquote(typespec(type))))
  def typespec(:hashes), do: quote(do: %{String.t() => String.t()})
  def typespec({:extensions, _known}), do: quote(do: %{String.t() => term()})
  def typespec(:object), do: quote(do: %{String.t() => term()})
  def typespec({:dictionary, type}), do: quote(do: %{String.t() => unquote(typespec(type))})

  def typespec({:any, types}),
    do: types |> Enum.map(&typespec/1) |> Enum.reduce(&{:|, [], [&2, &1]})

  def typespec(:float), do: quote(do: number())
  def typespec(type) when type in [:integer, :non_negative_integer], do: quote(do: integer())

  def typespec(type) when type in [:timestamp, :millisecond_timestamp, :second_timestamp],
    do: quote(do: Stix.Timestamp.t())

  def typespec(_text), do: quote(do: String.t())

  defp valid?({:const, expected}, value), do: value == expected
  defp valid?(:string, value), do: is_binary(value) and String.valid?(value)
  defp valid?(:boolean, value), do: is_boolean(value)
  defp valid?(:float, value), do: is_number(value)
  defp valid?({:one_of, values}, value), do: value in values
  defp valid?(:property_name, value), do: is_binary(value) and name?(value)
  defp valid?(:binary, value), do: is_binary(value) and match?({:ok, _}, Base.decode64(value))

  defp valid?(:json_value, value),
    do: is_number(value) or value in [nil, true, false, []] or valid?(:string, value)

  defp valid?({:integer, range}, value), do: is_integer(value) and value in range
  defp valid?(:integer, value), do: valid?({:integer, -@max_integer..@max_integer}, value)
  defp valid?(:non_negative_integer, value), do: valid?({:integer, 0..@max_integer}, value)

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
    [_before | escapes] = :binary.split(value, "%", [:global])

    match?({:ok, %URI{scheme: <<_, _::binary>>}}, URI.new(value)) and
      Enum.all?(escapes, &escape?/1)
  end

  defp format?(:hex, value), do: value != "" and Base.valid16?(value, case: :mixed)
  defp format?(:ipv4_address, value), do: Address.ipv4?(value)
  defp format?(:ipv6_address, value), do: Address.ipv6?(value)
  defp format?(:domain_name, value), do: Address.domain_name?(value)
  defp format?(:email_address, value), do: Address.email?(value)

  defp format?(:relationship_type, value), do: value != "" and slug_chars?(value)

  # Section 7.2.3: property names, dictionary keys and `[n]` indexes joined by dots.
  # Indexes have at most nine digits, because huge ones cannot be parsed.
  defp format?(:selector, value) do
    [name | components] = String.split(value, ".")

    match?(<<first, _::binary>> when first in ?a..?z, name) and name_chars?(name) and
      Enum.all?(components, &component?/1)
  end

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

  defp escape?(<<digits::binary-2, _::binary>>), do: Base.valid16?(digits, case: :mixed)
  defp escape?(_text), do: false

  defp component?("[" <> index) when byte_size(index) in 2..10 do
    digits = binary_part(index, 0, byte_size(index) - 1)
    index == digits <> "]" and Timestamp.digits?(digits)
  end

  defp component?(name), do: name != "" and key_chars?(name)

  defp entry(:hashes, {name, value}) do
    cond do
      byte_size(name) not in 3..250 or not key_chars?(name) ->
        Error.new({:expected, :hash_name})

      valid?(:string, value) and hash?(name, value) ->
        {:ok, value}

      true ->
        Error.new({:expected, :hash})
    end
  end

  # Extensions with a definition say which kind they are (section 3.2).
  defp entry(:extensions, {"extension-definition--" <> _ = key, value}) do
    with {:ok, _key} <- cast({:identifier, {:only, ["extension-definition"]}}, key),
         :ok <- check_extension_type(value),
         do: {:ok, value}
  end

  defp entry(:extensions, {<<first, _::binary>> = key, value}) when first in ?a..?z do
    if String.ends_with?(key, "-ext") and slug_chars?(key),
      do: {:ok, value},
      else: Error.new({:expected, :extension_key})
  end

  defp entry(:extensions, _entry), do: Error.new({:expected, :extension_key})

  defp entry(:object, {_key, value}), do: {:ok, value}
  defp entry({:dictionary, type}, {_key, value}), do: cast(type, value)

  defp check_extension_type(extension) do
    cond do
      not string_keys?(extension) ->
        Error.new({:expected, :map_with_string_keys})

      not is_map_key(extension, "extension_type") ->
        Error.new(:required, ["extension_type"])

      true ->
        type = {:one_of, ObjectTypes.extension_types()}

        with {:ok, _} <-
               collect([{"extension_type", extension["extension_type"]}], &cast(type, &1)),
             do: :ok
    end
  end

  defp hash?("MD5", value), do: hex?(value, 32)
  defp hash?("SHA-1", value), do: hex?(value, 40)
  defp hash?(name, value) when name in ["SHA-256", "SHA3-256"], do: hex?(value, 64)
  defp hash?(name, value) when name in ["SHA-512", "SHA3-512"], do: hex?(value, 128)
  defp hash?(_name, _value), do: true

  defp hex?(value, size),
    do: byte_size(value) == size and Base.valid16?(value, case: :mixed)
end
