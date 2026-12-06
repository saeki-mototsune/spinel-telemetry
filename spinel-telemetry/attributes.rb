# SpinelTelemetry::Attributes: named values of four types, for a log
# record's attributes and a span's data. It requires only the JSON writer.
require "spinel-telemetry/json"

module SpinelTelemetry
  # Named values, each a String, an Integer, a Float or a Boolean, kept in
  # the order first set. A log record sends them typed
  # (`{"name":{"value":...,"type":"string"}}`, {#typed_json}), a span or a
  # transaction plain (`{"name":...}`, {#plain_json}). Each value is
  # written to JSON when it is set, so the object holds Strings only
  # (NOTES.md rule 9) and a program builds one without a Hash of mixed
  # values.
  # @example
  #   data = SpinelTelemetry::Attributes.new
  #   data.set_text("controller", "ArticlesController")
  #   data.set_integer("status", 200)
  #   data.set_double("duration_ms", 12.25)
  #   data.set_boolean("cached", false)
  # @api public
  class Attributes
    # The names, in the order first set.
    # @return [Array<String>]
    # @api public
    attr_reader :attribute_names

    # @api public
    def initialize
      @attribute_names = Array.new(0) { "" }
      @attribute_types = Array.new(0) { "" }
      @attribute_values = Array.new(0) { "" }
    end

    # Sets `name` to a String (type `string`).
    # @param name [String]
    # @param value [String]
    # @return [Attributes] self
    # @api public
    def set_text(name, value)
      put_attribute(name, "string", Json.quote_text(value))
    end

    # Sets `name` to an Integer (type `integer`).
    # @param name [String]
    # @param value [Integer]
    # @return [Attributes] self
    # @api public
    def set_integer(name, value)
      put_attribute(name, "integer", value.to_i.to_s)
    end

    # Sets `name` to a Float (type `double`), written with at most six
    # decimals ({Json.decimal_text}).
    # @param name [String]
    # @param value [Float]
    # @return [Attributes] self
    # @api public
    def set_double(name, value)
      put_attribute(name, "double", Json.decimal_text(value))
    end

    # Sets `name` to true or false (type `boolean`).
    # @param name [String]
    # @param value [Boolean]
    # @return [Attributes] self
    # @api public
    def set_boolean(name, value)
      put_attribute(name, "boolean", value ? "true" : "false")
    end

    # Whether `name` is set.
    # @param name [String]
    # @return [Boolean]
    # @api public
    def attribute_set?(name)
      attribute_position(name) >= 0
    end

    # How many names are set.
    # @return [Integer]
    # @api public
    def attribute_count
      @attribute_names.size
    end

    # The value of `name` as its JSON text (`"\"GET\""`, `200`, `true`),
    # `""` when it is not set.
    # @param name [String]
    # @return [String]
    # @api public
    def attribute_json(name)
      at = attribute_position(name)
      return "" if at < 0

      @attribute_values[at].to_s
    end

    # The attributes as a log record sends them:
    # `{"name":{"value":<value>,"type":"string"},...}`; the names of
    # `defaults` this one does not set follow its own.
    # @param defaults [Attributes]
    # @return [String]
    # @api public
    def typed_json(defaults)
      out = +"{"
      first = true
      i = 0
      while i < @attribute_names.size
        out << "," unless first
        out << Attributes.typed_entry(@attribute_names[i].to_s, @attribute_types[i].to_s, @attribute_values[i].to_s)
        first = false
        i += 1
      end
      names = defaults.attribute_names
      i = 0
      while i < names.size
        name = names[i].to_s
        unless attribute_set?(name)
          out << "," unless first
          out << Attributes.typed_entry(name, defaults.attribute_type(name), defaults.attribute_json(name))
          first = false
        end
        i += 1
      end
      out << "}"
      out
    end

    # The attributes as a span's `data`: `{"name":<value>,...}`.
    # @return [String]
    # @api public
    def plain_json
      out = +"{"
      i = 0
      while i < @attribute_names.size
        out << "," if i > 0
        out << Json.quote_text(@attribute_names[i].to_s)
        out << ":"
        out << @attribute_values[i].to_s
        i += 1
      end
      out << "}"
      out
    end

    # The type of `name` (`string`, `integer`, `double`, `boolean`), `""`
    # when it is not set.
    # @param name [String]
    # @return [String]
    # @api public
    def attribute_type(name)
      at = attribute_position(name)
      return "" if at < 0

      @attribute_types[at].to_s
    end

    # One typed entry, `"name":{"value":...,"type":"..."}`.
    # @api private
    def self.typed_entry(name, type, value)
      out = +""
      out << Json.quote_text(name)
      out << ":{\"value\":"
      out << value
      out << ",\"type\":"
      out << Json.quote_text(type)
      out << "}"
      out
    end

    private

    def attribute_position(name)
      key = name.to_s
      i = 0
      while i < @attribute_names.size
        return i if @attribute_names[i] == key

        i += 1
      end
      -1
    end

    def put_attribute(name, type, json)
      key = name.to_s
      at = attribute_position(key)
      if at < 0
        @attribute_names << key
        @attribute_types << type
        @attribute_values << json
      else
        @attribute_types[at] = type
        @attribute_values[at] = json
      end
      self
    end
  end
end
