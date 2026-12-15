# frozen_string_literal: true

module Isent
  # A delivery method for the `mail` gem, and so for ActionMailer: `config.action_mailer.delivery_method = :isent`
  # (registered by {Isent::Railtie}), or `Mail.defaults { delivery_method Isent::DeliveryMethod, api_key: "..." }`.
  #
  # Settings: every {Isent::Client} option (`api_key`, `base_url`, `timeout`, `max_retries`, `headers`), or a ready
  # `client`. Without `api_key` the client reads ISENT_API_KEY. `return_response: true` makes `deliver!` return the
  # {Isent::Models::SendEmailResponse}.
  #
  # Sends from, to, cc, bcc, reply_to, subject, the HTML and text bodies, regular and inline attachments
  # and custom headers. Three headers steer the send and are not sent with the email:
  #
  # * `X-Isent-Tags`: tags as `name=value` pairs separated by commas (`category=welcome, plan=pro`);
  # * `X-Isent-Scheduled-At`: when to send (ISO 8601, or text such as "in 1 hour");
  # * `X-Isent-Idempotency-Key`: instead of the generated UUID v7.
  #
  # After sending, the email's id is on the message as `message.header["X-Isent-Email-Id"]`.
  class DeliveryMethod
    CLIENT_OPTIONS = %i[api_key base_url timeout max_retries headers].freeze
    TAGS_HEADER = "x-isent-tags"
    SCHEDULED_AT_HEADER = "x-isent-scheduled-at"
    IDEMPOTENCY_KEY_HEADER = "x-isent-idempotency-key"
    EMAIL_ID_HEADER = "X-Isent-Email-Id"
    CONTROL_HEADERS = [TAGS_HEADER, SCHEDULED_AT_HEADER, IDEMPOTENCY_KEY_HEADER, EMAIL_ID_HEADER.downcase].freeze
    # Headers the API sets itself, or that the fields above carry.
    SKIPPED_HEADERS = %w[
      from to cc bcc reply-to subject date message-id mime-version content-type content-transfer-encoding
      content-disposition content-id return-path sender received dkim-signature
    ].freeze
    SKIPPED_HEADER_PREFIXES = %w[resent- x-ses-].freeze

    attr_accessor :settings

    def initialize(settings = {})
      @settings = settings.to_h.transform_keys(&:to_sym)
    end

    # Never shows the API key or the client's headers (ActionMailer and the mail gem may log the delivery method).
    def inspect
      shown = settings.slice(:base_url, :timeout, :max_retries, :return_response)
      "#<#{self.class.name} #{shown.map { |key, value| "#{key}=#{value.inspect}" }.join(", ")}>".sub(/ >\z/, ">")
    end

    # Sends the message; raises an {Isent::Error} when the API refuses it.
    def deliver!(message)
      options = {}
      key = header_value(message, IDEMPOTENCY_KEY_HEADER)
      options[:idempotency_key] = key unless Util.blank?(key)
      response = client.emails.send(**self.class.params(message), request_options: options)
      message.header[EMAIL_ID_HEADER] = response.id if response.respond_to?(:id) && response.id
      settings[:return_response] ? response : message
    end

    # The emails.send fields for a Mail::Message.
    def self.params(message)
      {
        from: addresses(message, :from)&.first,
        to: addresses(message, :to),
        cc: addresses(message, :cc),
        bcc: addresses(message, :bcc),
        reply_to: addresses(message, :reply_to),
        subject: message.subject,
        html: body(message, "text/html"),
        text: body(message, "text/plain"),
        headers: custom_headers(message),
        attachments: message.attachments.map { |part| attachment(part) },
        tags: tags(header_value(message, TAGS_HEADER)),
        scheduled_at: header_value(message, SCHEDULED_AT_HEADER)
      }.reject { |_, value| value.nil? || (value.respond_to?(:empty?) && value.empty?) }
    end

    def self.header_value(message, name)
      field = message.header[name]
      field = field.first if field.is_a?(Array)
      field&.value&.to_s
    end

    def self.addresses(message, name)
      field = message[name]
      return nil if field.nil?

      list = field.respond_to?(:formatted) ? field.formatted : [field.to_s]
      list.reject { |address| address.nil? || address.empty? }
    end

    def self.body(message, mime_type)
      if message.multipart?
        part = mime_type == "text/html" ? message.html_part : message.text_part
        return part&.decoded
      end
      message.decoded if (message.mime_type || "text/plain") == mime_type
    end

    def self.attachment(part)
      # Mail::Part#cid generates an id on demand. Only inline files should get one.
      content_id = part.cid if part.inline?
      Attachment.from_bytes(part.decoded, filename: part.filename, content_type: part.mime_type,
                                          content_id: content_id).to_h
    end

    def self.custom_headers(message)
      message.header.fields.each_with_object({}) do |field, out|
        name = field.name.to_s
        next if skipped_header?(name)

        out[name] = field.value.to_s
      end
    end

    def self.skipped_header?(name)
      lower = name.downcase
      SKIPPED_HEADERS.include?(lower) ||
        CONTROL_HEADERS.include?(lower) ||
        lower.start_with?(*SKIPPED_HEADER_PREFIXES)
    end

    def self.tags(value)
      return nil if Util.blank?(value)

      value.split(",").filter_map do |pair|
        name, tag_value = pair.split("=", 2).map(&:strip)
        { name: name, value: tag_value.to_s } unless Util.blank?(name)
      end
    end

    private_class_method :addresses, :body, :attachment, :custom_headers, :skipped_header?, :tags

    private

    def header_value(message, name)
      self.class.header_value(message, name)
    end

    def client
      settings[:client] || (@client ||= Client.new(**settings.slice(*CLIENT_OPTIONS)))
    end
  end
end
