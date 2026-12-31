module Nibble
  class Query
    # A toggle, or a field that holds one of its options, compared as the text its value has in the JSON.
    module Choice
      TYPES = %w[toggle select radio button_group].freeze
      OPERATORS = %w[eq ne in null].freeze
      OFF = [ "", "0", "false" ].freeze
      BOOLEANS = { "true" => %w[1 true], "false" => %w[0 false] }.freeze

      module_function

      def problem(field)
        return "isn't filterable (only columns, relationship fields, toggles and fields with one choice are)" unless field && TYPES.include?(field.type)

        "isn't filterable, because it holds several values" if field.fieldtype.try(:multiple?)
      end

      def node(model, field, operator, value)
        path = Arel::Nodes::InfixOperation.new("->>", model.arel_table[:data], Arel::Nodes.build_quoted(field.handle))
        text = Arel::Nodes::NamedFunction.new("COALESCE", [ Arel::Nodes::NamedFunction.new("CAST", [ path.as("TEXT") ]), Arel::Nodes.build_quoted("") ])
        negated, texts = wanted(field, operator, value)
        negated ? text.not_in(texts) : text.in(texts)
      end

      def matches?(actual, field, operator, value)
        negated, texts = wanted(field, operator, value)
        texts.include?(actual.to_s) != negated
      end

      # Which texts match, and whether it is those or every other one; a toggle nobody has touched is off.
      def wanted(field, operator, value)
        return [ value != true, [ "" ] ] if operator == "null"
        value = [] if value.nil? && operator == "in"
        return toggled(operator, value) if field.type == "toggle"

        [ operator == "ne", Array.wrap(value.nil? ? "" : value).flat_map { |item| BOOLEANS.fetch(item.to_s) { [ item.to_s ] } } ]
      end

      def toggled(operator, value)
        states = Array.wrap(value.nil? ? false : value).map { |item| OFF.exclude?(item.to_s) }.uniq
        return [ states.any?, [] ] if states.size != 1

        on = states.first
        on = !on if operator == "ne"
        [ on, OFF ]
      end
    end
  end
end
