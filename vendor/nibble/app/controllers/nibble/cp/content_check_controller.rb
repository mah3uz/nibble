module Nibble
  module Cp
    class ContentCheckController < BaseController
      SHOWN = 200

      before_action { raise NotAuthorized unless Nibble::ContentCheck.for?(Nibble::Current.user) }

      def show
        Nibble::ContentCheck.start if Nibble::ContentCheck.stale?
        last = Nibble::ContentCheck.last
        found = Nibble::ContentCheck.visible_to(Nibble::Current.user, last ? last["findings"] : []).group_by { |finding| finding["kind"] }
        render inertia: "cp/content_check/Index", props: {
          checked_at: last && last["at"].utc.iso8601, running: Nibble::ContentCheck.running?,
          groups: Nibble::ContentCheck::KINDS.map { |kind| { kind:, total: found.fetch(kind, []).size, rows: found.fetch(kind, []).first(SHOWN).map { |row| row.except("ability", "kind") } } }
        }
      end

      def create
        Nibble::ContentCheck.start
        redirect_to cp_content_check_path
      end
    end
  end
end
