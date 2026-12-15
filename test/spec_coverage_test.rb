# frozen_string_literal: true

require "test_helper"

# Fails when the OpenAPI document has an operation, a parameter or a schema property the SDK does not implement, so
# a change to the contract breaks CI until the SDK follows.
class SpecCoverageTest < IsentTest::Case
  SPEC = IsentTest.spec
  HTTP_METHODS = %w[get post put patch delete].freeze

  # Request properties the SDK refuses on purpose, by operation.
  LEFT_OUT = { "emails.batch" => %w[attachments scheduled_at] }.freeze # the API takes neither in a batch
  RECIPIENTS = %w[to cc bcc reply_to].freeze

  # Schemas that are not a model class of the same name.
  NOT_MODELS = {
    "AttachmentDownload" => "a binary String with last_response",
    "ApiError" => "Isent::Error (name, message; statusCode is the HTTP status)",
    "SendEmailRequest" => "the keyword arguments of emails.send and the items of emails.batch",
    "WebhookEvent" => "the oneOf of the *Event schemas, parsed by Isent::Models::WebhookEvent.parse"
  }.freeze

  def resolve(schema)
    schema = SPEC.dig("components", "schemas", schema["$ref"].split("/").last) if schema["$ref"]
    schema || {}
  end

  def operations
    SPEC.fetch("paths").flat_map do |path, item|
      item.slice(*HTTP_METHODS).map { |method, operation| [operation.fetch("operationId"), method, path, operation] }
    end
  end

  def parameters(operation)
    operation.fetch("parameters", []).map { |param| param["$ref"] ? resolve_parameter(param) : param }
  end

  def resolve_parameter(param)
    SPEC.dig("components", "parameters", param["$ref"].split("/").last)
  end

  # A value of the schema's type, for a request that sends every property.
  def sample(schema)
    schema = resolve(schema)
    variants = schema["anyOf"] || schema["oneOf"]
    schema = resolve(variants.first) if variants && !schema["properties"]
    type = schema["properties"] ? "object" : Array(schema["type"]).first
    return schema["enum"].first if schema["enum"]

    case type
    when "integer", "number" then 1
    when "boolean" then true
    when "array" then [sample(schema["items"])]
    when "object" then (schema["properties"] || {}).to_h { |name, sub| [name.to_sym, sample(sub)] }
    else "x"
    end
  end

  def test_every_operation_is_implemented_with_every_parameter
    assert_equal 64, operations.size
    assert_equal operations.map(&:first).sort, IsentTest::OPERATIONS.keys.sort

    operations.each do |id, method, template, operation|
      path_params = parameters(operation).select { |p| p["in"] == "path" }.to_h { |p| [p["name"], "#{p["name"]}_1"] }
      query_params = parameters(operation).select { |p| p["in"] == "query" }
      query = query_params.to_h { |p| [p["name"].to_sym, sample(p["schema"])] }
      body_schema = operation.dig("requestBody", "content", "application/json", "schema")
      body = body_schema && without_left_out(id, sample(body_schema))

      transport = IsentTest::RecordingTransport.new { |**| Isent::Transport::Result.new(status: 200, headers: {}, body: "{}") }
      IsentTest::OPERATIONS.fetch(id).call(client(transport: transport), path_params, query, body || {}, nil)
      sent = transport.last

      assert_equal method.to_sym, sent.verb, id
      assert_equal "/v1#{template.gsub(/\{(\w+)\}/) { path_params.fetch(::Regexp.last_match(1)) }}", sent.path, id
      assert_equal query.keys.map(&:to_s).sort, sent.query.keys.sort, id
      next if body_schema.nil?

      expected = JSON.parse(JSON.generate(body))
      expected = listed_recipients(expected) if id.start_with?("emails.send", "emails.batch")

      assert_equal expected, sent.json, "#{id} must send every property of its request body"
    end
  end

  # Every value of every enum in a request body or query is taken and sent as given (the RBS runtime check of
  # `rake rbs:test` also holds it against the signatures).
  def test_every_enum_value_is_sent
    operations.each do |id, _method, _template, operation|
      path_params = parameters(operation).select { |p| p["in"] == "path" }.to_h { |p| [p["name"], "#{p["name"]}_1"] }
      body_schema = operation.dig("requestBody", "content", "application/json", "schema")
      base = body_schema && without_left_out(id, sample(body_schema))
      enum_variants(body_schema).each do |path, value|
        body = deep_set(JSON.parse(JSON.generate(base)), path, value)
        sent = call_with(id, path_params, {}, deep_symbolize(body))

        assert_equal value, sent.json.dig(*path), "#{id} #{path.join(".")}=#{value}"
      end
      parameters(operation).select { |p| p["in"] == "query" && resolve(p["schema"])["enum"] }.each do |param|
        resolve(param["schema"])["enum"].each do |value|
          sent = call_with(id, path_params, { param["name"].to_sym => value }, base ? deep_symbolize(base) : {})

          assert_equal value.to_s, sent.query[param["name"]], "#{id} ?#{param["name"]}=#{value}"
        end
      end
    end
  end

  # Every property of every model has its reader in sig/ (the RBS runtime check only sees what is declared).
  def test_every_schema_property_is_in_the_signatures
    require "rbs"
    loader = RBS::EnvironmentLoader.new
    loader.add(path: Pathname(File.expand_path("../sig", __dir__)))
    %w[net-http json time date uri].each { |lib| loader.add(library: lib) }
    @rbs = RBS::DefinitionBuilder.new(env: RBS::Environment.from_loader(loader).resolve_type_names)
    SPEC.dig("components", "schemas").each do |name, schema|
      assert_signed(Isent::Models.const_get(name, false), schema, name) unless NOT_MODELS.key?(name)
    end
  end

  def test_attachment_download_uses_a_binary_response
    path = "/received-emails/{id}/attachments/{attachment_id}"
    schema = SPEC.dig("paths", path, "get", "responses", "200", "content", "application/octet-stream", "schema")

    assert_equal "#/components/schemas/AttachmentDownload", schema.fetch("$ref")
    assert_equal %w[string binary], resolve(schema).values_at("type", "format")
    assert_operator Isent::Models::AttachmentDownload, :<, String
  end

  def test_paginated_operations_auto_paginate
    paginated = operations.select { |_, _, _, operation| operation["x-isent-pagination"] }.map(&:first)

    assert_equal paginated.sort, IsentTest::PAGINATED.keys.sort
  end

  def test_idempotent_operations
    with_key = operations.select do |_, _, _, operation|
      parameters(operation).any? { |p| p["in"] == "header" && p["name"].casecmp?("idempotency-key") }
    end

    assert_equal %w[emails.batch emails.send events.send], with_key.map(&:first).sort
  end

  def test_every_schema_property_is_a_model_attribute
    SPEC.dig("components", "schemas").each do |name, schema|
      next if NOT_MODELS.key?(name)

      assert Isent::Models.const_defined?(name, false), "Isent::Models::#{name} is missing"
      assert_covers Isent::Models.const_get(name, false), schema, name
    end
  end

  def test_error_and_send_email_request_schemas
    error_props = SPEC.dig("components", "schemas", "ApiError", "properties").keys

    assert_equal %w[message name statusCode], error_props.sort
    assert_equal Isent::Error.instance_method(:status_code).owner, Isent::Error
    send_props = SPEC.dig("components", "schemas", "SendEmailRequest", "properties").keys.map(&:to_sym)

    assert_equal send_props.sort, Isent::Resources::Emails::SEND_PARAMS.sort
  end

  def test_api_error_names_are_documented
    names = SPEC.dig("components", "schemas", "ApiError", "properties", "name", "enum")

    assert_includes names, "rate_limit_exceeded"
    assert_operator names.size, :>=, 20
  end

  def test_every_webhook_event_maps_to_its_class
    SPEC.fetch("webhooks").each do |type, item|
      ref = item.dig("post", "requestBody", "content", "application/json", "schema", "$ref")
      name = ref.split("/").last

      assert_equal Isent::Models.const_get(name), Isent::Models::WebhookEvent::TYPES.fetch(type), type
    end
  end

  private

  def call_with(id, path_params, query, body)
    transport = IsentTest::RecordingTransport.new { |**| Isent::Transport::Result.new(status: 200, headers: {}, body: "{}") }
    IsentTest::OPERATIONS.fetch(id).call(client(transport: transport), path_params, query, body, nil)
    transport.last
  end

  def without_left_out(id, body)
    left_out = LEFT_OUT.fetch(id, []).map(&:to_sym)
    return body if left_out.empty?

    body.is_a?(Array) ? body.map { |item| item.except(*left_out) } : body.except(*left_out)
  end

  # The emails' recipients as the SDK sends them: one address as an array of one.
  def listed_recipients(json)
    return json.map { |item| listed_recipients(item) } if json.is_a?(Array)

    json.to_h { |key, value| [key, RECIPIENTS.include?(key) && value.is_a?(String) ? [value] : value] }
  end

  # [path, value] for every enum value in the schema's properties (arrays as their first item).
  def enum_variants(schema, path = [])
    schema = resolve(schema || {})
    variants = schema["anyOf"] || schema["oneOf"]
    schema = resolve(variants.first) if variants && !schema["properties"]
    return schema["enum"].map { |value| [path, value] } if schema["enum"] && !path.empty?
    return enum_variants(schema["items"], path + [0]) if schema["type"] == "array"

    (schema["properties"] || {}).flat_map { |name, sub| enum_variants(sub, path + [name]) }
  end

  def deep_set(json, path, value)
    *parents, last = path
    target = parents.empty? ? json : json.dig(*parents)
    target[last] = value if target.is_a?(Hash) || (target.is_a?(Array) && last.is_a?(Integer))
    json
  end

  def deep_symbolize(value)
    case value
    when Hash then value.to_h { |key, item| [key.to_sym, deep_symbolize(item)] }
    when Array then value.map { |item| deep_symbolize(item) }
    else value
    end
  end

  def assert_signed(klass, schema, where)
    methods = @rbs.build_instance(RBS::TypeName.parse("::#{klass.name}")).methods
    (resolve(schema)["properties"] || {}).each do |property, sub|
      reader = property.gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase.to_sym

      assert klass.method_defined?(reader), "#{klass}##{reader} (#{where}.#{property})"
      assert methods.key?(reader), "sig/ has no #{klass}##{reader} (#{where}.#{property})"
      type = klass.attributes[property]
      type = type.first if type.is_a?(Array)
      sub = resolve(sub)
      sub = resolve(sub["items"]) if sub["type"] == "array"
      assert_signed(type, sub, "#{where}.#{property}") if type.is_a?(Class) && object_schema?(sub)
    end
  end

  # Every property of `schema` is declared on `klass`; nested objects recurse; free-form maps are not modelled.
  def assert_covers(klass, schema, where)
    schema = resolve(schema)
    attributes = klass.attributes
    (schema["properties"] || {}).each do |property, sub|
      assert attributes.key?(property), "#{where}.#{property} is not an attribute of #{klass}"
      check_type(attributes[property], resolve(sub), "#{where}.#{property}")
    end
  end

  def check_type(type, schema, where)
    if schema["type"] == "array" && object_schema?(resolve(schema["items"]))
      assert_kind_of Array, type, "#{where} should be a list of models"
      assert_covers type.first, schema["items"], "#{where}[]"
    elsif object_schema?(schema)
      assert_operator type, :<, Isent::Model, "#{where} should be a model"
      assert_covers type, schema, where
    elsif free_form?(schema)
      assert_equal :map, type, "#{where} is a free-form map"
    end
  end

  def object_schema?(schema)
    schema["properties"].is_a?(Hash)
  end

  def free_form?(schema)
    variants = schema["anyOf"] || [schema]
    variants.any? { |v| Array(v["type"]).include?("object") && !v["properties"] }
  end
end
