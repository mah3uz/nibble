module Nibble
  module Cp
    module Related
      PREVIEW_LENGTH = 100
      TEXT_TYPES = %w[text textarea].freeze

      class << self
        def summaries(type, ids, scope: {}, user: Current.user)
          found = Resolvers.find(type).find(ids, scope:)
          records = records(type, found.map { |item| item["id"].to_s })
          found.map do |item|
            record = records[item["id"].to_s] or next item

            item.merge("preview" => preview(record), "open_url" => (edit_url(record) if Access.can?(user, ability(record), record)))
          end
        end

        # A collection needn't have a title field, and "Untitled" doesn't say which of its entries is meant.
        def title(source)
          case source
          when Records::GlobalSet, Records::NavigationTree then source.item&.[]("title").presence || source.handle.humanize
          when Records::Asset then source.display_title
          when Records::Entry then source.title.presence || "#{source.collection_item&.[]("title") || source.collection.humanize}: #{source.slug.presence || source.id}"
          when Records::Term then source.title.presence || "#{source.taxonomy_item&.[]("title") || source.taxonomy.humanize}: #{source.slug.presence || source.id}"
          else source.title.presence || "Untitled"
          end
        end

        def edit_url(source)
          case source
          when Records::Entry then "/cp/collections/#{source.collection}/entries/#{source.id}/edit"
          when Records::Term then "/cp/taxonomies/#{source.taxonomy}/terms/#{source.id}/edit"
          when Records::LibraryBlock then "/cp/library/#{source.id}/edit"
          when Records::GlobalSet then "/cp/globals/#{source.handle}/edit"
          when Records::NavigationTree then "/cp/navigation/#{source.handle}/edit"
          end
        end

        private

        def records(type, ids)
          return {} unless %w[entry term block].include?(type.to_s)

          Records.model(type).where(id: ids.grep(/\A\d+\z/)).index_by { |record| record.id.to_s }
        end

        def ability(record)
          case record
          when Records::Entry then "entries.#{record.collection}.view"
          when Records::Term then "terms.#{record.taxonomy}.view"
          when Records::LibraryBlock then "library.view"
          end
        end

        def preview(record)
          values = record.values
          record.blueprint_fields.filter_map do |field|
            next if field.handle == (record.is_a?(Records::LibraryBlock) ? Library::NAME : "title") || field.get("encrypt") || field.get("replicator_preview", true) == false

            text(field, values[field.handle])
          end.join(" · ").truncate(PREVIEW_LENGTH).presence
        end

        def text(field, value)
          return if value.blank?
          return value.to_s.squish if TEXT_TYPES.include?(field.type) && value.is_a?(String)
          return unless Listing::CHOICE_TYPES.include?(field.type) && !value.is_a?(Array)

          field.fieldtype.options.find { |option| option["value"].to_s == value.to_s }&.dig("label")&.to_s
        end
      end
    end
  end
end
