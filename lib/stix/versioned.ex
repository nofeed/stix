defprotocol Stix.Versioned do
  @moduledoc """
  Object versioning (STIX 2.1 section 3.6).

  Implemented by every STIX Domain and Relationship Object. Call it through
  `Stix.new_version/2`, `Stix.revoke/1` and `Stix.compare_versions/2`.
  """

  @doc "Builds a later version of `object` with `changes` applied."
  @spec new_version(t(), Enumerable.t()) :: {:ok, t()} | {:error, Stix.Error.t()}
  def new_version(object, changes)

  @doc "Compares two versions of the same object by `modified`."
  @spec compare(t(), t()) :: {:ok, :lt | :eq | :gt} | {:error, Stix.Error.t()}
  def compare(object, other)
end
