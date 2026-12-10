# frozen_string_literal: true

module Isent
  module Resources
    # `client.segments`: groups of contacts.
    class Segments < Resource
      CREATE_PARAMS = %i[name filter].freeze
      UPDATE_PARAMS = %i[name filter].freeze

      # `client.segments.contacts`: add and remove members.
      attr_reader :contacts

      def initialize(requester)
        super
        @contacts = SegmentContacts.new(requester)
      end

      # Every segment, oldest first. `GET /segments`
      def list(request_options: nil)
        request(:get, "/segments", Models::SegmentList, request_options: request_options)
      end

      # `filter` is sent with its keys as given. `POST /segments`
      def create(request_options: nil, **body)
        request(:post, "/segments", Models::Segment, body: permit(body, CREATE_PARAMS, required: %i[name]),
                                                     request_options: request_options)
      end

      # `GET /segments/{id}`
      def get(id, request_options: nil)
        request(:get, path("segments", id), Models::Segment, request_options: request_options)
      end

      # `PATCH /segments/{id}`
      def update(id, request_options: nil, **body)
        request(:patch, path("segments", id), Models::Segment, body: permit(body, UPDATE_PARAMS),
                                                               request_options: request_options)
      end

      # Contacts stay; only the segment goes. `DELETE /segments/{id}`
      def delete(id, request_options: nil)
        request(:delete, path("segments", id), Models::DeletedObject, request_options: request_options)
      end
    end

    # `client.segments.contacts`
    class SegmentContacts < Resource
      ADD_PARAMS = %i[contact_ids emails].freeze

      # Adds contacts by id or email; unknown ones are skipped. `POST /segments/{id}/contacts`
      def add(segment_id, request_options: nil, **body)
        request(:post, path("segments", segment_id, "contacts"), Models::SegmentContactsAdded,
                body: permit(body, ADD_PARAMS), request_options: request_options)
      end

      # `DELETE /segments/{id}/contacts/{contactId}`
      def remove(segment_id, contact_id, request_options: nil)
        request(:delete, path("segments", segment_id, "contacts", contact_id), Models::SegmentContactRemoved,
                request_options: request_options)
      end
    end
  end
end
