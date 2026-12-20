require_relative "../../support/test_helper"

class ChallengeRulesTest < Minitest::Test
    def test_challenge_rules_build_a_pokemon_rule_set
        challenge = PokemonChallengeRules.new
        challenge.addPokemonRule(StandardRestriction.new)
        challenge.setDoubleBattle(true)

        assert_instance_of PokemonRuleSet, challenge.ruleset
    end

    # Nothing calls these, but they name the moved rule classes directly, so they still have to
    # resolve.
    def test_the_rule_factories_still_build
        challenges = [pbPikaCupRules(false), pbBattleTowerRules(false, false), pbBattleFactoryRules(true, true)]

        assert_equal [PokemonChallengeRules] * 3, challenges.map(&:class)
    end
end
