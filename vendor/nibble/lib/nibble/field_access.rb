module Nibble
  # Fields only some people may change. `edit_by: tracking` asks for the ability fields.tracking.
  module FieldAccess
    NAME = /\A[a-z][a-z0-9_]*\z/

    module_function

    def locked?(field, user)
      name = field.get("edit_by") or return false

      !Access.can?(user, "fields.#{name}")
    end

    # { name => labels of the fields it opens }, for Roles.
    def names(schema)
      blueprints = (schema.collections + schema.taxonomies).flat_map { |parent| schema.blueprints_for(parent) }.map { |item| schema.built_blueprint(item).fields }
      globals = schema.globals.map { |item| Records::GlobalSet.new(handle: item.handle).blueprint_fields }
      [ *blueprints, *globals, Records::Asset.new.blueprint_fields ].flat_map { |fields| walk(fields) }
        .group_by(&:first).transform_values { |found| found.map(&:last).uniq }.sort.to_h
    end

    def walk(fields)
      fields.flat_map do |field|
        own = field.get("edit_by") ? [ [ field.get("edit_by").to_s, field.display ] ] : []
        own + field.fieldtype.nested_fields.flat_map { |nested| walk(nested) }
      end
    end
  end
end
