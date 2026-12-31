module Nibble
  module Records
    class LibraryBlock < Nibble::ApplicationRecord
      self.table_name = "library_blocks"
      include Content

      STATUSES = %w[draft in_review approved published unpublished].freeze

      def self.record_type = "block"

      scope :kept, -> { where(deleted_at: nil) }
      scope :live, -> { kept.where(status: "published") }

      before_validation { self.uuid ||= SecureRandom.uuid }
      before_validation :take_slug

      validates :status, inclusion: { in: STATUSES }
      validates :title, presence: true
      validate { errors.add(:set_handle, "isn't a shared block in the schema") unless kind }

      def kind = Library.find(set_handle)
      def blueprint_item = kind&.item
      def blueprint_definition = Blueprint.for(blueprint_item)
      # A set can leave the schema while its blocks stay, so what still lists them finds no fields rather than an error.
      def blueprint_fields = kind ? blueprint_definition.fields : Fields.new([])
      def shown_fields = blueprint_fields.except(Library::NAME)

      def workflow = kind&.workflow || "simple"
      def live? = status == "published" && deleted_at.nil?
      def uri = nil

      def values = data.to_h.merge(Library::NAME => title)
      def snapshot = values

      def assign_snapshot(snapshot)
        snapshot = snapshot.stringify_keys
        self.title = snapshot[Library::NAME]
        self.data = snapshot.except(Library::NAME)
      end

      def event_payload = super.merge("set" => set_handle)

      private

      # Fixed once given: packages and migrations find a block by it, so renaming the block doesn't move it.
      def take_slug
        return if deleted_at || (slug.present? && !slug_taken?(slug))

        base = slug.presence || title.to_s.parameterize.presence || "block"
        self.slug = [ base, *(2..).lazy.map { |number| "#{base}-#{number}" }.first(1000) ].find { |candidate| !slug_taken?(candidate) }
      end

      def slug_taken?(candidate) = self.class.kept.where(set_handle:, locale:, slug: candidate).where.not(id:).exists?
    end
  end
end
