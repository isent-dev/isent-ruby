# frozen_string_literal: true

require "json"

module Isent
  # An API object: read its fields as methods (`domain.name`, `domain.open_tracking?`) or by key
  # (`domain[:name]`, `domain["name"]`), match it with `case ... in { status: "verified" }`, or turn it into a hash
  # with {#to_h}. Field names are the API's own (snake_case). Your own data, such as contact `properties` or a
  # delivery's `payload`, is a plain Hash with string keys, exactly as the API stored it.
  #
  # Fields this version does not declare yet are kept and readable by key.
  class Model
    class << self
      # Declared fields: wire name => type (nil for scalars, :boolean, :map, a Model class or [type]).
      def attributes
        @attributes ||= superclass.respond_to?(:attributes) ? superclass.attributes.dup : {}
      end

      # Wire names of the fields that hold a secret: their accessor returns the value, but {#inspect}, {#to_s} and
      # `pp` show "[FILTERED]".
      def secret_attributes
        @secret_attributes ||= superclass.respond_to?(:secret_attributes) ? superclass.secret_attributes.dup : []
      end

      # Declares a field. `wire` is the name in the JSON when it differs from the method name. `secret: true` keeps
      # its value out of {#inspect}, {#to_s} and `pp` (loggers, string interpolation, consoles).
      def attribute(name, type = nil, wire: nil, secret: false)
        key = (wire || name).to_s
        attributes[key] = type
        secret_attributes << key if secret
        define_method(name) { @values[key] }
        define_method(:"#{name}?") { @values[key] == true } if type == :boolean
        name
      end

      # The object for a parsed JSON value (a Hash), or the value itself.
      def build(value, last_response = nil)
        value.is_a?(Hash) ? new(value, last_response) : value
      end

      # @api private
      def coerce(type, value)
        case type
        when Array then value.is_a?(Array) ? value.map { |item| coerce(type.first, item) } : value
        when Class then type.build(value)
        else value
        end
      end
    end

    # The HTTP answer this object came from (status and headers); nil for nested objects.
    attr_reader :last_response

    def initialize(values = {}, last_response = nil)
      types = self.class.attributes
      @values = values.to_h.each_with_object({}) do |(key, value), out|
        name = key.to_s
        out[name] = self.class.coerce(types[name], value)
      end.freeze
      @last_response = last_response
    end

    # A field by name (String or Symbol); nil when absent.
    def [](key)
      @values[key.to_s]
    end

    def key?(key)
      @values.key?(key.to_s)
    end

    def fetch(key, *default, &)
      @values.fetch(key.to_s, *default, &)
    end

    def keys
      @values.keys.map(&:to_sym)
    end

    def dig(key, *rest)
      value = self[key]
      rest.empty? || value.nil? ? value : value.dig(*rest)
    end

    # A Hash with symbol keys for the API's fields; your own data (maps) keeps its string keys.
    def to_h
      @values.to_h { |key, value| [key.to_sym, Model.plain(value)] }
    end

    # Pattern matching: `case email in { status: "bounced", to: [address, *] }`.
    def deconstruct_keys(keys)
      return to_h if keys.nil?

      keys.each_with_object({}) { |key, out| out[key] = self[key] if key?(key) }
    end

    # The fields as the API sent them: a Hash with string keys (what Rails' `to_json` uses).
    def as_json(*)
      @values.transform_values { |value| Model.wire(value) }
    end

    # The JSON as the API sent it.
    def to_json(*)
      JSON.generate(as_json, *)
    end

    def ==(other)
      other.class == self.class && other.as_json == as_json
    end
    alias eql? ==

    def hash
      [self.class, @values].hash
    end

    FILTERED = "[FILTERED]"

    # The fields, with secret ones (an API key's token, a webhook's signing secret) shown as "[FILTERED]".
    def inspect
      secrets = self.class.secret_attributes
      fields = @values.map do |key, value|
        "#{key}=#{secrets.include?(key) && !value.nil? ? FILTERED.inspect : value.inspect}"
      end
      "#<#{self.class.name} #{fields.join(", ")}>"
    end

    # The same as {#inspect}, looked up at call time so subclasses' filtering applies.
    def to_s = inspect

    # `pp` prints {#inspect}, not the instance variables (which hold secret values).
    def pretty_print(printer)
      printer.text(inspect)
    end

    # @api private
    def self.plain(value)
      case value
      when Model then value.to_h
      when Array then value.map { |item| plain(item) }
      else value
      end
    end

    # @api private
    def self.wire(value)
      case value
      when Model then value.as_json
      when Array then value.map { |item| wire(item) }
      else value
      end
    end
  end

  # One page of a list: `data` (the items, also reachable through Enumerable), `has_more` and `object`.
  # Paginated lists (emails, contacts, broadcasts, suppressions, webhook deliveries) set `has_more` when more items
  # follow: pass the last item's id as `after`, or use the resource's `iterate`.
  class List < Model
    include Enumerable

    attribute :object
    attribute :has_more, :boolean
    attribute :data, [Model]

    # A list class whose items are `item`.
    def self.of(item)
      Class.new(self) { attribute :data, [item] }
    end

    def each(&)
      return enum_for(:each) { data.size } unless block_given?

      data.each(&)
      self
    end

    def size
      data.size
    end
    alias length size

    def empty?
      data.empty?
    end

    # Model#to_h, not Enumerable#to_h.
    def to_h
      Model.instance_method(:to_h).bind_call(self)
    end
  end
end
