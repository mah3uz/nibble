module Nibble
  class ContentCheck
    # Whether a link inside the site leads somewhere. Links to other sites, email and phone aren't followed.
    class Links
      def initialize(pages:)
        @pages = pages
        @known = {}
        @host = URI.parse(Nibble.config.url.to_s).host
      end

      # nil, or [ kind, what's wrong ].
      def problem(href, from: nil)
        href = href.to_s.strip
        type, id = LinkTypes.parse(href)
        return missing_record(type, id) if type

        uri = local(href) or return
        path = uri.path.presence || from
        return if path.nil?
        return [ "link", "Links to #{path}, which isn't on the site." ] unless exists?(path)

        section = CGI.unescape(uri.fragment.to_s)
        return if section.empty? || section == "top"

        ids = @pages.ids(path) or return
        [ "section", "Links to the section ##{section} of #{path}, which isn't on that page." ] unless ids.include?(section)
      end

      private

      def local(href)
        return unless href.match?(%r{\A(?:https?://|/|#)}i) && !href.start_with?("//")

        uri = URI.parse(href)
        uri if uri.host.nil? || uri.host == @host
      rescue URI::InvalidURIError
        nil
      end

      def missing_record(type, id)
        return missing_own(type, id) if %w[entry term].include?(type)

        [ "link", "Links to something that no longer exists." ] unless LinkTypes.find(type).resolver.resolve(id)
      end

      def missing_own(type, id)
        model = Records.model(type)
        return if (type == "entry" ? model.live : model.kept).exists?(id:)

        name = model.where(id:).pick(:title)
        [ "link", name ? "Links to “#{name}”, which isn't published." : "Links to something that no longer exists." ]
      end

      def exists?(path)
        @known.fetch(path) do
          clean = CGI.unescape(path)
          normal = Uris.normalize(clean)
          @known[path] = Routing.resolve(normal).present? || Records::Redirect.lookup(clean, normal).present? || own_route?(clean) || public_file?(clean)
        end
      end

      # The last route answers any address, so only another one says the site has something there.
      def own_route?(path)
        Rails.application.routes.recognize_path(path)[:controller] != "site"
      rescue ActionController::RoutingError
        false
      end

      def public_file?(path) = !path.include?("..") && Rails.public_path.join(path.delete_prefix("/")).file?
    end
  end
end
