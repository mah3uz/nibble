module Nibble
  class CsvImport
    # A cell's text, and the field value it stands for.
    class Cells
      TYPES = %w[text textarea slug color time markdown code rich_text integer range rating decimal toggle select radio button_group checkboxes
                 date list entries terms link].freeze
      YES = %w[yes y true 1 on x].freeze
      NO = %w[no n false 0 off].freeze
      ISO = /\A\d{4}-\d\d-\d\d/
      SLASHED = %r{\A(\d{1,2})[/.-](\d{1,2})[/.-](\d{4})(?:[ ,T]+(\d{1,2}:\d\d)(?::\d\d)?)?\z}
      CUT = "...".freeze

      def self.date(handle) = Field.new(handle, { "type" => "date", "time_enabled" => true })

      # Spreadsheets rewrite line endings, so those alone aren't a change.
      def self.same_text?(one, other) = one.to_s.gsub("\r\n", "\n").strip == other.to_s.gsub("\r\n", "\n").delete_prefix("'").strip

      def initialize(rows, mapping, columns)
        @positions = mapping.invert
        @day_first = columns.values.select { |column| column.field&.type == "date" && @positions.key?(column.handle) }
          .to_h { |column| [ column.handle, day_first(rows.map { |row| text(row, column.handle) }) ] }
      end

      # The export puts a quote before text a spreadsheet would run as a formula.
      def text(row, handle)
        position = @positions[handle] or return ""
        text = row[position].to_s.strip
        text.start_with?("'") && text[1..].match?(Cp::CsvCells::FORMULA) ? text[1..] : text
      end

      def value(column, text, exported: nil)
        return nil if text.blank?

        field = column.field or return text
        send(PARSERS.fetch(field.type, :plain), field, text, exported)
      rescue Refused => refusal
        raise Refused, "#{column.label}: #{refusal.message}"
      end

      PARSERS = { "integer" => :whole, "range" => :whole, "rating" => :whole, "decimal" => :decimal, "toggle" => :toggle, "select" => :choice, "radio" => :choice,
                  "button_group" => :choice, "checkboxes" => :choice, "date" => :date, "list" => :list, "entries" => :records, "terms" => :records,
                  "rich_text" => :rich, "markdown" => :markdown }.freeze

      private

      def plain(_field, text, _exported) = text

      def whole(_field, text, _exported)
        text.match?(/\A-?\d+(\.0+)?\z/) ? text.to_i : raise(Refused, "“#{text}” isn't a whole number.")
      end

      def decimal(field, text, _exported)
        bare = text.delete_prefix(field.get("prepend").to_s).delete_suffix(field.get("append").to_s).strip
        bare.match?(/\A-?\d+(\.\d+)?\z/) ? bare : raise(Refused, "“#{text}” isn't a number, such as 12.50.")
      end

      def toggle(_field, text, _exported)
        return true if YES.include?(text.downcase)
        return false if NO.include?(text.downcase)

        raise Refused, "write Yes or No, not “#{text}”."
      end

      def choice(field, text, _exported)
        fieldtype = field.fieldtype
        names = fieldtype.options.flat_map { |option| [ [ option["label"].to_s.downcase, option["value"] ], [ option["value"].to_s.downcase, option["value"] ] ] }.to_h
        parts = fieldtype.multiple? && !names.key?(text.downcase) ? split(text) : [ text ]
        chosen = parts.map do |part|
          names.fetch(part.downcase) { field.get("taggable") == true ? part : raise(Refused, "“#{part}” isn't one of its options.") }
        end
        fieldtype.multiple? ? chosen : chosen.first
      end

      def date(field, text, _exported)
        return text if text.match?(ISO)

        parts = SLASHED.match(text) or raise(Refused, "write dates as 2026-12-31, not “#{text}”.")
        first, second = parts[1].to_i, parts[2].to_i
        day_first = first == second || @day_first[field.handle]
        raise Refused, "“#{text}” could be two different dates. Write dates as 2026-12-31." if day_first.nil?

        day, month = day_first ? [ first, second ] : [ second, first ]
        raise Refused, "“#{text}” isn't a date." unless ::Date.valid_date?(parts[3].to_i, month, day)

        [ format("%s-%02d-%02d", parts[3], month, day), parts[4]&.rjust(5, "0") ].compact.join("T")
      end

      # One date in the column that can only be read one way settles the rest of it.
      def day_first(texts)
        pairs = texts.filter_map { |text| SLASHED.match(text)&.then { |parts| [ parts[1].to_i, parts[2].to_i ] } }
        found = [ (true if pairs.any? { |first, _| first > 12 }), (false if pairs.any? { |_, second| second > 12 }) ].compact
        found.first if found.one?
      end

      def list(_field, text, _exported) = split(text)

      def records(field, text, _exported)
        fieldtype = field.fieldtype
        titles = titles_for(field)
        parts = titles.key?(text.downcase) ? [ text ] : split(text)
        ids = parts.map do |part|
          found = titles[part.downcase] or raise(Refused, "nothing here is called “#{part}”.")
          found.many? ? raise(Refused, "more than one is called “#{part}”.") : found.first
        end
        fieldtype.single? && ids.many? ? raise(Refused, "it takes only one.") : ids
      end

      def titles_for(field)
        (@titles ||= {})[field.handle] ||= begin
          kind = field.type == "terms" ? [ Records::Term, :taxonomy, "taxonomies" ] : [ Records::Entry, :collection, "collections" ]
          model, column, option = kind
          scope = model.kept
          scope = scope.where(column => Array(field.get(option))) if Array(field.get(option)).any?
          scope.pluck(:title, :id).each_with_object({}) { |(title, id), found| (found[title.to_s.strip.downcase] ||= []) << id.to_s }
        end
      end

      def rich(_field, text, exported)
        keep_whole(text, exported)
        RichTextMarkdown.to_nodes(text)
      end

      def markdown(_field, text, exported)
        keep_whole(text, exported)
        text
      end

      def keep_whole(text, exported)
        raise Refused, "the export shortened this text, so changing it here would lose the rest. Edit it in the Control Plane." if exported&.end_with?(CUT) && text.end_with?(CUT)
      end

      def split(text) = text.split(/\s*[,\n]\s*/).map(&:strip).compact_blank
    end
  end
end
