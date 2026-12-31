module Nibble
  # An address on this site, written as a path or in full. Nil for other sites, email and phone.
  module LocalUrl
    module_function

    def parse(href)
      return unless href.match?(%r{\A(?:https?://|/|#)}i) && !href.start_with?("//")

      uri = URI.parse(href)
      uri if uri.host.nil? || uri.host == URI.parse(Nibble.config.url.to_s).host
    rescue URI::InvalidURIError
      nil
    end
  end
end
