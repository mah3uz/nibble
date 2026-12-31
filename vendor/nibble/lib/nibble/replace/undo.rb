module Nibble
  class Replace
    # Puts back each field that still holds what a run left in it; one edited since is left alone.
    class Undo
      def initialize(changes, user:)
        @changes = changes
        @user = user
      end

      def call(fields, values)
        fields.each_with_object(values.dup) do |field, restored|
          pair = @changes[field.handle]&.find { |_, after| after == values[field.handle] }
          next if pair.nil? || (@user && FieldAccess.locked?(field, @user))

          pair.first.nil? ? restored.delete(field.handle) : restored[field.handle] = pair.first
        end
      end
    end
  end
end
