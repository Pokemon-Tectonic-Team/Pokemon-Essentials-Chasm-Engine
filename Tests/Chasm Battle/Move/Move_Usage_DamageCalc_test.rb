require_relative "../../support/test_helper"

class MoveUsageDamageCalcTest < Minitest::Test
    # A TestBattler with no items to apply, no side effects and neutral damage modifiers.
    class DamageBattler < TestBattler
        Side = Struct.new(:effects) do
            def effectActive?(effect) = effects.include?(effect)
        end

        def initialize(**)
            super
            @dmgMult = 1.0
            @dmgResist = 0.0
        end

        def eachItemShouldApply(_aiCheck) = nil
        def countEffect(effect) = effects.fetch(effect, 0)
        def pbOwnSide = Side.new([])
    end

    class DamageBattle < TestBattle
        def pbCheckGlobalAbility(_ability) = nil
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

    # Aftershock

    def test_an_aftershock_attack_deals_half_damage
        assert_in_delta final_multiplier({}) * 0.5, final_multiplier({ AftershockUsedFlag: true })
    end

    def test_a_move_stored_for_aftershock_deals_full_damage
        assert_in_delta final_multiplier({}), final_multiplier({ AftershockMoveId: :EARTHQUAKE })
    end
end
