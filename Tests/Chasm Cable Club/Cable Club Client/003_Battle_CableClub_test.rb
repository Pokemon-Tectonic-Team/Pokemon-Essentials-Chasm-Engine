require "tmpdir"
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

        attr_accessor :choices, :megaEvolution, :battlers, :commandPhasesThisRound, :struggle
        attr_reader :loops, :sent, :desyncLogLines
        attr_writer :incoming, :foeAmbushing, :playerAmbushing

        def initialize(sideSizes) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @sideSizes = sideSizes
            @client_id = 0
            @scene = Scene.new(false)
            @megaEvolution = [[-1], [-1]]
            @battlers = []
            @choices = []
            @rngCalls = 0
            @turnCount = 0
            @loops = []
            @sent = []
            @desyncLogLines = []
            startRecording
        end

        def pbCommandPhaseLoop(isPlayer) = @loops.push(isPlayer)
        def pbDisplayBossNarration(_message); end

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

    # The foes' loop is where the choices are exchanged, so it comes second.
    def test_a_command_phase_has_the_player_choose_before_the_choices_are_sent
        battle = OfflineCableClubBattle.new([1, 1])
        battle.pbCommandPhase

        assert_equal [[true, false], 1], [battle.loops, battle.recorded_choices.length]
    end

    def test_an_ambushed_side_skips_its_turn_to_choose
        loops = %i[foe player].map do |ambusher|
            battle = OfflineCableClubBattle.new([1, 1])
            ambusher == :foe ? battle.foeAmbushing = true : battle.playerAmbushing = true
            battle.pbCommandPhaseChoices
            battle.loops
        end

        assert_equal [[false], [true]], loops
    end

    # Recorded as the VS Recorder records them, the peer's choices included.
    def test_an_extra_command_phase_records_its_choices
        battle = OfflineCableClubBattle.new([1, 1])
        battle.beginRecordedTurn
        battle.commandPhasesThisRound = 1
        choose = ->(isPlayer) { battle.choices[isPlayer ? 0 : 1] = [:SwitchOut, isPlayer ? 2 : 3, nil] }
        battle.stub(:pbCommandPhaseLoop, choose) { battle.pbExtraCommandPhase }

        assert_equal [[nil, [:SwitchOut, 2, nil]], [nil, [:SwitchOut, 3, nil]]], battle.recorded_choices[0]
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

    # The choices sent by the player's single battler, after the peer's battle_data arrives.
    def sent_single_choice(choice, mega: -1)
        battle = OfflineCableClubBattle.new([1, 1])
        battle.megaEvolution[0][0] = mega
        choose(battle, 0 => choice)
        battle.incoming = "battle_data,0,mechanic,-1,choice,None,0,,-1"
        backend(battle).command_choice(1, 0, 1)
        battle.sent.first[1]
    end

    # Each client sees itself as trainer 0.
    def test_a_mega_evolution_is_sent_as_the_peers_trainer_index
        assert_equal "mechanic,1,choice,UseMove,0,true,0", sent_single_choice([:UseMove, 0, :move, 1], mega: 0)
    end

    def test_an_unpicked_target_in_a_single_battle_is_sent_as_the_only_foe
        assert_equal "mechanic,-1,choice,UseMove,0,true,0", sent_single_choice([:UseMove, 0, :move, -1])
    end

    def test_a_received_struggle_is_the_battles_struggle
        battle = OfflineCableClubBattle.new([1, 1])
        battle.battlers[1] = OfflineCableClubBattle::Battler.new(%i[tackle])
        choose(battle, 0 => [:UseMove, 0, :move, 1])
        battle.incoming = "battle_data,0,mechanic,-1,choice,UseMove,-1,true,0"
        battle.struggle = :struggle

        assert_equal [:UseMove, -1, :struggle, 0], backend(battle).command_choice(1, 0, 1)
    end

    def received_by_command_choice(incoming)
        battle = OfflineCableClubBattle.new([1, 1])
        choose(battle, 0 => [:None, 0, nil, -1])
        battle.incoming = incoming
        backend(battle).command_choice(1, 0, 1)
    end

    def test_an_unknown_field_in_battle_data_raises_a_desync
        assert_raises(CableClub::DesyncError) { received_by_command_choice("battle_data,0,shrug") }
    end

    def test_an_unknown_message_instead_of_battle_data_raises_a_desync
        assert_raises(CableClub::DesyncError) { received_by_command_choice("switch,0,3") }
    end

    def test_the_players_own_replacement_is_left_to_the_prompt
        battle = OfflineCableClubBattle.new([1, 1])

        assert_nil(battle.stub(:pbOwnedByPlayer?, true) { backend(battle).switch_choice(0) })
    end

    def received_switch(incoming)
        battle = OfflineCableClubBattle.new([1, 1])
        battle.incoming = incoming
        battle.stub(:pbOwnedByPlayer?, false) { backend(battle).switch_choice(1) }
    end

    def test_the_opponents_replacement_is_received
        assert_equal 3, received_switch("switch,0,3")
    end

    def test_an_unknown_message_instead_of_a_switch_raises_a_desync
        assert_raises(CableClub::DesyncError) { received_switch("resolution_choice,0,3") }
    end

    def sent_switch(owned)
        battle = OfflineCableClubBattle.new([1, 1])
        battle.stub(:pbOwnedByPlayer?, owned) { backend(battle).record_switch_choice(0, 2) }
        battle.sent
    end

    def test_only_the_players_own_replacement_is_sent
        assert_equal [[[:switch, "2"]], []], [sent_switch(true), sent_switch(false)]
    end

    OptionUser = Struct.new(:owned) do
        def pbOwnedByPlayer? = owned
    end

    def test_the_players_option_is_prompted_for_and_sent
        battle = OfflineCableClubBattle.new([1, 1])
        chosen = backend(battle).choose_option(OptionUser.new(true), %i[FIRE WATER], [], "", nil, 0) { :WATER }

        assert_equal [:WATER, [[:resolution_choice, "1"]]], [chosen, battle.sent]
    end

    def received_option(incoming)
        battle = OfflineCableClubBattle.new([1, 1])
        battle.incoming = incoming
        backend(battle).choose_option(OptionUser.new(false), %i[FIRE WATER], [], "", nil, 0) { :FIRE }
    end

    def test_the_opponents_option_is_received
        assert_equal :WATER, received_option("resolution_choice,0,1")
    end

    def test_an_unknown_message_instead_of_an_option_raises_a_desync
        assert_raises(CableClub::DesyncError) { received_option("switch,0,1") }
    end

    def test_a_message_with_the_same_roll_count_passes_the_check
        battle = OfflineCableClubBattle.new([1, 1])

        assert_nil battle.pbCheckRngCalls(RecordParser.new("0"))
    end

    def test_a_message_with_a_different_roll_count_raises_a_desync
        battle = OfflineCableClubBattle.new([1, 1])

        assert_raises(CableClub::DesyncError) { battle.pbCheckRngCalls(RecordParser.new("1")) }
    end

    # pbCheckRngCalls needs the count in every battle.
    def test_a_roll_outside_debug_is_counted_but_not_logged
        battle = OfflineCableClubBattle.new([1, 1])
        battle.pbLogRandomRoll(7)

        assert_equal [1, []], [battle.rngCalls, battle.desyncLogLines]
    end

    def test_a_roll_in_debug_is_counted_and_logged
        battle = OfflineCableClubBattle.new([1, 1])
        debug = $DEBUG
        $DEBUG = true
        battle.stub(:echoln, nil) { battle.pbLogRandomRoll(7) }

        assert_equal [1, ["--- RNG Call #1 ---", "Turn: 0", "roll => 7"]],
            [battle.rngCalls, battle.desyncLogLines.first(3)]
    ensure
        $DEBUG = debug
    end

    LoggedBattler = Struct.new(:pbThis, :species, :hp, :totalhp, :status) do
        def fainted? = false
    end

    def test_a_roll_in_debug_logs_each_battlers_state
        battle = OfflineCableClubBattle.new([1, 1])
        battle.battlers = [nil, LoggedBattler.new("the opposing Eevee", :EEVEE, 30, 50, :NONE)]
        debug = $DEBUG
        $DEBUG = true
        battle.stub(:echoln, nil) { battle.pbLogRandomRoll(7) }

        assert_equal ["  Battler[1]: the opposing Eevee (EEVEE) HP=30/50 Status=NONE Fainted=false", "Stack:"],
            battle.desyncLogLines[3..4]
    ensure
        $DEBUG = debug
    end

    # As do_battle's desync rescue then tells the peer and the player.
    def test_a_desync_log_that_cant_be_written_gives_no_path
        battle = OfflineCableClubBattle.new([1, 1])
        error = CableClub::DesyncError.new("RNG mismatch")
        unwritable = ->(*) { raise Errno::EACCES }

        Dir.mktmpdir do |dir|
            Dir.chdir(dir) { File.stub(:open, unwritable) { assert_nil battle.pbDumpDesyncLog(error) } }
        end
    end

    def test_the_peers_index_flips_the_side_but_keeps_no_battler
        assert_equal([-1, 1, 0, 3, 2, 5, 4], (-1..5).map { |index| CableClub.peer_index(index) })
    end
