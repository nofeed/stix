defmodule Stix do
  @moduledoc """
  Reads, builds, versions and writes STIX 2.1 content.

  This module works on JSON text and on any STIX object. The objects live in
  modules namespaced by specification version, such as `Stix.V21.Indicator`.

      iex> {:ok, identity} = Stix.V21.Identity.new(name: "ACME", identity_class: "organization")
      iex> {:ok, json} = Stix.encode(identity)
      iex> Stix.decode(json) == {:ok, identity}
      true
  """

  alias Stix.{Error, V21, Versioned}

  @type object :: V21.t()

  @doc """
  Decodes a JSON STIX object or bundle.

      iex> json = ~s({"type": "bundle", "id": "bundle--5d0092c5-5f74-4287-9642-33f4c354e56d"})
      iex> {:ok, bundle} = Stix.decode(json)
      iex> bundle.id
      "bundle--5d0092c5-5f74-4287-9642-33f4c354e56d"

      iex> {:error, %Stix.Error{reason: {:invalid_json, _}}} = Stix.decode("{")

  An object with a repeated key is an error, because JSON parsers disagree on
  which of the values counts.

  The text, the parsed JSON and the structs are all held in memory, a few times
  the size of the input. Limit the size of what comes from the network first.
  """
  @spec decode(String.t()) :: {:ok, object()} | {:error, Error.t()}
  def decode(json) when is_binary(json), do: decode(json, [])

  @doc """
  Decodes JSON, with these options; `decode/1` uses their defaults.

    * `:mode`: `:strict`, the default, returns the first error. `:partial` takes
      a bundle and leaves out its invalid objects. It returns the index and the
      error of each of those; see `Stix.V21.Bundle.decode/2`.

    * `:extension_definitions`, a list of `Stix.V21.ExtensionDefinition`. The
      extensions of the objects whose definition is known must have an
      `extension_type` that it lists. In a bundle, the definitions among its
      objects are known too, and those given win over them. Nothing is fetched.

    * `:types`, a list of modules of custom types; see `Stix.V21.CustomObject`.
      The default is the list in the application environment.

  Options that are not a keyword list, and any other option or mode, raise
  `ArgumentError`.

      iex> json = ~s({"type": "bundle", "id": "bundle--5d0092c5-5f74-4287-9642-33f4c354e56d",
      ...>            "objects": [{"type": "identity"}]})
      iex> {:ok, bundle, [{0, error}]} = Stix.decode(json, mode: :partial)
      iex> {bundle.objects, Exception.message(error)}
      {nil, "objects[0].spec_version: is required"}
  """
  @spec decode(String.t(), mode: :strict | :partial) ::
          {:ok, object()}
          | {:ok, V21.Bundle.t(), [{non_neg_integer(), Error.t()}]}
          | {:error, Error.t()}
  def decode(json, opts) when is_binary(json) do
    checked = V21.Bundle.options!(opts, V21.Bundle.decode_options())

    with {:ok, value} <- parse(json) do
      case {checked[:mode], value} do
        # A bundle's own extension definitions must not win over those given.
        {:strict, %{"type" => "bundle"}} ->
          V21.Bundle.decode(value, opts)

        {:strict, value} ->
          decode_object(value, checked)

        {:partial, value} ->
          V21.Bundle.decode(value, opts)
      end
    end
  end

  defp decode_object(value, checked) do
    with {:ok, value} <- V21.CustomObject.decode_custom(value, checked[:types]),
         {:ok, object} <- V21.decode(value),
         do: V21.Bundle.check_extensions(object, checked[:extension_definitions])
  end

  defp parse(json) do
    case JSON.decode(json, [], object_finish: &finish_object/2) do
      {value, _acc, ""} ->
        {:ok, value}

      {_value, _acc, <<byte, _::binary>> = rest} ->
        Error.new({:invalid_json, {:invalid_byte, byte_size(json) - byte_size(rest), byte}})

      {:error, reason} ->
        Error.new({:invalid_json, reason})
    end
  catch
    {:duplicate_key, _key} = reason -> Error.new(reason)
  end

  defp finish_object(pairs, acc) do
    object = Map.new(pairs)

    if map_size(object) < length(pairs) do
      keys = for {key, _value} <- pairs, do: key
      throw({:duplicate_key, hd(keys -- Map.keys(object))})
    end

    {object, acc}
  end

  @doc "Like `decode/1`, but raises `Stix.Error`."
  @spec decode!(String.t()) :: object()
  def decode!(json), do: json |> decode() |> Error.unwrap!()

  @doc """
  Encodes an object as JSON, omitting absent properties.

  Objects also implement `JSON.Encoder`, so they can be nested in other data.
  """
  @spec encode(object()) :: {:ok, String.t()} | {:error, Error.t()}
  defdelegate encode(object), to: V21.Schema

  @doc "Like `encode/1`, but raises `Stix.Error`."
  @spec encode!(object()) :: String.t()
  def encode!(object), do: object |> encode() |> Error.unwrap!()

  @doc """
  Creates a new version: applies `changes` and moves `modified` forward.

  Set a property to `nil` to remove it. Custom properties change as a whole,
  through `custom`. `type`, `spec_version`, `id`, `created` and
  `created_by_ref` cannot change. Revoked objects cannot have new versions.

  This function, `revoke/1` and `compare_versions/2` raise
  `Protocol.UndefinedError` for bundles, marking definitions and cyber-observables,
  which have no versions, and for `Stix.V21.Unsupported` objects.

      iex> {:ok, identity} = Stix.V21.Identity.new(name: "ACME")
      iex> {:ok, renamed} = Stix.new_version(identity, name: "ACME, Inc.")
      iex> {renamed.name, renamed.id == identity.id, renamed.created == identity.created}
      {"ACME, Inc.", true, true}
      iex> Stix.compare_versions(renamed, identity)
      {:ok, :gt}
  """
  @spec new_version(Versioned.t(), Enumerable.t()) :: {:ok, Versioned.t()} | {:error, Error.t()}
  defdelegate new_version(object, changes), to: Versioned

  @doc "Like `new_version/2`, but raises `Stix.Error`."
  @spec new_version!(Versioned.t(), Enumerable.t()) :: Versioned.t()
  def new_version!(object, changes), do: object |> new_version(changes) |> Error.unwrap!()

  @doc """
  Creates the final, revoked version of an object.

      iex> {:ok, identity} = Stix.V21.Identity.new(name: "ACME")
      iex> {:ok, revoked} = Stix.revoke(identity)
      iex> revoked.revoked
      true
      iex> {:error, error} = Stix.revoke(revoked)
      iex> error.reason
      :revoked
  """
  @spec revoke(Versioned.t()) :: {:ok, Versioned.t()} | {:error, Error.t()}
  def revoke(object), do: new_version(object, revoked: true)

  @doc "Like `revoke/1`, but raises `Stix.Error`."
  @spec revoke!(Versioned.t()) :: Versioned.t()
  def revoke!(object), do: object |> revoke() |> Error.unwrap!()

  @doc """
  Tells whether the first object is an older (`:lt`), the same (`:eq`) or a
  newer (`:gt`) version than the second. Both must have the same `id`.
  """
  @spec compare_versions(Versioned.t(), Versioned.t()) ::
          {:ok, :lt | :eq | :gt} | {:error, Error.t()}
  defdelegate compare_versions(object, other), to: Versioned, as: :compare

  @doc "Like `compare_versions/2`, but raises `Stix.Error`."
  @spec compare_versions!(Versioned.t(), Versioned.t()) :: :lt | :eq | :gt
  def compare_versions!(object, other), do: object |> compare_versions(other) |> Error.unwrap!()
end
