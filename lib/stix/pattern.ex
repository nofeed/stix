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

  `AND` binds tighter than `OR`, and both group from the left.

  The rest of the language is planned for version 1.0: other operators, other
  constants, list indexes, parentheses, qualifiers, `FOLLOWEDBY` and comments. Until
  then it is an error with the reason `{:unsupported, :until_1_0}`, at the first
  such part. Anything that is not a pattern has the reason `:invalid_pattern`.

      iex> {:error, error} = Stix.Pattern.parse("[file:size > 10]")
      iex> {error.reason, error.position}
      {{:unsupported, :until_1_0}, 11}

  Decoding and building an indicator do not parse its pattern.
  """

  alias Stix.Error

  @type path :: [String.t(), ...]
  @type comparison ::
          {:compare, {object_type :: String.t(), path()}, :eq, String.t()}
          | {:and, comparison(), comparison()}
          | {:or, comparison(), comparison()}
  @type t :: {:observation, comparison()} | {:and, t(), t()} | {:or, t(), t()}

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

      {token, at, _rest} ->
        unexpected(token, at, ["("])
    end
  end

  defp comparison(text) do
    with {:ok, {_, type}, rest} <- object_type(text),
         {:ok, _colon, rest} <- expect(rest, &(&1 == ":"), []),
         {:ok, path, rest} <- path(rest),
         {:ok, _equals, rest} <- operator(rest),
         {:ok, {:text, value}, rest} <- value(rest),
         do: {:ok, {:compare, {type, path}, :eq, value}, rest}
  end

  # Types can have hyphens, while property names with them need quotes.
  defp object_type(text) do
    expect(
      text,
      &match?({kind, word} when kind in [:word, :hyphenated] and word not in @keywords, &1),
      ["(", {:word, "NOT"}, {:word, "EXISTS"}]
    )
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

  defp operator(text) do
    words = ~w(NOT IN LIKE MATCHES ISSUBSET ISSUPERSET)
    # A list index would also go here.
    others = ["[", "!=", "<>", "<", "<=", ">", ">="]
    expect(text, &(&1 in ["=", "=="]), others ++ for(word <- words, do: {:word, word}))
  end

  defp value(text),
    do: expect(text, &match?({:text, _}, &1), [:constant, {:word, "true"}, {:word, "false"}])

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

  defp token(<<symbol::binary-1, rest::binary>> = text) when symbol in ~w{[ ] ( : . = < >},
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