end

# The VS Recorder file of an online battle.
class CableClubRecordingTest < Minitest::Test
    include RulesHelpers

    PokemonTemp = Struct.new(:regionalDexes)
    SpeakerBox = Struct.new(:visible)

    # A battle with its parties and trainers, but no connection or scene.
    class RecordedCableClubBattle < PokeBattle_CableClub
        Field = Struct.new(:weather, :weatherDuration, :defaultWeather)

        def initialize(player, opponent, client_id: 1) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @player = [player]
            @opponent = [opponent]
            @party1 = player.party
            @party2 = opponent.party
            @party1starts = @party2starts = [0]
            @sideSizes = [1, 1]
            @field = Field.new(:None, 0, :None)
            @rules = {}
            @items = []
            @endSpeeches = ["Lost"]
            @endSpeechesWin = ["Won"]
            @client_id = client_id
            @internalBattle = false
            startRecording
        end
    end

    # Stands in for building a battle, which starts as an offline one. Notes whether it counted
    # as online by then.
    class BuiltBattle < PokeBattle_Battle
        attr_reader :built_online

        def initialize(*) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @built_online = is_online?
            @internalBattle = true
            @field = RecordedCableClubBattle::Field.new(:None, 0, :None)
            @rules = {}
        end
    end

    class ReplayedCableClubBattle < BuiltBattle
        include PokeBattle_BattleReplayer

        attr_reader :internalBattle
    end

    # A replay in which both battlers have fainted, and each has Investigator and faces the other.
    # It notes what it does, rather than doing it.
    class FaintedReplay < ReplayedCableClubBattle
        Battler = Struct.new(:battle, :index, :fainted, :ability, :facing) do
            def fainted? = fainted
            def hasActiveAbility?(check) = check == ability
            def eachOpposing = facing && yield(battle.battlers[index ^ 1])
            def pbThis(_lowerCase = false) = "Battler #{index}"
            def pbEffectsOnSwitchIn(_switchIn) = battle.switched_in.push(index)
        end

        attr_reader :battlers, :replaced, :switched_in, :messages, :samples
        # judgement: the decision judging the battle comes to. stuck: the indices of battlers
        # with nothing to replace them.
        attr_writer :decision, :judgement, :stuck

        def initialize(*)
            super
            @battlers = [0, 1].map { |index| Battler.new(self, index, true, :INVESTIGATOR, true) }
            @choices = [[:None], [:None]]
            @decision = 0
            @stuck = []
            @battleAI = Struct.new(:resetPrecalculations).new
            @replaced = []
            @switched_in = []
            @messages = []
            @samples = 0
        end

        def pbJudge
            @decision = @judgement if @judgement
        end

        def pbCanChooseNonActive?(index) = !@stuck.include?(index)
        def pbOwnedByPlayer?(index) = index.even?
        def wildBattle? = false
        def trainerBattle? = true
        def pbSwitchInBetween(_index, **) = 1
        def pbGetReplacementPokemonIndex(_index) = 1
        def pbPriority(_ignoreQuickClaw) = @battlers

        def pbRecallAndReplace(index, _party_index)
            @replaced.push(index)
            @battlers[index].fainted = false
        end

        def pbCheckGlobalAbility(_ability) = true
        def eachSameSideBattler = yield(@battlers[0])
        def pbShowAbilitySplash(*); end
        def pbHideAbilitySplash(*); end
        def pbDisplay(message) = @messages.push(message)

        def pbRandomSample(array)
            @samples += 1
            array.first
        end
    end

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        $PokemonTemp = PokemonTemp.new([])
        $game_variables = { LEVEL_CAP_VAR => 40 }
        $current_save_file_name = "Saves/File1.rxdata"
        @player = with_party(Player.new("Luna", :PLAYER), 2)
        @partner = with_party(NPCTrainer.new("Blue", :RIVAL), 1)
        @partner.standby_party = [make_pokemon(:EEVEE, level: 30)]
    end

    def teardown
        $PokemonTemp = $game_variables = $current_save_file_name = $SpeakerNameWindow = nil
    end

    def with_party(trainer, size)
        trainer.party = Array.new(size) { make_pokemon(:EEVEE, level: 20) }
        trainer
    end

    # Starts the battle, which desyncs after a roll and a switch, then saves it as do_battle does.
    # @return [Hash] the saved recording, or what the block returns, run where the file can be opened
    def desynced_recording(client_id: 1)
        battle = RecordedCableClubBattle.new(@player, @partner, client_id: client_id)
        battle.registerRules
        desync = lambda { |*|
            battle.random.push(7)
            battle.recorded_switches[1] = [2]
            @player.party.first.hp = 1
            raise CableClub::DesyncError, "RNG call count mismatch"
        }
        Dir.mktmpdir do |dir|
            Dir.chdir(dir) do
                PBDebug.stub(:log, desync) { assert_raises(CableClub::DesyncError) { battle.pbStartBattle } }
                CableClub.save_recording(battle)
                next yield if block_given?
                PokeBattle_BattleRecorder.decode_record(File.binread("VSRecorder/File1/Last online battle.dat"))
            end
        end
    end

    def test_a_desynced_battle_saves_what_it_recorded
        saved = desynced_recording

        assert_equal [1, [7], { 1 => [2] }, 40], saved.values_at(:type, :random, :recorded_switches, :level_cap)
        assert_equal [1, 1], saved[:prepared_settings][:sideSizes]
    end

    def test_a_desync_clears_the_current_battle
        desynced_recording

        assert_nil $battle
    end

    def test_a_desync_shows_the_speaker_box_the_battle_hid
        battle = RecordedCableClubBattle.new(@player, @partner)
        $SpeakerNameWindow = SpeakerBox.new(true)
        visible_in_battle = nil
        # The first thing the battle calls after hiding the box.
        desync = lambda { |*|
            visible_in_battle = $SpeakerNameWindow.visible
            raise CableClub::DesyncError, "RNG call count mismatch"
        }

        battle.stub(:trackPerfectBattle, desync) do
            assert_raises(CableClub::DesyncError) { battle.pbStartBattle }
        end
        assert_equal [false, true], [visible_in_battle, $SpeakerNameWindow.visible]
    end

    # Building the battle already reads whether it is online.
    def test_a_replay_is_marked_online_from_the_start
        replay = desynced_recording { ReplayedCableClubBattle.new(nil, "Last online battle") }

        assert_attributes({ :client_id => 1, :built_online => true, :internalBattle => false }, replay)
    end

    def replay_of(client_id)
        desynced_recording(client_id: client_id) { FaintedReplay.new(nil, "Last online battle") }
    end

    # Client 1 goes through the battlers in client 0's order, so the foe's comes first.
    def test_a_replay_replaces_fainted_battlers_in_the_battles_order
        replaced = [nil, 0, 1].map do |client_id|
            replay = replay_of(client_id)
            replay.pbEORSwitch
            replay.replaced
        end

        assert_equal [[0, 1], [0, 1], [1, 0]], replaced
    end

    # Decision 1 is a win; 5 is a draw, which favorDraws still ends on.
    def test_no_fainted_battler_is_replaced_once_the_battle_is_decided
        replaced = [[1, false], [5, true]].map do |decision, favorDraws|
            replay = replay_of(1)
            replay.decision = decision
            replay.pbEORSwitch(favorDraws)
            replay.replaced
        end

        assert_equal [[], []], replaced
    end

    def test_no_fainted_battler_is_replaced_once_judging_decides_the_battle
        replay = replay_of(1)
        replay.judgement = 1
        replay.pbEORSwitch

        assert_empty replay.replaced
    end

    def test_only_a_replaced_battler_takes_its_switch_in_effects
        replay = replay_of(1)
        replay.stuck = [1]
        replay.pbEORSwitch

        assert_equal [[0], [0]], [replay.replaced, replay.switched_in]
    end

    def test_a_replay_goes_through_battlers_in_the_battles_order
        assert_equal([[0, 1], [0, 1], [1, 0]], [nil, 0, 1].map { |client_id| replay_of(client_id).pbSyncedBattlerIndices })
    end

    # As online, where the foe's last battler always reaches the exchange of choices.
    def test_only_an_online_replay_always_lets_the_foes_last_battler_show_commands
        assert_equal([false, true], [nil, 1].map { |client_id| replay_of(client_id).pbCanShowCommands?(1) })
    end

    # A roll the battle didn't take would shift every later one.
    def test_investigator_takes_no_roll_in_an_online_replay
        replay = replay_of(1)
        replay.investigatorAlerts

        assert_equal ["Battler 0 cannot get a read on the opposing team!"], replay.messages
        assert_equal 0, replay.samples
    end

    def test_investigator_says_nothing_without_the_ability_or_a_foe
        messages = [[:RUNAWAY, true], [:INVESTIGATOR, false]].map do |ability, facing|
            replay = replay_of(1)
            replay.battlers[0].ability = ability
            replay.battlers[0].facing = facing
            replay.investigatorAlerts
            replay.messages
        end

        assert_equal [[], []], messages
    end

    def test_a_failed_save_does_not_raise
        battle = RecordedCableClubBattle.new(@player, @partner)
        failed = ->(*) { raise Errno::EACCES }
        warnings = []
        CableClub.stub(:echoln, ->(line) { warnings.push(line) }) do
            battle.stub(:saveBattle, failed) { CableClub.save_recording(battle) }
        end

        assert_equal ["WARNING: Couldn't save the online battle's recording (Permission denied)"], warnings
    end

    def test_a_saved_battle_holds_both_sides_as_they_started
        party = @player.party.map(&:to_record)
        partner = @partner.to_record
        saved = desynced_recording

        assert_equal [party, [partner], partner[:party]], saved.values_at(:player_party, :opponent_info, :opponent_party)
    end
