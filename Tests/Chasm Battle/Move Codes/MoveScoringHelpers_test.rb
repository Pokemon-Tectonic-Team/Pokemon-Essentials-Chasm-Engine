require_relative "../../support/test_helper"

class MoveScoringHelpersTest < Minitest::Test
    # A TestBattler answering whether it has a setup move.
    class SetupBattler < TestBattler
        def initialize(setup_move: false, **keywords)
            super(**keywords)
            @setup_move = setup_move
        end

        def hasSetupMove? = @setup_move

        def opposes?(i = 0)
            i = i.index if i.respond_to?(:index)
            (@index & 1) != (i & 1)
        end
    end

    # getGreyMistSettingEffectScore, with each battler's stat steps scored as steps_scores gives by name.
    def grey_mist_score(battlers, steps_scores, duration: 5)
        user = battlers.first
        user.instance_variable_set(:@battle, TestBattle.new(battlers: battlers))
        stub(:statStepsValueScore, ->(b) { steps_scores.fetch(b.pbThis, 0) }) do
            getGreyMistSettingEffectScore(user, duration)
        end
    end

    def test_grey_mist_scores_foes_boosts_less_allies_boosts
        battlers = [SetupBattler.new(index: 0, name: "User"), SetupBattler.new(index: 1, name: "Foe"),
                    SetupBattler.new(index: 2, name: "Ally"),]

        assert_equal 30, grey_mist_score(battlers, { "Foe" => 40, "Ally" => 10 })
    end

    def test_grey_mist_scores_an_unboosted_foe_with_a_setup_move_by_duration
        battlers = [SetupBattler.new(index: 0, name: "User"), SetupBattler.new(index: 1, name: "Foe", setup_move: true)]

        assert_equal 75, grey_mist_score(battlers, {})
    end

    def test_a_boosted_foes_setup_move_adds_nothing_and_keeps_earlier_scores
        battlers = [SetupBattler.new(index: 0, name: "User"), SetupBattler.new(index: 1, name: "Boosted"),
                    SetupBattler.new(index: 3, name: "Setter", setup_move: true),]

        assert_equal 115, grey_mist_score(battlers, { "Boosted" => 40, "Setter" => 0 }, duration: 5)
    end

    def test_a_boosted_foe_with_a_setup_move_scores_only_its_boosts
        battlers = [SetupBattler.new(index: 0, name: "User"), SetupBattler.new(index: 1, name: "Foe", setup_move: true)]

        assert_equal 40, grey_mist_score(battlers, { "Foe" => 40 })
    end
end
