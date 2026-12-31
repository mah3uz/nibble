module Nibble
  module Cp
    # Global sets and menus: both change the site as soon as they're saved, so restoring one does too.
    class SettingsRevisionsController < RevisionsController
      before_action :require_elevated_session, if: -> { @entry.handle == Nibble::Integrations::HANDLE && @entry.is_a?(Nibble::Records::GlobalSet) }

      private

      def load_entry
        @kind = params[:kind] == "navigation" ? "navigation" : "globals"
        @item = Nibble.schema.find(@kind.to_sym, params[:handle]) or raise ActiveRecord::RecordNotFound
        model = @kind == "navigation" ? Nibble::Records::NavigationTree : Nibble::Records::GlobalSet
        @entry = model.find_by!(handle: @item.handle, locale: params[:locale])
      end

      def record_props = { id: @entry.id, type: @entry.record_type, title: @item["title"], path: nil, lock_version: @entry.lock_version, live: true, at_once: true }
      def ability(_action) = "#{@kind}.#{@item.handle}.edit"

      def edit_path
        locale = @entry.locale unless @entry.locale == Nibble.config.default_locale.code
        @kind == "navigation" ? edit_cp_navigation_path(@item.handle, { locale: }.compact) : edit_cp_global_path(@item.handle, { locale: }.compact)
      end

      def readable_changes(from, to)
        return super unless @kind == "navigation"

        before, after = [ from, to ].map { |data| Nibble::Cp::Readable.menu(data["tree"].to_a) }
        before == after ? {} : { "tree" => { label: "Menu", from: before, to: after } }
      end
    end
  end
end
