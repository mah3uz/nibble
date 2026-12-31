module Nibble
  module Cp
    module Actions
      class Trash < Base
        HANDLES = %w[restore purge empty].freeze
        NOUNS = { "library" => "shared block" }.freeze

        def restore = each_record(deleted.where(id: ids), :restore, "restored")
        def purge = each_record(deleted.where(id: ids), :purge, "deleted for good")
        def empty = each_record(deleted, :purge, "deleted for good")

        private

        def deleted
          authorize!("trash.view")
          TrashListing.new(user:).scope(name)
        end

        # Latest first: a page is restored before the pages under it, which had to be trashed before it.
        def each_record(scope, action, done)
          records = scope.order(deleted_at: :desc, id: :desc).to_a
          raise ActiveRecord::RecordNotFound if records.empty?

          failures = each_failure(records, title: ->(record) { record.try(:display_title) || record.title }) do |record|
            result = Lifecycle.call(record, action, actor: user)
            result.errors.values.flatten.first unless result.ok?
          end
          report(records, NOUNS.fetch(name, name.singularize), done, failures, back_to: "/cp/trash?kind=#{name}")
        end
      end
    end
  end
end
