module Nibble
  module Cp
    class GlobalsController < BaseController
      before_action :require_elevated_page, only: :edit, if: :writes_to_pages?
      before_action :require_elevated_session, only: :update, if: :writes_to_pages?

      def index
        sets = Nibble.schema.globals.select { |item| Nibble::Access.can?(Nibble::Current.user, "globals.#{item.handle}.edit") }
        raise NotAuthorized if sets.empty?

        render inertia: "cp/globals/Index", props: {
          sets: sets.map { |item| { handle: item.handle, title: item["title"], url: "/cp/globals/#{item.handle}/edit" } }
        }
      end

      def edit
        item = Nibble.schema.find(:globals, params[:handle]) or raise ActiveRecord::RecordNotFound
        authorize!("globals.#{item.handle}.edit")
        record = global_set(item)
        blueprint = record.blueprint_definition
        fields = form_fields(blueprint.fields, record, record.values)

        render inertia: "cp/globals/Edit", props: {
          title: item["title"],
          breadcrumbs: [ { label: "Site settings", url: cp_globals_path }, { label: item["title"] } ],
          resource_key: "global",
          blueprint: blueprint.to_publish_h,
          values: fields.pre_process.values,
          field_meta: fields.meta,
          meta: { id: record.id, status: "published", live: true, lock_version: record.lock_version, permalink: nil, locale: record.locale,
                  updated_at: record.updated_at&.utc&.iso8601, updated_by: nil, workflow: "simple", workflow_status: nil },
          draft: nil,
          usage: record.persisted? ? Nibble::Cp::Usage.new(record).props(Nibble::Current.user) : nil,
          can: { edit: true, publish: false, delete: false, review: false },
          urls: { update: edit_cp_global_path(item.handle).sub("/edit", ""), publish: nil, unpublish: nil, submit: nil,
                  approve: nil, reject: nil, discard: nil, trash: nil, preview: nil,
                  versions: (cp_settings_revisions_path(kind: "globals", handle: item.handle, locale: record.locale) if record.persisted?),
                  listing: cp_globals_path, create_another: nil }
        }
      end

      def update
        item = Nibble.schema.find(:globals, params[:handle]) or raise ActiveRecord::RecordNotFound
        authorize!("globals.#{item.handle}.edit")
        result = Nibble::Lifecycle.call(global_set(item), :save, attrs, actor: Nibble::Current.user)
        return redirect_back_or_to(edit_cp_global_path(item.handle), inertia: { errors: result.errors.transform_values { |messages| Array(messages).first } }) unless result.ok?

        redirect_to edit_cp_global_path(item.handle), notice: "Saved."
      end

      private

      # Integrations puts code on every live page, so it asks for the password again, as users and roles do.
      def writes_to_pages? = params[:handle] == Nibble::Integrations::HANDLE

      def global_set(item)
        locale = params[:locale].presence || Nibble.config.default_locale.code
        Nibble::Records::GlobalSet.find_or_initialize_by(handle: item.handle, locale:)
      end

      def attrs
        raw = params.fetch(:global, {})
        (raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw).to_h
      end
    end
  end
end
