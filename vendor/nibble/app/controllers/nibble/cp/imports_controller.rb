module Nibble
  module Cp
    class ImportsController < BaseController
      SAMPLES = 3

      before_action :load_upload, only: %i[show update]

      def new
        load_item(params.require(:resource))
        render inertia: "cp/imports/New", props: list
      end

      def create
        load_item(params.require(:resource))
        upload = Nibble::CsvImport::Upload.store(params[:resource], params.require(:file), user: Nibble::Current.user)
        redirect_to cp_import_path(upload.token)
      rescue Nibble::Error => error
        redirect_to new_cp_import_path(resource: params[:resource]), inertia: { errors: { file: error.message } }
      end

      def show
        state = @upload.state
        columns = Nibble::CsvImport.columns(@item, user: Nibble::Current.user)
        render inertia: "cp/imports/Show", props: list.merge(
          url: cp_import_path(@upload.token), filename: state["filename"], stage: state["stage"], error: state["error"], report: state["report"], total: state["rows"].size,
          headers: state["headers"].each_with_index.map { |header, index| { name: header.presence || "Column #{index + 1}", samples: state["rows"].filter_map { |row| row[index].presence&.truncate(60) }.first(SAMPLES) } },
          columns: columns.map { |column| { handle: column.handle, label: column.label } },
          keys: [ Nibble::CsvImport::ID, *Nibble::CsvImport.keys(columns).map(&:handle) ],
          mapping: state["mapping"] || Nibble::CsvImport.guess(state["headers"], columns), identity: state["key"]
        )
      end

      def update
        importing = params[:confirm] == "1" && @upload.state["stage"] == "checked"
        if importing
          @upload.start("importing")
        elsif %w[matching checked].include?(@upload.state["stage"])
          mapping = params.fetch(:mapping, {}).permit(*@upload.state["headers"].each_index.map(&:to_s)).to_h.compact_blank
          @upload.start("checking", "mapping" => mapping, "key" => params[:key].to_s, "report" => nil)
        end
        redirect_to cp_import_path(@upload.token)
      end

      private

      def load_upload
        @upload = Nibble::CsvImport::Upload.find(params[:id], user: Nibble::Current.user)
        load_item(@upload.state["resource"])
      end

      def load_item(resource)
        kind, handle = resource.to_s.split(".", 2)
        @item = (kind == "collections" ? Nibble.schema.collection(handle) : Nibble.schema.taxonomy(handle)) or raise ActiveRecord::RecordNotFound
        raise NotAuthorized unless Nibble::Cp::Listing.new(@item, user: Nibble::Current.user).importable?
      end

      def list
        entries = @item.kind == "collections"
        { list: { resource: "#{entries ? 'collections' : 'taxonomies'}.#{@item.handle}", title: @item["title"], entries:,
                  url: entries ? "/cp/collections/#{@item.handle}" : "/cp/taxonomies/#{@item.handle}" } }
      end
    end
  end
end
