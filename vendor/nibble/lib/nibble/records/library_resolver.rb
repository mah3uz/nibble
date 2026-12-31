module Nibble
  module Records
    class LibraryResolver
      def find(ids, scope: {})
        found = scoped(scope).where(id: ids.map(&:to_s)).index_by { |block| block.id.to_s }
        listed = ids.filter_map { |id| found[id.to_s] }
        summaries(listed)
      end

      def search(query:, scope: {}, limit: 20, offset: 0)
        title = LibraryBlock.arel_table[:title]
        blocks = scoped(scope).where(title.lower.matches("%#{LibraryBlock.sanitize_sql_like(query.to_s.downcase)}%"))
        summaries(blocks.order(:title, :id).limit(limit).offset(offset).to_a)
      end

      def record(id) = LibraryBlock.live.find_by(id:)

      def resolve(_id) = nil

      private

      def scoped(scope)
        sets = Array(scope["sets"]).compact_blank
        blocks = LibraryBlock.kept
        blocks = blocks.where(set_handle: sets) if sets.any?
        scope["locale"].present? ? blocks.where(locale: scope["locale"]) : blocks
      end

      def summaries(blocks)
        used = Cp::Usage.counts("block", blocks.map(&:id))
        blocks.map do |block|
          { "id" => block.id.to_s, "title" => block.title, "url" => nil, "set" => block.set_handle, "locale" => block.locale,
            "status" => block.status, "live" => block.live?, "used_by" => used.fetch(block.id, 0) }
        end
      end
    end
  end
end
