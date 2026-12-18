require_relative "../../support/test_helper"

class BattlerAbilityItemTest < Minitest::Test
    class AbilityLossBattle < TestBattle
        def pbEndPrimordialWeather; end
    end

    # A TestBattler with real ability queries that skips the form and effect upkeep
    # pbOnAbilitiesLost does before its item drop, and records each item removed.
    class AbilityLossBattler < TestBattler
        attr_reader :removed

        def initialize(abilities: [], **keywords)
            super
            @ability_ids = abilities
            @removed = []
        end

        def disableEffect(_effect, _ignoreFainted = false); end
        def pbCheckFormOnWeatherChange(_abilityLossCheck = false); end

        def removeItem(item)
            @removed.push(item)
            super
        end
    end

    def setup
        create_ability(id: :BOTHHANDS, flags: ["MultipleItems"])
        create_ability(id: :PLAIN)
        create_item(id: :KEPT, name: "Kept")
        create_item(id: :FIRST, name: "First")
        create_item(id: :SECOND, name: "Second")
        @battle = AbilityLossBattle.new
    end

    def make_battler(abilities)
        AbilityLossBattler.new(abilities: abilities, items: %i[KEPT FIRST SECOND], battle: @battle)
    end

    def test_losing_a_multiple_items_ability_removes_all_but_the_first_item_one_by_one
        battler = make_battler([:PLAIN])
        battler.pbOnAbilitiesLost([:BOTHHANDS])

        assert_equal %i[FIRST SECOND], battler.removed
        assert_equal [:KEPT], battler.items
        assert_equal ["Test dropped all of its items except Kept!"], @battle.messages
    end

    def test_keeping_a_multiple_items_ability_drops_nothing
        battler = make_battler([:BOTHHANDS])
        battler.pbOnAbilitiesLost(%i[BOTHHANDS PLAIN])

        assert_empty battler.removed
        assert_empty @battle.messages
    end

    # A TestBattler whose abilities are its real ability list, and which records the healing asked of it.
    class AbilityBattler < TestBattler
        attr_reader :healed

        def initialize(abilities: [], **keywords)
            super
            @ability_ids = abilities
        end

        def applyFractionalHealing(fraction) = @healed = fraction
    end

    # A TestBattle with the sides, trainers and tribe splashes pbAbilitiesOnFainting reads.
    class FaintingBattle < AbilityLossBattle
        attr_reader :positions, :sides, :opponent, :player, :tribe_splashes

        def initialize(opponent:, field:)
            super()
            @positions = [Struct.new(:applied) { def applyEffect(*effect) = self.applied = effect }.new]
            @sides = %i[own_side foe_side]
            @opponent = opponent
            @field = field
            @tribe_splashes = []
        end

        def abilitiesNeutralized? = false
        def pbPriority(_bySpeed = false) = []
        def pbFindBattler(idxParty, _idxBattlerOther = 0) = idxParty.zero? ? @field : nil
        def pbShowTribeSplash(side, tribe, trainerName:) = @tribe_splashes << [side, tribe, trainerName]
        def pbHideTribeSplash(side) = @tribe_splashes << [:hide, side]
    end

    # A trainer whose tribal bonus is Scourge when scourge is set.
    Trainer = Struct.new(:name, :party, :scourge) do
        def tribalBonus = self
        def hasTribeBonus?(tribe) = scourge && tribe == :SCOURGE
    end

    # A party member that records the fraction it was healed by.
    Member = Struct.new(:hp, :totalhp, :fainted, :healed) do
        def fainted? = fainted
        def healByFraction(fraction) = self.healed = fraction
    end

    def test_a_foe_with_scourge_heals_its_hurt_team_when_a_battler_faints
        party = [Member.new(1, 2), Member.new(0, 2, true), Member.new(2, 2), Member.new(1, 2)]
        field = AbilityBattler.new
        battle = FaintingBattle.new(opponent: [Trainer.new("Calm", [Member.new(1, 2)]), Trainer.new("Rival", party, true)], field: field)
        AbilityBattler.new(battle: battle).pbAbilitiesOnFainting
        expected = [["The opposing Rival's team takes joy in Test's pain!"], [[:foe_side, :SCOURGE, "Rival"], [:hide, :foe_side]]]

        assert_equal expected, [battle.messages, battle.tribe_splashes]
        assert_equal [0.1, nil, nil, 0.1], [field.healed, *party[1..].map(&:healed)]
    end

    def test_each_active_ability_hears_of_hp_dropping_and_of_dropping_below_half
        heard = []
        BattleHandlers::AbilityOnHPDropped.add(:PLAIN, proc { |ability, *| heard << [:dropped, ability] })
        BattleHandlers::AbilityOnHPDroppedBelowHalf.add(:PLAIN, proc { |ability, *| (heard << [:below_half, ability]) && true })
        battler = AbilityBattler.new(abilities: %i[PLAIN BOTHHANDS], hp: 4, totalhp: 10, battle: FaintingBattle.new(opponent: [], field: nil))

        assert_equal [true, false], [battler.pbAbilitiesOnDamageTaken(6), battler.pbAbilitiesOnDamageTaken(4, 3)]
        assert_equal [[:dropped, :PLAIN], [:below_half, :PLAIN], [:dropped, :PLAIN]], heard
    end

    def test_pluripotence_copies_the_direct_foes_copyable_legal_abilities
        create_ability(id: :PLURIPOTENCE)
        create_ability(id: :ALPHA, name: "Alpha")
        create_ability(id: :LOCKED, flags: ["Uncopyable"])
        create_species(id: :MIMICKED, name: "Mimicked")
        foe = TestBattler.new(pokemon: Struct.new(:species_data).new(Struct.new(:legalAbilities).new(%i[ALPHA LOCKED])))
        foe.species = :MIMICKED
        battler = AbilityBattler.new(abilities: [:PLURIPOTENCE], battle: @battle)
        battler.stub(:pbDirectOpposing, foe) { battler.pbContinualAbilityChecks(true) }

        assert_equal [[:ALPHA], ["Mimicked? Test can be that, if it wishes.", "Test imitated the Ability Alpha!"]], [battler.abilities, @battle.messages]
    end

    # A TestBattler that removes items as the game's battler does.
    class RealRemovalBattler < TestBattler
        def removeItem(item) = PokeBattle_Battler.instance_method(:removeItem).bind_call(self, item)
    end

    def test_removing_the_last_item_marks_it_lost
        battle = Struct.new(:scene) { def updateTribeCounts = nil }.new
        battler = RealRemovalBattler.new(items: %i[KEPT FIRST], battle: battle)
        battler.removeItem(:FIRST)
        lost_after_one = battler.applied_effects.dup
        battler.removeItem(:KEPT)

        assert_equal [[], [[:ItemLost, nil]]], [lost_after_one, battler.applied_effects]
    end

    # The items pbHeldItemTriggered was called with, as [item, ownitem, fling], from running the block
    # on a battler holding items.
    def triggered_items(battler)
        triggered = []
        battler.stub(:pbHeldItemTriggered, ->(*args) { triggered << args }) { yield battler }
        triggered
    end

    def test_a_forced_positive_berry_triggers_after_the_other_checks
        BattleHandlers::TargetItemOnHitPositiveBerry.add(:FIRST, proc { true })
        battler = TestBattler.new(battle: @battle)
        triggered = battler.stub(:pbItemHPHealCheck, nil) do
            battler.stub(:pbItemStatusCureCheck, nil) do
                battler.stub(:pbItemEndOfMoveCheck, nil) do
                    triggered_items(battler) { |b| [b.pbHeldItemTriggerCheck(:FIRST, true), b.pbHeldItemTriggerCheck] }
                end
            end
        end

        assert_equal [[:FIRST, false, true]], triggered
    end

    def test_end_of_move_items_trigger_from_either_handler
        BattleHandlers::EndOfMoveItem.add(:FIRST, proc { true })
        BattleHandlers::EndOfMoveStatRestoreItem.add(:SECOND, proc { true })
        held = triggered_items(TestBattler.new(items: %i[FIRST KEPT SECOND], battle: @battle), &:pbItemEndOfMoveCheck)
        forced = triggered_items(TestBattler.new(battle: @battle)) { |b| b.pbItemEndOfMoveCheck(:SECOND, true) }

        assert_equal [[[:FIRST, true, false], [:SECOND, true, false]], [[:SECOND, false, true]]], [held, forced]
    end
end
