# SpinelTelemetry::Span, Transaction and Profile: a request's transaction
# and its spans written byte for byte, the HTTP status as a span status,
# a profile's frames and stacks kept once, its frames read from backtrace
# lines and from plain names, and Client#send_transaction and
# #send_profiled_transaction over a recording transport.
require "spinel-telemetry"
require_relative "support/check"

NOON = Time.utc(2026, 11, 11, 12)
ONE = Time.utc(2026, 11, 11, 12, 0, 1)
TWO = Time.utc(2026, 11, 11, 12, 0, 2)
TRACE = "3f2a9c1e6c1d4f0b9a520d1e2f3a4b5c"
EVENT = "0123456789abcdef0123456789abcdef"
PROFILE = "fedcba9876543210fedcba9876543210"

# Records each POST and answers 202.
class TraceRecorder < SpinelTelemetry::Transport
  attr_reader :bodies

  def initialize
    @bodies = Array.new(0) { "" }
  end

  def post_envelope(url, body, content_type, headers)
    @bodies << body
    202
  end
end

def request_transaction
  tx = SpinelTelemetry::Transaction.new(
    "ArticlesController#index", "view", "http.server", "auto.http.app", TRACE, "a000000000000001", "",
    NOON, TWO, "production", "v1.4.0", "req-1", "GET", "/articles"
  )
  tx.transaction_status = SpinelTelemetry::Span.status_for_http(200)
  tx.transaction_data.set_integer("http.response.status_code", 200)
  span = SpinelTelemetry::Span.new(TRACE, "b000000000000002", "a000000000000001", "db.sql.query",
                                   "SELECT * FROM articles", "auto.db.app", NOON, ONE)
  span.span_data.set_text("db.system", "sqlite")
  tx.add_span(span)
  tx
end

def bare_transaction
  SpinelTelemetry::Transaction.new("WelcomeJob", "task", "queue.process", "", TRACE, "a000000000000001", "",
                                   NOON, ONE, "test", "", "", "", "")
end

def small_profile
  profile = SpinelTelemetry::Profile.new("/srv/app/", "x86_64", "Linux", "6.8.0", "ruby", "3.3.6")
  leaf = "/srv/app/app/models/article.rb:12:in 'Blog::Article#title'"
  root = "/gems/web/server.rb:40:in 'serve'"
  profile.add_sample([leaf, root], 0, "1")
  profile.add_sample(["ArticlesController#index"], 10_000_000, "1")
  profile.add_sample([leaf, root], 20_000_000, "1")
  profile.profile_active_thread_id = "1"
  profile
end

test "the HTTP status as a span status" do
  assert_equal "ok", SpinelTelemetry::Span.status_for_http(204)
  assert_equal "not_found", SpinelTelemetry::Span.status_for_http(404)
  assert_equal "resource_exhausted", SpinelTelemetry::Span.status_for_http(429)
  assert_equal "internal_error", SpinelTelemetry::Span.status_for_http(500)
  assert_equal "", SpinelTelemetry::Span.status_for_http(302)
  assert_equal "", SpinelTelemetry::Span.status_for_http(418)
end

test "a transaction as JSON: the trace context, the request, the spans" do
  expected = "{\"event_id\":\"#{EVENT}\",\"type\":\"transaction\",\"platform\":\"ruby\"," \
             "\"timestamp\":1794398402.000000,\"start_timestamp\":1794398400.000000," \
             "\"environment\":\"production\",\"release\":\"v1.4.0\",\"transaction\":\"ArticlesController#index\"," \
             "\"transaction_info\":{\"source\":\"view\"}," \
             "\"contexts\":{\"trace\":{\"trace_id\":\"#{TRACE}\",\"span_id\":\"a000000000000001\",\"op\":\"http.server\"," \
             "\"status\":\"ok\",\"origin\":\"auto.http.app\",\"data\":{\"http.response.status_code\":200}}}," \
             "\"tags\":{\"request_id\":\"req-1\"},\"request\":{\"method\":\"GET\",\"url\":\"/articles\"}," \
             "\"spans\":[{\"trace_id\":\"#{TRACE}\",\"span_id\":\"b000000000000002\",\"parent_span_id\":\"a000000000000001\"," \
             "\"start_timestamp\":1794398400.000000,\"timestamp\":1794398401.000000," \
             "\"description\":\"SELECT * FROM articles\",\"op\":\"db.sql.query\",\"origin\":\"auto.db.app\"," \
             "\"data\":{\"db.system\":\"sqlite\"}}]}"
  assert_equal expected, SpinelTelemetry::Envelope.transaction_json(request_transaction, EVENT)
