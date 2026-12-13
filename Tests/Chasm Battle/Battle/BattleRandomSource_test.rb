require_relative "../../support/test_helper"

# :network_replay, Cable Club's mode: the relay server sends raw values, not yet bounded by any
# roll's x, so each roll mods its value by x.
class BattleRandomSourceTest < Minitest::Test
    def network_source(log) = BattleRandomSource.new(mode: :network_replay, log: log)

    def test_a_network_roll_mods_its_raw_value_by_x
        source = network_source([0, 1, 2, 100, 63, 5000])
        rolls = [2, 2, 100, 100, 1000, 7].map { |x| source.next(x) }

        assert_equal [0, 1, 2, 0, 63, 5000 % 7], rolls
    end

    # Cable Club's recording: the rolls, already bounded, replay where the raw values couldn't.
    def test_a_network_battles_rolls_replay_through_its_rolls_array
        rolls = []
        source = BattleRandomSource.new(mode: :network_replay, log: [7, 100, 5000], rolls: rolls)
        played = [2, 6, %i[a b c]].map { |x| x.is_a?(Array) ? source.sample_from(x) : source.next(x) }
        replay = BattleRandomSource.new(mode: :replay, log: rolls)

        assert_equal played, [replay.next(2), replay.next(6), replay.sample_from(%i[a b c])]
    end

    def test_buffered_ahead_counts_the_values_left_after_the_cursor
        source = network_source([10, 20, 30])
        counts = [source.buffered_ahead]
        3.times do
            source.next(5)
            counts.push(source.buffered_ahead)
        end

        assert_equal [3, 2, 1, 0], counts
    end

    def test_buffered_ahead_grows_as_values_arrive
        log = [10]
        source = network_source(log)
        source.next(5)
        log.push(20, 30)

        assert_equal 2, source.buffered_ahead
    end

    # It raises (nil % x) rather than returning a wrong value.
    def test_a_network_roll_past_the_end_raises
        source = network_source([10])
        source.next(5)

        assert_raises(NoMethodError) { source.next(5) }
    end

    def test_sample_from_picks_by_one_roll_modded_by_the_length
        source = network_source([7])

        assert_equal :d, source.sample_from(%i[a b c d])
        assert_equal 0, source.buffered_ahead
    end

    def test_sample_from_a_single_element_uses_no_roll
        source = network_source([7])

        assert_equal :only, source.sample_from([:only])
        assert_equal 1, source.buffered_ahead
    end

    def test_sample_from_no_elements_is_nil
        assert_nil network_source([1]).sample_from([])
    end

    # :live_logging (VS Recorder recording) logs each roll, so :replay returns the same rolls.
    def test_a_logged_live_battle_replays_its_rolls
        live = BattleRandomSource.new(mode: :live_logging)
        rolls = [6, 6, 100, 2].map { |x| live.next(x) }
        replay = BattleRandomSource.new(mode: :replay, log: live.log)

        assert_equal(rolls, [6, 6, 100, 2].map { |x| replay.next(x) })
    end

    def test_a_live_roll_is_below_x
        rolls = [BattleRandomSource.new(mode: :live_logging), BattleRandomSource.new(mode: :live_unlogged)].map do |source|
            Array.new(50) { source.next(3) }.uniq.sort
        end

        assert_equal [[0, 1, 2], [0, 1, 2]], rolls
    end

    def test_an_unlogged_live_battle_logs_nothing
        source = BattleRandomSource.new(mode: :live_unlogged)
        source.next(10)

        assert_equal [], source.log
    end
end
