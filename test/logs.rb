# SpinelTelemetry::Attributes, LogRecord and the log envelope: typed
# attributes in the order set, the defaults a record does not set, a
# batch written byte for byte, the levels and their severity numbers,
# and Client#send_logs over a recording transport.
require "spinel-telemetry"
require_relative "support/check"

NOON = Time.utc(2026, 11, 11, 12)
LATER = Time.utc(2026, 11, 11, 12, 0, 1)
TRACE = "3f2a9c1e6c1d4f0b9a520d1e2f3a4b5c"

# Records each POST and answers 200.
class LogRecorder < SpinelTelemetry::Transport
  attr_reader :bodies, :urls

  def initialize
    @bodies = Array.new(0) { "" }
    @urls = Array.new(0) { "" }
  end

  def post_envelope(url, body, content_type, headers)
    @urls << url
    @bodies << body
    200
  end
end

def no_attributes
  SpinelTelemetry::Attributes.new
end

def records_of(count)
  out = Array.new(0) { SpinelTelemetry::LogRecord.new("info", "", NOON, "", "", no_attributes) }
  i = 0
  while i < count
    out << SpinelTelemetry::LogRecord.new("info", "line #{i}", NOON, TRACE, "", no_attributes)
    i += 1
  end
  out
end

test "attributes: typed and plain, in the order first set, a second set replacing the value" do
  a = SpinelTelemetry::Attributes.new
  a.set_text("controller", "ArticlesController")
  a.set_integer("status", 200)
  a.set_double("duration_ms", 12.25)
  a.set_boolean("cached", false)
  a.set_integer("status", 500)
  assert_equal 4, a.attribute_count
  assert_equal ["controller", "status", "duration_ms", "cached"], a.attribute_names
  assert_equal "500", a.attribute_json("status")
  assert_equal "integer", a.attribute_type("status")
  assert_equal "", a.attribute_json("missing")
  assert a.attribute_set?("cached")
  refute a.attribute_set?("missing")
  assert_equal "{\"controller\":\"ArticlesController\",\"status\":500,\"duration_ms\":12.25,\"cached\":false}",
               a.plain_json
  assert_equal "{\"controller\":{\"value\":\"ArticlesController\",\"type\":\"string\"}," \
               "\"status\":{\"value\":500,\"type\":\"integer\"}," \
               "\"duration_ms\":{\"value\":12.25,\"type\":\"double\"}," \
               "\"cached\":{\"value\":false,\"type\":\"boolean\"}}",
               a.typed_json(no_attributes)
end

test "attributes: the defaults a record does not set follow its own" do
  own = SpinelTelemetry::Attributes.new
  own.set_text("sentry.environment", "staging")
  defaults = SpinelTelemetry::Attributes.new
  defaults.set_text("sentry.sdk.name", "app")
  defaults.set_text("sentry.environment", "production")
  assert_equal "{\"sentry.environment\":{\"value\":\"staging\",\"type\":\"string\"}," \
               "\"sentry.sdk.name\":{\"value\":\"app\",\"type\":\"string\"}}",
               own.typed_json(defaults)
end

test "decimals: six places at most, trailing zeros dropped, not finite as 0" do
  assert_equal "12.25", SpinelTelemetry::Json.decimal_text(12.2500004)
  assert_equal "3", SpinelTelemetry::Json.decimal_text(3.0)
  assert_equal "-0.5", SpinelTelemetry::Json.decimal_text(-0.5)
  assert_equal "0", SpinelTelemetry::Json.decimal_text(0.0000001)
  assert_equal "0.000001", SpinelTelemetry::Json.decimal_text(0.000001)
  assert_equal "1.5", SpinelTelemetry::Json.decimal_text(1.4999999)
  assert_equal "0", SpinelTelemetry::Json.decimal_text(0.0 / 0.0)
  assert_equal "0", SpinelTelemetry::Json.decimal_text(1.0 / 0.0)
end

test "seconds: since the epoch, with six digits of microseconds" do
  assert_equal "1794398400.000000", SpinelTelemetry::Json.seconds_text(NOON)
  assert_equal "1794398401.000000", SpinelTelemetry::Json.seconds_text(LATER)
end

