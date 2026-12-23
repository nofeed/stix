defmodule Stix.V21.URL do
  @moduledoc """
  A uniform resource locator (section 6.15).

      iex> {:ok, url} = Stix.V21.URL.new(value: "https://example.com/research/index.html")
      iex> url.id
      "url--47c3cf9a-5027-5bf0-997a-017c7edc7c55"

  A `defanged` URL can be any text:

      iex> Stix.V21.URL.new!(value: "hxxps://example[.]com", defanged: true).defanged
      true
  """

  use Stix.V21.ObservableSchema, type: "url", id_from: [:value], required: [value: :string]

  @impl true
  def validate(%__MODULE__{} = url), do: ObservableSchema.check_value(url, :url)
end
