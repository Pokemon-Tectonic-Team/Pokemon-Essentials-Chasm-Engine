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
