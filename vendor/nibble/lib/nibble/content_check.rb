module Nibble
  # What an editor would want to tidy up in what visitors see now: links that lead nowhere, pictures with no
  # description and pages search engines can't describe.
  class ContentCheck
    KINDS = %w[link section fact picture title description].freeze
    STALE_AFTER = 1.day
    RUN_LIMIT = 30.minutes
    KEY = "nibble/content_check/3".freeze
    RUNNING_KEY = "nibble/content_check/running".freeze
    NAMED = 3

    class << self
      def last = Rails.cache.read(KEY)
      def running? = Rails.cache.exist?(RUNNING_KEY)
      def stale? = last.nil? || last["at"] < [ STALE_AFTER.ago, mended_at ].compact.max

      # A redirect added or links replaced since the last check may have put right what it found.
      def mended_at = [ Records::Redirect.maximum(:created_at), Records::TextReplacement.maximum(:updated_at) ].compact.max

      def start
        Jobs::CheckContent.perform_later if Rails.cache.write(RUNNING_KEY, true, unless_exist: true, expires_in: RUN_LIMIT)
      end

      def run!
        at = Time.current
        Rails.cache.write(KEY, { "at" => at, "findings" => new.findings })
      ensure
        Rails.cache.delete(RUNNING_KEY)
      end

      def for?(user) = sources(user).any?

      def visible_to(user, findings)
        allowed = Hash.new { |known, ability| known[ability] = Access.can?(user, ability) }
        findings.select { |finding| allowed[finding["ability"]] }
      end

      # One row per problem: links to the same address are one, however many places have them.
      def problems(findings)
        findings.group_by { |finding| finding["target"] || finding }.values.map do |same|
          first = same.first
          { "message" => first["message"], "places" => same.map { |finding| finding.slice("title", "field", "url") }.uniq,
            "find" => (first["target"] if same.any? { |finding| finding["replaceable"] }),
            "redirect" => (first["target"] if first["kind"] == "link" && first["target"].to_s.start_with?("/")) }
        end
      end

      private

      def sources(user)
        schema = Nibble.schema
        schema.collections.select { |item| Access.matches?(Access.abilities(user), "entries.#{item.handle}.edit") } +
          schema.globals.select { |item| Access.can?(user, "globals.#{item.handle}.edit") }
      end
    end

    def initialize(pages: Pages.new)
      @links = Links.new(pages:)
    end

    def findings
      pictures = Hash.new { |found, id| found[id] = [] }
      described = []
      found = []
      each_record do |record, fields|
        described << [ record, fields ] if record.try(:uri).present? && fields.has?("seo")
        fields.each do |field|
          field.fieldtype.links(field.value).uniq.each { |href| add_link(found, record, field.display, href) }
          field.fieldtype.pictures(field.value).each { |id, alt| pictures[id.to_i] << title(record) if alt.blank? }
          Facts.unknown(field.value).each { |name| found << finding("fact", record, field.display, "Names #{name}, which isn't a setting that can be inserted, so it shows as written.", target: name) }
        end
      end
      each_menu { |tree, label, href| add_link(found, tree, label, href) }
      found + undescribed_pictures(pictures) + Titles.new(described).problems.map { |record, message| finding("title", record, "Search title", message) } + undescribed_pages(described)
    end

    private

    def each_record
      [ Records::Entry.live, Records::Term.kept, Records::LibraryBlock.live, Records::GlobalSet.all ].each do |scope|
        scope.find_each do |record|
          next if record.is_a?(Records::GlobalSet) && record.item.nil?

          yield record, record.blueprint_fields.add_values(record.values)
        rescue SchemaError
          next
        end
      end
    end

    def each_menu
      Records::NavigationTree.find_each do |tree|
        next unless tree.item

        tree.each_link { |node, href| yield tree, node["title"].presence || "Menu item", href }
      end
    end

    def add_link(found, record, field, href)
      kind, message, target = @links.problem(href, from: record.try(:uri))
      found << finding(kind, record, field, message, target:, replaceable: !record.is_a?(Records::NavigationTree) && !href.start_with?("#")) if kind
    end

    def undescribed_pictures(pictures)
      Records::Asset.kept.where(id: pictures.keys, kind: "image").where(alt: [ nil, "" ]).order(:filename).map do |asset|
        places = pictures[asset.id].uniq
        named = places.first(NAMED)
        rest = places.size - named.size
        { "kind" => "picture", "title" => asset.display_title, "field" => "Alt text", "url" => "/cp/media?#{{ folder: asset.folder.presence, asset: asset.id }.compact.to_query}",
          "ability" => "assets.edit", "message" => "Shown on #{[ *named, *("#{rest} more" if rest.positive?) ].to_sentence} with no description for people who can't see it." }
      end
    end

    def undescribed_pages(records)
      own = records.filter_map do |record, fields|
        seo = fields.get("seo").value.to_h
        next if seo["noindex"]

        [ record, seo["description"].presence || record.values["excerpt"].then { |text| text if text.is_a?(String) }.presence ]
      end
      shared = own.group_by { |record, text| [ record.locale, text ] }
      own.filter_map do |record, text|
        next finding("description", record, "Description", "Has no description, so search engines choose one from the page.") unless text

        others = shared[[ record.locale, text ]].map(&:first) - [ record ]
        finding("description", record, "Description", "Has the same description as #{title(others.first)}#{" and #{others.size - 1} more" if others.many?}.") if others.any?
      end
    end

    def finding(kind, record, field, message, **more)
      { "kind" => kind, "title" => title(record), "field" => field, "message" => message, "url" => Cp::Related.edit_url(record), "ability" => ability(record), **more.stringify_keys }
    end

    def title(record)
      return record.item["title"] unless record.respond_to?(:title)

      record.title.presence || untitled(record)
    end

    # Reviews and social posts often have no title, so their first words tell them apart.
    def untitled(record)
      item = record.is_a?(Records::Entry) ? record.collection_item : record.taxonomy_item
      words = record.blueprint_fields.all.values.lazy.select { |field| %w[text textarea].include?(field.type) }
        .filter_map { |field| record.values[field.handle].to_s.squish.presence }.first
      [ "Untitled #{item["title"].to_s.singularize.downcase}", ("“#{words.truncate(40)}”" if words) ].compact.join(" ")
    end

    def ability(record)
      case record
      when Records::Entry then "entries.#{record.collection}.view"
      when Records::Term then "terms.#{record.taxonomy}.view"
      when Records::LibraryBlock then "library.view"
      when Records::GlobalSet then "globals.#{record.handle}.edit"
      when Records::NavigationTree then "navigation.#{record.handle}.edit"
      end
    end
  end
end
