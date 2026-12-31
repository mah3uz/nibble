module Nibble
  module Cp
    class TrashController < BaseController
      def index
        authorize!("trash.view")
        listing = Nibble::Cp::TrashListing.new(user: Nibble::Current.user, params:)
        render inertia: "cp/trash/Index", props: { listing: listing.props, empty: listing.empty? }
      end

      def restore = act(:restore, "Restored.")
      def purge = act(:purge, "Deleted for good.")

      private

      def act(action, notice)
        result = Nibble::Lifecycle.call(find_record, action, actor: Nibble::Current.user)
        raise NotAuthorized if result.forbidden?

        redirect_back_or_to cp_trash_index_path, **(result.ok? ? { notice: } : { alert: result.errors.values.flatten.first })
      end

      def find_record
        type, id = params[:id].split("-", 2)
        raise ActiveRecord::RecordNotFound unless %w[entry term block asset].include?(type)

        Nibble::Records.model(type).where.not(deleted_at: nil).find(id)
      end
    end
  end
end
