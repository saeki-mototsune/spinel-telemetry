# SpinelTelemetry::Client over a recording Transport: what it hands the
# transport (the endpoint, the envelope, the content type and the auth
# header), a fresh event id each time, the status it answers, a raising
# transport, a DSN that does not read, and the sampling helpers.
require "spinel-telemetry"
require_relative "support/check"

NOON = Time.utc(2026, 11, 11, 12)

def no_context
  h = { "" => "" }
  h.delete("")
  h
end

def plain_event(message)
  SpinelTelemetry::ErrorEvent.new("RuntimeError", message, "", "", "", "", "test", "", true, no_context,
                                  Array.new(0) { "" }, NOON)
end

# Records each POST and answers `status`.
class Recorder < SpinelTelemetry::Transport
  attr_reader :urls, :bodies, :types, :auths

  def initialize(status)
    @status = status
    @urls = Array.new(0) { "" }
    @bodies = Array.new(0) { "" }
    @types = Array.new(0) { "" }
    @auths = Array.new(0) { "" }
  end

  def post_envelope(url, body, content_type, headers)
    @urls << url
    @bodies << body
    @types << content_type
    @auths << headers["X-Sentry-Auth"].to_s
    @status
  end
end

class RefusedError < StandardError
end

# Raises what a refused connection would.
class Refusing < SpinelTelemetry::Transport
  def post_envelope(url, body, content_type, headers)
    raise RefusedError, "connection refused"
  end
end

# The `"event_id":"..."` value of an envelope's first line.
def event_id_of(body)
  first = body.split("\n")[0].to_s
  at = first.index("\"event_id\":\"").to_i + 12
  first.byteslice(at, 32).to_s
end

def hex32?(text)
  s = text.to_s
  return false unless s.bytesize == 32

  i = 0
  while i < 32
    b = s.getbyte(i).to_i
    return false unless (b >= 48 && b <= 57) || (b >= 97 && b <= 102)

    i += 1
  end
  true
end

test "one POST to the endpoint, with the envelope, its type and the auth header" do
  rec = Recorder.new(200)
  client = SpinelTelemetry::Client.new("https://pub:secret@h.example/base/42", rec, "myapp/1.2")
  status = client.send_error(plain_event("boom"), NOON)
  assert_equal 200, status
  assert_equal ["https://h.example/base/api/42/envelope/"], rec.urls
  assert_equal ["application/x-sentry-envelope"], rec.types
  assert_equal ["Sentry sentry_version=7, sentry_key=pub, sentry_client=myapp/1.2"], rec.auths
  body = rec.bodies[0].to_s
  id = event_id_of(body)
  assert hex32?(id), id
  assert_equal SpinelTelemetry::Envelope.error_envelope(plain_event("boom"), "https://pub@h.example/base/42", id, NOON),
               body
  refute body.include?("secret"), body
  assert_equal "myapp/1.2", client.client_name
  assert_equal "42", client.client_dsn.dsn_project_id
end

test "each send has its own event id, and the status is the transport's" do
  rec = Recorder.new(429)
  client = SpinelTelemetry::Client.new("http://k@127.0.0.1:9000/7", rec, "t/0")
  assert_equal 429, client.send_error(plain_event("a"), NOON)
  assert_equal 429, client.send_error(plain_event("b"), NOON)
  refute event_id_of(rec.bodies[0].to_s) == event_id_of(rec.bodies[1].to_s)
  assert hex32?(SpinelTelemetry::Client.new_event_id)
end

test "what the transport raises is raised" do
  client = SpinelTelemetry::Client.new("http://k@127.0.0.1:9/7", Refusing.new, "t/0")
  assert_equal "connection refused", assert_raises("RefusedError") { client.send_error(plain_event("x"), NOON) }
end

test "the base transport sends nothing and answers 0" do
  client = SpinelTelemetry::Client.new("http://k@127.0.0.1:9/7", SpinelTelemetry::Transport.new, "t/0")
  assert_equal 0, client.send_error(plain_event("x"), NOON)
end

test "a DSN that does not read is an ArgumentError naming the part" do
  assert_equal "no public key before the @",
               assert_raises("ArgumentError") { SpinelTelemetry::Client.new("https://h/1", Recorder.new(200), "t/0") }
end

test "sampling: draw < rate, the draw in 0.0...1.0" do
  assert SpinelTelemetry::Client.sampled?(0.25, 0.24)
  refute SpinelTelemetry::Client.sampled?(0.25, 0.25)
  refute SpinelTelemetry::Client.sampled?(0.0, 0.0)
  assert SpinelTelemetry::Client.sampled?(1.0, 0.999)
  i = 0
  while i < 20
    draw = SpinelTelemetry::Client.sample_draw
    assert draw >= 0.0 && draw < 1.0
    i += 1
  end
end

test "the version" do
  assert_equal "0.1.0", SpinelTelemetry::VERSION
end

SpinelTelemetryTest.summary
