module Nibble
  class CsvImport
    # A file on its way in, kept for a day while its columns are matched and checked, and then imported.
    class Upload
      LIFETIME = 1.day
      attr_reader :token, :state

      def self.store(resource, file, user:)
        table = Table.read(file.read)
        new(SecureRandom.urlsafe_base64(16), user).tap do |upload|
          upload.save("resource" => resource, "filename" => file.original_filename.to_s, "headers" => table.headers, "rows" => table.rows, "stage" => "matching")
        end
      end

      def self.find(token, user:)
        new(token, user).tap { |upload| raise ActiveRecord::RecordNotFound unless upload.state }
      end

      def initialize(token, user)
        @token = token
        @user = user
        @state = Rails.cache.read(key)
      end

      def save(changes)
        @state = (@state || {}).merge(changes)
        Rails.cache.write(key, @state, expires_in: LIFETIME) || raise(Error, "The file couldn't be kept. Try again.")
      end

      def item
        kind, handle = state["resource"].split(".", 2)
        (kind == "collections" ? Nibble.schema.collection(handle) : Nibble.schema.taxonomy(handle)) or raise ActiveRecord::RecordNotFound
      end

      def table = Table.new(state["headers"], state["rows"])

      # stage: matching, checking, checked, importing, done.
      def start(stage, changes = {})
        save(changes.merge("stage" => stage, "error" => nil))
        Jobs::ImportCsv.perform_later(token, @user)
      end

      def run
        return unless %w[checking importing].include?(state["stage"])

        import = CsvImport.new(item, table, mapping: state["mapping"], key: state["key"], user: @user)
        importing = state["stage"] == "importing"
        report = importing ? import.call : import.check
        save("report" => report, "stage" => importing ? "done" : "checked")
      rescue StandardError => error
        save("stage" => "matching", "error" => error.is_a?(Error) ? error.message : "It stopped part of the way. Nothing is lost: import the same file again and only what's left is changed.")
        raise unless error.is_a?(Error)
      end

      private

      def key = "nibble/csv_import/#{@user.id}/#{@token}"
    end
  end
end
