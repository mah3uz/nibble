module Nibble
  module Cp
    class Usage
      LIMIT = 100
      SOURCES = "COUNT(DISTINCT relations.source_type || ':' || relations.source_id)".freeze

      class << self
        def counts(type, ids)
          Records::Relation.in_use.where(target_type: type, target_id: ids).group(:target_id).pluck(:target_id, Arel.sql(SOURCES)).to_h
        end

        def count_for_each(model)
          Records::Relation.in_use.where(target_type: model.record_type)
            .where(Records::Relation.arel_table[:target_id].eq(model.arel_table[:id])).select(Arel.sql(SOURCES)).arel
        end
      end

      def initialize(record)
        @record = record
      end

      def items
        @items ||= sources.map do |relation|
          source = relation.source
          { "type" => source.record_type, "title" => title(source), "field" => relation.field, "label" => label(source, relation.field), "edit_url" => Related.edit_url(source) }
        end
      end

      def props(user)
        visible = sources.select { |relation| visible?(user, relation.source) }.first(LIMIT)
        { "total" => sources.size, "items" => visible.map { |relation| { "title" => title(relation.source), "label" => label(relation.source, relation.field), "edit_url" => Related.edit_url(relation.source) } } }
      end

      def title(source)
        case source
        when Records::GlobalSet then source.item&.[]("title") || source.handle.humanize
        when Records::NavigationTree then source.handle.humanize
        else source.title.presence || "Untitled"
        end
      end

      private

      def sources
        @sources ||= Records::Relation.in_use.where(target_type: @record.record_type, target_id: @record.id).includes(:source)
          .select(&:source).uniq { |relation| [ relation.source_type, relation.source_id ] }
      end

      def label(source, field)
        noun = case source
        when Records::Entry then source.collection_item&.[]("title").to_s.singularize
        when Records::Term then source.taxonomy_item&.[]("title").to_s.singularize
        when Records::LibraryBlock then "Library"
        when Records::GlobalSet then "Site settings"
        when Records::NavigationTree then "Menu"
        end
        field_label = source.respond_to?(:blueprint_fields) && source.blueprint_fields.all[field]&.display || field.to_s.humanize
        [ noun.presence, field_label ].compact.join(" · ")
      end

      def visible?(user, source)
        case source
        when Records::Entry then Access.can?(user, "entries.#{source.collection}.view", source)
        when Records::Term then Access.can?(user, "terms.#{source.taxonomy}.view", source)
        when Records::LibraryBlock then Access.can?(user, "library.view")
        when Records::GlobalSet then Access.can?(user, "globals.#{source.handle}.edit")
        when Records::NavigationTree then Access.can?(user, "navigation.#{source.handle}.edit")
        else Access.can?(user, "assets.view")
        end
      end
    end
  end
end
