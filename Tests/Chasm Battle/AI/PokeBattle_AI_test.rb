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

# When an avatar's choice has its side effects.
class EnemyCommandChosenTest < Minitest::Test
    ChosenBattle = Struct.new(:online, :battlers, :choices) do
        def is_online? = online
    end
    ChosenBattler = Struct.new(:boss, :bossAI) do
        def boss? = boss
    end

    # How many times the choice's side effects ran.
    def side_effects(online: false, boss: true, command: :UseMove)
        battler = ChosenBattler.new(boss, :boss_ai)
        ai = PokeBattle_AI.new(ChosenBattle.new(online, [nil, battler], [nil, [command, 0, :move, -1]]))
        runs = 0
        ai.stub(:bossMovesChosen, ->(*) { runs += 1 }) { ai.pbEnemyCommandChosen(1) }
        runs
    end

    def test_an_avatars_move_has_side_effects_offline
        assert_equal 1, side_effects
    end

    # A replay of an online battle also answers is_online?.
    def test_an_avatars_move_has_none_online
        assert_equal 0, side_effects(online: true)
    end

    def test_only_an_avatar_using_a_move_has_side_effects
        assert_equal [0, 0], [side_effects(boss: false), side_effects(command: :None)]
    end
end
