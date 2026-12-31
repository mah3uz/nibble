module Nibble
  class CsvImport
    # A CSV as spreadsheets really write them: with a byte order mark, semicolons or tabs, or an older encoding.
    class Table
      MAX_BYTES = 5.megabytes
      DELIMITERS = [ ",", ";", "\t" ].freeze

      attr_reader :headers, :rows

      def self.read(bytes)
        raise Error, "The file is larger than #{MAX_BYTES / 1.megabyte} MB. Split it and import the parts." if bytes.bytesize > MAX_BYTES

        text = bytes.dup.force_encoding(Encoding::UTF_8)
        text = bytes.dup.force_encoding(Encoding::Windows_1252).encode(Encoding::UTF_8, invalid: :replace, undef: :replace) unless text.valid_encoding?
        text = text.delete_prefix("\uFEFF")
        first = text.each_line.first.to_s
        lines = CSV.parse(text, col_sep: DELIMITERS.max_by { |delimiter| first.count(delimiter) }).reject { |line| line.all?(&:blank?) }
        raise Error, "The file has no rows under its headings." if lines.size < 2
        raise Error, "The file has more than #{ROW_LIMIT} rows. Split it and import the parts." if lines.size > ROW_LIMIT + 1

        new(lines.first.map(&:to_s), lines.drop(1))
      rescue CSV::MalformedCSVError
        raise Error, "The file couldn't be read as CSV. In a spreadsheet, save it as “CSV (comma separated)”."
      end

      def initialize(headers, rows)
        @headers = headers
        @rows = rows
      end
    end
  end
end
