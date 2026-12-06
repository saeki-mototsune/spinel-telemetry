# SpinelTelemetry::Json: the one JSON writer the library needs, a String
# as a JSON string. It requires nothing.
module SpinelTelemetry
  # Writes JSON strings byte by byte, so text that is not valid UTF-8 (an
  # exception message read off a socket) still makes a document a
  # collector accepts.
  # @api public
  module Json
    # The hex digits of a `\u00XX` escape.
    HEX_DIGITS = "0123456789abcdef"

    # `text` as a JSON string, its quotes included: `"` and `\` as `\"` and
    # `\\`, newline, carriage return and tab as `\n`, `\r` and `\t`, other
    # bytes below 0x20 and 0x7F as `\u00XX`; and, when the bytes are not
    # valid UTF-8, every byte from 0x80 up as `\ufffd` (U+FFFD, the
    # replacement character). Validity is read from the bytes, whatever
    # the String's encoding.
    # @example
    #   SpinelTelemetry::Json.quote_text("a \"b\"\n") # => "\"a \\\"b\\\"\\n\""
    # @param text [String]
    # @return [String]
    # @api public
    def self.quote_text(text)
      s = text.to_s # NOTES.md rule 62
      n = s.bytesize
      valid = Json.utf8_bytes?(s, n)
      out = +"\""
      run = 0
      i = 0
      while i < n
        b = s.getbyte(i).to_i
        escape = Json.escape_byte(b, valid)
        unless escape.empty?
          out << s.byteslice(run, i - run).to_s if i > run
          out << escape
          run = i + 1
        end
        i += 1
      end
      out << s.byteslice(run, n - run).to_s if n > run
      out << "\""
      out.force_encoding("UTF-8")
      out
    end

    # A Float as a JSON number, rounded to six decimals, its trailing zeros
    # dropped (`12.25`, `3`, `-0.5`), written by hand so every build
    # writes the same digits. A value that is not finite is written `0`.
    # @example
    #   SpinelTelemetry::Json.decimal_text(12.2500004) # => "12.25"
    # @param value [Float]
    # @return [String]
    # @api public
    def self.decimal_text(value)
      f = value.to_f
      return "0" if f != f || f > 1.0e300 || f < -1.0e300

      negative = f < 0.0
      f = -f if negative
      whole = 0
      frac = 0
      if f >= 1.0e12
        whole = (f + 0.5).to_i
      else
        scaled = (f * 1_000_000.0 + 0.5).to_i
        whole = scaled / 1_000_000
        frac = scaled % 1_000_000
      end
      out = +""
      out << "-" if negative && (whole > 0 || frac > 0)
      out << whole.to_s
      if frac > 0
        digits = Json.six_digits(frac)
        last = 6
        last -= 1 while last > 0 && digits.getbyte(last - 1) == 48
        out << "."
        out << digits.byteslice(0, last).to_s
      end
      out
    end

    # A time as seconds since the epoch with microseconds, a JSON number
    # (`1796521800.012000`), as log records, transactions and spans carry
    # their times.
    # @param time [Time]
    # @return [String]
    # @api public
    def self.seconds_text(time)
      out = +""
      out << time.to_i.to_s
      out << "."
      out << Json.six_digits(time.usec.to_i)
      out
    end

    # `n` (0 to 999999) as six digits, zeros in front.
    # @api private
    def self.six_digits(n)
      text = n.to_s
      out = +""
      pad = 6 - text.bytesize
      while pad > 0
        out << "0"
        pad -= 1
      end
      out << text
      out
    end

    # What {quote_text} writes for byte `b`, "" for the byte itself. An if
    # chain (NOTES.md rule 110).
    # @api private
    def self.escape_byte(b, valid)
      if b == 34
        "\\\""
      elsif b == 92
        "\\\\"
      elsif b == 10
        "\\n"
      elsif b == 13
        "\\r"
      elsif b == 9
        "\\t"
      elsif b < 32 || b == 127
        "\\u00#{HEX_DIGITS.byteslice(b >> 4, 1)}#{HEX_DIGITS.byteslice(b & 15, 1)}"
      elsif b >= 128 && !valid
        "\\ufffd"
      else
        ""
      end
    end

    # Whether the first `n` bytes of `s` are valid UTF-8 (no overlong form,
    # no surrogate, nothing above U+10FFFF), read byte by byte.
    # @api private
    def self.utf8_bytes?(s, n)
      i = 0
      while i < n
        b = s.getbyte(i).to_i
        if b < 128
          i += 1
        else
          need = Json.utf8_tail(b)
          return false if need == 0 || i + need >= n

          low = 128
          high = 191
          low = 160 if b == 224
          high = 159 if b == 237
          low = 144 if b == 240
          high = 143 if b == 244
          c = s.getbyte(i + 1).to_i
          return false if c < low || c > high

          k = 2
          while k <= need
            c = s.getbyte(i + k).to_i
            return false if c < 128 || c > 191

            k += 1
          end
          i += need + 1
        end
      end
      true
    end

    # How many continuation bytes the lead byte `b` takes; 0 for a byte that
    # cannot lead.
    # @api private
    def self.utf8_tail(b)
      if b >= 194 && b <= 223
        1
      elsif b >= 224 && b <= 239
        2
      elsif b >= 240 && b <= 244
        3
      else
        0
      end
    end
  end
end
