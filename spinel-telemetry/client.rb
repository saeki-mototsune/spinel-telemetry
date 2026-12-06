# SpinelTelemetry::Client: sends errors, log records, transactions and
# profiles to one DSN through a Transport.
require "securerandom"
require "spinel-telemetry/dsn"
require "spinel-telemetry/error_event"
require "spinel-telemetry/attributes"
require "spinel-telemetry/log_record"
require "spinel-telemetry/span"
require "spinel-telemetry/profile"
require "spinel-telemetry/envelope"
require "spinel-telemetry/transport"

module SpinelTelemetry
  # Sends events to the project of one DSN: writes each as an envelope,
  # with a fresh event id and the auth header, and hands it to the
  # Transport. It holds no queue and no thread and never retries: when and
  # on which thread to send, and what to do with an answer, is the
  # caller's.
  # @example
  #   client = SpinelTelemetry::Client.new(ENV["TELEMETRY_DSN"], MyTransport.new, "myapp/1.0")
  #   status = client.send_error(event, Time.now)
  # @api public
  class Client
    # The most log records one envelope may carry.
    MAX_LOGS = 100

    # The envelope's content type. The wire protocol's own name, which
    # collectors require as written.
    CONTENT_TYPE = "application/x-sentry-envelope"

    # The auth header's name, as the wire protocol spells it.
    AUTH_HEADER = "X-Sentry-Auth"

    # The DSN this client sends to.
    # @return [Dsn]
    # @api public
    attr_reader :client_dsn

    # The name and version sent in the auth header (`myapp/1.0`).
    # @return [String]
    # @api public
    attr_reader :client_name

    # @param dsn_text [String] the DSN ({Dsn.from_text})
    # @param transport [Transport]
    # @param client_name [String] `name/version`, sent in the auth header
    # @raise [ArgumentError] when the DSN does not read ({Dsn.problem})
    # @api public
    def initialize(dsn_text, transport, client_name)
      dsn = Dsn.from_text(dsn_text)
      @client_dsn = dsn
      @client_transport = transport
      @client_name = client_name
    end

    # Sends one error event and answers the HTTP status the transport
    # answered (2xx: the collector took it). Whatever the transport raises
    # is raised. Draws nothing for sampling: see {Client.sampled?}.
    # @param event [ErrorEvent]
    # @param sent_at [Time] the envelope's `sent_at`
    # @return [Integer]
    # @api public
    def send_error(event, sent_at)
      dsn = @client_dsn
      event_id = Client.new_event_id
      body = Envelope.error_envelope(event, dsn.dsn_public_text, event_id, sent_at)
      client_post(body)
    end

    # Sends a batch of log records as one envelope and answers the
    # transport's status. Each record gets the names of `defaults` it does
    # not set itself ({#log_defaults}). The collectors take at most
    # {MAX_LOGS} records an envelope: a program sends larger batches in
    # parts.
    # @param records [Array<LogRecord>]
    # @param defaults [Attributes]
    # @param sent_at [Time]
    # @return [Integer]
    # @raise [ArgumentError] when there is no record, or more than
    #   {MAX_LOGS}
    # @api public
    def send_logs(records, defaults, sent_at)
      raise ArgumentError, "no log records to send" if records.empty?
      raise ArgumentError, "at most #{MAX_LOGS} log records an envelope" if records.size > MAX_LOGS

      dsn = @client_dsn
      body = Envelope.log_envelope(records, defaults, dsn.dsn_public_text, sent_at)
      client_post(body)
    end

    # The attributes every log record of this program carries, as the
    # protocol names them: `sentry.sdk.name` and `sentry.sdk.version`
    # (the client name's two halves), `sentry.environment`, and
    # `sentry.release` and `server.address` when not empty.
    # @param environment [String]
    # @param release [String]
    # @param server_name [String] the host's name
    # @return [Attributes]
    # @api public
    def log_defaults(environment, release, server_name)
      name = @client_name.to_s # NOTES.md rule 62
      slash = name.byteindex("/")
      sdk = name
      version = ""
      unless slash.nil?
        sdk = name.byteslice(0, slash).to_s
        version = name.byteslice(slash + 1, name.bytesize - slash - 1).to_s
      end
      out = Attributes.new
      out.set_text("sentry.sdk.name", sdk)
      out.set_text("sentry.sdk.version", version) unless version.empty?
      out.set_text("sentry.environment", environment)
      out.set_text("sentry.release", release) unless release.empty?
      out.set_text("server.address", server_name) unless server_name.empty?
      out
    end

    # Sends one transaction, with a fresh event id, and answers the
    # transport's status.
    # @param transaction [Transaction]
    # @param sent_at [Time]
    # @return [Integer]
    # @api public
    def send_transaction(transaction, sent_at)
      dsn = @client_dsn
      body = Envelope.transaction_envelope(transaction, dsn.dsn_public_text, dsn.dsn_public_key,
                                           Client.new_event_id, sent_at)
      client_post(body)
    end

    # Sends one transaction and the profile taken while it ran in one
    # envelope, and answers the transport's status. A profile with too few
    # samples ({Profile#profile_sendable?}) is left out, as the collector
    # would drop it, and the transaction is sent alone.
    # @param transaction [Transaction]
    # @param profile [Profile]
    # @param sent_at [Time]
    # @return [Integer]
    # @api public
    def send_profiled_transaction(transaction, profile, sent_at)
      return send_transaction(transaction, sent_at) unless profile.profile_sendable?

      dsn = @client_dsn
      body = Envelope.profiled_transaction_envelope(transaction, profile, dsn.dsn_public_text, dsn.dsn_public_key,
                                                    Client.new_event_id, Client.new_event_id, sent_at)
      client_post(body)
    end

    # The auth header's value for this public key and client name. Its
    # words are the wire protocol's (version 7).
    # @param key [String]
    # @param client_name [String]
    # @return [String]
    # @api public
    def self.auth_header(key, client_name)
      "Sentry sentry_version=7, sentry_key=#{key}, sentry_client=#{client_name}"
    end

    # A fresh event id: 32 lower-case hex digits from 16 random bytes.
    # @return [String]
    # @api public
    def self.new_event_id
      Client.random_hex(16)
    end

    # A fresh trace id: 32 lower-case hex digits.
    # @return [String]
    # @api public
    def self.new_trace_id
      Client.random_hex(16)
    end

    # A fresh span id: 16 lower-case hex digits.
    # @return [String]
    # @api public
    def self.new_span_id
      Client.random_hex(8)
    end

    # The trace id a request id names: a UUID (or any text of 32 hex
    # digits and hyphens) as its 32 digits in lower case, so a request's
    # log lines, error and transaction share the id the request already
    # has; `""` for any other text.
    # @example
    #   SpinelTelemetry::Client.trace_id_for("3F2A9C1E-6C1D-4F0B-9A52-0D1E2F3A4B5C")
    #   # => "3f2a9c1e6c1d4f0b9a520d1e2f3a4b5c"
    # @param text [String]
    # @return [String]
    # @api public
    def self.trace_id_for(text)
      s = text.to_s # NOTES.md rule 62
      out = +""
      i = 0
      n = s.bytesize
      while i < n
        b = s.getbyte(i).to_i
        if b >= 48 && b <= 57
          out << s.byteslice(i, 1).to_s
        elsif (b >= 65 && b <= 70) || (b >= 97 && b <= 102)
          out << Json::HEX_DIGITS.byteslice((b & 7) + 9, 1).to_s
        elsif b != 45
          return ""
        end
        i += 1
      end
      return "" unless out.bytesize == 32

      out
    end

    # `n` random bytes as lower-case hex digits.
    # @api private
    def self.random_hex(n)
      raw = SecureRandom.random_bytes(n)
      digits = Json::HEX_DIGITS
      n = raw.bytesize
      out = "0" * (n * 2)
      i = 0
      while i < n
        b = raw.getbyte(i)
        out.setbyte(i * 2, digits.getbyte((b >> 4) & 0xf))
        out.setbyte(i * 2 + 1, digits.getbyte(b & 0xf))
        i += 1
      end
      out
    end

    # Whether an event with this draw is sent at this rate: `draw < rate`,
    # the draw in 0.0...1.0 (so 0.0 sends nothing and 1.0 everything).
    # @example
    #   SpinelTelemetry::Client.sampled?(0.25, SpinelTelemetry::Client.sample_draw)
    # @param rate [Float]
    # @param draw [Float]
    # @return [Boolean]
    # @api public
    def self.sampled?(rate, draw)
      draw < rate
    end

    # A draw in 0.0...1.0 from 4 random bytes.
    # @return [Float]
    # @api public
    def self.sample_draw
      raw = SecureRandom.random_bytes(4)
      n = (raw.getbyte(0).to_i << 24) | (raw.getbyte(1).to_i << 16) | (raw.getbyte(2).to_i << 8) | raw.getbyte(3).to_i
      n / 4_294_967_296.0
    end

    private

    # POSTs one envelope to the DSN's endpoint with the auth header and
    # answers the transport's status.
    def client_post(body)
      dsn = @client_dsn
      headers = { AUTH_HEADER => Client.auth_header(dsn.dsn_public_key, @client_name) }
      @client_transport.post_envelope(dsn.dsn_endpoint, body, CONTENT_TYPE, headers)
    end
  end
end
