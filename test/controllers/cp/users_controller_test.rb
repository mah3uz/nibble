require "test_helper"

class Nibble::Cp::UsersControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { sign_in_as users(:admin) }

  def page = JSON.parse(Nokogiri::HTML(response.body).at_css("script[data-page]").text)
  def props = page["props"]

  test "only people who manage users can reach the screens or change anyone" do
    sign_in_as users(:editor)

    get "/cp/users"
    assert_response :forbidden

    patch "/cp/users/#{users(:author).id}", params: { user: { role_ids: [ roles(:admin).id ] } }
    assert_response :forbidden
    assert_not users(:author).reload.admin?
  end

  test "inviting someone sends the set-password link instead of a password nobody chose" do
    assert_enqueued_emails 1 do
      post "/cp/users", params: { user: { name: "Ada", email_address: "Ada@Example.test", role_ids: [ roles(:author).id ] } }
    end

    invited = Nibble::User.find_by!(email_address: "ada@example.test")
    assert_equal [ "author" ], invited.roles.map(&:handle)
    assert_nil invited.last_login_at
    assert Nibble::User.find_by_token_for(:invitation, invited.generate_token_for(:invitation))
  end

  test "nobody edits their own roles, so an administrator can't quietly demote or promote themselves" do
    patch "/cp/users/#{users(:admin).id}", params: { user: { name: "Renamed", role_ids: [ roles(:author).id ] } }

    assert_equal "Renamed", users(:admin).reload.name
    assert_equal [ "admin" ], users(:admin).roles.map(&:handle)
  end

  test "a user can hold several roles and gets the union of them" do
    patch "/cp/users/#{users(:author).id}", params: { user: { role_ids: [ roles(:author).id, roles(:editor).id ] } }

    assert Nibble::Access.can?(users(:author).reload, "entries.posts.publish")
  end

  test "signing in records the last sign-in the listing shows" do
    post "/cp/session", params: { email_address: users(:editor).email_address, password: "password" }
    sign_in_as users(:admin)

    get "/cp/users"
    row = props["listing"]["rows"].find { |item| item["email_address"] == users(:editor).email_address }
    assert_not_nil row["last_login_at"]
  end

  test "the listing filters by role and searches names and addresses" do
    get "/cp/users", params: { role: "author" }
    assert_equal [ users(:author).email_address ], props["listing"]["rows"].map { |row| row["email_address"] }

    get "/cp/users", params: { q: "EDITOR@" }
    assert_equal [ users(:editor).email_address ], props["listing"]["rows"].map { |row| row["email_address"] }
  end

  test "the listing sorts descending when the list asks with dir, as every other listing does" do
    get "/cp/users", params: { sort: "email_address", dir: "desc" }
    emails = props["listing"]["rows"].map { |row| row["email_address"] }
    assert_equal "desc", props["listing"]["sort"]["direction"]
    assert_equal emails.sort.reverse, emails
  end

  test "revoking a session signs that browser out at once" do
    session = users(:editor).sessions.create!(user_agent: "Test", ip_address: "127.0.0.1")

    delete "/cp/users/#{users(:editor).id}/sessions/#{session.id}"

    assert_not Nibble::Session.exists?(session.id)
  end

  test "an administrator can't delete their own account" do
    delete "/cp/users/#{users(:admin).id}"

    assert_response :forbidden
    assert Nibble::User.exists?(users(:admin).id)
  end

  test "a role is added to several people at once, and never to the person doing it" do
    post "/cp/actions", params: { resource: "users", handle: "add_role", ids: [ users(:author).id, users(:admin).id ], values: { role_id: roles(:editor).id } }

    assert_equal %w[author editor], users(:author).reload.roles.map(&:handle).sort
    assert_equal [ "admin" ], users(:admin).reload.roles.map(&:handle)
    assert_equal "1 of 2 users given the role #{roles(:editor).title}.", flash[:notice]
    assert_match "can't change your own account", flash[:alert]
    assert Nibble::Records::AuditEntry.exists?(action: "auth.roles_changed", subject_id: users(:author).id)
  end

  test "someone who manages users but isn't an administrator can't hand out full access, or touch an administrator" do
    roles(:editor).update!(abilities: [ *roles(:editor).abilities, "users.manage" ])
    sign_in_as users(:editor)

    post "/cp/actions", params: { resource: "users", handle: "add_role", ids: [ users(:author).id ], values: { role_id: roles(:admin).id } }
    assert_response :forbidden
    assert_not users(:author).reload.admin?

    post "/cp/actions", params: { resource: "users", handle: "delete", ids: [ users(:admin).id ] }
    assert Nibble::User.exists?(users(:admin).id)

    get "/cp/users"
    assert_empty props["listing"]["rows"].find { |row| row["id"] == users(:admin).id }["actions"]
    assert_not_includes props["listing"]["actions"].first["fields"].first["options"].map { |option| option["label"] }, roles(:admin).title
  end

  test "changing several people waits for the password, as changing one does" do
    Nibble::Current.session.update!(elevated_at: 20.minutes.ago)

    post "/cp/actions", params: { resource: "users", handle: "delete", ids: [ users(:author).id ] }
    assert Nibble::User.exists?(users(:author).id)
  end

  test "an account that content names is kept, with a reason, whether it is deleted alone or with others" do
    Nibble::Records::Entry.create!(collection: "posts", blueprint: "post", title: "Written", slug: "written", locale: "en", status: "draft", author_id: users(:author).id)
    unused = Nibble::User.create!(name: "Unused", email_address: "unused@example.test", password: Nibble::User.generate_password)

    delete "/cp/users/#{users(:author).id}"
    assert_match "worked on content", flash[:alert]

    post "/cp/actions", params: { resource: "users", handle: "delete", ids: [ users(:author).id, unused.id ] }
    assert_equal "1 of 2 users deleted.", flash[:notice]
    assert_equal [ true, false ], [ users(:author).id, unused.id ].map { |id| Nibble::User.exists?(id) }
  end
end
