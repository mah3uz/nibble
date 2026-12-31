module Nibble
  module Jobs
    class RunSchedule < Nibble::ApplicationJob
      queue_as :maintenance

      def self.publish_due(now: Time.current)
        Records::Entry.kept.where(status: "scheduled", published_at: ..now).find_each { |entry| Lifecycle.call(entry, :go_live, actor: Principal.system) }
        Records::Entry.live.where(unpublish_at: ..now).find_each { |entry| Lifecycle.call(entry, :expire, actor: Principal.system) }
      end

      def perform(now: Time.current)
        self.class.publish_due(now:)
        Tasks.tick(now:)
        Rails.error.handle { Events.dispatch_pending }
      end
    end
  end
end
