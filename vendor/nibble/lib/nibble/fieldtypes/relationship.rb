module Nibble
  module Fieldtypes
    class Relationship < Fieldtype
      self.categories = %w[relationship]
      self.relationship = true
      self.selectable = false

      MODES = %w[auto default select typeahead stack].freeze
      DIALOG_TYPES = %w[text textarea integer].freeze

      def self.required_fields(record) = record.blueprint_definition.fields.select { |item| item.required? && item.handle != "title" }

      def self.dialog_fields(record)
        required_fields(record).select { |item| DIALOG_TYPES.include?(item.type) }
          .map { |item| { "handle" => item.handle, "display" => item.display, "type" => item.type } }
      end

      def self.dialog_target(handle, label, record)
        return unless required_fields(record).all? { |item| DIALOG_TYPES.include?(item.type) }

        { "handle" => handle, "label" => label, "fields" => dialog_fields(record) }
      end

      def self.resolver_type = raise(NotImplementedError)

      def single? = config("max_items").to_i == 1

      def pre_process(value) = Array.wrap(value)

      def process(value)
        ids = Array.wrap(value).compact_blank
        return nil if ids.empty?

        single? ? ids.first : ids
      end

      def rules
        [ "array", *("max:#{config('max_items')}" if config("max_items").to_i.positive?), "records_exist:#{scope_param}" ]
      end

      def pre_process_validatable(value) = Array.wrap(value).compact_blank

      def preload
        { "data" => summaries(field&.value), "max_items" => config("max_items"), "mode" => config("mode"), "create" => config("create"),
          "creatable" => config("create") ? creatable : [] }
      end

      def config_problems
        modes = self.class::MODES
        modes.include?(config("mode")) ? [] : [ "has mode #{config('mode').inspect}, which isn't one of #{modes.join(', ')}" ]
      end

      def pre_process_index(value) = find(value).map { |item| item.slice("id", "title", "edit_url", "status") }

      def augment(value)
        items = find(value)
        single? ? items.first : items
      end

      def import(value, ctx = nil)
        return value unless ctx

        ids = Array.wrap(value).compact_blank.map { |key| ctx.resolve(self.class.resolver_type, key) }
        single? ? ids.first : ids
      end

      def export(value, ctx = nil)
        return value unless ctx

        keys = Array.wrap(value).compact_blank.filter_map { |id| ctx.resolve(self.class.resolver_type, id) }
        single? ? keys.first : keys
      end

      def relations(value) = Array.wrap(value).compact_blank.map { |id| [ self.class.resolver_type, id ] }
      def dependencies(value) = Array.wrap(value).compact_blank.map { |id| "#{self.class.resolver_type}:#{id}" }

      def scope = {}

      def scope_param
        [ self.class.resolver_type, *scope.filter_map { |key, value| "#{key}=#{Array(value).join(";")}" if Array(value).any? } ].join(",")
      end

      private

      def summaries(value)
        ids = Array.wrap(value).compact_blank
        ids.empty? ? [] : Cp::Related.summaries(self.class.resolver_type, ids, scope:)
      end

      def find(value)
        ids = Array.wrap(value).compact_blank
        ids.empty? ? [] : Resolvers.find(self.class.resolver_type).find(ids, scope:)
      end
    end
  end
end
