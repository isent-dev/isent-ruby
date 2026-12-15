# frozen_string_literal: true

module Isent
  # The isent API client.
  #
  #   client = Isent::Client.new(api_key: "is_live_...")   # or set ISENT_API_KEY
  #   email = client.emails.send(from: "Acme <hello@mail.acme.com>", to: "amira@example.com",
  #                              subject: "Welcome", html: "<p>Hi</p>")
  #   email.id   # => "em_..."
  #
  # A client is safe to share between threads: it holds no per-request state.
  class Client
    DEFAULT_BASE_URL = "https://api.isent.dev/v1"
    # Seconds per attempt.
    DEFAULT_TIMEOUT = 30
    # Retries after the first attempt, for GETs and idempotent sends only.
    DEFAULT_MAX_RETRIES = 2

    attr_reader :emails, :received_emails, :domains, :api_keys, :contacts, :segments, :topics, :broadcasts,
                :templates, :events, :webhooks, :suppressions

    # api_key:     an `is_live_` or `is_test_` key; default ENV["ISENT_API_KEY"].
    # base_url:    default ENV["ISENT_BASE_URL"], else https://api.isent.dev/v1.
    # timeout:     seconds per attempt (connect, write and read each), default 30.
    # max_retries: default 2.
    # headers:     sent with every request.
    # transport:   an object whose `call(method:, url:, headers:, body:, timeout:)` returns an
    #              {Isent::Transport::Result} and raises {Isent::ConnectionError} on failure; default Net::HTTP.
    def initialize(api_key: nil, base_url: nil, timeout: DEFAULT_TIMEOUT, max_retries: DEFAULT_MAX_RETRIES,
                   headers: {}, transport: nil)
      key = [api_key, ENV.fetch("ISENT_API_KEY", nil)].find { |value| !Util.blank?(value) }
      unless key
        raise MissingApiKeyError, "Missing API key. Pass it to Isent::Client.new(api_key: ...) or set the " \
                                  "ISENT_API_KEY environment variable."
      end

      @requester = Requester.new(
        api_key: key.to_s,
        base_url: strip_trailing_slashes(
          [base_url, ENV.fetch("ISENT_BASE_URL", nil), DEFAULT_BASE_URL].find { |value| !Util.blank?(value) }
        ),
        timeout: timeout,
        max_retries: max_retries,
        headers: headers,
        transport: transport || Transport.new
      )
      build_resources
    end

    def base_url
      @requester.base_url
    end

    def timeout
      @requester.timeout
    end

    def max_retries
      @requester.max_retries
    end

    # Never shows the API key.
    def inspect
      "#<#{self.class.name} base_url=#{base_url.inspect}>"
    end

    private

    def strip_trailing_slashes(url)
      value = url.to_s
      value = value.delete_suffix("/") while value.end_with?("/")
      value
    end

    attr_reader :requester

    def build_resources
      @emails = Resources::Emails.new(requester)
      @received_emails = Resources::ReceivedEmails.new(requester)
      @domains = Resources::Domains.new(requester)
      @api_keys = Resources::ApiKeys.new(requester)
      @contacts = Resources::Contacts.new(requester)
      @segments = Resources::Segments.new(requester)
      @topics = Resources::Topics.new(requester)
      @broadcasts = Resources::Broadcasts.new(requester)
      @templates = Resources::Templates.new(requester)
      @events = Resources::Events.new(requester)
      @webhooks = Resources::Webhooks.new(requester)
      @suppressions = Resources::Suppressions.new(requester)
    end
  end
end
