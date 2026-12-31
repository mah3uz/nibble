require "test_helper"
require "open3"

class Nibble::DevPortsTest < ActiveSupport::TestCase
  SCRIPT = Rails.root.join("vendor/nibble/bin/dev-ports").to_s

  setup do
    @root = Pathname(Dir.mktmpdir).join("Tide_Water").tap { |root| root.join("config").mkpath }
    @vite = free_port
    @root.join("config/vite.json").write({ development: { port: @vite } }.to_json)
  end

  teardown { @root.parent.rmtree }

  def free_port = TCPServer.open("127.0.0.1", 0) { |server| server.addr[1] }

  def ports(**env)
    clean = { "PORT" => nil, "VITE_RUBY_PORT" => nil, "SITE_URL" => nil }.merge(env.transform_keys(&:to_s))
    out, err, status = Open3.capture3(clean, "ruby", SCRIPT, chdir: @root.to_s)
    assert status.success?, err
    [ out, err ]
  end

  test "with Vite's port taken both move together, to an address whose cookies are the site's own" do
    TCPServer.open("127.0.0.1", @vite) do
      out, err = ports
      port, vite = out.match(/NIBBLE_DEV_PORT=(\d+) VITE_RUBY_PORT=(\d+)/).captures.map(&:to_i)

      assert_operator vite, :>, @vite
      assert_equal vite - @vite, port - 3100
      assert_includes out, "NIBBLE_DEV_URL='http://tide-water.localhost:#{port}'"
      assert_includes err, "http://tide-water.localhost:#{port}"
    end
  end

  test "ports someone chose are kept, and the site's address follows" do
    out, = ports(PORT: "4567", VITE_RUBY_PORT: "4568", SITE_URL: "http://localhost:3100")

    assert_includes out, "NIBBLE_DEV_PORT=4567 VITE_RUBY_PORT=4568"
    assert_includes out, "NIBBLE_DEV_URL='http://localhost:4567'"
  end

  test "an address someone chose is kept" do
    assert_includes ports(PORT: "4567", SITE_URL: "https://tidewater.test").first, "NIBBLE_DEV_URL='https://tidewater.test'"
  end
end
