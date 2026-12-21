# STIX_MAX_RUNS raises the number of runs of every property, as for nightly
# runs, which then have no time limit.
runs = System.get_env("STIX_MAX_RUNS")
if runs, do: Application.put_env(:stream_data, :max_runs, String.to_integer(runs))

ExUnit.start(timeout: if(runs, do: :infinity, else: 60_000))