end

# The AI online, which chooses for the player's battlers under AutoPilot and leaves the
# opponent's to their client.
class CableClubAITest < Minitest::Test
    AIBattler = Struct.new(:extraMovesPerTurn)

    # The indices the AI chose for, in a double battle in its second command phase. Battler 0
    # has an extra move and battler 2 doesn't.
    def chosen_for(indices)
        battle = BattleCableClubTest::OfflineCableClubBattle.new([2, 2])
        battle.battlers = [AIBattler.new(1), AIBattler.new(1), AIBattler.new(0), AIBattler.new(1)]
        battle.commandPhasesThisRound = 1
        ai = PokeBattle_CableClub_AI.new(battle)
        chosen = []
        battle.stub(:pbOwnedByPlayer?, :even?.to_proc) do
            ai.stub(:chooseEnemyCommand, ->(index) { chosen.push(index) }) do
                ai.stub(:pbEnemyCommandChosen, nil) { indices.each { |index| ai.pbDefaultChooseEnemyCommand(index) } }
            end
        end
        return chosen
    end

    def test_it_chooses_for_the_players_battlers_with_a_move_this_phase
        assert_equal [0], chosen_for([0, 2])
    end

    def test_it_leaves_the_opponents_battlers_to_their_client
        assert_empty chosen_for([1, 3])
    end
