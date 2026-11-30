require_relative "../../support/test_helper"

# The command phase of an online battle: its order, and the choices exchanged with the peer
# through NetworkPeerBackend.
class BattleCableClubTest < Minitest::Test
    # A battle with no connection: it keeps the fields of each message sent, and receives the
    # record given as the peer's next message.
    class OfflineCableClubBattle < PokeBattle_CableClub
        Scene = Struct.new(:begun) do
            def pbBeginCommandPhase = self.begun = true
        end
        Battler = Struct.new(:getMoves)

        attr_accessor :choices, :megaEvolution, :battlers
        attr_reader :loops, :sent
        attr_writer :incoming

        def initialize(sideSizes) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @sideSizes = sideSizes
            @client_id = 0
            @scene = Scene.new(false)
            @megaEvolution = [[-1], [-1]]
            @battlers = []
            @choices = []
            @rngCalls = 0
            @loops = []
            @sent = []
        end

        def pbCommandPhaseLoop(isPlayer) = @loops.push(isPlayer)

        def pbSendBattleMessage(sym)
            writer = RecordWriter.new
            yield writer
            @sent.push([sym, writer.line!.chomp])
        end

        def pbWaitForMessage(**)
            record = RecordParser.new(@incoming)
            yield record.sym, record
        end
    end

    def backend(battle) = BattleDecisionSync::NetworkPeerBackend.new(battle)

    # Every choice given, by the index of the battler making it.
    def choose(battle, choices)
        choices.each { |index, choice| battle.choices[index] = choice }
    end

    def test_an_extra_command_phase_has_the_player_choose_before_the_choices_are_sent
        battle = OfflineCableClubBattle.new([1, 1])
        battle.pbExtraCommandPhase

        assert_equal [true, false], battle.loops
    end

    def test_side_indices_ascend_whatever_the_sides_sizes
        indices = [[1, 1], [2, 2], [3, 3], [1, 3], [3, 1], [2, 3]].map do |sizes|
            battle = OfflineCableClubBattle.new(sizes)
            [battle.sideIndices(0), battle.sideIndices(1)]
        end

        assert_equal [
            [[0], [1]], [[0, 2], [1, 3]], [[0, 2, 4], [1, 3, 5]], [[0], [1, 3, 5]], [[0, 2, 4], [1]], [[0, 2], [1, 3, 5]]
        ], indices
    end

    # pbCommandPhaseLoop asks for a battler's choice only if it can show commands, and the
    # exchange is made by the call for the opponent's last battler.
    def test_the_opponents_last_battler_can_always_show_commands
        battle = OfflineCableClubBattle.new([1, 3])
        battle.battlers = [nil] * 6

        assert_equal([false, false, true], [1, 3, 5].map { |index| battle.pbCanShowCommands?(index) })
    end

    def test_targets_are_sent_as_the_peers_indices_with_no_target_kept
        battle = OfflineCableClubBattle.new([3, 3])
        choose(battle, 0 => [:UseMove, 1, :move, 5], 2 => [:UseMove, -1, :move, -1], 4 => [:SwitchOut, 3, nil, -1])
        battle.incoming = "battle_data,0,mechanic,-1,choice,None,0,,-1,choice,None,0,,-1,choice,None,0,,-1"
        backend(battle).command_choice(5, 0, 1)

        assert_equal [[:battle_data, "mechanic,-1,choice,UseMove,1,true,4,choice,UseMove,-1,true,-1,choice,SwitchOut,3,false,-1"]], battle.sent
    end

    # The opponent has summoned two avatars.
    def test_received_choices_go_to_the_opponents_battlers_in_order
        battle = OfflineCableClubBattle.new([1, 3])
        battle.battlers[1] = OfflineCableClubBattle::Battler.new(%i[tackle])
        battle.battlers[3] = OfflineCableClubBattle::Battler.new(%i[ember])
        battle.battlers[5] = OfflineCableClubBattle::Battler.new(%i[surf])
        choose(battle, 0 => [:UseMove, 0, :move, 1])
        battle.incoming = "battle_data,0,mechanic,-1,choice,UseMove,0,true,0,choice,UseMove,0,true,0,choice,UseMove,0,true,0"
        last = backend(battle).command_choice(5, 0, 1)

        assert_equal [[:UseMove, 0, :tackle, 0], [:UseMove, 0, :ember, 0], [:UseMove, 0, :surf, 0]],
            [battle.choices[1], battle.choices[3], last]
    end

    def test_no_choices_are_exchanged_before_the_opponents_last_battler
        battle = OfflineCableClubBattle.new([1, 3])

        assert_equal([nil, nil, []], [1, 3].map { |index| backend(battle).command_choice(index, 0, 1) } + [battle.sent])
    end

    def test_the_peers_index_flips_the_side_but_keeps_no_battler
        assert_equal([-1, 1, 0, 3, 2, 5, 4], (-1..5).map { |index| CableClub.peer_index(index) })
    end
end
