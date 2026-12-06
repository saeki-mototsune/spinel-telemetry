# spinel-telemetry

Sends a program's telemetry to a collector, for
[Spinel](https://github.com/matz/spinel), written in Ruby (module
`SpinelTelemetry`): errors, structured logs, traces (a request or a job
as a transaction, its SQL queries and renders as spans) and the profiles
taken while they ran. Each is written as an envelope and POSTed to the
project a DSN names; collectors that take the open envelope protocol (the
self-hosted GlitchTip, for one) accept them. It began as the error sender
of the cybertrain web framework, and writes what the protocol's Ruby SDK
writes for a Rails application, field for field, so a Spinel program's
telemetry lands in the same views ([What a Rails application
sent](#what-a-rails-application-sent)).

- a DSN read and checked by a byte scan, each refusal naming the part at
  fault and never the key
- envelopes written byte for byte deterministically: the ids and the
  times are arguments, so a test compares whole bodies
- a backtrace's frames, oldest first, from either quote style
- no HTTP client of its own: a program subclasses `Transport` and sends
  through the client it already has (its timeouts, its TLS, its rules on
  which addresses may be reached)
- no queue and no thread: when and where to send, and how to batch, is
  the caller's
- requires nothing beyond SecureRandom

## Example

Add the library to your `spin.toml`:

```toml
[dependencies]
spinel-telemetry = { git = "https://github.com/saeki-mototsune/spinel-telemetry", ref = "v0.2.0" }
```

`bin/send.rb` (also built and run in CI, as `examples/send`):

```ruby
require "spinel-telemetry"

# A transport prints what it would POST; a real one calls an HTTP client
# and answers the response's status.
class PrintingTransport < SpinelTelemetry::Transport
  def post_envelope(url, body, content_type, headers)
    puts "POST #{url}"
    puts "Content-Type: #{content_type}"
    headers.each { |name, value| puts "#{name}: #{value}" }
    puts body.split("\n")[1]
    202
  end
end

client = SpinelTelemetry::Client.new("https://public@errors.example.com/42", PrintingTransport.new, "send/0.1.0")
begin
  raise ArgumentError, "quantity must be positive"
rescue ArgumentError => e
  context = { "order_id" => "7" }
  event = SpinelTelemetry::ErrorEvent.new(
    e.class.name, e.message, "orders#create", "req-1", "POST", "/orders",
    "production", "v1.4.0", true, context, Array.new(0) { "" }, Time.utc(2026, 12, 5, 9, 30)
  )
  status = client.send_error(event, Time.utc(2026, 12, 5, 9, 30, 1))
  puts "answered #{status}"
end
```

```
$ spin build && build/bin/send
```

```text
POST https://errors.example.com/api/42/envelope/
Content-Type: application/x-sentry-envelope
X-Sentry-Auth: Sentry sentry_version=7, sentry_key=public, sentry_client=send/0.1.0
{"type":"event","content_type":"application/json","length":427}
answered 202
```

The content type and the auth header are spelled as the wire protocol
requires.

## The DSN

```
http[s]://<public key>[:<secret>]@<host>[:<port>][/<path>]/<project id>
```

The host is a name or a bracketed IPv6 address. The legacy secret is
accepted and never sent: the envelope names the DSN without it.
`SpinelTelemetry::Dsn.problem(text)` answers `""` for a DSN that reads and
otherwise the reason (`"no public key before the @"`, `"the project id must
be digits"`, ...), so a program can check one at boot;
`Dsn.from_text(text)` raises ArgumentError with that reason.

| Reader | |
| --- | --- |
| `dsn_public_key` | the key, sent in the auth header |
| `dsn_project_id` | the project id |
| `dsn_endpoint` | where envelopes go: `<scheme>://<host>[:<port>][/<path>]/api/<project id>/envelope/` |
| `dsn_public_text` | the DSN without its secret |

`require "spinel-telemetry/dsn"` loads the DSN alone.

## The client

`SpinelTelemetry::Client.new(dsn_text, transport, client_name)` parses the
DSN (ArgumentError when it does not read) and keeps the transport and the
`name/version` it sends in the auth header.

| Method | |
| --- | --- |
| `send_error(event, sent_at)` | writes the event as an envelope with a fresh event id and calls the transport's `post_envelope(url, body, content_type, headers)` once; answers the status it answered. What the transport raises is raised. Never retries. |
| `send_logs(records, defaults, sent_at)` | a batch of log records ([Logs](#logs)) |
| `send_transaction(transaction, sent_at)`, `send_profiled_transaction(transaction, profile, sent_at)` | a transaction, with its profile ([Traces](#traces), [Profiles](#profiles)) |
| `Client.sampled?(rate, draw)`, `Client.sample_draw` | sampling: `draw < rate`, a draw in 0.0...1.0 from SecureRandom |
| `Client.new_event_id` | 32 lower-case hex digits |

`SpinelTelemetry::ErrorEvent.new(class_name, message, where, request_id,
request_method, request_path, environment, release, handled, context,
backtrace, occurred_at)` holds one error: Strings, a Boolean for whether the
program rescued it, a Hash of Strings sent as `extra`, the backtrace newest
first as `Exception#backtrace` answers it, and a Time. An empty `where`,
request id, request method or release is left out of the event.
`SpinelTelemetry::Envelope.error_envelope(event, dsn_public_text, event_id,
sent_at)` and `Envelope.event_json(event, event_id)` write it without a
client.

## Logs

`SpinelTelemetry::LogRecord.new(level, body, occurred_at, trace_id,
span_id, attributes)` is one line: a level (`trace`, `debug`, `info`,
`warn`, `error`, `fatal`; `LogRecord.level_for("WARN")` reads a logger's
name), its text, a Time, the 32-digit trace and 16-digit span it belongs
to (`""` for none) and its `Attributes`. `client.send_logs(records,
defaults, sent_at)` sends up to `Client::MAX_LOGS` (100) of them as one
envelope (more, or none, is an ArgumentError) and answers the status.

```ruby
defaults = client.log_defaults("production", "v1.4.0", "web-1")
attrs = SpinelTelemetry::Attributes.new
attrs.set_text("sentry.origin", "auto.log.myapp")
attrs.set_text("request_id", request_id)
record = SpinelTelemetry::LogRecord.new("info", "Completed 200 in 12ms", Time.now,
                                        SpinelTelemetry::Client.trace_id_for(request_id), "", attrs)
client.send_logs([record], defaults, Time.now)
```

`SpinelTelemetry::Attributes` holds named values of four types, in the
order first set: `set_text`, `set_integer`, `set_double` (six decimals at
most), `set_boolean`; `attribute_set?`, `attribute_json`, `attribute_type`,
`attribute_names`. A log record sends them typed
(`{"status":{"value":200,"type":"integer"}}`), a span plain
(`{"status":200}`). `client.log_defaults(environment, release,
server_name)` holds what every record of the program carries
(`sentry.sdk.name` and `sentry.sdk.version` from the client name,
`sentry.environment`, `sentry.release`, `server.address`); a record that
sets one of those names keeps its own.

A record is written `{"timestamp":<seconds>,"trace_id","span_id","level",
"severity_number","body","attributes"}` in an item of type `log` with its
`item_count`.

## Traces

A `SpinelTelemetry::Transaction` is a request or a job's attempt, and the
`SpinelTelemetry::Span`s added to it the work inside it. Times are given,
so both are values recorded as the work ends.

```ruby
trace_id = SpinelTelemetry::Client.trace_id_for(request_id) # a UUID's 32 digits
tx = SpinelTelemetry::Transaction.new(
  "ArticlesController#index", "view", "http.server", "auto.http.myapp",
  trace_id, SpinelTelemetry::Client.new_span_id, "", started, finished,
  "production", "v1.4.0", request_id, "GET", "/articles"
)
tx.transaction_status = SpinelTelemetry::Span.status_for_http(200) # "ok"
tx.transaction_data.set_integer("http.response.status_code", 200)
sql = SpinelTelemetry::Span.new(trace_id, SpinelTelemetry::Client.new_span_id, tx.transaction_span_id,
                                "db.sql.query", "SELECT * FROM articles", "auto.db.myapp", q_started, q_finished)
sql.span_data.set_text("db.system", "sqlite")
tx.add_span(sql)
client.send_transaction(tx, Time.now)
```

| `Transaction.new` argument | |
| --- | --- |
| `name`, `source` | `ArticlesController#index` and `view`; a job's class and `task`; a raw path and `url` |
| `op`, `origin` | `http.server`, `queue.process`; which integration recorded it (`""` for none) |
| `trace_id`, `span_id`, `parent_span_id` | 32, 16 and 16 hex digits (`""`: no parent) |
| `started_at`, `finished_at` | Times |
| `environment`, `release`, `request_id`, `request_method`, `request_path` | as an error event's; an empty one is left out |

`Span.new(trace_id, span_id, parent_id, op, description, origin,
started_at, finished_at)`; `span_status` and `transaction_status` are
writable (`Span.status_for_http(code)`: `ok` for 2xx, the protocol's names
for 400, 401, 403, 404, 409, 429, 499, 500, 501, 503, 504), and
`span_data` / `transaction_data` are `Attributes`. The envelope's header
carries the trace's sampling context (`trace_id`, `public_key`,
`environment`, `release`, `transaction`). `Client.new_trace_id`,
`Client.new_span_id` and `Client.trace_id_for(text)` (a UUID as a trace
id, `""` for other text) make the ids.

## Profiles

A `SpinelTelemetry::Profile` is the stack samples taken while a
transaction ran, in the protocol's sample format (version 1), and rides in
the transaction's envelope:

```ruby
profile = SpinelTelemetry::Profile.new("/srv/app/", "x86_64", "Linux", "6.8.0", "spinel", "2026.12.04")
profile.add_sample(thread.backtrace, elapsed_ns, "1") # innermost first, as a backtrace
profile.profile_active_thread_id = "1"
client.send_profiled_transaction(tx, profile, Time.now)
```

`Profile.new(app_root, architecture, os_name, os_version, runtime_name,
runtime_version)`; `add_sample(stack, elapsed_ns, thread_id)` keeps each
frame and each stack once. A frame is a backtrace line
(`app/models/article.rb:12:in 'Blog::Article#title'`, sent with its file,
line, module and method, in the application when its file starts with
`app_root` or is relative) or any other name (`ArticlesController#index`,
`SQL SELECT articles`), sent as a function of the application's: a Spinel
release build has no backtrace, so a program samples what it is doing.
A profile of fewer than three samples is one the collector drops:
`send_profiled_transaction` then sends the transaction alone
(`profile_sendable?`).

## What a Rails application sent

What the protocol's Ruby SDK and its Rails integration send for a Rails
application, and what to build to send the same:

| Rails | spinel-telemetry |
| --- | --- |
| an exception (`event`, with `transaction`, `tags`, `request`, `extra`, frames) | `ErrorEvent`, `send_error` |
| `Rails.logger` lines with logs enabled (`log`, origin `auto.log.ruby.std_logger`) | a `LogRecord` per line, `sentry.origin` set as the program names it |
| `process_action` as a log (`ArticlesController#index` at info, warn for 4xx, error for 5xx, with `controller`, `action`, `duration_ms`, `method`, `path`, `format`, `status`, `view_runtime_ms`, `db_runtime_ms`) | a `LogRecord` with those attributes |
| `sql.active_record` as a log (`Database query`, with `sql`, `duration_ms`, `cached`, `statement_name`, `db_system`, `db_name`) | a `LogRecord` with those attributes |
| `sentry.environment`, `sentry.release`, `sentry.sdk.*`, `server.address` on every log | `client.log_defaults` |
| the request's transaction (`http.server`, named by the controller action, source `view`, `http.response.status_code`, status from the HTTP status) | `Transaction`, `Span.status_for_http`, `send_transaction` |
| spans: `db.sql.active_record` (the SQL, `db.system`, `db.name`), `template.render_template.action_view`, `view.process_action.action_controller` | `Span`s added to the transaction |
| a profile (sample format 1, frames with `abs_path`, `function`, `module`, `filename`, `lineno`, `in_app`; `device`, `os`, `runtime`) | `Profile`, `send_profiled_transaction` |
| `traces_sample_rate`, `profiles_sample_rate` | `Client.sampled?(rate, Client.sample_draw)` before building one |

What it does not write: breadcrumbs, the user, sessions, check-ins and
metrics; and what the SDK gathers itself (Rack's environment, the
parameters, the process's `os` and `runtime`) is the program's to give.

## Spinel

[NOTES.md](NOTES.md) lists the compiler's rules the code follows. CI builds
and tests the library under the upstream release (matz/spinel 2026.10.25)
and the fork cybertrain pins (saeki-mototsune/spinel 2026.12.04.16712);
`script/check-standalone` checks that no file requires anything outside
the library.

```
spin test
```

## License

MIT, see [LICENSE](LICENSE).
