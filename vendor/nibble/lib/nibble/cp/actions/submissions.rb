module Nibble
  module Cp
    module Actions
      class Submissions < Base
        HANDLES = %w[mark_handled mark_new mark_unread not_spam delete].freeze

        def mark_handled = change(handled_at: Time.current, handled_by_id: user.id)
        def mark_new = change(handled_at: nil, handled_by_id: nil)
        def mark_unread = change(read_at: nil)

        def not_spam
          authorize!("forms.#{form.handle}.edit")
          failures = each_failure(submissions, title: ->(submission) { "Submission #{submission.id}" }) do |submission|
            result = Forms::Submit.not_spam(form, submission, user:, ip:)
            case result.status
            when :rejected then "a delivery rejected it."
            when :invalid then result.errors.values.flatten.join(" ")
            when :cleared then "its values are no longer kept."
            end
          end
          report(submissions, "submission", "marked as not spam and sent on", failures, back_to: path)
        end

        def delete
          authorize!("forms.#{form.handle}.delete")
          submissions.each(&:destroy!)
          Forms::Audit.record("form.submission_deleted", user:, ip:, form: form.handle, count: submissions.size)
          report(submissions, "submission", "deleted", [], back_to: path)
        end

        private

        def form = @form ||= Forms.find(name) || raise(ActiveRecord::RecordNotFound)
        def submissions = @submissions ||= Records::FormSubmission.where(form: form.handle, id: ids).to_a
        def path = "/cp/forms/#{form.handle}"

        def change(attributes)
          authorize!("forms.#{form.handle}.edit")
          Records::FormSubmission.where(id: submissions.map(&:id)).update_all(attributes.merge(updated_at: Time.current))
          report(submissions, "submission", "updated", [], back_to: path)
        end
      end
    end
  end
end
