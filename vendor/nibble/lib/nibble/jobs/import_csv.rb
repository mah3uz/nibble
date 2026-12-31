module Nibble
  module Jobs
    class ImportCsv < Nibble::ApplicationJob
      queue_as :maintenance

      def perform(token, user)
        CsvImport::Upload.find(token, user:).run
        Events.dispatch_pending
      end
    end
  end
end
