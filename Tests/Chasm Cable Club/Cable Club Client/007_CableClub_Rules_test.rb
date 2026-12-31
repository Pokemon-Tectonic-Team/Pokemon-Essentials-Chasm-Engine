require_relative "../../support/test_helper"

class CableClubRulesTest < Minitest::Test
    include RulesHelpers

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

    def test_the_number_is_the_most_pokemon_that_may_enter
        assert_equal 4, PokemonOnlineRules.new.setNumberRange(2, 4).number
    end

    def test_levels_are_adjusted_for_a_battle_then_put_back
        create_species(id: :PIKACHU)
        teams = [[make_pokemon(:PIKACHU, level: 10)], [make_pokemon(:PIKACHU, level: 20)]]
        levels = -> { teams.flatten.map(&:level) }
        rules = PokemonOnlineRules.new.setLevelAdjustment(FixedLevelAdjustment, 50)
        old_exp = rules.adjustLevels(*teams)
        adjusted = levels.call
        rules.unadjustLevels(*teams, old_exp)

        assert_equal [[50, 50], [10, 20]], [adjusted, levels.call]
    end

    def test_levels_are_left_alone_with_no_adjustment
        create_species(id: :PIKACHU)
        team = [make_pokemon(:PIKACHU, level: 10)]
        rules = PokemonOnlineRules.new
        old_exp = rules.adjustLevels(team, [])
        rules.unadjustLevels(team, [], [[0], []])

        assert_equal [nil, 10], [old_exp, team[0].level]
    end
end
