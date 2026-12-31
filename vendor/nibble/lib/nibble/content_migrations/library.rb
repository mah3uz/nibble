module Nibble
  module ContentMigrations
    # Turns entries a set points at into shared blocks of that set. Each page's row becomes a reference that shows what it showed before.
    class Library
      attr_reader :left

      def initialize(args)
        @collection, @field, @set = args.values_at("collection", "field", "set").map(&:to_s)
        @map = args["map"].to_h.stringify_keys
        @kind = Nibble::Library.find(@set)
        @blocks = {}
        @left = []
      end

      def self.problem(args)
        missing = %w[collection field set].select { |key| args[key].blank? }
        return "needs a collection, the field that points at it and the set that holds the field" if missing.any?

        kind = Nibble::Library.find(args["set"]) or return "'#{args['set']}' isn't a set with library: true"
        return "map must map the collection's fields to the set's" unless args["map"].nil? || args["map"].is_a?(Hash)

        handles = Fields.new(kind.config["fields"], schema: Nibble.schema, source: kind.path).handles
        unknown = args["map"].to_h.values.select { |to| to.is_a?(String) } - handles
        "map names #{unknown.to_sentence}, which #{unknown.one? ? "isn't a field" : "aren't fields"} of #{args['set']}" if unknown.any?
      end

      def rows(fields, values, record)
        Nibble::Library::Rows.map(fields, values) { |row, _| moved(row, record) if row["type"].to_s == @set && row["shared"].blank? }
      end

      private

      def moved(row, record)
        ids = Array.wrap(row[@field]).compact_blank
        return if ids.none?

        entry = Records::Entry.live.find_by(id: ids.first, collection: @collection) if ids.one?
        return row.tap { @left << record } unless entry

        content = from_entry(entry)
        own = row.slice(*@kind.own).reject { |_, value| blank?(value) }
        shared = row.except("id", "type", "enabled", @field, *@kind.own, *filled_by(entry)).merge(content.except(*@kind.own))
        block = block(entry, record.locale, shared)
        row.slice("id", "type", "enabled").merge(content.slice(*@kind.own), own, "shared" => block.id.to_s)
      end

      # The page showed the entry's value even where it was blank, so text left in the row must not come back in its place.
      def filled_by(entry) = [ "title", *entry.blueprint_fields.handles ].filter_map { |from| destination(from) }

      def known = @known ||= Fields.new(@kind.config["fields"], schema: Nibble.schema, source: @kind.path).handles

      def destination(from) = @map.fetch(from) { from if known.include?(from) } || nil

      def from_entry(entry)
        entry.data.to_h.merge("title" => entry.title).except("search").each_with_object({}) do |(from, value), content|
          next if blank?(value) || @map[from] == false

          to = destination(from)
          next content[to] = value if to
          next if from == "title"

          raise Error, "move_to_library: #{@collection}.#{from} has a value and #{@set} has no #{from}; map it to a field of #{@set}, or to false to drop it"
        end
      end

      def blank?(value) = value.nil? || value == "" || value == []

      # Pages that show one entry with different settings of their own around it each keep what they show, as a block each.
      def block(entry, locale, values)
        @blocks[[ entry.id, locale, values.sort.to_json ]] ||= begin
          taken = @blocks.keys.count { |id, code, _| [ id, code ] == [ entry.id, locale ] }
          name = taken.zero? ? entry.title : "#{entry.title} (#{taken + 1})"
          created = Records::LibraryBlock.new(set_handle: @set, locale:)
          save!(created, :create, values.merge(Nibble::Library::NAME => name.presence || @kind.title))
          save!(created, :publish)
        end
      end

      def save!(block, action, attrs = {})
        result = Lifecycle.call(block, action, attrs, actor: Principal.system, mode: :import)
        return result.record if result.ok?

        raise Error, "move_to_library: '#{block.title}' can't be a shared #{@set}: #{result.errors.map { |key, messages| "#{key}: #{Array(messages).join(' ')}" }.join('; ')}"
      end
    end
  end
end
