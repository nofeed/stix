defmodule Stix.Pattern do
  @moduledoc """
  Parses the simple patterns of indicators (STIX 2.1 section 9).

  It reads comparisons of a property with a text by `=`, joined by `AND` and `OR`,
  inside and between the square brackets:

      iex> {:ok, pattern} = Stix.Pattern.parse("[file:hashes.'SHA-256' = 'ab' OR url:value = 'c']")
      iex> pattern
      {:observation,
       {:or,
        {:compare, {"file", ["hashes", "SHA-256"]}, :eq, "ab"},
        {:compare, {"url", ["value"]}, :eq, "c"}}}

  `AND` binds tighter than `OR`, and both group from the left. Parentheses group
  at both levels, and leave no trace in the result:

      iex> Stix.Pattern.parse("([url:value = 'a'] OR [url:value = 'b']) AND [url:value = 'c']")
      {:ok,
       {:and,
        {:or,
         {:observation, {:compare, {"url", ["value"]}, :eq, "a"}},
         {:observation, {:compare, {"url", ["value"]}, :eq, "b"}}},
        {:observation, {:compare, {"url", ["value"]}, :eq, "c"}}}}

  It also reads `ISSUBSET` on `ipv4-addr:value` and `ipv6-addr:value`, which
  compares an address with a network:

      iex> Stix.Pattern.parse("[ipv4-addr:value ISSUBSET '198.51.100.0/24']")
      {:ok, {:observation, {:compare, {"ipv4-addr", ["value"]}, :issubset, "198.51.100.0/24"}}}

  The text is not checked as a network, as the text of `=` is not checked as an
  address. One without a prefix, such as `'198.51.100.7'`, stands for one address.
  What follows `ISSUBSET` must be quoted text: any other constant is an invalid
  pattern.

  The rest of the language is planned for version 1.0 of this library. Until
  then it is an error with the reason `{:unsupported, :until_1_0}`, at the first
  such part. `:until_1_0` means "not supported before stix 1.0"; it does not name
  a keyword of the pattern language. It covers:

    * operators other than `=` and `ISSUBSET`: `!=`, `<>`, `<`, `<=`, `>`, `>=`,
      `IN`, `LIKE`, `MATCHES`, `ISSUPERSET`, `NOT` and `EXISTS`;
    * `ISSUBSET` on any property but `ipv4-addr:value` and `ipv6-addr:value`;
    * constants other than text after `=`: numbers, `true`, `false`, and binary,
      hexadecimal and timestamp constants;
    * list indexes in paths, such as `[0]` and `[*]`;
    * `FOLLOWEDBY`, and the qualifiers `WITHIN`, `REPEATS` and `START`/`STOP`,
      also after a group in parentheses;
    * comments.

  Anything that is not a pattern has the reason `:invalid_pattern`, such as
  empty, unclosed or unopened parentheses.

      iex> {:error, error} = Stix.Pattern.parse("[file:size > 10]")
      iex> {error.reason, error.position}
      {{:unsupported, :until_1_0}, 11}

  `encode/1` writes a pattern back as text.

  Building an indicator whose `pattern_type` is `"stix"` parses its pattern: one
  that is not valid is an error, and one that uses what is not supported yet is
  accepted. Decoding does not parse it.
  """

  alias Stix.Error

  @type path :: [String.t(), ...]
  @type operator :: :eq | :issubset
  @type comparison ::
          {:compare, {object_type :: String.t(), path()}, operator(), String.t()}
          | {:and, comparison(), comparison()}
          | {:or, comparison(), comparison()}
  @type t :: {:observation, comparison()} | {:and, t(), t()} | {:or, t(), t()}

  # The properties that `ISSUBSET` applies to: addresses and networks.
  @networks [{"ipv4-addr", ["value"]}, {"ipv6-addr", ["value"]}]

  @keywords ~w(
    AND OR NOT FOLLOWEDBY LIKE MATCHES ISSUPERSET ISSUBSET EXISTS LAST IN START STOP SECONDS
    true false WITHIN REPEATS TIMES
  )

  # What can follow an observation, besides `AND` and `OR`.
  @qualifiers for word <- ~w(FOLLOWEDBY START WITHIN REPEATS), do: {:word, word}

  @spaces ~c" \t\r\n\v\f\u0085\u00A0\u1680\u2028\u2029\u202F\u205F\u3000" ++
            Enum.to_list(0x2000..0x200A)

  @doc """
  Parses the text of a pattern into tagged tuples.

      iex> {:ok, pattern} = Stix.Pattern.parse("[url:value = 'a'] AND [url:value = 'it\\\\'s']")
      iex> pattern
      {:and,
       {:observation, {:compare, {"url", ["value"]}, :eq, "a"}},
       {:observation, {:compare, {"url", ["value"]}, :eq, "it's"}}}
  """
  @spec parse(String.t()) :: {:ok, t()} | {:error, Error.t()}
  def parse(text) when is_binary(text) do
    with {:ok, pattern, rest} <- alternatives(text, &observation/1),
         {:ok, :end, _rest} <- expect(rest, &(&1 == :end), @qualifiers) do
      {:ok, pattern}
    else
      # Parsing only moves forward, so the text that is left tells the position.
      {:error, reason, at} ->
        {:error, %Error{reason: reason, position: byte_size(text) - byte_size(at)}}
    end
  end

  @doc """
  Writes a pattern as text that `parse/1` reads back as the same pattern.

      iex> Stix.Pattern.encode(
      ...>   {:and,
      ...>    {:observation, {:compare, {"file", ["hashes", "SHA-256"]}, :eq, "ab"}},
      ...>    {:observation,
      ...>     {:or,
      ...>      {:compare, {"url", ["value"]}, :eq, "it's"},
      ...>      {:compare, {"url", ["value"]}, :eq, "c"}}}}
      ...> )
      "[file:hashes.'SHA-256' = 'ab'] AND [url:value = 'it\\\\'s' OR url:value = 'c']"

  Parentheses group an `OR` inside an `AND`, and an operation on the right of the
  same operation, at both levels.

  Raises `ArgumentError`, naming the part, for anything else, such as
  `:issubset` on a property other than `ipv4-addr:value` and `ipv6-addr:value`.
  """
  @spec encode(t()) :: String.t()
  def encode(pattern), do: pattern |> expression(:observation) |> IO.iodata_to_binary()

  @doc """
  Returns the object type, path and value of every comparison in a parsed
  pattern, with `true` when the comparison is partial.

  `ISSUBSET` gives the network in the same shape as `=` does: both name every
  address in that network.

      iex> {:ok, pattern} = Stix.Pattern.parse("[ipv4-addr:value ISSUBSET '198.51.100.0/24']")
      iex> Stix.Pattern.values(pattern)
      [{"ipv4-addr", ["value"], "198.51.100.0/24", false}]

  A comparison is partial when the pattern joins it to another one by `AND`, so
  that it may be harmless alone. `OR` leaves both sides whole:

      iex> {:ok, pattern} = Stix.Pattern.parse("[domain-name:value = 'a.example'] AND [file:name = 'x']")
      iex> Stix.Pattern.values(pattern)
      [{"domain-name", ["value"], "a.example", true}, {"file", ["name"], "x", true}]

      iex> {:ok, pattern} = Stix.Pattern.parse("[ipv4-addr:value = '192.0.2.1'] OR [ipv4-addr:value = '192.0.2.2']")
      iex> Stix.Pattern.values(pattern)
      [{"ipv4-addr", ["value"], "192.0.2.1", false}, {"ipv4-addr", ["value"], "192.0.2.2", false}]

  Comparisons joined by `AND` inside one pair of brackets, all on `file`, are
  about the same file. A hash identifies the file by itself, so the comparisons
  of hashes stay whole, and the others are partial:

      iex> {:ok, pattern} = Stix.Pattern.parse("[file:hashes.MD5 = '79054025255fb1a26e4bc422aef54eb4' AND file:name = 'x']")
      iex> Stix.Pattern.values(pattern)
      [{"file", ["hashes", "MD5"], "79054025255fb1a26e4bc422aef54eb4", false}, {"file", ["name"], "x", true}]

      iex> {:ok, pattern} = Stix.Pattern.parse(
      ...>   "[(file:name = 'a' AND file:size = 'b') OR url:value = 'c'] AND [url:value = 'd'] OR [url:value = 'c']"
      ...> )
      iex> Stix.Pattern.values(pattern)
      [
        {"file", ["name"], "a", true},
        {"file", ["size"], "b", true},
        {"url", ["value"], "c", false},
        {"url", ["value"], "d", true}
      ]

  Each object type, path and value is listed once, in the order it first appears,
  and whole if it is whole anywhere in the pattern.
  """
  @spec values(t()) :: [{object_type :: String.t(), path(), String.t(), partial? :: boolean()}]
  def values(pattern) do
    found = pattern |> found(:observations, []) |> Enum.reverse()
    whole = for {type, path, value, false} <- found, into: MapSet.new(), do: {type, path, value}

    found
    |> Enum.map(fn {type, path, value, partial?} ->
      {type, path, value, partial? and not MapSet.member?(whole, {type, path, value})}
    end)
    |> Enum.uniq()
  end

  # The state starts as :observations, and is :comparisons inside brackets with
  # only ORs above. The first AND above a comparison makes it :partial, or :file
  # for an AND inside brackets whose comparisons are all on file, under which
  # only hashes are whole.
  defp found({:observation, comparison}, :observations, acc),
    do: found(comparison, :comparisons, acc)

  defp found({:observation, comparison}, state, acc), do: found(comparison, state, acc)

  defp found({:compare, {type, path}, _operator, value}, state, acc) do
    partial? = state == :partial or (state == :file and not match?(["hashes" | _], path))
    [{type, path, value, partial?} | acc]
  end

  defp found({tag, left, right} = operation, state, acc) do
    state = if tag == :and, do: anded(operation, state), else: state
    found(right, state, found(left, state, acc))
  end

  defp anded(_operation, :observations), do: :partial
  defp anded(operation, :comparisons), do: if(file?(operation), do: :file, else: :partial)
  defp anded(_operation, decided), do: decided

  defp file?({:compare, {type, _path}, _operator, _value}), do: type == "file"
  defp file?({_tag, left, right}), do: file?(left) and file?(right)

  # The level says which of observations or comparisons the tree is joining.
  defp expression({:and, left, right}, level),
    do: [grouped(left, [:or], level), " AND ", grouped(right, [:or, :and], level)]

  defp expression({:or, left, right}, level),
    do: [grouped(left, [], level), " OR ", grouped(right, [:or], level)]

  defp expression({:observation, comparison}, :observation),
    do: ["[", expression(comparison, :comparison), "]"]

  defp expression({:compare, {type, path}, operator, value}, :comparison),
    do: [
      object_type!(type),
      ":",
      path!(path),
      operator!(operator, {type, path}),
      text!(value, "value")
    ]

  defp expression(other, level), do: invalid!(Atom.to_string(level), other)

  defp grouped({tag, _left, _right} = operand, tags, level) do
    if tag in tags,
      do: ["(", expression(operand, level), ")"],
      else: expression(operand, level)
  end

  defp grouped(operand, _tags, level), do: expression(operand, level)

  defp object_type!(type) do
    if is_binary(type) and match?({:ok, {_, ^type}, ""}, object_type(type)),
      do: type,
      else: invalid!("object type", type)
  end

  defp path!(path) do
    if is_list(path) and path != [] and not List.improper?(path),
      do: Enum.map_intersperse(path, ".", &property/1),
      else: invalid!("path", path)
  end

  defp operator!(:eq, _target), do: " = "
  defp operator!(:issubset, target) when target in @networks, do: " ISSUBSET "
  defp operator!(operator, _target), do: invalid!("operator", operator)

  # Names that the parser reads as words are written bare, the others quoted.
  defp property(name) do
    if is_binary(name) and match?({:ok, {:word, ^name}, ""}, expect(name, &property?/1, [])),
      do: name,
      else: text!(name, "property name")
  end

  defp text!(value, part) do
    if is_binary(value) and String.valid?(value),
      do: ["'", String.replace(value, ["\\", "'"], &("\\" <> &1)), "'"],
      else: invalid!(part, value)
  end

  defp invalid!(part, value),
    do: raise(ArgumentError, "a pattern cannot hold the #{part} #{inspect(value)}")

  # The same rules hold inside and between the brackets.
  defp alternatives(text, operand),
    do: joined(text, "OR", :or, fn text -> joined(text, "AND", :and, operand) end)

  defp joined(text, word, tag, operand) do
    with {:ok, first, rest} <- operand.(text), do: joined(rest, word, tag, operand, first)
  end

  defp joined(text, word, tag, operand, left) do
    case token(text) do
      {{:word, ^word}, _at, rest} ->
        with {:ok, right, rest} <- operand.(rest),
             do: joined(rest, word, tag, operand, {tag, left, right})

      _other ->
        {:ok, left, text}
    end
  end

  defp observation(text) do
    case token(text) do
      {"[", _at, rest} ->
        with {:ok, comparison, rest} <- alternatives(rest, &comparison/1),
             {:ok, _bracket, rest} <- expect(rest, &(&1 == "]"), []),
             do: {:ok, {:observation, comparison}, rest}

      {"(", _at, rest} ->
        group(rest, &observation/1, @qualifiers)

      {token, at, _rest} ->
        unexpected(token, at, [])
    end
  end

  # Qualifiers can follow a group of observations, and are not supported yet.
  defp group(text, operand, unsupported) do
    with {:ok, grouped, rest} <- alternatives(text, operand),
         {:ok, _parenthesis, rest} <- expect(rest, &(&1 == ")"), unsupported),
         do: {:ok, grouped, rest}
  end

  defp comparison(text) do
    case token(text) do
      {"(", _at, rest} -> group(rest, &comparison/1, [])
      _other -> compare(text)
    end
  end

  defp compare(text) do
    with {:ok, {_, type}, rest} <- object_type(text),
         {:ok, _colon, rest} <- expect(rest, &(&1 == ":"), []),
         {:ok, path, rest} <- path(rest),
         {:ok, operator, rest} <- operator(rest, {type, path}),
         {:ok, {:text, value}, rest} <- value(rest, operator),
         do: {:ok, {:compare, {type, path}, operator, value}, rest}
  end

  # Types can have hyphens, while property names with them need quotes.
  defp object_type(text) do
    expect(
      text,
      &match?({kind, word} when kind in [:word, :hyphenated] and word not in @keywords, &1),
      [{:word, "EXISTS"} | not_exists(text)]
    )
  end

  # `NOT` can start a comparison only before `EXISTS`.
  defp not_exists(text) do
    with {{:word, "NOT"}, _at, rest} <- token(text),
         {{:word, "EXISTS"}, _at, _rest} <- token(rest),
         do: [{:word, "NOT"}],
         else: (_other -> [])
  end

  defp path(text) do
    with {:ok, {_, name}, rest} <- expect(text, &property?/1, []),
         {:ok, names, rest} <- path_after(token(rest), rest),
         do: {:ok, [name | names], rest}
  end

  defp path_after({".", _at, rest}, _text), do: path(rest)
  defp path_after(_token, text), do: {:ok, [], text}

  defp property?({:word, word}), do: word not in @keywords
  defp property?({:text, _text}), do: true
  defp property?(_token), do: false

  defp operator(text, target) do
    equal = %{"=" => :eq, "==" => :eq}

    operators =
      if target in @networks, do: Map.put(equal, {:word, "ISSUBSET"}, :issubset), else: equal

    words = ~w(NOT IN LIKE MATCHES ISSUBSET ISSUPERSET)
    # A list index would also go here.
    others = ["[", "!=", "<>", "<", "<=", ">", ">="]

    with {:ok, token, rest} <-
           expect(
             text,
             &is_map_key(operators, &1),
             others ++ for(word <- words, do: {:word, word})
           ),
         do: {:ok, operators[token], rest}
  end

  # The grammar allows other constants after `=`, but only text after `ISSUBSET`.
  defp value(text, operator) do
    unsupported = if operator == :eq, do: [:constant, {:word, "true"}, {:word, "false"}], else: []
    expect(text, &match?({:text, _}, &1), unsupported)
  end

  defp expect(text, expected?, unsupported) do
    {token, at, rest} = token(text)
    if expected?.(token), do: {:ok, token, rest}, else: unexpected(token, at, unsupported)
  end

  defp unexpected(:comment, at, _unsupported), do: {:error, {:unsupported, :until_1_0}, at}

  defp unexpected(token, at, unsupported) do
    if token in unsupported,
      do: {:error, {:unsupported, :until_1_0}, at},
      else: {:error, :invalid_pattern, at}
  end

  # The next token, the text that it starts and the text after it.
  defp token(<<space::utf8, rest::binary>>) when space in @spaces, do: token(rest)
  defp token(""), do: {:end, "", ""}

  defp token(<<symbol::binary-2, rest::binary>> = text) when symbol in ~w(== != <> <= >=),
    do: {symbol, text, rest}

  defp token(<<comment::binary-2, rest::binary>> = text) when comment in ["/*", "//"],
    do: {:comment, text, rest}

  # Binary, hexadecimal and timestamp constants.
  defp token(<<prefix, ?', rest::binary>> = text) when prefix in ~c"bht",
    do: {:constant, text, rest}

  defp token(<<?., digit, rest::binary>> = text) when digit in ?0..?9, do: {:constant, text, rest}

  defp token(<<symbol::binary-1, rest::binary>> = text) when symbol in ~w{[ ] ( ) : . = < >},
    do: {symbol, text, rest}

  defp token(<<?', rest::binary>> = text), do: quoted(rest, "", text)

  defp token(<<first, _::binary>> = text)
       when first in ?a..?z or first in ?A..?Z or first == ?_ do
    size = word_size(text, 0)
    <<word::binary-size(^size), rest::binary>> = text
    {if(String.contains?(word, "-"), do: {:hyphenated, word}, else: {:word, word}), text, rest}
  end

  defp token(<<first, rest::binary>> = text) when first in ?0..?9 or first in ~c"+-",
    do: {:constant, text, rest}

  defp token(text), do: {:invalid, text, text}

  # A backslash can only be before an apostrophe or another backslash.
  defp quoted(<<?\\, char, rest::binary>>, value, start) when char in ~c"\\'",
    do: quoted(rest, <<value::binary, char>>, start)

  defp quoted(<<?\\, _::binary>> = text, _value, _start), do: {:invalid, text, text}
  defp quoted(<<?', rest::binary>>, value, start), do: {{:text, value}, start, rest}
  defp quoted("", _value, start), do: {:invalid, start, start}

  defp quoted(<<char::utf8, rest::binary>>, value, start),
    do: quoted(rest, <<value::binary, char::utf8>>, start)

  defp quoted(text, _value, _start), do: {:invalid, text, text}

  defp word_size(<<char, rest::binary>>, size)
       when char in ?a..?z or char in ?A..?Z or char in ?0..?9 or char in ~c"_-",
       do: word_size(rest, size + 1)

  defp word_size(_rest, size), do: size
end
