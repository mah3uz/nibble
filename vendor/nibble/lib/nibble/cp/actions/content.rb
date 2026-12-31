module Nibble
  module Cp
    module Actions
      class Content < Base
        ABILITIES = { "publish" => "publish", "unpublish" => "publish", "trash" => "delete", "move" => "edit", "assign_terms" => "edit", "edit_field" => "edit" }.freeze

        def run(handle)
          raise ActiveRecord::RecordNotFound unless item
          return duplicate if handle == "duplicate" && entries?
          return place(handle.delete_prefix("move_").to_sym) if %w[move_top move_bottom].include?(handle) && entries?

          action = handle.start_with?("assign_") ? "assign_terms" : handle
          suffix = ABILITIES.fetch(action) { raise ActiveRecord::RecordNotFound }
          records = scope.kept.where(id: ids).to_a
          records.each { |record| authorize!("#{prefix}.#{name}.#{suffix}", record) }

          return edit_field(records) if action == "edit_field"

          attrs = attrs_for(action, handle)
          failures = scope.transaction do
            each_failure(records, title: :title.to_proc) do |record|
              result = Lifecycle.call(record, action, attrs, actor: user)
              result.errors.values.flatten.first unless result.ok?
            end
          end
          report(records, "item", "updated", failures)
        end

        # The fields to choose from, as the editor draws them; one shown only beside another field has nothing beside it here.
        def fields
          raise ActiveRecord::RecordNotFound unless item

          authorize!("#{prefix}.#{name}.view")
          { fields: bulk_fields.map { |field| field.to_publish_h.except(*Conditions::KEYS, "read_only_when", "required_when") },
            meta: bulk_fields.to_h { |field| [ field.handle, field.meta ] } }
        end

        def linked
          raise ActiveRecord::RecordNotFound unless item

          scope.kept.where(id: ids).select { |record| Access.can?(user, "#{prefix}.#{name}.view", record) }
        end

        private

        def entries? = kind == "collections"
        def prefix = entries? ? "entries" : "terms"
        def item = entries? ? Nibble.schema.collection(name) : Nibble.schema.taxonomy(name)
        def scope = entries? ? Records::Entry.where(collection: name) : Records::Term.where(taxonomy: name)

        def duplicate
          authorize!("entries.#{name}.create")
          entry = scope.kept.find_by(id: ids.first) or raise ActiveRecord::RecordNotFound
          authorize!("entries.#{name}.view", entry)
          result = EntryDuplicate.call(entry, actor: user)
          return Outcome.new(notice: nil, alert: result.errors.values.flatten.first) unless result.ok?

          Outcome.new(notice: "Duplicated. This is the copy.", go_to: "/cp/collections/#{name}/entries/#{result.record.id}/edit")
        end

        def bulk_fields = @bulk_fields ||= Listing.new(item, user:, params: {}).bulk_fields

        def edit_field(records)
          handle = values[:field].to_s
          value = values[:value]
          value = value.to_unsafe_h if value.respond_to?(:to_unsafe_h)
          raise ActionController::BadRequest, "choose a field" unless bulk_fields.any? { |field| field.handle == handle }

          drafts = 0
          failures = each_failure(records, title: :title.to_proc) do |record|
            next "It doesn't have that field." unless record.blueprint_fields.get(handle)

            draft = entries? && record.live? && !Lifecycle::Entries.at_once?(record, Principal.for(user))
            result = entries? ? Lifecycle.call(record, :set_field, { "field" => handle, "value" => value }, actor: user) : Lifecycle.call(record, :save, { handle => value }, actor: user)
            next result.errors.values.flatten.first unless result.ok?

            drafts += 1 if draft
            nil
          end
          outcome = report(records, "item", "updated", failures)
          drafts.zero? ? outcome : outcome.with(notice: "#{outcome.notice} #{count(drafts, 'live entry')} #{drafts == 1 ? 'keeps' : 'keep'} the change as a draft.")
        end

        def place(edge)
          authorize!("entries.#{name}.edit")
          raise ActiveRecord::RecordNotFound unless item["orderable"] == true

          failures = EntryOrder.place(name, ids, edge, actor: user)
          Outcome.new(notice: failures.empty? ? "Moved to the #{edge}." : nil, alert: summary(failures))
        end

        def attrs_for(action, handle)
          case action
          when "trash" then { "force" => true, "redirect_to" => values[:redirect_to].to_s }
          when "unpublish" then { "redirect_to" => values[:redirect_to].to_s }
          when "move"
            parent = values[:parent_id].to_s
            raise ActionController::BadRequest, "choose where to move them" if parent.blank?

            { "parent_id" => parent == Listing::TOP_LEVEL ? nil : parent }
          when "assign_terms"
            term = values[:term_ids].to_s
            raise ActionController::BadRequest, "choose a term" if term.blank?

            { "field" => handle.delete_prefix("assign_"), "term_ids" => [ term ] }
          else {}
          end
        end
      end
    end
  end
end
