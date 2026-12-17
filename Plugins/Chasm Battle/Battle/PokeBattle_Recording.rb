# Records each command phase's choices into @recorded_choices, through
# @decision_sync, for the VS Recorder and for Cable Club, whose command phase
# doesn't call the base one.
module PokeBattle_ChoiceLog
    # Called before a turn's first command phase.
    def beginRecordedTurn
        @recorded_choices.push(Array.new(maxBattlerIndex + 1) { [] })
    end

    # Called after each command phase.
    def recordChoices
        @choices.each_with_index do |c, i|
            @decision_sync.record_command_choice(i, @turnCount, @commandPhasesThisRound + 1, c)
        end
    end

    def recordSkippedTurn
        @recorded_choices.push([])
    end
end

# Saves a battle as a VS Recorder file, for the VS Recorder and for Cable Club.
# The battle sets @type, @random and the recorded decisions.
module PokeBattle_RecordingFile
    # Records the starting state, before the battle changes it.
    def pbStartBattle
        @player_info                  = PokeBattle_BattleRecorder.trainers_record(@player)
        @opponent_info                = PokeBattle_BattleRecorder.trainers_record(@opponent)
        @player_party                 = PokeBattle_BattleRecorder.party_record(@party1)
        @opponent_party               = PokeBattle_BattleRecorder.party_record(@party2)
        @player_party_starts          = @party1starts.clone
        @opponent_party_starts        = @party2starts.clone
        @starting_weather             = @field.weather
        @starting_weather_duration    = @field.weatherDuration
        @held_items                   = @items&.map { |items| items&.clone }
        super
    end

    # The battle's fields pbPrepareBattle sets from the battle rules and the overworld,
    # other than the default weather and the "alwaysflee" rule, kept elsewhere.
    PREPARED_FIELDS = %i[sideSizes canLose canRun expGain moneyGain switchStyle turnsToSurvive showAnims environment
                         backdrop backdropBase time playerAmbushing foeAmbushing laneTargeting doubleShift shiftEnabled].freeze

    # Records what pbPrepareBattle set, which a replay restores as is: replaying the
    # battle rules would need each rule's name and value, and the overworld as it was.
    def registerRules
        @prepared_settings = PREPARED_FIELDS.to_h { |field| [field, instance_variable_get(:"@#{field}")] }
        @prepared_settings[:defaultWeather] = @field.defaultWeather
        @prepared_settings[:alwaysflee] = @rules["alwaysflee"]
    end

    def getBattleData
        return PokeBattle_BattleRecorder.encode_record({
            :type => @type,
            :client_id => @client_id, # nil unless the battle was online
            :internalBattle => @internalBattle,
            :recorded_choices => @recorded_choices,
            :recorded_switches => @recorded_switches,
            :recorded_options => @recorded_options,
            :recorded_throws => @recorded_throws, # nil if the battle was online, where no ball can be thrown
            :random => @random,
            :player_info => @player_info,
            :player_party => @player_party,
            :player_party_starts => @player_party_starts,
            :opponent_info => @opponent_info,
            :opponent_party => @opponent_party,
            :opponent_party_starts => @opponent_party_starts,
            :starting_weather => @starting_weather,
            :starting_weather_duration => @starting_weather_duration,
            :held_items => @held_items,
            :prepared_settings => @prepared_settings,
            :endSpeeches => @endSpeeches ? @endSpeeches.clone : "",
            :endSpeechesWin => @endSpeechesWin ? @endSpeechesWin.clone : "",
            :level_cap => getLevelCap,
            :version => Settings::GAME_VERSION
        })
    end

    def saveBattle(name)
        return if $current_save_file_name.nil?
        save_file_name = $current_save_file_name.split("/")[1].delete_suffix(".rxdata")
        PokeBattle_BattleRecorder.createDir
        File.binwrite("./VSRecorder/#{save_file_name}/#{name}.dat", getBattleData)
    end
end

