module Nibble
  # Blocks kept once and shown on many pages. A set joins with `library: true`; `own` names the fields each page keeps for itself.
  module Library
    NAME = "library_name".freeze
    SHARED = "shared".freeze
    WORKFLOWS = %w[simple review].freeze
    NAME_FIELD = { "handle" => NAME, "field" => { "type" => "text", "display" => "Name", "validate" => [ "required" ],
                                                  "instructions" => "What editors look for in the library. Visitors never see it." } }.freeze

    Kind = Data.define(:handle, :config, :source, :path, :item) do
      def initialize(handle:, config:, source:, path:)
        super(handle:, config:, source:, path:, item: Library.blueprint_item(handle, config, path))
      end

      def title = config["display"] || handle.humanize
      def icon = config["icon"]
      def own = Library.own(config)
      def workflow = config["library"].is_a?(Hash) ? config["library"]["workflow"] || "simple" : "simple"
      def shape = config.slice("fields", "own", "library")
    end

    class << self
      def shares?(config) = config.is_a?(Hash) && config["library"].present? && config["fields"].present?
      def own(config) = Array(config["own"]).map(&:to_s)

      def blueprint_item(handle, config, path)
        sections = [ { "fields" => [ NAME_FIELD ] }, { "fields" => config["fields"], "except" => own(config) } ]
        Schema::Item.new(kind: "blueprints", handle:, parent: "library", path:, layer: :site,
          data: { "title" => config["display"] || handle.humanize, "tabs" => { "main" => { "sections" => sections } } }.freeze)
      end

      def kinds(schema: Nibble.schema) = schema.library_kinds
      def find(handle, schema: Nibble.schema) = kinds(schema:)[handle.to_s]
      def any? = kinds.any?

      # Every set that joins, wherever a blueprint, global set or menu offers it, by handle.
      def declared(schema)
        scan(schema).group_by(&:handle)
      end

      def block(id, type)
        found = Resolvers.find("block").record(id)
        found if found&.set_handle == type.to_s && found.kind
      end

      def problems(schema)
        declared(schema).flat_map do |handle, kinds|
          found = kinds.flat_map { |kind| kind_problems(kind, schema).map { |message| [ kind.path, message ] } }
          other = kinds.find { |kind| kind.shape != kinds.first.shape }
          found << [ other.path, "set '#{handle}' has library: true with other fields than in #{kinds.first.path}; a shared block has one shape, so name one of them differently" ] if other
          found.uniq
        end
      end

      private

      def kind_problems(kind, schema)
        library = kind.config["library"]
        handles = Fields.new(kind.config["fields"], schema:, source: kind.path).handles
        problems = []
        unless library == true || (library.is_a?(Hash) && library.keys == %w[workflow] && WORKFLOWS.include?(library["workflow"]))
          problems << "library must be true, false or { workflow: #{WORKFLOWS.join(' or ')} }"
        end
        (kind.own - handles).each { |handle| problems << "own names '#{handle}', which isn't one of its fields" }
        (handles & [ NAME, SHARED ]).each { |handle| problems << "field handle '#{handle}' is reserved for the library" }
        problems.map { |message| "set '#{kind.handle}': #{message}" }
      end

      def scan(schema)
        blueprints = (schema.collections + schema.taxonomies).flat_map { |parent| schema.blueprints_for(parent) }
        sources = blueprints.map { |item| [ item.path, schema.built_blueprint(item).fields ] }
        sources += schema.globals.map { |item| [ item.path, Records::GlobalSet.blueprint_for(item.handle, item, schema:).fields ] }
        sources += schema.navigations.flat_map do |item|
          menu = MenuSchema.new(item, schema:)
          [ menu.item_fields, *menu.kinds.map(&:fields) ].map { |fields| [ item.path, fields ] }
        end
        sources.flat_map { |path, fields| kinds_in(fields, path) }
      end

      def kinds_in(fields, path)
        fields.flat_map do |field|
          fieldtype = field.fieldtype
          sets = fieldtype.respond_to?(:sets_config) ? fieldtype.sets_config : {}
          sets.filter_map { |handle, config| Kind.new(handle:, config:, source: field.handle, path:) if shares?(config) } +
            fieldtype.nested_fields.flat_map { |nested| kinds_in(nested, path) }
        end
      end
    end
  end
end
