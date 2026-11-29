require_relative "../../support/test_helper"

class BattlerStatsTest < Minitest::Test
    # What the stat queries read from the battle: field effects (rooms), weather, global abilities,
    # curses, and the animations and messages they show.
    class StatsBattle
        attr_reader :field, :messages, :animations

        Field = Struct.new(:effects) do
            def effectActive?(effect) = effects.include?(effect)
        end

        def initialize(field_effects: [], weather: :None, icy: false, sandy: false, global_abilities: [], curses: [])
            @field = Field.new(field_effects)
            @weather = weather
            @icy = icy
            @sandy = sandy
            @global_abilities = global_abilities
            @curses = curses
            @messages = []
            @animations = []
        end

        def icy? = @icy
        def sandy? = @sandy
        def pbWeather = @weather
        def pbCheckGlobalAbility(ability) = @global_abilities.include?(ability)
        def curseActive?(curse) = @curses.include?(curse)
        def pbDisplay(message) = @messages.push(message)

        def pbCommonAnimation(name, battler)
            @animations.push([name, battler])
        end
    end

    Side = Struct.new(:effects) do
        def effectActive?(effect) = effects.include?(effect)
    end

    StyleValues = Struct.new(:ev)

    # An owner whose tribal bonus gives the stat bonuses and tribe bonuses given.
    Owner = Struct.new(:tribalBonus)
    TribalBonus = Struct.new(:stats, :tribes) do
        def getTribeBonusStats(_battler) = stats
        def hasTribeBonus?(tribe) = tribes.include?(tribe)
    end

    # A TestBattler with base stats, stat steps, style values, an owner, a side, allies, types and a
    # status, answering the queries Battler_Stats reads that the harness doesn't load. pbSpeed is the
    # game's, not TestBattler's.
    class StatsBattler < TestBattler
        def initialize(attack: 50, defense: 50, spatk: 50, spdef: 50, speed: 50, steps: {}, style_values: {},
                       owner: nil, side_effects: [], allies: [], types: [], status: nil, owned_by_player: false,
                       battle: StatsBattle.new, level: 50, **keywords)
            super(speed: speed, battle: battle, level: level, pokemon: StyleValues.new(Hash.new(0).merge(style_values)), **keywords)
            @attack = attack
            @defense = defense
            @spatk = spatk
            @spdef = spdef
            @steps = Hash.new(0).merge(steps)
            @owner = owner
            @side = Side.new(side_effects)
            @allies = allies
            @types = types
            @status = status
            @owned_by_player = owned_by_player
        end

        def pbSpeed(...) = PokeBattle_Battler.instance_method(:pbSpeed).bind_call(self, ...)

        attr_reader :owner

        def hasTribeBonus?(tribeID)
            return false unless owner
            owner.tribalBonus.hasTribeBonus?(tribeID)
        end

        def pbOwnSide = @side
        def eachAlly(_nearOnly = false, &) = @allies.each(&)
        def eachActiveAbility(_ignore_fainted = false, ignoreGas: false, &) = @abilities.each(&) # rubocop:disable Lint/UnusedMethodArgument -- keyword names match the game's signature
        def ignoreAbilityInAI?(_checkAbility, _aiCheck) = false
        def pbHasType?(type) = @types.include?(type)
        def numbed? = @status == :NUMB
        def waterlogged? = @status == :WATERLOG
        def pbOwnedByPlayer? = @owned_by_player
        def hasActiveAbilityAI?(checkAbility, ignore_fainted = false) = hasActiveAbility?(checkAbility, ignore_fainted)
        def shouldAbilityApply?(checkAbility, _checkingForAI) = hasActiveAbility?(checkAbility)
        def shouldItemApply?(checkItem, _checkingForAI) = hasActiveItem?(checkItem)
        def eachAbilityShouldApply(aiCheck, &) = @abilities.select { |a| shouldAbilityApply?(a, aiCheck) }.each(&)
    end

    def battler(**keywords) = StatsBattler.new(**keywords)

    # The stat calcStatGlobal gives at level 50 with no style values: (base * 0.8 + 5).floor.
    def stat_from_base(base) = calcStatGlobal(base, 50, 0)

    def owner(stats: Hash.new(0), tribes: [])
        Owner.new(TribalBonus.new(stats, tribes))
    end

    # getPlainStat and plainStats

    def test_plain_stats_are_the_base_stats_outside_any_room
        subject = battler(attack: 10, defense: 20, spatk: 30, spdef: 40, speed: 50)
        expected = { ATTACK: 10, DEFENSE: 20, SPECIAL_ATTACK: 30, SPECIAL_DEFENSE: 40, SPEED: 50 }

        assert_equal expected, subject.plainStats
        assert_equal(expected, expected.keys.to_h { |stat| [stat, subject.getPlainStat(stat)] })
    end

    def test_the_plain_stat_of_a_non_battle_stat_is_minus_one
        assert_equal(-1, battler.getPlainStat(:HP))
    end

    # Rooms

    def room_stats(*rooms)
        battler(attack: 1, defense: 2, spatk: 3, spdef: 4, battle: StatsBattle.new(field_effects: rooms)).plainStats
    end

    def test_puzzle_room_swaps_the_attacking_stats
        assert_equal({ ATTACK: 3, DEFENSE: 2, SPECIAL_ATTACK: 1, SPECIAL_DEFENSE: 4, SPEED: 50 }, room_stats(:PuzzleRoom))
    end

    def test_odd_room_swaps_each_attacking_stat_with_its_defending_stat
        assert_equal({ ATTACK: 2, DEFENSE: 1, SPECIAL_ATTACK: 4, SPECIAL_DEFENSE: 3, SPEED: 50 }, room_stats(:OddRoom))
    end

    def test_puzzle_and_odd_room_together_swap_attack_with_sp_def
        assert_equal({ ATTACK: 4, DEFENSE: 1, SPECIAL_ATTACK: 2, SPECIAL_DEFENSE: 3, SPEED: 50 },
                     room_stats(:PuzzleRoom, :OddRoom))
    end

    # The game has no Wonder Room, so these stand it in to check the swaps kept for it.
    def wonder_room_stats(*rooms)
        subject = battler(attack: 1, defense: 2, spatk: 3, spdef: 4, battle: StatsBattle.new(field_effects: rooms))
        subject.stub(:wonderRoom?, true) { subject.plainStats }
    end

    def test_wonder_room_swaps_the_defending_stats
        assert_equal({ ATTACK: 1, DEFENSE: 4, SPECIAL_ATTACK: 3, SPECIAL_DEFENSE: 2, SPEED: 50 }, wonder_room_stats)
    end

    def test_wonder_and_odd_room_together_swap_defense_with_sp_atk
        assert_equal({ ATTACK: 2, DEFENSE: 3, SPECIAL_ATTACK: 4, SPECIAL_DEFENSE: 1, SPEED: 50 }, wonder_room_stats(:OddRoom))
    end

    def test_there_is_no_wonder_room
        refute_predicate battler, :wonderRoom?
    end

    # tribalBonusForStat and allStatBonus

    def test_a_battler_with_no_owner_has_no_tribal_bonus
        assert_equal 0, battler.tribalBonusForStat(:ATTACK)
    end

    def test_the_tribal_bonus_is_the_owners_bonus_for_that_stat
        subject = battler(owner: owner(stats: { ATTACK: 7, DEFENSE: 3 }))

        assert_equal [7, 3], [subject.tribalBonusForStat(:ATTACK), subject.tribalBonusForStat(:DEFENSE)]
    end

    def test_tribal_bonuses_add_to_every_base_stat
        bonuses = { ATTACK: 1, DEFENSE: 2, SPECIAL_ATTACK: 3, SPECIAL_DEFENSE: 4, SPEED: 5 }
        subject = battler(attack: 10, defense: 10, spatk: 10, spdef: 10, speed: 10, owner: owner(stats: bonuses))

        assert_equal({ ATTACK: 11, DEFENSE: 12, SPECIAL_ATTACK: 13, SPECIAL_DEFENSE: 14, SPEED: 15 }, subject.plainStats)
    end

    def test_there_is_no_all_stat_bonus
        assert_equal 0, battler.allStatBonus
    end

    # recalcStat

    def test_recalc_stat_uses_the_level_and_the_stats_style_value
        subject = battler(level: 40, style_values: { ATTACK: 10 })

        assert_equal calcStatGlobal(90, 40, 10), subject.recalcStat(:ATTACK, 90)
    end

    def test_recalc_stat_applies_stylish_and_accumulation
        results = %i[STYLISH ACCUMULATION].map do |ability|
            battler(style_values: { ATTACK: 10 }, abilities: [ability]).recalcStat(:ATTACK, 90)
        end

        assert_equal [calcStatGlobal(90, 50, 10, stylish: true), calcStatGlobal(90, 50, 10, accumulation: true)], results
    end

    # Base stats: effects, lock items, Eon Dew and Accumulation

    BASE_READERS = {
        ATTACK: :base_attack, DEFENSE: :base_defense, SPECIAL_ATTACK: :base_special_attack,
        SPECIAL_DEFENSE: :base_special_defense, SPEED: :base_speed
    }.freeze
    BASE_EFFECTS = {
        ATTACK: :BaseAttack, DEFENSE: :BaseDefense, SPECIAL_ATTACK: :BaseSpecialAttack,
        SPECIAL_DEFENSE: :BaseSpecialDefense, SPEED: :BaseSpeed
    }.freeze

    def base_stats(**keywords)
        subject = battler(**keywords)
        BASE_READERS.transform_values { |reader| subject.public_send(reader) }
    end

    def test_a_base_stat_effect_overrides_the_stat
        effects = BASE_EFFECTS.values.each_with_index.to_h { |effect, i| [effect, 100 + i] }

        assert_equal({ ATTACK: 100, DEFENSE: 101, SPECIAL_ATTACK: 102, SPECIAL_DEFENSE: 103, SPEED: 104 },
                     base_stats(effects: effects, items: [:EONDEW]))
    end

    def test_eon_dew_raises_every_stat_below_a_base_100_stat_to_it
        raised = stat_from_base(100)

        assert_equal BASE_READERS.keys.to_h { |stat| [stat, raised] }, base_stats(items: [:EONDEW])
    end

    def test_eon_dew_leaves_a_stat_already_above_it
        high = stat_from_base(100) + 1
        stats = base_stats(attack: high, defense: high, spatk: high, spdef: high, speed: high, items: [:EONDEW])

        assert_equal BASE_READERS.keys.to_h { |stat| [stat, high] }, stats
    end

    def test_eon_dew_raises_only_the_stats_below_it
        high = stat_from_base(100) + 20
        stats = base_stats(attack: high, spdef: high, items: [:EONDEW])

        assert_equal [high, stat_from_base(100), high], stats.values_at(:ATTACK, :SPECIAL_ATTACK, :SPECIAL_DEFENSE)
    end

    def test_eon_dew_adds_the_tribal_bonus_after_raising
        stats = base_stats(items: [:EONDEW], owner: owner(stats: Hash.new(5)))

        assert_equal BASE_READERS.keys.to_h { |stat| [stat, stat_from_base(100) + 5] }, stats
    end

    def test_eon_dew_does_nothing_while_items_are_inactive
        assert_equal BASE_READERS.keys.to_h { |stat| [stat, 50] }, base_stats(items: [:EONDEW], items_active: false)
    end

    def test_accumulation_ignores_eon_dew
        assert_equal BASE_READERS.keys.to_h { |stat| [stat, 50] }, base_stats(items: [:EONDEW], abilities: [:ACCUMULATION])
    end

    def test_the_power_key_sets_attack_and_defense_from_base_120
        locked = stat_from_base(120)

        assert_equal [locked, locked, 50, 50], base_stats(items: [:POWERKEY]).values_at(:ATTACK, :DEFENSE, :SPECIAL_ATTACK, :SPECIAL_DEFENSE)
    end

    def test_the_power_lock_sets_only_attack_from_base_120
        assert_equal [stat_from_base(120), 50], base_stats(items: [:POWERLOCK]).values_at(:ATTACK, :DEFENSE)
    end

    def test_the_energy_key_sets_both_special_stats_from_base_120
        locked = stat_from_base(120)

        assert_equal [50, 50, locked, locked], base_stats(items: [:ENERGYKEY]).values_at(:ATTACK, :DEFENSE, :SPECIAL_ATTACK, :SPECIAL_DEFENSE)
    end

    def test_the_energy_lock_sets_only_sp_atk_from_base_120
        assert_equal [stat_from_base(120), 50], base_stats(items: [:ENERGYLOCK]).values_at(:SPECIAL_ATTACK, :SPECIAL_DEFENSE)
    end

    def test_a_lock_item_takes_precedence_over_eon_dew
        high = stat_from_base(120)
        stats = base_stats(items: %i[POWERKEY EONDEW])

        assert_equal [high, high, stat_from_base(100)], stats.values_at(:ATTACK, :DEFENSE, :SPECIAL_ATTACK)
    end

    def test_accumulation_ignores_lock_items
        stats = base_stats(items: %i[POWERKEY ENERGYKEY], abilities: [:ACCUMULATION])

        assert_equal BASE_READERS.keys.to_h { |stat| [stat, 50] }, stats
    end

    def test_eon_dew_stat_is_the_higher_of_the_current_and_base_100_stat
        subject = battler

        assert_equal [stat_from_base(100), 500], [subject.eonDewStat(:SPEED, 1), subject.eonDewStat(:SPEED, 500)]
    end

    # pbAttack, pbSpAtk, pbDefense, pbSpDef: shared behaviour

    FINAL_READERS = {
        ATTACK: :pbAttack, DEFENSE: :pbDefense, SPECIAL_ATTACK: :pbSpAtk, SPECIAL_DEFENSE: :pbSpDef, SPEED: :pbSpeed
    }.freeze
    HANDLER_PREFIXES = {
        ATTACK: "AttackCalc", DEFENSE: "DefenseCalc", SPECIAL_ATTACK: "SpecialAttackCalc", SPECIAL_DEFENSE: "SpecialDefenseCalc"
    }.freeze

    def final_stats(subject)
        FINAL_READERS.transform_values { |reader| subject.public_send(reader) }
    end

    def test_a_fainted_battler_has_stats_of_one
        assert_equal FINAL_READERS.keys.to_h { |stat| [stat, 1] }, final_stats(battler(fainted: true))
    end

    def test_a_fainted_dummy_keeps_its_stats
        assert_equal FINAL_READERS.keys.to_h { |stat| [stat, 50] }, final_stats(battler(fainted: true, dummy: true))
    end

    def test_stat_steps_multiply_the_stats
        steps = { ATTACK: 2, DEFENSE: -2, SPECIAL_ATTACK: 4, SPECIAL_DEFENSE: 8, SPEED: -8 }

        assert_equal({ ATTACK: 75, DEFENSE: 33, SPECIAL_ATTACK: 100, SPECIAL_DEFENSE: 150, SPEED: 16 },
                     final_stats(battler(steps: steps)))
    end

    def test_a_given_step_replaces_the_battlers_own
        subject = battler(steps: { ATTACK: 2 })

        assert_equal 50, subject.pbAttack(false, 0)
    end

    def test_a_final_stat_is_never_below_one
        assert_equal FINAL_READERS.keys.to_h { |stat| [stat, 1] }, final_stats(battler(attack: 0, defense: 0, spatk: 0, spdef: 0, speed: 0))
    end

    def test_the_users_ability_handlers_multiply_its_stats
        HANDLER_PREFIXES.each_value do |prefix|
            BattleHandlers.const_get("#{prefix}UserAbility").add(:TESTABILITY, proc { |_a, _u, _b, mult| mult * 2 })
        end
        BattleHandlers::SpeedCalcAbility.add(:TESTABILITY, proc { |_a, _b, mult| mult * 2 })

        assert_equal FINAL_READERS.keys.to_h { |stat| [stat, 100] }, final_stats(battler(abilities: [:TESTABILITY]))
    end

    def test_an_allys_ability_handlers_multiply_the_battlers_stats
        HANDLER_PREFIXES.each_value do |prefix|
            BattleHandlers.const_get("#{prefix}AllyAbility").add(:TESTABILITY, proc { |_a, _u, _b, mult| mult * 3 })
        end
        ally = battler(index: 2, abilities: [:TESTABILITY])
        stats = final_stats(battler(allies: [ally]))

        assert_equal({ ATTACK: 150, DEFENSE: 150, SPECIAL_ATTACK: 150, SPECIAL_DEFENSE: 150, SPEED: 50 }, stats)
    end

    def test_item_handlers_multiply_the_holders_stats
        HANDLER_PREFIXES.each_value do |prefix|
            BattleHandlers.const_get("#{prefix}UserItem").add(:TESTITEM, proc { |_i, _u, _b, mult| mult * 1.5 })
        end
        BattleHandlers::SpeedCalcItem.add(:TESTITEM, proc { |_i, _b, mult| mult * 1.5 })

        assert_equal FINAL_READERS.keys.to_h { |stat| [stat, 75] }, final_stats(battler(items: [:TESTITEM]))
    end

    def test_inactive_items_do_not_multiply_stats
        BattleHandlers::AttackCalcUserItem.add(:TESTITEM, proc { |_i, _u, _b, mult| mult * 2 })

        assert_equal 50, battler(items: [:TESTITEM], items_active: false).pbAttack
    end

    # pbAttack

    def test_riding_a_dragon_doubles_attack_and_speed
        stats = final_stats(battler(effects: { OnDragonRide: true }))

        assert_equal [100, 50, 100], stats.values_at(:ATTACK, :SPECIAL_ATTACK, :SPEED)
    end

    # pbDefense

    def test_the_scrapper_tribe_raises_defense_by_30_percent
        assert_equal 65, battler(owner: owner(tribes: [:SCRAPPER])).pbDefense
    end

    def test_autumn_harvests_raises_defense_by_half
        assert_equal 75, battler(side_effects: [:AutumnHarvests]).pbDefense
    end

    def icy_defense(types: [:ICE], **battle)
        battler(types: types, battle: StatsBattle.new(icy: true, **battle)).pbDefense
    end

    def test_hail_raises_an_ice_types_defense_by_half
        assert_equal [75, 50], [icy_defense, icy_defense(types: [:FIRE])]
    end

    def test_bitter_cold_and_the_hail_curse_each_double_the_hail_boost
        results = [icy_defense(global_abilities: [:BITTERCOLD]), icy_defense(curses: [:CURSE_BOOSTED_HAIL]),
                   icy_defense(global_abilities: [:BITTERCOLD], curses: [:CURSE_BOOSTED_HAIL]),]

        assert_equal [100, 100, 150], results
    end

    def test_ice_age_also_raises_a_ghost_types_defense
        assert_equal [75, 50], [icy_defense(types: [:GHOST], weather: :IceAge), icy_defense(types: [:GHOST])]
    end

    def test_an_ice_type_gets_no_boost_without_hail
        assert_equal 50, battler(types: [:ICE]).pbDefense
    end

    # pbSpDef

    def test_the_radiant_tribe_raises_sp_def_by_30_percent
        assert_equal 65, battler(owner: owner(tribes: [:RADIANT])).pbSpDef
    end

    def test_spring_plantings_raises_sp_def_by_half
        assert_equal 75, battler(side_effects: [:SpringPlantings]).pbSpDef
    end

    def sandy_sp_def(types: [:ROCK], **battle)
        battler(types: types, battle: StatsBattle.new(sandy: true, **battle)).pbSpDef
    end

    def test_sandstorm_raises_a_rock_types_sp_def_by_half
        assert_equal [75, 50], [sandy_sp_def, sandy_sp_def(types: [:FIRE])]
    end

    def test_iron_storm_and_the_sand_curse_each_double_the_sand_boost
        results = [sandy_sp_def(global_abilities: [:IRONSTORM]), sandy_sp_def(curses: [:CURSE_BOOSTED_SAND]),
                   sandy_sp_def(global_abilities: [:IRONSTORM], curses: [:CURSE_BOOSTED_SAND]),]

        assert_equal [100, 100, 150], results
    end

    def test_star_storm_also_raises_a_ground_types_sp_def
        assert_equal [75, 50], [sandy_sp_def(types: [:GROUND], weather: :StarStorm), sandy_sp_def(types: [:GROUND])]
    end

    # pbSpeed

    def test_side_and_battler_effects_multiply_speed
        results = [
            battler(side_effects: [:Tailwind]), battler(side_effects: [:EmpoweredTailwind]),
            battler(side_effects: [:Swamp]), battler(effects: { SugarRush: true }),
            battler(side_effects: [:SummerFestivals]),
        ].map(&:pbSpeed)

        assert_equal [100, 100, 25, 100, 75], results
    end

    def test_a_superconductor_ally_doubles_speed
        assert_equal 100, battler(allies: [battler(index: 2, abilities: [:SUPERCONDUCTOR])]).pbSpeed
    end

    def test_after_switching_the_field_and_ally_effects_are_ignored
        subject = battler(side_effects: %i[Tailwind Swamp], effects: { OnDragonRide: true, SugarRush: true },
                          allies: [battler(index: 2, abilities: [:SUPERCONDUCTOR])])

        assert_equal 50, subject.pbSpeed(afterSwitching: true)
    end

    def test_the_stampede_tribe_raises_speed_by_15_percent
        assert_equal 57, battler(owner: owner(tribes: [:STAMPEDE])).pbSpeed
    end

    def test_numb_and_waterlog_halve_speed
        assert_equal([25, 25], %i[NUMB WATERLOG].map { |status| battler(status: status).pbSpeed })
    end

    def test_the_doubled_status_curse_halves_a_players_slowed_speed_again
        results = %i[NUMB WATERLOG].map { |status| status_speed(status, owned_by_player: true) }
        foe = status_speed(:NUMB, owned_by_player: false)

        assert_equal [13, 13, 25], results + [foe]
    end

    def status_speed(status, owned_by_player:)
        battle = StatsBattle.new(curses: [:CURSE_STATUS_DOUBLED])
        battler(status: status, owned_by_player: owned_by_player, battle: battle).pbSpeed
    end

    def test_clean_freak_halves_a_slowed_speed_again
        assert_equal([13, 13], %i[NUMB WATERLOG].map { |status| battler(status: status, abilities: [:CLEANFREAK]).pbSpeed })
    end

    def test_natural_cure_ignores_status_when_working_out_speed_after_switching
        results = %i[NUMB WATERLOG].map do |status|
            subject = battler(status: status, abilities: [:NATURALCURE])
            [subject.pbSpeed(afterSwitching: true), subject.pbSpeed]
        end

        assert_equal [[50, 25], [50, 25]], results
    end

    def test_the_ai_check_applies_move_speed_triggers
        subject = battler(items: [:AGILITYHERB])

        assert_equal [100, 50], [subject.pbSpeed(true), subject.pbSpeed]
    end

    # applySpeedTriggers

    def test_an_agility_herb_doubles_speed_for_the_ai_without_using_it
        subject = battler(items: [:AGILITYHERB])

        assert_in_delta 2.0, subject.applySpeedTriggers(nil, true)
        assert_empty subject.applied_effects
    end

    def test_an_agility_herb_is_used_when_the_speed_triggers_apply
        create_item(id: :AGILITYHERB, name: "Agility Herb")
        battle = StatsBattle.new
        subject = battler(items: [:AGILITYHERB], battle: battle, name: "Zoomer")

        assert_in_delta 1.0, subject.applySpeedTriggers
        assert_equal [[[:AgilityHerb, nil]], [["UseItem", subject]], ["Zoomer moves at doubled speed thanks to its Agility Herb!"]],
                     [subject.applied_effects, battle.animations, battle.messages]
    end

    def test_move_speed_modifier_abilities_are_given_the_move_and_ai_check
        calls = []
        BattleHandlers::MoveSpeedModifierAbility.add(:TESTABILITY, proc { |_a, _b, move, _battle, mult, aiCheck|
            calls.push([move, aiCheck])
            mult * 3
        })

        assert_in_delta 3.0, battler(abilities: [:TESTABILITY]).applySpeedTriggers(:a_move, true)
        assert_equal [[:a_move, true]], calls
    end

    # getFinalStat

    def test_get_final_stat_reads_each_battle_stats_final_value
        subject = battler(attack: 10, defense: 20, spatk: 30, spdef: 40, speed: 60)

        assert_equal([10, 20, 30, 40, 60, -1], %i[ATTACK DEFENSE SPECIAL_ATTACK SPECIAL_DEFENSE SPEED HP].map { |stat| subject.getFinalStat(stat) })
    end

    def test_get_final_stat_passes_the_step_on
        assert_equal 75, battler.getFinalStat(:ATTACK, false, 2)
    end
end
