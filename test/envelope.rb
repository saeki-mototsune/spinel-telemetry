# SpinelTelemetry::Envelope and Json: an error event written as an
# envelope, byte for byte (the event id and the times are given), the
# fields left out when empty, the item length in bytes, the frames of a
# backtrace, and the JSON quoting of text that is not valid UTF-8.
require "spinel-telemetry/envelope"
require_relative "support/check"

Envelope = SpinelTelemetry::Envelope
Json = SpinelTelemetry::Json
NOON = Time.utc(2026, 11, 11, 12)
LATER = Time.utc(2026, 11, 11, 12, 0, 1)
ID = "0123456789abcdef0123456789abcdef"

def no_context
  h = { "" => "" }
  h.delete("")
  h
end

def no_frames
  Array.new(0) { "" }
end

def plain_event(message)
  SpinelTelemetry::ErrorEvent.new("RuntimeError", message, "", "", "", "", "test", "", true, no_context,
                                  no_frames, NOON)
end

def request_event
  context = no_context
  context["order_id"] = "7"
  SpinelTelemetry::ErrorEvent.new("RuntimeError", "boom", "ThingsController#boom", "r-1", "GET", "/things/boom",
                                  "production", "abc123", false, context, ["app/a.rb:3:in 'A#b'"], NOON)
end

test "an event in a request, every field present" do
  expected = "{\"event_id\":\"#{ID}\",\"timestamp\":\"2026-11-11T12:00:00.000Z\",\"platform\":\"ruby\"," \
             "\"level\":\"error\",\"environment\":\"production\",\"release\":\"abc123\"," \
             "\"transaction\":\"ThingsController#boom\",\"exception\":{\"values\":[{\"type\":\"RuntimeError\"," \
             "\"value\":\"boom\",\"mechanism\":{\"type\":\"generic\",\"handled\":false},\"stacktrace\":" \
             "{\"frames\":[{\"filename\":\"app/a.rb\",\"lineno\":3,\"function\":\"A#b\"}]}}]}," \
             "\"tags\":{\"request_id\":\"r-1\"},\"request\":{\"method\":\"GET\",\"url\":\"/things/boom\"}," \
             "\"extra\":{\"order_id\":\"7\"}}"
  assert_equal expected, Envelope.event_json(request_event, ID)
end

test "the envelope: its header, the item header and the event" do
  event = plain_event("plain")
  body = Envelope.event_json(event, ID)
  text = Envelope.error_envelope(event, "https://k@h/1", ID, LATER)
  lines = text.split("\n")
  assert_equal 3, lines.size
  assert_equal "{\"event_id\":\"#{ID}\",\"sent_at\":\"2026-11-11T12:00:01.000Z\",\"dsn\":\"https://k@h/1\"}", lines[0]
  assert_equal "{\"type\":\"event\",\"content_type\":\"application/json\",\"length\":#{body.bytesize}}", lines[1]
  assert_equal body, lines[2]
  assert text.end_with?("\n")
end

test "an event outside a request has no tags, request, transaction or release" do
  event = Envelope.event_json(plain_event("plain"), ID)
  refute event.include?("\"tags\""), event
  refute event.include?("\"request\""), event
  refute event.include?("\"transaction\""), event
  refute event.include?("\"release\""), event
  refute event.include?("\"stacktrace\""), event
  assert event.include?("\"handled\":true"), event
  assert event.include?("\"extra\":{}"), event
end

test "the item header's length is the event's size in bytes, non-ASCII text included" do
  event = plain_event("bad 日本")
  body = Envelope.event_json(event, ID)
  assert body.include?("bad 日本"), body
  lines = Envelope.error_envelope(event, "https://k@h/1", ID, NOON).split("\n")
  assert_equal "{\"type\":\"event\",\"content_type\":\"application/json\",\"length\":#{body.bytesize}}", lines[1]
  refute body.bytesize == body.size
end

test "frames, oldest first" do
  assert_equal %([{"filename":"x.rb","lineno":1,"function":"<main>"},{"filename":"app/models/a.rb","lineno":3,"function":"A#b"}]),
               Envelope.frames_json(["app/models/a.rb:3:in 'A#b'", "x.rb:1:in `<main>'"])
  assert_equal %([{"filename":"weird"}]), Envelope.frames_json(["weird"])
  assert_equal %([{"filename":"a.rb:x:in 'm'"},{"filename":"a.rb:3:in m"}]),
               Envelope.frames_json(["a.rb:3:in m", "a.rb:x:in 'm'"])
  assert_equal %([{"filename":":3:in 'm'"}]), Envelope.frames_json([":3:in 'm'"])
  assert_equal %([{"filename":"a.rb:1234567890:in 'm'"}]), Envelope.frames_json(["a.rb:1234567890:in 'm'"])
  assert_equal "[]", Envelope.frames_json(no_frames)
end

test "a time in UTC with milliseconds" do
  assert_equal "2026-11-11T12:00:00.000Z", Envelope.iso8601(NOON)
  assert_equal "2026-11-11T03:00:00.250Z", Envelope.iso8601(Time.at(1_794_366_000.25).getutc)
end

test "JSON strings: escapes, control bytes and invalid UTF-8" do
  assert_equal "\"a \\\"b\\\" \\\\ c\"", Json.quote_text("a \"b\" \\ c")
  assert_equal "\"\\n\\r\\t\\u0001\\u007f\"", Json.quote_text("\n\r\t\x01\x7f")
  assert_equal "\"日本\"", Json.quote_text("日本")
  bad = "a\xFFb"
  assert_equal "\"a\\ufffdb\"", Json.quote_text(bad)
  assert_equal "\"\"", Json.quote_text("")
end

SpinelTelemetryTest.summary
