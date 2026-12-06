# SpinelTelemetry::Span and SpinelTelemetry::Transaction: a timed piece
# of work and the request (or job) it belongs to. They require only
# Attributes.
require "spinel-telemetry/attributes"

module SpinelTelemetry
  # One timed operation inside a transaction: a SQL query, a template's
  # render, an outbound call. Its times are given, so a span is a value a
  # program records as the work ends.
  # @example
  #   span = SpinelTelemetry::Span.new(trace_id, Client.new_span_id, tx.transaction_span_id,
  #                                    "db.sql.query", "SELECT * FROM articles", "auto.db.cybertrain",
  #                                    started, finished)
  #   span.span_data.set_text("db.system", "sqlite")
  # @api public
  class Span
    # The trace, 32 hex digits.
    # @return [String]
    # @api public
    attr_reader :span_trace_id
    # This span, 16 hex digits.
    # @return [String]
    # @api public
    attr_reader :span_id
    # The span it runs inside (the transaction's or another span's).
    # @return [String]
    # @api public
    attr_reader :span_parent_id
    # What kind of work (`db.sql.query`, `template.render`).
    # @return [String]
    # @api public
    attr_reader :span_op
    # What exactly (the SQL, the template's name).
    # @return [String]
    # @api public
    attr_reader :span_description
    # Which integration recorded it (`auto.db.cybertrain`); `""` for none.
    # @return [String]
    # @api public
    attr_reader :span_origin
    # When it started.
    # @return [Time]
    # @api public
    attr_reader :span_started_at
    # When it ended.
    # @return [Time]
    # @api public
    attr_reader :span_finished_at
    # Its status (`ok`, `internal_error`, {Span.status_for_http}); `""`
    # for none.
    # @return [String]
    # @api public
    attr_accessor :span_status
    # Its data, sent plain (`{"db.system":"sqlite"}`).
    # @return [Attributes]
    # @api public
    attr_reader :span_data

    # @param trace_id [String]
    # @param span_id [String]
    # @param parent_id [String]
    # @param op [String]
    # @param description [String]
    # @param origin [String]
    # @param started_at [Time]
    # @param finished_at [Time]
    # @api public
    def initialize(trace_id, span_id, parent_id, op, description, origin, started_at, finished_at)
      @span_trace_id = trace_id
      @span_id = span_id
      @span_parent_id = parent_id
      @span_op = op
      @span_description = description
      @span_origin = origin
      @span_started_at = started_at
      @span_finished_at = finished_at
      @span_status = ""
      @span_data = Attributes.new
    end

    # The span status of an HTTP status: `ok` for 2xx, the protocol's
    # name for 400, 401, 403, 404, 409, 429, 499, 500, 501, 503 and 504,
    # else `""` (none). An if chain (NOTES.md rule 110).
    # @param code [Integer]
    # @return [String]
    # @api public
    def self.status_for_http(code)
      c = code.to_i
      if c >= 200 && c <= 299
        "ok"
      elsif c == 400
        "invalid_argument"
      elsif c == 401
        "unauthenticated"
      elsif c == 403
        "permission_denied"
      elsif c == 404
        "not_found"
      elsif c == 409
        "already_exists"
      elsif c == 429
        "resource_exhausted"
      elsif c == 499
        "cancelled"
      elsif c == 500
        "internal_error"
      elsif c == 501
        "unimplemented"
      elsif c == 503
        "unavailable"
      elsif c == 504
        "deadline_exceeded"
      else
        ""
      end
    end
  end

  # The root of a trace in one process: a request, a job's attempt. It
  # carries the spans recorded inside it and is sent as one event
  # ({Client#send_transaction}); a profile taken while it ran rides with
  # it ({Client#send_profiled_transaction}).
  # @example
  #   tx = SpinelTelemetry::Transaction.new(
  #     "ArticlesController#index", "view", "http.server", "auto.http.cybertrain",
  #     trace_id, SpinelTelemetry::Client.new_span_id, "", started, finished,
  #     "production", "v1.4.0", "req-1", "GET", "/articles"
  #   )
  #   tx.transaction_status = SpinelTelemetry::Span.status_for_http(200)
  #   tx.transaction_data.set_integer("http.response.status_code", 200)
  # @api public
  class Transaction
    # The name (`ArticlesController#index`, a job's class).
    # @return [String]
    # @api public
    attr_reader :transaction_name
    # Where the name comes from: `view` (a controller action), `route`,
    # `url` (the raw path), `task` (a job), `component` or `custom`.
    # @return [String]
    # @api public
    attr_reader :transaction_source
    # What kind of work (`http.server`, `queue.process`).
    # @return [String]
    # @api public
    attr_reader :transaction_op
    # Which integration recorded it; `""` for none.
    # @return [String]
    # @api public
    attr_reader :transaction_origin
    # The trace, 32 hex digits.
    # @return [String]
    # @api public
    attr_reader :transaction_trace_id
    # The transaction's own span, 16 hex digits: its spans' parent.
    # @return [String]
    # @api public
    attr_reader :transaction_span_id
    # The span of another process it continues; `""` for none.
    # @return [String]
    # @api public
    attr_reader :transaction_parent_span_id
    # When it started.
    # @return [Time]
    # @api public
    attr_reader :transaction_started_at
    # When it ended.
    # @return [Time]
    # @api public
    attr_reader :transaction_finished_at
    # The deployment's environment.
    # @return [String]
    # @api public
    attr_reader :transaction_environment
    # The release; `""` for none.
    # @return [String]
    # @api public
    attr_reader :transaction_release
    # The request's id, sent as the tag `request_id`; `""` for none.
    # @return [String]
    # @api public
    attr_reader :transaction_request_id
    # The request's method; `""` outside a request.
    # @return [String]
    # @api public
    attr_reader :transaction_request_method
    # The request's path; `""` outside a request.
    # @return [String]
    # @api public
    attr_reader :transaction_request_path
    # Its status ({Span.status_for_http}); `""` for none.
    # @return [String]
    # @api public
    attr_accessor :transaction_status
    # Its data, sent plain in the trace context.
    # @return [Attributes]
    # @api public
    attr_reader :transaction_data
    # The spans recorded inside it, in the order added.
    # @return [Array<Span>]
    # @api public
    attr_reader :transaction_spans

    # @api public
    def initialize(name, source, op, origin, trace_id, span_id, parent_span_id, started_at, finished_at,
                   environment, release, request_id, request_method, request_path)
      @transaction_name = name
      @transaction_source = source
      @transaction_op = op
      @transaction_origin = origin
      @transaction_trace_id = trace_id
      @transaction_span_id = span_id
      @transaction_parent_span_id = parent_span_id
      @transaction_started_at = started_at
      @transaction_finished_at = finished_at
      @transaction_environment = environment
      @transaction_release = release
      @transaction_request_id = request_id
      @transaction_request_method = request_method
      @transaction_request_path = request_path
      @transaction_status = ""
      @transaction_data = Attributes.new
      # Seeded with the element type (NOTES.md rule 9); the block never runs.
      @transaction_spans = Array.new(0) { Span.new("", "", "", "", "", "", started_at, finished_at) }
    end

    # Adds a span recorded inside it.
    # @param span [Span]
    # @return [Integer] how many spans it holds
    # @api public
    def add_span(span)
      @transaction_spans << span
      @transaction_spans.size
    end
  end
end
