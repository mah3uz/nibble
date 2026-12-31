module Nibble
  class Check
    Problem = Data.define(:source, :message, :level) do
      def initialize(source:, message:, level: :error) = super

      def to_s = "#{source}: #{message}"
    end

    RESERVED_ENTRY_HANDLES = %w[
      id uuid collection blueprint locale origin origin_id uri url status parent parent_id position template slug
      published_at unpublish_at created_at updated_at deleted_at lock_version created_by updated_by type
    ].freeze

    attr_reader :problems, :warnings

    def self.run(config: Nibble.config, allow_data_loss: false, static: false) = new(config:, allow_data_loss:, static:).tap(&:run)

    def initialize(config:, allow_data_loss: false, static: false)
      @config = config
      @allow_data_loss = allow_data_loss
      @static = static
      @problems = []
      @warnings = []
    end

    def ok? = problems.empty?

    # Every finding in one list, so a screen can show warnings instead of dropping them.
    def findings = problems + warnings

    def run
      schema = capture("schema") { Schema.load(@config) } or return self

      schema.fieldsets.each { |item| capture(item.path) { check_fields(Fields.new(item["fields"], schema:, source: item.path, key: "fields"), item.path, form: true) } }
      (schema.collections + schema.taxonomies).each do |parent|
        schema.blueprints_for(parent).each do |item|
          capture(item.path) do
            blueprint = Blueprint.new(item, schema:)
            check_fields(blueprint.fields, item.path)
            check_reserved(blueprint.fields, item.path) if parent.kind == "collections"
          end
        end
      end
      schema.collections.select { |item| item["orderable"] }.each do |item|
        problem(item.path, "orderable is for a flat collection: entries in a structure are already put in order in its tree") if item["structure"].is_a?(Hash)
        problem(item.path, "orderable is for entries kept in the database: give files an order in their front matter") if item["files"].present?
      end
      schema.globals.each do |item|
        capture(item.path) do
          fields = global_blueprint(item, schema).fields
          check_fields(fields, item.path, global: true)
          fields.select(&:insertable?).each do |field|
            problem(item.path, "field '#{field.handle}' can't be insertable: only a #{Facts::TYPES.to_sentence(two_words_connector: ' or ', last_word_connector: ' or ')} field can") unless Facts::TYPES.include?(field.type)
            problem(item.path, "field '#{field.handle}' can't be insertable and encrypted: anyone reading a page would see it") if field.get("encrypt")
          end
        end
      end
      capture("schema") { Library.problems(schema).each { |path, message| problem(path, message) } }
      schema.forms.each do |item|
        capture(item.path) do
          form = Forms::Form.new(item:)
          check_fields(form.fields(schema:), item.path, form: true, unique: form.unique.map(&:to_s))
          refuse_edit_by(form.fields(schema:), item.path, "a public form's")
          Forms.problems(form, schema:).each { |message| problem(item.path, message) }
          Forms.locale_problems(form, schema:, locales: @config.locales.map(&:code)).each { |message| problem(item.path, message) }
          Forms.warnings(form).each { |message| @warnings << Problem.new(source: item.path.to_s.delete_prefix("#{Rails.root}/"), message:, level: :warning) }
        end
      end
      schema.tasks.each do |item|
        capture(item.path) { Tasks::Problems.for(Tasks::Task.new(item:), schema:).each { |message| problem(item.path, message) } }
      end
      # A build has no database and no secrets, so what needs either is checked where the site runs.
      check_database(schema) unless @static
      check_outbound
      check_navigation(schema)
      check_icons(schema)
      check_sidebar(schema)
      check_search(schema)
      check_sidecars(schema)
      check_theme(schema)
      check_ejections if @config.equal?(Nibble.config)
      check_environment unless @static
      self
    end

    private

    def capture(source)
      yield
    rescue SchemaError, Error => e
      @problems << Problem.new(source: source.to_s.delete_prefix("#{Rails.root}/"), message: e.message.delete_prefix("#{source.to_s.delete_prefix("#{Rails.root}/")}: "))
      nil
    end

    def check_fields(fields, source, form: false, global: false, unique: [])
      fields.each do |field|
        problem(source, "field '#{field.path}' can't be insertable: only a global's own fields can") if field.insertable? && !global
        rule_names = (field.validation_rules + Validation.explode(field.fieldtype.rules)).map { |rule| rule.to_s.split(":", 2).first }
        rule_names.each do |name|
          problem(source, "field '#{field.path}' uses unknown validation rule '#{name}'") unless Validation.known?(name)
        end
        field.fieldtype.config_problems.each { |message| problem(source, "field '#{field.path}' #{message}") }
        check_messages(field, rule_names, source, unique:)
        check_required_condition(field, fields, source)
        problem(source, "field '#{field.path}' is a note, which only displays text: it can't be required, hidden, encrypted or have a default") if note_with_storage_options?(field)
        problem(source, "field '#{field.path}' is a calculation, which only a form can have") if field.type == Forms::Calculations::TYPE && !form
        problem(source, "field '#{field.path}' takes its options from content, which only a form's field can") if Options.content?(field.get("options")) && !form
        if field.computed_default? && !Defaults.registered?(name = field.get("default").delete_prefix(Field::COMPUTED_DEFAULT_PREFIX))
          problem(source, "field '#{field.path}' has computed default '#{name}', which isn't registered")
        end
        unless Operations::FieldSchema.known?(field)
          @warnings << Problem.new(source:, level: :warning,
            message: "field '#{field.path}' is a #{field.type}, which apps can't be told how to write: give the fieldtype a json_schema")
        end
        check_sets(field, source) if field.fieldtype.is_a?(Fieldtypes::HasSets)
        field.fieldtype.nested_fields.each { |nested| check_fields(nested, source, form:) }
      end
    end

    def refuse_edit_by(fields, source, whose)
      names = FieldAccess.walk(fields).map(&:last)
      problem(source, "edit_by has no effect on #{whose} fields: #{names.to_sentence}") if names.any?
    end

    def check_sets(field, source)
      field.fieldtype.sets_config.each do |handle, set|
        next unless set.is_a?(Hash)

        if set["preview_image"].present? && SetPreviews.file(set["preview_image"], config: @config).nil?
          problem(source, "set '#{handle}' has preview_image '#{set['preview_image']}', which isn't a picture in the theme's folder or in site/")
        end
        next if set["icon"].blank? || icon?(set["icon"])

        @warnings << Problem.new(source:, level: :warning, message: "set '#{handle}' has icon '#{set['icon']}', which isn't one of the Control Plane's, so it shows none")
      end
    end

    def icon?(name) = Engine.root.join("frontend/nibble-cp/assets/icons/cp/#{name}.svg").file?

    def note_with_storage_options?(field)
      field.display_only? && (field.config.key?("default") || field.required_condition || %w[required hidden encrypt].any? { |key| field.get(key) == true } || field.validation_rules.include?("required"))
    end

    def check_messages(field, rule_names, source, unique:)
      messages = field.get("messages")
      return unless messages.is_a?(Hash)

      rule_names += [ "required" ] if field.get("required") == true || field.required_condition
      rule_names += [ "step" ] if field.type == "integer" && field.get("step")
      rule_names += [ "unique" ] if unique.include?(field.handle)
      rule_names += [ "in" ] if Options.content?(field.get("options"))
      locales = @config.locales.map(&:code)
      messages.each do |rule, message|
        problem(source, "field '#{field.path}' has a message for '#{rule}', which it has no rule for") unless rule_names.include?(rule)
        next unless message.is_a?(Hash)

        (message.keys.map(&:to_s) - locales).each do |code|
          problem(source, "field '#{field.path}' has a '#{rule}' message for locale '#{code}', which the site doesn't have")
        end
      end
    end

    def check_required_condition(field, fields, source)
      condition = field.required_condition or return
      keys = condition.keys.map(&:to_s)
      unless keys.size == 1 && Conditions::KEYS.include?(keys.first)
        return problem(source, "field '#{field.path}' has a required condition that must hold exactly one of #{Conditions::KEYS.join(', ')}")
      end

      rules = condition.values.first
      return if rules.is_a?(String)
      return problem(source, "field '#{field.path}' has a required condition that must map field handles to the values to match") unless rules.is_a?(Hash)

      rules.each_key do |handle|
        name = handle.to_s
        next if name.start_with?("$root.", "root.", "$parent.") || fields.has?(name.split(".").first)

        problem(source, "field '#{field.path}' has a required condition on '#{name}', which isn't a field beside it")
      end
    end

    def check_reserved(fields, source)
      (fields.handles & RESERVED_ENTRY_HANDLES).each do |handle|
        problem(source, "field handle '#{handle}' is reserved for the entry itself")
      end
    end

    def check_database(schema)
      return problem("database", "not set up, or has migrations to run: run bin/rails db:prepare") if database_behind?

      check_roles(schema)
      check_captcha(schema)
      check_removed_forms(schema)
      check_removed_navigations(schema)
      capture("site/schema/migrations") { ContentMigrations.pending } if @config.equal?(Nibble.config)
      check_drift(schema) if @config.equal?(Nibble.config)
      check_uris(schema) if @config.equal?(Nibble.config)
      check_required_toggles(schema) if @config.equal?(Nibble.config)
      check_text_formats(schema) if @config.equal?(Nibble.config)
      check_facts(schema) if @config.equal?(Nibble.config)
    end

    def database_behind? = ActiveRecord::Base.connection_pool.migration_context.needs_migration?

    def check_removed_forms(schema)
      Records::FormSubmission.group(:form).count.except(*schema.forms.map(&:handle)).each do |handle, count|
        @warnings << Problem.new(source: "form '#{handle}'", level: :warning,
          message: "has #{count} stored #{'submission'.pluralize(count)} but isn't in the schema; the daily purge deletes them " \
                   "#{Jobs::PurgeSubmissions::REMOVED_FORM_DAYS} days after the form disappears, or after its last retention_days if it had one")
      end
    rescue ActiveRecord::StatementInvalid
      nil
    end

    def check_removed_navigations(schema)
      covered = Drift::Coverage.new(pending_migrations)
      Records::NavigationTree.group(:handle).count.except(*schema.navigations.map(&:handle)).each do |handle, count|
        next if covered.parent?("navigation", handle)

        @warnings << Problem.new(source: "navigation '#{handle}'", level: :warning,
          message: "has a menu saved in #{count} #{'locale'.pluralize(count)} but isn't in the schema; " \
                   "add a rename_navigation or delete_navigation migration in site/schema/migrations")
      end
    rescue ActiveRecord::StatementInvalid
      nil
    end

    def pending_migrations
      return [] unless @config.equal?(Nibble.config)

      ContentMigrations.pending
    rescue Error
      []
    end

    def check_captcha(schema)
      return if Integrations.captcha

      schema.forms.each do |item|
        next unless Forms::Form.new(item:).captcha?

        @warnings << Problem.new(source: item.path.to_s.delete_prefix("#{Rails.root}/"), level: :warning,
          message: "has captcha: true but Integrations has no CAPTCHA keys, so every submission is refused")
      end
    rescue ActiveRecord::StatementInvalid
      nil
    end

    def check_uris(schema)
      Uris.unsettled(schema:).group_by { |record| record.is_a?(Records::Term) ? [ "taxonomy", record.taxonomy, "term" ] : [ "collection", record.collection, "entry" ] }
        .each do |(kind, handle, noun), records|
          @warnings << Problem.new(source: "#{kind} '#{handle}'", level: :warning,
            message: "has #{records.size} #{noun.pluralize(records.size)} not at the address the route gives; bin/rails nibble:prepare moves them")
        end
    rescue ActiveRecord::StatementInvalid
      nil
    end

    def check_required_toggles(schema)
      each_saved_set(schema) { |source, records, noun, action, blueprint| warn_required_toggles_off(source, records, noun, action, &blueprint) }
    end

    def each_saved_set(schema)
      schema.collections.each do |parent|
        schema.blueprints_for(parent).each do |item|
          yield "collection '#{parent.handle}'", Records::Entry.kept.where(collection: parent.handle, blueprint: item.handle), "entry", "published", -> { Blueprint.new(item, schema:) }
        end
      end
      schema.taxonomies.each do |parent|
        schema.blueprints_for(parent).each do |item|
          yield "taxonomy '#{parent.handle}'", Records::Term.kept.where(taxonomy: parent.handle, blueprint: item.handle), "term", "saved", -> { Blueprint.new(item, schema:) }
        end
      end
      schema.globals.each do |item|
        yield "global '#{item.handle}'", Records::GlobalSet.where(handle: item.handle), "record", "saved", -> { global_blueprint(item, schema) }
      end
    rescue ActiveRecord::StatementInvalid
      nil
    end

    def check_facts(schema)
      each_saved_set(schema) do |source, records, noun|
        missing = Hash.new(0)
        records.select(:id, :data).find_each { |record| Facts.unknown(record.data).each { |name| missing[name] += 1 } }
        missing.each do |name, count|
          @warnings << Problem.new(source:, level: :warning, message: "#{count} #{noun.pluralize(count)} #{count == 1 ? 'names' : 'name'} #{name}, which isn't an insertable field of a global, so it shows as written")
        end
      end
    end

    def check_text_formats(schema)
      each_saved_set(schema) { |source, records, noun, _action, blueprint| warn_text_formats(source, records, noun, blueprint) }
    end

    def warn_text_formats(source, records, noun, blueprint)
      checks = blueprint.call.fields.all.values.select { |field| field.type == "text" && %w[email url tel].include?(field.get("input_type")) }.to_h do |field|
        rules = field.validation_rules.select { |rule| rule.to_s.start_with?("regex:") }
        config = { "type" => "text", "input_type" => field.get("input_type") }.merge(rules.any? ? { "validate" => rules } : {})
        [ field.handle, [ field.get("input_type"), Validator.new(Fields.new([ { "handle" => field.handle, "field" => config } ])) ] ]
      end
      return if checks.empty?

      failing = Hash.new { |hash, key| hash[key] = [] }
      records.select(:id, :data).find_each do |record|
        checks.each do |handle, (_, validator)|
          value = record.data.to_h[handle]
          failing[handle] << record.id if value.is_a?(String) && value != "" && !validator.validate(handle => value).valid?
        end
      end
      failing.each do |handle, ids|
        @warnings << Problem.new(source:, level: :warning,
          message: "#{ids.size} #{noun.pluralize(ids.size)} (#{ids.first(5).join(', ')}#{', …' if ids.size > 5}) #{ids.size == 1 ? 'has' : 'have'} a value in the " \
                   "#{checks[handle].first} field '#{handle}' that fails its format check, so #{ids.size == 1 ? 'it' : 'they'} can't be saved until it is corrected")
      end
    rescue SchemaError, Error
      nil
    end

    def warn_required_toggles_off(source, records, noun, action)
      handles = yield.fields.all.values.select { |field| field.type == "toggle" && field.required? }.map(&:handle)
      return if handles.empty?

      off = Hash.new(0)
      records.select(:id, :data).find_each do |record|
        handles.each { |handle| off[handle] += 1 if Fieldtypes::Toggle::OFF.include?(record.data.to_h[handle]) }
      end
      off.each do |handle, count|
        @warnings << Problem.new(source:, level: :warning,
          message: "#{count} #{noun.pluralize(count)} #{count == 1 ? 'has' : 'have'} the required toggle '#{handle}' switched off, so " \
                   "#{count == 1 ? 'it' : 'they'} can't be #{action} until it is switched on or the field is made optional")
      end
    rescue SchemaError, Error
      nil
    end

    def global_blueprint(item, schema)
      Blueprint.new(Schema::Item.new(kind: "blueprints", handle: item.handle, parent: item.key, path: item.path, layer: item.layer, data: item["blueprint"]), schema:)
    end

    def check_outbound
      return unless @config.outbound_allow_private_networks && Environment.deployed?

      problem("outbound.allow_private_networks", "is set in #{Rails.env}, where it is ignored: remove it from config/nibble.yml")
    end

    def check_roles(schema)
      return unless @config.equal?(Nibble.config)

      pending = pending_migrations
      Nibble::Role.where(superuser: false).find_each do |role|
        Access::Catalogue.unknown(ContentMigrations::Abilities.after(role.abilities, pending), schema:).each do |ability|
          next if ability.start_with?("library.")

          problem("role '#{role.handle}'", "ability '#{ability}' doesn't match anything in this site's schema")
        end
      end
    rescue ActiveRecord::StatementInvalid
      nil
    end

    def check_drift(schema)
      migrations = begin
        ContentMigrations.pending
      rescue Error
        []
      end
      Drift.issues(schema:, migrations:).each do |issue|
        warn = @allow_data_loss || issue.level == :warning
        (warn ? @warnings : @problems) << Problem.new(source: issue.source, message: issue.message, level: warn ? :warning : :error)
      end
    rescue ActiveRecord::StatementInvalid
      nil
    end

    def check_navigation(schema)
      schema.navigations.each do |item|
        Array(item["collections"]).each { |handle| problem(item.path, "collection '#{handle}' doesn't exist") unless schema.collection(handle) }
        Array(item["taxonomies"]).each { |handle| problem(item.path, "taxonomy '#{handle}' doesn't exist") unless schema.taxonomy(handle) }
        (item["globals"].is_a?(Array) ? item["globals"] : []).each { |handle| problem(item.path, "global '#{handle}' doesn't exist") unless schema.find(:globals, handle) }
        item_fields = capture(item.path) { Fields.new(item["item_fields"], schema:, source: item.path, key: "item_fields").tap { |fields| check_fields(fields, item.path) } }
        refuse_edit_by(item_fields, item.path, "a menu item's") if item_fields
        check_entry_fields(item, schema)
        check_menu_kinds(item, schema, item_fields&.handles.to_a)
        Array(item["queries"]).each { |handle| problem(item.path, "queries names collection '#{handle}', which doesn't exist") unless schema.collection(handle) }
      end
    end

    def check_menu_kinds(item, schema, item_fields)
      (item["kinds"].to_h.keys & MenuSchema::BUILT_IN_KINDS).each { |handle| problem(item.path, "kind '#{handle}' is built in, so it can't be redefined") }
      item["kinds"].to_h.except(*MenuSchema::BUILT_IN_KINDS).each do |handle, kind|
        fields = capture(item.path) { Fields.new(kind.to_h["fields"], schema:, source: item.path, key: "kinds.#{handle}.fields") } or next
        check_fields(fields, item.path)
        refuse_edit_by(fields, item.path, "a menu item's")
        (fields.handles & item_fields).each { |field| problem(item.path, "kind '#{handle}' field '#{field}' is already an item field, which every item has") }
      end
    end

    def check_entry_fields(item, schema)
      handles = Array(item["entry_fields"])
      return if handles.empty?

      collections = Array(item["collections"]).filter_map { |handle| schema.collection(handle) }
      return problem(item.path, "entry_fields needs collections, the entries whose fields it shows") if collections.empty?

      available = collections.flat_map { |collection| schema.blueprints_for(collection) }
        .flat_map { |blueprint| capture(blueprint.path) { Blueprint.new(blueprint, schema:).fields.handles } || [] }
      (handles - available).each do |handle|
        problem(item.path, "entry field '#{handle}' isn't a field of any blueprint in #{collections.map(&:handle).join(', ')}")
      end
    end

    def check_icons(schema)
      (schema.collections + schema.taxonomies).each do |item|
        next if item["icon"].nil? || Cp::Navigation.icon?(item["icon"])

        problem(item.path, "icon '#{item['icon']}' isn't one of the Control Plane icons in #{Cp::Navigation::ICONS_PATH}")
      end
    end

    def check_sidebar(schema)
      Cp::Navigation.sidebar_problems(schema, @config.sidebar).each { |message| problem("config/nibble.yml", message) }
    end

    def check_search(schema)
      search = schema.search or return

      if @config.defaults_at_least?(Search::KEYS_ONLY_SINCE) && !search.path.to_s.start_with?(Nibble.core_root.to_s)
        search["indexes"].each do |index, definition|
          %w[collections taxonomies].each do |key|
            next if definition.to_h[key].blank?

            problem(search.path, "index '#{index}' lists #{key}, which are no longer read: give each one `search: #{index}` in its own file")
          end
        end
      end

      Search.indexes(schema:, config: @config).each do |index, definition|
        collections = Array(definition["collections"])
        next if collections.empty?

        collections.each { |handle| problem(search.path, "index '#{index}' uses missing collection '#{handle}'") unless schema.collection(handle) }
        available = collections.filter_map { |handle| schema.collection(handle) }
          .flat_map { |collection| schema.blueprints_for(collection) }
          .flat_map { |item| capture(item.path) { Blueprint.new(item, schema:).fields.handles } || [] }
        (Array(definition["fields"]) - available).each do |handle|
          problem(search.path, "index '#{index}' searches field '#{handle}', which no blueprint of its collections defines")
        end
      end
    end

    def check_theme(schema)
      return unless @config.theme_path

      theme = capture(@config.theme_path.join("theme.yml")) { @config.active_theme } or return
      source = theme.path.join("theme.yml")
      theme.manifest_problems.each { |message| problem(source, message.delete_prefix("theme.yml: ")) }
      Theme::REQUIRED_VIEWS.each { |view| problem(theme.views_path, "required view '#{view}.vue' is missing") unless theme.view?(view) }
      problem(theme.layouts_path, "required layout 'default.vue' is missing") unless theme.layout?("default")
      set_handles(schema).reject { |set| theme.view?("sets/#{set}") }.each do |set|
        @warnings << Problem.new(source: theme.views_path.to_s.delete_prefix("#{Rails.root}/"), level: :warning,
          message: "set '#{set}' has no view sets/#{set}.vue, so its blocks render nothing")
      end
      schema.collections.select { |item| item["index_route"] }.each do |item|
        view = item["index_template"] || "collections/index"
        problem(item.path, "index_route needs the view #{view}.vue, which #{theme.handle} doesn't have") unless theme.view?(view)
      end
      warn_missing_entry_views(schema, theme)
      types = TypeGenerator.output(@config)
      current = capture(types) { TypeGenerator.new(schema, config: @config).generate }
      if current && (!types.file? || types.read != current)
        problem(types, "generated types are out of date: run bin/rails nibble:schema:types")
      end
    end

    def warn_missing_entry_views(schema, theme)
      schema.collections.select { |item| item["route"] }.each do |item|
        views = schema.blueprints_for(item).map { |blueprint| blueprint["template"] || item["template"] || "default" }.presence || [ item["template"] || "default" ]
        views.uniq.reject { |view| theme.view?(view) }.each do |view|
          @warnings << Problem.new(source: item.path.to_s.delete_prefix("#{Rails.root}/"), level: :warning,
            message: "entries render the view #{view}.vue, which #{theme.handle} doesn't have; set a template or add the view")
        end
      end
    end

    def set_handles(schema)
      blueprints = (schema.collections + schema.taxonomies).flat_map { |parent| schema.blueprints_for(parent) }
      fields = blueprints.flat_map { |item| capture(item.path) { Blueprint.new(item, schema:).fields.all.values } || [] }
      nested_sets(fields).uniq.sort
    end

    def nested_sets(fields)
      fields.flat_map do |field|
        fieldtype = field.fieldtype
        own = fieldtype.respond_to?(:sets_config) ? fieldtype.sets_config.reject { |_, set| set.is_a?(Hash) && set["view"] == false }.keys : []
        own + fieldtype.nested_fields.flat_map { |nested| nested_sets(nested.all.values) }
      end
    end

    RESERVED_PROPS = %w[page layout site seo preview].freeze

    def check_sidecars(schema)
      views = check_queries(schema, "views")
      view_props = views.reject { |sidecar| sidecar.view.start_with?("sets/") }.flat_map { |sidecar| sidecar.queries.keys }
      views.each do |sidecar|
        (sidecar.queries.keys & RESERVED_PROPS).each do |prop|
          @warnings << Problem.new(source: sidecar.path.to_s.delete_prefix("#{Rails.root}/"), level: :warning,
            message: "query '#{prop}' hides the #{prop} prop every view is given; rename the query")
        end
      end
      check_queries(schema, "layouts").each do |sidecar|
        (sidecar.queries.keys & RESERVED_PROPS).each { |prop| problem(sidecar.path, "query '#{prop}' is named like the #{prop} prop every page is given") }
        (sidecar.queries.keys & view_props).each { |prop| problem(sidecar.path, "query '#{prop}' is also a view's query, so one would hide the other") }
        check_extends(sidecar)
      end
    end

    def check_extends(sidecar)
      chain = [ sidecar, *Views.ancestors(sidecar, config: @config) ]
      name = chain.last.extends or return
      return problem(sidecar.path, "extends '#{sidecar.extends}', which leads back to itself") if chain.any? { |item| item.view == name }

      problem(sidecar.path, "extends '#{name}', which has no sidecar (layouts/#{name}.yml)")
    end

    def check_queries(schema, folder)
      Views.sidecars(folder:, config: @config).each do |sidecar|
        sidecar.queries.each do |prop, spec|
          Query::Spec.parse(spec, schema:)
        rescue Query::Invalid => e
          problem(sidecar.path, "query '#{prop}' #{e.message}")
        end
        check_page_key(sidecar, schema)
      rescue SchemaError => e
        problem(e.file, e.message)
      end
    end

    def check_page_key(sidecar, schema)
      (sidecar.page.keys - %w[include]).each { |key| problem(sidecar.path, "page.#{key} isn't a page key (use include)") }
      return if sidecar.page_include.empty?

      blueprints = (schema.collections + schema.taxonomies).flat_map { |parent| schema.blueprints_for(parent) }
      fields = blueprints.flat_map do |item|
        Blueprint.new(item, schema:).fields.all.values
      rescue SchemaError, Error
        []
      end
      relations = fields.select { |field| field.fieldtype_class&.relationship }.map(&:handle)
      structured = schema.collections.any? { |item| item["structure"].is_a?(Hash) }
      sidecar.page_include.each do |handle|
        next if relations.include?(handle) || (handle == "children" && structured)

        problem(sidecar.path, handle == "children" ? "page.include 'children' needs a structured collection" : "page.include '#{handle}' isn't a relationship field in any blueprint")
      end
    end

    def check_environment
      Environment.findings(config: @config).each do |finding|
        problem = Problem.new(source: finding.source, message: finding.message, level: finding.level)
        finding.level == :error ? @problems << problem : @warnings << problem
      end
    end

    def check_ejections
      Eject.stale.each do |ejection|
        @warnings << Problem.new(source: ejection.target, message: "#{ejection.source} has changed since you took this copy on #{ejection.at}", level: :warning)
      end
      Eject.unmanaged.each do |path|
        @warnings << Problem.new(source: path, message: "changed here rather than ejected, so the next upgrade will refuse until it is put back", level: :warning)
      end
    end

    def problem(source, message) = @problems << Problem.new(source: source.to_s.delete_prefix("#{Rails.root}/"), message:)
  end
end
