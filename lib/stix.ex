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
  Decodes JSON, with the options of `Stix.V21.Bundle.decode/2`; `decode/1` uses
  their defaults. A single object is decoded as `Stix.V21.decode/2` does, and
  `mode: :partial` needs a bundle.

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
      case checked[:mode] do
        :strict -> V21.decode(value, Keyword.delete(opts, :mode))
        :partial -> V21.Bundle.decode(value, opts)
      end
    end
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

  @doc """
  Returns the current version of an object, from a list of its versions,
  assuming that every version comes from the object's producer, who alone may
  create its versions (section 3.6). Versions from several sources go through
  `version_conflicts/1` first: drop or handle the ids it reports as
  `:immutable`.

  The current version is the one with the latest `modified`, compared as an
  instant. A revoked version is current over any version that is not revoked,
  whatever their `modified`, because revocation is permanent. Of versions with
  the same `modified` and different content, the one whose canonical JSON
  (RFC 8785) sorts last is current, whatever the order of the list. Objects
  without versions, such as cyber-observables and marking definitions, are
  ranked by their canonical JSON alone. `version_conflicts/1` lists such
  versions.

  The list must not be empty, every version must have the same `id`, and
  versions that differ in `created` or `created_by_ref` give an `:immutable`
  error at it. Bundles raise `ArgumentError`.

      iex> identity = Stix.V21.Identity.new!(name: "ACME")
      iex> renamed = Stix.new_version!(identity, name: "ACME, Inc.")
      iex> revoked = Stix.revoke!(renamed)
      iex> Stix.latest_version([renamed, identity]) == {:ok, renamed}
      true
      iex> Stix.latest_version([revoked, renamed, identity]) == {:ok, revoked}
      true
      iex> {:error, error} = Stix.latest_version([])
      iex> error.reason
      :empty
  """
  @spec latest_version([object()]) :: {:ok, object()} | {:error, Error.t()}
  defdelegate latest_version(versions), to: V21.Versions

  @doc "Like `latest_version/1`, but raises `Stix.Error`."
  @spec latest_version!([object()]) :: object()
  def latest_version!(versions), do: versions |> latest_version() |> Error.unwrap!()

  @doc """
  Returns the current version of each object in a list, ordered by `id`,
  assuming that every version comes from the object's producer. Versions from
  several sources go through `version_conflicts/1` first: drop or handle the
  ids it reports as `:immutable`.

  Each is chosen as by `latest_version/1`, whatever the order of the list, but
  versions that differ in `created` or `created_by_ref` are ranked as any
  others.

      iex> identity = Stix.V21.Identity.new!(name: "ACME")
      iex> renamed = Stix.new_version!(identity, name: "ACME, Inc.")
      iex> address = Stix.V21.IPv4Addr.new!(value: "198.51.100.3")
      iex> Stix.latest_versions([address, renamed, identity, address]) == [renamed, address]
      true

  A version that another creator revoked wins unless it is dropped:

      iex> creator = "identity--11b76a96-5d2b-45e0-8a5a-f6994f370731"
      iex> identity = Stix.V21.Identity.new!(name: "ACME", created_by_ref: creator)
      iex> other = "identity--22222222-2222-4222-8222-222222222222"
      iex> forged = %{identity | created_by_ref: other, revoked: true}
      iex> received = [identity, forged]
      iex> Stix.latest_versions(received) == [forged]
      true
      iex> changed = for {id, %Stix.Error{reason: :immutable}} <- Stix.version_conflicts(received), do: id
      iex> Stix.latest_versions(Enum.reject(received, &(&1.id in changed)))
      []
  """
  @spec latest_versions([object()]) :: [object()]
  defdelegate latest_versions(objects), to: V21.Versions

  @doc """
  Merges two lists of versions of any objects into one, ordered by `id` and
  `modified`, assuming that every version comes from the object's producer.
  Versions from several sources go through `version_conflicts/1` first: drop
  or handle the ids it reports as `:immutable`.

  Each version is kept once. Of versions with the same `id` and `modified`,
  and of objects without versions with the same `id`, the one that
  `latest_version/1` would choose is kept. The result does not depend on the
  order of either list, or of the arguments, and merging it again with either
  list changes nothing.

      iex> identity = Stix.V21.Identity.new!(name: "ACME")
      iex> renamed = Stix.new_version!(identity, name: "ACME, Inc.")
      iex> Stix.merge_versions([renamed, identity], [identity]) == [identity, renamed]
      true
  """
  @spec merge_versions([object()], [object()]) :: [object()]
  defdelegate merge_versions(objects, others), to: V21.Versions

  @doc """
  Lists what makes the versions in a list inconsistent, as pairs of an `id`
  and an error. The functions above accept such versions, and this tells which
  they are:

    * `:immutable` at `created` or `created_by_ref`, if versions of one object
      differ in it, which section 3.6 forbids.

    * `:revoked` at `revoked`, if a version that is not revoked is later than
      a revoked one. It came after the revocation, or was received in the wrong
      order, and `latest_version/1` does not choose it.

    * `:conflicting_content` at `modified`, if versions with the same
      `modified` differ; at `id`, if objects without versions with the same
      `id` differ. Cyber-observables with the same `id` and different content
      are only listed here: they are not an error in the functions above, which
      keep the one that `latest_version/1` chooses.

      iex> identity = Stix.V21.Identity.new!(name: "ACME")
      iex> revoked = Stix.revoke!(identity)
      iex> later =
      ...>   Stix.V21.Identity.new!(
      ...>     id: identity.id,
      ...>     created: identity.created,
      ...>     modified: "2999-01-01T00:00:00.000Z",
      ...>     name: "ACME"
      ...>   )
      iex> [{id, error}] = Stix.version_conflicts([identity, revoked, later])
      iex> {id == identity.id, error.reason, error.path}
      {true, :revoked, ["revoked"]}
  """
  @spec version_conflicts([object()]) :: [{String.t(), Error.t()}]
  defdelegate version_conflicts(objects), to: V21.Versions
end
