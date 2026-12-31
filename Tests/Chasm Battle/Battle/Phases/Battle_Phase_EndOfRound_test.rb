require_relative "../../../support/test_helper"

# The end-of-round check that every effect held is defined and in a valid state.
class BattlePhaseEndOfRoundTest < Minitest::Test
    EffectHolder = Struct.new(:effects)

    # A battle whose only effect holder is its field.
    class EffectBattle < PokeBattle_Battle
        def initialize(fieldEffects) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @field = EffectHolder.new(fieldEffects)
            @sides = []
            @positions = []
            @battlers = []
        end
    end

    def test_an_undefined_effect_is_named_in_the_error
        battle = EffectBattle.new({ NOT_AN_EFFECT: true })

        error = assert_raises(RuntimeError) { battle.checkForInvalidEffectStates }

        assert_equal 'Effect "NOT_AN_EFFECT" is not a defined effect.', error.message
    end
end
