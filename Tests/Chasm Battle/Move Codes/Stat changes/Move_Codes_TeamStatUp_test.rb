require_relative "../../../support/test_helper"

class TeamStatUpMoveCodesTest < Minitest::Test
    # A TestBattler that records each pbRaiseMultipleStatSteps call as [statArray, showFailMsg] and
    # answers whether it can raise its stats with can_raise.
    class RaisingBattler < TestBattler
        attr_reader :raises

        def initialize(can_raise: true, **keywords)
            super(**keywords)
            @can_raise = can_raise
            @raises = []
        end

        def pbRaiseMultipleStatSteps(statArray, _user, move: nil, showFailMsg: false, showAnim: true, ability: nil, item: nil, ignoreContrary: false, statStepCaps: {}) # rubocop:disable Lint/UnusedMethodArgument -- the game's signature
            @raises.push([statArray, showFailMsg])
        end

        def pbCanRaiseStatStep?(_stat, _user = nil, _move = nil, _showFailMsg = false, _ignoreContrary = false, ignoreAbilities: false) # rubocop:disable Lint/UnusedMethodArgument -- the game's signature
            @can_raise
        end

        def pbCanRaiseAnyOfStats?(_statArray, _user, move: nil, showFailMsg: false) # rubocop:disable Lint/UnusedMethodArgument -- the game's signature
            @can_raise
        end
    end

    # A user at index 0, an ally at 2 and a foe at 1.
    def team(user: {}, ally: {})
        user_battler = RaisingBattler.new(index: 0, name: "User", **user)
        ally_battler = RaisingBattler.new(index: 2, name: "Ally", **ally)
        foe = RaisingBattler.new(index: 1, name: "Foe")
        [user_battler, ally_battler, foe, TestBattle.new(battlers: [user_battler, foe, ally_battler])]
    end

    def raises_of(*battlers) = battlers.map(&:raises)

    # The 3-and-1 team buffs

    TEAM_BUFFS = {
        PokeBattle_Move_RaiseUserAtk3AlliesAtk1 => :ATTACK,
        PokeBattle_Move_RaiseUserDef3AlliesAtk1 => :DEFENSE,
        PokeBattle_Move_RaiseUserSpAtk3AlliesSpAtk1 => :SPECIAL_ATTACK,
        PokeBattle_Move_RaiseUserSpDef3AlliesSpDef1 => :SPECIAL_DEFENSE,
    }.freeze

    def test_each_team_buff_raises_its_stat_by_3_for_the_user_and_1_for_allies
        results = TEAM_BUFFS.keys.map do |move_class|
            user, ally, foe, battle = team
            make_move(move_class, battle: battle, id: move_class.name.to_sym, category: 2).pbEffectGeneral(user)
            raises_of(user, ally, foe)
        end
        expected = TEAM_BUFFS.values.map { |stat| [[[[stat, 3], true]], [[[stat, 1], true]], []] }

        assert_equal expected, results
    end

    def test_every_team_buff_and_kick_drum_move_buffs_allies
        move_classes = TEAM_BUFFS.keys + [PokeBattle_Move_RaiseUserAndAlliesSpdAcc1, PokeBattle_Move_RaiseUserAndAlliesSpe1Acc4]
        buffing = move_classes.select do |move_class|
            make_move(move_class, id: move_class.name.to_sym, category: 2).buffsAllies?
        end

        assert_equal move_classes, buffing
    end

    def test_an_ordinary_move_does_not_buff_allies
        refute_predicate make_move, :buffsAllies?
    end

    EMPOWERED = {
        PokeBattle_Move_EmpoweredHowl => [:POOCHYENA, "User calls out to the pack!", :ATTACK, :DARK],
        PokeBattle_Move_EmpoweredStandTogether => [:TYROGUE, "User joins with an ally!", :DEFENSE, :FIGHTING],
        PokeBattle_Move_EmpoweredMindLink => [:ABRA, "User gathers a new mind!", :SPECIAL_ATTACK, :PSYCHIC],
        PokeBattle_Move_EmpoweredSymbiosis => [:GOSSIFLEUR, "User connects with their friend!", :SPECIAL_DEFENSE, :GRASS],
    }.freeze

    # Runs the empowered move's pbEffectGeneral, logging the summon, the user's raise and the type change in order.
    def empowered_log(move_class)
        user, _ally, _foe, battle = team
        move = make_move(move_class, battle: battle, id: move_class.name.to_sym, category: 2)
        log = []
        user.stub(:pbRaiseMultipleStatSteps, ->(stats, *, **_options) { log.push([:raise, stats]) }) do
            move.stub(:summonAvatar, ->(who, species, message) { log.push([:summon, who.pbThis, species, message]) }) do
                move.stub(:transformType, ->(who, type) { log.push([:transform, who.pbThis, type]) }) do
                    move.pbEffectGeneral(user)
                end
            end
        end
        log
    end

    def test_each_empowered_team_buff_summons_then_buffs_then_changes_the_users_type
        results = EMPOWERED.keys.map { |move_class| empowered_log(move_class) }
        expected = EMPOWERED.values.map do |species, message, stat, type|
            [[:summon, "User", species, message], [:raise, [stat, 3]], [:transform, "User", type]]
        end

        assert_equal expected, results
    end

    # Kick Drum and Fandango

    def kick_drum(battle, category: 2, move_class: PokeBattle_Move_RaiseUserAndAlliesSpdAcc1)
        make_move(move_class, battle: battle, category: category)
    end

    def test_a_status_kick_drum_fails_when_no_one_on_the_side_can_be_buffed
        user, _ally, _foe, battle = team(user: { can_raise: false }, ally: { can_raise: false })

        assert kick_drum(battle).pbMoveFailed?(user, [], true)
        assert_equal ["But it failed, since neither User nor any of its allies can receive the stat improvements!"], battle.messages
    end

    def test_a_failing_kick_drum_can_fail_silently
        user, _ally, _foe, battle = team(user: { can_raise: false }, ally: { can_raise: false })

        assert kick_drum(battle).pbMoveFailed?(user, [], false)
        assert_empty battle.messages
    end

    def test_a_status_kick_drum_works_when_only_an_ally_can_be_buffed
        user, _ally, _foe, battle = team(user: { can_raise: false })

        refute kick_drum(battle).pbMoveFailed?(user, [], true)
    end

    def test_a_damaging_kick_drum_never_fails
        user, _ally, _foe, battle = team(user: { can_raise: false }, ally: { can_raise: false })

        refute kick_drum(battle, category: 0).pbMoveFailed?(user, [], true)
    end

    def test_a_status_kick_drum_buffs_the_user_and_allies_in_its_general_effect
        user, ally, foe, battle = team
        move = kick_drum(battle)
        move.pbEffectGeneral(user)
        move.pbEffectAfterAllHits(user, foe)
        buff = [[[:SPEED, 1, :ACCURACY, 1], true]]

        assert_equal [buff, buff, []], raises_of(user, ally, foe)
    end

    def test_a_damaging_kick_drum_buffs_the_user_and_allies_after_all_hits
        user, ally, foe, battle = team
        move = kick_drum(battle, category: 0)
        move.pbEffectGeneral(user)
        move.pbEffectAfterAllHits(user, foe)
        buff = [[[:SPEED, 1, :ACCURACY, 1], true]]

        assert_equal [buff, buff, []], raises_of(user, ally, foe)
    end

    def test_fandango_raises_speed_by_1_and_accuracy_by_4
        user, ally, _foe, battle = team
        kick_drum(battle, move_class: PokeBattle_Move_RaiseUserAndAlliesSpe1Acc4).pbEffectGeneral(user)
        buff = [[[:SPEED, 1, :ACCURACY, 4], true]]

        assert_equal [buff, buff], raises_of(user, ally)
    end

    def test_kick_drums_score_sums_the_buffs_score_for_each_battler_on_the_side
        user, ally, _foe, battle = team
        move = kick_drum(battle)
        scored = []
        score = move.stub(:getMultiStatUpEffectScore, lambda { |stats, _user, target|
            scored.push([stats, target.pbThis])
            10
        }) { move.getEffectScore(user, ally) }

        assert_equal 20, score
        assert_equal [[[:SPEED, 1, :ACCURACY, 1], "User"], [[:SPEED, 1, :ACCURACY, 1], "Ally"]], scored
    end
end
