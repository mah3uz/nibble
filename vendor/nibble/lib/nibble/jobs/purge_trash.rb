module Nibble
  module Jobs
    class PurgeTrash < Nibble::ApplicationJob
      queue_as :maintenance

      def perform(now: Time.current)
        cutoff = now - Nibble.config.trash_retention_days.days
        [ Records::Entry, Records::Term, Records::LibraryBlock, Records::Asset ].each do |model|
          model.where(deleted_at: ...cutoff).find_each do |record|
            result = Lifecycle.call(record, :purge, actor: Principal.system)
            logger.warn("Kept #{record.record_type} #{record.id} in the trash: #{result.errors.values.flatten.first}") unless result.ok?
          end
        end
        Assets::Staged.purge_expired(now)
      end
    end
  end
end
