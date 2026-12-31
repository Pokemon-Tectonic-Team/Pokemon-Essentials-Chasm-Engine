require_relative "../../support/test_helper"

class ParentMoveCodesTest < Minitest::Test
    # PokeBattle_ForetoldMove

    # A battle position that keeps the effects applied to it.
    class Position
        attr_reader :effects

        def initialize
            @effects = {}
        end

        def applyEffect(effect, value)
            @effects[effect] = value
        end

        def pointAt(effect, battler)
            @effects[effect] = battler.index
        end
    end

    # A TestBattler with a position of its own, third in its party.
    class ForetellingBattler < TestBattler
        attr_reader :position

        def initialize(**)
            super
            @position = Position.new
        end

        def pokemonIndex = 2
        def shouldAbilityApply?(ability, _aiCheck) = hasActiveAbility?(ability)
    end

    # A TestBattle in which a foretold move is landing, or not.
    class ForetoldBattle < TestBattle
        attr_reader :foretoldMove

        def initialize(landing: false)
            super()
            @foretoldMove = landing
        end
    end

    # Uses the foretold move given, returning the battle and the target.
    def foretell(id, landing: false)
        battle = ForetoldBattle.new(landing: landing)
        target = ForetellingBattler.new(index: 1, name: "Foe")
        move = make_move(PokeBattle_Move_AttackTwoTurnsLater, battle: battle, id: id)
        move.pbEffectAgainstTarget(ForetellingBattler.new(index: 0, name: "Kyogre"), target)
        [battle, target]
    end

    def test_foretelling_tsunami_announces_a_great_wave
        battle, = foretell(:TSUNAMI)

        assert_equal ["Kyogre senses a great wave approaching!"], battle.messages
    end

    def test_foretelling_tsunami_stores_it_on_the_targets_position
        _battle, target = foretell(:TSUNAMI)

        stored = target.position.effects.slice(:ForetoldMove, :ForetoldMoveUserIndex, :ForetoldMoveUserPartyIndex)

        assert_equal({ ForetoldMove: :TSUNAMI, ForetoldMoveUserIndex: 0, ForetoldMoveUserPartyIndex: 2 }, stored)
    end

    def test_a_landing_tsunami_is_not_foretold_again
        battle, target = foretell(:TSUNAMI, landing: true)

        assert_empty target.position.effects
        assert_empty battle.messages
    end
end
