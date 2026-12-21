defmodule Stix.V21.ObjectTypes do
  @moduledoc false
  # Type names that references are restricted by. Unknown (custom) types are
  # always allowed, because their category cannot be known from the name.

  # Relationship and meta objects, and bundles.
  @spec non_core() :: [String.t()]
  def non_core do
    ~w(relationship sighting bundle language-content marking-definition extension-definition)
  end

  # The kinds of extension (section 10.9).
  @spec extension_types() :: [String.t(), ...]
  def extension_types,
    do: ~w(new-sdo new-sco new-sro property-extension toplevel-property-extension)

  # Domain objects (section 4).
  @spec domain() :: [String.t()]
  def domain do
    ~w(
      attack-pattern campaign course-of-action grouping identity incident indicator
      infrastructure intrusion-set location malware malware-analysis note observed-data opinion
      report threat-actor tool vulnerability
    )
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
