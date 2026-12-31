module Nibble
  # A spreadsheet's rows as entries or terms. A row changes only the cells that differ from what the list exports for
  # its record, so an exported file changes nothing until someone edits it.
  class CsvImport
    ROW_LIMIT = 5000
    SHOWN = 100
    ID = "id".freeze
    KEY_TYPES = %w[text slug integer].freeze

    Column = Data.define(:handle, :label, :field)

    class Refused < StandardError; end

    # Everything a row can fill in: its own columns, then the fields whose value fits in a cell.
    def self.columns(item, user:)
      own = [ Column.new("title", "Title", nil), Column.new("slug", "Slug", nil) ]
      own << Column.new("published_at", item["expires"] ? "Starts" : "Date", Cells.date("published_at")) if item["dated"]
      own << Column.new("unpublish_at", "Ends", Cells.date("unpublish_at")) if item["expires"]
      fields = Cp::Listing.new(item, user:).all_fields.select { |field| Cells::TYPES.include?(field.type) && field.visibility == "visible" }
      own + fields.reject { |field| own.map(&:handle).include?(field.handle) }.map { |field| Column.new(field.handle, field.display, field) }
    end

    # What identifies a record: its ID, or a column with one short value.
    def self.keys(columns) = columns.select { |column| %w[title slug].include?(column.handle) || KEY_TYPES.include?(column.field&.type) }

    # { header position => handle }, from headers that match a column's label or handle.
    def self.guess(headers, columns)
      names = columns.flat_map { |column| [ [ column.label.downcase, column.handle ], [ column.handle, column.handle ] ] }.to_h
      taken = Set.new
      headers.each_with_index.filter_map do |header, index|
        handle = header.to_s.strip.downcase.then { |name| name == ID ? ID : names[name] }
        [ index, handle ] if handle && taken.add?(handle)
      end.to_h
    end

    def initialize(item, table, mapping:, key:, user:, locale: nil)
      @item = item
      @table = table
      @user = user
      @locale = locale || Nibble.config.default_locale.code
      @columns = self.class.columns(item, user:).index_by(&:handle)
      @mapping = mapping.to_h { |index, handle| [ index.to_i, handle.to_s ] }.select { |_, handle| handle == ID || @columns.key?(handle) }
      @key = key.to_s
      @listing = Cp::Listing.new(item, user:)
      @cells = Cells.new(table.rows, @mapping, @columns)
    end

    def check = go(apply: false)
    def call = go(apply: true)

    private

    def entries? = @item.kind == "collections"
    def model = entries? ? Records::Entry : Records::Term

    def go(apply:)
      raise Error, "choose the column that says which #{entries? ? 'entry' : 'term'} each row is" unless @mapping.value?(@key)

      report = { "rows" => @table.rows.size, "added" => 0, "changed" => 0, "unchanged" => 0, "drafts" => 0, "refused" => 0, "changes" => [], "problems" => [] }
      seen = Set.new
      @table.rows.each_with_index do |row, index|
        number = index + 2
        outcome, title, detail = ActiveRecord::Base.transaction(requires_new: true) do
          row_outcome(row, seen).tap { raise ActiveRecord::Rollback unless apply }
        end || @last
        report[outcome] += 1
        report["drafts"] += 1 if outcome == "changed" && detail[:draft]
        report["changes"] << { "row" => number, "title" => title, "new" => outcome == "added", "fields" => detail[:fields] } if %w[added changed].include?(outcome) && report["changes"].size < SHOWN
      rescue Refused => refusal
        report["refused"] += 1
        report["problems"] << { "row" => number, "title" => title_of(row), "message" => refusal.message } if report["problems"].size < SHOWN
      end
      report
    end

    def row_outcome(row, seen)
      record = find(row)
      raise Refused, "An earlier row is the same #{entries? ? 'entry' : 'term'}." if record && !seen.add?(record.id)

      @last = record ? change(record, row) : add(row)
    end

    def find(row)
      wanted = @cells.text(row, @key)
      if wanted.blank?
        return if @key == ID

        raise Refused, "It has nothing in the column that says which #{entries? ? 'entry' : 'term'} it is."
      end
      found = existing[wanted] || []
      raise Refused, "#{found.size} have “#{wanted}”, so it isn't clear which one this is." if found.many?
      raise Refused, "There is no #{entries? ? 'entry' : 'term'} here with the ID #{wanted}." if found.empty? && @key == ID

      found.first && model.find(found.first)
    end

    def existing
      @existing ||= begin
        scope = model.kept.where(entries? ? { collection: @item.handle } : { taxonomy: @item.handle })
        scope = scope.where(locale: @locale) unless @key == ID
        scope.find_each.each_with_object({}) do |record, found|
          value = @key == ID ? record.id : record.snapshot[@key]
          (found[value.to_s.strip] ||= []) << record.id if value.present?
        end
      end
    end

    def change(record, row)
      stored = record.try(:draft)&.data || record.snapshot
      attrs = attributes(record, row).reject { |handle, value| same?(record, handle, value, stored[handle]) }
      return [ "unchanged", record.title, {} ] if attrs.empty?

      draft = entries? && record.live?
      save(record, :save, attrs)
      [ "changed", record.title, { fields: labels(attrs), draft: } ]
    end

    def add(row)
      raise Refused, "Your role doesn't include creating these." unless Access.can?(@user, @listing.ability("create"))

      record = model.new(entries? ? { collection: @item.handle, locale: @locale } : { taxonomy: @item.handle, locale: @locale })
      record.blueprint = Array(@item["blueprints"]).first
      attrs = attributes(record, row).compact
      raise Refused, "It has no title." if attrs["title"].blank?

      save(record, :create, attrs)
      [ "added", attrs["title"], { fields: labels(attrs) } ]
    end

    def attributes(record, row)
      fields = record.blueprint_fields
      @mapping.values.without(ID).each_with_object({}) do |handle, attrs|
        text = @cells.text(row, handle)
        exported = @listing.export_cell(record, handle).to_s.strip if record.persisted?
        next if record.persisted? && Cells.same_text?(text, exported)

        column = @columns[handle]
        if column.field && !own?(handle) && !fields.has?(handle)
          next if text.blank?

          raise Refused, "#{column.label}: this #{entries? ? 'entry' : 'term'} doesn't have that field."
        end
        attrs[handle] = @cells.value(column, text, exported:)
      end
    end

    def own?(handle) = %w[title slug published_at unpublish_at].include?(handle)

    def same?(record, handle, value, stored)
      field = record.blueprint_fields.get(handle)
      return value.to_s == stored.to_s if field.nil?

      field.fieldtype.process(value).presence == stored.presence
    end

    def save(record, action, attrs)
      result = Lifecycle.call(record, action, attrs, actor: @user)
      raise Refused, result.errors.values.flatten.first unless result.ok?
      raise Refused, "#{labels(result.ignored.index_with(nil)).to_sentence} can't be changed here." if result.ignored.any?
    end

    def labels(attrs) = attrs.keys.map { |handle| @columns[handle]&.label || handle }

    def title_of(row) = @cells.text(row, "title").presence
  end
end
