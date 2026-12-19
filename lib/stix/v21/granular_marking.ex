defmodule Stix.V21.GranularMarking do
  @moduledoc """
  A data or language marking on parts of an object (section 7.2.3).

  Only the syntax of `selectors` is checked, not that they point to content
  present in the object.

      iex> Stix.V21.GranularMarking.new!(lang: "de", selectors: ["description"]).lang
      "de"
  """

  use Stix.V21.Schema,
    required: [selectors: {:list, :selector}],
    optional: [lang: :language, marking_ref: {:identifier, {:only, ["marking-definition"]}}]

  @impl true
  def validate(%__MODULE__{lang: lang, marking_ref: ref}) when is_nil(lang) != is_nil(ref),
    do: :ok

  def validate(%__MODULE__{}), do: Stix.Error.new({:only_one_of, ["lang", "marking_ref"]})
end
