module Nibble
  module Cp
    module Actions
      class Jobs < Base
        HANDLES = %w[retry_all discard_all].freeze

        def retry_all = each_failed("queued to run again", &:retry)
        def discard_all = each_failed("discarded", &:discard)

        private

        def each_failed(done, &block)
          authorize!("utilities.view")
          raise ActiveRecord::RecordNotFound unless JobsDashboard.available?

          report(SolidQueue::FailedExecution.includes(:job).to_a.each(&block), "job", done, [], back_to: "/cp/utilities/jobs")
        end
      end
    end
  end
end
