module Nibble
  module Library
    # Walks every block in a record's values, however deep, and puts what the block returns in its place. Nil leaves it and looks inside.
    module Rows
      module_function

      def map(fields, values, &change)
        values.to_h.to_h do |key, value|
          field = fields.get(key)
          [ key, field && value.is_a?(Array) ? list(field, value, &change) : value ]
        end
      end

      def list(field, rows, &change)
        type = field.fieldtype
        return rows.map { |row| row.is_a?(Hash) ? map(type.row_fields, row, &change) : row } if field.type == "grid"
        return rows unless type.is_a?(Fieldtypes::HasSets) && type.sets?

        rows.map do |row|
          next row unless row.is_a?(Hash)
          next row if field.type == "rich_text" && row["type"] != "set"
          next block(type, row, &change) unless field.type == "rich_text"

          row.deep_merge("attrs" => {}).tap { |node| node["attrs"]["values"] = block(type, row.dig("attrs", "values").to_h, &change) }
        end
      end

      def block(type, row, &change)
        config = type.sets_config[row["type"].to_s]
        return row unless config.is_a?(Hash) && config["fields"]

        change.call(row, config) || row.merge(map(type.row_set_fields(row["type"].to_s, row), row, &change))
      end
    end
  end
end
