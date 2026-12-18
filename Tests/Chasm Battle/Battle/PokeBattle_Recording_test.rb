require_relative "../../support/test_helper"

# VS Recorder's file format: plain data, Marshal-dumped and deflated, holding parties and trainers
# as records.
class BattleRecordingFormatTest < Minitest::Test
    include RulesHelpers

    # A new Pokédex reads the regional Dexes through $PokemonTemp, which the game loads from a file.
    PokemonTemp = Struct.new(:regionalDexes)

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        create_species(id: :PIDGEY, abilities: [:RUNAWAY], happiness: 0)
        $PokemonTemp = PokemonTemp.new([])
    end

    def teardown
        $PokemonTemp = nil
    end

    # A recording is a Hash, so data goes in as one of its values.
    def round_trip(data)
        PokeBattle_BattleRecorder.decode_record(PokeBattle_BattleRecorder.encode_record({ :data => data }))[:data]
    end

    # A replay mutates the choice tuples in place, so nils and ragged lengths must survive.
    def test_plain_data_round_trips
        data = {
            :recorded_choices => [[[[:UseMove, 0, nil, 1, nil, :FIRE]], []], []],
            :recorded_switches => { 1 => [2, 0] },
            :prepared_settings => { :canLose => true, :sideSizes => [2, 2], :backdropBase => nil },
            :pp_mult => 1.5,
        }

        assert_equal data, round_trip(data)
    end

    def test_saving_an_object_is_refused
        data = { :player_party => [nil, { :moves => [Object.new] }] }

        error = assert_raises(TypeError) { PokeBattle_BattleRecorder.encode_record(data) }
        assert_equal "Record holds a Object.", error.message
    end

    def test_saving_an_object_as_a_key_is_refused
        data = { :recorded_switches => { Object.new => [] } }

        error = assert_raises(TypeError) { PokeBattle_BattleRecorder.encode_record(data) }
        assert_equal "Record holds a Object.", error.message
    end

    def test_saving_anything_but_a_hash_is_refused
        error = assert_raises(TypeError) { PokeBattle_BattleRecorder.encode_record([]) }
        assert_equal "Record is a Array, not a Hash.", error.message
    end

    def test_a_record_holding_an_object_is_refused
        bytes = Zlib::Deflate.deflate(Marshal.dump({ :player_info => Object.new }))

        error = assert_raises(LoadError) { PokeBattle_BattleRecorder.decode_record(bytes) }
        assert_equal "Record holds a Object.", error.message
    end

    def test_a_record_holding_anything_but_a_hash_is_refused
        bytes = Zlib::Deflate.deflate(Marshal.dump([:version]))

        error = assert_raises(LoadError) { PokeBattle_BattleRecorder.decode_record(bytes) }
        assert_equal "Record is not in this version's format.", error.message
    end

    def test_a_file_in_the_old_format_is_refused
        bytes = Marshal.dump({ :version => "1.0" })

        error = assert_raises(LoadError) { PokeBattle_BattleRecorder.decode_record(bytes) }
        assert_equal "Record is not in this version's format.", error.message
    end

    class Replayer
        include PokeBattle_BattleReplayer
    end

    # A replay whose battle takes rolls in a phase until it has had the given number.
    class RollingReplay < Replayer
        attr_reader :rolls

        def initialize(log, rolls_wanted) # rubocop:disable Lint/MissingSuper -- skips the replayer's initialize, which opens a recording
            @random_source = BattleRandomSource.new(mode: :replay, log: log)
            @random_log = []
            @rolls_wanted = rolls_wanted
            @rolls = []
        end

        def pbStartBattle
            PBDebug.logonerr { @rolls_wanted.times { @rolls.push(pbRandom(100)) } }
        end
    end

    class EndingScene
        attr_reader :ended

        def pbEndBattle(decision) = @ended = decision
    end

    # @return [Array] the rolls taken, the messages shown and what the scene ended with
    def run_replay(log, rolls_wanted)
        replay = RollingReplay.new(log, rolls_wanted)
        scene = EndingScene.new
        messages = []
        stub(:pbMessage, ->(message) { messages.push(message) }) { runRecordedBattle(replay, scene) }
        [replay.rolls, messages, scene.ended]
    end

    def test_a_replay_ends_with_a_message_where_its_rolls_run_out
        assert_equal [[7, 8], ["The recording ends here."], 0], run_replay([7, 8], 3)
    end

    def test_a_replay_with_all_its_rolls_shows_no_message
        assert_equal [[7, 8], [], nil], run_replay([7, 8], 2)
    end

    FieldWeather = Struct.new(:defaultWeather)

    # What pbPrepareBattle would set for a double lane battle in the rain, with the player ambushing.
    PREPARED = {
        :sideSizes => [2, 2], :canLose => false, :canRun => true, :expGain => false, :moneyGain => true,
        :switchStyle => false, :turnsToSurvive => -1, :showAnims => true, :environment => :Grass,
        :backdrop => "field", :backdropBase => "grass", :time => 2, :playerAmbushing => true,
        :foeAmbushing => false, :laneTargeting => true, :doubleShift => false, :shiftEnabled => false
    }.freeze

    # Records a battle's prepared settings, saves and reads them back, and restores them on a replay.
    def replayed_settings(prepared, default_weather:, always_flee:)
        recorder = Replayer.allocate
        prepared.each { |field, value| recorder.instance_variable_set(:"@#{field}", value) }
        recorder.instance_variable_set(:@field, FieldWeather.new(default_weather))
        recorder.instance_variable_set(:@rules, { "alwaysflee" => always_flee })
        recorder.registerRules
        saved = round_trip({ :prepared_settings => recorder.instance_variable_get(:@prepared_settings) })

        replay = Replayer.allocate
        replay.instance_variable_set(:@field, FieldWeather.new(:None))
        replay.instance_variable_set(:@rules, {})
        replay.restorePreparedSettings(saved[:prepared_settings])
        replay
    end

    # False settings stay false: replaying them as battle rules turned each on.
    def test_a_replay_restores_the_settings_the_battle_was_prepared_with
        replay = replayed_settings(PREPARED, default_weather: :Rainstorm, always_flee: true)
        restored = PokeBattle_BattleRecorder::PREPARED_FIELDS.to_h { |field| [field, replay.instance_variable_get(:"@#{field}")] }

        assert_equal PREPARED, restored
        assert_equal :Rainstorm, replay.instance_variable_get(:@field).defaultWeather
        assert_equal({ "alwaysflee" => true }, replay.instance_variable_get(:@rules))
    end

    # @param data [Hash] what the file holds besides the game version
    # @return [String] why the replayer refuses the file
    def refusal_of(data)
        bytes = PokeBattle_BattleRecorder.encode_record({ :version => Settings::GAME_VERSION }.merge(data))
        error = Dir.mktmpdir do |dir|
            Dir.chdir(dir) do
                FileUtils.mkdir_p("VSRecorder/File1")
                File.binwrite("VSRecorder/File1/Battle.dat", bytes)
                $current_save_file_name = "Saves/File1.rxdata"
                assert_raises(LoadError) { Replayer.new(nil, "Battle") }
            end
        ensure
            $current_save_file_name = nil
        end
        error.message
    end

    def test_a_record_without_prepared_settings_is_refused
        assert_equal "Record is not in this version's format.", refusal_of({ :rules => {}, :internalBattle => true })
    end

    def test_a_record_not_saying_whether_it_was_online_is_refused
        assert_equal "Record is not in this version's format.", refusal_of({ :prepared_settings => PREPARED })
    end

    def test_a_record_without_its_throws_is_refused
        assert_equal "Record is not in this version's format.", refusal_of({ :prepared_settings => PREPARED, :internalBattle => true })
    end

    def test_a_record_from_another_game_version_is_refused
        version = "#{Settings::GAME_VERSION}-other"

        assert_equal "Record is from a different version (#{version}), and cannot be opened.", refusal_of({ :version => version })
    end

    def test_a_party_loads_from_a_saved_record
        party = [make_pokemon(:EEVEE, level: 20), make_pokemon(:PIDGEY, level: 18)]
        loaded = PokeBattle_BattleRecorder.load_party(round_trip(PokeBattle_BattleRecorder.party_record(party)))

        assert_equal(party.map(&:to_record), loaded.map(&:to_record))
    end

    def test_trainers_load_from_a_saved_record
        trainer = NPCTrainer.new("Blue", :RIVAL)
        trainer.party = [make_pokemon(:EEVEE, level: 20)]
        record = round_trip(PokeBattle_BattleRecorder.trainers_record([trainer]))

        assert_equal [trainer.to_record], PokeBattle_BattleRecorder.load_trainers(record).map(&:to_record)
    end

    def test_the_player_loads_from_a_saved_record
        player = make_player
        player.badges[0] = true
        player.pokedex.set_owned(:PIDGEY)
        record = round_trip(PokeBattle_BattleRecorder.trainers_record([player]))

        assert_equal [player.to_record], PokeBattle_BattleRecorder.load_trainers(record).map(&:to_record)
    end

    # A wild battle's foe side has no trainers.
    def test_a_side_with_no_trainers_records_and_loads_as_nil
        assert_nil PokeBattle_BattleRecorder.load_trainers(round_trip(PokeBattle_BattleRecorder.trainers_record(nil)))
    end

    # Stands in for PokeBattle_Battle, whose pbStartBattle would run the battle.
    class UnstartedBattle
        def pbStartBattle; end
    end

    # The recorder's own pbStartBattle, over a battle's starting data, without building a battle.
    class StartRecorder < UnstartedBattle
        include PokeBattle_BattleRecorder

        Field = Struct.new(:weather, :weatherDuration)

        # Skips the recorder's initialize, which would build a whole battle.
        def initialize(player:, opponent:, party1:, party2:, party1starts: [0], party2starts: [0], items: nil) # rubocop:disable Lint/MissingSuper
            @player = player
            @opponent = opponent
            @party1 = party1
            @party2 = party2
            @party1starts = party1starts
            @party2starts = party2starts
            @items = items
            @field = Field.new(:None, 0)
        end

        # What getBattleData stores of the starting data.
        def saved_start
            return PokeBattle_BattleRecorder.decode_record(PokeBattle_BattleRecorder.encode_record({
                :player_info => @player_info,
                :player_party => @player_party,
                :player_party_starts => @player_party_starts,
                :opponent_info => @opponent_info,
                :opponent_party => @opponent_party,
                :opponent_party_starts => @opponent_party_starts,
                :held_items => @held_items,
            }))
        end
    end

    def make_player
        player = Player.new("Luna", :PLAYER)
        player.party = [make_pokemon(:EEVEE, level: 15)]
        player
    end

    def make_npc(name, party)
        trainer = NPCTrainer.new(name, :RIVAL)
        trainer.party = party
        trainer
    end

    # The battle's starting data, with trainers and Pokémon as their records.
    def start_of(player:, opponent:, party1:, party2:, party1starts: [0], party2starts: [0], items: nil)
        {
            :player => player.map(&:to_record), :opponent => opponent&.map(&:to_record),
            :party1 => party1.map(&:to_record), :party2 => party2.map(&:to_record),
            :party1starts => party1starts, :party2starts => party2starts, :items => items
        }
    end

    # Records the battle's start, then saves and reads it back.
    def saved_start(**battle)
        recorder = StartRecorder.new(**battle)
        recorder.pbStartBattle
        recorder.saved_start
    end

    # The saved start, loaded as the replayer loads it.
    def replayed_start(**battle)
        saved = saved_start(**battle)
        loader = PokeBattle_BattleRecorder
        start_of(player: loader.load_trainers(saved[:player_info]), opponent: loader.load_trainers(saved[:opponent_info]),
                 party1: loader.load_party(saved[:player_party]), party2: loader.load_party(saved[:opponent_party]),
                 party1starts: saved[:player_party_starts], party2starts: saved[:opponent_party_starts], items: saved[:held_items])
    end

    def test_a_wild_battle_start_loads_from_a_saved_record
        player = make_player
        battle = { player: [player], opponent: nil, party1: player.party, party2: [make_pokemon(:PIDGEY, level: 12)] }

        assert_equal start_of(**battle), replayed_start(**battle)
    end

    # A partner on the player's side, two foe trainers with their own items, and the party starts
    # that split each side's party between its trainers.
    def test_a_trainer_battle_start_loads_from_a_saved_record
        create_item(id: :POTION)
        create_item(id: :FULLHEAL)
        player = make_player
        partner = make_npc("Partner", [make_pokemon(:PIDGEY, level: 14)])
        foes = [make_npc("Blue", [make_pokemon(:EEVEE, level: 20), make_pokemon(:PIDGEY, level: 19)]),
                make_npc("Red", [make_pokemon(:PIDGEY, level: 21, item: :POTION)])]
        battle = {
            player: [player, partner], opponent: foes,
            party1: player.party + partner.party, party2: foes.flat_map(&:party),
            party1starts: [0, 1], party2starts: [0, 2], items: [%i[POTION POTION], [:FULLHEAL]]
        }

        assert_equal start_of(**battle), replayed_start(**battle)
    end

    # Comparing records alone would pass if the record left the boss fields out, so the loaded
    # avatar's own boss state is checked too.
    def test_an_avatar_battle_start_keeps_the_boss_fields
        create_ability(id: :INTIMIDATE)
        create_move(id: :TACKLE, total_pp: 35)
        player = make_player
        avatar = make_pokemon(:EEVEE, level: 30, moves: [:TACKLE])
        avatar.boss = true
        avatar.bossVersion = 1
        avatar.bossType = :NORMAL
        avatar.hpMult = 4
        avatar.dmgMult = 0.75
        avatar.dmgResist = 0.5
        avatar.extraMovesPerTurn = 1
        avatar.addExtraAbility(:INTIMIDATE)
        avatar.addExtraMove(:TACKLE)
        avatar.calc_stats
        saved = saved_start(player: [player], opponent: nil, party1: player.party, party2: [avatar])
        loaded = PokeBattle_BattleRecorder.load_party(saved[:opponent_party]).first

        assert_equal [avatar.to_record, true, avatar.totalhp, [:INTIMIDATE], [:TACKLE]],
                     [loaded.to_record, loaded.boss?, loaded.totalhp, loaded.extraAbilities, loaded.extraMoves]
    end

    # Such as a foe trainer with no items of its own.
    def test_a_side_without_items_is_saved_as_none
        create_item(id: :POTION)
        player = make_player
        saved = saved_start(player: [player], opponent: nil, party1: player.party, party2: [], items: [nil, [:POTION]])

        assert_equal [nil, [:POTION]], saved[:held_items]
    end

    def test_an_empty_party_slot_records_and_loads_as_nil
        record = round_trip(PokeBattle_BattleRecorder.party_record([nil, make_pokemon(:EEVEE, level: 5)]))

        assert_equal([nil, 5], PokeBattle_BattleRecorder.load_party(record).map { |pkmn| pkmn&.level })
    end

    # Runs the block in an empty folder, as the current battle with no save file loaded.
    def in_empty_folder(&)
        Dir.mktmpdir { |dir| Dir.chdir(dir, &) }
    end

    def test_a_battle_without_end_speeches_saves_them_as_empty
        $game_variables = { LEVEL_CAP_VAR => 40 }
        recorder = StartRecorder.new(player: [], opponent: nil, party1: [], party2: [])
        saved = PokeBattle_BattleRecorder.decode_record(recorder.getBattleData)

        assert_equal ["", ""], saved.values_at(:endSpeeches, :endSpeechesWin)
    ensure
        $game_variables = nil
    end

    # Such as a battle started from the title screen's debug options.
    def test_a_battle_with_no_save_file_is_not_saved
        recorder = StartRecorder.new(player: [], opponent: nil, party1: [], party2: [])

        assert_empty(in_empty_folder do
            recorder.saveBattle("Last battle")
            Dir.children(".")
        end)
    end

    def test_the_random_log_is_saved_to_the_analysis_folder
        recorder = StartRecorder.new(player: [], opponent: nil, party1: [], party2: [])
        recorder.random_log = %W[7\n 3\n]

        assert_equal("7\n3\n", in_empty_folder do
            Dir.mkdir("Analysis")
            recorder.saveRandomLog("random_record.txt")
            File.binread("Analysis/random_record.txt")
        end)
    end

    def test_a_missing_record_cannot_be_opened
        $current_save_file_name = "Saves/File1.rxdata"
        error = in_empty_folder { assert_raises(RuntimeError) { Replayer.new(nil, "Battle") } }

        assert_equal "Record Battle does not exist", error.message
    ensure
        $current_save_file_name = nil
    end

    # Stands in for PokeBattle_Battle's command phase, in which both battlers choose.
    class CommandPhaseBattle
        def pbCommandPhase = @choices = [[:UseMove, 0, nil, 1], [:SwitchOut, 2, nil, -1]]
    end

    # The recorder's own command phase, over a two-battler battle's choices.
    class CommandRecorder < CommandPhaseBattle
        include PokeBattle_BattleRecorder

        def initialize # rubocop:disable Lint/MissingSuper -- skips the recorder's initialize, which would build a whole battle
            @recorded_choices = []
            @turnCount = 0
            @commandPhasesThisRound = 0
            @decision_sync = BattleDecisionSync::LogSinkBackend.new(recorded_choices: @recorded_choices, recorded_switches: {}, recorded_options: {})
        end

        def maxBattlerIndex = 1
    end

    # A skipped turn, such as one where every battler had to recharge, records no choices.
    def test_a_turns_choices_are_recorded_and_a_skipped_turn_records_none
        recorder = CommandRecorder.new
        recorder.pbCommandPhase
        recorder.recordSkippedTurn

        assert_equal [[[[:UseMove, 0, nil, 1]], [[:SwitchOut, 2, nil, -1]]], []], recorder.recorded_choices
    end
