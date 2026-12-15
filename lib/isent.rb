# frozen_string_literal: true

require_relative "isent/version"
require_relative "isent/errors"
require_relative "isent/util"
require_relative "isent/response"
require_relative "isent/transport"
require_relative "isent/requester"
require_relative "isent/model"
require_relative "isent/models/common"
require_relative "isent/models/emails"
require_relative "isent/models/received_emails"
require_relative "isent/models/domains"
require_relative "isent/models/audience"
require_relative "isent/models/marketing"
require_relative "isent/models/webhooks"
require_relative "isent/models/webhook_events"
require_relative "isent/attachment"
require_relative "isent/webhooks"
require_relative "isent/resource"
require_relative "isent/resources/emails"
require_relative "isent/resources/received_emails"
require_relative "isent/resources/domains"
require_relative "isent/resources/api_keys"
require_relative "isent/resources/contacts"
require_relative "isent/resources/segments"
require_relative "isent/resources/topics"
require_relative "isent/resources/broadcasts"
require_relative "isent/resources/templates"
require_relative "isent/resources/events"
require_relative "isent/resources/webhooks"
require_relative "isent/resources/suppressions"
require_relative "isent/client"
require_relative "isent/delivery_method"

# The official Ruby SDK for the isent email API: https://isent.dev/docs
module Isent
end

require_relative "isent/railtie" if defined?(Rails::Railtie)
