module Nibble
  module ContentMigrations
    # Turns blocks written out the same on several pages into one shared block those pages show.
    class ShareIdentical
      Group = Struct.new(:row, :places, :block, :page)

      TOKEN = /\{[^{}\s]+\}/

      attr_reader :refused

      def initialize(args)
        @kind = Nibble::Library.find(args["set"])
        @name = args["name"].presence
        @name_from = args["name_from"].presence
        @field = args["field"]
        @groups = Hash.new { |groups, key| groups[key] = Group.new(nil, Set.new) }
        @refused = []
      end

      def self.problem(args)
        return "needs the set whose copies to share" if args["set"].blank?
        kind = Nibble::Library.find(args["set"]) or return "'#{args['set']}' isn't a set with library: true"
        return "takes name or name_from, not both" if args["name"].present? && args["name_from"].present?
        return "name_from: '#{args['name_from']}' isn't a text field of #{args['set']}" if args["name_from"].present? && !words(kind).key?(args["name_from"])

        "no collection '#{args['collection']}'" if args["collection"].present? && !Nibble.schema.collection(args["collection"])
      end

      def self.words(kind) = Fields.new(kind.config["fields"], schema: Nibble.schema, source: kind.path).all.select { |_, field| %w[text textarea].include?(field.type) }

      def read(record)
        Progress.tick
        [ record.data, record.draft&.data ].compact.each do |values|
          each_copy(record, values) do |row, group|
            group.row ||= row
            group.page ||= record.respond_to?(:title) ? record.title : record.item["title"]
            group.places << [ record.record_type, record.id, row["id"] ]
            nil
          end
        end
      end

      def share!
        Records::LibraryBlock.live.where(set_handle: @kind.handle).order(:id).each do |block|
          key = [ block.locale, Copies.content(@kind, block.data.to_h) ]
          @groups[key].block ||= block if @groups.key?(key)
        end
        @groups.each { |(locale, _), group| group.block ||= create(group, locale) if group.places.many? }
      end

      def rows(record, values)
        each_copy(record, values) { |row, group| Copies.point(@kind, row, group.block.id) if group.block }
      end

      def shared = @groups.values.filter_map(&:block).uniq.size

      private

      Copies = Nibble::Library::Copies

      def each_copy(record, values)
        fields = @field ? record.blueprint_fields.only([ @field ]) : record.blueprint_fields
        Nibble::Library::Rows.map(fields, values) do |row, config|
          yield row, @groups[[ record.locale, Copies.content(@kind, row) ]] if Copies.copy?(@kind, row, config)
        end
      end

      def create(group, locale)
        block = Records::LibraryBlock.new(set_handle: @kind.handle, locale:)
        content = group.row.except("id", "type", "enabled", *@kind.own)
        name = name(content, group.page)
        Records::LibraryBlock.transaction(requires_new: true) do
          [ [ :create, content.merge(Nibble::Library::NAME => name) ], [ :publish, {} ] ].each do |action, attrs|
            result = Lifecycle.call(block, action, attrs, actor: Principal.system, mode: :import)
            next if result.ok?

            @refused << "#{name} (#{result.errors.map { |field, messages| "#{field}: #{Array(messages).join(' ')}" }.join('; ')})"
            block = nil
            raise ActiveRecord::Rollback
          end
        end
        used << block.title if block
        block
      end

      # Two blocks can start with the same words, and the page one came from says more than a number.
      def name(content, page)
        base = @name || first_words(content) || @kind.title
        [ base, "#{base} (#{page.to_s.truncate(40)})", *(2..used.size + 2).map { |number| "#{base} (#{number})" } ].find { |candidate| used.exclude?(candidate) }
      end

      def first_words(content)
        fields = self.class.words(@kind).keys
        [ @name_from, *fields ].compact.uniq.filter_map { |handle| content[handle].to_s.gsub(TOKEN, " ").squish.gsub(/ (?=[,.;:!?])/, "").truncate(60).presence }.find { |words| words.match?(/[[:alnum:]]/) }
      end

      def used = @used ||= Records::LibraryBlock.kept.where(set_handle: @kind.handle).pluck(:title)
    end
  end
end
