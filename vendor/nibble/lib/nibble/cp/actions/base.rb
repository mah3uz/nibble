module Nibble
  module Cp
    module Actions
      class Base
        Outcome = Data.define(:notice, :alert, :back_to, :go_to) do
          def initialize(notice:, alert: nil, back_to: nil, go_to: nil) = super
        end

        FAILURES_SHOWN = 3

        attr_reader :kind, :name, :user, :ids, :values, :ip

        def initialize(kind, name, user:, ids: [], values: {}, ip: nil)
          @kind = kind
          @name = name
          @user = user
          @ids = Array(ids)
          @values = values
          @ip = ip
        end

        def needs_password? = false

        # The records whose links would break when they go; a kind that nothing links to has none.
        def linked = []

        def run(handle)
          raise ActiveRecord::RecordNotFound unless self.class::HANDLES.include?(handle)

          public_send(handle)
        end

        private

        def authorize!(ability, record = nil)
          raise NotAuthorized unless Access.can?(user, ability, record)
        end

        def count(number, noun) = "#{number} #{noun.pluralize(number)}"

        def each_failure(records, title:)
          records.filter_map { |record| yield(record)&.then { |message| "#{title.call(record)}: #{message}" } }
        end

        def summary(failures)
          return if failures.empty?

          more = failures.size - FAILURES_SHOWN
          [ *failures.first(FAILURES_SHOWN), ("And #{more} more." if more.positive?) ].compact.join(" ")
        end

        def report(records, noun, done, failures, **where)
          number = failures.empty? ? count(records.size, noun) : "#{records.size - failures.size} of #{count(records.size, noun)}"
          Outcome.new(notice: "#{number} #{done}.", alert: summary(failures), **where)
        end
      end
    end
  end
end
