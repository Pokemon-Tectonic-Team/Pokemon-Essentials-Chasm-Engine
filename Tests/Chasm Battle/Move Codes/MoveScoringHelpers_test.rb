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

    # A TestBattler answering the queries the stat-up, weather and Dustbowl scorers read: its
    # statuses, foes and whether it has a healing move as given, no policies, attacking types, move
    # codes, damaging attacks, side effects or level nerf, one physical attack, and no stat steps.
    # Not on its first turn, so the first-turn bonus stays out of the scores.
    class ScoringBattler < TestBattler
        Side = Struct.new(:none) do
            def effectActive?(_effect) = false
        end

        def initialize(statuses: [], speed_tier: 0, foes: [], healing_move: false, **keywords)
            super(effects: { PerishSong: 0 }, **keywords)
            @statuses = statuses
            @speed_tier = speed_tier
            @foes = foes
            @healing_move = healing_move
            @steps = Hash.new(0)
        end

        def eachOpposing(_nearOnly = false, &)
            @foes.each(&)
        end

        def pbOpposingSide = Side.new
        def hasDamagingAttack? = false
        def hasHealingMove? = @healing_move

        def hasActiveAbilityAI?(checkAbility, _ignore_fainted = false)
            Array(checkAbility).any? { |ability| @abilities.include?(ability) }
        end

        def pbHasAnyStatus? = !@statuses.empty?
        def burned? = @statuses.include?(:BURN)
        def frostbitten? = @statuses.include?(:FROSTBITE)
        def numbed? = @statuses.include?(:NUMB)
        def waterlogged? = @statuses.include?(:WATERLOG)
        def dizzy? = @statuses.include?(:DIZZY)
        def leeched? = @statuses.include?(:LEECHED)
        def poisoned? = @statuses.include?(:POISON)

        def getSpeedTier(_move = nil) = @speed_tier
        def hasPhysicalAttack? = true
        def pbHasMoveFunction?(*) = false
        def firstTurn? = false
        def substituted? = false
        def opposes?(_i = 0) = false
        def levelNerfMisc(_intensity = 1.0) = 1
        def ownersPolicies = []
        def pbHasAttackingType?(_type) = false
        def pbHasTypeAI?(_type) = false
        def aboveHalfHealth? = @hp > @totalhp / 2
    end

    # A battle with clear weather and no Grey Mist, primeval weather or Air Lock.
    class ScoringBattle
        Field = Struct.new(:weather, :weatherDuration) do
            def effectActive?(_effect) = false
        end

        attr_reader :field

        def initialize
            @field = Field.new(:None, 0)
        end

        def primevalWeatherPresent?(_showMessages = true) = false
        def pbCheckGlobalAbility(_ability) = false
    end

    # getMultiStatUpEffectScore for a +1 Attack boost on a user at a quarter HP, so the
    # above-half-HP bonus stays out, without the threat evaluation.
    def attack_up_score(**keywords)
        battler = ScoringBattler.new(hp: 1, totalhp: 4, battle: ScoringBattle.new, **keywords)
        getMultiStatUpEffectScore([:ATTACK, 1], battler, battler, evaluateThreat: false)
    end

    def test_waterlog_lowers_a_stat_boost_for_both_its_speed_and_its_damage_taken
        assert_equal 22, attack_up_score(statuses: [:WATERLOG]) # 30 * 0.85 * 0.85
    end

    def test_each_of_two_statuses_lowers_a_stat_boost
        assert_equal 13, attack_up_score(statuses: %i[BURN NUMB]) # 30 * 0.66 * 0.85 * 0.8
    end

    # getWeatherSettingEffectScore for four turns of sun from clear weather, by a user above half HP.
    def sun_score(abilities)
        user = ScoringBattler.new(hp: 2, totalhp: 2, abilities: abilities)
        getWeatherSettingEffectScore(:Sunshine, user, ScoringBattle.new, 4, false)
    end

    def test_a_sunshine_synergy_ability_raises_the_score_for_setting_sun
        create_ability(id: :SUNLOVER, flags: ["SunshineSynergy"])

        assert_equal 27, sun_score([])
        assert_in_delta 40.5, sun_score([:SUNLOVER])
    end

    # getDustbowlEffectScore against the foes given, each predicted to heal at the end of the round
    # the HP eot_healing gives by name.
    def dustbowl_score(foes, eot_healing)
        user = ScoringBattler.new(foes: foes)
        stub(:predictedEOTHealing, ->(_battle, b) { eot_healing.fetch(b.pbThis, 0) }) do
            getDustbowlEffectScore(user, nil)
        end
    end

    def test_dustbowl_scores_a_foes_end_of_round_healing_by_percent_and_turns
        foe = ScoringBattler.new(name: "Foe", totalhp: 160)

        assert_equal 50, dustbowl_score([foe], {})
        assert_in_delta 112.5, dustbowl_score([foe], { "Foe" => 10.0 }) # 50 + 6.25% * 2 * 5 turns
    end

    def test_dustbowl_adds_end_of_round_healing_to_a_healing_move
        foe = ScoringBattler.new(name: "Foe", totalhp: 160, healing_move: true)

        assert_in_delta 172.5, dustbowl_score([foe], { "Foe" => 10.0 }) # 50 + 60 + 62.5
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
