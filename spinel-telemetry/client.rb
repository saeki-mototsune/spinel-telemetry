# SpinelTelemetry::Client: sends events to one DSN through a Transport.
require "securerandom"
require "spinel-telemetry/dsn"
require "spinel-telemetry/error_event"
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
      headers = { AUTH_HEADER => Client.auth_header(dsn.dsn_public_key, @client_name) }
      @client_transport.post_envelope(dsn.dsn_endpoint, body, CONTENT_TYPE, headers)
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
      raw = SecureRandom.random_bytes(16)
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
  end
end
