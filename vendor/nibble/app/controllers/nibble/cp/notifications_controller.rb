module Nibble
  module Cp
    class NotificationsController < BaseController
      def index
        page = rows(before: params[:before].presence)
        more = page.any? && scope.where(id: ...page.last[:id]).exists?
        render json: { notifications: page, unread: scope.unread.count, more: }
      end

      def update
        params[:id] ? scope.find(params[:id]).update!(read_at: Time.current) : scope.unread.update_all(read_at: Time.current)
        render json: { notifications: rows, unread: scope.unread.count }
      end

      def destroy
        params[:id] ? scope.find(params[:id]).destroy! : scope.delete_all
        render json: { notifications: rows, unread: scope.unread.count }
      end

      private

      PAGE = 25

      def scope = Nibble::Records::Notification.where(user_id: Nibble::Current.user.id)

      def rows(before: nil)
        found = before ? scope.where(id: ...before.to_i) : scope
        found.order(id: :desc).limit(PAGE).map do |item|
          { id: item.id, kind: item.kind, at: item.created_at.utc.iso8601, read: item.read_at.present?,
            title: item.data["title"], comment: item.data["comment"] || item.data["message"], url: url_for_subject(item) }
        end
      end

      def url_for_subject(item)
        return "/cp/forms/#{item.data['form']}/submissions/#{item.subject_id}" if item.kind == "form.submitted" && item.subject_id
        return "/cp/webhooks/#{item.subject_id}/edit" if item.kind == "webhook.disabled"
        return "/cp/approvals/#{item.data['approval']}" if item.kind.start_with?("apps.approval_") && item.data["approval"]
        return "/cp/account/apps" if %w[apps.connected apps.access_changed].include?(item.kind)
        return "/cp/utilities/tasks" if item.kind == "task.failed"
        return "/cp/library/#{item.subject_id}/edit" if item.subject_type == Nibble::Records::LibraryBlock.record_type
        return nil unless item.subject_type == Nibble::Records::Entry.record_type

        entry = Nibble::Records::Entry.find_by(id: item.subject_id) or return nil
        "/cp/collections/#{entry.collection}/entries/#{entry.id}/edit"
      end
    end
  end
end
