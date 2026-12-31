module Nibble
  module Library
    # Blocks written out on a page that say exactly what a shared one says, whatever the page keeps for itself.
    module Copies
      module_function

      def content(kind, row)
        fields = Fields.new(kind.config["fields"], schema: Nibble.schema, source: kind.path)
        row.except("id", "type", "enabled", *kind.own).reject { |handle, value| blank?(value) || (fields.get(handle)&.type == "toggle" && Query::Choice::OFF.include?(value.to_s)) }
          .then { |values| plain(values).sort.to_json }
      end

      def copy?(kind, row, config) = row["type"] == kind.handle && row["shared"].blank? && Library.shares?(config)

      def point(kind, row, id) = row.slice("id", "type", "enabled", *kind.own).merge("shared" => id.to_s)

      def share(values, fields, block)
        kind = block.kind
        wanted = content(kind, block.data.to_h)
        Rows.map(fields, values) { |row, config| point(kind, row, block.id) if copy?(kind, row, config) && content(kind, row) == wanted }
      end

      # Records in the block's language whose saved content holds a copy of it.
      def of(block, except: nil)
        [ Records::Entry.kept, Records::Term.kept, Records::GlobalSet.all ].flat_map do |scope|
          mentioning(scope.where(locale: block.locale), block.set_handle, drafts: false).select do |record|
            next if except == "#{record.record_type}:#{record.id}" || !(record.is_a?(Records::GlobalSet) ? record.item : record.blueprint_item)

            share(record.data, record.blueprint_fields, block) != record.data
          end
        end
      end

      # A cheap look that leaves out records without the set, so only the rest have their fields read.
      def mentioning(scope, handle, drafts: true)
        models = [ scope.klass, *(Records::Draft if drafts) ]
        named = models.map { |model| Arel::Nodes::NamedFunction.new("CAST", [ model.arel_table[:data].as("TEXT") ]).matches("%#{ActiveRecord::Base.sanitize_sql_like(handle.to_s.to_json)}%", nil, true) }
        (drafts ? scope.left_outer_joins(:draft) : scope).where(named.reduce(:or))
      end

      def blank?(value) = value.nil? || value == "" || value == [] || value == {}

      # Row ids tell copies apart without changing what a page shows.
      def plain(value, row: false)
        case value
        when Array then value.map { |item| plain(item, row: true) }
        when Hash
          value = value.except("id") if row
          value = value.except("enabled") if row && value["enabled"] == true
          value = value.merge("attrs" => value["attrs"].except("id")) if value["type"] == "set" && value["attrs"].is_a?(Hash)
          value.sort.to_h { |key, item| [ key, plain(item) ] }
        else value
        end
      end
    end
  end
end
