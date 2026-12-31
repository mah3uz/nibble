module Nibble
  module Cp
    module Actions
      class Redirects < Base
        HANDLES = %w[delete].freeze

        def delete
          authorize!("redirects.manage")
          report(Records::Redirect.where(id: ids).destroy_all, "redirect", "deleted", [], back_to: "/cp/redirects")
        end
      end
    end
  end
end
