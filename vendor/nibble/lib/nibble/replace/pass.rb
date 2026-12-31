module Nibble
  class Replace
    # One trip through a record's text. Without chosen keys it lists every match; with them it changes only those.
    class Pass
      AROUND = 60
      WORD = '[\p{L}\p{N}_]'.freeze
      PROTECTED = %r!\{global\.[^}]*\}|\b(?:https?|nibble)://[^\s)>"']+|\]\([^)]*\)|^\[[^\]\n]+\]:[ \t]*\S+|</?[a-z][^>]*>|[\w.+-]+@[\w-]+\.[\w.-]+|(?-i:\b[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}\b)(?:/[^\s)>\"']*)?!i

      attr_reader :found

      def initialize(options, user:, keys: nil)
        @replacement = options["replace"].to_s
        @address = Address.new(options["find"]) if options["links"]
        @pattern = pattern(options)
        @user = user
        @keys = keys&.to_set
      end

      def call(fields, values)
        @root = values
        @found = []
        @seen = Hash.new(0)
        @path = []
        fields(fields, values)
      end

      # Fieldtypes call these from edit_text: `fields` for the rows inside them, `text` for a string, `edits` for text in pieces, `link`
      # for an address. A pass changes either words or links, so the other kind comes back as it was.
      def fields(fields, values)
        fields.reject { |field| locked?(field, values) }.each_with_object(values.dup) do |field, edited|
          next unless values[field.handle]

          @path.push(field)
          edited[field.handle] = field.fieldtype.edit_text(values[field.handle], self)
          @path.pop
        end
      end

      def text(value)
        return value unless value.is_a?(String)

        edits(value).reverse_each.with_object(value.dup) { |(from, to, words), edited| edited[from...to] = words }
      end

      def links? = @address.present?

      def link(href, words: "", full: false)
        return href unless links? && href.is_a?(String) && @address.match?(href)

        replacement = @address.replace(href, @replacement)
        replacement = URI.join(Nibble.config.url.to_s, replacement).to_s if full && replacement.start_with?("/")
        return href if replacement == href

        key = note([ href, words ].join("\0"), 0, before: words.present? ? "#{words} → " : "", match: href)
        @keys&.include?(key) ? replacement : href
      end

      def edits(text)
        return [] if links?

        kept = ranges(text, PROTECTED)
        ranges(text, @pattern).filter_map do |from, to|
          next if text[from...to] == @replacement || kept.any? { |start, stop| from < stop && to > start }

          key = note(text, from, before: text[0...from].last(AROUND), match: text[from...to], after: text[to..].first(AROUND))
          [ from, to, @replacement ] if @keys&.include?(key)
        end
      end

      private

      def pattern(options)
        words = Regexp.escape(options["find"].to_s)
        words = "(?<!#{WORD})#{words}(?!#{WORD})" if options["whole_words"]
        Regexp.new(words, options["match_case"] ? nil : Regexp::IGNORECASE)
      end

      def ranges(text, pattern)
        found = []
        text.scan(pattern) { found << Regexp.last_match.offset(0) }
        found
      end

      # Named by the passage it's in, so a passage edited since it was listed no longer answers to its key.
      def note(text, from, before:, match:, after: "")
        base = Digest::SHA256.hexdigest([ *@path.map(&:handle), text, from ].join("\0")).first(16)
        key = "#{base}-#{@seen[base] += 1}"
        @found << { "key" => key, "field" => @path.map(&:display).join(" › "), "before" => before, "match" => match, "after" => after }
        key
      end

      def locked?(field, values)
        field.computed? || field.read_only?(values, root_values: @root) || (@user && FieldAccess.locked?(field, @user))
      end
    end
  end
end
