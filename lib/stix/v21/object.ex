defmodule Stix.V21.Object do
  @moduledoc false
  # What every STIX Domain and Relationship Object shares: the common properties
  # (section 3.2) and versioning (section 3.6).
  #
  #     use Stix.V21.Object, type: "identity", required: [...], optional: [...]

  alias Stix.{Error, Identifier, Timestamp}
  alias Stix.V21.{GranularMarking, Property, Schema}

  @immutable [:type, :spec_version, :id, :created, :created_by_ref]

  defmacro __using__(opts) do
    opts = Schema.expand_aliases(opts, __CALLER__)

    quote bind_quoted: [opts: opts] do
      alias Stix.V21.Object

      use Stix.V21.Schema, Object.properties(opts)

      @doc """
      Builds and validates a new object from Elixir values.

      Attribute names are atoms, and `nil` means absent. `id`, `created` and
      `modified` are generated unless given. A timestamp can be a `DateTime`, text
      or a `Stix.Timestamp`, which is what the struct will have. Nested values
      are structs, or maps with string keys as in JSON. Custom properties go in
      `custom`, a map with string keys.
      """
      def new(attributes), do: Object.new(__MODULE__, attributes)

      @impl true
      def decode(value), do: Object.decode(__MODULE__, value)

      defimpl Stix.Versioned do
        defdelegate new_version(object, changes), to: Object
        defdelegate compare(object, other), to: Object
      end
    end
  end

  # `except` has the names of the common properties that do not apply to the type,
  # so they are reserved.
  @spec properties(keyword()) :: keyword()
  def properties(opts) do
    type = Keyword.fetch!(opts, :type)

    required = [
      type: {:const, type},
      spec_version: {:const, "2.1"},
      id: {:identifier, {:only, [type]}},
      created: :millisecond_timestamp,
      modified: :millisecond_timestamp
    ]

    optional = [
      created_by_ref: {:identifier, {:only, ["identity"]}},
      revoked: :boolean,
      labels: {:list, :string},
      confidence: {:integer, 0..100},
      lang: :language,
      external_references: {:list, {:struct, Stix.V21.ExternalReference}},
      object_marking_refs: {:list, {:identifier, {:only, ["marking-definition"]}}},
      granular_markings: {:list, {:struct, Stix.V21.GranularMarking}},
      extensions: {:extensions, %{}}
    ]

    except = Keyword.get(opts, :except, [])
    own = Keyword.get(opts, :required, []) ++ Keyword.get(opts, :optional, [])
    common = &Keyword.reject(&1, fn {name, _type} -> Atom.to_string(name) in except end)

    [
      required: common.(required) ++ Keyword.get(opts, :required, []),
      # A type can make a common property required, or give it a type of its own.
      optional:
        Keyword.get(opts, :optional, []) ++
          Keyword.drop(common.(optional), Keyword.keys(own)),
      except: except,
      allow_reserved: Keyword.get(opts, :allow_reserved, [])
    ]
  end

  @spec new(module(), Enumerable.t()) :: {:ok, struct()} | {:error, Error.t()}
  def new(module, attributes) do
    now = Timestamp.now()
    attributes = Map.new(attributes)

    generated = %{
      id: Identifier.generate(struct(module).type),
      created: now,
      # The first version has the same created and modified (section 3.6).
      modified: Map.get(attributes, :created) || now
    }

    with {:ok, object} <- Schema.new(module, attributes, generated),
         :ok <- Schema.check_milliseconds(object, [:created, :modified]),
         do: {:ok, object}
  end

  @spec decode(module(), term()) :: {:ok, struct()} | {:error, Error.t()}
  def decode(module, value) do
    with {:ok, object} <- Schema.decode(module, value),
         :ok <- Schema.not_before(object, :modified, :created),
         :ok <- GranularMarking.check_selectors(object, object.granular_markings),
         do: {:ok, object}
  end

  @spec new_version(struct(), Enumerable.t()) :: {:ok, struct()} | {:error, Error.t()}
  def new_version(%{revoked: true}, _changes), do: Error.new(:revoked, ["revoked"])

  def new_version(%module{} = object, changes) do
    changes = Map.new(changes)

    with :ok <- check_immutable(object, changes),
         {:ok, [modified]} <-
           Property.collect([{"modified", object.modified}], &Timestamp.now_after/1),
         attributes = object |> Map.from_struct() |> Map.delete(:modified),
         attributes = Map.merge(attributes, Map.drop(changes, @immutable)),
         {:ok, version} <- Schema.new(module, attributes, %{modified: modified}),
         # `created` cannot change, so it may be one that was decoded without them.
         :ok <- Schema.check_milliseconds(version, [:modified]),
         :ok <- check_later(version, object),
         do: {:ok, version}
  end

  @spec compare(struct(), struct()) :: {:ok, :lt | :eq | :gt} | {:error, Error.t()}
  def compare(%{id: id, modified: a}, %{id: id, modified: b}), do: {:ok, Timestamp.compare(a, b)}
  def compare(_object, _other), do: Error.new(:different_objects, ["id"])

  defp check_immutable(object, changes) do
    changed? = fn name ->
      is_map_key(changes, name) and not same?(Map.fetch!(object, name), Map.fetch!(changes, name))
    end

    case Enum.find(@immutable, changed?) do
      nil -> :ok
      name -> Error.new(:immutable, [Atom.to_string(name)])
    end
  end

  # The same instant may come as a `DateTime`, as text or with other precision.
  defp same?(%Timestamp{} = current, value) do
    case Property.cast(:timestamp, value) do
      {:ok, timestamp} -> Timestamp.compare(timestamp, current) == :eq
      {:error, _error} -> false
    end
  end

  defp same?(current, value), do: current == value

  defp check_later(version, object) do
    case Timestamp.compare(version.modified, object.modified) do
      :gt -> :ok
      _ -> Error.new({:after, "modified"}, ["modified"])
    end
  end
end
