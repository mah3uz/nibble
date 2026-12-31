module Nibble
  module Cp
    class ContentCheckController < BaseController
      before_action { raise NotAuthorized unless Nibble::ContentCheck.for?(Nibble::Current.user) }

      def show
        Nibble::ContentCheck.start if Nibble::ContentCheck.stale?
        last = Nibble::ContentCheck.last
        problems = Nibble::ContentCheck.visible_to(user, last ? last["findings"] : []).group_by { |finding| finding["kind"] }.transform_values { |found| Nibble::ContentCheck.problems(found) }
        kinds = Nibble::ContentCheck::KINDS.select { |kind| problems.key?(kind) }
        kind = kinds.include?(params[:kind]) ? params[:kind] : kinds.first
        rows = problems.fetch(kind, [])
        pages = [ (rows.size / per_page.to_f).ceil, 1 ].max
        page = params[:page].to_i.clamp(1, pages)
        render inertia: "cp/content_check/Index", props: {
          checked_at: last && last["at"].utc.iso8601, running: Nibble::ContentCheck.running?, kind:,
          tabs: kinds.map { |handle| { kind: handle, total: problems[handle].size } }, rows: rows.slice((page - 1) * per_page, per_page),
          pagination: { page:, per_page:, total: rows.size, pages:, per_page_options: Nibble::Cp::Listing::PER_PAGE_OPTIONS },
          can: { replace: Nibble::Replace.for?(user), redirect: Nibble::Access.can?(user, "redirects.manage") }
        }
      end

      def create
        Nibble::ContentCheck.start
        redirect_back_or_to cp_content_check_path
      end

      private

      def user = Nibble::Current.user

      def per_page
        requested = params[:per_page].to_i
        Nibble::Cp::Listing::PER_PAGE_OPTIONS.include?(requested) ? requested : (Nibble::UserPreferences.get(user, "listings.content_check.per_page") || 25)
      end
    end
  end
end
