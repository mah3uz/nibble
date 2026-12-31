module Nibble
  module Cp
    module Actions
      class SharedBlocks < Base
        HANDLES = %w[publish unpublish trash].freeze

        def publish = change("publish", "library.publish", "published")
        def unpublish = change("unpublish", "library.publish", "unpublished")
        def trash = change("trash", "library.delete", "moved to the trash", "force" => true)

        def linked
          authorize!("library.view")
          Records::LibraryBlock.kept.where(id: ids).to_a
        end

        private

        def change(action, ability, done, attrs = {})
          authorize!(ability)
          blocks = Records::LibraryBlock.kept.where(id: ids).to_a
          failures = each_failure(blocks, title: :title.to_proc) do |block|
            result = Lifecycle.call(block, action, attrs, actor: user)
            result.errors.values.flatten.first unless result.ok?
          end
          report(blocks, "shared block", done, failures)
        end
      end
    end
  end
end
