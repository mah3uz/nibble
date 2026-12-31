module Nibble
  module Cp
    class LibraryController < BaseController
      OPTIONS = 50

      before_action :load_block, except: %i[index options new create share]

      def index
        authorize!("library.view")
        listing = Nibble::Cp::LibraryListing.new(user: Nibble::Current.user, params:)
        kinds = Nibble::Library.kinds.values.sort_by(&:title).map { |kind| { handle: kind.handle, title: kind.title, icon: kind.icon, url: new_cp_library_path(set: kind.handle) } }
        render inertia: "cp/library/Index", props: { listing: listing.props, kinds: can?("edit") ? kinds : [] }
      end

      # What a page can choose from: any status, since a page may be written before its shared block is ready.
      def options
        authorize!("library.view")
        found = Nibble::Resolvers.find("block").search(query: params[:q].to_s.strip, limit: OPTIONS,
          scope: { "sets" => Array(params[:sets]).map(&:to_s), "locale" => params[:locale].to_s })
        render json: { data: Nibble::Cp::Related.summaries("block", found.pluck("id")) }
      end

      def new
        authorize!("library.edit")
        render inertia: "cp/library/Edit", props: editor_props(new_block)
      end

      def create
        authorize!("library.edit")
        block = new_block
        result = Nibble::Lifecycle.call(block, :create, attrs, actor: Nibble::Current.user)
        return redirect_back_or_to(new_cp_library_path(set: block.set_handle), inertia: { errors: messages(result) }) unless result.ok?

        redirect_to edit_cp_library_path(block), notice: "Shared block created."
      end

      # A page's own block, moved to the library. It goes live at once where that is allowed, so the page can use it.
      def share
        authorize!("library.edit")
        block = new_block
        result = nil
        Nibble::Records::LibraryBlock.transaction do
          result = Nibble::Lifecycle.call(block, :create, shared_values.merge(Nibble::Library::NAME => params[:name].to_s.strip), actor: Nibble::Current.user)
          if result.ok? && block.workflow == "simple" && can?("publish")
            result = Nibble::Lifecycle.call(block, :publish, {}, actor: Nibble::Current.user)
          end
          raise ActiveRecord::Rollback unless result.ok?
        end
        return render(json: { errors: messages(result) }, status: :unprocessable_entity) unless result.ok?

        render json: { data: Nibble::Cp::Related.summaries("block", [ block.id.to_s ]).first, copies: copies(block).size }, status: :created
      end

      def share_copies
        authorize!("library.edit")
        found = copies(@block)
        failures = found.filter_map do |record|
          result = Nibble::Lifecycle.call(record, :share_block, { "block_id" => @block.id }, actor: Nibble::Current.user)
          "#{record.try(:title).presence || record.try(:handle)}: #{result.errors.values.flatten.first}" unless result.ok?
        end
        render json: { changed: found.size - failures.size, failures: }
      end

      # The live content as a page's own block would hold it, for a page that wants a copy.
      def content
        authorize!("library.view")
        fields = @block.shown_fields.add_values(@block.values)
        render json: { values: fields.pre_process.values, meta: fields.meta }
      end

      def edit
        authorize!("library.view")
        render inertia: "cp/library/Edit", props: editor_props(@block)
      end

      def update = run(:save, "Saved.")
      def publish = run(:publish, "Published.")
      def unpublish = run(:unpublish, "Unpublished. Pages leave it out until it's published again.")
      def submit = run(:submit, "Sent for review.")
      def approve = run(:approve, "Approved.")
      def reject = run(:reject, "Sent back for changes.")
      def discard_draft = run(:discard_draft, "Draft discarded.")

      def trash
        authorize!("library.delete")
        result = Nibble::Lifecycle.call(@block, :trash, attrs, actor: Nibble::Current.user)
        if result.needs_confirmation?
          return redirect_to(edit_cp_library_path(@block), alert: "This block is in use. Pages leave it out if you delete it, so confirm that first.")
        end
        return redirect_back_or_to(edit_cp_library_path(@block), inertia: { errors: messages(result) }) unless result.ok?

        redirect_to cp_library_index_path, notice: "Moved to the trash."
      end

      private

      def run(action, notice)
        authorize!(Nibble::Policy.ability(@block, action))
        result = Nibble::Lifecycle.call(@block, action, attrs, actor: Nibble::Current.user)
        return redirect_back_or_to(edit_cp_library_path(@block), inertia: { errors: messages(result) }) unless result.ok?

        redirect_to edit_cp_library_path(@block), notice:
      end

      def load_block
        @block = Nibble::Records::LibraryBlock.find(params[:id])
        raise ActiveRecord::RecordNotFound unless @block.kind
      end

      def new_block
        kind = Nibble::Library.find(params[:set]) or raise ActiveRecord::RecordNotFound
        Nibble::Records::LibraryBlock.new(set_handle: kind.handle, locale: params[:locale].presence || Nibble.config.default_locale.code)
      end

      # A page would lose a block that isn't live, so only a published one is offered in place of its copies.
      def copies(block)
        return [] unless block.live?

        Nibble::Library::Copies.of(block, except: params[:page].presence)
          .select { |record| Nibble::Access.can?(Nibble::Current.user, Nibble::Policy.ability(record, "share_block"), record) }
      end

      def can?(action) = Nibble::Access.can?(Nibble::Current.user, "library.#{action}")
      def messages(result) = result.errors.transform_values { |messages| Array(messages).first }

      def attrs = hash_param(:block)
      def shared_values = hash_param(:values).except(Nibble::Library::NAME)

      def hash_param(key)
        raw = params.fetch(key, {})
        (raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw).to_h
      end

      def editor_props(block)
        fields = form_fields(block.blueprint_fields, block, block.draft&.data || (block.persisted? ? block.snapshot : {}))
        {
          title: block.title.presence || "New #{block.kind.title.downcase}",
          kind: { title: block.kind.title, icon: block.kind.icon },
          breadcrumbs: [ { label: "Library", url: cp_library_index_path } ],
          resource_key: "block",
          blueprint: block.blueprint_definition.to_publish_h,
          values: fields.pre_process.values.merge("lock_version" => block.lock_version),
          field_meta: fields.meta,
          meta: { id: block.id, status: block.status, live: block.live?, lock_version: block.lock_version, permalink: nil, locale: block.locale,
                  updated_at: block.updated_at&.utc&.iso8601, updated_by: block.updated_by_id && Nibble::User.find_by(id: block.updated_by_id)&.name,
                  workflow: block.workflow, workflow_status: block.draft&.workflow_status },
          draft: draft_props(block),
          usage: block.persisted? ? Nibble::Cp::Usage.new(block).props(Nibble::Current.user) : nil,
          can: { edit: can?("edit"), publish: can?("publish"), delete: can?("delete"), review: can?("approve") },
          urls: urls(block)
        }
      end

      def draft_props(block)
        draft = block.draft or return nil

        { updated_at: draft.updated_at.utc.iso8601, user: draft.author&.name,
          stale: block.revisions.where(kind: "publish").where.not(created_at: ..draft.created_at).exists? }
      end

      def urls(block)
        create = new_cp_library_path(set: block.set_handle, locale: block.locale)
        actions = %i[publish unpublish submit approve reject trash]
        none = { discard: nil, versions: nil, preview: nil, comments: nil, listing: cp_library_index_path, create_another: create }
        return none.merge(actions.index_with(nil), update: cp_library_index_path(set: block.set_handle, locale: block.locale), create_another: nil) unless block.persisted?

        member = cp_library_path(block)
        none.merge(actions.index_with { |action| "#{member}/#{action}" }, update: member, discard: "#{member}/draft", versions: "#{member}/revisions")
      end
    end
  end
end
