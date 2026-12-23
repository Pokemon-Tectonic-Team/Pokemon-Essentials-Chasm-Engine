require_relative "../support/test_helper"

# Handlers added from game data, once it is loaded.
class BattleHandlersTest < Minitest::Test
    def test_data_dependent_ability_handlers_are_added_on_load
        runs = 0
        BattleHandlers.addDataDependentAbilityHandlers { runs += 1 }

        assert_equal 0, runs
        BattleHandlers.loadDataDependentHandlers

        assert_equal 1, runs
    end

    def test_an_ability_flagged_mold_breaking_is_announced_on_switch_in
        create_ability(id: :TESTBREAKER, flags: ["MoldBreaking"])
        BattleHandlers.loadDataDependentHandlers
        battle = TestBattle.new
        BattleHandlers.triggerAbilityOnSwitchIn(:TESTBREAKER, TestBattler.new(name: "User"), battle)

        assert_equal ["User breaks the mold!"], battle.messages
    end
end
