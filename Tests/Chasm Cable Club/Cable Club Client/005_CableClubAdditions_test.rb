require_relative "../../support/test_helper"

class CableClubAdditionsTest < Minitest::Test
    include RulesHelpers

    def test_registration_errors_say_why_no_team_is_valid
        create_species(id: :PIKACHU)
        ruleset = PokemonRuleSet.new(2).setNumberRange(2, 2).addTeamRule(SpeciesClause.new)

        assert_equal ["Pikachu1 and Pikachu2 can't both be Pikachu."],
            ruleset.registrationErrors([make_pokemon(:PIKACHU, name: "Pikachu1"), make_pokemon(:PIKACHU, name: "Pikachu2")])
    end
end
