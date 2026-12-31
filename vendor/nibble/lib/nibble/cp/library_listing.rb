module Nibble
  module Cp
    class LibraryListing
      SORTABLE = %w[title set_handle status used_by updated_at].freeze

      attr_reader :user, :params

      def initialize(user:, params: {})
        @user = user
        @params = (params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h).with_indifferent_access
      end

      def props
        scope = relation
        total = scope.count
        blocks = ordered(scope).offset((page - 1) * per_page).limit(per_page).to_a
        used = Usage.counts("block", blocks.map(&:id))
        {
          "handle" => "library",
          "preference_key" => "library",
          "label" => "shared blocks",
          "rows" => blocks.map { |block| row(block, used.fetch(block.id, 0)) },
          "columns" => columns,
          "filters" => filters,
          "search" => { "enabled" => true, "placeholder" => "Search the library…", "value" => params[:q].to_s },
          "sort" => { "column" => sort_column, "direction" => sort_direction, "disabled_reason" => nil },
          "pagination" => { "page" => page, "per_page" => per_page, "total" => total,
                            "pages" => [ (total / per_page.to_f).ceil, 1 ].max, "per_page_options" => Listing::PER_PAGE_OPTIONS },
          "actions" => actions,
          "presets" => [],
          "create" => nil
        }
      end

      private

      def columns
        [ column("title", "Name", "title"), column("set_handle", "Kind", "text"), column("status", "Status", "status"),
          column("used_by", "Used by", "number"), column("updated_at", "Updated", "date") ]
      end

      def column(handle, label, type)
        { "handle" => handle, "label" => label, "sortable" => true, "visible" => saved_columns.nil? || saved_columns.include?(handle), "default" => true, "type" => type }
      end

      def saved_columns = @saved_columns ||= Nibble::UserPreferences.get(user, "listings.library.columns").presence

      def relation
        blocks = Records::LibraryBlock.kept
        blocks = blocks.where(set_handle: params[:kind]) if params[:kind].present?
        blocks = blocks.where(status: params[:status]) if params[:status].present?
        blocks = blocks.where(locale: params[:locale]) if params[:locale].present?
        return blocks if params[:q].blank?

        blocks.where(Records::LibraryBlock.arel_table[:title].lower.matches("%#{Records::LibraryBlock.sanitize_sql_like(params[:q].to_s.downcase)}%"))
      end

      def ordered(scope)
        return scope.order(sort_column => sort_direction.to_sym, id: :asc) unless sort_column == "used_by"

        count = Arel::Nodes::Grouping.new(Usage.count_for_each(Records::LibraryBlock))
        scope.order(sort_direction == "desc" ? count.desc : count.asc, title: :asc)
      end

      def filters
        kinds = Library.kinds.values.sort_by(&:title).map { |kind| { "value" => kind.handle, "label" => kind.title } }
        statuses = Records::LibraryBlock::STATUSES.map { |status| { "value" => status, "label" => status.humanize } }
        locales = Nibble.config.locales.map { |locale| { "value" => locale.code, "label" => locale.code } }
        [ select("kind", "Kind", kinds), select("status", "Status", statuses), *(select("locale", "Language", locales) if locales.size > 1) ]
      end

      def select(handle, label, options) = { "handle" => handle, "label" => label, "type" => "select", "value" => params[handle], "options" => options }

      def actions
        list = []
        if can?("publish")
          list << action("publish", "Publish", nil)
          list << action("unpublish", "Unpublish", "Unpublish {count} selected? Pages leave them out.")
        end
        list << action("trash", "Move to trash", "Move {count} selected to the trash? Pages that use them leave them out.", dangerous: true) if can?("delete")
        list
      end

      def action(handle, label, confirm, dangerous: false)
        { "handle" => handle, "label" => label, "confirm" => confirm, "dangerous" => dangerous, "bulk" => true, "fields" => [] }
      end

      def row(block, used)
        { "id" => block.id, "title" => block.title, "set_handle" => block.kind&.title || block.set_handle.humanize, "status" => block.status,
          "used_by" => used, "updated_at" => block.updated_at.utc.iso8601, "actions" => row_actions(block), "edit_url" => "/cp/library/#{block.id}/edit" }
      end

      def row_actions(block)
        [ *("publish" if can?("publish") && block.status != "published"), *("unpublish" if can?("publish") && block.status == "published"),
          *("trash" if can?("delete")) ]
      end

      def can?(action) = Access.can?(user, "library.#{action}")
      def sort_column = SORTABLE.include?(params[:sort]) ? params[:sort] : "title"
      def sort_direction = params[:dir] == "desc" ? "desc" : "asc"
      def page = [ params[:page].to_i, 1 ].max

      def per_page
        requested = params[:per_page].to_i
        Listing::PER_PAGE_OPTIONS.include?(requested) ? requested : (Nibble::UserPreferences.get(user, "listings.library.per_page") || 25)
      end
    end
  end
end
