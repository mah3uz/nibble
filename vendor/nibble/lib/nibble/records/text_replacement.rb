module Nibble
  module Records
    # One run of find and replace: what was asked, what it changed, and enough to undo it.
    class TextReplacement < Nibble::ApplicationRecord
      self.table_name = "text_replacements"

      KEPT_FOR = 90.days
      SAVE_EVERY = 20
      EDITED = "was edited since, so it was left as it is.".freeze

      belongs_to :user, class_name: "Nibble::User"

      scope :recent, -> { order(created_at: :desc, id: :desc) }

      def self.start(user, search:, matches:)
        where(created_at: ...KEPT_FOR.ago).delete_all
        create!(user:, search:, matches:).tap { |run| Jobs::ReplaceText.perform_later(run) }
      end

      def working? = %w[running undoing].include?(status)
      def undoable? = %w[done stopped].include?(status) && changes_made.any?

      def undo
        return unless undoable? && self.class.where(id:, status:).update_all(status: "undoing", updated_at: Time.current) == 1

        reload.update!(problems: [])
        Jobs::ReplaceText.perform_later(self)
      end

      def work
        case status
        when "running" then finish("done") { replace_all }
        when "undoing" then finish("undone") { undo_all }
        end
      end

      private

      def finish(state)
        yield
        self.status = state
      ensure
        self.status = "stopped" unless status == state
        save!
      end

      def replace_all
        matches.each_with_index do |(key, keys), index|
          record = find(key) or next problem(key, "It isn't there any more.")
          before = states(record)
          result = Lifecycle.call(record, :replace_text, { "search" => search, "keys" => keys }, actor: user)
          next refused(record, result) unless result.ok?

          record.reload
          changes_made << { "record" => key, "title" => title(record), "url" => Cp::Related.edit_url(record), "live" => Replace.at_once?(record, principal), "fields" => pairs(before, states(record)) }
          save! if (index % SAVE_EVERY).zero?
        end
      end

      def undo_all
        changes_made.each do |change|
          record = find(change["record"]) or next problem(change["title"], "It isn't there any more.")
          edited = edited_since(record, change["fields"])
          edited.each { |label| problem(title(record), "“#{label}” #{EDITED}", record) }
          next if edited.size == change["fields"].size

          result = Lifecycle.call(record, :restore_text, { "changes" => change["fields"] }, actor: user)
          refused(record, result) unless result.ok?
        end
      end

      def principal = @principal ||= Principal.for(user)

      def find(key)
        type, id = key.split(":", 2)
        record = Records.model(type).find_by(id:)
        record unless record&.trashed?
      end

      def states(record) = [ record.snapshot, record.try(:draft)&.data ].compact

      # A new draft is compared with the page it was started from.
      def pairs(before, after)
        after.each_with_index.flat_map { |values, index| (before[index] || before.first).then { |old| values.filter_map { |field, value| [ field, [ old[field], value ] ] if old[field] != value } } }
          .group_by(&:first).transform_values { |found| found.map(&:last).uniq }
      end

      def edited_since(record, fields)
        current = Replace.versions(record, principal)
        fields.reject { |field, found| found.any? { |_, after| current.any? { |values| values[field] == after } } }
          .keys.map { |field| record.blueprint_fields.get(field)&.display || field.humanize }
      end

      def refused(record, result) = problem(title(record), result.errors.values.flatten.first || "It couldn't be saved.", record)
      def problem(title, message, record = nil) = problems << { "title" => title, "message" => message, "url" => record && Cp::Related.edit_url(record) }
      def title(record) = Cp::Usage.new(record).title(record)
    end
  end
end
