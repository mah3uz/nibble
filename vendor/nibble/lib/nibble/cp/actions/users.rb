module Nibble
  module Cp
    module Actions
      class Users < Base
        HANDLES = %w[add_role delete].freeze

        def needs_password? = true

        def add_role
          authorize!("users.manage")
          role = Role.find_by(id: values[:role_id]) or raise ActionController::BadRequest, "choose a role"
          raise NotAuthorized if role.superuser? && !user.admin?

          each_user("given the role #{role.title}") do |target|
            before = target.roles.map(&:handle).sort
            next if before.include?(role.handle)

            target.roles << role
            AuthLog.record("roles_changed", user: target, ip:, by: user.id, from: before, to: [ *before, role.handle ].sort)
            nil
          end
        end

        def delete
          authorize!("users.manage")
          each_user("deleted") { |target| target.errors.full_messages.to_sentence unless target.destroy }
        end

        private

        def each_user(done)
          targets = User.where(id: ids).includes(:roles).to_a
          failures = each_failure(targets, title: :name.to_proc) do |target|
            next "you can't change your own account here." if target.id == user.id
            next "only an administrator can change an administrator." if target.admin? && !user.admin?

            yield target
          end
          report(targets, "user", done, failures, back_to: "/cp/users")
        end
      end
    end
  end
end
