require_relative "../../../../support/test_helper"

# Covers the handlers the Latias/Latios and Kyogre/Groudon reworks added or changed: EONASSIST,
# PROBEWEAKNESS's splash and AFTERSHOCK.
class UserAbilitiesEndOfMoveTest < Minitest::Test
    def trigger(ability, user, targets, move, battle)
        BattleHandlers.triggerUserAbilityEndOfMove(ability, user, targets, move, battle, [])
    end

    # AFTERSHOCK

    # The effects of a user with the given keywords after it hits the battlers at indexes 3 and 1
    # with Earthquake of the calculated types and category given.
    def effects_after_earthquake(types: [:GROUND], category: 0, **user)
        user = TestBattler.new(index: 0, **user)
        targets = [3, 1].map { |index| TestBattler.new(index: index) }
        move = make_move(id: :EARTHQUAKE, category: category)
        move.stub(:calcTypes, types) { trigger(:AFTERSHOCK, user, targets, move, nil) }
        user.effects
    end

    def test_aftershock_stores_a_damaging_ground_move_and_its_first_target
        assert_equal({ AftershockMoveId: :EARTHQUAKE, AftershockTarget: 3 }, effects_after_earthquake)
    end

    def test_aftershock_stores_a_move_whose_second_type_is_ground
        assert_equal :EARTHQUAKE, effects_after_earthquake(types: %i[FIRE GROUND])[:AftershockMoveId]
    end

    def test_aftershock_does_not_store_a_move_of_another_type
        assert_empty effects_after_earthquake(types: [:FIRE])
    end

    def test_aftershock_does_not_store_a_status_move
        assert_empty effects_after_earthquake(category: 2)
    end

    def test_an_aftershock_attack_does_not_store_another
        assert_equal({ AftershockUsedFlag: true }, effects_after_earthquake(effects: { AftershockUsedFlag: true }))
    end

    def test_aftershock_stores_nothing_for_a_dummy_user
        assert_empty effects_after_earthquake(dummy: true)
    end

    # EONASSIST

    # A user at index 0 with an ally at 2 and a foe at 1, each with the items given.
    def eon_assist_battle(ally: {}, foe: {})
        user = TestBattler.new(index: 0, name: "Latias")
        ally_battler = TestBattler.new(index: 2, name: "Ally", **ally)
        foe_battler = TestBattler.new(index: 1, name: "Foe", **foe)
        battle = TestBattle.new(battlers: [user, foe_battler, ally_battler])
        [user, ally_battler, foe_battler, battle]
    end

    def ally_move(battle, category: 2)
        make_move(battle: battle, category: category, target: :NearAlly)
    end

    def team_buff_move(battle)
        make_move(PokeBattle_Move_RaiseUserAtk3AlliesAtk1, battle: battle, category: 2, target: :User)
    end

    def test_an_ally_targeting_status_move_gives_the_ally_eon_dew
        user, ally, _foe, battle = eon_assist_battle
        trigger(:EONASSIST, user, [ally], ally_move(battle), battle)

        assert_equal [:EONDEW], ally.items
    end

    def test_eon_dew_is_announced_inside_the_users_ability_splash
        user, ally, _foe, battle = eon_assist_battle
        trigger(:EONASSIST, user, [ally], ally_move(battle), battle)

        assert_equal [[:show, user, :EONASSIST], [:hide, user]], battle.splashes
        assert_equal ["Latias manifested Eon Dew!"], battle.messages
    end

    def test_eon_dew_replaces_the_allys_item
        user, ally, _foe, battle = eon_assist_battle(ally: { items: [:LEFTOVERS] })
        trigger(:EONASSIST, user, [ally], ally_move(battle), battle)

        assert_equal [:EONDEW], ally.items
    end

    def test_eon_dew_replaces_every_item_an_ally_holds
        user, ally, _foe, battle = eon_assist_battle(ally: { items: %i[LEFTOVERS CHARCOAL] })
        trigger(:EONASSIST, user, [ally], ally_move(battle), battle)

        assert_equal [:EONDEW], ally.items
    end

    def test_a_team_buff_gives_every_ally_eon_dew_though_none_is_targeted
        user, ally, _foe, battle = eon_assist_battle
        trigger(:EONASSIST, user, [], team_buff_move(battle), battle)

        assert_equal [:EONDEW], ally.items
    end

    def test_a_status_move_buffing_every_ally_gives_eon_dew_too
        user, ally, _foe, battle = eon_assist_battle
        fandango = make_move(PokeBattle_Move_RaiseUserAndAlliesSpe1Acc4, battle: battle, category: 2, target: :User)
        trigger(:EONASSIST, user, [], fandango, battle)

        assert_equal [:EONDEW], ally.items
    end

    def test_a_damaging_move_buffing_every_ally_gives_nothing
        user, ally, _foe, battle = eon_assist_battle
        kick_drum = make_move(PokeBattle_Move_RaiseUserAndAlliesSpdAcc1, battle: battle, category: 0, target: :NearOther)
        trigger(:EONASSIST, user, [], kick_drum, battle)

        assert_empty ally.items
    end

    def test_neither_the_user_nor_a_foe_receives_eon_dew
        user, _ally, foe, battle = eon_assist_battle
        trigger(:EONASSIST, user, [foe], team_buff_move(battle), battle)

        assert_equal [[], []], [user.items, foe.items]
    end

    def test_a_damaging_move_gives_nothing
        user, ally, _foe, battle = eon_assist_battle
        trigger(:EONASSIST, user, [ally], ally_move(battle, category: 0), battle)

        assert_empty ally.items
        assert_empty battle.splashes
    end

    def test_a_status_move_targeting_no_ally_gives_nothing
        user, ally, _foe, battle = eon_assist_battle
        trigger(:EONASSIST, user, [ally], make_move(battle: battle, category: 2, target: :User), battle)

        assert_empty ally.items
    end

    def test_an_ally_the_move_did_not_reach_gets_nothing
        user, ally, _foe, battle = eon_assist_battle
        trigger(:EONASSIST, user, [], ally_move(battle), battle)

        assert_empty ally.items
        assert_empty battle.messages
    end

    def test_an_ally_already_holding_eon_dew_is_left_alone
        user, ally, _foe, battle = eon_assist_battle(ally: { items: [:EONDEW] })
        trigger(:EONASSIST, user, [ally], ally_move(battle), battle)

        assert_equal [:EONDEW], ally.items
        assert_empty battle.splashes
    end

    def test_an_ally_holding_an_unlosable_item_keeps_it
        user, ally, _foe, battle = eon_assist_battle(ally: { items: [:LUNCHBOX], unlosable_items: [:LUNCHBOX] })
        trigger(:EONASSIST, user, [ally], ally_move(battle), battle)

        assert_equal [:LUNCHBOX], ally.items
        assert_empty battle.messages
    end

    def test_an_ally_the_move_left_unaffected_keeps_its_item
        user, ally, _foe, battle = eon_assist_battle(ally: { items: [:LEFTOVERS] })
        ally.damageState.unaffected = true
        trigger(:EONASSIST, user, [ally], ally_move(battle), battle)

        assert_equal [:LEFTOVERS], ally.items
    end

    def test_a_fainted_ally_gets_nothing
        user, ally, _foe, battle = eon_assist_battle(ally: { fainted: true })
        trigger(:EONASSIST, user, [], team_buff_move(battle), battle)

        assert_empty ally.items
    end

    # PROBEWEAKNESS

    # A user at index 0 and a target at 1, the move damaging and able to crit at random by default.
    def probe_battle(user: {}, category: 0, flags: ["CanRandomCrit"])
        user_battler = TestBattler.new(index: 0, name: "Prober", effects: { ProbeWeakness: 0 }, **user)
        target = TestBattler.new(index: 1, name: "Target")
        battle = TestBattle.new(battlers: [user_battler, target])
        move = make_move(battle: battle, category: category, flags: flags)
        [user_battler, target, move, battle]
    end

    def test_a_non_critical_hit_doubles_the_users_critical_hit_chance
        user, target, move, battle = probe_battle
        trigger(:PROBEWEAKNESS, user, [target], move, battle)

        assert_equal 1, user.effects[:ProbeWeakness]
    end

    def test_probe_weakness_is_announced_inside_the_users_ability_splash
        user, target, move, battle = probe_battle
        trigger(:PROBEWEAKNESS, user, [target], move, battle)

        assert_equal [[:show, user, :PROBEWEAKNESS], [:hide, user]], battle.splashes
        assert_equal ["Prober sharpens its instincts, doubling its critical hit chance!"], battle.messages
    end

    def test_it_triggers_once_however_many_targets_qualify
        user, target, move, battle = probe_battle
        second = TestBattler.new(index: 3)
        trigger(:PROBEWEAKNESS, user, [target, second], move, battle)

        assert_equal 1, user.effects[:ProbeWeakness]
    end

    def test_a_later_target_qualifies_when_an_earlier_one_does_not
        user, target, move, battle = probe_battle
        target.damageState.critical = true
        second = TestBattler.new(index: 3)
        trigger(:PROBEWEAKNESS, user, [target, second], move, battle)

        assert_equal 1, user.effects[:ProbeWeakness]
    end

    def test_nothing_happens_for_a_critical_hit
        user, target, move, battle = probe_battle
        target.damageState.critical = true
        trigger(:PROBEWEAKNESS, user, [target], move, battle)

        assert_equal 0, user.effects[:ProbeWeakness]
        assert_empty battle.splashes
    end

    def test_nothing_happens_for_an_unaffected_target
        user, target, move, battle = probe_battle
        target.damageState.unaffected = true
        trigger(:PROBEWEAKNESS, user, [target], move, battle)

        assert_equal 0, user.effects[:ProbeWeakness]
    end

    def test_nothing_happens_for_a_move_that_cannot_crit_at_random
        user, target, move, battle = probe_battle(flags: [])
        trigger(:PROBEWEAKNESS, user, [target], move, battle)

        assert_equal 0, user.effects[:ProbeWeakness]
    end

    def test_a_raised_crit_chance_lets_a_move_that_cannot_crit_at_random_qualify
        user, target, move, battle = probe_battle(user: { effects: { ProbeWeakness: 0, RaisedCritChance: 1 } }, flags: [])
        trigger(:PROBEWEAKNESS, user, [target], move, battle)

        assert_equal 1, user.effects[:ProbeWeakness]
    end

    def test_nothing_happens_for_a_status_move
        user, target, move, battle = probe_battle(category: 2)
        trigger(:PROBEWEAKNESS, user, [target], move, battle)

        assert_equal 0, user.effects[:ProbeWeakness]
    end

    def test_nothing_happens_for_a_dummy_user
        user, target, move, battle = probe_battle(user: { dummy: true })
        trigger(:PROBEWEAKNESS, user, [target], move, battle)

        assert_equal 0, user.effects[:ProbeWeakness]
    end
end
