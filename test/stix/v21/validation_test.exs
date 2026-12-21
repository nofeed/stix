defmodule Stix.V21.ValidationTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Stix.{Error, Generators, V21}
  alias Stix.V21.Vocabulary

  # Objects of every type with versions, as `new/1` takes them: properties by
  # name, and the others in `custom`.
  defp build(module, json) do
    {attributes, custom} =
      Enum.reduce(module.__properties__(), {%{}, json}, fn {name, _presence, _type, key},
                                                           {attributes, custom} ->
        case Map.pop(custom, key) do
          {nil, custom} -> {attributes, custom}
          {value, custom} -> {Map.put(attributes, name, value), custom}
        end
      end)

    module.new(Map.put(attributes, :custom, custom))
  end

  defp versioned, do: member_of(Generators.versioned())

  property "building rejects JSON with one rule broken, at the property" do
    check all module <- versioned(), {json, kind, path, _kept?} <- Generators.mutation(module) do
      path = if kind == :custom_name, do: ["custom" | path], else: path
      assert {:error, %Error{path: ^path}} = build(module, json)
    end
  end

  property "decoding rejects it too, or keeps it and lists it" do
    check all module <- versioned(), {json, _kind, path, kept?} <- Generators.mutation(module) do
      if kept? do
        assert {:ok, object} = V21.decode(json)
        assert {path, json[hd(path)]} in Vocabulary.non_suggested(object)
      else
        assert {:error, %Error{path: ^path}} = V21.decode(json)
      end
    end
  end

  property "the valid JSON that the mutations start from builds and decodes" do
    check all module <- versioned(), json <- Generators.buildable_object(module) do
      assert {:ok, built} = build(module, json)
      assert {:ok, decoded} = V21.decode(json)
      assert decoded == built
    end
  end

  describe "granular markings" do
    property "whose selectors select content build, decode and round-trip" do
      check all module <- versioned(), {json, _paths} <- Generators.marked_object(module) do
        assert {:ok, built} = build(module, json)
        assert {:ok, decoded} = V21.decode(json)
        assert decoded == built
        assert {:ok, text} = Stix.encode(decoded)
        assert JSON.decode!(text) == json
      end
    end

    # Except what `new/1` generates when it is absent.
    property "select nothing once the content is gone" do
      check all module <- versioned(),
                {json, paths} <- Generators.marked_object(module),
                selector <- member_of(Enum.reject(paths, &generated?/1)) do
        json = put_in(json, ["granular_markings", Access.at(0), "selectors"], [selector])
        removed = Map.delete(json, selector |> String.split(".") |> hd())

        assert {:error, _error} = V21.decode(removed)
        assert {:error, _error} = build(module, removed)

        # Or, if the property was needed, at it: families of malware need a name.
        key = selector |> String.split(".") |> hd()
        {:error, error} = V21.decode(removed)
        assert error.path in [["granular_markings", 0, "selectors", 0], [key]]
        if error.path == [key], do: assert(error.reason == :required)
      end
    end

    property "select nothing past the end of a list" do
      check all module <- versioned(),
                {json, paths} <- Generators.marked_object(module),
                list <- member_of(for path <- paths, is_list(get(json, path)), do: path) do
        past = "#{list}.[#{length(get(json, list))}]"
        json = put_in(json, ["granular_markings", Access.at(0), "selectors"], [past])
        error = %Error{reason: :selects_nothing, path: ["granular_markings", 0, "selectors", 0]}

        assert V21.decode(json) == {:error, error}
        assert build(module, json) == {:error, error}
      end
    end
  end

  defp generated?(selector),
    do: (selector |> String.split(".") |> hd()) in ~w(type spec_version id created modified)

  defp get(json, selector) do
    selector
    |> String.split(".")
    |> Enum.reduce(json, fn
      "[" <> index, list ->
        Enum.at(list, index |> String.trim_trailing("]") |> String.to_integer())

      key, map ->
        Map.fetch!(map, key)
    end)
  end
end
