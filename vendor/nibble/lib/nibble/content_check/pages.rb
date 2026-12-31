module Nibble
  class ContentCheck
    # The ids on a page as visitors get it, which only its theme knows.
    class Pages
      def initialize(app = Rails.application)
        @app = app
        @ids = {}
      end

      # nil when the page can't be read here, so nothing is said about its sections.
      def ids(path) = @ids.fetch(path) { @ids[path] = read(path) }

      private

      def read(path)
        status, _headers, body = @app.call(Rack::MockRequest.env_for(URI.join(Nibble.config.url.to_s, path).to_s))
        html = +""
        body.each { |part| html << part }
        body.close if body.respond_to?(:close)
        page = Nokogiri::HTML5(html).at_css("[data-server-rendered]") if status == 200
        page&.css("[id], a[name]")&.flat_map { |node| [ node["id"], node["name"] ] }&.compact&.to_set
      rescue StandardError => error
        Rails.error.report(error, handled: true)
        nil
      end
    end
  end
end
