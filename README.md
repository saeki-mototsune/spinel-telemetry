# spinel-telemetry

Sends a program's telemetry to a collector, for
[Spinel](https://github.com/matz/spinel), written in Ruby (module
`SpinelTelemetry`). Today that is errors: an exception, where it happened
and what the program knew around it, written as an envelope and POSTed to
the project a DSN names. Collectors that take the open envelope protocol
(the self-hosted GlitchTip, for one) accept it. It began as the error
sender of the cybertrain web framework; traces (a request's SQL queries as
spans) and profiles are planned on the same client.

- a DSN read and checked by a byte scan, each refusal naming the part at
  fault and never the key
- envelopes written byte for byte deterministically: the event id and the
  times are arguments, so a test compares whole bodies
- a backtrace's frames, oldest first, from either quote style
- no HTTP client of its own: a program subclasses `Transport` and sends
  through the client it already has (its timeouts, its TLS, its rules on
  which addresses may be reached)
- no queue and no thread: when and where to send is the caller's
- requires nothing beyond SecureRandom

## Example

Add the library to your `spin.toml`:

```toml
[dependencies]
spinel-telemetry = { git = "https://github.com/saeki-mototsune/spinel-telemetry", ref = "v0.1.0" }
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
