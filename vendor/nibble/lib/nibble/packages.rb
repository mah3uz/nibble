module Nibble
  module Packages
    RECORD_TYPES = { "collections" => "entry", "taxonomies" => "term", "library" => "block" }.freeze
    NODE_KEYS = %w[kind new_tab hidden show_from show_until].freeze

    Document = Data.define(:kind, :handle, :locale, :key, :data, :file) do
      def slug = key.split("/").last
      def parent_key = key.count("/") > 1 ? key.split("/")[0..-2].join("/") : nil
      def status = data["status"] || "published"
    end

    Report = Data.define(:errors, :created, :updated, :skipped) do
      def ok? = errors.empty?
    end

    class Reader
      KINDS = %w[collections taxonomies library globals navigation].freeze

      attr_reader :errors

      def initialize(root)
        @root = Pathname(root)
        @errors = []
      end

      def documents
        raise Error, "#{@root} isn't a content package directory" unless @root.directory?

        files = Dir.glob("**/*.{yml,yaml,json}", base: @root).sort
        files.filter_map { |relative| document(relative) }
      end

      def redirects = list("redirects")

      def assets = list("assets")

      def asset_file(path)
        folder = @root.join("assets").expand_path
        file = folder.join(path.to_s).expand_path
        file if file.to_s.start_with?("#{folder}/") && file.file?
      end

      def list(name)
        file = %W[#{name}.yml #{name}.json].map { |candidate| @root.join(candidate) }.find(&:file?) or return []
        Array(parse(file))
      end

      private

      def document(relative)
        return if relative.start_with?("redirects.", "assets.", "assets/")

        parts = relative.sub(/\.(ya?ml|json)\z/, "").split("/")
        kind = parts.shift
        return error(relative, "unknown folder '#{kind}' (expected #{KINDS.join(', ')} or redirects.yml)") unless KINDS.include?(kind)

        data = parse(@root.join(relative))
        return error(relative, "must be a map of values") unless data.is_a?(Hash)

        case kind
        when *RECORD_TYPES.keys
          handle, locale, *slugs = parts
          return error(relative, "expected #{kind}/<handle>/<locale>/<slug>") if slugs.empty?

          Document.new(kind:, handle:, locale:, key: [ handle, *slugs ].join("/"), data:, file: relative)
        else
          handle, locale = parts
          return error(relative, "expected #{kind}/<handle>/<locale>") unless locale && parts.size == 2

          Document.new(kind:, handle:, locale:, key: handle, data:, file: relative)
        end
      end

      def parse(path)
        path.extname == ".json" ? JSON.parse(path.read) : YAML.safe_load_file(path, permitted_classes: [ Date, Time ])
      rescue JSON::ParserError, Psych::SyntaxError => e
        error(path.relative_path_from(@root).to_s, "can't be parsed: #{e.message.lines.first.strip}")
        {}
      end

      def error(file, message)
        @errors << "#{file}: #{message}"
        nil
      end
    end

    class References
      def self.asset_location(key)
        folder, filename = File.split(key.to_s)
        [ folder == "." ? "" : folder, filename ]
      end

      def initialize(documents, asset_files: [])
        @asset_files = asset_files.map { |path| clean_location(path) }.to_set
        @package = documents.select { |doc| RECORD_TYPES.key?(doc.kind) }.index_by { |doc| [ RECORD_TYPES[doc.kind], doc.locale, doc.key ] }
        @ids = {}
      end

      def known?(type, locale, key) = @package.key?([ type, locale, key ]) || existing(type, locale, key).present? || packaged_asset?(type, key)

      def packaged_asset?(type, key) = type == "asset" && @asset_files.include?(clean_location(key))

      def record!(document, record) = @ids[[ record.record_type, document.locale, document.key ]] = record.id

      def id(type, locale, key)
        @ids[[ type, locale, key ]] || existing(type, locale, key)&.id
      end

      def existing(type, locale, key)
        handle, *slugs = key.to_s.split("/")
        return nil if slugs.empty? && type != "asset"

        if type == "asset"
          folder, filename = self.class.asset_location(key)
          Records::Asset.kept.find_by(folder:, filename: [ filename, Assets.clean_filename(filename) ].uniq)
        elsif type == "block"
          Records::LibraryBlock.kept.find_by(set_handle: handle, locale:, slug: slugs.join("/"))
        elsif type == "term"
          Records::Term.kept.find_by(taxonomy: handle, locale:, slug: slugs.join("/"))
        else
          slugs.reduce(nil) do |parent, slug|
            found = Records::Entry.kept.find_by(collection: handle, locale:, slug:, parent_id: parent&.id)
            found or break nil
          end
        end
      end

      private

      def clean_location(key)
        folder, filename = self.class.asset_location(key)
        [ folder, Assets.clean_filename(filename) ]
      end
    end

    class Context
      def initialize(references, locale, strict:)
        @references = references
        @locale = locale
        @strict = strict
      end

      def resolve(type, key)
        return key.to_s if key.to_s.match?(/\A\d+\z/)

        id = @references.id(type.to_s, @locale, key)
        raise Error, "unknown #{type} reference '#{key}'" if id.nil? && @strict && !@references.packaged_asset?(type.to_s, key)

        id&.to_s
      end
    end

    class ValidationResolver
      def initialize(references, locale, type)
        @references = references
        @locale = locale
        @type = type
      end

      def find(ids, scope: {}) = ids.select { |key| @references.known?(@type, @locale, key.to_s) }.map { |key| { "id" => key.to_s } }
      def resolve(key) = @references.known?(@type, @locale, key.to_s) ? { url: nil, title: key } : nil
    end

    class Importer
      MODES = %w[create update].freeze
      COLUMN_KEYS = %w[blueprint status published_at unpublish_at template position].freeze
      ASSET_KEYS = %w[title alt caption credit focal_x focal_y focal_zoom edits tags].freeze

      def initialize(root, mode: "create", dry_run: false, notify: false, reader: nil)
        raise Error, "MODE=#{mode} isn't supported (available: #{MODES.join(', ')})" unless MODES.include?(mode.to_s)

        @reader = reader || Reader.new(root)
        @update = mode.to_s == "update"
        @dry_run = dry_run
        @lifecycle_mode = notify ? :import_notify : :import
        @previewing = false
      end

      def validate
        @documents = @reader.documents
        @redirects = @reader.redirects
        @assets = @reader.assets
        @references = References.new(@documents, asset_files: packaged_assets.map { |row| row["path"] })
        errors = @reader.errors + each_document("checking files", @documents).flat_map { |doc| document_errors(doc) } + redirect_errors + asset_errors
        Report.new(errors:, created: [], updated: [], skipped: [])
      end

      def preview
        report = nil
        @previewing = true
        ActiveRecord::Base.transaction do
          report = call
          raise ActiveRecord::Rollback
        end
        report
      end

      def call
        report = validate
        return report unless report.ok? && !@dry_run

        created = []
        updated = []
        skipped = []
        upload_assets(created)
        ActiveRecord::Base.transaction do
          records = []
          existing = []
          each_document("adding content", entries_and_terms).each do |doc|
            if (record = @references.existing(record_type(doc), doc.locale, doc.key))
              @references.record!(doc, record)
              existing << [ doc, record ]
            else
              records << [ doc, create(doc) ]
              created << doc.file
            end
          end
          each_document("linking content", records).each { |doc, record| fill_references(doc, record) }
          each_document("publishing", records).each { |doc, record| publish(doc, record) if published?(doc) }
          each_document("updating content", existing).each { |doc, record| (@update && update(doc, record) ? updated : skipped) << doc.file }
          @documents.select { |doc| doc.kind == "globals" }.each { |doc| tally(save_global(doc), doc.file, created, updated, skipped) }
          @documents.select { |doc| doc.kind == "navigation" }.each { |doc| tally(save_navigation(doc), doc.file, created, updated, skipped) }
          @redirects.each { |row| tally(save_redirect(row), "redirects.yml: #{row['from']}", created, updated, skipped) }
          @assets.each { |row| tally(save_asset(row), "assets.yml: #{row['path']}", created, updated, skipped) }
        end
        Report.new(errors: [], created:, updated:, skipped:)
      end

      private

      def each_document(label, list)
        Progress.step(label, list.size)
        Enumerator.new { |items| list.each { |item| Progress.tick; items << item } }
      end

      def record_type(doc) = RECORD_TYPES.fetch(doc.kind)
      def published?(doc) = %w[collections library].include?(doc.kind) && doc.status == "published"

      def entries_and_terms
        @documents.select { |doc| RECORD_TYPES.key?(doc.kind) }.sort_by { |doc| [ %w[taxonomies library collections].index(doc.kind), doc.key.count("/") ] }
      end

      def document_errors(doc)
        return [ "#{doc.file}: locale '#{doc.locale}' isn't configured" ] unless Nibble.config.locale(doc.locale)

        case doc.kind
        when "collections" then entry_errors(doc)
        when "taxonomies" then term_errors(doc)
        when "library" then block_errors(doc)
        when "globals" then global_errors(doc)
        when "navigation" then navigation_errors(doc)
        end
      end

      def entry_errors(doc)
        collection = Nibble.schema.collection(doc.handle) or return [ "#{doc.file}: no collection '#{doc.handle}'" ]
        record = Records::Entry.new(collection: doc.handle, locale: doc.locale, blueprint: doc.data["blueprint"] || Array(collection["blueprints"]).first)
        return [ "#{doc.file}: '#{record.blueprint}' isn't a blueprint of #{doc.handle}" ] unless record.blueprint_item

        errors = []
        errors << "#{doc.file}: status must be published or draft" unless %w[published draft].include?(doc.status)
        errors << "#{doc.file}: slug '#{doc.slug}' isn't a valid slug" unless doc.slug.match?(Records::Entry::SLUG)
        errors << "#{doc.file}: parent '#{doc.parent_key}' isn't in the package or the site" if doc.parent_key && !@references.known?("entry", doc.locale, doc.parent_key)
        errors << "#{doc.file}: published_at is required to publish a dated entry" if doc.status == "published" && record.dated? && doc.data["published_at"].blank?
        errors + field_errors(doc, record, full: doc.status == "published")
      end

      def term_errors(doc)
        taxonomy = Nibble.schema.taxonomy(doc.handle) or return [ "#{doc.file}: no taxonomy '#{doc.handle}'" ]
        record = Records::Term.new(taxonomy: doc.handle, locale: doc.locale, blueprint: doc.data["blueprint"] || Array(taxonomy["blueprints"]).first)
        return [ "#{doc.file}: '#{record.blueprint}' isn't a blueprint of #{doc.handle}" ] unless record.blueprint_item

        field_errors(doc, record, full: true)
      end

      def block_errors(doc)
        return [ "#{doc.file}: '#{doc.handle}' isn't a set with library: true" ] unless Library.find(doc.handle)

        errors = []
        errors << "#{doc.file}: status must be published or draft" unless %w[published draft].include?(doc.status)
        errors << "#{doc.file}: #{Library::NAME} is required" if doc.data[Library::NAME].blank?
        errors + field_errors(doc, Records::LibraryBlock.new(set_handle: doc.handle, locale: doc.locale), full: doc.status == "published")
      end

      def global_errors(doc)
        record = Records::GlobalSet.new(handle: doc.handle, locale: doc.locale)
        return [ "#{doc.file}: no global set '#{doc.handle}'" ] unless record.item

        field_errors(doc, record, full: true)
      end

      def navigation_errors(doc)
        item = Nibble.schema.find(:navigation, doc.handle) or return [ "#{doc.file}: no navigation '#{doc.handle}'" ]
        fields = Records::NavigationTree.new(handle: doc.handle, locale: doc.locale).item_fields

        links(doc.data["tree"].to_a).flat_map { |node| node_errors(doc, node, fields) }
          .tap { |errors| errors << "#{doc.file}: navigation #{item.handle} has no tree" if doc.data["tree"].blank? }
      end

      def node_errors(doc, node, fields)
        type = (node.keys & Records::NavigationTree::RECORD_LINKS).first
        errors = []
        if type
          errors << "#{doc.file}: link to unknown #{type} '#{node[type]}'" unless @references.known?(type, doc.locale, node[type].to_s)
        elsif !node.key?("ref") && Records::NavigationTree.kind(node) == "link" && (node["url"].blank? || node["title"].blank?)
          errors << "#{doc.file}: a link needs an entry, a term, an asset, a ref, or a url and a title"
        end
        errors + query_errors(doc, node["query"]) + item_field_errors(doc, node, fields)
      end

      def query_errors(doc, query)
        return [] unless query.is_a?(Hash)

        term = query["term"].is_a?(Hash) ? query["term"]["id"] : nil
        [ ([ "entry", query["parent"] ] if query["parent"].present?), ([ "term", term ] if term.present?) ].compact.filter_map do |type, key|
          "#{doc.file}: query names unknown #{type} '#{key}'" unless @references.known?(type, doc.locale, key.to_s)
        end
      end

      def item_field_errors(doc, node, fields)
        return [] unless node.key?("fields")
        return [ "#{doc.file}: fields must be a map of values" ] unless node["fields"].is_a?(Hash)

        values = node["fields"]
        overrides = %w[entry term asset].to_h { |type| [ type, ValidationResolver.new(@references, doc.locale, type) ] }
        result = Resolvers.with_overrides(overrides) { Validator.new(fields, locale: doc.locale).validate(values) }
        (values.keys - fields.handles).map { |key| "#{doc.file}: '#{key}' isn't an item field of #{doc.handle}" } +
          result.errors.flat_map { |path, messages| messages.map { |message| "#{doc.file}: #{path}: #{message}" } }
      end

      def field_errors(doc, record, full:)
        values = doc.data.except(*COLUMN_KEYS)
        unknown = values.keys - record.blueprint_fields.handles - %w[slug]
        overrides = %w[entry term asset].to_h { |type| [ type, ValidationResolver.new(@references, doc.locale, type) ] }
        errors = Resolvers.with_overrides(overrides) { RecordValues.new(record).validate(values.except("slug"), full:) }
        unknown.map { |key| "#{doc.file}: '#{key}' isn't a field of #{record.blueprint_definition.handle}" } + shared_errors(doc, record, values) +
          errors.flat_map { |path, messages| messages.map { |message| "#{doc.file}: #{path}: #{message}" } }
      end

      def shared_errors(doc, record, values)
        RecordValues.new(record).relations(values).filter_map do |_, type, key, _|
          "#{doc.file}: unknown shared block '#{key}'" if type == "block" && !@references.known?("block", doc.locale, key.to_s)
        end
      end

      def redirect_errors
        @redirects.each_with_index.filter_map do |row, index|
          next if row.is_a?(Hash) && Records::Redirect.exists?(from: row["from"])

          record = Records::Redirect.new(from: row["from"], to: row["to"], status: row["status"] || 301, source: "import")
          "redirects.yml: #{index}: #{record.errors.full_messages.to_sentence}" unless row.is_a?(Hash) && record.valid?
        end
      end

      def create(doc)
        return create_block(doc) if doc.kind == "library"

        model = doc.kind == "collections" ? Records::Entry.new(collection: doc.handle) : Records::Term.new(taxonomy: doc.handle)
        model.locale = doc.locale
        item = doc.kind == "collections" ? model.collection_item : model.taxonomy_item
        model.blueprint = doc.data["blueprint"] || Array(item["blueprints"]).first
        attrs = plain_values(doc, model).merge("slug" => doc.slug)
        if doc.kind == "collections"
          attrs.merge!(doc.data.slice("published_at", "unpublish_at", "template", "position"))
          attrs["parent_id"] = @references.id("entry", doc.locale, doc.parent_key) if doc.parent_key
        end
        record = succeed!(doc, Lifecycle.call(model, :create, attrs, actor: Principal.system, mode: @lifecycle_mode))
        @references.record!(doc, record)
        record
      end

      def create_block(doc)
        block = Records::LibraryBlock.new(set_handle: doc.handle, locale: doc.locale, slug: doc.slug)
        succeed!(doc, Lifecycle.call(block, :create, plain_values(doc, block), actor: Principal.system, mode: @lifecycle_mode))
        @references.record!(doc, block)
        block
      end

      def fill_references(doc, record)
        context = Context.new(@references, doc.locale, strict: true)
        references = record.blueprint_fields.all.select { |handle, _| doc.data.key?(handle) && referencing?(record, handle) }
        return if references.empty?

        attrs = references.to_h { |handle, field| [ handle, field.fieldtype.import(doc.data[handle], context) ] }
        succeed!(doc, Lifecycle.call(record.reload, :save, attrs, actor: Principal.system, mode: @lifecycle_mode))
      end

      def publish(doc, record) = succeed!(doc, Lifecycle.call(record.reload, :publish, {}, actor: Principal.system, mode: @lifecycle_mode))

      def update(doc, record)
        context = Context.new(@references, doc.locale, strict: true)
        fields = record.blueprint_fields.all.select { |handle, _| doc.data.key?(handle) }
        attrs = fields.to_h do |handle, field|
          [ handle, field.fieldtype.carry_row_ids(record.values[handle], field.fieldtype.import(doc.data[handle], context)) ]
        end
        columns = doc.kind == "collections" ? doc.data.slice("published_at", "unpublish_at", "template", "position") : {}
        return false if unchanged?(record, attrs, columns) && !moved?(record) && !(published?(doc) && !record.live?)

        succeed!(doc, Lifecycle.call(record, :save, attrs.merge(columns), actor: Principal.system, mode: @lifecycle_mode))
        publish(doc, record) if published?(doc)
        true
      end

      # A collection's route can change without any file changing, and the folder is meant to match the site.
      def moved?(record) = record.is_a?(Records::Entry) && Uris.for(record) != record.uri

      def unchanged?(record, attrs, columns)
        stored = record.blueprint_fields.add_values(record.values).values
        incoming = record.blueprint_fields.add_values(record.values.merge(attrs)).process.values
        fields_same = attrs.keys.all? { |handle| normalize(incoming[handle]) == normalize(stored[handle]) }
        fields_same && columns.all? { |key, value| same_column?(record.public_send(key), value) }
      end

      def normalize(value) = JSON.parse(value.to_json)

      def same_column?(current, value)
        return current.to_s == value.to_s unless current.is_a?(Time) || current.is_a?(ActiveSupport::TimeWithZone)

        current == Time.zone.parse(value.to_s)
      end

      def tally(outcome, label, created, updated, skipped)
        { created:, updated:, skipped: }[outcome]&.push(label)
      end

      def save_global(doc)
        record = Records::GlobalSet.find_or_initialize_by(handle: doc.handle, locale: doc.locale)
        outcome = record.persisted? ? :updated : :created
        return :skipped if record.persisted? && !@update

        context = Context.new(@references, doc.locale, strict: true)
        attrs = record.blueprint_fields.all.select { |handle, _| doc.data.key?(handle) }.to_h { |handle, field| [ handle, field.fieldtype.import(doc.data[handle], context) ] }
        return :skipped if record.persisted? && unchanged?(record, attrs, {})

        succeed!(doc, Lifecycle.call(record, :save, attrs, actor: Principal.system, mode: @lifecycle_mode))
        outcome
      end

      def save_navigation(doc)
        record = Records::NavigationTree.find_or_initialize_by(handle: doc.handle, locale: doc.locale)
        outcome = record.persisted? ? :updated : :created
        return :skipped if record.persisted? && !@update

        incoming = tree(doc.data["tree"].to_a, doc.locale, record.item_fields)
        return :skipped if record.persisted? && normalize(record.processed_tree(incoming)) == normalize(record.tree.to_a)

        succeed!(doc, Lifecycle.call(record, :save, { "tree" => incoming }, actor: Principal.system, mode: @lifecycle_mode))
        outcome
      end

      def save_redirect(row)
        record = Records::Redirect.find_by(from: row["from"])
        return :skipped if record && (!@update || (record.to == row["to"] && record.status == (row["status"] || 301)))
        return record.update!(to: row["to"], status: row["status"] || 301) && :updated if record

        Records::Redirect.create!(from: row["from"], to: row["to"], status: row["status"] || 301, source: "import")
        :created
      end

      def packaged_assets
        @assets.select { |row| row.is_a?(Hash) && row["path"].present? && @reader.asset_file(row["path"]) }
      end

      def upload_assets(created)
        each_document("uploading files", packaged_assets).each do |row|
          next if @references.existing("asset", nil, row["path"])

          created << "assets/#{row['path']}"
          upload_asset(row) unless @previewing
        end
      end

      def upload_asset(row)
        folder, filename = References.asset_location(row["path"])
        Records::AssetFolder.ensure!(folder) if folder.present?
        blob = @reader.asset_file(row["path"]).open do |io|
          ActiveStorage::Blob.create_and_upload!(io:, filename:, content_type: row["mime"])
        end
        result = Assets::Upload.call(blob, row.slice(*ASSET_KEYS).merge("folder" => folder), actor: Principal.system)
        raise Error, "assets/#{row['path']}: #{result.errors.values.flatten.to_sentence}" unless result.ok?

        Jobs::AnalyzeAsset.perform_now(result.record)
      end

      def save_asset(row)
        asset = @references.existing("asset", nil, row["path"]) or return :skipped
        return :skipped unless @update

        changes = row.slice(*ASSET_KEYS)
        return :skipped if changes.all? { |key, value| asset.public_send(key) == value }

        succeed!(Document.new(kind: "assets", handle: "assets", locale: nil, key: row["path"], data: row, file: "assets.yml"),
          Lifecycle.call(asset, :save, changes, actor: Principal.system, mode: @lifecycle_mode))
        :updated
      end

      def asset_errors
        @assets.each_with_index.filter_map do |row, index|
          next "assets.yml: #{index}: needs a path" unless row.is_a?(Hash) && row["path"].present?

          problems = Records::Asset.edit_problems(row["edits"]) if row.key?("edits")
          "assets.yml: #{row['path']}: edits #{problems.to_sentence}" if problems.present?
        end
      end

      def plain_values(doc, record)
        doc.data.except(*COLUMN_KEYS, "slug").reject { |handle, _| referencing?(record, handle) }
      end

      def referencing?(record, handle)
        field = record.blueprint_fields.get(handle) or return false
        fieldtype = field.fieldtype
        fieldtype.class.relationship || fieldtype.is_a?(Fieldtypes::Link) || fieldtype.is_a?(Fieldtypes::RichText) ||
          field.fieldtype.nested_fields.any?
      end

      def tree(nodes, locale, fields)
        context = Context.new(@references, locale, strict: true)
        nodes.filter_map do |node|
          link = target(node, locale)
          # A packaged file is only uploaded by a real import, so a preview has no id for it.
          next if link["type"] == "asset" && link["id"].nil?

          link["title"] = node["title"] if node["title"]
          link.merge!(node.slice(*NODE_KEYS))
          link["fields"] = item_values(node["fields"], fields, context) if node["fields"].is_a?(Hash)
          link["query"] = query(node["query"], locale) if node["query"].is_a?(Hash)
          link.merge("children" => tree(node["children"].to_a, locale, fields))
        end
      end

      def target(node, locale)
        type = (node.keys & Records::NavigationTree::RECORD_LINKS).first
        if type then { "type" => type, "id" => @references.id(type, locale, node[type].to_s) }
        elsif node.key?("ref") then { "type" => "global", "ref" => node["ref"] }
        elsif node.key?("url") || Records::NavigationTree.kind(node) == "link" then { "type" => "url", "url" => node["url"] }
        else {}
        end
      end

      def item_values(values, fields, context)
        values.slice(*fields.handles).to_h { |handle, value| [ handle, fields.get(handle).fieldtype.import(value, context) ] }
      end

      def query(query, locale)
        query = query.merge("parent" => @references.id("entry", locale, query["parent"].to_s)) if query["parent"].present?
        term = query["term"]
        return query unless term.is_a?(Hash) && term["id"].present?

        query.merge("term" => term.merge("id" => @references.id("term", locale, term["id"].to_s)))
      end

      def links(nodes) = nodes.flat_map { |node| [ node, *links(node["children"].to_a) ] }

      def succeed!(doc, result)
        return result.record if result.ok?

        raise Error, "#{doc.file}: #{result.errors.map { |key, messages| "#{key}: #{Array(messages).join(', ')}" }.join('; ')}"
      end
    end
  end
end