module PokeBattle_BattleRecorder
    include PokeBattle_BattleRandomSync
    include PokeBattle_ChoiceLog
    include PokeBattle_RecordingFile

    attr_accessor :type # Battle type. 0 for wild, 1 for trainer, 2 for avatar

    attr_accessor :recorded_choices # Array of the move choices made
    attr_accessor :recorded_switches # Hash of battler index => queue of switches made
    attr_accessor :recorded_options # Hash of battler index => queue of the options the player picked outside a move's use, and :confirm => queue of yes/no answers
    attr_accessor :random # Array of the random numbers used in the battle
    attr_accessor :random_log

    attr_accessor :player_info
    attr_accessor :player_party
    attr_accessor :player_party_starts

    attr_accessor :opponent_info
    attr_accessor :opponent_party
    attr_accessor :opponent_party_starts

    attr_accessor :starting_weather
    attr_accessor :starting_weather_duration

    attr_accessor :held_items

    attr_accessor :save_battle

    # A recording holds only these, so loading it doesn't depend on any game
    # class's layout.
    RECORD_DATA_CLASSES = [Hash, Array, Integer, Float, String, Symbol, TrueClass, FalseClass, NilClass].freeze

    # Checked when the battle saves, so a bad to_record fails there rather than on replay.
    # @param data [Hash] plain data (see RECORD_DATA_CLASSES)
    # @return [String] the bytes of a recording file
    # @raise [TypeError] if data isn't a Hash of plain data
    def self.encode_record(data)
        raise TypeError, _INTL("Record is a {1}, not a Hash.", data.class) unless data.instance_of?(Hash)
        check_plain_data(data)
        return Zlib::Deflate.deflate(Marshal.dump(data))
    end

    def self.check_plain_data(data)
        raise TypeError, _INTL("Record holds a {1}.", data.class) unless RECORD_DATA_CLASSES.include?(data.class)
        case data
        when Hash
            data.each do |key, value|
                check_plain_data(key)
                check_plain_data(value)
            end
        when Array
            data.each { |value| check_plain_data(value) }
        end
    end
    private_class_method :check_plain_data

    # @param bytes [String] the bytes of a recording file
    # @return [Hash] the data given to encode_record
    # @raise [LoadError] if the file isn't a recording in this format
    def self.decode_record(bytes)
        plain_only = lambda { |object|
            raise LoadError, _INTL("Record holds a {1}.", object.class) unless RECORD_DATA_CLASSES.include?(object.class)
            object
        }
        record = Marshal.load(Zlib::Inflate.inflate(bytes), plain_only)
        raise LoadError, _INTL("Record is not in this version's format.") unless record.instance_of?(Hash)
        return record
    rescue Zlib::Error, TypeError, ArgumentError
        raise LoadError, _INTL("Record is not in this version's format.")
    end

    # @param party [Array<Pokemon, nil>]
    def self.party_record(party)
        return party.map { |pkmn| pkmn&.to_record }
    end

    def self.load_party(record)
        return record.map { |pkmn| pkmn && Pokemon.from_record(pkmn) }
    end

    # @param trainers [Array<Trainer>, nil] a battle side's trainers; nil for a wild side
    def self.trainers_record(trainers)
        return trainers&.map(&:to_record)
    end

    def self.load_trainers(record)
        return record&.map { |trainer| Trainer.from_record(trainer) }
    end

    def initialize(scene, playerParty, foeParty, playerTrainers, foeTrainers, type)
        super(scene, playerParty, foeParty, playerTrainers, foeTrainers)
        @recorded_choices = []
        @recorded_switches = {}
        @recorded_options = {}
        @recorded_throws = [] # What throwConditions returned for each Poké Ball thrown
        @random = []
        @random_log = []
        @random_source = BattleRandomSource.new(mode: :live_logging, log: @random)
        @decision_sync = BattleDecisionSync::LogSinkBackend.new(recorded_choices: @recorded_choices, recorded_switches: @recorded_switches, recorded_options: @recorded_options)
        @is_recorded = true
        @save_battle = true
        @type = type
    end

    def self.createDir
        makeFolder("./VSRecorder")
        if $current_save_file_name.nil?
            return
        end
        save_file_name = $current_save_file_name.split("/")[1].delete_suffix(".rxdata")
        makeFolder("./VSRecorder/#{save_file_name}")
    end

    def pbLogRandomRoll(result)
        @random_log.push("#{result}#{$/}#{caller}#{$/}")
    end

    def pbCommandPhase
        beginRecordedTurn
        super
        recordChoices
    end

    def pbExtraCommandPhase
        super
        recordChoices
    end

    def throwConditions(*)
        conditions = super
        @recorded_throws.push(conditions)
        return conditions
    end

    def pbEndOfBattle
        saveBattle("Last battle") if @save_battle
        save_random_log = true
        saveRandomLog(@save_battle ? "random_record.txt" : "random_replay.txt") if save_random_log
        super
    end

    def saveRandomLog(path)
        File.binwrite("./Analysis/#{path}", @random_log.join)
    end
