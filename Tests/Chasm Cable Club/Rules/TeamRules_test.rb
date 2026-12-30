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
end
