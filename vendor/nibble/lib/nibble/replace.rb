module Nibble
  # Finds words across the site's content and changes the chosen ones, each record saved by its own rules.
  class Replace
    LIMIT = 1000
    OPTIONS = %w[find replace match_case whole_words links].freeze

    class << self
      def sources(user)
        schema = Nibble.schema
        entries = schema.collections.reject { |item| item["files"].present? }.select { |item| Access.can?(user, "entries.#{item.handle}.edit") }
        terms = schema.taxonomies.select { |item| Access.can?(user, "terms.#{item.handle}.edit") }
        rest = []
        rest << [ "library", "Library" ] if Library.any? && Access.can?(user, "library.edit")
        rest << [ "globals", "Site settings" ] if globals(user).any?
        entries.map { |item| [ "collections.#{item.handle}", item["title"] ] } + terms.map { |item| [ "taxonomies.#{item.handle}", item["title"] ] } + rest
      end

      # Why a search can't be carried out as asked, though its matches can be listed.
      def problem(options)
        return unless options["links"]
        return "Say where the links should lead." if options["replace"].blank?

        "Links lead to a page here, starting with /, or to a web, email or phone address." unless SafeUrl.safe?(options["replace"])
      end

      def for?(user) = sources(user).any?

      def globals(user)
        Nibble.schema.globals.map(&:handle).select { |handle| handle != Integrations::HANDLE && Access.can?(user, "globals.#{handle}.edit") }
      end

      # What a change to this record would be made to: the live page and its draft, or only the draft.
      def versions(record, principal)
        return [ record.snapshot ] unless drafts?(record)

        at_once?(record, principal) ? [ record.snapshot, record.draft&.data ].compact : [ record.draft&.data || record.snapshot ]
      end

      def at_once?(record, principal)
        !drafts?(record) || handler(record).at_once?(record, principal)
      end

      private

      def drafts?(record) = handler(record).respond_to?(:at_once?)
      def handler(record) = Lifecycle::HANDLERS.fetch(record.record_type).constantize
    end

    attr_reader :groups, :total

    def initialize(options, sources:, user:)
      @options = options.slice(*OPTIONS)
      @sources = sources
      @principal = Principal.for(user)
      @groups = []
      @total = 0
    end

    def truncated? = total > LIMIT

    def call
      each_record do |record|
        break if truncated?
        next unless mentions?(record) && Policy.denial(@principal, record, "replace_text").nil?

        found = matches(record)
        next if found.empty?

        @total += found.size
        @groups << [ record, found ]
      end
      self
    end

    private

    def matches(record)
      self.class.versions(record, @principal).each_with_index.flat_map do |values, index|
        pass = Pass.new(@options, user: @principal.user)
        pass.call(record.blueprint_fields, values)
        pass.found.map { |match| match.merge("draft" => index.positive?) }
      end.uniq { |match| match["key"] }
    rescue SchemaError
      []
    end

    def each_record(&)
      allowed = self.class.sources(@principal.user).map(&:first)
      ((@sources.presence || allowed) & allowed).each do |source|
        kind, handle = source.split(".", 2)
        scope = case kind
        when "collections" then Records::Entry.kept.where(collection: handle).includes(:draft)
        when "taxonomies" then Records::Term.kept.where(taxonomy: handle)
        when "library" then Records::LibraryBlock.kept.includes(:draft)
        else Records::GlobalSet.where(handle: self.class.globals(@principal.user))
        end
        scope.find_each(&)
      end
    end

    # A cheap look before the fields are read. A word half in bold is in two pieces, so text is joined first.
    def mentions?(record)
      text, rest = +"", +""
      gather([ record.snapshot, record.try(:draft)&.data ], text, rest)
      wanted = @options["links"] ? Address.new(@options["find"]).hint : @options["find"].to_s.downcase
      text.downcase.include?(wanted) || rest.downcase.include?(wanted)
    end

    def gather(value, text, rest)
      case value
      when String then rest << value << "\n"
      when Array then value.each { |item| gather(item, text, rest) }
      when Hash
        text << value["text"] if value["type"] == "text" && value["text"].is_a?(String)
        value.each { |key, item| gather(item, text, rest) unless key == "marks" && !@options["links"] }
      end
    end
  end
end
