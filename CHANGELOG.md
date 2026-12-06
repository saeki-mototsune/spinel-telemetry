# Changelog

## 0.2.0

Structured logs, traces and profiles, written as the protocol's Ruby SDK
writes them for a Rails application.

- `SpinelTelemetry::Attributes`: named values of four types (text,
  integer, double, boolean) in the order set, sent typed by a log record
  and plain by a span.
- `SpinelTelemetry::LogRecord`, `Envelope.log_envelope` and
  `Client#send_logs`: a batch of up to 100 log records as one envelope;
  `Client#log_defaults` for the attributes every record carries.
- `SpinelTelemetry::Transaction`, `SpinelTelemetry::Span`,
  `Envelope.transaction_envelope` and `Client#send_transaction`: a request
  or a job as a transaction with its spans, the trace's sampling context
  in the envelope header; `Span.status_for_http`.
- `SpinelTelemetry::Profile`, `Envelope.profiled_transaction_envelope`
  and `Client#send_profiled_transaction`: stack samples in the sample
  format (version 1), from backtrace lines or plain names, sent with their
  transaction.
- `Client.new_trace_id`, `Client.new_span_id`, `Client.trace_id_for` (a
  request's UUID as its trace id), `Json.decimal_text`,
  `Json.seconds_text`.
- The error envelope is unchanged, byte for byte.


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
