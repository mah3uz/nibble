module Nibble
  module Cp
    class NotAuthorized < StandardError; end

    class BaseController < Nibble::ApplicationController
      include Nibble::NamesSite

      inertia_config(layout: "nibble/cp")
      rescue_from NotAuthorized, with: :deny_access
      rescue_from ActiveRecord::RecordNotFound, with: :render_not_found

      before_action { Nibble::Current.ip = request.remote_ip }
      before_action :require_two_factor_enrolment

      inertia_share cp: -> {
        {
          user: Nibble::Current.user&.slice(:id, :name, :email_address)&.merge(role: Nibble::Current.user.roles.map(&:title).to_sentence.presence),
          abilities: Nibble::Access.abilities(Nibble::Current.user),
          collections: Nibble.schema.collections.map { |item| collection_share(item) },
          nav: Nibble::Cp::Navigation.for(Nibble::Current.user),
          hidden_nav: Nibble::Cp::Navigation.hidden(Nibble::Current.user),
          preferences: Nibble::UserPreferences.all(Nibble::Current.user),
          locales: Nibble.config.locales.map { |locale| { code: locale.code, default: locale.default } },
          format_locale: format_locale,
          time_zone: Time.zone.tzinfo.name,
          library: library_share,
          facts: Nibble::Facts.choices,
          panel: request.headers["Sec-Fetch-Dest"] == "iframe",
          site_url: Nibble.config.url,
          session: { lifetime: Nibble.config.session_idle.to_i, remaining: Nibble::Current.session&.remaining },
          flash: flash.to_hash.slice("notice", "alert")
        }
      }

      private

      def format_locale
        browser = accepted_languages
        return browser.first || "en" unless Nibble.config.locales_declared?

        site = Nibble.config.default_locale.code
        return site if site.include?("-")

        browser.find { |tag| tag.split("-").first.casecmp?(site) && tag.include?("-") } || site
      end

      def accepted_languages
        request.headers["Accept-Language"].to_s.split(",").filter_map do |part|
          tag = part.split(";").first.to_s.strip
          tag if tag.match?(/\A[A-Za-z0-9]+(-[A-Za-z0-9]+)*\z/)
        end
      end

      def require_two_factor_enrolment
        return unless Nibble::Current.user&.requires_two_factor? && !Nibble::Current.user.two_factor?
        return if request.path.start_with?("/cp/account")

        redirect_to edit_cp_account_path, alert: "Your role asks for two-factor authentication. Set it up to carry on."
      end

      def library_share
        return unless Nibble::Library.any?

        %w[view edit publish].index_with { |action| Nibble::Access.can?(Nibble::Current.user, "library.#{action}") }
      end

      def collection_share(item)
        create = Nibble::Access.can?(Nibble::Current.user, "entries.#{item.handle}.create")
        { handle: item.handle, title: item["title"],
          create: create ? { label: "New #{item['title'].to_s.singularize.downcase}", url: "/cp/collections/#{item.handle}/entries/new" } : nil }
      end

      # A new record's form starts from its fields' defaults, as the record does when it's created.
      def form_fields(fields, record, values) = record.new_record? ? fields.with_defaults(values) : fields.add_values(values)

      def authorize!(ability, record = nil)
        raise NotAuthorized unless Nibble::Access.can?(Nibble::Current.user, ability, record)
      end

      def deny_access
        request.format.json? ? head(:forbidden) : render(inertia: "cp/errors/Forbidden", status: :forbidden)
      end

      def render_not_found
        request.format.json? ? head(:not_found) : render(inertia: "cp/errors/NotFound", status: :not_found)
      end
    end
  end
end
