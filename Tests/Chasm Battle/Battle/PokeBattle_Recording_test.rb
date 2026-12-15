require_relative "../../support/test_helper"

# A VS Recorder battle's rolls: the recording logs them, and its replay takes them back in order.
class BattleRecordingRollsTest < Minitest::Test
    # Stands in for PokeBattle_Battle's unsynced rolls.
    class UnsyncedBattle
        def pbRandom(_x) = :unsynced_roll
    end

    # The recorder's rolls, without building a battle.
    class Recorder < UnsyncedBattle
        include PokeBattle_BattleRecorder

        def initialize # rubocop:disable Lint/MissingSuper -- skips the recorder's initialize, which builds a battle
            @random = []
            @random_log = []
            @random_source = BattleRandomSource.new(mode: :live_logging, log: @random)
        end
    end

    # The replayer's rolls, without opening a recording.
    class Replayer < UnsyncedBattle
        include PokeBattle_BattleReplayer

        def initialize(random) # rubocop:disable Lint/MissingSuper -- skips the replayer's initialize, which opens a recording
            @random = random
            @random_log = []
            @random_source = BattleRandomSource.new(mode: :replay, log: @random)
        end
    end

    def test_a_replay_takes_the_recorded_rolls_in_order
        recorder = Recorder.new
        rolls = [6, 100, 2].map { |x| recorder.pbRandom(x) }
        replayer = Replayer.new(recorder.random)

        assert_equal(rolls, [6, 100, 2].map { |x| replayer.pbRandom(x) })
    end

    def test_each_roll_is_logged_with_its_caller
        recorder = Recorder.new
        roll = recorder.pbRandom(10)

        assert_equal 1, recorder.random_log.length
        assert recorder.random_log[0].start_with?("#{roll}#{$/}")
    end

    # Rolls kept off the battle's source, such as the AI's, stay out of the recording.
    def test_rolls_without_syncing_are_not_recorded
        recorder = Recorder.new
        recorder.pbWithoutSyncedRandom { recorder.pbRandom(10) }

        assert_equal [[], []], [recorder.random, recorder.random_log]
    end
end
