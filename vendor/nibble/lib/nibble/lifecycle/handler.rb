module Nibble
  class Lifecycle
    class Handler
      attr_reader :record, :attrs, :principal, :mode, :action

      def initialize(record, attrs, principal:, mode:, action:)
        @record = record
        @attrs = attrs
        @principal = principal
        @mode = mode
        @action = action
      end

      def actor = principal.user

      def ignored = @read_only&.ignored || []

      private

      def values = @values ||= RecordValues.new(record)
      def field_handles = record.blueprint_fields.handles
      def column_keys = []

      def incoming(base)
        before = starting(base)
        values = before.merge(attrs.slice(*field_handles, *column_keys))
        return values if principal.system? || %w[replace_asset share_block].include?(action)

        (@read_only ||= ReadOnly.new(actor)).keep(record.blueprint_fields, values, before)
      end

      # A new record starts from its fields' defaults; an import reproduces its source exactly, empty fields included.
      def starting(base)
        return base.to_h unless record.new_record? && !importing?

        record.blueprint_fields.defaults.merge(base.to_h)
      end

      def importing? = mode.to_s.start_with?("import")

      def validate_fields!(snapshot, full:)
        errors = values.validate(snapshot.slice(*field_handles), full:)
        raise Invalid.new(errors) if errors.any?
      end

      def stored(snapshot) = values.process(snapshot)

      def invalid!(key, message) = raise(Invalid.new(key.to_s => [ message ]))

      def revision!(kind, snapshot = record.snapshot)
        Revisions.write(record, importing? ? :import : kind, snapshot:, actor:, grant: principal.grant,
          message: attrs["message"])
      end

      def emit(name, extra = {})
        Events.publish(name, record.event_payload.merge("actor" => principal.event_actor,
          "ip" => Current.ip, "mode" => mode&.to_s).merge(extra))
      end

      def diff(before, after) = Revisions.diff(record, before, after)

      def reverted_attrs
        revision = record.revisions.find_by(id: attrs["revision_id"]) or invalid!(:revision_id, "isn't a revision of this record")
        revision.data.slice(*field_handles, *column_keys)
      end

      def shared_block
        block = Records::LibraryBlock.live.find_by(id: attrs["block_id"]) or invalid!(:block_id, "isn't a published shared block")
        ->(values) { Nibble::Library::Copies.share(values, record.blueprint_fields, block) }
      end

      def chosen_words = Replace::Pass.new(attrs["search"].to_h, user: actor, keys: Array(attrs["keys"]))
      def earlier_words = Replace::Undo.new(attrs["changes"].to_h, user: actor)

      def change_text(edit)
        before = record.snapshot
        @attrs = edit.call(record.blueprint_fields, before)
        unchanged! if attrs == before

        save
      end

      def unchanged! = invalid!(:base, "The text has changed since you searched, so it was left as it is.")

      def replaced_assets
        %w[from to].map { |key| Records::Asset.kept.find_by(id: attrs[key]) or invalid!(key, "isn't an asset in the library") }
      end

      def trash_record!
        invalid!(:base, "This is already in the trash.") if record.trashed?
        referrers = record.referrers
        raise NeedsConfirmation.new(referrers) if referrers.any? && attrs["force"] != true

        record.deleted_at = Time.current
        record.save!(validate: false)
        emit("record.trashed")
      end

      def purge_record!
        invalid!(:base, "Move this to the trash first.") unless record.trashed?

        %w[origin_id parent_id].select { |column| record.has_attribute?(column) }
          .each { |column| record.class.where(column => record.id).update_all(column => nil) }
        Records::Relation.where(target_type: record.record_type, target_id: record.id).delete_all
        Records::Comment.where(subject_type: record.record_type, subject_id: record.id).delete_all
        Records::WorkflowTransition.where(record_type: record.record_type, record_id: record.id).delete_all
        record.destroy!
        emit("record.deleted")
      end
    end
  end
end
