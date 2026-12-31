module Nibble
  # A global's field marked insertable: text names it as {global.site.phone} and shows whatever it holds.
  module Facts
    TYPES = %w[text textarea integer decimal].freeze
    PATTERN = /\{global\.([a-z0-9][a-z0-9_-]*)\.([a-z][a-z0-9_]*)\}/
    CODE = /(```.*?```|~~~.*?~~~|``.*?``|`[^`\n]*`)/m

    module_function

    def field(handle, name)
      return nil if handle == Integrations::HANDLE || !Nibble.schema.find(:globals, handle)

      field = Records::GlobalSet.blueprint_for(handle).fields.get(name)
      field if field&.insertable?
    end

    def within(locale)
      before, Current.fact_locale = Current.fact_locale, locale
      yield
    ensure
      Current.fact_locale = before
    end

    def text(field, value)
      return "" if value.nil? || value == ""

      "#{field.get('prepend')}#{field.fieldtype.display(value) || value}#{field.get('append')}"
    end

    # Code is left alone, so a sample can show a reference as it's written.
    def fill(value)
      case value
      when String then value.include?("{global.") ? value.split(CODE).map { |part| part.start_with?("`", "~~~") ? part : fill_text(part) }.join : value
      when Array then value.map { |item| fill(item) }
      when Hash then fill_node(value)
      else value
      end
    end

    # The fields a value names, as [ handle, name ], whether or not they exist.
    def named(value)
      case value
      when String then value.include?("{global.") ? value.gsub(CODE, "").scan(PATTERN).uniq : []
      when Array then value.flat_map { |item| named(item) }.uniq
      when Hash then code?(value) ? [] : named(value.values)
      else []
      end
    end

    def unknown(value) = named(value).reject { |handle, name| field(handle, name) }.map { |handle, name| "{global.#{handle}.#{name}}" }

    # The ids of the globals a value reads, through its words and its links.
    def global_ids(value, locale)
      handles = (named(value).select { |handle, name| field(handle, name) } + linked(value)).map(&:first).uniq
      handles.filter_map { |handle| set(handle, locale)&.id }
    end

    def choices
      Nibble.schema.globals.flat_map do |item|
        next [] if item.handle == Integrations::HANDLE

        fields = Records::GlobalSet.blueprint_for(item.handle, item).fields.select(&:insertable?)
        values = fields.any? ? set(item.handle)&.values.to_h : {}
        fields.filter_map do |field|
          shown = text(field, values[field.handle]).presence or next
          { "ref" => "#{item.handle}.#{field.handle}", "group" => item["title"] || item.handle.humanize, "label" => field.display, "value" => shown }
        end
      end
    end

    def fill_text(text)
      text.gsub(PATTERN) do |reference|
        handle, name = Regexp.last_match.captures
        field = field(handle, name) or next reference

        Dependencies.add("global:#{handle}")
        value(handle, field)
      end
    end

    def fill_node(node)
      return node if code?(node) || node["type"] == "set"

      node.merge({ "text" => (fill(node["text"]) if node["text"]), "content" => (fill(node["content"]) if node["content"]) }.compact)
    end

    def code?(node) = node["type"] == "codeBlock" || (node["type"] == "text" && Array(node["marks"]).any? { |mark| mark["type"] == "code" })

    def value(handle, field)
      default = Nibble.config.default_locale.code
      [ Current.fact_locale, default ].compact.uniq.each do |locale|
        shown = text(field, Records::GlobalSet.find_by(handle:, locale:)&.values&.dig(field.handle))
        return shown if shown.present?
      end
      ""
    end

    def set(handle, locale = nil)
      default = Nibble.config.default_locale.code
      Records::GlobalSet.where(handle:, locale: [ locale, default ].compact.uniq).max_by { |record| record.locale == locale ? 1 : 0 }
    end

    def linked(value)
      case value
      when Array then value.flat_map { |item| linked(item) }
      when Hash then [ GlobalLinks.parse(GlobalLinks.ref_of(value)), *linked(value.values) ].compact
      else []
      end
    end
  end
end
