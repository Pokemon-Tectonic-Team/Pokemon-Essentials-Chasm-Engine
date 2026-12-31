require_relative "../../support/test_helper"

# VS Recorder's decision log: LogSinkBackend records into the arrays a recording saves, and
# LogSourceBackend replays them. recorded_choices is Array[turn][battler][phase - 1], with one
# array per battler that was on the field at the start of the turn.
class BattleDecisionSyncTest < Minitest::Test
    # What LogSourceBackend reads from its battle to restore a move: the battlers' moves and Struggle.
    ReplayBattle = Struct.new(:battlers, :struggle, :online) do
        def is_online? = online
    end
    ReplayBattler = Struct.new(:getMoves)
    MoveStub = Struct.new(:id)
    STRUGGLE = MoveStub.new(:STRUGGLE)
    OptionUser = Struct.new(:index, :owned) do
        def pbOwnedByPlayer? = owned
    end

    def setup
        @choices = [[[], []]]
        @switches = {}
        @options = {}
        @sink = BattleDecisionSync::LogSinkBackend.new(recorded_choices: @choices, recorded_switches: @switches, recorded_options: @options)
        @battle = ReplayBattle.new([ReplayBattler.new(%i[tackle growl]), ReplayBattler.new(%i[ember])], STRUGGLE)
    end

    def source = BattleDecisionSync::LogSourceBackend.new(battle: @battle, recorded_choices: @choices, recorded_switches: @switches, recorded_options: @options)

    def test_a_move_choice_replays_with_its_move_restored_from_the_battler
        @sink.record_command_choice(0, 0, 1, [:UseMove, 1, :growl_object, 1, 3])

        assert_equal [:UseMove, 1, :growl, 1, 3], source.command_choice(0, 0, 1)
    end

    def test_a_struggle_choice_replays_as_the_battles_struggle
        @sink.record_command_choice(1, 0, 1, [:UseMove, -1, STRUGGLE, 0])

        assert_same STRUGGLE, source.command_choice(1, 0, 1)[2]
    end

    def test_a_recording_replays_the_same_way_twice
        @sink.record_command_choice(1, 0, 1, [:UseMove, -1, STRUGGLE, 0])
        source.command_choice(1, 0, 1)

        assert_same STRUGGLE, source.command_choice(1, 0, 1)[2]
    end

    # An avatar's fallback move isn't one of its moves, so it is rebuilt from its recorded id.
    def test_a_move_the_battler_doesnt_know_replays_as_that_move
        @sink.record_command_choice(1, 0, 1, [:UseMove, -1, MoveStub.new(:EMBER), 0])

        replayed = Pokemon::Move.stub(:new, ->(id) { MoveStub.new(id) }) do
            PokeBattle_Move.stub(:from_pokemon_move, ->(_battle, move) { move.id }) { source.command_choice(1, 0, 1) }
        end

        assert_equal [:UseMove, -1, :EMBER, 0], replayed
    end

    # The move object isn't Marshal-safe, so the record holds nil in its place, and the battle's
    # own choice keeps its move.
    def test_recording_a_move_choice_nils_the_move_in_a_copy_only
        choice = [:UseMove, 0, :tackle_object, 1]
        @sink.record_command_choice(0, 0, 1, choice)

        assert_equal [[:UseMove, 0, nil, 1], [:UseMove, 0, :tackle_object, 1]], [@choices[0][0][0], choice]
    end

    def test_a_switch_choice_replays_unchanged
        @sink.record_command_choice(0, 0, 1, [:SwitchOut, 2, nil])

        assert_equal [:SwitchOut, 2, nil], source.command_choice(0, 0, 1)
    end

    def test_each_command_phase_replays_its_own_choice
        @sink.record_command_choice(0, 0, 1, [:UseMove, 0, nil, 1])
        @sink.record_command_choice(0, 0, 2, [:UseMove, 1, nil, 1])
        replay = source

        assert_equal [:tackle, :growl], [replay.command_choice(0, 0, 1)[2], replay.command_choice(0, 0, 2)[2]]
    end

    def test_a_battler_with_no_recorded_choice_replays_nil
        assert_nil source.command_choice(1, 0, 1)
    end

    # recordSkippedTurn pushes an empty turn, with no battler arrays.
    def test_a_skipped_turn_replays_nil
        @choices.push([])

        assert_nil source.command_choice(0, 1, 1)
    end

    def test_a_resolution_choice_replays_from_its_phases_command_choice
        @sink.record_command_choice(0, 0, 1, [:UseMove, 0, nil, 1, 0])
        @sink.record_resolution_choice(0, 0, 1, :FIRE)

        assert_equal :FIRE, source.resolution_choice(0, 0, 1)
    end

    def test_a_resolution_choice_set_before_the_priority_keeps_its_slot
        @sink.record_command_choice(0, 0, 1, [:UseMove, 0, nil, 1])
        @sink.record_resolution_choice(0, 0, 1, 2)

        assert_equal [:UseMove, 0, nil, 1, nil, 2], @choices[0][0][0]
    end

    # A resolution choice belongs to a recorded command choice, so one for a phase with none is
    # dropped.
    def test_a_resolution_choice_for_an_unrecorded_phase_is_dropped
        @sink.record_resolution_choice(0, 0, 1, 2)

        assert_equal [[[], []]], @choices
    end

    def test_a_resolution_choice_with_no_recorded_choice_replays_nil
        assert_nil source.resolution_choice(0, 0, 1)
    end

    def test_a_resolution_choice_for_a_battler_with_no_record_this_turn_replays_nil
        assert_nil source.resolution_choice(2, 0, 1)
    end

    def test_switch_choices_replay_per_battler_in_order
        @sink.record_switch_choice(0, 3)
        @sink.record_switch_choice(1, 4)
        @sink.record_switch_choice(0, 5)
        replay = source

        assert_equal [3, 5, 4], [replay.switch_choice(0), replay.switch_choice(0), replay.switch_choice(1)]
    end

    def test_switch_choices_replay_nil_once_used_up
        @sink.record_switch_choice(0, 3)
        replay = source
        replay.switch_choice(0)

        assert_equal [nil, nil], [replay.switch_choice(0), replay.switch_choice(1)]
    end

    def test_option_choices_replay_per_battler_in_order_until_used_up
        @sink.record_option_choice(0, 1)
        @sink.record_option_choice(2, 0)
        @sink.record_option_choice(0, 0)
        replay = source

        replayed = [0, 0, 2, 0, 4].map { |index| replay.option_choice(index) }

        assert_equal [1, 0, 0, nil, nil], replayed
    end

    def test_an_online_recording_ends_where_its_switches_or_options_run_out
        @battle.online = true
        @sink.record_switch_choice(0, 3)
        @sink.record_option_choice(1, 1)
        replay = source
        peer = OptionUser.new(1, false)
        pick = -> { replay.choose_option(peer, %i[FIRE WATER], [], "", nil, 0) { :default } }

        assert_equal [3, :WATER], [replay.switch_choice(0), pick.call]
        [-> { replay.switch_choice(0) }, pick].each { |ask| assert_raises(PokeBattle_BattleReplayer::RecordingEndedError, &ask) }
    end

    # A battler that ran is recorded as :None, unlike a phase the recording was cut off in.
    def test_a_phase_is_recorded_once_any_battler_has_a_choice
        @sink.record_command_choice(1, 0, 1, [:None, 0, nil, -1])
        @choices.push([])

        assert_equal([true, false, false, false], [[0, 1], [0, 2], [1, 1], [2, 1]].map { |turn, phase| source.phase_recorded?(turn, phase) })
    end

    # Only Cable Club records an option for a battler the player doesn't own: the peer's pick.
    def test_a_peers_option_replays_instead_of_the_callers_default
        @sink.record_option_choice(1, 1)

        assert_equal :WATER, source.choose_option(OptionUser.new(1, false), %i[FIRE WATER], [], "", nil, 0) { :default }
    end

    def test_an_ai_battler_with_no_recorded_option_runs_the_callers_default
        assert_equal :default, source.choose_option(OptionUser.new(1, false), %i[FIRE WATER], [], "", nil, 0) { :default }
    end

    # The caller's default reads the player's own queue, so it must find it untouched.
    def test_the_players_option_is_left_to_the_callers_default
        @sink.record_option_choice(0, 1)
        replay = source

        chosen = replay.choose_option(OptionUser.new(0, true), %i[FIRE WATER], [], "", nil, 0) { :default }

        assert_equal [:default, 1], [chosen, replay.option_choice(0)]
    end

    def test_the_base_backend_runs_the_callers_default_option
        backend = BattleDecisionSync::LiveBackend.new

        assert_equal :default, backend.choose_option(nil, [], [], "", nil, 0) { :default }
    end

    # A battler summoned mid-round wasn't on the field when the turn's record was made, but its
    # extra command phase is still recorded.
    def test_a_battler_summoned_mid_round_records_its_choice
        @sink.record_command_choice(2, 0, 2, [:UseMove, 0, nil, 1])

        assert_equal [:UseMove, 0, nil, 1], @choices[0][2][1]
    end

    def test_a_resolution_choice_for_a_battler_with_no_record_this_turn_is_dropped
        @sink.record_resolution_choice(2, 0, 1, 2)

        assert_equal [[[], []]], @choices
    end

    # Index 2 of a :UseItem choice is its target, not a move object, so it is kept.
    def test_an_item_choice_keeps_its_target
        @sink.record_command_choice(0, 0, 1, [:UseItem, :POTION, 1, nil])

        assert_equal [:UseItem, :POTION, 1, nil], source.command_choice(0, 0, 1)
    end

    def test_no_choice_is_recorded_as_nil
        @sink.record_command_choice(0, 0, 1, nil)

        assert_equal [nil], @choices[0][0]
    end
end
