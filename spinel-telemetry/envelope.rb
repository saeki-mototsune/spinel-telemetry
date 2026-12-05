# SpinelTelemetry::Envelope: an event as the bytes a collector takes.
require "spinel-telemetry/json"
require "spinel-telemetry/error_event"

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
      at = s.byteindex(":in ")
      return Envelope.bare_frame(s) if at.nil?

      place = s.byteslice(0, at).to_s
      colon = Envelope.last_colon(place)
      return Envelope.bare_frame(s) if colon <= 0

      file = place.byteslice(0, colon).to_s
      number = place.byteslice(colon + 1, place.bytesize - colon - 1).to_s
      return Envelope.bare_frame(s) unless Envelope.lineno_digits?(number)

      rest = s.byteslice(at + 4, s.bytesize - at - 4).to_s
      n = rest.bytesize
      return Envelope.bare_frame(s) if n < 2

      quote = rest.getbyte(0)
      return Envelope.bare_frame(s) unless (quote == 39 || quote == 96) && rest.getbyte(n - 1) == 39

      function = rest.byteslice(1, n - 2).to_s
      out = +"{\"filename\":"
      out << Json.quote_text(file)
      out << ",\"lineno\":"
      out << number
      out << ",\"function\":"
      out << Json.quote_text(function)
      out << "}"
      out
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
