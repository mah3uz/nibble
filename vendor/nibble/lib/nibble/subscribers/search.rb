module Nibble
  module Subscribers
    module Search
      def self.call(_name, payload)
        return if payload["draft"]
        return index_users_of(payload["id"]) if payload["type"] == "block"
        return unless %w[entry term].include?(payload["type"])

        record = Records.model(payload["type"]).find_by(id: payload["id"]) or return
        Nibble::Search.index_record(record)
      end

      # A page is found by the words of the shared blocks on it.
      def self.index_users_of(id)
        Records::Relation.where(target_type: "block", target_id: id, source_type: %w[entry term]).distinct.pluck(:source_type, :source_id)
          .group_by(&:first).each do |type, pairs|
            Records.model(type).where(id: pairs.map(&:last)).find_each { |record| Nibble::Search.index_record(record) }
          end
      end
    end
  end
end
