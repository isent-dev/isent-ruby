# frozen_string_literal: true

module Isent
  module Resources
    # `client.events`: events that start automations.
    class Events < Resource
      SEND_PARAMS = %i[event contact_id email payload].freeze

      # Records an event about a contact (by `contact_id` or `email`). `payload` is sent with its keys as given.
      # Idempotent, like {Emails#send}. `POST /events`
      # A partial 202 sets `limit_reached?`. If the allowance blocks all matching runs, the API
      # returns 429 `monthly_quota_exceeded`.
      #
      # As with {Emails#send}, a call with a method name is forwarded to `__send__`.
      def send(*args, **fields, &)
        return __send__(*args, **fields, &) unless args.empty?

        send_event(**fields)
      end

      # The same as {#send}, under a name that does not shadow Object#send.
      def send_event(request_options: nil, **fields)
        request(:post, "/events", Models::EventAccepted, body: permit(fields, SEND_PARAMS, required: %i[event]),
                                                         idempotent: true, request_options: request_options)
      end
    end
  end
end
