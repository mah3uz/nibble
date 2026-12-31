module Nibble
  module Cp
    class ActionsController < BaseController
      SHOWN = 5

      # What the person is told before several things are taken down at once.
      def usage
        records = Nibble::Cp::Actions.for(params.require(:resource), user: Nibble::Current.user, ids: params[:ids]).linked
        used = records.filter_map do |record|
          usage = Nibble::Cp::Usage.new(record).props(Nibble::Current.user)
          { title: record.title.presence || "Untitled", total: usage["total"], by: usage["items"].first(SHOWN).pluck("title") } if usage["total"].positive?
        end
        render json: { used: used.first(SHOWN), total: used.size, addresses: records.any? { |record| record.is_a?(Nibble::Records::Entry) && record.live? && record.uri.present? } }
      end

      def fields
        render json: Nibble::Cp::Actions.for(params.require(:resource), user: Nibble::Current.user).fields
      end

      def run
        actions = Nibble::Cp::Actions.for(params.require(:resource), user: Nibble::Current.user, ids: params[:ids],
          values: params[:values] || {}, ip: request.remote_ip)
        require_elevated_session if actions.needs_password?
        return if performed?

        outcome = actions.run(params[:handle].to_s)
        messages = { notice: outcome.notice, alert: outcome.alert }
        return redirect_to(outcome.go_to, **messages) if outcome.go_to

        redirect_back_or_to outcome.back_to || cp_root_path, **messages
      end
    end
  end
end
