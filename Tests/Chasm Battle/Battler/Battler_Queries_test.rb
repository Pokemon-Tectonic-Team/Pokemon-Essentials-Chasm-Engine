require_relative "../../support/test_helper"

class BattlerQueriesTest < Minitest::Test
    # A TestBattler whose abilities the AI knows all of.
    class KnownAbilitiesBattler < TestBattler
        def hasActiveAbilityAI?(checkAbility, _ignore_fainted = false)
            Array(checkAbility).any? { |ability| @abilities.include?(ability) }
        end
    end

    def mental_block?(abilities)
        GameData::Ability.stub(:getByFlag, ->(flag) { flag == "MentalBlocking" ? [:OBLIVIOUS] : [] }) do
            KnownAbilitiesBattler.new(abilities: abilities).mentalBlockActiveAI?
        end
    end

    def test_a_mental_blocking_ability_or_rejuvenate_blocks_mental_effects
        blocked = [[:OBLIVIOUS], [:REJUVENATE], [:BLAZE]].map { |abilities| mental_block?(abilities) }

        assert_equal [true, true, false], blocked
    end
end
