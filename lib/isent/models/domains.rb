# frozen_string_literal: true

module Isent
  module Models
    # A DNS record to publish for a domain.
    class DnsRecord < Model
      attribute :record
      attribute :type
      attribute :name
      attribute :value
      attribute :priority
      attribute :ttl
      attribute :status
      attribute :required, :boolean
    end

    # A sending (and receiving) domain. `records` is set on create, get and verify.
    class Domain < Model
      attribute :object
      attribute :id
      attribute :name
      attribute :status
      attribute :region
      attribute :sending, :boolean
      attribute :receiving, :boolean
      attribute :dns_provider
      attribute :open_tracking, :boolean
      attribute :click_tracking, :boolean
      attribute :tls
      attribute :tracking_subdomain
      attribute :return_path
      attribute :ip_pool
      attribute :dedicated_ip_id
      attribute :created_at
      attribute :last_checked_at
      attribute :verified_at
      attribute :records, [DnsRecord]
    end

    DomainList = List.of(Domain)

    # An API key, without its token.
    class ApiKey < Model
      attribute :object
      attribute :id
      attribute :name
      attribute :token_prefix
      attribute :permission
      attribute :domain_id
      attribute :last_used_at
      attribute :created_at
      # When the key stops working; nil when it never does. Keys from `isent login --web` expire, and a key created
      # with an expiring key expires with it.
      attribute :expires_at
      # The API key this key was created with; nil when a person created it (in the dashboard or with
      # `isent login --web`). Revoking that key revokes this one too.
      attribute :parent_key_id
    end

    # A new API key: `token` is shown only here.
    class ApiKeyCreated < ApiKey
      attribute :token, secret: true
    end

    ApiKeyList = List.of(ApiKey)
  end
end
