require_relative "../../support/test_helper"

class LevelAdjustmentsTest < Minitest::Test
    include RulesHelpers

    def setup
        create_species(id: :PIKACHU)
        create_species(id: :CHARMANDER)
    end

    def test_every_listed_adjustment_has_builder_metadata
        assert_builder_metadata LevelAdjustmentMetadata.classes
    end

    def test_each_cable_club_adjustment_registers_itself_in_load_order
        assert_equal [FixedLevelAdjustment, CappedLevelAdjustment, LevelBalanceAdjustment], LevelAdjustmentMetadata.classes
    end

    def test_base_level_adjustment_leaves_levels_alone
        team1 = [make_pokemon(:PIKACHU, level: 10)]
        team2 = [make_pokemon(:CHARMANDER, level: 20)]
        LevelAdjustment.new.adjustLevels(team1, team2)

        assert_equal [10, 20], [team1[0].level, team2[0].level]
    end

    def test_level_is_clamped_to_the_level_cap
        team = [make_pokemon(:PIKACHU, level: 10)]
        FixedLevelAdjustment.new(1000).adjustLevels(team, [])

        assert_equal GameData::GrowthRate.max_level, team[0].level
    end

    def test_fixed_level_adjustment_sets_every_pokemon_on_both_teams
        team1 = [make_pokemon(:PIKACHU, level: 10), make_pokemon(:CHARMANDER, level: 20)]
        team2 = [make_pokemon(:PIKACHU, level: 30)]
        FixedLevelAdjustment.new(70).adjustLevels(team1, team2)

        assert_equal [[70, 70], [70]], [team1.map(&:level), team2.map(&:level)]
    end

    # The Pokémon already at the level isn't changed either way.
    def test_unadjusting_puts_back_both_teams_levels_and_stats
        teams = [[10, 70], [70, 20]].map { |levels| levels.map { |level| make_pokemon(:PIKACHU, level: level) } }
        state = -> { teams.map { |team| team.map { |pkmn| [pkmn.level, pkmn.exp, pkmn.totalhp] } } }
        before = state.call
        adjustment = FixedLevelAdjustment.new(70)
        old_exp = adjustment.adjustLevels(*teams)

        refute_equal before, state.call
        adjustment.unadjustLevels(*teams, old_exp)

        assert_equal before, state.call
    end

    def test_capped_level_adjustment_lowers_only_pokemon_above_the_cap
        team1 = [make_pokemon(:PIKACHU, level: 60)]
        team2 = [make_pokemon(:CHARMANDER, level: 40)]
        CappedLevelAdjustment.new(50).adjustLevels(team1, team2)

        assert_equal [50, 40], [team1[0].level, team2[0].level]
    end

    def test_level_balance_adjustment_raises_weak_species_and_lowers_strong_ones
        create_species(id: :WEAK, base_stats: species_stats(33, 33, 33, 33, 33, 30)) # total 195
        create_species(id: :STRONG, base_stats: species_stats(120, 120, 120, 120, 120, 120)) # total 720
        weak = make_pokemon(:WEAK)
        strong = make_pokemon(:STRONG)
        LevelBalanceAdjustment.new.adjustLevels([weak], [strong])
        maxLevel = GameData::GrowthRate.max_level

        assert_equal [maxLevel, maxLevel - LevelBalanceAdjustment::LEVEL_SPREAD], [weak.level, strong.level]
    end

    def test_level_balance_adjustment_stays_within_the_level_spread
        create_species(id: :TINY, base_stats: species_stats(1, 1, 1, 1, 1, 1))
        tiny = make_pokemon(:TINY)
        LevelBalanceAdjustment.new.adjustLevels([tiny], [])

        assert_equal GameData::GrowthRate.max_level, tiny.level
    end

    private

    def species_stats(hp, attack, defense, speed, special_attack, special_defense)
        { HP: hp, ATTACK: attack, DEFENSE: defense, SPEED: speed, SPECIAL_ATTACK: special_attack, SPECIAL_DEFENSE: special_defense }
    end
end