test "levels: the six names, their severity numbers, a logger's names read" do
  assert_equal [1, 5, 9, 13, 17, 21],
               SpinelTelemetry::LogRecord::LEVELS.map { |l| SpinelTelemetry::LogRecord.severity_number(l) }
  assert_equal 0, SpinelTelemetry::LogRecord.severity_number("verbose")
  assert_equal "warn", SpinelTelemetry::LogRecord.level_for("WARN")
  assert_equal "warn", SpinelTelemetry::LogRecord.level_for("warning")
  assert_equal "info", SpinelTelemetry::LogRecord.level_for("INFO")
  assert_equal "error", SpinelTelemetry::LogRecord.level_for("UNKNOWN")
  assert_equal "the level must be trace, debug, info, warn, error or fatal",
               assert_raises("ArgumentError") { SpinelTelemetry::LogRecord.new("verbose", "x", NOON, "", "", no_attributes) }
end

test "a record as JSON: the ids only when given, the body quoted" do
  attrs = SpinelTelemetry::Attributes.new
  attrs.set_text("sentry.origin", "auto.log.app")
  record = SpinelTelemetry::LogRecord.new("warn", "slow \"query\"", NOON, TRACE, "b0e6f15b45c36b12", attrs)
  assert_equal "{\"timestamp\":1794398400.000000,\"trace_id\":\"#{TRACE}\",\"span_id\":\"b0e6f15b45c36b12\"," \
               "\"level\":\"warn\",\"severity_number\":13,\"body\":\"slow \\\"query\\\"\"," \
               "\"attributes\":{\"sentry.origin\":{\"value\":\"auto.log.app\",\"type\":\"string\"}}}",
               SpinelTelemetry::Envelope.log_json(record, no_attributes)
  bare = SpinelTelemetry::LogRecord.new("info", "ok", NOON, "", "", no_attributes)
  assert_equal "{\"timestamp\":1794398400.000000,\"level\":\"info\",\"severity_number\":9,\"body\":\"ok\",\"attributes\":{}}",
               SpinelTelemetry::Envelope.log_json(bare, no_attributes)
end

test "a batch: the envelope header, one log item with its count and length, the items" do
  records = records_of(2)
  body = SpinelTelemetry::Envelope.log_envelope(records, no_attributes, "https://pub@h.example/42", LATER)
  lines = body.split("\n")
  assert_equal 3, lines.size
  assert_equal "{\"sent_at\":\"2026-11-11T12:00:01.000Z\",\"dsn\":\"https://pub@h.example/42\"}", lines[0]
  payload = "{\"items\":[" \
            "{\"timestamp\":1794398400.000000,\"trace_id\":\"#{TRACE}\",\"level\":\"info\",\"severity_number\":9,\"body\":\"line 0\",\"attributes\":{}}," \
            "{\"timestamp\":1794398400.000000,\"trace_id\":\"#{TRACE}\",\"level\":\"info\",\"severity_number\":9,\"body\":\"line 1\",\"attributes\":{}}" \
            "]}"
  assert_equal "{\"type\":\"log\",\"item_count\":2,\"content_type\":\"application/vnd.sentry.items.log+json\"," \
               "\"length\":#{payload.bytesize}}", lines[1]
  assert_equal payload, lines[2]
  assert body.end_with?("\n")
end

test "send_logs: one POST with the defaults, the status answered" do
  rec = LogRecorder.new
  client = SpinelTelemetry::Client.new("https://pub:secret@h.example/42", rec, "myapp/1.2")
  defaults = client.log_defaults("production", "v9", "web-1")
  assert_equal ["sentry.sdk.name", "sentry.sdk.version", "sentry.environment", "sentry.release", "server.address"],
               defaults.attribute_names
  assert_equal "\"myapp\"", defaults.attribute_json("sentry.sdk.name")
  assert_equal "\"1.2\"", defaults.attribute_json("sentry.sdk.version")
  records = records_of(1)
  assert_equal 200, client.send_logs(records, defaults, LATER)
  assert_equal ["https://h.example/api/42/envelope/"], rec.urls
  assert_equal SpinelTelemetry::Envelope.log_envelope(records, defaults, "https://pub@h.example/42", LATER), rec.bodies[0]
  refute rec.bodies[0].to_s.include?("secret")
  bare = client.log_defaults("test", "", "")
  assert_equal ["sentry.sdk.name", "sentry.sdk.version", "sentry.environment"], bare.attribute_names
end

test "send_logs: no record, or more than 100, is an ArgumentError" do
  client = SpinelTelemetry::Client.new("https://pub@h.example/42", LogRecorder.new, "t/0")
  assert_equal "no log records to send",
               assert_raises("ArgumentError") { client.send_logs(records_of(0), no_attributes, NOON) }
  assert_equal "at most 100 log records an envelope",
               assert_raises("ArgumentError") { client.send_logs(records_of(101), no_attributes, NOON) }
  assert_equal 200, client.send_logs(records_of(100), no_attributes, NOON)
end

SpinelTelemetryTest.summary
