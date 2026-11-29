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

    # Rolling past the end raises (nil % x) rather than returning a wrong value, and marks the
    # source exhausted, which is the desync signal.
    def test_the_source_is_exhausted_only_once_a_roll_runs_past_the_end
        source = network_source([10])
        before = source.exhausted?
        source.next(5)
        after_last = source.exhausted?

        assert_raises(NoMethodError) { source.next(5) }
        assert_equal [false, false, true], [before, after_last, source.exhausted?]
    end

    def test_sample_from_picks_by_one_roll_modded_by_the_length
        source = network_source([7])

        assert_equal :d, source.sample_from(%i[a b c d])
        assert_equal 0, source.buffered_ahead
    end

    def test_sample_from_a_single_element_uses_no_roll
        source = network_source([])

        assert_equal :only, source.sample_from([:only])
        refute_predicate source, :exhausted?
    end
end
