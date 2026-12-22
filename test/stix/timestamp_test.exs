defmodule Stix.TimestampTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  doctest Stix.Timestamp

  alias Stix.{Error, Generators, Timestamp}

  test "keep their exact text" do
    for text <- [
          "2016-01-20T12:31:12Z",
          "2016-01-20T12:31:12.0Z",
          "2016-01-20T12:31:12.120Z",
          "2016-01-20T12:31:12.123456789012Z",
          "2016-12-31T23:59:60Z"
        ] do
      assert {:ok, timestamp} = Timestamp.parse(text)
      assert to_string(timestamp) == text
      assert JSON.encode!(timestamp) == ~s("#{text}")
    end
  end

  test "reject everything that is not RFC 3339 in UTC with Z" do
    for text <- [
          "2016-01-20T12:31:12.Z",
          "2016-01-20T12:31:12",
          "2016-01-20T12:31:12+00:00",
          "2016-01-20t12:31:12z",
          "2016-01-20 12:31:12Z",
          "2016-02-30T12:31:12Z",
          "2016-01-20T24:00:00Z",
          "2016-01-20T12:31:60Z",
          "2016-01-20T12:31Z",
          "2016-01-20T12:31:12Z\n",
          "2016-01-20",
          nil,
          1
        ] do
      assert {:error, %Error{reason: {:expected, :timestamp}}} = Timestamp.parse(text)
    end
  end

  test "compare at full precision" do
    ordered =
      ~w(2016-01-20T12:31:12Z 2016-01-20T12:31:12.09Z 2016-01-20T12:31:12.1Z
         2016-01-20T12:31:12.1000000001Z 2016-01-20T12:31:13Z 2016-12-31T23:59:59.9Z
         2016-12-31T23:59:60Z 2017-01-01T00:00:00Z)
      |> Enum.map(fn text -> text |> Timestamp.parse() |> Error.unwrap!() end)

    for {a, i} <- Enum.with_index(ordered), {b, j} <- Enum.with_index(ordered) do
      expected = if i < j, do: :lt, else: if(i == j, do: :eq, else: :gt)
      assert Timestamp.compare(a, b) == expected
    end

    for {a, b, expected} <- [
          {"", "0", :eq},
          {"1", "100", :eq},
          {"010", "01", :eq},
          {"1", "1001", :lt},
          {"", "001", :lt},
          {"2", "19", :gt}
        ] do
      timestamp = &%Timestamp{seconds: "2016-01-20T12:31:12", fraction: &1}
      opposite = %{lt: :gt, eq: :eq, gt: :lt}[expected]
      assert Timestamp.compare(timestamp.(a), timestamp.(b)) == expected
      assert Timestamp.compare(timestamp.(b), timestamp.(a)) == opposite
    end
  end

  test "compare fractions of the same length in the same second" do
    timestamp = &%Timestamp{seconds: "2016-01-20T12:31:12", fraction: &1}

    for {a, b, expected} <- [{"09", "10", :lt}, {"10", "10", :eq}, {"999", "100", :gt}] do
      assert Timestamp.compare(timestamp.(a), timestamp.(b)) == expected
    end
  end

  test "convert to microseconds, truncating" do
    for {text, expected} <- [
          {"2027-01-01T00:00:00Z", ~U[2027-01-01 00:00:00.000000Z]},
          {"2027-01-01T00:00:00.123Z", ~U[2027-01-01 00:00:00.123000Z]},
          {"2027-01-01T00:00:00.123456Z", ~U[2027-01-01 00:00:00.123456Z]},
          {"2027-01-01T00:00:00.123456789Z", ~U[2027-01-01 00:00:00.123456Z]},
          {"2027-01-01T00:00:00.1234569Z", ~U[2027-01-01 00:00:00.123456Z]},
          {"2016-12-31T23:59:60.5Z", ~U[2017-01-01 00:00:00.500000Z]}
        ] do
      datetime =
        text
        |> Timestamp.parse()
        |> Error.unwrap!()
        |> Timestamp.to_datetime(precision: :microsecond)

      assert datetime == expected
    end
  end

  test "convert to no other precision" do
    {:ok, timestamp} = Timestamp.parse("2027-01-01T00:00:00Z")

    for options <- [[precision: :millisecond], [precision: :second], [], [unit: :microsecond]] do
      assert_raise ArgumentError, fn -> Timestamp.to_datetime(timestamp, options) end
    end
  end

  test "convert from other time zones' UTC instant" do
    zoned = %{
      ~U[2016-01-20 13:00:00.000Z]
      | time_zone: "Europe/Madrid",
        utc_offset: 3600,
        zone_abbr: "CET"
    }

    assert {:ok, timestamp} = Timestamp.from_datetime(zoned)
    assert to_string(timestamp) == "2016-01-20T12:00:00.000Z"
  end

  property "timestamps print as they were read" do
    check all text <- Generators.timestamp() do
      assert {:ok, timestamp} = Timestamp.parse(text)
      assert to_string(timestamp) == text
    end
  end

  property "timestamps compare like the instants they represent" do
    check all a <- Generators.timestamp(0..6), b <- Generators.timestamp(0..6) do
      {:ok, a} = Timestamp.parse(a)
      {:ok, b} = Timestamp.parse(b)

      assert Timestamp.compare(a, b) ==
               DateTime.compare(Timestamp.to_datetime(a), Timestamp.to_datetime(b))
    end
  end
end
