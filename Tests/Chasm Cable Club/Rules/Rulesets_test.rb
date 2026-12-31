require_relative "../../support/test_helper"

class RulesetsTest < Minitest::Test
    include RulesHelpers

    def setup
        create_species(id: :PIKACHU)
        create_species(id: :CHARMANDER)
        create_species(id: :MEWTWO, flags: ["Legendary"])
        create_species(id: :MEW, flags: ["Legendary"])
        create_item(id: :SOULDEW, name: "Soul Dew")
        create_item(id: :LEFTOVERS)
    end

    # Subset rules were merged into team rules.
    def test_team_rules_replace_subset_rules
        assert_equal([false, false, true], %i[addSubsetRule canRegisterTeam? addTeamRule].map { |name| PokemonRuleSet.new.respond_to?(name) })
    end

    def test_has_valid_team_checks_pokemon_rules
        ruleset = ruleset_of(1, 1).addPokemonRule(NoLegendaryRestriction.new)

        assert_equal([true, false], [[:PIKACHU], [:MEWTWO]].map { |species| ruleset.hasValidTeam?(species.map { |id| make_pokemon(id) }) })
    end

    # The party size maximum once gave way to the game's, so an oversized team could pass.
    def test_a_team_over_the_party_size_is_invalid
        ruleset = ruleset_of(1, 3).addTeamRule(SpeciesClause.new)
        team = [:PIKACHU, :CHARMANDER, :MEWTWO, :MEW].map { |id| make_pokemon(id) }

        assert_equal [false, true], [ruleset.isValid?(team), ruleset.isValid?(team[0..2])]
    end

    def test_total_level_restriction_is_enforced_as_a_team_rule
        ruleset = ruleset_of(2, 2).addTeamRule(TotalLevelRestriction.new(100))
        under = [make_pokemon(:PIKACHU, level: 40), make_pokemon(:CHARMANDER, level: 40)]
        over = [make_pokemon(:PIKACHU, level: 60), make_pokemon(:CHARMANDER, level: 60)]

        assert_equal [true, false], [ruleset.isValid?(under), ruleset.isValid?(over)]
    end

    def test_is_valid_answers_false_not_an_error_list
        ruleset = ruleset_of(2, 2).addTeamRule(ItemClause.new)
        team = [make_pokemon(:PIKACHU, item: :SOULDEW), make_pokemon(:CHARMANDER, item: :SOULDEW)]

        assert_same false, ruleset.isValid?(team)
    end

    def test_validity_errors_collects_every_team_rule_violation
        ruleset = ruleset_of(4, 4).addTeamRule(ItemClause.new).addTeamRule(SpeciesClause.new)
        team = [
            make_pokemon(:PIKACHU, name: "A", item: :SOULDEW),
            make_pokemon(:PIKACHU, name: "B", item: :SOULDEW),
            make_pokemon(:MEWTWO, name: "C", item: :LEFTOVERS),
            make_pokemon(:MEW, name: "D", item: :LEFTOVERS),
        ]

        assert_equal ["A and B can't both be Pikachu.", "A and B can't both hold Soul Dew.", "C and D can't both hold Leftovers."],
            ruleset.validityErrors(team).sort
    end

    def test_validity_errors_collects_every_pokemon_rule_violation
        ruleset = ruleset_of(2, 2).addPokemonRule(NoLegendaryRestriction.new)

        assert_equal ["Mew is a legendary Pokémon, which isn't allowed.", "Mewtwo is a legendary Pokémon, which isn't allowed."],
            ruleset.validityErrors([make_pokemon(:MEWTWO), make_pokemon(:MEW)]).sort
    end

    def test_validity_errors_is_empty_for_a_valid_team
        ruleset = ruleset_of(2, 2).addTeamRule(SpeciesClause.new)

        assert_empty ruleset.validityErrors([make_pokemon(:PIKACHU), make_pokemon(:CHARMANDER)])
    end

    def test_an_egg_is_refused_with_no_rules
        egg = make_pokemon(:PIKACHU, name: "Egg", egg: true)

        assert_equal [false, ["Egg is an egg, which isn't allowed."]], refusal(PokemonRuleSet.new(1), egg)
    end

    def test_a_pokemon_unable_to_battle_is_refused_with_no_rules
        fainted = make_pokemon(:PIKACHU, name: "Fainted", fainted: true)

        assert_equal [false, ["Fainted isn't able to battle."]], refusal(PokemonRuleSet.new(1), fainted)
    end

    def test_an_egg_still_reports_its_other_violations
        ruleset = PokemonRuleSet.new(1).addPokemonRule(BannedItemRestriction.new(:SOULDEW))
        egg = make_pokemon(:PIKACHU, name: "Egg", egg: true, item: :SOULDEW)

        assert_equal ["Egg is an egg, which isn't allowed.", "Egg is holding Soul Dew, which isn't allowed."], ruleset.pokemonInvalidReasons(egg)
    end

    def test_a_pokemon_unable_to_battle_still_reports_its_other_violations
        ruleset = PokemonRuleSet.new(1).addPokemonRule(BannedItemRestriction.new(:SOULDEW))
        fainted = make_pokemon(:PIKACHU, name: "Fainted", fainted: true, item: :SOULDEW)

        assert_equal ["Fainted isn't able to battle.", "Fainted is holding Soul Dew, which isn't allowed."],
            ruleset.pokemonInvalidReasons(fainted)
    end

    def test_a_pokemon_breaking_no_rule_gets_only_the_general_reason
        ruleset = PokemonRuleSet.new(1).addPokemonRule(NoLegendaryRestriction.new)

        assert_equal ["Sparky is not allowed."], ruleset.pokemonInvalidReasons(make_pokemon(:PIKACHU, name: "Sparky"))
    end

    def test_an_empty_slot_makes_a_team_invalid
        ruleset = ruleset_of(1, 2)
        team = [make_pokemon(:PIKACHU), nil]

        assert_equal [false, ["This team is not allowed."]], [ruleset.isValid?(team), ruleset.validityErrors(team)]
    end

    def test_validity_errors_says_how_many_may_enter
        team = [make_pokemon(:PIKACHU), make_pokemon(:CHARMANDER)]

        assert_equal ["No more than 1 Pokémon may enter."], ruleset_of(1, 1).validityErrors(team)
    end

    def test_a_negative_size_means_a_full_party
        assert_equal Settings::MAX_PARTY_SIZE, PokemonRuleSet.new(-1).number
    end

    def test_has_valid_team_looks_for_a_combination_that_meets_the_team_rules
        ruleset = ruleset_of(2, 2).addTeamRule(SpeciesClause.new)
        teams = [%i[PIKACHU PIKACHU CHARMANDER], %i[PIKACHU PIKACHU PIKACHU]].map { |party| party.map { |id| make_pokemon(id) } }

        assert_equal([true, false], teams.map { |team| ruleset.hasValidTeam?(team) })
    end

    def test_a_copy_has_the_same_rules_and_changing_it_leaves_the_original_alone
        ruleset = ruleset_of(1, 3).addPokemonRule(NoLegendaryRestriction.new).addTeamRule(SpeciesClause.new)
        copy = ruleset.copy
        teams = [%i[PIKACHU CHARMANDER], %i[PIKACHU PIKACHU], %i[MEWTWO]].map { |party| party.map { |id| make_pokemon(id) } }

        assert_equal([true, false, false], teams.map { |team| copy.isValid?(team) })
        copy.addPokemonRule(MaximumLevelRestriction.new(10))

        assert_equal([false, true], [copy, ruleset].map { |rules| rules.isValid?(teams[0]) })
    end

    def test_the_suggested_level_is_the_highest_the_level_rules_allow
        limited = ruleset_of(3, 3).addPokemonRule(NoLegendaryRestriction.new).addTeamRule(SpeciesClause.new)
        limited.addPokemonRule(MinimumLevelRestriction.new(10)).addPokemonRule(MaximumLevelRestriction.new(50))

        assert_equal [GameData::GrowthRate.max_level, 50], [ruleset_of(3, 3).suggestedLevel, limited.suggestedLevel]
    end

    def test_the_suggested_level_shares_out_a_total_level_down_to_the_minimum
        levels = [10, 40].map do |minimum|
            ruleset = ruleset_of(3, 3).addTeamRule(TotalLevelRestriction.new(90))
            ruleset.addPokemonRule(MinimumLevelRestriction.new(minimum)).addPokemonRule(MaximumLevelRestriction.new(50))
            ruleset.suggestedLevel
        end

        assert_equal [30, 40], levels
    end

    private

    def ruleset_of(min, max)
        ruleset = PokemonRuleSet.new(max)
        ruleset.setNumberRange(min, max)
        ruleset
    end

    def refusal(ruleset, pokemon)
        [ruleset.isPokemonValid?(pokemon), ruleset.pokemonInvalidReasons(pokemon)]
    end
end
