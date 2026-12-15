# frozen_string_literal: true

module Isent
  module Models
    # A subscription topic.
    class Topic < Model
      attribute :object
      attribute :id
      attribute :name
      attribute :description
      attribute :default_subscription
      attribute :visibility
      attribute :created_at
    end

    TopicList = List.of(Topic)

    # A broadcast to a segment.
    class Broadcast < Model
      attribute :object
      attribute :id
      attribute :name
      attribute :segment_id
      attribute :topic_id
      attribute :template_id
      attribute :from
      attribute :reply_to
      attribute :subject
      attribute :preview_text
      attribute :html
      attribute :text
      attribute :status
      attribute :recipient_count
      attribute :scheduled_at
      attribute :sent_at
      attribute :created_at
    end

    BroadcastList = List.of(Broadcast)

    # A variable a template declares.
    class TemplateVariable < Model
      attribute :key
      attribute :type
      attribute :fallback
      # true: a send fails unless it passes this variable (the fallback is not used). false: optional, empty when
      # neither a value nor a fallback is given. nil (left out): the fallback, else the send fails.
      attribute :required, :boolean
    end

    # An email template.
    class Template < Model
      attribute :object
      attribute :id
      attribute :name
      attribute :alias
      attribute :subject
      # The preheader inbox lists show after the subject. Sends add it to the top of the html, hidden.
      attribute :preview_text
      # "visual": built in the dashboard's visual editor, which renders html and text. "html": html written by hand.
      # Setting html through the API makes a template html.
      attribute :editor
      attribute :from
      attribute :reply_to
      attribute :html
      attribute :text
      attribute :variables, [TemplateVariable]
      attribute :status
      attribute :published_version
      attribute :created_at
      attribute :updated_at
    end

    TemplateList = List.of(Template)

    # An automation run an event started.
    class AutomationRun < Model
      attribute :object
      attribute :id
      attribute :automation_id
      attribute :status
    end

    # An accepted event and the automation runs it started.
    class EventAccepted < Model
      attribute :object
      attribute :event
      attribute :contact_id
      attribute :runs, [AutomationRun]
      attribute :limit_reached, :boolean
    end
  end
end
