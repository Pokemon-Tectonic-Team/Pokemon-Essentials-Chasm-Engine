require_relative "../../support/test_helper"

class BattleFrontierLevelAdjustmentsTest < Minitest::Test
    include RulesHelpers

    def test_enemy_level_adjustment_changes_only_the_enemy_team
        create_species(id: :PIKACHU)
        player = [make_pokemon(:PIKACHU, level: 10)]
        enemy = [make_pokemon(:PIKACHU, level: 20)]
        EnemyLevelAdjustment.new(50).adjustLevels(player, enemy)

        assert_equal [10, 50], [player[0].level, enemy[0].level]
    end
end
