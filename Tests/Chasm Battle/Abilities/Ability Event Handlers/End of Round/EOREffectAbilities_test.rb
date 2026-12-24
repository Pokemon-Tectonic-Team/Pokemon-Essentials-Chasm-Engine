require_relative "../../../../support/test_helper"

class EOREffectAbilitiesTest < Minitest::Test
    # A TestBattler with real stat steps that records what a handler does to it in actions, in
    # order. Only the stats in raisable and lowerable can change. protected_from_indirect makes it
    # take no indirect damage.
    class EORBattler < TestBattler
        attr_reader :actions
        attr_writer :battle

        def initialize(steps: {}, raisable: [], lowerable: [], protected_from_indirect: false, **keywords)
            super(**keywords)
            @steps = steps
            @raisable = raisable
            @lowerable = lowerable
            @protected_from_indirect = protected_from_indirect
            @actions = []
        end

        def takesIndirectDamage?(_showMsg = false, _aiCheck = false) = !@protected_from_indirect
        def pbCanRaiseStatStep?(stat, *) = @raisable.include?(stat)
        def pbCanLowerStatStep?(stat, *) = @lowerable.include?(stat)

        def tryRaiseStat(stat, _user, increment: 1)
            return false unless @raisable.include?(stat)
            @actions << [:raise, stat, increment]
            true
        end

        def tryLowerStat(stat, _user, increment: 1)
            return false unless @lowerable.include?(stat)
            @actions << [:lower, stat, increment]
            true
        end

        def applyFractionalDamage(fraction, _showDamageAnimation = true)
            @actions << [:damage, fraction]
        end

        def pbRecoverHP(amount)
            @actions << [:recover, amount]
        end

        def pbItemStatRestoreCheck
            @actions << [:restore_check]
        end
    end

    # A TestBattle its battlers belong to, which rolls 0 every time, has a room active or not as
    # given, and records each forced move with the user's stored Aftershock at that moment.
    class EORBattle < TestBattle
        attr_reader :battlers, :forced_moves

        def initialize(room: false, **keywords)
            super(**keywords)
            @room = room
            @forced_moves = []
            @battlers.each { |battler| battler.battle = self }
        end

        def roomActive? = @room
        def pbRandom(_max) = 0

        def forceUseMove(user, move, target = -1, **options)
            @forced_moves << [user, move, target, options, user.effects[:AftershockMoveId]]
        end
    end

    def trigger(ability, battler, battle)
        BattleHandlers.triggerEOREffectAbility(ability, battler, battle)
    end

    # A battle of the holder at index 0, a foe at 1 and an ally at 2.
    def full_battle(foe: {}, **battle)
        holder = EORBattler.new(index: 0, name: "Holder")
        foe_battler = EORBattler.new(index: 1, name: "Foe", **foe)
        ally = EORBattler.new(index: 2, name: "Ally")
        [EORBattle.new(battlers: [holder, foe_battler, ally], **battle), holder, foe_battler, ally]
    end

    # A battle of the holder alone.
    def lone_battle(room: false, **holder)
        battler = EORBattler.new(index: 0, name: "Holder", **holder)
        [EORBattle.new(battlers: [battler], room: room), battler]
    end

    # IGNITIONCYCLE

    def test_ignition_cycle_raises_speed_by_three_steps_then_costs_an_eighth_of_hp
        battle, holder = lone_battle(steps: { SPEED: 0 }, raisable: [:SPEED])
        trigger(:IGNITIONCYCLE, holder, battle)

        assert_equal [[:raise, :SPEED, 3], [:damage, 1.0 / 8.0]], holder.actions
        assert_equal ["Holder's inner fire flared up!"], battle.messages
    end

    def test_ignition_cycle_at_max_speed_resets_speed_and_heals_fully
        battle, holder = lone_battle(steps: { SPEED: PokeBattle_Battler::STAT_STEP_BOUND }, raisable: [:SPEED], hp: 30, totalhp: 100)
        trigger(:IGNITIONCYCLE, holder, battle)

        assert_equal 0, holder.steps[:SPEED]
        assert_equal [[:recover, 70]], holder.actions
        assert_equal ["Holder finally cooled off!"], battle.messages
    end

    def test_ignition_cycle_costs_nothing_when_speed_cannot_be_raised
        battle, holder = lone_battle(steps: { SPEED: 0 })
        trigger(:IGNITIONCYCLE, holder, battle)

        assert_empty holder.actions
        assert_empty battle.messages
        assert_equal [[:show, holder, :IGNITIONCYCLE], [:hide, holder]], battle.splashes
    end

    # NOXIOUS

    def test_noxious_hurts_every_other_battler
        battle, holder, foe, ally = full_battle
        trigger(:NOXIOUS, holder, battle)

        assert_equal [[], [[:damage, 1.0 / 12.0]], [[:damage, 1.0 / 12.0]]], [holder, foe, ally].map(&:actions)
        assert_equal ["Foe is hurt by the noxious presence!", "Ally is hurt by the noxious presence!"], battle.messages
    end

    def test_noxious_spares_a_battler_that_takes_no_indirect_damage
        battle, holder, foe = full_battle(foe: { protected_from_indirect: true })
        trigger(:NOXIOUS, holder, battle)

        assert_empty foe.actions
    end

    def test_noxious_shows_nothing_with_no_other_battler
        battle, holder = lone_battle
        trigger(:NOXIOUS, holder, battle)

        assert_empty battle.splashes
    end

    # PERSONALDEMESNE

    def test_personal_demesne_hurts_only_foes_in_a_room
        battle, holder, foe, ally = full_battle(room: true)
        trigger(:PERSONALDEMESNE, holder, battle)

        assert_equal [[], [[:damage, 1.0 / 10.0]], []], [holder, foe, ally].map(&:actions)
        assert_equal ["Foe is hurt by the foreboding presence!"], battle.messages
    end

    def test_personal_demesne_does_nothing_outside_a_room
        battle, holder, foe = full_battle
        trigger(:PERSONALDEMESNE, holder, battle)

        assert_empty foe.actions
        assert_empty battle.splashes
    end

    def test_personal_demesne_shows_nothing_with_no_foe
        battle, holder = lone_battle(room: true)
        trigger(:PERSONALDEMESNE, holder, battle)

        assert_empty battle.splashes
    end

    # AFTERSHOCK

    # The stored move is cleared first, so the forced use can't find it still waiting.
    def test_aftershock_clears_the_stored_move_then_uses_it_on_its_target
        create_move(id: :EARTHQUAKE)
        battle, holder = lone_battle(effects: { AftershockMoveId: :EARTHQUAKE, AftershockTarget: 3 })
        trigger(:AFTERSHOCK, holder, battle)

        options = { moveUsageEffect: :AftershockUsedFlag, ability: :AFTERSHOCK }

        assert_equal [[holder, :EARTHQUAKE, 3, options, nil]], battle.forced_moves
        assert_equal({ AftershockMoveId: nil, AftershockTarget: -1 }, holder.effects)
    end

    def test_aftershock_does_nothing_with_no_stored_move
        battle, holder = lone_battle(effects: { AftershockMoveId: nil, AftershockTarget: -1 })
        trigger(:AFTERSHOCK, holder, battle)

        assert_empty battle.forced_moves
    end

    # MOODY

    def test_moody_raises_one_stat_and_lowers_another
        battle, holder = lone_battle(raisable: %i[ATTACK DEFENSE], lowerable: %i[ATTACK DEFENSE])
        trigger(:MOODY, holder, battle)

        assert_equal [[:raise, :ATTACK, 3], [:lower, :DEFENSE, 1], [:restore_check]], holder.actions
        assert_equal [[:show, holder, :MOODY], [:hide, holder]], battle.splashes
    end

    def test_moody_only_raises_when_no_other_stat_can_be_lowered
        battle, holder = lone_battle(raisable: [:ATTACK], lowerable: [:ATTACK])
        trigger(:MOODY, holder, battle)

        assert_equal [[:raise, :ATTACK, 3]], holder.actions
    end

    def test_moody_only_lowers_when_no_stat_can_be_raised
        battle, holder = lone_battle(lowerable: [:SPEED])
        trigger(:MOODY, holder, battle)

        assert_equal [[:lower, :SPEED, 1], [:restore_check]], holder.actions
    end

    def test_moody_shows_nothing_when_no_stat_can_change
        battle, holder = lone_battle
        trigger(:MOODY, holder, battle)

        assert_empty holder.actions
        assert_empty battle.splashes
    end
end
