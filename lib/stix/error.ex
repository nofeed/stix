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
  """

  @type reason ::
          :required
          | :unknown_property
          | :standard_property
          | :reserved
          | :empty
          | :immutable
          | :revoked
          | :different_objects
          | :not_a_stix_object
          | {:expected, term()}
          | {:any_of, [String.t()]}
          | {:only_one_of, [String.t()]}
          | {:not_before, String.t()}
          | {:after, String.t()}
          | {:invalid_json, term()}
          | {:not_encodable, Exception.t()}

  @type path :: [String.t() | non_neg_integer()]
  @type t :: %__MODULE__{reason: reason(), path: path()}

  defexception [:reason, path: []]

  @impl true
  def message(%__MODULE__{reason: reason, path: []}), do: describe(reason)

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
  defp describe(:not_a_stix_object), do: "is not a STIX Object"
  defp describe({:expected, type}), do: "expected #{inspect(type)}"
  defp describe({:any_of, names}), do: "needs at least one of #{Enum.join(names, ", ")}"
  defp describe({:only_one_of, names}), do: "needs exactly one of #{Enum.join(names, ", ")}"
  defp describe({:not_before, name}), do: "must not be earlier than #{name}"
  defp describe({:after, name}), do: "must be later than #{name}"
  defp describe({:invalid_json, reason}), do: "invalid JSON: #{inspect(reason)}"
  defp describe({:not_encodable, exception}), do: Exception.message(exception)
end
