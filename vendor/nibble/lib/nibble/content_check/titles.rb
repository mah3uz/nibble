module Nibble
  class ContentCheck
    # The titles search engines show: ones that name the site twice, are cut short or can't be told apart.
    class Titles
      Page = Data.define(:record, :base, :full, :site_name, :limit)

      def initialize(records)
        @pages = records.filter_map { |record, fields| page(record, fields) }
      end

      def problems
        same = @pages.group_by { |page| [ page.record.locale, page.full.downcase ] }
        @pages.flat_map do |page|
          others = same[[ page.record.locale, page.full.downcase ]] - [ page ]
          [ ("Says “#{page.full}”, which names the site twice." if twice?(page)),
            ("Is #{page.base.length} characters long, and search engines cut it at about #{page.limit}." if page.base.length > page.limit),
            ("Has the same title as #{Cp::Related.title(others.first.record)}#{" and #{others.size - 1} more" if others.many?}." if others.any?) ].compact.map { |message| [ page.record, message ] }
        end
      end

      private

      def page(record, fields)
        field = fields.get("seo")
        seo = field.fieldtype.fill(field.value.to_h)
        return if seo["noindex"] || (seo["title"].blank? && record.title.blank?)

        settings = settings(record.locale)
        Page.new(record:, base: seo["title"].presence || record.title, full: Seo.full_title(record.title, seo, **settings), site_name: settings[:site_name], limit: field.fieldtype.config("title_limit").to_i)
      end

      # A title may well mention the site, so only one that already ends with its name has it added again.
      def twice?(page)
        page.site_name.present? && page.full != page.base && page.base.match?(/(?<![[:alnum:]])#{Regexp.escape(page.site_name)}\W*\z/i) && page.full.downcase.scan(page.site_name.downcase).many?
      end

      def settings(locale)
        (@settings ||= {})[locale] ||= Records::GlobalSet.where(handle: %w[seo site], locale:).index_by(&:handle)
          .then { |sets| { template: sets["seo"]&.data.to_h["title_template"], site_name: sets["site"]&.data.to_h["name"].presence } }
      end
    end
  end
end
