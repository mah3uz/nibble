module Nibble
  module Jobs
    class ReplaceText < Nibble::ApplicationJob
      queue_as :maintenance

      def perform(run)
        run.work
        Events.dispatch_pending
      end
    end
  end
end
