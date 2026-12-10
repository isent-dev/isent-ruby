# frozen_string_literal: true

require "rails/railtie"
require_relative "delivery_method"

module Isent
  # Registers the `:isent` ActionMailer delivery method. Loaded by `require "isent"` when Rails is present.
  #
  #   # config/environments/production.rb
  #   config.action_mailer.delivery_method = :isent
  #   config.action_mailer.isent_settings = { api_key: Rails.application.credentials.isent_api_key }
  class Railtie < ::Rails::Railtie
    initializer "isent.action_mailer", before: "action_mailer.set_configs" do
      ActiveSupport.on_load(:action_mailer) do
        add_delivery_method :isent, Isent::DeliveryMethod
      end
    end
  end
end
