module Nibble
  VERSION = "0.27.2".freeze
  # Where releases come from.
  REPOSITORY = "https://github.com/mah3uz/nibble.git".freeze
  CHANGELOGS_FEED = "https://nibble.ink/api/v1/changelogs".freeze
  SCHEMA_FORMAT = 1
  THEME_API_VERSION = 1
  CONTENT_FORMAT_VERSION = 1
  MANAGEMENT_API_VERSION = 2
  DEFAULT_THEME = "crumbs".freeze
  # A theme is layouts, views and schema; content is a site's own. This is the installer's to offer, not a theme's to carry.
  STARTER_CONTENT = Pathname(__dir__).parent.join("starter_content").freeze

  class << self
    def config
      @config ||= Config.new(config_values)
    end

    attr_writer :config

    def schema
      if Rails.application.config.enable_reloading && !Current.schema_checked
        Current.schema_checked = true
        schema_reloader.execute_if_updated
      end
      @schema ||= Schema.load(config)
    end

    # The index is read against the schema, so it cannot outlive one.
    def reset_schema!
      @schema = nil
      Files.reset!
    end

    # Only development calls this, from the watcher and as a server starts: the types follow the schema and the theme
    # without anyone running a command.
    def schema_changed!
      reset_schema!
      TypeGenerator.write!
    rescue Error
      nil
    end

    def build_theme = config.theme

    # A missing manifest entry still raises: the wrong CSS is worse than none.
    def theme_stylesheet
      return nil unless config.theme_path&.join("styles", "theme.css")&.file?

      "/#{config.theme_path.relative_path_from(Rails.root)}/styles/theme.css"
    end

    def site_url = ENV["SITE_URL"].presence || "http://localhost:#{ENV.fetch("PORT", 3100)}"

    def site_name
      Records::GlobalSet.find_by(handle: "site", locale: config.default_locale.code)&.values&.dig("name").presence || config.hosts.first || "Nibble"
    end

    def url_options
      uri = URI(config.url.to_s)
      { protocol: uri.scheme, host: uri.host, port: (uri.port unless uri.port == uri.default_port) }.compact
    end

    def config_file = Rails.root.join("config/nibble.yml")

    def config_values
      values = config_file.exist? ? Rails.application.config_for(:nibble).to_h.deep_stringify_keys : {}
      # One settings file serves every environment, so the environment decides the theme and the URL.
      values["theme"] = ENV["NIBBLE_THEME"].presence || values["theme"].presence || DEFAULT_THEME
      values["url"] = ENV["SITE_URL"].presence || values["url"].presence || site_url
      values["production_url"] = Rails.application.config_for(:nibble, env: "production").to_h.stringify_keys["url"] if config_file.exist?
      values
    end

    def boot!
      Events.reset!
      Lifecycle.reset_guards!
      Events.subscribe("record.*", Subscribers::Relations)
      Events.subscribe("record.*", Subscribers::Uris)
      Events.subscribe("record.*", Subscribers::Audit)
      Events.subscribe("workflow.*", Subscribers::Audit)
      Events.subscribe("workflow.*", Subscribers::Notifications, async: true)
      Events.subscribe("record.*", Subscribers::PageCache, async: true)
      Events.subscribe("record.*", Subscribers::Search, async: true)
      Webhooks::PATTERNS.each { |pattern| Events.subscribe(pattern, Subscribers::Webhooks, async: true) }

      entries = Records::Resolver.new(Records::Entry, scope_key: "collections", scope_column: :collection)
      terms = Records::Resolver.new(Records::Term, scope_key: "taxonomies", scope_column: :taxonomy)
      Resolvers.register("entry", entries)
      Resolvers.register("term", terms)
      Resolvers.register("block", Records::LibraryResolver.new)
      Resolvers.register("asset", Records::AssetResolver.new)
      LinkTypes.register("entry", title: "Entry", resolver: entries)
      LinkTypes.register("term", title: "Term", resolver: terms)
      Validation.register("analytics_snippet") { |value, **| Analytics.snippet_problem(value) }
    end

    def core_root = Engine.root
    def core_schema_path = core_root.join("core_schema")
    def site_root = Rails.root.join("site")
    def site_schema_path = site_root.join("schema")
    def content_path = site_root.join("content")
    def themes_path = site_root.join("themes")

    # A site's own theme first, then one that ships with Nibble.
    def theme_path(name, site: themes_path) = [ site, core_root.join("themes") ].map { |dir| dir.join(name) }.find(&:directory?) || site.join(name)

    private

    def schema_reloader
      @schema_reloader ||= begin
        dirs = [ core_schema_path, site_schema_path, themes_path, core_root.join("themes") ].to_h { |dir| [ dir.to_s, [ "yml" ] ] }
        ActiveSupport::FileUpdateChecker.new([], dirs) { schema_changed! }
      end
    end
  end
end

require_relative "nibble/engine"
