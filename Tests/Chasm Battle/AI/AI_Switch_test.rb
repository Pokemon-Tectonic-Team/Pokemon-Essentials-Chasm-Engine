require_relative "../../support/test_helper"

# Choosing the AI's replacement once its battler has gone: every other able party member is rated.
class ChooseNewEnemyTest < Minitest::Test
    PartyMember = Struct.new(:name) do
        def able?(_ignoreFainted, _parameters) = true
    end
    SwitchBattler = Struct.new(:index, :pokemonIndex) do
        def pbThis = "Lead"
    end
    Owner = Struct.new(:party)

    # A battle in which the AI's lead, in party slot 0, can switch to anyone.
    class SwitchBattle
        attr_reader :battlers

        def initialize(party)
            @party = party
            @battlers = [SwitchBattler.new(0, 0)]
        end

        def pbParty(_idxBattler) = @party
        def getAbleParametersByBattlerIndex(_partyIndex, _idxBattler) = {}
        def pbCanSwitch?(_idxBattler, _partyIndex) = true
        def pbCanSwitchLax?(_idxBattler, _partyIndex) = true
        def pbGetOwnerFromBattlerIndex(_idxBattler) = Owner.new(@party)
    end

    # @return [Array] the party index chosen, and each rating asked for as [party index, safeSwitch]
    def choose(safeSwitch)
        ai = PokeBattle_AI.new(SwitchBattle.new(%w[Lead Low High].map { |name| PartyMember.new(name) }))
        rated = []
        rating = lambda do |pkmn, partyIndex, _battlerSlot, _urgency, safeSwitch:|
            rated.push([partyIndex, safeSwitch])
            pkmn.name == "High" ? 50 : 10
        end
        chosen = ai.stub(:getSwitchRatingForPartyMember, rating) { ai.chooseNewEnemy(0, safeSwitch) }
        [chosen, rated]
    end

    def test_the_best_rated_party_member_other_than_the_lead_is_chosen
        assert_equal [2, [[1, false], [2, false]]], choose(false)
    end

    def test_a_safe_switch_is_rated_as_safe
        assert_equal [2, [[1, true], [2, true]]], choose(true)
    end
end
