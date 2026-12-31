require_relative "../../../support/test_helper"

class BattleActionAttacksPriorityTest < Minitest::Test
    # A real PokeBattle_Battle holding only what the info screen's turn order reads, plus a round's
    # priority and choices that it must leave alone.
    class TurnOrderBattle < PokeBattle_Battle
        Field = Struct.new(:effects) do
            def effectActive?(effect) = effects.include?(effect)
        end

        attr_reader :priority, :choices

        def initialize(battlers, fieldEffects: []) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @battlers = battlers
            @field = Field.new(fieldEffects)
            @priority = [[battlers[0], 1, 0, 0, 0]]
            @choices = [[:UseMove, 0, nil, -1, 0]]
        end
    end

    def battlers(*speeds, fainted: [])
        speeds.each_with_index.map do |speed, i|
            TestBattler.new(index: i, speed: speed, fainted: fainted.include?(i))
        end
    end

    def test_turn_order_ranks_unfainted_battlers_by_speed_with_ties_shared
        battle = TurnOrderBattle.new(battlers(50, 80, 50, 99, 120, fainted: [3]))

        assert_equal({ 0 => 3, 1 => 2, 2 => 3, 4 => 1 }, battle.pbTurnOrderDisplayed)
    end

    def test_turn_order_reverses_under_tricksters_domain
        battle = TurnOrderBattle.new(battlers(50, 80), fieldEffects: [:TrickstersDomain])

        assert_equal({ 0 => 1, 1 => 2 }, battle.pbTurnOrderDisplayed)
    end

    def test_turn_order_takes_no_rolls_and_leaves_the_rounds_priority_alone
        battle = TurnOrderBattle.new(battlers(50, 80))
        priority = Marshal.load(Marshal.dump(battle.priority.map { |a| a.drop(1) }))
        choices = Marshal.load(Marshal.dump(battle.choices))
        battle.stub(:pbRandom, ->(*) { flunk("the info screen took a roll") }) do
            battle.pbTurnOrderDisplayed
        end

        assert_equal([priority, choices], [battle.priority.map { |a| a.drop(1) }, battle.choices])
    end
end