end

# The priority calculation of an online battle, which both clients run with their sides swapped.
class CableClubPriorityTest < Minitest::Test
    # A double battle of battlers with equal speed, with no abilities or items. Every roll is 0.
    class PriorityBattle < PokeBattle_CableClub
        Field = Struct.new(:none) do
            def effectActive?(_effect) = false
        end

        attr_reader :battlers, :found, :rolls

        def initialize(client_id, fainted:) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @sideSizes = [2, 2]
            @client_id = client_id
            @field = Field.new
            @battlers = Array.new(4) { |i| Battler.new(index: i, battle: self, fainted: fainted.include?(i)) }
            @choices = Array.new(4) { [:None, 0, nil, -1] }
            @priority = []
            @found = {}
            @rolls = []
        end

        def choose_move(index, target) = @choices[index] = [:UseMove, 0, Move.new(0), target]

        # The battlers in order, by index.
        def order = @priority.map { |entry| entry[0].index }

        def getMovePriority(*) = 0

        def pbRandom(max)
            @rolls.push(max)
            0
        end
    end

    Move = Struct.new(:priority) do
        def pbTarget(_user) = GameData::Target.get(:NearFoe)
        def cannotRedirect? = false
    end

    # Records the targets it finds.
    class Battler < TestBattler
        def opposes?(other) = (index & 1) != ((other.respond_to?(:index) ? other.index : other) & 1)
        def near?(other) = index != other.index
        def eachActiveAbility; end
        def eachOpposing(&) = others.select { |b| opposes?(b) }.each(&)
        def eachAlly(&) = others.reject { |b| opposes?(b) }.each(&)

        def pbFindTargets(preTarget, move, user)
            super.tap { |targets| @battle.found[index] = targets.map(&:index) }
        end

        private

        def others = @battle.battlers.reject { |b| b.index == index || b.fainted? }
    end

    def calculate(client_id, fainted: [])
        battle = PriorityBattle.new(client_id, fainted: fainted)
        yield battle
        battle.pbCalculatePriority(true)
        battle
    end

    def test_both_clients_order_tied_battlers_the_same_way
        orders = [0, 1].map { |client_id| calculate(client_id) { nil }.order }

        assert_equal [[3, 2, 1, 0], [2, 3, 0, 1]], orders
    end

    # Battler 0 of client 0, which client 1 has at 1, targets a battler.
    def test_a_target_is_found_on_the_side_it_is_on
        found = [[0, 3], [1, 2]].each_with_index.map do |(user, target), client_id|
            calculate(client_id) { |battle| battle.choose_move(user, target) }.found
        end

        assert_equal [{ 0 => [3] }, { 1 => [2] }], found
    end

    def test_both_clients_fall_back_from_a_fainted_foe_to_the_other_foe
        battles = [[0, 3], [1, 2]].each_with_index.map do |(user, target), client_id|
            calculate(client_id, fainted: [target]) { |battle| battle.choose_move(user, target) }
        end

        assert_equal [{ 0 => [1] }, { 1 => [0] }], battles.map(&:found)
        assert_equal battles[0].rolls, battles[1].rolls
    end

    def test_both_clients_roll_the_same_for_an_unpicked_target
        battles = [0, 1].map do |client_id|
            calculate(client_id) { |battle| battle.choose_move(client_id, -1) }
        end

        assert_equal [{ 0 => [1] }, { 1 => [0] }], battles.map(&:found)
        assert_equal battles[0].rolls, battles[1].rolls
    end

    def test_the_battlers_keep_their_indices_during_the_calculation
        battle = PriorityBattle.new(1, fainted: [])
        battle.choose_move(1, 2)
        seen = nil
        battle.stub(:getMovePriority, ->(*) { seen = battle.battlers.map(&:index) and 0 }) { battle.pbCalculatePriority(true) }

        assert_equal [0, 1, 2, 3], seen
    end
