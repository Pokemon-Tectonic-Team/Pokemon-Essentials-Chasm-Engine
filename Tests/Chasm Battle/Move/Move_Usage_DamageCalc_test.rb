require_relative "../../support/test_helper"

class MoveUsageDamageCalcTest < Minitest::Test
    # A TestBattler with no items to apply, no side effects and neutral damage modifiers. The AI
    # knows its abilities, and a screen protects it, as given.
    class DamageBattler < TestBattler
        Side = Struct.new(:effects) do
            def effectActive?(effect) = effects.include?(effect)
        end

        def initialize(known: true, screened: false, **keywords)
            super(**keywords)
            @known = known
            @screened = screened
            @dmgMult = 1.0
            @dmgResist = 0.0
        end

        def eachItemShouldApply(_aiCheck) = nil
        def countEffect(effect) = effects.fetch(effect, 0)
        def pbOwnSide = Side.new([])
        def aiKnowsAbility?(_ability) = @known
        def protectedByScreen? = @screened
    end

    # A TestBattle with rain or a room up as given.
    class DamageBattle < TestBattle
        attr_reader :moldBreaker

        def initialize(rainy: false, room: false, **keywords)
            super(**keywords)
            @rainy = rainy
            @room = room
            @moldBreaker = false
        end

        def pbCheckGlobalAbility(_ability) = nil
        def rainy? = @rainy
        def roomActive? = @room
    end

    # The multiplier groups with methods of their own, left out so only pbCalcDamageMultipliers'
    # own multipliers count.
    MULTIPLIER_GROUPS = %i[
        pbCalcAbilityDamageMultipliers
        pbCalcWeatherDamageMultipliers
        pbCalcStatusesDamageMultipliers
        pbCalcProtectionsDamageMultipliers
        pbCalcTypeBasedDamageMultipliers
        pbCalcTribeBasedDamageMultipliers
    ].freeze

    def without_multiplier_groups(move, groups = MULTIPLIER_GROUPS, &block)
        return yield if groups.empty?
        move.stub(groups.first, nil) { without_multiplier_groups(move, groups.drop(1), &block) }
    end

    # The final damage multiplier of a single-target hit by a user with the effects given.
    def final_multiplier(effects, aiCheck: false)
        @moves_built = @moves_built.to_i + 1
        move = make_move(battle: DamageBattle.new, id: :"TESTMOVE#{@moves_built}")
        multipliers = { base_damage_multiplier: 1.0, final_damage_multiplier: 1.0 }
        user = DamageBattler.new(index: 0, effects: effects)
        target = DamageBattler.new(index: 1)
        without_multiplier_groups(move) do
            move.stub(:pbIsCritical?, false) do
                move.pbCalcDamageMultipliers(user, target, 1, [:GROUND], 100, multipliers, aiCheck)
            end
        end
        multipliers[:final_damage_multiplier]
    end

    # Second hits of Parental Bond, Strike Twice, Ring Work and Diffraction

    # The base damage multiplier the AI expects of a hit by a user with ability. The move is a light
    # move unless flags says otherwise.
    def ai_base_multiplier(ability, hitIndex, battle: {}, flags: ["Light"], **user)
        base_multiplier(DamageBattler.new(abilities: [ability], **user), battle: battle, flags: flags, aiCheck: true, hitIndex: hitIndex)
    end

    def base_multiplier(user, battle: {}, flags: [], aiCheck: false, hitIndex: 1)
        @moves_built = @moves_built.to_i + 1
        move = make_move(battle: DamageBattle.new(**battle), id: :"TESTMOVE#{@moves_built}", flags: flags)
        multipliers = move.initializeMultipliers
        without_multiplier_groups(move) do
            move.stub(:pbIsCritical?, false) do
                move.pbCalcDamageMultipliers(user, DamageBattler.new(index: 1), 1, [:NORMAL], 100, multipliers, aiCheck, nil, hitIndex)
            end
        end
        multipliers[:base_damage_multiplier]
    end

    def test_the_ai_expects_a_quarter_power_second_hit_from_parental_bond
        assert_in_delta 1.0, ai_base_multiplier(:PARENTALBOND, 1)
        assert_in_delta 0.25, ai_base_multiplier(:PARENTALBOND, 2)
    end

    def test_the_ai_expects_a_weaker_second_hit_from_strike_twice_only_in_rain
        assert_in_delta 0.25, ai_base_multiplier(:STRIKETWICE, 2, battle: { rainy: true })
        assert_in_delta 1.0, ai_base_multiplier(:STRIKETWICE, 2)
    end

    def test_the_ai_expects_a_weaker_second_hit_from_ring_work_only_in_a_room
        assert_in_delta 0.25, ai_base_multiplier(:RINGWORK, 2, battle: { room: true })
        assert_in_delta 1.0, ai_base_multiplier(:RINGWORK, 2)
    end

    def test_the_ai_expects_a_third_power_second_hit_from_diffraction
        assert_in_delta 1.0, ai_base_multiplier(:DIFFRACTION, 1, screened: true)
        assert_in_delta 1.0 / 3.0, ai_base_multiplier(:DIFFRACTION, 2, screened: true)
    end

    def test_the_ai_expects_no_diffraction_without_a_screen_or_a_light_move
        assert_in_delta 1.0, ai_base_multiplier(:DIFFRACTION, 2)
        assert_in_delta 1.0, ai_base_multiplier(:DIFFRACTION, 2, screened: true, flags: [])
    end

    def test_the_ai_expects_no_weaker_second_hit_from_an_ability_it_has_not_seen
        assert_in_delta 1.0, ai_base_multiplier(:PARENTALBOND, 2, known: false)
        assert_in_delta 1.0, ai_base_multiplier(:DIFFRACTION, 2, screened: true, known: false)
    end

    # The effects count down from 3 as each hit starts, so they are 2 on the first and 1 on the second.
    def test_in_battle_the_effect_count_weakens_the_second_hit
        { ParentalBond: 0.25, Diffraction: 1.0 / 3.0 }.each do |effect, second_hit|
            assert_in_delta 1.0, base_multiplier(DamageBattler.new(effects: { effect => 2 })), 0.001, "#{effect}, first hit"
            assert_in_delta second_hit, base_multiplier(DamageBattler.new(effects: { effect => 1 })), 0.001, "#{effect}, second hit"
        end
    end

    def test_the_ai_damage_estimate_passes_the_hit_on
        move = make_move(battle: DamageBattle.new)
        user = DamageBattler.new(abilities: [:PARENTALBOND], level: 50)
        target = DamageBattler.new(index: 1, level: 50)
        damages = without_multiplier_groups(move, MULTIPLIER_GROUPS + %i[pbIsCritical?]) do
            move.stub(:damageCalcStats, [100, 100]) do
                move.stub(:flatDamageModifiers, ->(damage, *) { damage }) do
                    [1, 2].map { |hitIndex| move.calculateDamageForHitAI(user, target, [:NORMAL], 100, 1, nil, hitIndex) }
                end
            end
        end

        # Level 50 counts as 40, so a hit is 2 + (18 * power / 50), then 0.9 of that for variance.
        assert_equal [34, 10], damages
    end

    # Aftershock

    def test_an_aftershock_attack_deals_half_damage
        assert_in_delta final_multiplier({}) * 0.5, final_multiplier({ AftershockUsedFlag: true })
    end

    def test_a_move_stored_for_aftershock_deals_full_damage
        assert_in_delta final_multiplier({}), final_multiplier({ AftershockMoveId: :EARTHQUAKE })
    end
end
