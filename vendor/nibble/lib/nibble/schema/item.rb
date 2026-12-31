module Nibble
  class Schema
    Item = Data.define(:kind, :handle, :parent, :path, :layer, :data) do
      def key = [ kind, parent, handle ].compact.join("/")

      def [](name) = data[name.to_s]

      # Until someone puts them in order, entries that can be are listed by title.
      def sorts = Array(data["sort"].presence || (%w[position:asc title:asc] if data["orderable"] == true))
    end
  end
end
