module Nibble
  module Cp
    module Actions
      class NotFoundPaths < Base
        HANDLES = %w[dismiss].freeze

        def dismiss
          authorize!("redirects.manage")
          report(Records::NotFound.where(id: ids).destroy_all, "missing page", "dismissed", [], back_to: "/cp/404s")
        end
      end
    end
  end
end
