defmodule Stix.Favorite do
  @moduledoc false
  # A custom domain object type, from the examples of section 7.3.

  use Stix.V21.CustomObject,
    type: "my-favorite-sdo",
    kind: :domain,
    required: [name: :string],
    optional: [some_property_name1: :string, some_property_name2: :string]
end

defmodule Stix.FavoriteSCO do
  @moduledoc false
  # A custom cyber-observable type.

  use Stix.V21.CustomObject,
    type: "my-favorite-sco",
    kind: :observable,
    id_from: [:name],
    required: [name: :string]
end

defmodule Stix.OtherFavorite do
  @moduledoc false
  # Another module with the type of `Stix.Favorite`.

  use Stix.V21.CustomObject, type: "my-favorite-sdo", kind: :domain
end

defmodule Stix.FakeIdentity do
  @moduledoc false
  # A custom type that STIX models.

  use Stix.V21.CustomObject, type: "identity", kind: :domain
end

defmodule Stix.CountedFavorite do
  @moduledoc false
  # `Stix.Favorite`, telling the calling process each time it is validated.

  use Stix.V21.CustomObject,
    type: "my-favorite-sdo",
    kind: :domain,
    required: [name: :string],
    optional: [some_property_name1: :string]

  @impl true
  def validate(_favorite) do
    send(self(), :validated)
    :ok
  end
end
