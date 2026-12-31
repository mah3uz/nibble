module Nibble
  module Cp
    class SetPreviewsController < BaseController
      def show
        file = Nibble::SetPreviews.file(params[:path]) or raise ActiveRecord::RecordNotFound
        response.headers["Content-Security-Policy"] = "default-src 'none'; style-src 'unsafe-inline'"
        expires_in 1.year, public: false
        send_file file, type: Nibble::SetPreviews.type(file), disposition: "inline"
      end
    end
  end
end
