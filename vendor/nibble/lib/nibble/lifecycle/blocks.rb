module Nibble
  class Lifecycle
    class Blocks < Entries
      ACTIONS = %w[create save publish unpublish submit approve reject trash restore purge revert discard_draft replace_asset replace_text restore_text].freeze

      def create
        invalid!(:set_handle, "isn't a shared block in the schema") unless record.kind

        record.locale ||= Nibble.config.default_locale.code
        record.status = "draft"
        record.created_by_id = actor&.id
        apply!(incoming({}), full: false)
        revision!(:save)
        emit("record.created", "changes" => diff({}, record.snapshot))
      end

      def publish
        before = record.snapshot
        snapshot = incoming(record.draft&.data || before)
        return if @was_live && record.draft.nil? && snapshot == before

        check_approval!
        from = record.status
        record.status = "published"
        record.published_at = Time.current
        apply!(snapshot, full: true)
        remove_draft!
        transition!(from, record.status)
        revision!(:publish)
        emit("record.published", "changes" => diff(before, record.snapshot))
      end

      def self.at_once?(record, principal)
        record.live? && record.workflow == "simple" && Policy.can?(principal, "library.publish", record)
      end

      def trash = trash_record!

      def restore
        invalid!(:base, "This block isn't in the trash.") unless record.trashed?

        from = record.status
        record.deleted_at = nil
        record.status = "unpublished" if from == "published"
        record.save!
        transition!(from, record.status)
        emit("record.restored")
      end

      private

      def noun = "block"
      def reviewed = "This block"
      def column_keys = []
      def check_approval! = (super unless principal.system?)
      def with_slug(snapshot) = snapshot
      def address! = nil

      def validate_fields!(snapshot, full:)
        invalid!(Library::NAME, "Name can't be blank.") if snapshot[Library::NAME].blank?
        if values.relations(snapshot).any? { |_, type, _, _| type == "block" }
          invalid!(:base, "A shared block can't hold another shared block. Make a copy of the one inside it first.")
        end

        super
      end
    end
  end
end
