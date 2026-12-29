defmodule Stix.VersionsTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Stix.{Error, Generators, Timestamp}
  alias Stix.V21.{Bundle, Identity, IPv4Addr}

  @immutable [:type, :spec_version, :id, :created, :created_by_ref]

  describe "a version chain" do
    property "keeps what cannot change, and each version is later" do
      check all chain <- one_of(Enum.map(Generators.versioned(), &Generators.version_chain/1)) do
        for [older, newer] <- Enum.chunk_every(chain, 2, 1, :discard) do
          assert Map.take(newer, @immutable) == Map.take(older, @immutable)
          assert Stix.compare_versions(newer, older) == {:ok, :gt}
        end
      end
    end

    property "ends once revoked" do
      check all chain <- one_of(Enum.map(Generators.versioned(), &Generators.version_chain/1)) do
        last = List.last(chain)
        revoked = if last.revoked, do: last, else: Stix.revoke!(last)

        assert {:error, %Error{reason: :revoked}} = Stix.new_version(revoked, labels: ["a"])
        assert {:error, %Error{reason: :revoked}} = Stix.revoke(revoked)
      end
    end
  end

  property "compare_versions/2 is a total order on the versions of one object" do
    check all chain <- one_of(Enum.map(Generators.versioned(), &Generators.version_chain/1)),
              other <- Generators.version_chain(Identity) do
      versions = chain ++ Enum.take(chain, 1)

      for a <- versions, b <- versions do
        {:ok, order} = Stix.compare_versions(a, b)
        assert Stix.compare_versions(b, a) == {:ok, reverse(order)}
        assert order == :eq == (Timestamp.compare(a.modified, b.modified) == :eq)

        for c <- versions,
            order != :gt,
            Stix.compare_versions!(b, c) != :gt,
            do: assert(Stix.compare_versions!(a, c) != :gt)
      end

      assert {:error, %Error{reason: :different_objects}} =
               Stix.compare_versions(hd(chain), hd(other))
    end
  end

  defp reverse(:lt), do: :gt
  defp reverse(:gt), do: :lt
  defp reverse(:eq), do: :eq

  @creator "identity--11b76a96-5d2b-45e0-8a5a-f6994f370731"
  @other_creator "identity--22222222-2222-4222-8222-222222222222"

  describe "the latest version" do
    property "is the last of each chain, revoked or not, in any order" do
      check all {chains, shuffled} <- Generators.version_chains(),
                other <- shuffle(shuffled) do
        expected = chains |> Enum.map(&List.last/1) |> Enum.sort_by(& &1.id)

        assert Stix.latest_versions(shuffled) == expected
        assert Stix.latest_versions(other) == expected

        for chain <- chains do
          versions = Enum.filter(shuffled, &(&1.id == hd(chain).id))
          assert Stix.latest_version(versions) == {:ok, List.last(chain)}
        end
      end
    end

    property "does not depend on the order of versions that conflict" do
      check all {chains, shuffled} <- Generators.version_chains(),
                conflicting = conflicting(chains),
                order <- shuffle(shuffled ++ conflicting),
                other <- shuffle(shuffled ++ conflicting) do
        latest = Stix.latest_versions(order)
        assert Stix.latest_versions(other) == latest

        for chain <- chains, List.last(chain).revoked do
          assert Enum.find(latest, &(&1.id == hd(chain).id)).revoked
        end
      end
    end

    test "of an empty list or of different objects is an error" do
      a = Identity.new!(name: "a")
      b = Identity.new!(name: "b")

      assert {:error, %Error{reason: :empty, path: []}} = Stix.latest_version([])

      assert {:error, %Error{reason: :different_objects, path: ["id"]}} =
               Stix.latest_version([a, b])
    end

    test "is returned or raised by latest_version!/1" do
      identity = Identity.new!(name: "a")
      assert Stix.latest_version!([identity]) == identity

      assert %Error{reason: :empty, path: []} =
               assert_raise(Error, fn -> Stix.latest_version!([]) end)
    end

    test "is an error if another creator revoked a version" do
      {original, renamed} = versions_by(@creator)
      forged = %{original | created_by_ref: @other_creator, revoked: true}
      immutable = %Error{reason: :immutable, path: ["created_by_ref"]}

      assert Stix.latest_version([original, renamed, forged]) == {:error, immutable}
      assert {original.id, immutable} in Stix.version_conflicts([original, renamed, forged])
    end

    test "is an error if a later version has another created" do
      {original, renamed} = versions_by(@creator)
      {:ok, created} = Timestamp.parse("2020-01-01T00:00:00.000Z")
      {:ok, modified} = Timestamp.parse("2999-01-01T00:00:00.000Z")
      forged = %{renamed | created: created, modified: modified}
      immutable = %Error{reason: :immutable, path: ["created"]}

      assert Stix.latest_version([original, renamed, forged]) == {:error, immutable}
      assert {original.id, immutable} in Stix.version_conflicts([original, renamed, forged])
    end
  end

  defp versions_by(creator) do
    original = Identity.new!(name: "ACME", created_by_ref: creator)
    {original, Stix.new_version!(original, name: "ACME 2")}
  end

  # For each chain, a version with the `modified` of its first but other labels,
  # and for a revoked chain, a later version that is not revoked.
  defp conflicting(chains) do
    for chain <- chains, version <- conflicting_versions(chain), do: version
  end

  defp conflicting_versions(chain) do
    first = hd(chain)
    last = List.last(chain)
    same = %{first | labels: ["conflicting"]}

    if last.revoked do
      {:ok, later} = Timestamp.now_after(last.modified)
      [same, %{last | revoked: nil, modified: later}]
    else
      [same]
    end
  end

  describe "merge_versions/2" do
    property "is idempotent, commutative and associative" do
      check all {_chains, shuffled} <- Generators.version_chains(),
                [a, b, c] <- split(shuffled) do
        ab = Stix.merge_versions(a, b)

        assert Stix.merge_versions(ab, ab) == ab
        assert Stix.merge_versions(ab, []) == ab
        assert Stix.merge_versions([], ab) == ab
        assert Stix.merge_versions(b, a) == ab

        assert Stix.merge_versions(ab, c) ==
                 Stix.merge_versions(a, Stix.merge_versions(b, c))

        assert Stix.merge_versions(a, []) == Stix.merge_versions(a, a)
      end
    end

    property "keeps each version once, and the latest of each object" do
      check all {chains, shuffled} <- Generators.version_chains(),
                conflicting = conflicting(chains),
                [a, b, c] <- split(shuffled ++ conflicting) do
        merged = a |> Stix.merge_versions(b) |> Stix.merge_versions(c)

        assert Stix.latest_versions(merged) == Stix.latest_versions(a ++ b ++ c)

        ids = Enum.map(merged, & &1.id)
        assert ids == Enum.sort(ids)

        for [x, y] <- Enum.chunk_every(merged, 2, 1, :discard), x.id == y.id do
          assert Stix.compare_versions(x, y) == {:ok, :lt}
        end

        for %{revoked: true, id: id} <- a ++ b ++ c do
          assert Enum.find(Stix.latest_versions(merged), &(&1.id == id)).revoked
        end
      end
    end
  end

  # Three lists, with each element in at least one.
  defp split(list) do
    map(list_of(integer(1..7), length: length(list)), fn masks ->
      Enum.map([1, 2, 4], &with_bit(Enum.zip(list, masks), &1))
    end)
  end

  defp with_bit(pairs, bit),
    do: for({element, mask} <- pairs, Bitwise.band(mask, bit) != 0, do: element)

  describe "version_conflicts/1" do
    property "lists nothing for version chains" do
      check all {_chains, shuffled} <- Generators.version_chains() do
        assert Stix.version_conflicts(shuffled) == []
      end
    end

    property "lists versions that conflict, and a version later than a revocation" do
      check all {chains, shuffled} <- Generators.version_chains() do
        conflicts = Stix.version_conflicts(shuffled ++ conflicting(chains))

        for chain <- chains do
          id = hd(chain).id
          reasons = for {^id, error} <- conflicts, do: {error.reason, error.path}
          assert {:conflicting_content, ["modified"]} in reasons
          assert {:revoked, ["revoked"]} in reasons == (List.last(chain).revoked == true)
        end
      end
    end

    test "lists changes to created and created_by_ref, and objects without versions" do
      identity = Identity.new!(name: "ACME", created: "2016-01-01T00:00:00.000Z")
      created = %{identity | created: Stix.Timestamp.now()}
      creator = %{identity | created_by_ref: "identity--8e2e2d2b-17d4-4cbf-938f-98ee46b3cd3f"}
      address = IPv4Addr.new!(value: "198.51.100.3")
      other = %{address | custom: %{"x_note" => "other"}}

      conflicts = Stix.version_conflicts([identity, created, creator, address, other, address])

      assert Enum.sort(conflicts) ==
               Enum.sort([
                 {identity.id, %Error{reason: :immutable, path: ["created"]}},
                 {identity.id, %Error{reason: :immutable, path: ["created_by_ref"]}},
                 {identity.id, %Error{reason: :conflicting_content, path: ["modified"]}},
                 {address.id, %Error{reason: :conflicting_content, path: ["id"]}}
               ])

      assert Exception.message(%Error{reason: :conflicting_content, path: ["id"]}) ==
               "id: is shared by objects with different content"
    end

    test "lists a version later than the first revocation" do
      identity = Identity.new!(name: "ACME", created: "2016-01-01T00:00:00.000Z")

      at =
        &(identity |> Map.put(:modified, Timestamp.parse(&1) |> elem(1)) |> Map.put(:revoked, &2))

      first = at.("2017-01-01T00:00:00.000Z", true)
      between = at.("2018-01-01T00:00:00.000Z", nil)
      second = at.("2019-01-01T00:00:00.000Z", true)

      assert {identity.id, %Error{reason: :revoked, path: ["revoked"]}} in Stix.version_conflicts(
               [identity, first, between, second]
             )

      assert Stix.latest_version([between, first, identity]) == {:ok, first}
    end

    test "a revocation without modified is not compared with modified" do
      json = fn properties ->
        %{
          "type" => "x-a",
          "spec_version" => "2.1",
          "id" => "x-a--11111111-1111-4111-8111-111111111111"
        }
        |> Map.merge(properties)
        |> JSON.encode!()
      end

      {:ok, revoked} = Stix.decode(json.(%{"revoked" => true}))
      {:ok, modified} = Stix.decode(json.(%{"modified" => "2020-01-01T00:00:00.000Z"}))

      assert Stix.version_conflicts([revoked, modified]) == []
    end

    test "equal instants are one version" do
      identity = Identity.new!(name: "ACME", created: "2016-01-01T00:00:00.000Z")
      {:ok, longer} = Stix.Timestamp.parse("2016-01-01T00:00:00.000000Z")
      same = %{identity | modified: longer}

      assert Stix.version_conflicts([identity, same]) == [
               {identity.id, %Error{reason: :conflicting_content, path: ["modified"]}}
             ]

      assert length(Stix.merge_versions([identity], [same])) == 1
    end

    test "a modified that is not a timestamp ranks below every version" do
      json = fn modified ->
        JSON.encode!(%{
          "type" => "x-thing",
          "spec_version" => "2.1",
          "id" => "x-thing--11111111-1111-4111-8111-111111111111",
          "created" => "2016-01-01T00:00:00.000Z",
          "modified" => modified
        })
      end

      {:ok, valid} = Stix.decode(json.("2020-01-01T00:00:00.000Z"))
      {:ok, garbled} = Stix.decode(json.("garbage"))

      assert Stix.latest_version([garbled, valid]) == {:ok, valid}
      assert Stix.latest_version([valid, garbled]) == {:ok, valid}
    end
  end

  test "bundles are not STIX Objects" do
    bundle = Bundle.new!([])
    assert_raise ArgumentError, fn -> Stix.latest_versions([bundle]) end
  end
end
