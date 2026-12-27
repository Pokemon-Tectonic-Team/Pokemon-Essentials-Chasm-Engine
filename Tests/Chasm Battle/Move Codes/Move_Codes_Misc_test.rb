require_relative "../../support/test_helper"

# A target that records each self-hit as [message, base power] instead of dealing it.
class SelfHitTestBattler < TestBattler
    attr_reader :self_hits

    def initialize(**)
        super
        @self_hits = []
    end

    def pbConfusionDamage(msg, _superEff = false, basePower = 50, category: 3) # rubocop:disable Lint/UnusedMethodArgument -- keyword name matches the game's signature
        @self_hits << [msg, basePower]
    end
end

class MiscMoveCodesTest < Minitest::Test
    # Lunatic Pulse (TargetHitsSelfAdaptiveIfInMoonglow)

    # A new move record each call, so one test can build several.
    def lunatic_pulse(weather)
        battle = WeatherTestBattle.new(weather: weather)
        @moves_built = @moves_built.to_i + 1
        [make_move(PokeBattle_Move_TargetHitsSelfAdaptiveIfInMoonglow, battle: battle, id: :"TESTMOVE#{@moves_built}"), battle]
    end

    def self_hits_from_lunatic_pulse(weather, substitute: false, level: 30)
        move, battle = lunatic_pulse(weather)
        target = SelfHitTestBattler.new(battle: battle, level: level, name: "Foe")
        target.damageState.substitute = substitute
        move.pbAdditionalEffect(TestBattler.new, target)
        target.self_hits
    end

    def test_lunatic_pulse_in_moonglow_makes_the_target_hit_itself
        assert_equal [["Foe hurt itself in lunacy!", 50]], self_hits_from_lunatic_pulse(:Moonglow)
    end

    def test_lunatic_pulse_self_hit_power_caps_at_70
        assert_equal 70, self_hits_from_lunatic_pulse(:BloodMoon, level: 80).dig(0, 1)
    end

    def test_lunatic_pulse_has_no_self_hit_outside_moonglow_or_through_a_substitute
        assert_empty self_hits_from_lunatic_pulse(:Eclipse)
        assert_empty self_hits_from_lunatic_pulse(:Moonglow, substitute: true)
    end

    # The AI's estimate for a hit worth 100 damage before the self-hit.
    def lunatic_pulse_ai_damage(weather, unaware: false)
        move = lunatic_pulse(weather).first
        move.stub(:calculateDamageForHit, 100) do
            move.stub(:targetIsUnaware?, unaware) { move.calculateDamageForHitAI(TestBattler.new, TestBattler.new, [:DARK], 80, 1) }
        end
    end

    def test_lunatic_pulse_ai_counts_the_self_hit_only_in_moonglow
        assert_in_delta 175, lunatic_pulse_ai_damage(:Moonglow)
        assert_equal 100, lunatic_pulse_ai_damage(:Eclipse)
    end

    def test_lunatic_pulse_ai_counts_no_self_hit_against_an_unaware_target
        assert_equal 100, lunatic_pulse_ai_damage(:Moonglow, unaware: true)
    end

    def test_self_hit_moves_pass_the_hit_on_to_the_ai_damage_calculation
        [PokeBattle_Move_TargetHitsSelfAdaptiveIfInMoonglow, PokeBattle_Move_RaiseTargetAtkSpAtk3TargetHitsSelfAdaptive].each_with_index do |move_class, i|
            move = make_move(move_class, battle: WeatherTestBattle.new(weather: :Moonglow), id: :"TESTMOVE#{i}")
            damage = move.stub(:calculateDamageForHit, ->(*args) { args.last == 2 ? 100 : 0 }) do
                move.stub(:targetIsUnaware?, false) { move.calculateDamageForHitAI(TestBattler.new, TestBattler.new, [:DARK], 80, 1, nil, 2) }
            end

            assert_in_delta 175, damage, 0.001, move_class.name
        end
    end

    def test_self_hit_movedex_details_state_the_real_cap
        [PokeBattle_Move_TargetHitsSelfAdaptiveIfInMoonglow, PokeBattle_Move_RaiseTargetAtkSpAtk3TargetHitsSelfAdaptive].each_with_index do |move_class, i|
            details = make_move(move_class, id: :"TESTMOVE#{i}").getDetailsForMoveDex

            assert_includes details.join, "capped at #{selfHitBasePower(100)} BP", move_class.name
        end
    end

    def test_lunatic_pulse_is_highlighted_only_in_moonglow
        assert lunatic_pulse(:Moonglow).first.shouldHighlight?(nil, nil)
        refute lunatic_pulse(:None).first.shouldHighlight?(nil, nil)
    end
end
