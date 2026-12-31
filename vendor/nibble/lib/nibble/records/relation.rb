module Nibble
  module Records
    class Relation < Nibble::ApplicationRecord
      self.table_name = "relations"
      include TypedPolymorphism

      belongs_to :source, polymorphic: true

      scope :in_use, -> {
        trashed = [ Entry, Term, LibraryBlock, Asset ].map { |model| [ model.record_type, model.where.not(deleted_at: nil).select(:id) ] }
        itself = arel_table[:source_type].eq(arel_table[:target_type]).and(arel_table[:source_id].eq(arel_table[:target_id]))
        trashed.reduce(where.not(itself)) { |scope, (type, ids)| scope.where.not(source_type: type, source_id: ids) }
      }
    end
  end
end