end

# An online battle's waits on the connection: the peer's messages, the server's random values,
# and the player's way out.
class CableClubNetworkWaitTest < Minitest::Test
    # The relay server's side of the connection: what arrives, in one recv, and each line this
    # client writes. A reply arrives once this client has written something.
    class PeerSocket
        attr_reader :written

        def initialize(*lines, reply: nil)
            @data = lines.map { |line| "#{line}\n" }.join
            @reply = reply
            @written = []
        end

        def nread = @data.bytesize
        def recv(_max) = @data.slice!(0..)

        def write_nonblock(line)
            @written.push(line.chomp)
            @data += "#{@reply}\n" if @reply
        end
    end

    Opponent = Struct.new(:full_name)
    Battler = Struct.new(:foe) do
        def opposes? = foe
    end
    MessageWindow = Struct.new(:letterbyletter, :text)

    # Shows a wait's status in its message window, noting each window shown and each frame's text.
    class WaitScene
        attr_reader :sprites, :shown

        def initialize
            @sprites = { "messageWindow" => MessageWindow.new(true, nil) }
            @shown = []
        end

        def pbShowWindow(window) = @shown.push(window)
        def pbFrameUpdate(window) = @shown.push([window.text, window.letterbyletter])
    end

    # The first battle over socket, two rolls in, with none of the server's values yet.
    class NetworkBattle < PokeBattle_CableClub
        attr_reader :random_source, :decision, :messages
        attr_writer :scene

        def initialize(socket) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @connection = Connection.new(socket)
            @connection.begin_battle
            @client_id = 0
            @rngCalls = 2
            @random_batch_pending = false
            @random_source = BattleRandomSource.new(mode: :network_replay, log: [], rolls: [])
            @opponent = [Opponent.new("Rival Blue")]
            @battlers = [Battler.new(false)]
            @decision = 0
            @messages = []
        end

        def pbDisplay(message) = @messages.push(message)
    end

    def test_a_battle_message_carries_the_roll_count_before_its_fields
        socket = PeerSocket.new
        NetworkBattle.new(socket).pbSendBattleMessage(:choices) { |writer| writer.int(3) }

        assert_equal ["choices,2,3"], socket.written
    end

    def test_a_battle_message_can_be_only_the_roll_count
        socket = PeerSocket.new
        NetworkBattle.new(socket).pbSendBattleMessage(:ok)

        assert_equal ["ok,2"], socket.written
    end

    def test_a_status_shows_in_the_message_window_for_the_wait_only
        battle = NetworkBattle.new(PeerSocket.new("ok"))
        scene = WaitScene.new
        battle.scene = scene
        battle.pbWaitForMessage(status_text: "Waiting") { true }

        assert_equal [PokeBattle_Scene::MESSAGE_BOX, ["Waiting.", false]], scene.shown
        assert scene.sprites["messageWindow"].letterbyletter
    end

    def test_no_more_values_are_asked_for_while_a_request_is_outstanding
        socket = PeerSocket.new
        battle = NetworkBattle.new(socket)
        2.times { battle.request_random_batch(64) }

        assert_equal ["request_random,1,64"], socket.written
    end

    def test_the_wait_ends_on_the_message_the_block_takes
        seen = []
        NetworkBattle.new(PeerSocket.new("ok", "choices")).pbWaitForMessage do |type, _record|
            seen.push(type)
            type == :choices
        end

        assert_equal %i[ok choices], seen
    end

    def test_a_message_with_no_block_to_take_it_is_a_desync
        error = assert_raises(CableClub::DesyncError) { NetworkBattle.new(PeerSocket.new("ok")).pbWaitForMessage }

        assert_equal "Unknown message: ok", error.message
    end

    def test_a_forfeit_ends_the_battle_as_a_win
        battle = NetworkBattle.new(PeerSocket.new("forfeit"))
        aborted = false
        battle.stub(:pbSEPlay, nil) do
            battle.stub(:pbAbort, -> { aborted = true }) { battle.pbWaitForMessage(until_condition: -> { aborted }) }
        end

        assert_equal [["Rival Blue forfeited the match!"], 1], [battle.messages, battle.decision]
    end

    def test_the_player_can_disconnect_from_a_wait
        battle = NetworkBattle.new(PeerSocket.new)
        Input.stub(:trigger?, ->(button) { button == Input::BACK }) do
            battle.stub(:pbConfirmMessageSerious, true) { assert_raises(Connection::Disconnected) { battle.pbWaitForMessage } }
        end
    end

    # The request asks for a batch in all, so the server can tell the peer's already covered it.
    # With the values buffered, a roll asks for none.
    def test_a_roll_with_none_buffered_waits_for_a_batch_from_the_server
        socket = PeerSocket.new(reply: "random_batch,1,3,5,6,7")
        battle = NetworkBattle.new(socket)
        battle.pbEnsureRandomAvailable(2)
        battle.pbEnsureRandomAvailable(3)

        assert_equal [["request_random,1,64"], [5, 6, 7]], [socket.written, battle.random_source.log]
    end

    def forfeit(battle, confirmed)
        battle.stub(:pbSEPlay, nil) { battle.stub(:pbDisplayConfirmSerious, confirmed) { battle.pbRun(0) } }
    end

    # The peer's message already on its way is dropped, so the next wait sees only what follows.
    def test_forfeiting_tells_the_server_and_drops_the_peers_next_message
        socket = PeerSocket.new("choices", "ok")
        battle = NetworkBattle.new(socket)
        result = forfeit(battle, true)
        seen = []
        battle.pbWaitForMessage { |type, _record| seen.push(type) }

        assert_equal [1, 3, ["forfeit"], [:ok]], [result, battle.decision, socket.written, seen]
    end

    def test_declining_to_forfeit_tells_the_server_nothing
        socket = PeerSocket.new
        result = forfeit(NetworkBattle.new(socket), false)

        assert_equal [0, []], [result, socket.written]
    end
