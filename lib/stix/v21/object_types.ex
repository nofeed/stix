defmodule Stix.V21.ObjectTypes do
  @moduledoc false
  # Type names that references are restricted by. Unknown (custom) types are
  # always allowed, because their category cannot be known from the name.

  # Relationship and meta objects, and bundles.
  @spec non_core() :: [String.t()]
  def non_core do
    ~w(relationship sighting bundle language-content marking-definition extension-definition)
  end

  # Cyber-observable objects (section 6).
  @spec observables() :: [String.t()]
  def observables do
    ~w(
      artifact autonomous-system directory domain-name email-addr email-message file ipv4-addr
      ipv6-addr mac-addr mutex network-traffic process software url user-account
      windows-registry-key x509-certificate
    )
  end
end
