module Nibble
  module Drift
    Issue = Data.define(:source, :message, :level) do
      def initialize(source:, message:, level: :error) = super
    end

    HINT = "add a migration in site/schema/migrations, or run nibble:check --allow-data-loss".freeze
    DRAFT_COLUMNS = %w[title slug parent_id position published_at unpublish_at template blueprint locale status author_id].freeze

    module_function

    def issues(schema: Nibble.schema, migrations: ContentMigrations.pending)
      covered = Coverage.new(migrations)
      scan = Scan.new(schema)
      snapshot = Records::SchemaSnapshot.latest&.types.to_h
      [
        *scan.orphaned_parents.filter_map { |kind, handle, count| removed_parent(kind, handle, count) unless covered.parent?(kind, handle) },
        *scan.orphaned_blueprints.filter_map { |scope, blueprint, count| removed_blueprint(scope, blueprint, count) unless covered.blueprint?(scope, blueprint) },
        *scan.stranded.filter_map { |(scope, field), count| removed_field(scope, field, count) unless covered.field?(scope, field) },
        *scan.orphaned_blocks.map { |handle, count| removed_kind(handle, count) },
        *scan.stranded_sets.map { |(scope, field, set), count| removed_set(scope, field, set, count) },
        *changed_types(scan, snapshot, covered)
      ]
    end

    def record_snapshot!(schema: Nibble.schema)
      types = Scan.new(schema).types
      digest = Digest::SHA256.hexdigest(types.to_json)
      return false if Records::SchemaSnapshot.latest&.digest == digest

      Records::SchemaSnapshot.create!(digest:, types:, created_at: Time.current)
    end

    def field_types(schema: Nibble.schema) = Scan.new(schema, scan: false).types

    def scope_of(args)
      return "collections/#{args['collection']}" if args["collection"]
      return "globals/#{args['global']}" if args["global"]

      "taxonomies/#{args['taxonomy']}"
    end

    def removed_parent(kind, handle, count)
      noun = kind == "globals" ? "global set" : kind.singularize
      operation = Coverage::PARENTS[kind]
      Issue.new(source: "#{kind}/#{handle}", message: "#{noun} '#{handle}' was removed and #{count} #{'record'.pluralize(count)} still belong to it; " \
                                                      "add a rename_#{operation} or delete_#{operation} migration in site/schema/migrations")
    end

    def removed_blueprint(scope, blueprint, count)
      Issue.new(source: scope, message: "blueprint '#{blueprint}' was removed and #{count} #{'record'.pluralize(count)} still use it; #{HINT}")
    end

    def removed_field(scope, field, count)
      Issue.new(source: scope, message: "#{field} was removed and #{count} #{'record'.pluralize(count)} still hold it; #{HINT}")
    end

    def removed_set(scope, field, set, count)
      Issue.new(source: scope, message: "set '#{set}' of #{field} was removed and #{count} #{'block'.pluralize(count)} still hold it; keep the set, or move those blocks first", level: :warning)
    end

    def removed_kind(handle, count)
      Issue.new(source: "library/#{handle}", message: "#{count} shared #{'block'.pluralize(count)} #{count == 1 ? 'belongs' : 'belong'} to the set '#{handle}', which no longer has library: true, " \
                                                      "so pages leave #{count == 1 ? 'it' : 'them'} out", level: :warning)
    end

    def changed_types(scan, snapshot, covered)
      scan.types.flat_map do |scope, fields|
        fields.filter_map do |field, type|
          before = snapshot.dig(scope, field)
          next if before.nil? || before == type || covered.field?(scope, field)

          count = scan.held.fetch([ scope, field ], 0)
          next if count.zero?

          Issue.new(source: scope, message: "#{field} changed from #{before} to #{type} and #{count} #{'record'.pluralize(count)} hold a value; #{HINT}")
        end
      end
    end

    class Coverage
      PARENTS = { "collections" => "collection", "taxonomies" => "taxonomy", "globals" => "global", "navigation" => "navigation" }.freeze

      def initialize(migrations)
        @operations = migrations.flat_map(&:operations).map { |operation| [ operation.keys.first.to_s, operation.values.first.to_h.stringify_keys ] }
      end

      def field?(scope, field)
        @operations.any? do |name, args|
          args = args["from"].to_h.stringify_keys if name == "move_field"
          next false unless scope == Drift.scope_of(args)

          (name == "rename_field" && args["from"] == field) ||
            (name == "move_to_taxonomy" && [ args["field"], args["to"] || args["taxonomy"] ].include?(field)) ||
            (%w[move_field remove_field].include?(name) && args["field"] == field)
        end || (scope.start_with?("collections/") && parent?("taxonomies", field))
      end

      def blueprint?(scope, blueprint)
        @operations.any? { |name, args| name == "change_blueprint" && scope == Drift.scope_of(args) && args["from"] == blueprint }
      end

      # The operations that exist to empty a collection, global set or navigation of its records, so a migration
      # written to answer this very issue is not reported as the reason a site cannot boot.
      def parent?(kind, handle)
        noun = PARENTS[kind] or return false

        @operations.any? do |name, args|
          (name == "delete_#{noun}" && args[noun] == handle) || (name == "rename_#{noun}" && args["from"] == handle)
        end
      end
    end

    class Scan
      attr_reader :stranded, :stranded_sets, :held, :orphaned_parents, :orphaned_blueprints

      def initialize(schema, scan: true)
        @schema = schema
        @stranded = Hash.new(0)
        @held = Hash.new(0)
        @stranded_sets = Hash.new(0)
        @sets = {}
        @orphaned_parents = []
        @orphaned_blueprints = []
        run if scan
      end

      def types
        @types ||= (scopes("collections") + scopes("taxonomies") + globals).to_h do |scope, blueprints|
          [ scope, blueprints.values.reduce({}) { |merged, fields| fields.merge(merged) } ]
        end
      end

      def orphaned_blocks = Records::LibraryBlock.kept.group(:set_handle).count.except(*Library.kinds(schema: @schema).keys)

      private

      def run
        { "collections" => [ Records::Entry, :collection ], "taxonomies" => [ Records::Term, :taxonomy ] }.each do |kind, (model, column)|
          # A folder is the collection's content, so rows left from before it became one are read by nothing.
          from_files, from_rows = @schema.all(kind).partition { |item| item["files"].present? }
          known = from_rows.to_h { |item| [ item.handle, fields_by_blueprint(item, kind) ] }
          count_orphans(kind, model.group(column).count.except(*from_files.map(&:handle)), known)
          scan_rows(kind, model.where(column => known.keys).in_batches, column, known)
        end
        scan_globals
        scan_drafts
      end

      def scan_rows(kind, batches, column, known)
        missing = Hash.new(0)
        batches.each do |batch|
          batch.pluck(column, :blueprint, :data).each do |handle, blueprint, data|
            fields = known.dig(handle, blueprint)
            next missing[[ "#{kind}/#{handle}", blueprint ]] += 1 unless fields

            tally("#{kind}/#{handle}", fields, data)
          end
        end
        missing.each { |(scope, blueprint), count| @orphaned_blueprints << [ scope, blueprint, count ] }
      end

      def scan_globals
        known = @schema.globals.to_h { |item| [ item.handle, item ] }
        count_orphans("globals", Records::GlobalSet.group(:handle).count, known)
        Records::GlobalSet.where(handle: known.keys).find_each do |global|
          note_sets("globals/#{global.handle}", global.blueprint_fields)
          tally("globals/#{global.handle}", global.blueprint_fields.all.transform_values(&:type), global.data)
        end
      end

      def scan_drafts
        Records::Draft.includes(:record).find_each do |draft|
          record = draft.record or next
          next if record.is_a?(Records::LibraryBlock)

          scope = record.respond_to?(:collection) ? "collections/#{record.collection}" : "taxonomies/#{record.taxonomy}"
          fields = types.dig(scope) or next
          tally(scope, fields, draft.data.to_h.except(*DRAFT_COLUMNS), count_held: false)
        end
      end

      def tally(scope, fields, data, count_held: true)
        data.to_h.each do |key, value|
          next if value.nil?

          if fields.key?(key)
            @held[[ scope, key ]] += 1 if count_held
            tally_sets(scope, key, value)
          else
            @stranded[[ scope, key ]] += 1
          end
        end
      end

      def tally_sets(scope, key, value)
        known = @sets[[ scope, key ]]
        return unless known && value.is_a?(Array)

        value.each do |row|
          type = row["type"] if row.is_a?(Hash)
          @stranded_sets[[ scope, key, type ]] += 1 if type && !known.include?(type)
        end
      end

      def note_sets(scope, fields)
        fields.all.each do |handle, field|
          fieldtype = field.fieldtype
          (@sets[[ scope, handle ]] ||= Set.new).merge(fieldtype.sets_config.keys) if fieldtype.respond_to?(:sets?) && fieldtype.sets?
        end
      end

      def count_orphans(kind, counts, known)
        counts.each { |handle, count| @orphaned_parents << [ kind, handle, count ] unless known.key?(handle) }
      end

      def scopes(kind) = @schema.all(kind).map { |item| [ "#{kind}/#{item.handle}", fields_by_blueprint(item, kind) ] }

      def globals
        @schema.globals.map do |item|
          record = Records::GlobalSet.new(handle: item.handle, locale: Nibble.config.default_locale.code)
          [ "globals/#{item.handle}", { "default" => record.blueprint_fields.all.transform_values(&:type) } ]
        end
      end

      def fields_by_blueprint(item, kind)
        @schema.blueprints_for(item).to_h do |blueprint|
          fields = Blueprint.new(blueprint, schema: @schema).fields
          note_sets("#{kind}/#{item.handle}", fields)
          beside = kind == "collections" ? Records::Entry.beside_blueprint(item, fields.handles, schema: @schema) : []
          types = fields.all.transform_values(&:type)
          [ blueprint.handle, types.merge(beside.to_h { |field| [ field["handle"], field.dig("field", "type") ] }) ]
        end
      end
    end
  end
end
