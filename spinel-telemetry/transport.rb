# SpinelTelemetry::Transport: what carries an envelope to its endpoint.
# It requires nothing.
module SpinelTelemetry
  # The base of a transport: override {#post_envelope}. The library writes
  # the envelope and its headers and never opens a connection itself, so a
  # program sends through the HTTP client it already has (its timeouts, its
  # TLS, its rules on which addresses may be reached), and a test through a
  # recorder.
  # @example
  #   class MyTransport < SpinelTelemetry::Transport
  #     def post_envelope(url, body, content_type, headers)
  #       MyHttp.post(url, body, content_type, headers).status
  #     end
  #   end
  # @api public
  class Transport
    # POSTs `body` to `url` and answers the HTTP status. May raise: the
    # caller of {Client#send_error} sees what it raises. The base sends
    # nothing and answers 0.
    # @param url [String] the DSN's endpoint ({Dsn#dsn_endpoint})
    # @param body [String] the envelope
    # @param content_type [String] {Client::CONTENT_TYPE}
    # @param headers [Hash{String => String}] the auth header
    # @return [Integer]
    # @api public
    def post_envelope(url, body, content_type, headers)
      0
    end
  end
end