end

test "a transaction outside a request leaves out what is empty" do
  assert_equal "{\"event_id\":\"#{EVENT}\",\"type\":\"transaction\",\"platform\":\"ruby\"," \
               "\"timestamp\":1794398401.000000,\"start_timestamp\":1794398400.000000," \
               "\"environment\":\"test\",\"transaction\":\"WelcomeJob\",\"transaction_info\":{\"source\":\"task\"}," \
               "\"contexts\":{\"trace\":{\"trace_id\":\"#{TRACE}\",\"span_id\":\"a000000000000001\"," \
               "\"op\":\"queue.process\",\"data\":{}}},\"spans\":[]}",
               SpinelTelemetry::Envelope.transaction_json(bare_transaction, EVENT)
end

test "a transaction's envelope: the trace header, one transaction item" do
  tx = request_transaction
  body = SpinelTelemetry::Envelope.transaction_envelope(tx, "https://pub@h.example/42", "pub", EVENT, TWO)
  lines = body.split("\n")
  assert_equal 3, lines.size
  assert_equal "{\"event_id\":\"#{EVENT}\",\"sent_at\":\"2026-11-11T12:00:02.000Z\",\"dsn\":\"https://pub@h.example/42\"," \
               "\"trace\":{\"trace_id\":\"#{TRACE}\",\"public_key\":\"pub\",\"environment\":\"production\"," \
               "\"release\":\"v1.4.0\",\"transaction\":\"ArticlesController#index\",\"sampled\":\"true\"}}",
               lines[0]
  item = SpinelTelemetry::Envelope.transaction_json(tx, EVENT)
  assert_equal "{\"type\":\"transaction\",\"content_type\":\"application/json\",\"length\":#{item.bytesize}}", lines[1]
  assert_equal item, lines[2]
end

test "a profile keeps each frame and each stack once" do
  profile = small_profile
  assert_equal 3, profile.profile_sample_count
  assert profile.profile_sendable?
  assert_equal 3, profile.profile_frames.size
  assert_equal ["0,1", "2"], profile.profile_stacks
  assert_equal [0, 1, 0], profile.profile_sample_stacks
  assert_equal [0, 10_000_000, 20_000_000], profile.profile_sample_times
  assert_equal 3, profile.add_sample(Array.new(0) { "" }, 30_000_000, "1")
end

test "a profile's frames: a backtrace line in and out of the application, a plain name" do
  assert_equal "{\"abs_path\":\"/srv/app/app/models/article.rb\",\"function\":\"Article#title\",\"module\":\"Blog\"," \
               "\"filename\":\"app/models/article.rb\",\"lineno\":12,\"in_app\":true}",
               SpinelTelemetry::Envelope.profile_frame_json("/srv/app/app/models/article.rb:12:in 'Blog::Article#title'", "/srv/app/")
  assert_equal "{\"abs_path\":\"/gems/web/server.rb\",\"function\":\"serve\",\"filename\":\"/gems/web/server.rb\"," \
               "\"lineno\":40,\"in_app\":false}",
               SpinelTelemetry::Envelope.profile_frame_json("/gems/web/server.rb:40:in `serve'", "/srv/app/")
  assert_equal "{\"abs_path\":\"app/jobs/welcome_job.rb\",\"function\":\"perform\",\"filename\":\"app/jobs/welcome_job.rb\"," \
               "\"lineno\":3,\"in_app\":true}",
               SpinelTelemetry::Envelope.profile_frame_json("app/jobs/welcome_job.rb:3:in 'perform'", "")
  assert_equal "{\"function\":\"ArticlesController#index\",\"in_app\":true}",
               SpinelTelemetry::Envelope.profile_frame_json("ArticlesController#index", "/srv/app/")
end

