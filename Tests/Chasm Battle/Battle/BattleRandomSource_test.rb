require_relative "../../support/test_helper"

class BattleRandomSourceTest < Minitest::Test
    def replay_source(log) = BattleRandomSource.new(mode: :replay, log: log)

    # :live_logging (VS Recorder recording) logs each roll, so :replay returns the same rolls.
    def test_a_logged_live_battle_replays_its_rolls
        live = BattleRandomSource.new(mode: :live_logging)
        rolls = [6, 6, 100, 2].map { |x| live.next(x) }
        replay = replay_source(live.log)

        assert_equal(rolls, [6, 6, 100, 2].map { |x| replay.next(x) })
    end

    def test_a_live_roll_is_below_x
        source = BattleRandomSource.new(mode: :live_logging)

        assert_equal [0, 1, 2], Array.new(50) { source.next(3) }.uniq.sort
    end

    def test_a_replayed_sample_picks_by_one_logged_roll
        source = replay_source([3, 1])

        assert_equal [:d, 1], [source.sample_from(%i[a b c d]), source.next(5)]
    end

    def test_sample_from_a_single_element_uses_no_roll
        source = replay_source([7])

        assert_equal [:only, 7], [source.sample_from([:only]), source.next(10)]
    end

    def test_buffered_ahead_counts_the_values_left_after_the_cursor
        source = replay_source([10, 20, 30])
        counts = [source.buffered_ahead]
        3.times do
            source.next(5)
            counts.push(source.buffered_ahead)
        end

        assert_equal [3, 2, 1, 0], counts
    end

    def test_sample_from_no_elements_is_nil
        assert_nil replay_source([1]).sample_from([])
    end
end
