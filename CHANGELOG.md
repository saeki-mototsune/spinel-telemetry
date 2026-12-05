# Changelog

## 0.1.0

The first release: the error-sending half of cybertrain's error reporter,
as a library of its own.

- `SpinelTelemetry::Dsn`: reads and checks a DSN, with a reason for each
  refusal that never repeats the key.
- `SpinelTelemetry::ErrorEvent` and `SpinelTelemetry::Envelope`: an error
  event written as an envelope, byte for byte deterministic; a backtrace's
  frames, oldest first.
- `SpinelTelemetry::Client` and `SpinelTelemetry::Transport`: the POST of
  one envelope through a transport the program supplies, and the sampling
  helpers.
