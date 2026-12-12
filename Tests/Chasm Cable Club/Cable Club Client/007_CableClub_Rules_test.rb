require_relative "../../support/test_helper"

class CableClubRulesTest < Minitest::Test
    # Only what applyBattleMode calls on a battle.
    class ModeBattle
        attr_reader :mode

        def setBattleMode(mode)
            @mode = mode
        end
    end

    def test_apply_battle_mode_sets_the_battle_s_mode
        rules = PokemonOnlineRules.new
        rules.setBattleMode("double")
        battle = ModeBattle.new
        rules.applyBattleMode(battle)

        assert_equal "double", battle.mode
    end

    def test_apply_battle_mode_with_no_mode_leaves_the_battle_alone
        battle = ModeBattle.new
        PokemonOnlineRules.new.applyBattleMode(battle)

        assert_nil battle.mode
    end
end
