# frozen_string_literal: true

module Isent
  module Models
    # A contact. `properties` is your own data: a Hash with string keys, as stored.
    class Contact < Model
      attribute :object
      attribute :id
      attribute :email
      attribute :first_name
      attribute :last_name
      attribute :unsubscribed, :boolean
      attribute :properties, :map
      attribute :created_at
      attribute :updated_at
    end

    ContactList = List.of(Contact)

    # A contact's subscription to one topic.
    class ContactTopic < Model
      attribute :id
      attribute :name
      attribute :subscribed, :boolean
    end

    ContactTopicList = List.of(ContactTopic)

    # A segment of contacts. `filter` is a Hash with string keys, as stored.
    class Segment < Model
      attribute :object
      attribute :id
      attribute :name
      attribute :filter, :map
      attribute :contacts_count
      attribute :created_at
    end

    SegmentList = List.of(Segment)

    # The result of adding contacts to a segment.
    class SegmentContactsAdded < Model
      attribute :object
      attribute :id
      attribute :added
      attribute :contacts_count
    end

    # The result of removing a contact from a segment.
    class SegmentContactRemoved < Model
      attribute :object
      attribute :id
      attribute :contacts_count
    end

    # A suppressed address: isent does not send to it.
    class Suppression < Model
      attribute :object
      attribute :id
      attribute :email
      attribute :reason
      attribute :source_email_id
      attribute :detail
      attribute :created_at
    end

    SuppressionList = List.of(Suppression)

    # What deleting a suppression returns.
    class DeletedSuppression < Model
      attribute :object
      attribute :id
      attribute :email
      attribute :deleted, :boolean
    end
  end
end
