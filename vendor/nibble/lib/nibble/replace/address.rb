module Nibble
  class Replace
    # A link to look for. One to a page here is found however it was written: in full, with a slash at the end or to one of its sections.
    class Address
      def initialize(find)
        @find = find.to_s.strip
        @local = LocalUrl.parse(@find)
        @local = nil if @local&.path.blank?
      end

      def match?(href)
        href = href.strip
        return href == @find unless @local

        uri = LocalUrl.parse(href)
        uri.present? && uri.path.present? && page(uri) == page(@local) && [ :query, :fragment ].all? { |part| @local.public_send(part).nil? || @local.public_send(part) == uri.public_send(part) }
      end

      # The new link keeps the section and query the old one had, unless either was part of what was asked for.
      def replace(href, with)
        uri = LocalUrl.parse(href.strip) if @local && @local.query.nil? && @local.fragment.nil? && !with.match?(/[?#]|\A(?!https?:|\/)/i)
        [ with, *("?#{uri.query}" if uri&.query), *("##{uri.fragment}" if uri&.fragment) ].join
      end

      # Text every match has in it, or nothing when it could be written another way.
      def hint = (@local ? @local.path.chomp("/") : @find).then { |text| text.include?("%") || !text.ascii_only? ? "" : text.downcase }

      private

      def page(uri) = Uris.normalize(CGI.unescape(uri.path))
    end
  end
end
