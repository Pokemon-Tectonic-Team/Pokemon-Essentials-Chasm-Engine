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

    # A side holding the effects given, each with its count.
    Side = Struct.new(:effects) do
        def effectActive?(effect) = effects.key?(effect)
        def countEffect(effect) = effects.fetch(effect, 0)
    end

    # A TestBattler answering the queries the scorers read: its statuses, speed tier, foes, move
    # codes, policies, own side, defensive matchup, unknown moves, allies in reserve, and whether
    # it has a healing move, a damaging attack and opposes everyone, as given. Physical and special
    # attacks, no attacking types, accurate moves, side effects, stat-boost stealing or clearing
    # moves, sleep attack, status punishment move, Protect or level nerf, no stat steps, never
    # trapped, and takes full indirect damage. Not on its first turn, so the first-turn bonus stays
    # out of the scores.
    class ScoringBattler < TestBattler
        def initialize(statuses: [], speed_tier: 0, foes: [], healing_move: false, move_functions: [], policies: [],
                       damaging_attack: false, opposes: false, own_side: Side.new({}), defensive_matchup: 0,
                       unknown_moves: 0, reserves: 0, **keywords)
            super(effects: { PerishSong: 0 }, **keywords)
            @statuses = statuses
            @speed_tier = speed_tier
            @foes = foes
            @healing_move = healing_move
            @move_functions = move_functions
            @policies = policies
            @damaging_attack = damaging_attack
            @opposes = opposes
            @own_side = own_side
            @defensive_matchup = defensive_matchup
            @unknown_moves = unknown_moves
            @reserves = reserves
            @steps = Hash.new(0)
        end

        def eachOpposing(_nearOnly = false, &)
            @foes.each(&)
        end

        def pbOpposingSide = Side.new({})
        def pbOwnSide = @own_side
        def hasDamagingAttack? = @damaging_attack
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
        def hasSpecialAttack? = true
        def pbHasMoveFunction?(*codes) = codes.intersect?(@move_functions)
        def firstTurn? = false
        def substituted? = false
        def opposes?(_i = 0) = @opposes
        def levelNerfMisc(_intensity = 1.0) = 1
        def ownersPolicies = @policies
        def pbHasAttackingType?(_type) = false
        def pbHasTypeAI?(_type) = false
        def aboveHalfHealth? = @hp > @totalhp / 2
        def hasLowAccuracyMove? = false
        def hasMediumAccuracyMove? = false
        def hasInaccurateMove? = false
        def hasStatBoostStealingMove?(_target) = false
        def hasStatBoostClearingMove?(_target) = false
        def defensiveMatchupAI = @defensive_matchup
        def unknownMovesCountAI = @unknown_moves
        def hasSleepAttack? = false
        def hasStatusPunishMove? = false
        def takesIndirectDamage? = true
        def canLeech?(_user, _showMessages) = true
        def getFractionalDamageModifier(aiCheck: false) = 1 # rubocop:disable Lint/UnusedMethodArgument -- keyword name matches the game's signature
        def hasActiveItemAI?(_item) = false
        def trapped? = false
        def canChooseProtect? = false
        def alliesInReserveCount = @reserves
    end

    # A battle with clear weather and no Grey Mist, primeval weather or Air Lock, in which every
    # battler can switch, holding the battlers given.
    class ScoringBattle < TestBattle
        Field = Struct.new(:weather, :weatherDuration) do
            def effectActive?(_effect) = false
        end

        attr_reader :field

        def initialize(battlers: [])
            super
            @field = Field.new(:None, 0)
        end

        def primevalWeatherPresent?(_showMessages = true) = false
        def pbCheckGlobalAbility(_ability) = false
        def pbCanSwitch?(_idxBattler) = true
        def pbCanChooseNonActive?(_idxBattler) = true
    end

    # getLeechEffectScore for leeching a full-HP target with the total HP given.
    def leech_score(user, target_totalhp)
        getLeechEffectScore(user, ScoringBattler.new(hp: target_totalhp, totalhp: target_totalhp))
    end

    def test_leeching_scores_a_targets_total_hp_against_the_users
        user = ScoringBattler.new(totalhp: 100)

        assert_equal [210, 140], [leech_score(user, 400), leech_score(user, 40)] # 170 + 20 + 20, 170 - 30
    end

    def test_a_dot_prioritising_user_doubles_the_score_for_leeching_a_foe
        user = ScoringBattler.new(totalhp: 100, policies: [:PRIORITIZEDOTS], opposes: true)

        assert_equal 340, leech_score(user, 100)
    end

    def test_leeching_with_no_user_skips_comparing_total_hp
        assert_equal 170, leech_score(nil, 100) # -10 + 60 + 60 non-attacker + 20 + 40
    end

    def test_a_user_with_a_move_punishing_sleep_raises_the_score_for_sleep
        target = ScoringBattler.new
        dreamer = ScoringBattler.new(move_functions: ["DoubleDamageIfTargetAsleep"])

        scores = [dreamer, ScoringBattler.new, nil].map { |user| getSleepEffectScore(user, target) }

        assert_equal [190, 150, 150], scores
    end

    def test_switching_out_scores_the_allies_in_reserve
        switcher = ScoringBattler.new(reserves: 2, battle: ScoringBattle.new)

        assert_equal 15, getSwitchOutEffectScore(switcher, false)
    end

    # getMultiStatUpEffectScore for a +1 boost to stat on a user at a quarter HP, so the
    # above-half-HP bonus stays out, without the threat evaluation unless threat.
    def stat_up_score(stat, threat: false, **keywords)
        battler = ScoringBattler.new(hp: 1, totalhp: 4, battle: ScoringBattle.new, **keywords)
        getMultiStatUpEffectScore([stat, 1], battler, battler, evaluateThreat: threat)
    end

    def test_waterlog_lowers_a_stat_boost_for_both_its_speed_and_its_damage_taken
        assert_equal 22, stat_up_score(:ATTACK, statuses: [:WATERLOG]) # 30 * 0.85 * 0.85
    end

    def test_each_of_two_statuses_lowers_a_stat_boost
        assert_equal 13, stat_up_score(:ATTACK, statuses: %i[BURN NUMB]) # 30 * 0.66 * 0.85 * 0.8
    end

    def test_frostbite_lowers_a_special_attack_boost_more_than_an_attack_boost
        scores = %i[SPECIAL_ATTACK ATTACK].map { |stat| stat_up_score(stat, statuses: [:FROSTBITE]) }

        assert_equal [16, 24], scores # 30 * 0.66 * 0.8, 30 * 0.8
    end

    def test_facade_keeps_burn_from_lowering_an_attack_boost_beyond_its_damage_taken
        assert_equal 24, stat_up_score(:ATTACK, statuses: [:BURN], move_functions: ["DoubleDamageUserStatused"])
    end

    def test_numb_lowers_a_speed_boost_most_and_a_faster_users_other_boosts_more
        scores = [stat_up_score(:SPEED, statuses: [:NUMB]), stat_up_score(:ATTACK, statuses: [:NUMB], speed_tier: 1)]

        assert_equal [3, 21], scores # 23 * 0.3 * 0.4, 30 * 0.7
    end

    def test_poison_and_leech_lower_defensive_boosts_more_than_others
        scores = [stat_up_score(:ATTACK, statuses: [:POISON]), stat_up_score(:DEFENSE, statuses: [:LEECHED])]

        assert_equal [24, 10], scores # 30 * 0.8, 16 * 0.6
    end

    def test_an_accuracy_boost_scores_only_for_a_user_whose_moves_can_miss
        assert_equal [0, 16], [stat_up_score(:ACCURACY), stat_up_score(:ACCURACY, abilities: [:HUSTLE])]
    end

    def test_a_threatened_user_scores_a_boost_higher_the_more_of_its_foes_moves_it_knows
        foe = ScoringBattler.new(unknown_moves: 2)

        assert_equal 37, stat_up_score(:ATTACK, threat: true, defensive_matchup: 50, foes: [foe]) # 30 * (1 + 0.44 * 0.5)
    end

    def test_lowering_an_allys_speed_scores_against_it_and_is_halved_as_it_can_switch
        battler = ScoringBattler.new(battle: ScoringBattle.new)

        assert_equal(-9, getMultiStatDownEffectScore([:SPEED, 1], battler, battler)) # 15 * 1.2 above half HP / 2
    end

    def test_curse_fracture_blindness_and_jinx_take_70_percent_with_forcing_out_a_target_that_can_switch
        battle = ScoringBattle.new
        user = ScoringBattler.new(battle: battle)
        target = ScoringBattler.new(damaging_attack: true, battle: battle)
        scores = stub(:getForceOutEffectScore, 20) do
            %i[getCurseEffectScore getFractureEffectScore getBlindnessEffectScore getJinxEffectScore].map do |scorer|
                send(scorer, user, target).round
            end
        end

        assert_equal [84, 84, 35, 49], scores # (100 above half HP, 100, 30 and 50, each + 20) * 0.7
    end

    def test_passing_a_turn_scores_a_battlers_net_end_of_round_damage_by_percent
        battler = ScoringBattler.new(totalhp: 100)
        score = stub(:predictedEOTDamage, 30) do
            stub(:predictedEOTHealing, 10) { passingTurnBattlerEffectScore(battler, nil) }
        end

        assert_equal 40, score
    end

    # A user on the side given, beside an ally and facing a foe.
    def user_with_ally(side)
        user = ScoringBattler.new(index: 0, own_side: side)
        user.instance_variable_set(:@battle, ScoringBattle.new(battlers: [user, ScoringBattler.new(index: 1),
                                                                          ScoringBattler.new(index: 2),]))
        user
    end

    def test_lucky_chant_scores_its_duration_for_each_battler_on_the_users_side
        assert_equal 50, getLuckyChantEffectScore(user_with_ally(Side.new({})), 5)
    end

    def test_tailwind_already_blowing_scores_only_its_added_turns_for_each_battler_on_the_users_side
        assert_equal 80, getTailwindEffectScore(user_with_ally(Side.new({ Tailwind: 2 })), 4)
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
