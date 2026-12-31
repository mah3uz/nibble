module Nibble
  # The picture a set shows in the block picker, kept beside the theme's files or in site/ for a site's own sets.
  module SetPreviews
    TYPES = { ".png" => "image/png", ".jpg" => "image/jpeg", ".jpeg" => "image/jpeg", ".webp" => "image/webp", ".avif" => "image/avif",
              ".gif" => "image/gif", ".svg" => "image/svg+xml" }.freeze

    class << self
      def url(path)
        file = file(path) or return

        "/cp/set-previews/#{path.split('/').map { |part| ERB::Util.url_encode(part) }.join('/')}?v=#{file.mtime.to_i}"
      end

      def file(path, config: Nibble.config)
        return unless path.is_a?(String) && TYPES.key?(File.extname(path).downcase)

        roots(config).each do |root|
          file = root.join(path).cleanpath
          return file if file.to_s.start_with?("#{root}/") && file.file?
        end
        nil
      end

      def type(file) = TYPES.fetch(file.extname.downcase)

      private

      def roots(config) = [ config.theme_path, Nibble.site_root ].compact.map(&:cleanpath)
    end
  end
end
