require_relative "../../../support/test_helper"

class ConditionalPowerMoveCodesTest < Minitest::Test
    # A target that is asleep or not.
    SleepTarget = Struct.new(:asleep) do
        def asleep? = asleep
    end

    # Possession (DoubleDamageIfTargetAsleep)

    def test_possession_doubles_power_only_against_a_sleeping_target
        move = make_move(PokeBattle_Move_DoubleDamageIfTargetAsleep)

        assert_in_delta 120, move.pbBaseDamage(60, nil, SleepTarget.new(true))
        assert_equal 60, move.pbBaseDamage(60, nil, SleepTarget.new(false))
    end
end
