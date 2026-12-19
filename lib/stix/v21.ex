defmodule Stix.V21 do
  @moduledoc """
  STIX 2.1 objects, decoded from maps by their `"type"`.

  Use `Stix.decode/1` for JSON text.
  """

  alias Stix.Error

  alias Stix.V21.{
    AttackPattern,
    Bundle,
    Identity,
    Indicator,
    Malware,
    Relationship,
    Schema,
    Sighting,
    ThreatActor,
    Unsupported
  }

  @type t ::
          AttackPattern.t()
          | Bundle.t()
          | Identity.t()
          | Indicator.t()
          | Malware.t()
          | Relationship.t()
          | Sighting.t()
          | ThreatActor.t()
          | Unsupported.t()

  @doc """
  Validates decoded JSON into the struct for its type.

  Types that are not modelled yet become `Stix.V21.Unsupported`. Also takes a
  struct, to validate it again after updating it directly.

      iex> {:error, error} = Stix.V21.decode(%{"id" => "identity--1"})
      iex> {error.reason, error.path}
      {:required, ["type"]}
  """
  @spec decode(term()) :: {:ok, t()} | {:error, Error.t()}
  def decode(%_{} = struct) do
    with {:ok, map} <- Schema.checked_map(struct), do: decode(map)
  end

  def decode(%{"type" => "attack-pattern"} = map), do: AttackPattern.decode(map)
  def decode(%{"type" => "bundle"} = map), do: Bundle.decode(map)
  def decode(%{"type" => "identity"} = map), do: Identity.decode(map)
  def decode(%{"type" => "indicator"} = map), do: Indicator.decode(map)
  def decode(%{"type" => "malware"} = map), do: Malware.decode(map)
  def decode(%{"type" => "relationship"} = map), do: Relationship.decode(map)
  def decode(%{"type" => "sighting"} = map), do: Sighting.decode(map)
  def decode(%{"type" => "threat-actor"} = map), do: ThreatActor.decode(map)
  def decode(value), do: Unsupported.from_map(value)

  @doc "Like `decode/1`, but raises `Stix.Error`."
  @spec decode!(term()) :: t()
  def decode!(value), do: value |> decode() |> Error.unwrap!()
end
