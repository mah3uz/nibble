module Nibble
  module Subscribers
    module Search
      def self.call(name, payload)
        return if payload["draft"] || (name == "record.created" && payload["type"] == "block")
        return index_users_of(payload["type"], payload["id"]) if %w[block global].include?(payload["type"])
        return unless %w[entry term].include?(payload["type"])

        record = Records.model(payload["type"]).find_by(id: payload["id"]) or return
        Nibble::Search.index_record(record)
      end

      # A page is found by the words of the shared blocks on it, and by those it takes from a global.
      def self.index_users_of(type, id)
        users = Records::Relation.where(target_type: type, target_id: id)
        users.where(source_type: "block").distinct.pluck(:source_id).each { |block| index_users_of("block", block) } if type == "global"
        users.where(source_type: %w[entry term]).distinct.pluck(:source_type, :source_id)
          .group_by(&:first).each do |type, pairs|
            Records.model(type).where(id: pairs.map(&:last)).find_each { |record| Nibble::Search.index_record(record) }
          end
      end
    end
  end
end
