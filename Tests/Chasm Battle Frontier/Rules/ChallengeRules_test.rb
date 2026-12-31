require_relative "../../support/test_helper"

class ChallengeRulesTest < Minitest::Test
    def test_challenge_rules_build_a_pokemon_rule_set
        challenge = PokemonChallengeRules.new
        challenge.addPokemonRule(StandardRestriction.new)
        challenge.setDoubleBattle(true)

        assert_instance_of PokemonRuleSet, challenge.ruleset
    end

    # A battle type whose battles only note the mode they're set to.
    class ModeBattleType < BattleType
        Battle = Struct.new(:mode) do
            alias_method :setBattleMode, :mode=
        end

        def pbCreateBattle(_scene, _trainer1, _trainer2) = Battle.new
    end

    def test_a_copy_creates_battles_with_the_original_s_type_and_rules
        challenge = PokemonChallengeRules.new.setBattleType(ModeBattleType.new).setDoubleBattle(true)
        copy = challenge.copy

        assert_equal [4, "double"], [copy.number, copy.createBattle(nil, nil, nil).mode]
    end

    # Nothing calls these, but they name the moved rule classes directly, so they still have to
    # resolve.
    def test_the_rule_factories_still_build
        challenges = [pbPikaCupRules(false), pbBattleTowerRules(false, false), pbBattleFactoryRules(true, true)]

        assert_equal [PokemonChallengeRules] * 3, challenges.map(&:class)
    end
end
