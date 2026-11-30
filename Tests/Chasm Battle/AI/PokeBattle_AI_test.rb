require_relative "../../support/test_helper"

# Which of the AI's work is off the battle's random source.
class PokeBattleAITest < Minitest::Test
    # A battle that knows whether its rolls are synced.
    class SyncBattle
        attr_reader :synced

        def initialize = @synced = true

        def pbWithoutSyncedRandom
            @synced = false
            yield
        ensure
            @synced = true
        end
    end

    # Each step returns or records whether the battle's rolls were synced as it ran.
    class SteppedAI < PokeBattle_AI
        attr_reader :steps

        def initialize(battle)
            super
            @steps = []
        end

        def chooseEnemyCommand(_index) = @steps.push([:choose, @battle.synced])
        def pbEnemyCommandChosen(_index) = @steps.push([:chosen, @battle.synced])
        def chooseNewEnemy(_index, safe) = [safe, @battle.synced]
        def predictChoiceByPlayer(_index) = [:prediction, @battle.synced]
    end

    def ai = SteppedAI.new(SyncBattle.new)

    # What follows from the choice runs on replay too, so its rolls stay synced.
    def test_only_choosing_a_command_is_unsynced_not_what_follows_from_it
        stepped = ai
        stepped.pbDefaultChooseEnemyCommand(1)

        assert_equal [[:choose, false], [:chosen, true]], stepped.steps
    end

    def test_choosing_a_replacement_is_unsynced
        assert_equal [true, false], ai.pbDefaultChooseNewEnemy(1, true)
    end

    def test_predicting_the_player_is_unsynced
        assert_equal [:prediction, false], ai.pbPredictChoiceByPlayer(0)
    end
end
