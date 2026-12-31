module Nibble
  class Prepare
    Stopped = Class.new(Error)
    Result = Data.define(:migrations, :snapshot, :warnings)

    def self.run(**options) = new(**options).run

    def initialize(allow_data_loss: false, database: nil, schema_file: nil, schema_dump: nil, log: ->(_line) { })
      @allow_data_loss = allow_data_loss
      @database = database || method(:prepare_database)
      @schema_file = schema_file || Rails.root.join("db/schema.rb")
      @schema_dump = schema_dump || method(:dump_schema)
      @log = log
    end

    def run
      compatible!
      @log.call("database: running migrations")
      @database.call
      dump_schema!
      warnings = verify!("before content migrations")
      migrations = Progress.to(@log) { Events.deliver { ContentMigrations.run } }
      warnings |= verify!("after content migrations")
      moved = Uris.settle!
      @log.call("addresses: #{moved} moved to match their routes") if moved.positive?
      if Search.empty?
        @log.call("search: building the index")
        Search.rebuild
      else
        @log.call("search: indexing pages written as files")
        Search.sync_files
      end
      Result.new(migrations:, snapshot: Drift.record_snapshot!, warnings:)
    end

    private

    def compatible!
      theme = Nibble.config.active_theme or return
      return if theme.compatible_with_core?

      raise Stopped, "theme '#{theme.handle}' asks for nibble #{theme.manifest['nibble'].inspect}, " \
                     "and this release provides theme API #{THEME_API_VERSION}"
    end

    def verify!(moment)
      check = Check.run(allow_data_loss: @allow_data_loss)
      return check.warnings.map(&:to_s) if check.ok?

      raise Stopped, "#{moment}, nibble:check found:\n#{check.problems.map { |problem| "  ✗ #{problem}" }.join("\n")}"
    end

    # Migrating writes it only when something migrates, and we no longer ship one.
    def dump_schema!
      return if @schema_file.exist?

      @schema_dump.call
      @log.call("database: wrote db/schema.rb")
    end

    def dump_schema
      require "rake"
      Rails.application.load_tasks unless Rake::Task.task_defined?("db:schema:dump")
      Rake::Task["db:schema:dump"].invoke
    end

    def prepare_database
      require "rake"
      Rails.application.load_tasks unless Rake::Task.task_defined?("db:prepare")
      Rake::Task["db:prepare"].invoke
    end
  end
end
