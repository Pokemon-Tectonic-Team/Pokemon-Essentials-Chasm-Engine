require_relative "../../support/test_helper"

class LogOnErrTest < Minitest::Test
    class Interruption < PokeBattle_Battle::BattleInterruptedError; end

    def test_returns_true_when_the_block_succeeds
        ran = false

        assert(PBDebug.logonerr { ran = true })
        assert ran
    end

    def test_an_interruption_is_raised_past_it
        error = Interruption.new("gone")

        raised = assert_raises(Interruption) { PBDebug.logonerr { raise error } }
        assert_same error, raised
    end

    def test_an_abort_is_raised_past_it
        error = PokeBattle_Battle::BattleAbortedException.new("Battle aborted")

        raised = assert_raises(PokeBattle_Battle::BattleAbortedException) { PBDebug.logonerr { raise error } }
        assert_same error, raised
    end

    # Core logonerr reports any other error and returns false. Its reporting needs core Audio,
    # which the harness doesn't load, so this stands in for it.
    def test_any_other_error_goes_to_core_logonerr
        core = lambda do |&block|
            block.call
        rescue StandardError
            false
        end

        PBDebug.stub(:logonerr_swallowing_interruptions, core) do
            refute(PBDebug.logonerr { raise "bug" })
        end
    end
end

class StartBattleTest < Minitest::Test
    Trainer = Struct.new(:able_pokemon_count)

    # An auto-tested battle with no parties, so pbStartBattle goes straight to pbStartBattleCore,
    # which runs the core given.
    class StartedBattle < PokeBattle_Battle
        def initialize(core) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @core = core
            @sideSizes = [1, 1]
            @player = []
            @autoTesting = true
        end

        attr_writer :decision

        def wildBattle? = false
        def trainerBattle? = false
        def trackPerfectBattle(_perfectingState); end
        def updateTribeCounts; end
        def updatePlayerStats; end
        def pbEnsureParticipants; end
        def curses = []
        def pbStartBattleCore = @core.call(self)
    end

    def setup
        $Trainer = Trainer.new(0)
    end

    def teardown
        $Trainer = $battle = nil
    end

    def test_a_finished_battle_returns_its_decision
        assert_equal 2, StartedBattle.new(->(battle) { battle.decision = 2 }).pbStartBattle
    end

    # Such as a Cable Club disconnect, which do_battle reports instead of a battle bug.
    def test_an_interruption_is_raised_past_it_with_the_current_battle_cleared
        interrupted = ->(_battle) { raise LogOnErrTest::Interruption, "gone" }

        assert_raises(LogOnErrTest::Interruption) { StartedBattle.new(interrupted).pbStartBattle }
        assert_nil $battle
    end
end