test "a profile as JSON: sample format 1, tied to its transaction" do
  json = SpinelTelemetry::Envelope.profile_json(small_profile, request_transaction, EVENT, PROFILE)
  assert json.start_with?("{\"event_id\":\"#{PROFILE}\",\"platform\":\"ruby\",\"version\":\"1\"," \
                          "\"timestamp\":\"2026-11-11T12:00:00.000Z\",\"environment\":\"production\",\"release\":\"v1.4.0\"," \
                          "\"device\":{\"architecture\":\"x86_64\"},\"os\":{\"name\":\"Linux\",\"version\":\"6.8.0\"}," \
                          "\"runtime\":{\"name\":\"ruby\",\"version\":\"3.3.6\"}," \
                          "\"transaction\":{\"id\":\"#{EVENT}\",\"name\":\"ArticlesController#index\"," \
                          "\"trace_id\":\"#{TRACE}\",\"active_thread_id\":\"1\"},\"profile\":{\"frames\":["), json
  assert json.end_with?("],\"stacks\":[[0,1],[2]],\"samples\":[" \
                        "{\"stack_id\":0,\"thread_id\":\"1\",\"elapsed_since_start_ns\":\"0\"}," \
                        "{\"stack_id\":1,\"thread_id\":\"1\",\"elapsed_since_start_ns\":\"10000000\"}," \
                        "{\"stack_id\":0,\"thread_id\":\"1\",\"elapsed_since_start_ns\":\"20000000\"}]}}"), json
  assert_includes json, "{\"function\":\"ArticlesController#index\",\"in_app\":true}"
end

test "send_transaction: one POST, a fresh event id, the status answered" do
  rec = TraceRecorder.new
  client = SpinelTelemetry::Client.new("https://pub:secret@h.example/42", rec, "myapp/1.2")
  assert_equal 202, client.send_transaction(request_transaction, TWO)
  lines = rec.bodies[0].to_s.split("\n")
  assert_equal 3, lines.size
  assert_includes lines[0], "\"public_key\":\"pub\""
  refute rec.bodies[0].to_s.include?("secret")
  assert_includes lines[2], "\"type\":\"transaction\""
end

test "send_profiled_transaction: the profile rides in the same envelope, unless it is too small" do
  rec = TraceRecorder.new
  client = SpinelTelemetry::Client.new("https://pub@h.example/42", rec, "myapp/1.2")
  assert_equal 202, client.send_profiled_transaction(request_transaction, small_profile, TWO)
  lines = rec.bodies[0].to_s.split("\n")
  assert_equal 5, lines.size
  assert lines[3].to_s.start_with?("{\"type\":\"profile\",\"content_type\":\"application/json\",\"length\":"), lines[3]
  event_id = lines[0].to_s.byteslice(13, 32).to_s
  assert_includes lines[4], "\"transaction\":{\"id\":\"#{event_id}\""
  refute lines[4].to_s.include?("\"event_id\":\"#{event_id}\"")
  thin = SpinelTelemetry::Profile.new("", "x86_64", "Linux", "6.8.0", "ruby", "3.3.6")
  thin.add_sample(["a"], 0, "1")
  thin.add_sample(["a"], 1, "1")
  refute thin.profile_sendable?
  assert_equal 202, client.send_profiled_transaction(request_transaction, thin, TWO)
  assert_equal 3, rec.bodies[1].to_s.split("\n").size
end

test "ids: a trace id is 32 hex digits, a span id 16, a request's UUID read as a trace id" do
  assert_equal 32, SpinelTelemetry::Client.new_trace_id.bytesize
  assert_equal 16, SpinelTelemetry::Client.new_span_id.bytesize
  refute SpinelTelemetry::Client.new_span_id == SpinelTelemetry::Client.new_span_id
  assert_equal TRACE, SpinelTelemetry::Client.trace_id_for("3F2A9C1E-6C1D-4F0B-9A52-0D1E2F3A4B5C")
  assert_equal TRACE, SpinelTelemetry::Client.trace_id_for(TRACE)
  assert_equal "", SpinelTelemetry::Client.trace_id_for("req-1")
  assert_equal "", SpinelTelemetry::Client.trace_id_for("3f2a9c1e")
end

SpinelTelemetryTest.summary
