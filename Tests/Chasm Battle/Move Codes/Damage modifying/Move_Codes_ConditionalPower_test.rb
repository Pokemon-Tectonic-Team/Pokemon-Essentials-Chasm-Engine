require_relative "../../../support/test_helper"

class ConditionalPowerMoveCodesTest < Minitest::Test
    # A target that is asleep or not.
    SleepTarget = Struct.new(:asleep) do
        def asleep? = asleep
    end

    # A user on its first turn out or not.
    FirstTurnUser = Struct.new(:first_turn) do
        def firstTurn? = first_turn
    end

    # A target of the one type given.
    TypedTarget = Struct.new(:type) do
        def pbHasType?(checkType) = checkType == type
    end

    # Possession (DoubleDamageIfTargetAsleep)

    def test_possession_doubles_power_only_against_a_sleeping_target
        move = make_move(PokeBattle_Move_DoubleDamageIfTargetAsleep)

        assert_in_delta 120, move.pbBaseDamage(60, nil, SleepTarget.new(true))
        assert_equal 60, move.pbBaseDamage(60, nil, SleepTarget.new(false))
    end

    # Battle Bellow (50PercentBonusDamageFirstTurn)

    def test_battle_bellow_gains_half_power_only_on_the_users_first_turn
        move = make_move(PokeBattle_Move_50PercentBonusDamageFirstTurn)

        assert_in_delta 90, move.pbBaseDamage(60, FirstTurnUser.new(true), nil)
        assert_equal 60, move.pbBaseDamage(60, FirstTurnUser.new(false), nil)
    end

    # Smiting Light (50PercentBonusDamageAgainstDarkType)

    def test_smiting_light_gains_half_power_only_against_a_dark_type
        move = make_move(PokeBattle_Move_50PercentBonusDamageAgainstDarkType)

        assert_in_delta 90, move.pbBaseDamage(60, nil, TypedTarget.new(:DARK))
        assert_equal 60, move.pbBaseDamage(60, nil, TypedTarget.new(:FIGHTING))
    end
end
