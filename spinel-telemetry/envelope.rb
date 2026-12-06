# SpinelTelemetry::Envelope: an event as the bytes a collector takes.
require "spinel-telemetry/json"
require "spinel-telemetry/error_event"
require "spinel-telemetry/log_record"
require "spinel-telemetry/span"
require "spinel-telemetry/profile"

module SpinelTelemetry
  # Writes envelopes: the body of one POST to a DSN's endpoint, newline-
  # separated JSON, an envelope header and then one header and one payload
  # per item. Every method is a pure function of its arguments (the event
  # id and the time are given, not drawn), so its output can be compared
  # byte for byte.
  # @api public
  module Envelope
    # The envelope of one error event: three lines, the envelope header
    # (`event_id`, `sent_at`, `dsn`), the item header (`type` event, its
    # `length` in bytes) and the event ({event_json}), each a JSON object.
    # @param event [ErrorEvent]
    # @param dsn_text [String] the DSN without its secret
    #   ({Dsn#dsn_public_text})
    # @param event_id [String] 32 hex digits
    # @param sent_at [Time]
    # @return [String]
    # @api public
    def self.error_envelope(event, dsn_text, event_id, sent_at)
      body = Envelope.event_json(event, event_id)
      sent = Envelope.iso8601(sent_at)
      out = +"{\"event_id\":"
      out << Json.quote_text(event_id)
      out << ",\"sent_at\":"
      out << Json.quote_text(sent)
      out << ",\"dsn\":"
      out << Json.quote_text(dsn_text)
      out << "}\n{\"type\":\"event\",\"content_type\":\"application/json\",\"length\":"
      out << body.bytesize.to_s
      out << "}\n"
      out << body
      out << "\n"
      out
    end

    # The event as JSON: `event_id`, `timestamp`, `platform`, `level`,
    # `environment`, then `release`, `transaction` (the `where`),
    # `tags.request_id` and `request` (`method`, `url`: the path) when not
    # empty, `exception.values[0]` (`type`, `value`, `mechanism`,
    # `stacktrace` when there is a backtrace) and `extra` (the context).
    # @param event [ErrorEvent]
    # @param event_id [String]
    # @return [String]
    # @api public
    def self.event_json(event, event_id)
      out = +"{\"event_id\":"
      out << Json.quote_text(event_id)
      out << ",\"timestamp\":"
      out << Json.quote_text(Envelope.iso8601(event.error_occurred_at))
      out << ",\"platform\":\"ruby\",\"level\":\"error\",\"environment\":"
      out << Json.quote_text(event.error_environment)
      release = event.error_release
      unless release.empty?
        out << ",\"release\":"
        out << Json.quote_text(release)
      end
      where = event.error_where
      unless where.empty?
        out << ",\"transaction\":"
        out << Json.quote_text(where)
      end
      out << ",\"exception\":{\"values\":[{\"type\":"
      out << Json.quote_text(event.error_class)
      out << ",\"value\":"
      out << Json.quote_text(event.error_message)
      out << ",\"mechanism\":{\"type\":\"generic\",\"handled\":"
      out << (event.error_handled ? "true" : "false")
      out << "}"
      trace = event.error_backtrace
      unless trace.empty?
        out << ",\"stacktrace\":{\"frames\":"
        out << Envelope.frames_json(trace)
        out << "}"
      end
      out << "}]}"
      request_id = event.error_request_id
      unless request_id.empty?
        out << ",\"tags\":{\"request_id\":"
        out << Json.quote_text(request_id)
        out << "}"
      end
      verb = event.error_request_method
      unless verb.empty?
        out << ",\"request\":{\"method\":"
        out << Json.quote_text(verb)
        out << ",\"url\":"
        out << Json.quote_text(event.error_request_path)
        out << "}"
      end
      out << ",\"extra\":{"
      first = true
      event.error_context.each do |k, v|
        out << "," unless first
        out << Json.quote_text(k)
        out << ":"
        out << Json.quote_text(v)
        first = false
      end
      out << "}}"
      out
    end

    # The item content type of a batch of log records, as the protocol
    # spells it.
    LOG_CONTENT_TYPE = "application/vnd.sentry.items.log+json"

    # The envelope of a batch of log records: the envelope header
    # (`sent_at`, `dsn`), the item header (`type` log, `item_count`,
    # `content_type`, `length`) and `{"items":[...]}` ({log_json} each).
    # @param records [Array<LogRecord>]
    # @param defaults [Attributes] added to each record that does not set
    #   the name itself ({Client#log_defaults})
    # @param dsn_text [String] the DSN without its secret
    # @param sent_at [Time]
    # @return [String]
    # @api public
    def self.log_envelope(records, defaults, dsn_text, sent_at)
      body = +"{\"items\":["
      i = 0
      while i < records.size
        body << "," if i > 0
        body << Envelope.log_json(records[i], defaults)
        i += 1
      end
      body << "]}"
      out = +"{\"sent_at\":"
      out << Json.quote_text(Envelope.iso8601(sent_at))
      out << ",\"dsn\":"
      out << Json.quote_text(dsn_text)
      out << "}\n{\"type\":\"log\",\"item_count\":"
      out << records.size.to_s
      out << ",\"content_type\":"
      out << Json.quote_text(LOG_CONTENT_TYPE)
      out << ",\"length\":"
      out << body.bytesize.to_s
      out << "}\n"
      out << body
      out << "\n"
      out
    end

    # One log record as JSON: `timestamp` (seconds, a number), `trace_id`
    # and `span_id` when not empty, `level`, `severity_number`, `body` and
    # the typed `attributes`.
    # @param record [LogRecord]
    # @param defaults [Attributes]
    # @return [String]
    # @api public
    def self.log_json(record, defaults)
      out = +"{\"timestamp\":"
      out << Json.seconds_text(record.log_occurred_at)
      trace_id = record.log_trace_id
      unless trace_id.empty?
        out << ",\"trace_id\":"
        out << Json.quote_text(trace_id)
      end
      span_id = record.log_span_id
      unless span_id.empty?
        out << ",\"span_id\":"
        out << Json.quote_text(span_id)
      end
      level = record.log_level
      out << ",\"level\":"
      out << Json.quote_text(level)
      out << ",\"severity_number\":"
      out << LogRecord.severity_number(level).to_s
      out << ",\"body\":"
      out << Json.quote_text(record.log_body)
      out << ",\"attributes\":"
      out << record.log_attributes.typed_json(defaults)
      out << "}"
      out
    end

    # The envelope of a transaction: the envelope header (`event_id`,
    # `sent_at`, `dsn`, `trace`: the trace's sampling context), the item
    # header (`type` transaction) and the transaction ({transaction_json}).
    # @param transaction [Transaction]
    # @param dsn_text [String] the DSN without its secret
    # @param public_key [String] the DSN's public key
    # @param event_id [String] 32 hex digits
    # @param sent_at [Time]
    # @return [String]
    # @api public
    def self.transaction_envelope(transaction, dsn_text, public_key, event_id, sent_at)
      out = Envelope.transaction_head(transaction, dsn_text, public_key, event_id, sent_at)
      Envelope.append_item(out, "transaction", Envelope.transaction_json(transaction, event_id))
      out
    end

    # The envelope of a transaction and the profile taken while it ran:
    # {transaction_envelope}'s two lines and then the profile's item
    # (`type` profile, {profile_json}).
    # @param transaction [Transaction]
    # @param profile [Profile]
    # @param dsn_text [String]
    # @param public_key [String]
    # @param event_id [String] the transaction's event id
    # @param profile_id [String] the profile's own id, 32 hex digits
    # @param sent_at [Time]
    # @return [String]
    # @api public
    def self.profiled_transaction_envelope(transaction, profile, dsn_text, public_key, event_id, profile_id, sent_at)
      out = Envelope.transaction_head(transaction, dsn_text, public_key, event_id, sent_at)
      Envelope.append_item(out, "transaction", Envelope.transaction_json(transaction, event_id))
      Envelope.append_item(out, "profile", Envelope.profile_json(profile, transaction, event_id, profile_id))
      out
    end

    # The transaction as JSON: `event_id`, `type`, `platform`,
    # `timestamp` and `start_timestamp` (seconds), `environment`,
    # `release` when not empty, `transaction` (the name),
    # `transaction_info.source`, `contexts.trace` (`trace_id`, `span_id`,
    # `parent_span_id` when not empty, `op`, `status` when not empty,
    # `origin` when not empty, `data`), `tags.request_id` and `request`
    # when not empty, and `spans` ({span_json}).
    # @param transaction [Transaction]
    # @param event_id [String]
    # @return [String]
    # @api public
    def self.transaction_json(transaction, event_id)
      out = +"{\"event_id\":"
      out << Json.quote_text(event_id)
      out << ",\"type\":\"transaction\",\"platform\":\"ruby\",\"timestamp\":"
      out << Json.seconds_text(transaction.transaction_finished_at)
      out << ",\"start_timestamp\":"
      out << Json.seconds_text(transaction.transaction_started_at)
      out << ",\"environment\":"
      out << Json.quote_text(transaction.transaction_environment)
      release = transaction.transaction_release
      unless release.empty?
        out << ",\"release\":"
        out << Json.quote_text(release)
      end
      out << ",\"transaction\":"
      out << Json.quote_text(transaction.transaction_name)
      out << ",\"transaction_info\":{\"source\":"
      out << Json.quote_text(transaction.transaction_source)
      out << "},\"contexts\":{\"trace\":{\"trace_id\":"
      out << Json.quote_text(transaction.transaction_trace_id)
      out << ",\"span_id\":"
      out << Json.quote_text(transaction.transaction_span_id)
      Envelope.append_unless_empty(out, "parent_span_id", transaction.transaction_parent_span_id)
      out << ",\"op\":"
      out << Json.quote_text(transaction.transaction_op)
      Envelope.append_unless_empty(out, "status", transaction.transaction_status)
      Envelope.append_unless_empty(out, "origin", transaction.transaction_origin)
      out << ",\"data\":"
      out << transaction.transaction_data.plain_json
      out << "}}"
      request_id = transaction.transaction_request_id
      unless request_id.empty?
        out << ",\"tags\":{\"request_id\":"
        out << Json.quote_text(request_id)
        out << "}"
      end
      verb = transaction.transaction_request_method
      unless verb.empty?
        out << ",\"request\":{\"method\":"
        out << Json.quote_text(verb)
        out << ",\"url\":"
        out << Json.quote_text(transaction.transaction_request_path)
        out << "}"
      end
      out << ",\"spans\":["
      spans = transaction.transaction_spans
      i = 0
      while i < spans.size
        out << "," if i > 0
        out << Envelope.span_json(spans[i])
        i += 1
      end
      out << "]}"
      out
    end

    # One span as JSON: `trace_id`, `span_id`, `parent_span_id`,
    # `start_timestamp`, `timestamp`, `description`, `op`, `status` and
    # `origin` when not empty, and `data`.
    # @param span [Span]
    # @return [String]
    # @api public
    def self.span_json(span)
      out = +"{\"trace_id\":"
      out << Json.quote_text(span.span_trace_id)
      out << ",\"span_id\":"
      out << Json.quote_text(span.span_id)
      Envelope.append_unless_empty(out, "parent_span_id", span.span_parent_id)
      out << ",\"start_timestamp\":"
      out << Json.seconds_text(span.span_started_at)
      out << ",\"timestamp\":"
      out << Json.seconds_text(span.span_finished_at)
      out << ",\"description\":"
      out << Json.quote_text(span.span_description)
      out << ",\"op\":"
      out << Json.quote_text(span.span_op)
      Envelope.append_unless_empty(out, "status", span.span_status)
      Envelope.append_unless_empty(out, "origin", span.span_origin)
      out << ",\"data\":"
      out << span.span_data.plain_json
      out << "}"
      out
    end

    # The profile as JSON, sample format version 1: `event_id` (the
    # profile's id), `platform`, `version`, `timestamp` (the
    # transaction's start), `environment`, `release` when not empty,
    # `device.architecture`, `os`, `runtime`, `transaction` (`id`: the
    # transaction's event id, `name`, `trace_id`, `active_thread_id`) and
    # `profile` (`frames`, `stacks`, `samples`).
    # @param profile [Profile]
    # @param transaction [Transaction]
    # @param event_id [String] the transaction's event id
    # @param profile_id [String]
    # @return [String]
    # @api public
    def self.profile_json(profile, transaction, event_id, profile_id)
      out = +"{\"event_id\":"
      out << Json.quote_text(profile_id)
      out << ",\"platform\":\"ruby\",\"version\":\"1\",\"timestamp\":"
      out << Json.quote_text(Envelope.iso8601(transaction.transaction_started_at))
      out << ",\"environment\":"
      out << Json.quote_text(transaction.transaction_environment)
      Envelope.append_unless_empty(out, "release", transaction.transaction_release)
      out << ",\"device\":{\"architecture\":"
      out << Json.quote_text(profile.profile_architecture)
      out << "},\"os\":{\"name\":"
      out << Json.quote_text(profile.profile_os_name)
      out << ",\"version\":"
      out << Json.quote_text(profile.profile_os_version)
      out << "},\"runtime\":{\"name\":"
      out << Json.quote_text(profile.profile_runtime_name)
      out << ",\"version\":"
      out << Json.quote_text(profile.profile_runtime_version)
      out << "},\"transaction\":{\"id\":"
      out << Json.quote_text(event_id)
      out << ",\"name\":"
      out << Json.quote_text(transaction.transaction_name)
      out << ",\"trace_id\":"
      out << Json.quote_text(transaction.transaction_trace_id)
      out << ",\"active_thread_id\":"
      out << Json.quote_text(profile.profile_active_thread_id)
      out << "},\"profile\":{\"frames\":["
      frames = profile.profile_frames
      root = profile.profile_app_root
      i = 0
      while i < frames.size
        out << "," if i > 0
        out << Envelope.profile_frame_json(frames[i].to_s, root)
        i += 1
      end
      out << "],\"stacks\":["
      stacks = profile.profile_stacks
      i = 0
      while i < stacks.size
        out << "," if i > 0
        out << "["
        out << stacks[i].to_s
        out << "]"
        i += 1
      end
      out << "],\"samples\":["
      sample_stacks = profile.profile_sample_stacks
      threads = profile.profile_sample_threads
      times = profile.profile_sample_times
      i = 0
      while i < sample_stacks.size
        out << "," if i > 0
        out << "{\"stack_id\":"
        out << sample_stacks[i].to_s
        out << ",\"thread_id\":"
        out << Json.quote_text(threads[i].to_s)
        out << ",\"elapsed_since_start_ns\":"
        out << Json.quote_text(times[i].to_s)
        out << "}"
        i += 1
      end
      out << "]}}"
      out
    end

    # One profile frame. A backtrace line is
    # `{"abs_path","function","module","filename","lineno","in_app"}`: the
    # module is what comes before the method's last `::` (left out when
    # there is none); the file is in the application when it starts with
    # `app_root` (its filename then without that root) or is relative.
    # Any other name is `{"function":<name>,"in_app":true}`.
    # @param line [String]
    # @param app_root [String]
    # @return [String]
    # @api public
    def self.profile_frame_json(line, app_root)
      s = line.to_s # NOTES.md rule 62
      parts = Envelope.frame_parts(s)
      if parts.empty?
        out = +"{\"function\":"
        out << Json.quote_text(s)
        out << ",\"in_app\":true}"
        return out
      end

      file = parts[0].to_s
      name = parts[2].to_s
      root = app_root.to_s
      in_app = false
      filename = file
      if !root.empty? && file.start_with?(root)
        in_app = true
        filename = file.byteslice(root.bytesize, file.bytesize - root.bytesize).to_s
      elsif !file.start_with?("/")
        in_app = true
      end
      split = Envelope.last_scope(name)
      function = name
      mod = ""
      if split > 0
        function = name.byteslice(split + 2, name.bytesize - split - 2).to_s
        mod = name.byteslice(0, split).to_s
      end
      out = +"{\"abs_path\":"
      out << Json.quote_text(file)
      out << ",\"function\":"
      out << Json.quote_text(function)
      Envelope.append_unless_empty(out, "module", mod)
      out << ",\"filename\":"
      out << Json.quote_text(filename)
      out << ",\"lineno\":"
      out << parts[1].to_s
      out << ",\"in_app\":"
      out << (in_app ? "true" : "false")
      out << "}"
      out
    end

    # The envelope header of a transaction, its newline included.
    # @api private
    def self.transaction_head(transaction, dsn_text, public_key, event_id, sent_at)
      out = +"{\"event_id\":"
      out << Json.quote_text(event_id)
      out << ",\"sent_at\":"
      out << Json.quote_text(Envelope.iso8601(sent_at))
      out << ",\"dsn\":"
      out << Json.quote_text(dsn_text)
      out << ",\"trace\":{\"trace_id\":"
      out << Json.quote_text(transaction.transaction_trace_id)
      out << ",\"public_key\":"
      out << Json.quote_text(public_key)
      out << ",\"environment\":"
      out << Json.quote_text(transaction.transaction_environment)
      Envelope.append_unless_empty(out, "release", transaction.transaction_release)
      out << ",\"transaction\":"
      out << Json.quote_text(transaction.transaction_name)
      out << ",\"sampled\":\"true\"}}\n"
      out
    end

    # Appends one JSON item (its header and its payload) to `out`.
    # @api private
    def self.append_item(out, type, body)
      out << "{\"type\":"
      out << Json.quote_text(type)
      out << ",\"content_type\":\"application/json\",\"length\":"
      out << body.bytesize.to_s
      out << "}\n"
      out << body
      out << "\n"
      out
    end

    # Appends `,"name":"value"` to `out` unless the value is empty.
    # @api private
    def self.append_unless_empty(out, name, value)
      text = value.to_s
      return out if text.empty?

      out << ",\""
      out << name
      out << "\":"
      out << Json.quote_text(text)
      out
    end

    # A time as the protocol writes it: UTC, milliseconds,
    # `2026-11-11T12:00:00.000Z`.
    # @param time [Time]
    # @return [String]
    # @api public
    def self.iso8601(time)
      time.getutc.strftime("%Y-%m-%dT%H:%M:%S.%LZ")
    end

    # A backtrace as the event's `stacktrace.frames`, oldest first: each
    # `file:line:in 'method'` (or `` file:line:in `method' ``) as
    # `{"filename":...,"lineno":...,"function":...}`, a line that does not
    # read so as `{"filename":"<the line>"}`.
    # @param backtrace [Array<String>] newest first, as Exception#backtrace
    # @return [String]
    # @api public
    def self.frames_json(backtrace)
      out = +"["
      i = backtrace.size - 1
      while i >= 0
        out << "," if i < backtrace.size - 1
        out << Envelope.frame_json(backtrace[i].to_s)
        i -= 1
      end
      out << "]"
      out
    end

    # One frame (see {frames_json}).
    # @api private
    def self.frame_json(line)
      s = line.to_s # NOTES.md rule 62
      parts = Envelope.frame_parts(s)
      return Envelope.bare_frame(s) if parts.empty?

      out = +"{\"filename\":"
      out << Json.quote_text(parts[0].to_s)
      out << ",\"lineno\":"
      out << parts[1].to_s
      out << ",\"function\":"
      out << Json.quote_text(parts[2].to_s)
      out << "}"
      out
    end

    # A backtrace line's file, line number and method, or an empty Array
    # when it does not read as `file:line:in 'method'` (either quote).
    # @param line [String]
    # @return [Array<String>]
    # @api private
    def self.frame_parts(line)
      s = line.to_s # NOTES.md rule 62
      none = Array.new(0) { "" }
      at = s.byteindex(":in ")
      return none if at.nil?

      place = s.byteslice(0, at).to_s
      colon = Envelope.last_colon(place)
      return none if colon <= 0

      file = place.byteslice(0, colon).to_s
      number = place.byteslice(colon + 1, place.bytesize - colon - 1).to_s
      return none unless Envelope.lineno_digits?(number)

      rest = s.byteslice(at + 4, s.bytesize - at - 4).to_s
      n = rest.bytesize
      return none if n < 2

      quote = rest.getbyte(0)
      return none unless (quote == 39 || quote == 96) && rest.getbyte(n - 1) == 39

      function = rest.byteslice(1, n - 2).to_s
      [file, number, function]
    end

    # A frame that did not read: the whole line as its filename.
    # @api private
    def self.bare_frame(line)
      out = +"{\"filename\":"
      out << Json.quote_text(line)
      out << "}"
      out
    end

    # The byte index of the last ":" in `text`, -1 when there is none.
    # @api private
    def self.last_colon(text)
      s = text.to_s # NOTES.md rule 62
      i = s.bytesize - 1
      while i >= 0
        return i if s.getbyte(i) == 58

        i -= 1
      end
      -1
    end

    # The byte index of the last "::" in `text`, -1 when there is none.
    # @api private
    def self.last_scope(text)
      s = text.to_s # NOTES.md rule 62
      i = s.bytesize - 2
      while i >= 0
        return i if s.getbyte(i) == 58 && s.getbyte(i + 1) == 58

        i -= 1
      end
      -1
    end

    # Whether `text` is 1 to 9 decimal digits (a frame's line number).
    # @api private
    def self.lineno_digits?(text)
      s = text.to_s
      n = s.bytesize
      return false if n == 0 || n > 9

      i = 0
      while i < n
        b = s.getbyte(i)
        return false if b < 48 || b > 57

        i += 1
      end
      true
    end
  end
end
