module Nibble
  # An address on this site, written as a path or in full, with its live address too. Nil for other sites, email and phone.
  module LocalUrl
    module_function

    def parse(href)
      return unless href.match?(%r{\A(?:https?://|/|#)}i) && !href.start_with?("//")

      uri = URI.parse(href)
      uri if uri.host.nil? || Nibble.config.hosts.include?(uri.host.downcase)
    rescue URI::InvalidURIError
      nil
    end
  end
end
