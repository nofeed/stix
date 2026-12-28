defmodule Stix.PatternTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  doctest Stix.Pattern

  alias Stix.{Error, Pattern}
  alias Stix.V21.Indicator

  @a "x:a = '1'"
  @b "x:b = '2'"
  @c "x:c = '3'"

  defp compare(name, value), do: {:compare, {"x", [name]}, :eq, value}
  defp a, do: compare("a", "1")
  defp b, do: compare("b", "2")
  defp c, do: compare("c", "3")

  test "AND binds tighter than OR, and both group from the left" do
    for {join, tree} <- [
          {&"#{&1} AND #{&2} OR #{&3}", &{:or, {:and, &1, &2}, &3}},
          {&"#{&1} OR #{&2} AND #{&3}", &{:or, &1, {:and, &2, &3}}},
          {&"#{&1} AND #{&2} AND #{&3}", &{:and, {:and, &1, &2}, &3}},
          {&"#{&1} OR #{&2} OR #{&3}", &{:or, {:or, &1, &2}, &3}}
        ] do
      assert Pattern.parse("[#{join.(@a, @b, @c)}]") ==
               {:ok, {:observation, tree.(a(), b(), c())}}

      assert Pattern.parse(join.("[#{@a}]", "[#{@b}]", "[#{@c}]")) ==
               {:ok, tree.({:observation, a()}, {:observation, b()}, {:observation, c()})}
    end
  end

  test "paths" do
    for {text, path} <- [
          {"file:name", {"file", ["name"]}},
          {"file:hashes.MD5", {"file", ["hashes", "MD5"]}},
          {"file:hashes.'SHA-256'", {"file", ["hashes", "SHA-256"]}},
          {"x-acme_2:'a.b'.'it\\'s'.c", {"x-acme_2", ["a.b", "it's", "c"]}},
          {"file:parent_directory_ref.path", {"file", ["parent_directory_ref", "path"]}},
          {"b:t.h", {"b", ["t", "h"]}}
        ] do
      assert Pattern.parse("[#{text} = 'a']") ==
               {:ok, {:observation, {:compare, path, :eq, "a"}}}
    end
  end

  test "values, with escaped apostrophes and backslashes" do
    for {text, value} <- [
          {"", ""},
          {"it\\'s", "it's"},
          {"C:\\\\Windows\\\\", "C:\\Windows\\"},
          {"\\\\\\'", "\\'"},
          {"é 😀\n] AND [", "é 😀\n] AND ["},
          {"a /* b // c", "a /* b // c"}
        ] do
      assert Pattern.parse("[x:a = '#{text}']") == {:ok, {:observation, compare("a", value)}}
    end
  end

  test "spaces are optional, and == is another way to write =" do
    expected = {:ok, {:and, {:observation, {:or, a(), b()}}, {:observation, c()}}}

    for text <- [
          "[x:a='1'OR x:b=='2']AND[x:c='3']",
          "\n [ x : a = '1'\tOR\r\nx:b\u00A0= '2' ] AND\u3000[x:c = '3'] "
        ] do
      assert Pattern.parse(text) == expected
    end
  end

  # The "|" marks the position of the error.
  defp assert_position(marked, reason) do
    [before, rest] = String.split(marked, "|")

    assert Pattern.parse(before <> rest) ==
             {:error, %Error{reason: reason, path: [], position: byte_size(before)}}
  end

  test "the rest of the language is not supported yet" do
    for marked <- [
          "[x:a |!= '1']",
          "[x:a |<> '1']",
          "[x:a |< '1']",
          "[x:a |<= 1]",
          "[x:a |> 1]",
          "[x:a |>= 1]",
          "[x:a |NOT = '1']",
          "[x:a |IN ('1', '2')]",
          "[x:a |LIKE '1%']",
          "[x:a |MATCHES'^1']",
          "[x:a |ISSUBSET '198.51.100.0/24']",
          "[x:a |ISSUPERSET '198.51.100.0/24']",
          "[|EXISTS x:a]",
          "[|NOT EXISTS x:a]",
          "[x:a = |1]",
          "[x:a = |-1]",
          "[x:a = |+1.5]",
          "[x:a = |.5]",
          "[x:a = |true]",
          "[x:a = |false]",
          "[x:a = |b'YQ==']",
          "[x:a = |h'61']",
          "[x:a = |t'2014-01-13T07:03:17Z']",
          "[x:a|[0] = '1']",
          "[x:a|[*].b = '1']",
          "([#{@a}] OR [#{@b}]) |WITHIN 5 SECONDS",
          "(([#{@a}]) |REPEATS 5 TIMES)",
          "([#{@a}] |FOLLOWEDBY [#{@b}])",
          "[#{@a}] |FOLLOWEDBY [#{@b}]",
          "[#{@a}] AND [#{@b}] |WITHIN 5 SECONDS",
          "[#{@a}] |REPEATS 5 TIMES",
          "[#{@a}] |START t'2014-01-13T07:03:17Z' STOP t'2014-01-13T07:03:18Z'",
          "[#{@a}] |/* a */",
          "|// a\n[#{@a}]"
        ] do
      assert_position(marked, {:unsupported, :until_1_0})
    end
  end

  test "ISSUBSET compares an address with a network" do
    v4 = {:compare, {"ipv4-addr", ["value"]}, :issubset, "198.51.100.0/24"}
    v6 = {:compare, {"ipv6-addr", ["value"]}, :issubset, "2001:db8::/32"}
    one = {:compare, {"ipv4-addr", ["value"]}, :issubset, "198.51.100.7"}
    eq = {:compare, {"ipv4-addr", ["value"]}, :eq, "198.51.100.0/24"}

    for {text, pattern} <- [
          {"[ipv4-addr:value ISSUBSET '198.51.100.0/24']", {:observation, v4}},
          {"[ipv6-addr:value ISSUBSET '2001:db8::/32']", {:observation, v6}},
          {"[ipv4-addr:value ISSUBSET '198.51.100.7']", {:observation, one}},
          {"[ipv4-addr:value = '198.51.100.0/24']", {:observation, eq}},
          {"[ipv4-addr:value ISSUBSET '198.51.100.0/24' OR ipv6-addr:value ISSUBSET '2001:db8::/32']",
           {:observation, {:or, v4, v6}}},
          {"[ipv4-addr:value ISSUBSET '198.51.100.0/24'] AND ([ipv6-addr:value ISSUBSET '2001:db8::/32'] OR [ipv4-addr:value = '198.51.100.0/24'])",
           {:and, {:observation, v4}, {:or, {:observation, v6}, {:observation, eq}}}},
          {"[(ipv4-addr:value ISSUBSET '198.51.100.0/24' AND ipv4-addr:value = '198.51.100.0/24')]",
           {:observation, {:and, v4, eq}}}
        ] do
      assert Pattern.parse(text) == {:ok, pattern}
      assert pattern |> Pattern.encode() |> Pattern.parse() == {:ok, pattern}
    end

    assert Pattern.encode({:observation, v4}) == "[ipv4-addr:value ISSUBSET '198.51.100.0/24']"
  end

  test "ISSUBSET on other properties, NOT ISSUBSET and ISSUPERSET are not supported yet" do
    for marked <- [
          "[domain-name:value |ISSUBSET 'a.com']",
          "[ipv4-addr:resolves_to_refs |ISSUBSET '198.51.100.0/24']",
          "[ipv4-addr:value.x |ISSUBSET '198.51.100.0/24']",
          "[ipv4-addr:value |NOT ISSUBSET '198.51.100.0/24']",
          "[ipv4-addr:value |ISSUPERSET '198.51.100.0/24']",
          "[ipv6-addr:value |ISSUPERSET '2001:db8::/32']"
        ] do
      assert_position(marked, {:unsupported, :until_1_0})
    end

    for target <- [{"domain-name", ["value"]}, {"ipv4-addr", ["x"]}, {"file", ["name"]}] do
      assert_raise ArgumentError, "a pattern cannot hold the operator :issubset", fn ->
        Pattern.encode({:observation, {:compare, target, :issubset, "198.51.100.0/24"}})
      end
    end
  end

  test "only text can follow ISSUBSET" do
    constants = ["10", "-1", ".5", "true", "false", "h'0a'", "b'AA=='", "t'2020-01-01T00:00:00Z'"]

    for constant <- constants,
        type <- ["ipv4-addr", "ipv6-addr"],
        marked <- [
          "[#{type}:value ISSUBSET |#{constant}]",
          "[(#{type}:value ISSUBSET |#{constant})]",
          "[ipv4-addr:value = '1.2.3.4' AND #{type}:value ISSUBSET |#{constant}]",
          "[#{@a}] OR ([#{type}:value ISSUBSET |#{constant}])"
        ] do
      assert_position(marked, :invalid_pattern)
    end

    assert_position("[ipv4-addr:value ISSUBSET |('1.2.3.4')]", :invalid_pattern)
    assert_position("[ipv4-addr:value = |10]", {:unsupported, :until_1_0})
  end

  test "an indicator with any pattern builds and decodes, whether parse/1 supports it or not" do
    for {pattern, parsed?} <- [
          {"[ipv4-addr:value ISSUBSET '198.51.100.0/24']", true},
          {"[domain-name:value ISSUBSET 'a.com']", false}
        ] do
      indicator =
        Indicator.new!(
          pattern: pattern,
          pattern_type: "stix",
          valid_from: "2016-01-01T00:00:00Z"
        )

      assert indicator |> Stix.encode!() |> Stix.decode() == {:ok, indicator}
      assert match?({:ok, _}, Pattern.parse(indicator.pattern)) == parsed?
    end
  end

  test "syntax errors have a position, in bytes" do
    for marked <- [
          "|",
          "  |",
          "|#{@a}",
          "[|]",
          "[|",
          "[x|]",
          "[x:|]",
          "[x:a|]",
          "[x:a =|]",
          "[x:a = |'1]",
          "[x:a = '1'|",
          "[x:a = '1' |x:b = '2']",
          "[x:a = '1' AND|]",
          "[|NOT x:a = '1']",
          "[|NOT NOT EXISTS x:a]",
          "[x:a = '1'] |[x:b = '2']",
          "[x:a = '1'] OR|",
          "[x:a = '1'] |x",
          "[x:a = '1']|]",
          "[x:a = '1' |FOLLOWEDBY x:b = '2']",
          "[x:|a-b = '1']",
          "[x:a.|b-c = '1']",
          "[x:a.|= '1']",
          "[x:a.|.b = '1']",
          "[x:|AND = '1']",
          "[|AND:a = '1']",
          "[|'x':a = '1']",
          "[x:a = |\"1\"]",
          "[x:a = |yes]",
          "[x:a = 'é|\\n']",
          "[x:a = 'é'|é]",
          "[x:a = '1'|)]",
          "[x:a |and = '1']"
        ] do
      assert_position(marked, :invalid_pattern)
    end

    for {text, position} <- [{<<"[x:a = '1", 255, "']">>, 9}, {<<255>>, 0}] do
      assert {:error, %Error{reason: :invalid_pattern, position: ^position}} = Pattern.parse(text)
    end
  end

  test "parentheses group, at both levels" do
    obs = &{:observation, &1}

    assert Pattern.parse(
             "[ipv4-addr:value = '8.8.8.8'] OR ([ipv4-addr:value = '8.8.8.8'] AND [file:name = 'a'])"
           ) ==
             {:ok,
              {:or, obs.({:compare, {"ipv4-addr", ["value"]}, :eq, "8.8.8.8"}),
               {:and, obs.({:compare, {"ipv4-addr", ["value"]}, :eq, "8.8.8.8"}),
                obs.({:compare, {"file", ["name"]}, :eq, "a"})}}}

    for {text, tree} <- [
          {"[(#{@a} OR #{@b}) AND #{@c}]", obs.({:and, {:or, a(), b()}, c()})},
          {"[#{@a} AND (#{@b} OR #{@c})]", obs.({:and, a(), {:or, b(), c()}})},
          {"[((#{@a})) AND ((#{@b}))]", obs.({:and, a(), b()})},
          {"([#{@a}])", obs.(a())},
          {"[#{@a}] AND ([#{@b}] OR [#{@c}])", {:and, obs.(a()), {:or, obs.(b()), obs.(c())}}},
          {"(([#{@a}] OR [#{@b}])) AND [#{@c}]", {:and, {:or, obs.(a()), obs.(b())}, obs.(c())}},
          {"([(#{@a})])", obs.(a())}
        ] do
      assert Pattern.parse(text) == {:ok, tree}
    end
  end

  test "parentheses that are empty, unclosed or unopened are syntax errors" do
    for marked <- [
          "(|)",
          "[(|)]",
          "[#{@a}] AND (|)",
          "([#{@a}]|",
          "(([#{@a}])|",
          "[(#{@a}|]",
          "[(#{@a} OR #{@b}|]",
          "[#{@a}]|)",
          "([#{@a}])|)",
          "[#{@a}|)]",
          "[(#{@a})|)]",
          "|)[#{@a}]",
          "[|)#{@a}]"
        ] do
      assert_position(marked, :invalid_pattern)
    end
  end

  test "100,000 nested parentheses parse in linear time" do
    depth = 100_000
    nested = &(String.duplicate("(", depth) <> &1 <> String.duplicate(")", depth))

    for {text, expected} <- [
          {nested.("[#{@a}]"), {:ok, {:observation, a()}}},
          {"[" <> nested.(@a) <> "]", {:ok, {:observation, a()}}},
          {nested.("[#{@a}]") <> ")",
           {:error, %Error{reason: :invalid_pattern, position: byte_size(nested.("[#{@a}]"))}}}
        ] do
      {microseconds, result} = :timer.tc(Pattern, :parse, [text])
      assert result == expected
      assert microseconds < 1_000_000
    end
  end

  defp patterns(%{"type" => "indicator", "pattern" => pattern}), do: [pattern]
  defp patterns(%{} = map), do: map |> Map.values() |> patterns()
  defp patterns(list) when is_list(list), do: Enum.flat_map(list, &patterns/1)
  defp patterns(_value), do: []

  test "every pattern in the official examples is parsed or not supported yet" do
    results =
      for path <- Path.wildcard("test/fixtures/**/*.json"),
          pattern <- path |> File.read!() |> JSON.decode!() |> patterns(),
          do: Pattern.parse(pattern)

    {parsed, others} = Enum.split_with(results, &match?({:ok, _}, &1))
    assert parsed != []
    for other <- others, do: assert({:error, %Error{reason: {:unsupported, :until_1_0}}} = other)
  end

  property "parsing never raises" do
    words =
      ~w([ ] \( \) = : . ' \\ \\' AND OR NOT x a-b 1 * < /* // é) ++ [" ", "'a'", "x:a = 'b'"]

    likely = map(list_of(member_of(words)), &Enum.join/1)

    check all text <- one_of([binary(), likely]), max_runs: 1000 do
      case Pattern.parse(text) do
        {:ok, pattern} -> assert is_tuple(pattern)
        {:error, %Error{position: position}} -> assert position in 0..byte_size(text)
      end
    end
  end

  property "any text can be a value" do
    check all value <- string(:utf8) do
      escaped = String.replace(value, ["\\", "'"], &("\\" <> &1))

      assert Pattern.parse("[x:a = '#{escaped}']") ==
               {:ok, {:observation, compare("a", value)}}
    end
  end

  test "encoding adds parentheses where the grouping needs them" do
    for {tree, text} <- [
          {{:or, {:and, a(), b()}, c()}, "#{@a} AND #{@b} OR #{@c}"},
          {{:and, {:or, a(), b()}, c()}, "(#{@a} OR #{@b}) AND #{@c}"},
          {{:and, a(), {:or, b(), c()}}, "#{@a} AND (#{@b} OR #{@c})"},
          {{:and, a(), {:and, b(), c()}}, "#{@a} AND (#{@b} AND #{@c})"},
          {{:or, a(), {:or, b(), c()}}, "#{@a} OR (#{@b} OR #{@c})"}
        ] do
      assert Pattern.encode({:observation, tree}) == "[#{text}]"
    end

    assert Pattern.encode(
             {:and, {:observation, a()}, {:or, {:observation, b()}, {:observation, c()}}}
           ) ==
             "[#{@a}] AND ([#{@b}] OR [#{@c}])"
  end

  test "encoding quotes the property names that are not words" do
    assert Pattern.encode(
             {:observation,
              {:compare, {"a-b", ["x_1", "AND", "a b", "", "é", "it's"]}, :eq, "\\"}}
           ) ==
             "[a-b:x_1.'AND'.'a b'.''.'é'.'it\\'s' = '\\\\']"
  end

  test "encoding rejects object types that a pattern cannot hold" do
    for type <- ["", "a b", "1a", "AND", "a:b", "'a'", " a"] do
      assert_raise ArgumentError, fn ->
        Pattern.encode({:observation, {:compare, {type, ["a"]}, :eq, "1"}})
      end
    end
  end

  # Any tree of AND and OR, which encoding writes with parentheses where needed.
  defp joined(operand) do
    tree(operand, fn child -> map({member_of([:and, :or]), child, child}, & &1) end)
  end

  test "encoding rejects anything else that is not a pattern, naming the part" do
    valid = {:compare, {"file", ["a"]}, :eq, "a"}

    for {pattern, message} <- [
          {{:observation, {:observation, valid}}, "comparison {:observation,"},
          {valid, "observation {:compare,"},
          {{:and, {:observation, valid}, valid}, "observation {:compare,"},
          {{:observation, {:or, valid, {:observation, valid}}}, "comparison {:observation,"},
          {{:xor, {:observation, valid}, {:observation, valid}}, "observation {:xor,"},
          {{:observation, {:compare, {"file", []}, :eq, "a"}}, "path []"},
          {{:observation, {:compare, {"file", "a"}, :eq, "a"}}, ~s(path "a")},
          {{:observation, {:compare, {"file", ["a" | "b"]}, :eq, "a"}}, ~s(path ["a" | "b"])},
          {{:observation, {:compare, {"file", ["a"]}, :ne, "a"}}, "operator :ne"},
          {{:observation, {:compare, {"file", ["a"]}, :eq, 1}}, "value 1"},
          {{:observation, {:compare, {"file", ["a"]}, :eq, <<255>>}}, "value <<255>>"},
          {{:observation, {:compare, {"file", [<<255>>]}, :eq, "a"}}, "property name <<255>>"},
          {{:observation, {:compare, {"file", [:a]}, :eq, "a"}}, "property name :a"},
          {{:observation, {:compare, {:file, ["a"]}, :eq, "a"}}, "object type :file"},
          {{:observation, {:compare, "file:a", :eq, "a"}}, "comparison {:compare,"},
          {nil, "observation nil"}
        ] do
      error = assert_raise ArgumentError, fn -> Pattern.encode(pattern) end
      assert error.message =~ "a pattern cannot hold the " <> message
    end
  end

  property "parsing reads back what encoding writes" do
    name = one_of([member_of(~w(a b_1 AND x-y)), string(:utf8)])

    equal =
      map(
        {member_of(~w(file url x a-b _1)), list_of(name, min_length: 1, max_length: 3),
         string(:utf8)},
        fn {type, path, value} -> {:compare, {type, path}, :eq, value} end
      )

    subset =
      map(
        {member_of([{"ipv4-addr", ["value"]}, {"ipv6-addr", ["value"]}]), string(:utf8)},
        fn {target, value} -> {:compare, target, :issubset, value} end
      )

    comparison = one_of([equal, subset])

    check all pattern <- joined(map(joined(comparison), &{:observation, &1})) do
      assert pattern |> Pattern.encode() |> Pattern.parse() == {:ok, pattern}
    end
  end

  describe "values/1" do
    defp values(text) do
      {:ok, pattern} = Pattern.parse(text)
      Pattern.values(pattern)
    end

    test "AND makes comparisons partial, inside and between the brackets, and OR keeps them whole" do
      assert values("[url:value = 'a' AND url:value = 'b']") ==
               [{"url", ["value"], "a", true}, {"url", ["value"], "b", true}]

      assert values("[url:value = 'a' OR url:value = 'b'] AND [x:y = 'c']") ==
               [
                 {"url", ["value"], "a", true},
                 {"url", ["value"], "b", true},
                 {"x", ["y"], "c", true}
               ]

      assert values("[url:value = 'a' AND url:value = 'b'] OR [x:y = 'c' OR x:y = 'd']") ==
               [
                 {"url", ["value"], "a", true},
                 {"url", ["value"], "b", true},
                 {"x", ["y"], "c", false},
                 {"x", ["y"], "d", false}
               ]
    end

    test "an AND inside brackets that joins only file comparisons keeps their hashes whole" do
      whole = [{"file", ["name"], "a", true}, {"file", ["hashes", "MD5"], "b", false}]

      assert values("[file:name = 'a' AND file:hashes.MD5 = 'b']") == whole

      assert values("[(file:name = 'a' AND file:hashes.MD5 = 'b') OR url:value = 'c']") ==
               whole ++ [{"url", ["value"], "c", false}]

      assert values("[url:value = 'c' OR file:name = 'a' AND file:hashes.MD5 = 'b']") ==
               [{"url", ["value"], "c", false} | whole]

      assert values("[file:name = 'a' AND (file:hashes.MD5 = 'b' OR file:size = 'c')]") ==
               whole ++ [{"file", ["size"], "c", true}]
    end

    test "under an AND of file comparisons inside brackets, only hashes stay whole" do
      assert values(
               "[file:hashes.MD5 = '79054025255fb1a26e4bc422aef54eb4' AND file:name = 'invoice.pdf']"
             ) ==
               [
                 {"file", ["hashes", "MD5"], "79054025255fb1a26e4bc422aef54eb4", false},
                 {"file", ["name"], "invoice.pdf", true}
               ]

      assert values("[file:name = 'setup.exe' AND file:size = '1']") ==
               [{"file", ["name"], "setup.exe", true}, {"file", ["size"], "1", true}]

      assert values("[file:hashes.MD5 = 'a' AND file:hashes.'SHA-256' = 'b']") ==
               [
                 {"file", ["hashes", "MD5"], "a", false},
                 {"file", ["hashes", "SHA-256"], "b", false}
               ]
    end

    test "file comparisons are partial when the AND joins anything else" do
      for text <- [
            "[file:name = 'a'] AND [file:hashes.MD5 = 'b']",
            "[file:name = 'a' AND url:value = 'b']",
            "[(file:name = 'a' AND url:value = 'b') AND file:size = 'c']",
            "[file:name = 'a' AND (url:value = 'b' OR file:size = 'c')]",
            "[file:name = 'a' AND file:size = 'c'] AND [url:value = 'b']"
          ] do
        assert values(text) |> Enum.filter(&(elem(&1, 0) == "file")) |> Enum.all?(&elem(&1, 3)),
               text
      end
    end

    test "each object type, path and value is listed once, whole if it is whole anywhere" do
      assert values("[url:value = 'a'] AND [url:value = 'a' AND x:y = 'b'] OR [x:y = 'b']") ==
               [{"url", ["value"], "a", true}, {"x", ["y"], "b", false}]

      assert values("[x:y = 'b'] OR [url:value = 'a'] AND [x:y = 'b']") ==
               [{"x", ["y"], "b", false}, {"url", ["value"], "a", true}]

      assert values("[x:y = 'a' AND x:z = 'a' AND url:y = 'a']") ==
               [{"x", ["y"], "a", true}, {"x", ["z"], "a", true}, {"url", ["y"], "a", true}]
    end

    test "ISSUBSET comparisons are partial or whole as = comparisons are" do
      net = "198.51.100.0/24"

      assert values("[ipv4-addr:value ISSUBSET '#{net}'] AND [file:name = 'x']") ==
               [{"ipv4-addr", ["value"], net, true}, {"file", ["name"], "x", true}]

      assert values("[ipv4-addr:value ISSUBSET '#{net}' AND url:value = 'u']") ==
               [{"ipv4-addr", ["value"], net, true}, {"url", ["value"], "u", true}]

      assert values(
               "[ipv4-addr:value ISSUBSET '#{net}'] AND [url:value = 'u'] OR [ipv4-addr:value ISSUBSET '#{net}']"
             ) == [{"ipv4-addr", ["value"], net, false}, {"url", ["value"], "u", true}]

      assert values("[ipv6-addr:value ISSUBSET '2001:db8::/32' OR ipv4-addr:value = '#{net}']") ==
               [
                 {"ipv6-addr", ["value"], "2001:db8::/32", false},
                 {"ipv4-addr", ["value"], net, false}
               ]
    end

    test "100,000 nested ANDs take linear time" do
      file = {:compare, {"file", ["hashes", "MD5"]}, :eq, "a"}
      url = {:compare, {"url", ["value"]}, :eq, "b"}
      nested = &Enum.reduce(1..100_000, &1, fn _, tree -> {:and, tree, file} end)

      for {pattern, partial?} <- [
            {{:observation, nested.(file)}, false},
            {{:observation, nested.(url)}, true},
            {nested.({:observation, file}), true}
          ] do
        {microseconds, result} = :timer.tc(Pattern, :values, [pattern])
        assert [{_type, _path, _value, ^partial?} | _] = result
        assert microseconds < 1_000_000
      end
    end

    property "match a definition from the leaves up" do
      comparison =
        map(
          {member_of(~w(file url)), member_of([["name"], ["value"], ["hashes", "MD5"]]),
           member_of(~w(a b))},
          fn {type, path, value} -> {:compare, {type, path}, :eq, value} end
        )

      check all pattern <- joined(map(joined(comparison), &{:observation, &1})) do
        found = leaves(pattern, :observations)
        triple = &Tuple.delete_at(&1, 3)

        expected =
          found
          |> Enum.uniq_by(triple)
          |> Enum.map(fn entry ->
            partial? =
              found |> Enum.filter(&(triple.(&1) == triple.(entry))) |> Enum.all?(&elem(&1, 3))

            put_elem(entry, 3, partial?)
          end)

        assert Pattern.values(pattern) == expected
      end
    end

    # Each comparison, partial when an AND above it is between observations, or
    # inside brackets over anything but file comparisons, or over file comparisons
    # and the comparison is not of a hash.
    defp leaves({:observation, comparison}, :observations), do: leaves(comparison, :comparisons)
    defp leaves({:compare, {type, path}, :eq, value}, _level), do: [{type, path, value, false}]

    defp leaves({tag, left, right}, level) do
      found = leaves(left, level) ++ leaves(right, level)

      cond do
        tag == :or ->
          found

        level == :observations or Enum.any?(found, &(elem(&1, 0) != "file")) ->
          Enum.map(found, &put_elem(&1, 3, true))

        true ->
          Enum.map(
            found,
            &put_elem(&1, 3, elem(&1, 3) or not match?(["hashes" | _], elem(&1, 1)))
          )
      end
    end
  end
end