end

# A battle built as do_battle builds it, through the real battle's initializer.
class CableClubStartTest < Minitest::Test
    include RulesHelpers

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        $PokemonTemp = CableClubRecordingTest::PokemonTemp.new([])
        $Trainer = Player.new("Luna", :PLAYER)
        $Trainer.party = [make_pokemon(:EEVEE, level: 20)]
        @partner = NPCTrainer.new("Blue", :RIVAL)
        @partner_party = [make_pokemon(:EEVEE, level: 20)]
        @socket = CableClubNetworkWaitTest::PeerSocket.new
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    def start_battle(player_party: $Trainer.party, partner_team: nil)
        PokeBattle_CableClub.new(Connection.new(@socket), 1, nil, player_party, @partner_party, @partner,
                                 opponent_standby_party: partner_team)
    end

    # The server keeps a random stream per battle, numbered as each peer begins it.
    def test_a_battle_asks_the_server_for_its_first_values_as_it_begins
        start_battle

        assert_equal ["request_random,1,#{PokeBattle_CableClub::RANDOM_BATCH_SIZE}"], @socket.written
    end

    def test_the_opponent_is_given_their_party_and_its_own_ai
        battle = start_battle

        assert_same @partner_party, @partner.party
        assert_instance_of PokeBattle_CableClub_AI, battle.battleAI
    end

    # Tribes count each trainer's standby party, so both clients count the same Pokémon.
    def test_both_trainers_standby_parties_are_their_whole_teams
        $Trainer.party.push(make_pokemon(:EEVEE, level: 20))
        partner_team = [*@partner_party, make_pokemon(:EEVEE, level: 20)]
        start_battle(player_party: $Trainer.party.first(1), partner_team: partner_team)

        assert_same $Trainer.party, $Trainer.standby_party
        assert_same partner_team, @partner.standby_party
    end

    def test_an_opponent_with_no_team_given_stands_by_their_battle_party
        start_battle

        assert_same @partner_party, @partner.standby_party
    end

    def test_a_desync_log_names_the_client_and_both_players
        battle = start_battle
        lines = Dir.mktmpdir do |dir|
            Dir.chdir(dir) { File.readlines(battle.pbWriteDesyncLog([]), chomp: true) }
        end

        assert_equal ["Client ID: 1", "Player: Luna", "Opponent: Blue"], lines[2..4]
    end
end
