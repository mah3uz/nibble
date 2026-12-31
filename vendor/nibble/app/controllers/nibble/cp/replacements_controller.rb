module Nibble
  module Cp
    class ReplacementsController < BaseController
      RECENT = 5

      before_action { raise NotAuthorized unless Nibble::Replace.for?(Nibble::Current.user) }

      def index
        found = Nibble::Replace.new(search, sources: Array(params[:in]), user: Nibble::Current.user).call if search["find"].present?
        render inertia: "cp/replacements/Index", props: {
          sources: Nibble::Replace.sources(Nibble::Current.user).map { |value, label| { value:, label: } },
          search: search.merge("in" => Array(params[:in])),
          found: found && { total: found.total, truncated: found.truncated?, limit: Nibble::Replace::LIMIT, problem: Nibble::Replace.problem(search), groups: found.truncated? ? [] : found.groups.map { |record, matches| group(record, matches) } },
          recent: runs.recent.limit(RECENT).map { |run| summary(run) }
        }
      end

      def create
        matches = params.require(:matches).permit!.to_h.transform_values { |keys| Array(keys).map(&:to_s) }.compact_blank
        raise ActionController::BadRequest if search["find"].blank? || Nibble::Replace.problem(search) || matches.empty? || matches.values.sum(&:size) > Nibble::Replace::LIMIT

        redirect_to cp_replacement_path(Nibble::Records::TextReplacement.start(Nibble::Current.user, search:, matches:))
      end

      def show
        run = runs.find(params[:id])
        render inertia: "cp/replacements/Show", props: {
          run: summary(run).merge(working: run.working?, undoable: run.undoable?, asked: run.matches.size, problems: run.problems,
            changes: run.changes_made.map { |change| change.slice("title", "url", "live") })
        }
      end

      def undo
        run = runs.find(params[:id])
        run.undo
        redirect_to cp_replacement_path(run)
      end

      private

      def runs = Nibble::Records::TextReplacement.where(user_id: Nibble::Current.user.id)

      def search
        @search ||= { "find" => params[:find].to_s, "replace" => params[:replace].to_s }
          .merge(%w[match_case whole_words links].index_with { |key| ActiveModel::Type::Boolean.new.cast(params[key]) || false })
      end

      def summary(run)
        { id: run.id, url: cp_replacement_path(run), find: run.search["find"], replace: run.search["replace"], status: run.status, changed: run.changes_made.size, at: run.created_at.utc.iso8601 }
      end

      def group(record, matches)
        { key: "#{record.record_type}:#{record.id}", title: Nibble::Cp::Usage.new(record).title(record), url: Nibble::Cp::Related.edit_url(record),
          live: Nibble::Replace.at_once?(record, Nibble::Principal.for(Nibble::Current.user)), matches: }
      end
    end
  end
end
