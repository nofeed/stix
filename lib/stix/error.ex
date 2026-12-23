defmodule Stix.Error do
  @moduledoc """
  The single error type returned (or raised, by `!` functions) by this library.

  `reason` is meant to be matched on and `path` locates the offending property
  using JSON property names and zero-based list indexes:

      iex> {:error, error} = Stix.decode(~s({"type": "identity", "id": "identity--1"}))
      iex> {error.reason, error.path}
      {:required, ["spec_version"]}
      iex> Exception.message(error)
      "spec_version: is required"

  Errors in the text of a pattern have no path, but a `position` in it: the number
  of bytes before what is wrong.
  """

  @typedoc """
  What a value should have been.

  `:atom_keys` is about the attributes given to `new/1`, and
  `:unsupported_type` about a `Stix.V21.Unsupported` whose type has its own module.
  """
  @type expected ::
          :atom_keys
          | :boolean
          | :capec_id
          | :cve_id
          | :domain_name
          | :email_address
          | :extension_key
          | :float
          | :binary
          | :integer
          | :non_negative_integer
          | :hash
          | :hash_name
          | :hex
          | :ipv4_address
          | :ipv6_address
          | :json_value
          | :language
          | :list
          | :map_with_string_keys
          | :millisecond_timestamp
          | :object
          | :property_name
          | :relationship_type
          | :second_timestamp
          | :selector
          | :string
          | :timestamp
          | :unsupported_type
          | :url
          | {:const, term()}
          | {:one_of, [String.t()]}
          | {:integer, Range.t()}
          | {:any, [expected(), ...]}
          | {:identifier, {:only | :except, [type_name :: String.t()]}}

  @type reason ::
          :required
          | :unknown_property
          | :standard_property
          | :reserved
          | :empty
          | :immutable
          | :revoked
          | :different_objects
          | :conflicting_content
          | :not_a_stix_object
          | :circular
          | :selects_nothing
          | :not_in_published_tlp
          | :invalid_pattern
          | :unsupported_value
          | {:unsupported, :until_1_0}
          | {:expected, expected()}
          | {:any_of, [String.t()]}
          | {:only_one_of, [String.t()]}
          | {:only_with, property :: String.t(), value :: String.t()}
          | {:without, property :: String.t()}
          | {:not_before, String.t()}
          | {:after, String.t()}
          | {:duplicate_key, String.t()}
          | {:invalid_json, term()}
          | {:not_encodable, Exception.t()}

  @type path :: [String.t() | non_neg_integer()]
  @type t :: %__MODULE__{reason: reason(), path: path(), position: non_neg_integer() | nil}

  defexception [:reason, :position, path: []]

  @impl true
  def message(%__MODULE__{reason: reason, path: [], position: nil}), do: describe(reason)

  def message(%__MODULE__{reason: reason, path: [], position: position}),
    do: "at byte #{position}: #{describe(reason)}"

  def message(%__MODULE__{reason: reason, path: [root | rest]}) do
    "#{root}#{Enum.map(rest, &segment/1)}: #{describe(reason)}"
  end

  @doc false
  @spec new(reason(), path()) :: {:error, t()}
  def new(reason, path \\ []), do: {:error, %__MODULE__{reason: reason, path: path}}

  @doc false
  @spec at(t(), String.t() | non_neg_integer()) :: {:error, t()}
  def at(%__MODULE__{} = error, key), do: {:error, %{error | path: [key | error.path]}}

  @doc false
  @spec unwrap!({:ok, value} | {:error, t()}) :: value when value: var
  def unwrap!({:ok, value}), do: value
  def unwrap!({:error, %__MODULE__{} = error}), do: raise(error)

  defp segment(index) when is_integer(index), do: "[#{index}]"
  defp segment(name), do: ".#{name}"

  defp describe(:required), do: "is required"
  defp describe(:unknown_property), do: "is not a property of this object"
  defp describe(:standard_property), do: "is a standard property and cannot be custom"
  defp describe(:reserved), do: "is reserved by STIX and cannot be used"
  defp describe(:empty), do: "must not be empty"
  defp describe(:immutable), do: "cannot change between versions"
  defp describe(:revoked), do: "object is revoked and cannot have new versions"
  defp describe(:different_objects), do: "objects do not share the same id"
  defp describe(:conflicting_content), do: "is shared by objects with different content"
  defp describe(:not_a_stix_object), do: "is not a STIX Object"
  defp describe(:circular), do: "refers to the marking definition that it is in"
  defp describe(:selects_nothing), do: "does not select any content of the object"
  defp describe(:not_in_published_tlp), do: "is not in the published TLP definition"
  defp describe(:invalid_pattern), do: "is not valid in a STIX pattern"

  defp describe(:unsupported_value),
    do: "is not a value that a cyber-observable can be built from"

  defp describe({:unsupported, :until_1_0}), do: "is not supported until version 1.0"
  defp describe({:expected, expected}), do: "expected #{expectation(expected)}"
  defp describe({:any_of, names}), do: "needs at least one of #{Enum.join(names, ", ")}"
  defp describe({:only_one_of, names}), do: "needs exactly one of #{Enum.join(names, ", ")}"

  defp describe({:without, property}), do: "is not allowed without #{property}"

  defp describe({:only_with, property, value}),
    do: "is only allowed when #{property} has #{value}"

  defp describe({:not_before, name}), do: "must not be earlier than #{name}"
  defp describe({:after, name}), do: "must be later than #{name}"
  defp describe({:duplicate_key, key}), do: "the key #{inspect(key)} is repeated in a JSON object"
  defp describe({:invalid_json, reason}), do: "invalid JSON: #{inspect(reason)}"
  defp describe({:not_encodable, exception}), do: Exception.message(exception)

  defp expectation(:atom_keys), do: "attribute names to be atoms"
  defp expectation(:boolean), do: "a boolean"
  defp expectation(:capec_id), do: "an id like CAPEC-163"

  defp expectation(:cve_id), do: "an id like CVE-2014-0160"

  defp expectation(:domain_name), do: "a domain name"
  defp expectation(:email_address), do: "an email address without a display name"

  defp expectation(:extension_key),
    do: "an extension-definition identifier or a name ending in -ext"

  defp expectation(:hash), do: "a hash of the right length and format"
  defp expectation(:hash_name), do: "a hash name of 3-250 letters, digits, hyphens or underscores"
  defp expectation(:hex), do: "an even number of hexadecimal digits"
  defp expectation(:ipv4_address), do: "an IPv4 address, or a range in CIDR notation"
  defp expectation(:ipv6_address), do: "an IPv6 address, or a range in CIDR notation"
  defp expectation(:json_value), do: "a JSON value"
  defp expectation(:language), do: "an RFC 5646 language tag"
  defp expectation(:list), do: "a list"
  defp expectation(:float), do: "a number"
  defp expectation(:binary), do: "base64 text"
  defp expectation(:integer), do: "an integer from -(2^53 - 1) to 2^53 - 1"
  defp expectation(:non_negative_integer), do: "an integer from 0 to 2^53 - 1"
  defp expectation(:map_with_string_keys), do: "a map with string keys"

  defp expectation(:millisecond_timestamp),
    do: "an RFC 3339 timestamp in UTC with at least millisecond precision"

  defp expectation(:object), do: "an object"

  defp expectation(:property_name),
    do: "a property name of 3-250 characters of a-z, 0-9 and _, starting with a letter"

  defp expectation(:relationship_type), do: "a relationship type of a-z, 0-9 and hyphens"

  defp expectation(:second_timestamp),
    do: "an RFC 3339 timestamp in UTC without fractions of a second"

  defp expectation(:selector), do: "a granular marking selector"
  defp expectation(:string), do: "a string"
  defp expectation(:timestamp), do: "an RFC 3339 timestamp in UTC"
  defp expectation(:unsupported_type), do: "a type without a module of its own"
  defp expectation(:url), do: "a URL"
  defp expectation({:const, value}), do: JSON.encode!(value)
  defp expectation({:one_of, values}), do: one_of(values)
  defp expectation({:any, types}), do: types |> Enum.map(&expectation/1) |> one_of()
  defp expectation({:integer, first..last//_}), do: "an integer from #{first} to #{last}"
  defp expectation({:identifier, {:only, types}}), do: "an identifier of type #{one_of(types)}"
  defp expectation({:identifier, {:except, []}}), do: "an identifier"

  defp expectation({:identifier, {:except, types}}),
    do: "an identifier of a type other than #{one_of(types)}"

  defp one_of(values), do: Enum.join(values, " or ")
end
