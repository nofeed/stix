defmodule Stix.Timestamp do
  @moduledoc """
  RFC 3339 UTC timestamps, as restricted by STIX 2.1 section 2.16.

  STIX puts no upper bound on sub-second precision and RFC 3339 allows leap
  seconds. `DateTime` supports neither, so the original digits are kept and a
  timestamp always prints exactly as it was read:

      iex> {:ok, timestamp} = Stix.Timestamp.parse("2016-01-20T12:31:12.1234567890Z")
      iex> to_string(timestamp)
      "2016-01-20T12:31:12.1234567890Z"
  """

  alias Stix.Error

  @enforce_keys [:seconds]
  defstruct [:seconds, fraction: ""]

  @typedoc "`seconds` is `YYYY-MM-DDTHH:mm:ss`; `fraction` holds the sub-second digits."
  @type t :: %__MODULE__{seconds: String.t(), fraction: String.t()}

  @doc """
  Parses `YYYY-MM-DDTHH:mm:ss[.s+]Z`.

      iex> {:error, error} = Stix.Timestamp.parse("2016-01-20T12:31:12+01:00")
      iex> error.reason
      {:expected, :timestamp}
  """
  @spec parse(String.t()) :: {:ok, t()} | {:error, Error.t()}
  def parse(<<date::binary-10, "T", time::binary-8, rest::binary>>) do
    with {:ok, _date} <- Date.from_iso8601(date),
         true <- time?(time),
         {:ok, fraction} <- fraction(rest) do
      {:ok, %__MODULE__{seconds: date <> "T" <> time, fraction: fraction}}
    else
      _ -> Error.new({:expected, :timestamp})
    end
  end

  def parse(_value), do: Error.new({:expected, :timestamp})

  @doc """
  Converts a `DateTime` to UTC, keeping its precision.

      iex> {:ok, timestamp} = Stix.Timestamp.from_datetime(~U[2016-01-20 12:31:12.120Z])
      iex> to_string(timestamp)
      "2016-01-20T12:31:12.120Z"
  """
  @spec from_datetime(DateTime.t()) :: {:ok, t()} | {:error, Error.t()}
  def from_datetime(%DateTime{} = datetime) do
    datetime |> DateTime.shift_zone!("Etc/UTC") |> DateTime.to_iso8601() |> parse()
  end

  @doc """
  Converts to a `DateTime`, truncating to microseconds.

  A leap second becomes the first second of the next minute, as in POSIX time.

      iex> {:ok, timestamp} = Stix.Timestamp.parse("2016-12-31T23:59:60.5Z")
      iex> Stix.Timestamp.to_datetime(timestamp)
      ~U[2017-01-01 00:00:00.5Z]
  """
  @spec to_datetime(t()) :: DateTime.t()
  def to_datetime(%__MODULE__{seconds: <<minute::binary-17, "60">>} = timestamp) do
    %{timestamp | seconds: minute <> "59"} |> to_datetime() |> DateTime.add(1, :second)
  end

  def to_datetime(%__MODULE__{} = timestamp) do
    {:ok, datetime, 0} = timestamp |> to_string() |> DateTime.from_iso8601()
    datetime
  end

  @doc """
  Like `to_datetime/1`, with microsecond precision whatever the precision of
  the text, as Ecto's `:utc_datetime_usec` needs. Digits after the sixth are
  truncated.

      iex> {:ok, timestamp} = Stix.Timestamp.parse("2016-01-20T12:31:12Z")
      iex> Stix.Timestamp.to_datetime(timestamp, precision: :microsecond)
      ~U[2016-01-20 12:31:12.000000Z]

  Raises `ArgumentError` for any other option.
  """
  @spec to_datetime(t(), precision: :microsecond) :: DateTime.t()
  def to_datetime(%__MODULE__{} = timestamp, precision: :microsecond) do
    %DateTime{microsecond: {microsecond, _precision}} = datetime = to_datetime(timestamp)
    %{datetime | microsecond: {microsecond, 6}}
  end

  def to_datetime(%__MODULE__{}, options),
    do: raise(ArgumentError, "expected precision: :microsecond, got: #{inspect(options)}")

  @doc """
  Compares two timestamps at full precision.

      iex> {:ok, a} = Stix.Timestamp.parse("2016-01-20T12:31:12Z")
      iex> {:ok, b} = Stix.Timestamp.parse("2016-01-20T12:31:12.000Z")
      iex> Stix.Timestamp.compare(a, b)
      :eq
  """
  @spec compare(t(), t()) :: :lt | :eq | :gt
  def compare(%__MODULE__{seconds: a}, %__MODULE__{seconds: b}) when a != b, do: order(a, b)

  # Digits of the same length compare as decimals do. Only fractions of
  # different lengths need their trailing zeros cut.
  def compare(%__MODULE__{fraction: a}, %__MODULE__{fraction: b})
      when byte_size(a) == byte_size(b),
      do: order(a, b)

  def compare(%__MODULE__{} = a, %__MODULE__{} = b), do: order(instant(a), instant(b))

  defp order(a, b) when a < b, do: :lt
  defp order(a, b) when a > b, do: :gt
  defp order(_a, _b), do: :eq

  @doc false
  # A term that compares as the instant does: fixed-width UTC text sorts
  # chronologically, and the fraction without its trailing zeros sorts as a
  # decimal does.
  @spec instant(t()) :: {String.t(), String.t()}
  def instant(%__MODULE__{seconds: seconds, fraction: fraction}),
    do: {seconds, String.trim_trailing(fraction, "0")}

  @doc false
  # Whether it has the precision that `created` and `modified` need.
  @spec milliseconds?(t()) :: boolean()
  def milliseconds?(%__MODULE__{fraction: fraction}), do: byte_size(fraction) >= 3

  @doc false
  @spec now() :: t()
  def now do
    {:ok, now} = from_datetime(DateTime.utc_now(:millisecond))
    now
  end

  @doc false
  # The current time, or one millisecond past `previous` if the clock has not
  # moved beyond it, so that a new version is always later than the last one.
  @spec now_after(t()) :: {:ok, t()} | {:error, Error.t()}
  def now_after(%__MODULE__{} = previous) do
    next =
      previous
      |> to_datetime()
      |> DateTime.truncate(:millisecond)
      |> DateTime.add(1, :millisecond)

    [DateTime.utc_now(:millisecond), next] |> Enum.max(DateTime) |> from_datetime()
  end

  defp fraction("Z"), do: {:ok, ""}

  defp fraction("." <> rest) when byte_size(rest) > 1 do
    with <<digits::binary-size(byte_size(^rest) - 1), "Z">> <- rest,
         true <- digits?(digits),
         do: {:ok, digits}
  end

  defp fraction(_rest), do: :error

  @doc false
  @spec digits?(binary()) :: boolean()
  def digits?(<<digit, rest::binary>>) when digit in ?0..?9, do: digits?(rest)
  def digits?(rest), do: rest == ""

  # Leap seconds are only ever inserted at the end of a UTC day.
  defp time?("23:59:60"), do: true
  defp time?(time), do: match?({:ok, _time}, Time.from_iso8601(time))

  defimpl String.Chars do
    def to_string(%{seconds: seconds, fraction: ""}), do: seconds <> "Z"
    def to_string(%{seconds: seconds, fraction: fraction}), do: "#{seconds}.#{fraction}Z"
  end

  defimpl JSON.Encoder do
    def encode(timestamp, encoder), do: timestamp |> to_string() |> encoder.(encoder)
  end
end
