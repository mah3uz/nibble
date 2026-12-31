module Nibble
  module Operations
    module Library
      LIVE = %w[publish unpublish trash approve reject].freeze
      TRANSITIONS = %w[publish unpublish submit approve reject discard_draft trash restore revert].freeze
      DATA = { "type" => "object", "description" => "The block's fields, and library_name: the name editors find it by. describe_schema with kind library lists them." }.freeze

      module_function

      def operations
        [
          Operation.new(name: "list_library", title: "List shared blocks", read_only: true, destructive: false, needs: %w[library read],
            handler: method(:list), description: "Blocks kept once and shown on many pages, alphabetical, with how many places use each.",
            input: Operations.schema(Operations.page_input("set" => { "type" => "string", "description" => "Only blocks of this kind" },
              "locale" => { "type" => "string" }))),
          Operation.new(name: "get_library_block", title: "Read a shared block", read_only: true, destructive: false, needs: %w[library read],
            handler: method(:get), description: "One shared block as you would edit it: its draft if it has one, and the lock_version to send with a change.",
            input: Operations.schema({ "id" => { "type" => "integer" } }, %w[id])),
          Operation.new(name: "create_library_block", title: "Create a shared block", read_only: false, destructive: false, needs: %w[library write],
            handler: method(:create), description: "Create a shared block as a draft. Pages show it once it's published; put it on a page as a row with its type and shared: its id.",
            input: Operations.schema({ "set" => { "type" => "string" }, "locale" => { "type" => "string" }, "data" => DATA }, %w[set data], write: true)),
          Operation.new(name: "update_library_block", title: "Change a shared block", read_only: false, destructive: false, needs: %w[library write],
            handler: method(:update), description: "Change some fields of a shared block. A live one gets a draft, so no page changes until it's published.",
            input: Operations.schema({ "id" => { "type" => "integer" }, "lock_version" => { "type" => "integer", "description" => "From get_library_block" },
                                       "data" => DATA }, %w[id lock_version data], write: true)),
          Operation.new(name: "transition_library_block", title: "Publish, review or trash a shared block", read_only: false, destructive: true,
            needs: %w[library write], handler: method(:transition), consequential: ->(input) { LIVE.include?(input["action"]) },
            description: "Move a shared block through its life. Each step shows on every page that uses it.",
            input: Operations.schema({ "id" => { "type" => "integer" }, "action" => { "type" => "string", "enum" => TRANSITIONS },
                                       "lock_version" => { "type" => "integer" }, "comment" => { "type" => "string" }, "revision_id" => { "type" => "integer" } },
              %w[id action], write: true))
        ]
      end

      def list(input, caller)
        Operations.require!(caller.principal, "library.view")
        per_page = input["per_page"] || 20
        page = [ input["page"].to_i, 1 ].max
        scope = Records::LibraryBlock.kept.where(locale: Operations.locale!(input["locale"]))
        scope = scope.where(set_handle: kind!(input["set"]).handle) if input["set"]
        blocks = scope.order(:title, :id).offset((page - 1) * per_page).limit(per_page).to_a
        used = Cp::Usage.counts("block", blocks.map(&:id))
        { "blocks" => blocks.map { |block| { "id" => block.id, "set" => block.set_handle, "name" => block.title, "status" => block.status, "used_by" => used.fetch(block.id, 0) } },
          "page" => { "current_page" => page, "per_page" => per_page, "total" => scope.count } }
      end

      def get(input, caller)
        block = find!(input["id"])
        Operations.require!(caller.principal, "library.view")
        Editable.block(block, site: caller.site)
      end

      def create(input, caller)
        block = Records::LibraryBlock.new(set_handle: kind!(input["set"]).handle, locale: Operations.locale!(input["locale"]))
        written(Operations.change!(block, :create, Editable.incoming(block.blueprint_fields, input["data"]), caller), caller, "created")
      end

      def update(input, caller)
        block = find!(input["id"])
        attrs = Editable.incoming(block.blueprint_fields, input["data"]).merge("lock_version" => input["lock_version"])
        written(Operations.change!(block, :save, attrs, caller), caller, block.live? ? "saved as a draft" : "saved")
      end

      def transition(input, caller)
        block = find!(input["id"], trashed: input["action"] == "restore")
        written(Operations.change!(block, input["action"], input.slice("lock_version", "comment", "revision_id").compact, caller), caller, input["action"])
      end

      def written(result, caller, what)
        Editable.block(result.record.reload, site: caller.site).merge("result" => what, "site" => caller.site, **Operations.ignored(result))
      end

      def find!(id, trashed: false)
        (trashed ? Records::LibraryBlock.all : Records::LibraryBlock.kept).find_by(id:) or Operations.not_found!("shared block #{id}")
      end

      def kind!(handle)
        Nibble::Library.find(handle) or raise Failure.new("not_found", "no shared block kind called #{handle}", status: :not_found, hint: "describe_site lists them under library")
      end
    end
  end
end
