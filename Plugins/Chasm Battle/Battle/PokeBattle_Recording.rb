# Records each command phase's choices into @recorded_choices, through
# @decision_sync.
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

module PokeBattle_BattleRecorder
    include PokeBattle_BattleRandomSync
    include PokeBattle_ChoiceLog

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
    attr_accessor :battle_rules

    def initialize(scene, playerParty, foeParty, playerTrainers, foeTrainers, type)
        super(scene, playerParty, foeParty, playerTrainers, foeTrainers)
        @recorded_choices = []
        @recorded_switches = {}
        @recorded_options = {}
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

    def pbStartBattle
        @player_info                  = Marshal.dump(@player)
        @opponent_info                = Marshal.dump(@opponent)
        @player_party                 = Marshal.dump(@party1)
        @opponent_party               = Marshal.dump(@party2)
        @player_party_starts          = Marshal.dump(@party1starts)
        @opponent_party_starts        = Marshal.dump(@party2starts)
        @starting_weather             = @field.weather
        @starting_weather_duration    = @field.weatherDuration
        @held_items                   = Marshal.dump(@items)
        super
    end

    def pbEndOfBattle
        saveBattle("Last battle") if @save_battle
        save_random_log = true
        saveRandomLog(@save_battle ? "random_record.txt" : "random_replay.txt") if save_random_log
        super
    end

    def registerRules
        @battle_rules = $PokemonTemp.battleRules.clone
        @battle_rules["canLose"] = @canLose
        @battle_rules["canRun"] = @canRun
        @battle_rules["noexp"] = true if !@expGain
        @battle_rules["nomoney"] = true if !@moneyGain
        @battle_rules["turnstosurvive"] = @turnsToSurvive
        @battle_rules["anims"] = true if @showAnims
        @battle_rules["noanims"] = true if !@showAnims
        @battle_rules["weather"] = @defaultWeather
        @battle_rules["environment"] = @environment
        @battle_rules["backdrop"] = @backdrop
        @battle_rules["base"] = @backdropBase
        @battle_rules["playerambush"] = @playerAmbushing
        @battle_rules["foeambush"] = @foeAmbushing
        @battle_rules["lanetargeting"] = @laneTargeting
        @battle_rules["doubleshift"] = @doubleShift
    end

    def getBattleData
        return Marshal.dump({
            :type => @type,
            :recorded_choices => @recorded_choices,
            :recorded_switches => @recorded_switches,
            :recorded_options => @recorded_options,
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
            :rules => Marshal.dump(@battle_rules),
            :endSpeeches => @endSpeeches ? @endSpeeches.clone : "",
            :endSpeechesWin => @endSpeechesWin ? @endSpeechesWin.clone : "",
            :canRun => @canRun,
            :switchStyle => @switchStyle,
            :showAnims => @showAnims,
            :backdrop => @backdrop,
            :backdropBase => @backdropBase,
            :time => @time,
            :environment => @environment,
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

    def saveRandomLog(path)
        File.binwrite("./Analysis/#{path}", @random_log.join)
    end
end

module PokeBattle_BattleReplayer
    include PokeBattle_BattleRecorder

    attr_accessor :level_cap

    def initialize(scene, file_name)
        raise _INTL("Record cannot be opened, as no save has been made.") if $current_save_file_name.nil?
        save_file_name = $current_save_file_name.split("/")[1].delete_suffix(".rxdata")
        raise _INTL("Record {1} does not exist", file_name) unless File.exist?("./VSRecorder/#{save_file_name}/#{file_name}.dat")
        battle = File.open("./VSRecorder/#{save_file_name}/#{file_name}.dat", "rb") { |f| Marshal.load(f) }
        raise LoadError _INTL("Record is from a different version ({1}), and cannot be opened.", battle[:version]) if battle[:version] != Settings::GAME_VERSION

        @player_info               = Marshal.load(battle[:player_info])
        @opponent_info             = Marshal.load(battle[:opponent_info])
        @player_party              = Marshal.load(battle[:player_party])
        @opponent_party            = Marshal.load(battle[:opponent_party])

        echo_rules_debug = false
        arg_rules = ["terrain", "weather", "environment", "environ", "backdrop", "battleback", "base", "outcome", "outcomevar", "turnstosurvive"]
        echoln("=====REPLAY RULES BEGIN=====") if echo_rules_debug
        Marshal.load(battle[:rules]).each_pair { |rule, val|
            echoln("RULE : #{rule} - #{val}") if echo_rules_debug
            if arg_rules.include?(rule)
                setBattleRule(rule, val)
            elsif rule == "size"
                setBattleRule(val)
            else
                setBattleRule(rule)
            end
        }
        echoln("=====REPLAY RULES END=====") if echo_rules_debug

        super(scene, @player_party, @opponent_party, @player_info, @opponent_info, battle[:type])

        @player_party_starts       = Marshal.load(battle[:player_party_starts])
        @opponent_party_starts     = Marshal.load(battle[:opponent_party_starts])
        @held_items                = Marshal.load(battle[:held_items])
        @starting_weather          = battle[:starting_weather]
        @starting_weather_duration = battle[:starting_weather_duration]
        @endSpeeches               = battle[:endSpeeches]
        @endSpeechesWin            = battle[:endSpeechesWin]
        @canRun                    = battle[:canRun]
        @switchStyle               = battle[:switchStyle]
        @showAnims                 = battle[:showAnims]
        @level_cap                 = battle[:level_cap]
        @recorded_choices          = battle[:recorded_choices]
        @recorded_switches         = battle[:recorded_switches]
        @recorded_options          = battle[:recorded_options]
        @random                    = battle[:random]
        @random_source             = BattleRandomSource.new(mode: :replay, log: @random)
        @decision_sync             = BattleDecisionSync::LogSourceBackend.new(battle: self, recorded_choices: @recorded_choices, recorded_switches: @recorded_switches,
                                                                              recorded_options: @recorded_options)
        @save_battle               = false
        @is_replayed               = true
        @is_recorded               = false
        @backdrop                  = battle[:backdrop]
        @backdropBase              = battle[:backdropBase]
        @time                      = battle[:time]
        @environment               = battle[:environment]
        @expGain                   = false

        @party1starts              = @player_party_starts
        @party2starts              = @opponent_party_starts
        @field.weather             = @starting_weather
        @field.weatherDuration     = @starting_weather_duration
        @items                     = @held_items

        @bossBattle = true if battle[:type] == 2
    end

    def pbLogRandomRoll(result)
        @random_log.push("#{result}\n#{caller}\n")
    end

    def pbCommandPhase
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
end

class PokeBattle_Battle
    def registerRecordedChoice(index)
        @decision_sync.record_resolution_choice(index, @turnCount, @commandPhasesThisRound, @recorded_choice)
    end

    def registerReplayedChoice(index)
        @replayed_choice = @decision_sync.resolution_choice(index, @turnCount, @commandPhasesThisRound)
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

def playRecordedBattle(record_name)
    original_level_cap = getLevelCap
    scene = pbNewBattleScene
    begin
        battle = PokeBattle_TectonicReplayedBattle.new(scene, record_name)
    rescue LoadError => e
        pbMessage(_INTL("This record cannot be opened ({1}).", e.message))
        return
    end

    pbPrepareBattle(battle)
    battle.registerRules
    $PokemonTemp.clearBattleRules

    setLevelCap(battle.level_cap, false)
    case battle.type
    when 0 # Wild battle
        pbBattleAnimation(pbGetWildBattleBGM(battle.party2), (battle.party2.length == 1) ? 0 : 2, battle.party2) do
            pbSceneStandby do
                battle.pbStartBattle
            end
        end
        Input.update
    when 1 # Trainer battle
        pbBattleAnimation(pbGetTrainerBattleBGM(battle.opponent), battle.singleBattle? ? 1 : 3, battle.opponent) do
            pbSceneStandby do
                battle.pbStartBattle
            end
        end
        Input.update
    when 2 # Avatar battle
        pbBattleAnimation(pbGetAvatarBattleBGM(battle.party2), (battle.party2.length == 1) ? 0 : 2, battle.party2) do
            pbSceneStandby do
                battle.pbStartBattle
            end
        end
        Input.update
    else
        raise _INTL("Recorded battle has an invalid battle type. ({1})", battle.type)
    end

    setLevelCap(original_level_cap, false)
end
