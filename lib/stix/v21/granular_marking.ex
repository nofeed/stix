defmodule Stix.V21.GranularMarking do
  @moduledoc """
  A data or language marking on parts of an object (section 7.2.3).

  The `selectors` of an object's markings must select content that the object has.

      iex> Stix.V21.GranularMarking.new!(lang: "de", selectors: ["description"]).lang
      "de"
  """

  alias Stix.Error
  alias Stix.V21.Schema

  use Schema,
    required: [selectors: {:list, :selector}],
    optional: [lang: :language, marking_ref: {:identifier, {:only, ["marking-definition"]}}]

  @impl true
  def validate(%__MODULE__{lang: lang, marking_ref: ref}) when is_nil(lang) != is_nil(ref),
    do: :ok

  def validate(%__MODULE__{}), do: Error.new({:only_one_of, ["lang", "marking_ref"]})

  @doc false
  # Every selector in an object's `granular_markings` must select content of the
  # object's JSON. Only that shows what is in custom properties and extensions.
  @spec check_selectors(struct(), [t()] | nil) :: :ok | {:error, Error.t()}
  def check_selectors(_object, nil), do: :ok

  def check_selectors(object, markings) do
    case Schema.encode(object) do
      {:ok, text} -> check_json(text, markings)
      # This says which value cannot be encoded, when it is a JSON value.
      {:error, error} -> with :ok <- Schema.check_json_values(object), do: {:error, error}
    end
  end

  defp check_json(text, markings) do
    # Lists become tuples, to find each index in constant time.
    {json, _acc, ""} =
      JSON.decode(text, [], array_finish: &{&1 |> Enum.reverse() |> List.to_tuple(), &2})

    invalid =
      for {marking, i} <- Enum.with_index(markings),
          {selector, j} <- Enum.with_index(marking.selectors),
          not selects?(json, String.split(selector, ".")),
          do: ["granular_markings", i, "selectors", j]

    case invalid do
      [] -> :ok
      [path | _] -> Error.new(:selects_nothing, path)
    end
  end

  defp selects?(_value, []), do: true

  defp selects?(value, ["[" <> index | rest]) do
    {index, "]"} = Integer.parse(index)
    is_tuple(value) and index < tuple_size(value) and selects?(elem(value, index), rest)
  end

  defp selects?(%{} = map, [name | rest]) when is_map_key(map, name),
    do: map |> Map.fetch!(name) |> selects?(rest)

  defp selects?(_value, _components), do: false
end
