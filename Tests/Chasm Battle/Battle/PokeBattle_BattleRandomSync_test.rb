require_relative "../../support/test_helper"

# The rolls of a battle that includes PokeBattle_BattleRandomSync, as VS Recorder and Cable Club
# battles do. A roll asks the hook to buffer a value first, then logs what it got.
class PokeBattleBattleRandomSyncTest < Minitest::Test
    # The battle's unsynced rolls, as PokeBattle_Battle's are.
    class UnsyncedBattle
        def pbRandom(_x) = :unsynced_roll
        def pbRandomSample(_array) = :unsynced_sample
    end

    # Holds a source and records each hook call in order.
    class SyncedBattle < UnsyncedBattle
        include PokeBattle_BattleRandomSync

        attr_reader :hook_calls

        def initialize(log)
            super()
            @random_source = BattleRandomSource.new(mode: :replay, log: log)
            @hook_calls = []
        end

        def source = @random_source

        private

        def pbEnsureRandomAvailable(count) = @hook_calls.push([:ensure, count])
        def pbLogRandomRoll(result) = @hook_calls.push([:log, result])
    end

    def test_a_roll_comes_from_the_source
        battle = SyncedBattle.new([4, 0])

        assert_equal [4, 0], [battle.pbRandom(10), battle.pbRandom(10)]
    end

    def test_a_roll_buffers_a_value_first_and_then_logs_it
        battle = SyncedBattle.new([4])
        battle.pbRandom(10)

        assert_equal [[:ensure, 1], [:log, 4]], battle.hook_calls
    end

    def test_a_roll_of_one_outcome_returns_zero_without_rolling
        battle = SyncedBattle.new([7])

        assert_equal [0, [], 1], [battle.pbRandom(1), battle.hook_calls, battle.source.buffered_ahead]
    end

    def test_a_sample_buffers_a_value_picks_with_it_and_logs_it
        battle = SyncedBattle.new([2])

        assert_equal [:c, [[:ensure, 1], [:log, 2]]], [battle.pbRandomSample(%i[a b c]), battle.hook_calls]
    end

    def test_a_sample_of_one_element_takes_no_roll
        battle = SyncedBattle.new([2])

        assert_equal [:only, [], 1], [battle.pbRandomSample([:only]), battle.hook_calls, battle.source.buffered_ahead]
    end

    def test_a_sample_of_no_elements_takes_no_roll
        battle = SyncedBattle.new([2])

        assert_equal [nil, [], 1], [battle.pbRandomSample([]), battle.hook_calls, battle.source.buffered_ahead]
    end

    def test_rolls_without_syncing_leave_the_source_and_hooks_alone
        battle = SyncedBattle.new([4])
        rolls = battle.pbWithoutSyncedRandom { [battle.pbRandom(10), battle.pbRandomSample(%i[a b])] }

        assert_equal [%i[unsynced_roll unsynced_sample], [], 1], [rolls, battle.hook_calls, battle.source.buffered_ahead]
    end

    def test_rolls_sync_again_after_the_block_even_if_it_raises
        battle = SyncedBattle.new([4])
        assert_raises(RuntimeError) { battle.pbWithoutSyncedRandom { raise "in the block" } }

        assert_equal 4, battle.pbRandom(10)
    end

    def test_a_nested_block_leaves_the_outer_one_unsynced
        battle = SyncedBattle.new([4])
        roll = battle.pbWithoutSyncedRandom do
            battle.pbWithoutSyncedRandom { nil }
            battle.pbRandom(10)
        end

        assert_equal :unsynced_roll, roll
    end

    def test_the_hooks_do_nothing_by_default
        battle = Class.new { include PokeBattle_BattleRandomSync }.new
        battle.instance_variable_set(:@random_source, BattleRandomSource.new(mode: :replay, log: [3]))

        assert_equal 3, battle.pbRandom(5)
    end
end
