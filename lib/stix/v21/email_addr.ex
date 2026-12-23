defmodule Stix.V21.EmailAddr do
  @moduledoc """
  A single email address (section 6.5).

      iex> {:ok, address} =
      ...>   Stix.V21.EmailAddr.new(value: "john@example.com", display_name: "John Doe")
      iex> address.id
      "email-addr--7165e2a9-671f-585d-b1e1-ca59c671d934"
  """

  use Stix.V21.ObservableSchema,
    type: "email-addr",
    id_from: [:value],
    required: [value: :string],
    optional: [
      display_name: :string,
      belongs_to_ref: {:identifier, {:only, ["user-account"]}}
    ]

  @impl true
  def validate(%__MODULE__{} = address), do: ObservableSchema.check_value(address, :email_address)
end