end

module PokeBattle_BattleReplayer
    include PokeBattle_BattleRecorder

    # The recording has no more rolls or choices, as a desync or disconnection cut it off.
    # A BattleInterruptedError, so it gets out of the battle's phases.
    class RecordingEndedError < PokeBattle_Battle::BattleInterruptedError; end

    attr_accessor :level_cap

    def initialize(scene, file_name)
        raise _INTL("Record cannot be opened, as no save has been made.") if $current_save_file_name.nil?
        save_file_name = $current_save_file_name.split("/")[1].delete_suffix(".rxdata")
        raise _INTL("Record {1} does not exist", file_name) unless File.exist?("./VSRecorder/#{save_file_name}/#{file_name}.dat")
        battle = PokeBattle_BattleRecorder.decode_record(File.binread("./VSRecorder/#{save_file_name}/#{file_name}.dat"))
        raise LoadError, _INTL("Record is from a different version ({1}), and cannot be opened.", battle[:version]) if battle[:version] != Settings::GAME_VERSION
        # Older records lack the prepared settings or throws, or don't say whether the battle was online
        raise LoadError, _INTL("Record is not in this version's format.") unless battle[:prepared_settings] && battle.key?(:internalBattle) && battle.key?(:recorded_throws)

        @player_info               = PokeBattle_BattleRecorder.load_trainers(battle[:player_info])
        @opponent_info             = PokeBattle_BattleRecorder.load_trainers(battle[:opponent_info])
        @player_party              = PokeBattle_BattleRecorder.load_party(battle[:player_party])
        @opponent_party            = PokeBattle_BattleRecorder.load_party(battle[:opponent_party])

        @client_id                 = battle[:client_id] # Before super, which reads is_online?
        extend(PokeBattle_OnlineOrder) if is_online?

        super(scene, @player_party, @opponent_party, @player_info, @opponent_info, battle[:type])

        @internalBattle = battle[:internalBattle]
        restorePreparedSettings(battle[:prepared_settings])

        @player_party_starts       = battle[:player_party_starts]
        @opponent_party_starts     = battle[:opponent_party_starts]
        @held_items                = battle[:held_items]
        @starting_weather          = battle[:starting_weather]
        @starting_weather_duration = battle[:starting_weather_duration]
        @endSpeeches               = battle[:endSpeeches]
        @endSpeechesWin            = battle[:endSpeechesWin]
        @level_cap                 = battle[:level_cap]
        @recorded_choices          = battle[:recorded_choices]
        @recorded_switches         = battle[:recorded_switches]
        @recorded_options          = battle[:recorded_options]
        @recorded_throws           = battle[:recorded_throws]
        @random                    = battle[:random]
        @random_source             = BattleRandomSource.new(mode: :replay, log: @random)
        @decision_sync             = BattleDecisionSync::LogSourceBackend.new(battle: self, recorded_choices: @recorded_choices, recorded_switches: @recorded_switches,
                                                                              recorded_options: @recorded_options)
        @save_battle               = false
        @is_replayed               = true
        @is_recorded               = false
        @expGain                   = false

        @party1starts              = @player_party_starts
        @party2starts              = @opponent_party_starts
        @field.weather             = @starting_weather
        @field.weatherDuration     = @starting_weather_duration
        @items                     = @held_items

        @bossBattle = true if battle[:type] == 2
    end

    # Stands in for pbPrepareBattle, which a replay doesn't run.
    # @param settings [Hash] what registerRules recorded
    def restorePreparedSettings(settings)
        PREPARED_FIELDS.each { |field| instance_variable_set(:"@#{field}", settings[field]) }
        @field.defaultWeather = settings[:defaultWeather]
        @rules["alwaysflee"] = settings[:alwaysflee]
    end

    def pbLogRandomRoll(result)
        @random_log.push("#{result}\n#{caller}\n")
    end

    def pbCommandPhase
        checkPhaseRecorded
        @scene.pbBeginCommandPhase
        resetPhaseChoices # Otherwise pbCommandPhaseLoop skips each battler still holding last turn's choice
        preSelectionAlerts
        if @turnCount == 0 && @playerAmbushing
            announcePlayerAmbush
        else
            pbCommandPhaseLoop(false)
        end
        replayCommandChoices
        investigatorAlerts # Rolls after the foes' choices and before the player's, which include running
        announceFoeAmbush if @turnCount == 0 && @foeAmbushing
        @choices.each_with_index do |c, i|
            next if c[0] != :None || @battlers[i].fainted? || ambushedThisTurn?(i)
            pbRun(i) # The battler could act but took no action, so it ran or forfeited
        end
    end

    def pbExtraCommandPhase
        checkPhaseRecorded
        @scene.pbBeginCommandPhase
        resetPhaseChoices
        pbCommandPhaseLoop(false)
        replayCommandChoices
    end

    # The decision log restores each move choice's move object.
    def replayCommandChoices
        @choices = Array.new(maxBattlerIndex + 1) do |i|
            @decision_sync.command_choice(i, @turnCount, @commandPhasesThisRound + 1) || []
        end
    end

    # The live values would give other shakes, or another number of rolls.
    def throwConditions(*)
        return @recorded_throws.shift || raise(RecordingEndedError)
    end

    # Before the phase starts, as the AI would choose for a foe with no recorded choice.
    def checkPhaseRecorded
        raise RecordingEndedError unless @decision_sync.phase_recorded?(@turnCount, @commandPhasesThisRound + 1)
    end

    private

    # PokeBattle_BattleRandomSync hook.
    def pbEnsureRandomAvailable(count)
        raise RecordingEndedError if @random_source.buffered_ahead < count
    end