end

# A Poké Ball thrown in a recorded battle, then in its replay after the player's save has changed.
class ReplayedThrowTest < Minitest::Test
    Pokedex = Struct.new(:owned_count)
    Player = Struct.new(:name, :pokedex, :party)
    PartyMember = Struct.new(:ability) do
        def hasAbility?(id) = ability == id
    end

    # Throws one ball at a wild Pokémon, with the given rolls.
    module BallThrow
        attr_accessor :ballsUsed
        attr_reader :messages, :shakes, :recorded_throws

        def initialize(rolls, throws = []) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state
            @recorded_throws = throws
            @rolls = rolls
            @random_source = BattleRandomSource.new(mode: :replay, log: rolls)
            @random_log = []
            @battlers = [nil, TestBattler.new(index: 1, hp: 100, totalhp: 100)]
            @player = [$Trainer]
            @scene = self
            @ballsUsed = 0
            @magneticGauntletBallsRecovered = 0
            @messages = []
        end

        def pbDisplay(message) = @messages.push(message)
        def pbDisplayBrief(message) = @messages.push(message)
        def pbDisplayWithFormatting(message) = @messages.push(message)

        # The scene's throw animation.
        def pbThrow(_ball, shakes, *) = @shakes = shakes

        # @return [Array] the shakes, the rolls left over, the messages shown and whether the ball was used up
        def outcome
            used_up = pbThrowPokeBall(1, :POKEBALL, 100)
            [@shakes, @random_source.buffered_ahead, @messages, used_up]
        end
    end

    class RecordedThrow < PokeBattle_Battle
        include PokeBattle_BattleRecorder
        include BallThrow
    end

    class ReplayedThrow < PokeBattle_Battle
        include PokeBattle_BattleReplayer
        include BallThrow
    end

    # No critical capture, two shakes that need Ball Mimic's bonus, then a break-out.
    ROLLS = [50, 43_000, 43_000, 65_535].freeze

    def setup
        create_item(id: :POKEBALL)
        create_item(id: :MAGNETICGAUNTLET)
        create_item(id: :CATCHINGCHARM)
        $PokemonBag = PokemonBag.new
        $PokemonBag.pbStoreItem(:MAGNETICGAUNTLET)
        $Trainer = Player.new("Luna", Pokedex.new(51), [PartyMember.new(:BALLMIMIC)])
    end

    def teardown
        $PokemonBag = nil
        $Trainer = nil
    end

    # The Pokédex, party and Bag no longer help the throw.
    def change_save
        $PokemonBag = PokemonBag.new
        $Trainer = Player.new("Luna", Pokedex.new(0), [])
    end

    def saved_throws(battle)
        PokeBattle_BattleRecorder.decode_record(PokeBattle_BattleRecorder.encode_record({ :throws => battle.recorded_throws }))[:throws]
    end

    def test_a_replayed_throw_goes_as_recorded_after_the_save_changes
        recorder = RecordedThrow.new(ROLLS)
        recorded = recorder.outcome
        change_save

        assert_equal [2, 0, false], recorded.values_at(0, 1, 3)
        assert_equal recorded, ReplayedThrow.new(ROLLS, saved_throws(recorder)).outcome
        refute_equal recorded, RecordedThrow.new(ROLLS).outcome
    end

    def test_a_replayed_debug_catch_is_certain_and_takes_no_rolls
        recorder = RecordedThrow.new([])
        conditions = recorder.stub(:debugControl, true) { recorder.throwConditions(nil, nil, 100, :POKEBALL) }
        replay = ReplayedThrow.new([], saved_throws(recorder))

        assert_equal [4, 4], [recorder.pbCaptureCalc(conditions), replay.pbCaptureCalc(replay.throwConditions(nil, nil, 100, :POKEBALL))]
    end

    def test_a_replay_ends_at_a_throw_the_recording_lacks
        assert_raises(PokeBattle_BattleReplayer::RecordingEndedError) { ReplayedThrow.new(ROLLS).outcome }
    end
