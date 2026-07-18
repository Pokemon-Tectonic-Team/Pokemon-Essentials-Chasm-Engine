# Isolated unit test for BattleRandomSource's :network_replay mode - no sockets,
# UI, or battle engine needed. This is the mode Cable Club uses to consume raw,
# high-entropy values pushed by the relay server: unlike :replay (VS Recorder),
# the logged values aren't pre-bounded to any particular x, so next(x) must mod
# each raw value by x itself. Directly targets the bug this phase exists to fix -
# see Tests/BattleRandomSync/no_raw_sample_test.rb for the sibling guard test.
#
# Run with `ruby network_replay_test.rb`.

require "minitest/autorun"
require File.expand_path("../../Plugins/Chasm Battle/Battle/BattleRandomSource.rb", __dir__)

class NetworkReplayTest < Minitest::Test
  def test_next_mods_raw_values_by_x
    log = [0, 1, 2, 100, 63, 5000]
    source = BattleRandomSource.new(mode: :network_replay, log: log)
    assert_equal 0, source.next(2)      # 0 % 2
    assert_equal 1, source.next(2)      # 1 % 2
    assert_equal 2, source.next(100)    # 2 % 100
    assert_equal 0, source.next(100)    # 100 % 100
    assert_equal 63, source.next(1000)  # 63 % 1000
    assert_equal 5000 % 7, source.next(7)
  end

  def test_buffered_ahead_tracks_headroom_as_cursor_advances
    log = [10, 20, 30]
    source = BattleRandomSource.new(mode: :network_replay, log: log)
    assert_equal 3, source.buffered_ahead
    source.next(5)
    assert_equal 2, source.buffered_ahead
    source.next(5)
    source.next(5)
    assert_equal 0, source.buffered_ahead
  end

  def test_buffered_ahead_grows_when_more_values_are_appended
    log = [10]
    source = BattleRandomSource.new(mode: :network_replay, log: log)
    source.next(5)
    assert_equal 0, source.buffered_ahead
    log.push(20, 30)
    assert_equal 2, source.buffered_ahead
  end

  def test_exhausted_is_false_until_a_read_runs_past_the_end
    log = [10]
    source = BattleRandomSource.new(mode: :network_replay, log: log)
    refute source.exhausted?
    source.next(5) # consumes the only logged value - still not exhausted yet
    refute source.exhausted?
    assert_raises(NoMethodError) { source.next(5) } # nil % 5 - safety-net failure, not silently wrong
    assert source.exhausted?
  end

  def test_sample_from_is_correctly_modded_per_element
    # sample_from is a single next(array.length) roll, not reservoir sampling -
    # one raw value, modded by the array's length.
    log = [7]
    source = BattleRandomSource.new(mode: :network_replay, log: log)
    result = source.sample_from([:a, :b, :c, :d]) # 7 % 4 == 3
    assert_equal :d, result
    assert_equal 0, source.buffered_ahead
  end

  def test_sample_from_single_element_array_consumes_nothing
    log = []
    source = BattleRandomSource.new(mode: :network_replay, log: log)
    result = source.sample_from([:only])
    assert_equal :only, result
    refute source.exhausted?
  end
end
