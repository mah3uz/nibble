module Nibble
  module Cp
    class ActionsController < BaseController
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