end

# The resolution choices of battler 0's turn in the first command phase of turn 0.
class ResolutionChoiceRecordingTest < Minitest::Test
    class ChoiceBattle < PokeBattle_Battle
        def initialize(backend) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state
            @decision_sync = backend
            @turnCount = 0
            @commandPhasesThisRound = 1
            @recorded_resolution_choices = []
            @replayed_resolution_choices = []
        end
    end

    def setup
        # Battler 0 chose a move in turn 0's only command phase.
        @choices = [[[[:UseMove, 0, nil, -1, 0]]]]
        @recorder = ChoiceBattle.new(BattleDecisionSync::LogSinkBackend.new(recorded_choices: @choices, recorded_switches: [], recorded_options: []))
    end

    # The first three choices the replay gives battler 0's turn.
    def replayed_turn
        backend = BattleDecisionSync::LogSourceBackend.new(battle: nil, recorded_choices: @choices, recorded_switches: [], recorded_options: [])
        replayer = ChoiceBattle.new(backend)
        replayer.registerReplayedChoice(0)
        Array.new(3) { replayer.nextReplayedChoice }
    end

    def test_a_called_moves_choice_replays_after_its_callers
        @recorder.registerReplayedChoice(0)
        @recorder.recordResolutionChoice(:CALLER)
        @recorder.recordResolutionChoice(:CALLED)
        @recorder.registerRecordedChoice(0)

        assert_equal [:CALLER, :CALLED, nil], replayed_turn
    end

    def test_a_choice_made_before_the_turn_is_not_recorded
        @recorder.recordResolutionChoice(:FUTURESIGHT)
        @recorder.registerReplayedChoice(0)
        @recorder.recordResolutionChoice(:MOVE)
        @recorder.registerRecordedChoice(0)

        assert_equal [:MOVE, nil, nil], replayed_turn
    end
