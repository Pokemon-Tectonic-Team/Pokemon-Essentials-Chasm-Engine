require_relative "../../support/test_helper"

# Battle Frontier's rulesets build on the PokemonRuleSet that moved to Cable Club.
class BattleFrontierRulesetsTest < Minitest::Test
    def test_standard_rules_is_a_pokemon_rule_set
        assert_operator StandardRules, :<, PokemonRuleSet
    end

    def test_standard_cup_is_named
        assert_equal "Standard Cup", StandardCup.new.name
    end

    # Fancy Cup adds a rule that was once a subset rule.
    def test_fancy_cup_builds
        assert_instance_of FancyCup, FancyCup.new
    end
end
