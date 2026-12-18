require_relative "../../../../support/test_helper"

# FALSEFRONT giving its user a third type, and PRIMEVALIMPOSTER cloning the player's team.
class AbilitiesOnSwitchInTest < Minitest::Test
    # Has attacking moves of the types given.
    class FrontBattler < TestBattler
        attr_accessor :attacking_types

        def pbHasAttackingType?(type) = attacking_types.include?(type)
        def showMyAbilitySplash(*) = nil
        def hideMyAbilitySplash = nil
    end

    # Records the Pokémon it becomes.
    class ImposterBattler < TestBattler
        attr_reader :became

        def pbInitialize(pokemon, _partyIndex) = @became = pokemon
    end

    # A singles battle holding only the boss's party and party order.
    class ImposterBattle
        attr_accessor :bossBattle, :opponent
        attr_reader :party, :party_order

        def initialize
            @party = []
            @party_order = []
        end

        def pbParty(_index) = @party
        def pbPartyOrder(_index) = @party_order
        def addBattlerSlot(*); end
        def pbShowAbilitySplash(*); end
        def pbHideAbilitySplash(*); end
        def pbDisplay(_message); end
    end

    ClonedTrainer = Struct.new(:party)

    # A cloned party member: its style values and whether it has fainted.
    PartyMember = Struct.new(:ev, :fainted) do
        def fainted? = fainted
        def calc_stats; end
    end

    def setup
        %i[FIGHTING DARK FAIRY].each { |type| create_type(id: type) }
        @battle = OptionTestBattle.new
    end

    def trigger(*attacking_types)
        battler = FrontBattler.new(battle: @battle)
        battler.attacking_types = attacking_types
        BattleHandlers.triggerAbilityOnSwitchIn(:FALSEFRONT, battler, @battle)
        battler
    end

    def test_false_front_adds_the_type_picked
        battler = trigger

        assert_equal [battler, %w[Fighting Dark Fairy], 0], @battle.asked
        assert_equal [[:Type3, :FAIRY]], battler.applied_effects
    end

    def test_false_fronts_ai_default_is_the_last_type_it_can_attack_with
        trigger(:FIGHTING, :DARK)

        assert_equal 1, @battle.asked.last
    end

    def test_primeval_imposter_takes_the_unfainted_clones_in_order
        battle = ImposterBattle.new
        battler = ImposterBattler.new(battle: battle, boss: true)
        first, fainted, last = [false, true, false].map { |isFainted| PartyMember.new({ ATTACK: 5 }, isFainted) }
        NPCTrainer.stub(:cloneFromPlayer, ClonedTrainer.new([first, fainted, last])) do
            BattleHandlers.triggerAbilityOnSwitchIn(:PRIMEVALIMPOSTER, battler, battle)
        end

        assert_equal [[first, last], [0, 1], first], [battle.party, battle.party_order, battler.became]
    end

    # A side's active effects, by turns left; only the screens count.
    ScreenSide = Struct.new(:index, :effects) do
        def eachEffect(_onlyActive)
            effects.each { |effect, turns| yield effect, turns, Struct.new(:is_screen?).new(effect != :Spikes) }
        end
    end
    ScreenBattle = Struct.new(:sides)

    # Each screen scores 20, plus 10 a turn left: gained when the foe's, lost when ours.
    def test_screen_cleaners_ai_score_weighs_the_screens_on_each_side
        battle = ScreenBattle.new([ScreenSide.new(0, { Reflect: 1, Spikes: 3 }), ScreenSide.new(1, { LightScreen: 4 })])

        assert_equal 30, BattleHandlers.triggerAbilityOnSwitchIn(:SCREENCLEANER, TestBattler.new(index: 0), battle, true)
    end
end
