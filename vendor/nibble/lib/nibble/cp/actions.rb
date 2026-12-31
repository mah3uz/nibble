module Nibble
  module Cp
    module Actions
      KINDS = { "collections" => "Content", "taxonomies" => "Content", "forms" => "Submissions", "redirects" => "Redirects",
                "not_found" => "NotFoundPaths", "trash" => "Trash", "users" => "Users", "jobs" => "Jobs", "library" => "SharedBlocks" }.freeze

      def self.for(resource, **context)
        kind, name = resource.to_s.split(".", 2)
        const_get(KINDS.fetch(kind) { raise ActiveRecord::RecordNotFound }).new(kind, name, **context)
      end
    end
  end
end
