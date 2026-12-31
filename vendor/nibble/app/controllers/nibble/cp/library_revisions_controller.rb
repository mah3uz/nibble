module Nibble
  module Cp
    class LibraryRevisionsController < RevisionsController
      private

      def load_entry
        @entry = Nibble::Records::LibraryBlock.find(params[:library_id])
        raise ActiveRecord::RecordNotFound unless @entry.kind
      end

      def ability(action) = "library.#{action}"
      def edit_path = edit_cp_library_path(@entry)
    end
  end
end