end

class PokeBattle_Battle
    # A battler's turn records every resolution choice made in it, in order, so a
    # move called within it (pbUseMoveSimple) keeps its own beside its caller's.
    # Choices made outside a turn, such as Future Sight's, aren't recorded.
    def registerRecordedChoice(index)
        @decision_sync.record_resolution_choice(index, @turnCount, @commandPhasesThisRound, @recorded_resolution_choices)
    end

    # Starts a battler's turn: also clears the choices recorded since the last.
    def registerReplayedChoice(index)
        replayed = @decision_sync.resolution_choice(index, @turnCount, @commandPhasesThisRound)
        @replayed_resolution_choices = replayed ? replayed.dup : []
        @recorded_resolution_choices = []
    end

    # The replayed choice for the next move to resolve this turn, or nil.
    def nextReplayedChoice = @replayed_resolution_choices.shift

    def recordResolutionChoice(choice)
        @recorded_resolution_choices.push(choice)
    end

    def registerRules; end
    def recordSkippedTurn; end
end

class PokeBattle_TectonicRecordedBattle < PokeBattle_Battle
    include PokeBattle_BattleRecorder
end

class PokeBattle_TectonicReplayedBattle < PokeBattle_Battle
    include PokeBattle_BattleReplayer
end

# Runs a replay, which ends with a message if its recording was cut off.
def runRecordedBattle(battle, scene)
    battle.pbStartBattle
rescue PokeBattle_BattleReplayer::RecordingEndedError
    pbMessage(_INTL("The recording ends here."))
    scene.pbEndBattle(0)
end

def playRecordedBattle(record_name)
    original_level_cap = getLevelCap
    scene = pbNewBattleScene
    begin
        battle = PokeBattle_TectonicReplayedBattle.new(scene, record_name)
    rescue LoadError => e
        pbMessage(_INTL("This record cannot be opened ({1}).", e.message))
        return
    end

    setLevelCap(battle.level_cap, false)

    case battle.type
    when 0 # Wild battle
        pbBattleAnimation(pbGetWildBattleBGM(battle.party2), (battle.party2.length == 1) ? 0 : 2, battle.party2) do
            pbSceneStandby do
                runRecordedBattle(battle, scene)
            end
        end
        Input.update
    when 1 # Trainer battle
        pbBattleAnimation(pbGetTrainerBattleBGM(battle.opponent), battle.singleBattle? ? 1 : 3, battle.opponent) do
            pbSceneStandby do
                runRecordedBattle(battle, scene)
            end
        end
        Input.update
    when 2 # Avatar battle
        pbBattleAnimation(pbGetAvatarBattleBGM(battle.party2), (battle.party2.length == 1) ? 0 : 2, battle.party2) do
            pbSceneStandby do
                runRecordedBattle(battle, scene)
            end
        end
        Input.update
    else
        raise _INTL("Recorded battle has an invalid battle type. ({1})", battle.type)
    end

    setLevelCap(original_level_cap, false)
end
