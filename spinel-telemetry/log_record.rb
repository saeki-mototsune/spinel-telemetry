# SpinelTelemetry::LogRecord: one log line, as a client sends it. It
# requires only Attributes.
require "spinel-telemetry/attributes"

module SpinelTelemetry
  # One structured log record: its level, its text, when it was written,
  # the trace and span it belongs to and its attributes. A program makes
  # one per line it forwards (its logger's lines, a request's summary, a
  # SQL query) and sends them in batches ({Client#send_logs}).
  # @example
  #   attrs = SpinelTelemetry::Attributes.new
  #   attrs.set_text("sentry.origin", "auto.log.cybertrain.logger")
  #   record = SpinelTelemetry::LogRecord.new(
  #     "info", "Completed 200 in 12ms", Time.now, trace_id, "", attrs
  #   )
  # @api public
  class LogRecord
    # The levels the protocol knows, least important first.
    LEVELS = %w[trace debug info warn error fatal].freeze

    # The attribute naming where a record comes from (an integration),
    # spelled as the protocol requires.
    ORIGIN_ATTRIBUTE = "sentry.origin"

    # The level: `trace`, `debug`, `info`, `warn`, `error` or `fatal`.
    # @return [String]
    # @api public
    attr_reader :log_level
    # The text, sent as `body`.
    # @return [String]
    # @api public
    attr_reader :log_body
    # When it was written.
    # @return [Time]
    # @api public
    attr_reader :log_occurred_at
    # The trace it belongs to, 32 hex digits; `""` for none.
    # @return [String]
    # @api public
    attr_reader :log_trace_id
    # The span that was active, 16 hex digits; `""` for none.
    # @return [String]
    # @api public
    attr_reader :log_span_id
    # Its attributes.
    # @return [Attributes]
    # @api public
    attr_reader :log_attributes

    # @param level [String] one of {LEVELS} ({LogRecord.level_for} reads
    #   a logger's level name)
    # @param body [String]
    # @param occurred_at [Time]
    # @param trace_id [String] 32 hex digits, or `""`
    # @param span_id [String] 16 hex digits, or `""`
    # @param attributes [Attributes]
    # @raise [ArgumentError] for a level not in {LEVELS}
    # @api public
    def initialize(level, body, occurred_at, trace_id, span_id, attributes)
      raise ArgumentError, "the level must be trace, debug, info, warn, error or fatal" unless LEVELS.include?(level)

      @log_level = level
      @log_body = body
      @log_occurred_at = occurred_at
      @log_trace_id = trace_id
      @log_span_id = span_id
      @log_attributes = attributes
    end

    # The protocol's severity number of a level: trace 1, debug 5, info 9,
    # warn 13, error 17, fatal 21; 0 for anything else.
    # @param level [String]
    # @return [Integer]
    # @api public
    def self.severity_number(level)
      if level == "trace"
        1
      elsif level == "debug"
        5
      elsif level == "info"
        9
      elsif level == "warn"
        13
      elsif level == "error"
        17
      elsif level == "fatal"
        21
      else
        0
      end
    end

    # A logger's level name as a record's level, in any case: `DEBUG`,
    # `INFO`, `WARN` (or `WARNING`), `ERROR`, `FATAL`, `TRACE`; anything
    # else (`UNKNOWN`, `ANY`) is `error`, as an unknown severity is one a
    # program meant to be seen.
    # @param name [String]
    # @return [String]
    # @api public
    def self.level_for(name)
      word = name.to_s.downcase
      return "warn" if word == "warning"
      return word if LEVELS.include?(word)

      "error"
    end
  end
end
