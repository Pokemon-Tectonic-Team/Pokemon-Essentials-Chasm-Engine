require_relative "../../support/test_helper"

class TeamRulesTest < Minitest::Test
    include RulesHelpers

    def setup
        create_species(id: :PIKACHU)
        create_species(id: :CHARMANDER)
        create_species(id: :MEWTWO, flags: ["Legendary"])
        create_species(id: :MEW, flags: ["Legendary"])
        create_item(id: :SOULDEW, name: "Soul Dew")
        create_item(id: :LEFTOVERS)
    end

    # NicknameChecker caches species names in a module instance variable, which the per-test reset leaves.
    def teardown
        NicknameChecker.instance_variable_get(:@names).clear
    end

    def test_every_listed_rule_has_builder_metadata
        assert_builder_metadata TeamRuleMetadata.classes
    end

    def test_item_clause_names_both_pokemon_and_the_item
        team = [make_pokemon(:PIKACHU, name: "Sparky", item: :SOULDEW), make_pokemon(:CHARMANDER, name: "Buzz", item: :SOULDEW)]

        assert_equal ["Sparky and Buzz can't both hold Soul Dew."], ItemClause.new.errorMessage(team)
    end

    def test_item_clause_reports_every_duplicate_pair
        team = [
            make_pokemon(:PIKACHU, name: "Sparky", item: :SOULDEW),
            make_pokemon(:CHARMANDER, name: "Buzz", item: :SOULDEW),
            make_pokemon(:MEWTWO, name: "X", item: :LEFTOVERS),
            make_pokemon(:MEW, name: "Y", item: :LEFTOVERS),
        ]

        assert_equal ["Sparky and Buzz can't both hold Soul Dew.", "X and Y can't both hold Leftovers."], ItemClause.new.errorMessage(team).sort
    end

    def test_item_clause_finds_and_names_a_shared_second_item
        create_item(id: :SITRUSBERRY)
        team = [make_pokemon(:PIKACHU, name: "Sparky", item: :LEFTOVERS), make_pokemon(:CHARMANDER, name: "Buzz", item: :SITRUSBERRY)]
        team.each { |pkmn| pkmn.giveItem(:SOULDEW) }

        refute ItemClause.new.isValid?(team)
        assert_equal ["Sparky and Buzz can't both hold Soul Dew."], ItemClause.new.errorMessage(team)
    end

    def test_item_clause_allows_different_items_empty_slots_and_no_items
        team = [make_pokemon(:PIKACHU, item: :SOULDEW), nil, make_pokemon(:CHARMANDER, item: :LEFTOVERS), make_pokemon(:MEW), make_pokemon(:MEWTWO)]

        assert ItemClause.new.isValid?(team)
    end

    def test_species_clause_names_both_pokemon_and_the_species
        team = [make_pokemon(:PIKACHU, name: "Sparky"), make_pokemon(:PIKACHU, name: "Sparky2")]

        assert_equal ["Sparky and Sparky2 can't both be Pikachu."], SpeciesClause.new.errorMessage(team)
    end

    def test_restricted_legends_restriction_lists_only_the_legendaries
        team = [make_pokemon(:MEWTWO), make_pokemon(:MEW), make_pokemon(:PIKACHU, name: "Sparky")]
        message = RestrictedLegendsRestriction.new(1).errorMessage(team).first

        assert_equal([true, true, false], [/Mewtwo/, /Mew\b/, /Sparky/].map { |name| name.match?(message) })
    end

    def test_total_level_restriction_shows_the_total
        team = [make_pokemon(:PIKACHU, level: 60), make_pokemon(:CHARMANDER, level: 60)]

        assert_equal ["The combined level of these Pokémon (120) exceeds 100."], TotalLevelRestriction.new(100).errorMessage(team)
    end

    def test_nickname_clause_rejects_duplicate_nicknames
        team = [make_pokemon(:PIKACHU, name: "Same"), make_pokemon(:CHARMANDER, name: "Same")]

        refute NicknameClause.new.isValid?(team)
    end

    # isValid? once never checked the last Pokémon's nickname against species names.
    def test_nickname_clause_rejects_a_species_name_on_the_last_pokemon
        team = [make_pokemon(:PIKACHU), make_pokemon(:CHARMANDER), make_pokemon(:MEWTWO, name: "Mew")]

        assert_equal [false, ["Mew's nickname can't match another Pokémon's species name."]],
            [NicknameClause.new.isValid?(team), NicknameClause.new.errorMessage(team)]
    end

    def test_nickname_clause_allows_a_team_with_no_collisions
        team = [make_pokemon(:PIKACHU, name: "Sparky"), make_pokemon(:CHARMANDER, name: "Buzz")]

        assert_equal [true, []], [NicknameClause.new.isValid?(team), NicknameClause.new.errorMessage(team)]
    end

    def test_nickname_clause_names_the_shared_nickname
        team = [make_pokemon(:PIKACHU, name: "Same"), make_pokemon(:MEW, name: "Buzz"), make_pokemon(:CHARMANDER, name: "Same")]

        assert_equal ["Same and Same can't have the same nickname."], NicknameClause.new.errorMessage(team)
    end

    def test_restricted_species_restriction_counts_only_the_listed_species
        team = [make_pokemon(:MEW, name: "A"), nil, make_pokemon(:PIKACHU, name: "B"), make_pokemon(:MEWTWO, name: "C")]
        allowed = [1, 2].map { |max| RestrictedSpeciesRestriction.new(max, :MEW, :MEWTWO).isValid?(team) }

        assert_equal [false, true], allowed
        assert_equal ["Only 1 of these Pokémon may be on your team: A, C"],
            RestrictedSpeciesRestriction.new(1, :MEW, :MEWTWO).errorMessage(team)
    end

    def test_restricted_legends_restriction_counts_only_legendaries
        team = [make_pokemon(:MEW, name: "A"), nil, make_pokemon(:PIKACHU, name: "B"), make_pokemon(:MEWTWO, name: "C")]
        allowed = [1, 2].map { |max| RestrictedLegendsRestriction.new(max).isValid?(team) }

        assert_equal [false, true], allowed
        assert_equal ["Sorry, you can only have 1 legendary on your team! You have: A, C"],
            RestrictedLegendsRestriction.new(1).errorMessage(team)
    end

    def test_same_species_clause_names_each_pokemon_unlike_the_first
        team = [nil, make_pokemon(:PIKACHU, name: "A"), make_pokemon(:PIKACHU, name: "B"), make_pokemon(:MEW, name: "C")]
        rule = SameSpeciesClause.new

        assert_equal [true, false], [rule.isValid?(team.first(3)), rule.isValid?(team)]
        assert_equal ["C must be the same species as A."], rule.errorMessage(team)
    end

    def test_same_species_clause_has_nobody_to_name_on_an_empty_team
        assert_empty SameSpeciesClause.new.errorMessage([nil])
    end

    def test_species_clause_ignores_empty_slots
        team = [make_pokemon(:PIKACHU), nil, nil, make_pokemon(:MEW)]

        assert_equal [true, []], [SpeciesClause.new.isValid?(team), SpeciesClause.new.errorMessage(team)]
    end

    def test_total_level_restriction_ignores_empty_slots
        team = [make_pokemon(:PIKACHU, level: 60), nil, make_pokemon(:CHARMANDER, level: 60)]

        assert_equal([true, false], [120, 119].map { |level| TotalLevelRestriction.new(level).isValid?(team) })
        assert_equal ["The combined level of these Pokémon (120) exceeds 119."], TotalLevelRestriction.new(119).errorMessage(team)
    end
end