end

# Playing a recording from VS Recorder: the intro for its battle type, with the replay run inside it.
class PlayRecordedBattleTest < Minitest::Test
    # The battle a recording opens as: one foe, and a level cap of 40.
    class OpenedRecording
        attr_reader :type, :party2, :opponent, :level_cap

        def initialize(type, log)
            @type = type
            @log = log
            @party2 = [:FOE]
            @opponent = :TRAINER
            @level_cap = 40
        end

        def singleBattle? = true

        def pbStartBattle = @log.push(:battle)
    end

    # Each stub logs its call, and the intro and standby run their block as the game's do.
    def run(...)
        stubs = {
            :pbNewBattleScene => nil,
            :getLevelCap => 15,
            :setLevelCap => ->(cap, _show_message) { @log.push([:cap, cap]) },
            :pbGetWildBattleBGM => "wild",
            :pbGetTrainerBattleBGM => "trainer",
            :pbGetAvatarBattleBGM => "avatar",
            :pbBattleAnimation => ->(bgm, style, _foe, &block) { @log.push([bgm, style]) && block.call },
            :pbSceneStandby => ->(&block) { @log.push(:standby) && block.call },
        }
        stubs.reduce(proc { super }) { |inner, (name, value)| proc { stub(name, value, &inner) } }.call
    end

    # @return [Array] what ran, in order
    def play(type)
        @log = []
        PokeBattle_TectonicReplayedBattle.stub(:new, OpenedRecording.new(type, @log)) { playRecordedBattle("Last online battle") }
        @log
    end

    def test_each_battle_type_replays_inside_its_intro_at_the_recordings_level_cap
        expected = [["wild", 0], ["trainer", 1], ["avatar", 0]].map { |intro| [[:cap, 40], intro, :standby, :battle, [:cap, 15]] }
        played = [0, 1, 2].map { |type| play(type) }

        assert_equal expected, played
    end
end
