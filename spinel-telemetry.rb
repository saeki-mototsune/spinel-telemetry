# spinel-telemetry: sends a program's telemetry to a collector, for Spinel,
# written in Ruby.
#
# `require "spinel-telemetry"` loads SpinelTelemetry::Client and what it
# runs on: the DSN, the error event, log records and their attributes,
# transactions and spans, profiles, the envelope writer and the Transport
# a program subclasses to carry an envelope over its own HTTP client.
# It links nothing beyond SecureRandom.
#
#   client = SpinelTelemetry::Client.new(dsn, MyTransport.new, "myapp/1.0")
#   status = client.send_error(event, Time.now)
#   status = client.send_logs(records, client.log_defaults("production", "v1", "web-1"), Time.now)
#   status = client.send_profiled_transaction(transaction, profile, Time.now)
require "spinel-telemetry/client"

module SpinelTelemetry
  VERSION = "0.2.0"
end
