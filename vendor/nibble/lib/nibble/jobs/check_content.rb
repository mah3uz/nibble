module Nibble
  module Jobs
    class CheckContent < Nibble::ApplicationJob
      queue_as :maintenance

      def perform = ContentCheck.run!
    end
  end
end
