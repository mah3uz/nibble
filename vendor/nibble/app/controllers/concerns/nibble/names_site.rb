module Nibble
  # Every Control Plane screen, signed in or not, names the site in its tab.
  module NamesSite
    extend ActiveSupport::Concern

    included { inertia_share cp_site_name: -> { Nibble.site_name } }
  end
end
