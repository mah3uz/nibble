require "test_helper"

class Nibble::ProgressTest < ActiveSupport::TestCase
  test "a long job says where it is every few seconds, and a quick one says nothing" do
    now, said = 0, []
    progress = Nibble::Progress.new(said.method(:<<), clock: -> { now })
    progress.step("adding content", 3)
    3.times { progress.tick }
    assert_empty said

    now = 5
    progress.step("publishing", 200)
    100.times { progress.tick }
    now = 10
    2.times { progress.tick }
    assert_equal [ "publishing", "publishing: 101 of 200" ], said
  end

  test "nobody listening is fine, and listening ends with the block" do
    Nibble::Progress.tick
    Nibble::Progress.to(->(_line) { }) { Nibble::Progress.step("x") }
    assert_nil Nibble::Progress.step("x")
  end
end
