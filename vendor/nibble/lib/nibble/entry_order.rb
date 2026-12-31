module Nibble
  # The order people put a collection's entries in, which is each entry's position among the others.
  module EntryOrder
    module_function

    # rows: { id:, parent_id: } in order. Answers what couldn't be moved.
    def save(collection, rows, actor:)
      entries = Records::Entry.kept.where(collection:, id: rows.pluck(:id)).index_by { |entry| entry.id.to_s }
      rows.each_with_index.filter_map do |row, position|
        entry = entries[row[:id].to_s] or next
        parent = row[:parent_id].presence&.to_i
        next if entry.position == position && entry.parent_id == parent

        result = Lifecycle.call(entry, :move, { "parent_id" => parent, "position" => position }, actor:)
        "#{entry.title}: #{result.errors.values.flatten.first}" unless result.ok?
      end
    end

    def place(collection, ids, edge, actor:)
      ids = ids.map(&:to_s)
      Records::Entry.kept.where(collection:).order(:position, :title, :id).group_by(&:locale).values.flat_map do |entries|
        moved, rest = entries.partition { |entry| ids.include?(entry.id.to_s) }
        next [] if moved.empty?

        save(collection, (edge == :top ? moved + rest : rest + moved).map { |entry| { id: entry.id, parent_id: entry.parent_id } }, actor:)
      end
    end
  end
end
