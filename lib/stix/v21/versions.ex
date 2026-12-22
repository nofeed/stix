defmodule Stix.V21.Versions do
  @moduledoc false
  # Sets of versions of objects (section 3.6), called through `Stix`.
  #
  # Versions of one object rank by whether they are revoked, because revocation
  # is permanent, then by `modified` as an instant. Versions that rank the same
  # but differ rank by their canonical JSON (RFC 8785), so that the result never
  # depends on the order of the input. Objects without versions, such as
  # cyber-observables and marking definitions, have no `modified`, so only their
  # canonical JSON ranks them.
  #
  # Only an object's producer creates its versions, so `latest_version/1` refuses
  # versions that differ in `created` or `created_by_ref`. The other functions
  # rank them as any others, and `version_conflicts/1` lists them.

  alias Stix.{CanonicalJSON, Error, Timestamp}
  alias Stix.V21.{Bundle, Schema, Unsupported}

  @spec latest_version([Stix.object()]) :: {:ok, Stix.object()} | {:error, Error.t()}
  def latest_version([]), do: Error.new(:empty)

  def latest_version([first | _] = versions) do
    id = id(first)

    cond do
      Enum.any?(versions, &(id(&1) != id)) -> Error.new(:different_objects, ["id"])
      path = List.first(changed(versions)) -> Error.new(:immutable, path)
      true -> {:ok, latest(versions)}
    end
  end

  @spec latest_versions([Stix.object()]) :: [Stix.object()]
  def latest_versions(objects) when is_list(objects) do
    objects |> Enum.group_by(&id/1) |> Enum.sort() |> Enum.map(fn {_id, all} -> latest(all) end)
  end

  @spec merge_versions([Stix.object()], [Stix.object()]) :: [Stix.object()]
  def merge_versions(objects, others) when is_list(objects) and is_list(others) do
    (objects ++ others)
    |> Enum.group_by(&{id(&1), modified(&1)})
    |> Enum.sort()
    |> Enum.map(fn {_version, all} -> latest(all) end)
  end

  @spec version_conflicts([Stix.object()]) :: [{String.t(), Error.t()}]
  def version_conflicts(objects) when is_list(objects) do
    for {id, versions} <- objects |> Enum.group_by(&id/1) |> Enum.sort(),
        {reason, path} <- conflicts(versions),
        do: {id, %Error{reason: reason, path: path}}
  end

  defp conflicts(versions) do
    # A revocation without a `modified` is not later or earlier than any version.
    revoked =
      for version <- versions, revoked?(version), at = modified(version), at != nil, do: at

    # Canonical JSON only for versions that share a `modified`.
    same_modified? =
      versions
      |> Enum.group_by(&modified/1)
      |> Enum.any?(fn {_modified, same} ->
        match?([_, _ | _], same) and distinct?(same, &canonical/1)
      end)

    checks = [
      {{:conflicting_content, if(modified(hd(versions)), do: ["modified"], else: ["id"])},
       same_modified?},
      # A version that is not revoked, later than a revoked one.
      {{:revoked, ["revoked"]},
       revoked != [] and
         Enum.any?(versions, &(not revoked?(&1) and modified(&1) > Enum.min(revoked)))}
    ]

    for(path <- changed(versions), do: {:immutable, path}) ++
      for({conflict, true} <- checks, do: conflict)
  end

  # The paths of `created` and `created_by_ref` if the versions differ in them,
  # which section 3.6 forbids.
  defp changed(versions) do
    for {path, value} <- [
          {["created"], &instant(property(&1, :created))},
          {["created_by_ref"], &property(&1, :created_by_ref)}
        ],
        distinct?(versions, value),
        do: path
  end

  defp distinct?(versions, value), do: versions |> Enum.map(value) |> Enum.uniq() |> length() > 1

  # The version that ranks highest. Of versions that rank the same, copies count
  # once, and canonical JSON ranks those left.
  defp latest(versions) do
    rank = &{revoked?(&1), modified(&1)}
    top = versions |> Enum.map(rank) |> Enum.max()

    case versions |> Enum.filter(&(rank.(&1) == top)) |> Enum.uniq() do
      [latest] -> latest
      tied -> Enum.max_by(tied, &canonical/1)
    end
  end

  defp id(%Bundle{}), do: raise(ArgumentError, "expected STIX Objects, got a bundle")
  defp id(%_{id: id}) when is_binary(id), do: id
  defp id(other), do: raise(ArgumentError, "expected STIX Objects, got: #{inspect(other)}")

  # `modified` as an instant, or nil for objects without versions. A `modified`
  # that is not a timestamp, which only objects of types that are not modelled
  # can have, counts as none: as text it would rank above every instant.
  defp modified(object) do
    case instant(property(object, :modified)) do
      {_seconds, _fraction} = instant -> instant
      _other -> nil
    end
  end

  defp revoked?(object), do: property(object, :revoked) == true

  # Objects of types that are not modelled have their properties in `custom`.
  defp property(%Unsupported{custom: custom}, name), do: Map.get(custom, Atom.to_string(name))
  defp property(object, name), do: Map.get(object, name)

  # A timestamp as a term that sorts and compares as its instant: trailing zeros
  # of the fraction do not count. Anything else is left as it is.
  defp instant(%Timestamp{} = timestamp), do: Timestamp.instant(timestamp)

  defp instant(text) when is_binary(text) do
    case Timestamp.parse(text) do
      {:ok, timestamp} -> instant(timestamp)
      {:error, _error} -> text
    end
  end

  defp instant(value), do: value

  defp canonical(object) do
    object |> Schema.encode() |> Error.unwrap!() |> JSON.decode!() |> CanonicalJSON.encode()
  end
end
