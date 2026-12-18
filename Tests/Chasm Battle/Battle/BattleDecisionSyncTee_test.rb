require_relative "../../support/test_helper"

# TeeBackend, Cable Club's recording: the network peer makes or receives each decision, and a
# LogSinkBackend records it as the VS Recorder would.
class BattleDecisionSyncTeeTest < Minitest::Test
    # Stands in for NetworkPeerBackend: returns the peer's choice when given one, and keeps what
    # it would send.
    class PeerFake < BattleDecisionSync::Backend
        attr_reader :sent

        def initialize(switch: nil, option: nil, command: nil)
            super()
            @switch = switch
            @option = option
            @command = command
            @sent = []
        end

        def switch_choice(_battler_index) = @switch
        def option_choice(_battler_index) = @option
        def resolution_choice(*) = @option
        def command_choice(*) = @command
        def record_switch_choice(battler_index, choice) = @sent.push([battler_index, choice])
        def choose_option(_user, _options, *) = @option.nil? ? yield : @option
    end

    User = Struct.new(:index)

    def setup
        @choices = [[[], []]]
        @switches = {}
        @options = {}
    end

    def tee(peer)
        sink = BattleDecisionSync::LogSinkBackend.new(recorded_choices: @choices, recorded_switches: @switches, recorded_options: @options)
        return BattleDecisionSync::TeeBackend.new(primary: peer, sink: sink)
    end

    def test_a_switch_the_peer_sent_is_recorded
        backend = tee(PeerFake.new(switch: 4))

        assert_equal 4, backend.switch_choice(1)
        assert_equal({ 1 => [4] }, @switches)
    end

    def test_no_switch_from_the_peer_records_nothing
        assert_nil tee(PeerFake.new).switch_choice(0)
        assert_empty @switches
    end

    def test_the_players_switch_is_sent_and_recorded
        peer = PeerFake.new
        tee(peer).record_switch_choice(0, 2)

        assert_equal [[[0, 2]], { 0 => [2] }], [peer.sent, @switches]
    end

    # VS Recorder records option choices only for the player's battlers, so one for another
    # battler marks it as the peer's.
    def test_an_option_the_peer_sent_is_recorded_by_its_index
        chosen = tee(PeerFake.new(option: :WATER)).choose_option(User.new(1), %i[FIRE WATER], [], "", nil, 0) { :FIRE }

        assert_equal [:WATER, { 1 => [1] }], [chosen, @options]
    end

    # The caller's default records the player's own choice itself, through record_option_choice.
    def test_an_option_made_by_the_callers_default_is_not_recorded_again
        chosen = tee(PeerFake.new).choose_option(User.new(0), %i[FIRE WATER], [], "", nil, 0) { :FIRE }

        assert_equal [:FIRE, {}], [chosen, @options]
    end

    def test_command_and_resolution_choices_are_recorded
        backend = tee(PeerFake.new)
        backend.record_command_choice(1, 0, 1, [:UseMove, 0, :move_object, 0])
        backend.record_resolution_choice(1, 0, 1, :FIRE)
        backend.record_option_choice(0, 1)

        assert_equal [[:UseMove, 0, nil, 0, nil, :FIRE], { 0 => [1] }], [@choices[0][1][0], @options]
    end

    # The battle records these itself, through the record_ calls.
    def test_the_peers_command_resolution_and_option_choices_pass_through_unrecorded
        backend = tee(PeerFake.new(option: :WATER, command: [:SwitchOut, 2, nil]))
        answers = [backend.command_choice(1, 0, 1), backend.resolution_choice(1, 0, 1), backend.option_choice(1)]

        assert_equal [[[:SwitchOut, 2, nil], :WATER, :WATER], [[[], []]], {}], [answers, @choices, @options]
    end
end
