defmodule Stix.V21.CustomObjectTest do
  # Changes the application environment.
  use ExUnit.Case, async: false

  import Stix.Examples, only: [round_trip: 1]

  alias Stix.{CountedFavorite, Favorite, FavoriteSCO, OtherFavorite}
  alias Stix.V21
  alias Stix.V21.{Bundle, Unsupported}

  @uuid "ac97aae4-83f1-46ca-a351-7aeb76678189"
  @favorite %{
    "type" => "my-favorite-sdo",
    "spec_version" => "2.1",
    "id" => "my-favorite-sdo--#{@uuid}",
    "created" => "2014-02-20T09:16:08.989Z",
    "modified" => "2014-02-20T09:16:08.989Z",
    "name" => "This is the name of my favorite",
    "some_property_name1" => "value1"
  }

  defp bundle(objects),
    do: %{
      "type" => "bundle",
      "id" => "bundle--5d0092c5-5f74-4287-9642-33f4c354e56d",
      "objects" => objects
    }

  setup do
    on_exit(fn -> Application.delete_env(:stix, :custom_types) end)
  end

  test "decode to their own struct with the option types" do
    text = JSON.encode!(@favorite)

    assert {:ok, %Favorite{name: "This is the name of my favorite"} = favorite} =
             Stix.decode(text, types: [Favorite])

    assert round_trip(favorite) == @favorite
    assert {:ok, %Unsupported{}} = Stix.decode(text)

    assert {:ok, %Bundle{objects: [%Favorite{}]}} =
             Bundle.decode(bundle([@favorite]), types: [Favorite])

    assert {:ok, %Bundle{objects: [%Favorite{}]}, []} =
             Bundle.decode(bundle([@favorite]), types: [Favorite], mode: :partial)
  end

  test "a single object is validated once" do
    assert {:ok, %CountedFavorite{}} = V21.decode(@favorite, types: [CountedFavorite])
    assert_received :validated
    refute_received :validated
  end

  test "an object in a bundle is validated once" do
    assert {:ok, %{objects: [%CountedFavorite{}]}} =
             Bundle.decode(bundle([@favorite]), types: [CountedFavorite])

    assert_received :validated
    refute_received :validated

    assert {:ok, %{objects: [%CountedFavorite{}]}, []} =
             Bundle.decode(bundle([@favorite]), types: [CountedFavorite], mode: :partial)

    assert_received :validated
    refute_received :validated
  end

  test "a map in a bundle struct decoded again uses the option types in both modes" do
    bundle = %{Bundle.new!([]) | objects: [@favorite]}

    assert {:ok, %Bundle{objects: [%Favorite{}]}} = Bundle.decode(bundle, types: [Favorite])

    assert {:ok, %Bundle{objects: [%Favorite{}]}, []} =
             Bundle.decode(bundle, types: [Favorite], mode: :partial)
  end

  test "a bundle's own properties are checked before its objects in both modes" do
    json = Map.put(bundle([Map.delete(@favorite, "name")]), "Bad-Name", 1)

    for mode <- [:strict, :partial] do
      assert {:error, %{reason: {:expected, :property_name}, path: ["Bad-Name"]}} =
               Bundle.decode(json, types: [Favorite], mode: mode)
    end
  end

  test "are validated like the types that STIX defines" do
    json = Map.delete(@favorite, "name")

    assert {:error, %{reason: :required, path: ["name"]}} =
             Stix.decode(JSON.encode!(json), types: [Favorite])

    assert {:error, %{path: ["objects", 1, "name"]}} =
             Bundle.decode(bundle([@favorite, json]), types: [Favorite])

    assert {:ok, %{objects: [%Favorite{}]}, [{1, %{path: ["objects", 1, "name"]}}]} =
             Bundle.decode(bundle([@favorite, json]), types: [Favorite], mode: :partial)
  end

  test "can be built, versioned, and kept when validated again" do
    {:ok, favorite} = Favorite.new(name: "a")
    assert favorite.type == "my-favorite-sdo"
    assert {:ok, %Favorite{name: "b"}} = Stix.Versioned.new_version(favorite, name: "b")
    assert {:ok, ^favorite} = V21.decode(favorite)
    assert {:ok, %Bundle{objects: [^favorite]}} = Bundle.new(objects: [favorite])

    {:ok, sco} = FavoriteSCO.new(name: "a")
    assert sco.id == FavoriteSCO.new!(name: "a").id
    refute Map.has_key?(Map.from_struct(sco), :created)
  end

  test "come from the application environment, which the option replaces" do
    Application.put_env(:stix, :custom_types, [Favorite])
    text = JSON.encode!(@favorite)
    assert {:ok, %Favorite{}} = Stix.decode(text)
    assert {:ok, %Favorite{}} = Stix.decode(text, types: [Favorite])
    assert {:ok, %Unsupported{}} = Stix.decode(text, types: [])
    assert {:ok, %Bundle{objects: [%Favorite{}]}} = Bundle.decode(bundle([@favorite]))

    # Decoding objects one by one uses it too.
    assert {:ok, %Favorite{}} = V21.decode(@favorite)
    assert {:ok, %Unsupported{}} = V21.decode(@favorite, types: [])
    assert {:ok, %Bundle{objects: [%Favorite{}]}} = V21.decode(bundle([@favorite]))

    # The option replaces it also for the objects of a bundle.
    assert {:ok, %Bundle{objects: [%Unsupported{}]}} =
             V21.decode(bundle([@favorite]), types: [])

    assert {:ok, %Bundle{objects: [%Unsupported{}]}} =
             Bundle.decode(bundle([@favorite]), types: [])
  end

  test "the option is checked" do
    for {types, message} <- [
          {[Favorite, OtherFavorite], ~r/both have the type my-favorite-sdo/},
          {[String], ~r/uses Stix.V21.CustomObject/},
          {["my-favorite-sdo"], ~r/uses Stix.V21.CustomObject/},
          {%{}, ~r/list of modules/}
        ] do
      assert_raise ArgumentError, message, fn -> Stix.decode("{}", types: types) end
    end
  end

  test "need a valid type name" do
    for type <- ["My-Favorite", "ab", "my--favorite", 1] do
      assert_raise ArgumentError, ~r/expected :type/, fn ->
        Code.compile_quoted(
          quote do
            defmodule Stix.InvalidType do
              use Stix.V21.CustomObject, type: unquote(type), kind: :domain
            end
          end
        )
      end
    end
  end

  test "cannot take a type that STIX models" do
    assert_raise ArgumentError, ~r/which STIX models/, fn ->
      Stix.decode("{}", types: [Stix.FakeIdentity])
    end
  end
end
