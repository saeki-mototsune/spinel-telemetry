# SpinelTelemetry::ErrorEvent: one error, as a client sends it. It
# requires nothing.
module SpinelTelemetry
  # One error to send: the exception's class, message and backtrace, where
  # and when it happened, and what the program knew around it. Every field
  # is a plain value (Strings, a Boolean, a Hash of Strings, a Time), so a
  # program builds one from its own error type without this library
  # knowing that type.
  # @example
  #   event = SpinelTelemetry::ErrorEvent.new(
  #     "RuntimeError", "boom", "OrdersController#create", "req-1", "POST", "/orders",
  #     "production", "abc123", false, { "order_id" => "7" }, e.backtrace || [], Time.now
  #   )
  # @api public
  class ErrorEvent
    # The exception's class name, namespaced (`"JSON::ParserError"`).
    # @return [String]
    # @api public
    attr_reader :error_class
    # The exception's message.
    # @return [String]
    # @api public
    attr_reader :error_message
    # Where it happened (a controller action, a job's name), sent as the
    # event's `transaction`; `""` for none.
    # @return [String]
    # @api public
    attr_reader :error_where
    # The request's id, sent as the tag `request_id`; `""` outside a
    # request.
    # @return [String]
    # @api public
    attr_reader :error_request_id
    # The request's method; `""` outside a request.
    # @return [String]
    # @api public
    attr_reader :error_request_method
    # The request's path; `""` outside a request.
    # @return [String]
    # @api public
    attr_reader :error_request_path
    # The deployment's environment (`"production"`).
    # @return [String]
    # @api public
    attr_reader :error_environment
    # The release (a commit, a version); `""` for none.
    # @return [String]
    # @api public
    attr_reader :error_release
    # Whether the program rescued it (true) rather than it ending the work
    # (false).
    # @return [Boolean]
    # @api public
    attr_reader :error_handled
    # What the program knew around it, keys and values as Strings, sent as
    # `extra`.
    # @return [Hash{String => String}]
    # @api public
    attr_reader :error_context
    # The exception's backtrace, newest first as Exception#backtrace
    # answers it; empty when there is none (a release build under Spinel,
    # NOTES.md rule 107).
    # @return [Array<String>]
    # @api public
    attr_reader :error_backtrace
    # When it happened.
    # @return [Time]
    # @api public
    attr_reader :error_occurred_at

    # @param error_class [String]
    # @param error_message [String]
    # @param where [String]
    # @param request_id [String]
    # @param request_method [String]
    # @param request_path [String]
    # @param environment [String]
    # @param release [String]
    # @param handled [Boolean]
    # @param context [Hash{String => String}]
    # @param backtrace [Array<String>]
    # @param occurred_at [Time]
    # @api public
    def initialize(error_class, error_message, where, request_id, request_method, request_path, environment, release,
                   handled, context, backtrace, occurred_at)
      @error_class = error_class
      @error_message = error_message
      @error_where = where
      @error_request_id = request_id
      @error_request_method = request_method
      @error_request_path = request_path
      @error_environment = environment
      @error_release = release
      @error_handled = handled
      @error_context = context
      @error_backtrace = backtrace
      @error_occurred_at = occurred_at
    end
  end
end
