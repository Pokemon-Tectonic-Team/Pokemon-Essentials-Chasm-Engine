require_relative "../../../support/test_helper"

# INVESTIGATOR's alert, live and in a replay.
class BattlePhaseCommandTest < Minitest::Test
    # A TestBattler whose foes are those given.
    class AlertBattler < TestBattler
        attr_accessor :foes, :getMoves

        def eachOpposing(&) = (@foes || []).each(&)
        def opposes?(i = 0) = (@index & 1) != ((i.respond_to?(:index) ? i.index : i) & 1)
    end

    TestMove = Struct.new(:status) do
        def statusMove? = status
    end

    # Samples the last foe, recording messages, rolls and runs in order in events.
    class AlertBattle < PokeBattle_Battle
        attr_reader :battlers, :events

        def initialize(battlers, choices) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @battlers = battlers
            @choices = choices
            @events = []
            @decision = 0
        end

        def pbRandomSample(array)
            @events.push([:sample, array.map(&:index)])
            array.last
        end

        def pbShowAbilitySplash(*); end
        def pbHideAbilitySplash(*); end
        def pbDisplay(message) = @events.push([:display, message])
        def pbRun(index) = @events.push([:run, index])
        def pbCommandPhaseLoop(_isPlayer); end
        def maxBattlerIndex = @battlers.length - 1
    end

    # The replayer's own command phase over those battlers, without opening a recording.
    class ReplayBattle < AlertBattle
        include PokeBattle_BattleReplayer

        def initialize(battlers, recorded) # rubocop:disable Lint/MissingSuper -- skips the replayer's initialize, which opens a recording
            @battlers = battlers
            @choices = battlers.map { [:None, 0, nil, -1] }
            @events = []
            @decision = 0
            @turnCount = 0
            @commandPhasesThisRound = 0
            @decision_sync = BattleDecisionSync::LogSourceBackend.new(
                battle: self, recorded_choices: [recorded.map { |choice| [choice] }], recorded_switches: {}, recorded_options: {}
            )
        end

        def pbRandomSample(array)
            @events.push([:sample, array.map(&:index)])
            array.last
        end
    end

    def battlers(abilities: [:INVESTIGATOR])
        user = AlertBattler.new(index: 0, name: "Sleuth", abilities: abilities)
        left = AlertBattler.new(index: 1, name: "Left")
        right = AlertBattler.new(index: 3, name: "Right")
        ally = AlertBattler.new(index: 2, name: "Ally", fainted: true)
        user.foes = [left, right]
        [left, right].each { |foe| foe.getMoves = [TestMove.new(false), TestMove.new(true)] }
        user.getMoves = [TestMove.new(false)]
        [user, left, ally, right]
    end

    ROLL = [:sample, [1, 3]].freeze

    def test_an_investigator_reads_the_choice_of_a_random_foe
        battle = AlertBattle.new(battlers, [[], [:SwitchOut, 1, nil], [], [:UseMove, 1, TestMove.new(true), 0]])
        battle.investigatorAlerts

        assert_equal [ROLL, [:display, "Sleuth predicts that Right will use a status move!"]], battle.events
    end

    def test_no_investigator_takes_no_roll
        battle = AlertBattle.new(battlers(abilities: []), [[], [:None], [], [:None]])
        battle.investigatorAlerts

        assert_empty battle.events
    end

    def test_a_replay_reads_the_recorded_choice_with_the_same_roll
        battle = ReplayBattle.new(battlers, [[:UseMove, 0, nil, 1], [:UseMove, 0, nil, 0], [], [:UseMove, 0, nil, 0]])
        battle.pbCommandPhase

        assert_equal [ROLL, [:display, "Sleuth predicts that Right will use an attack!"]], battle.events
    end

    # The player runs after the alert, as in the battle recorded.
    def test_a_replay_takes_the_roll_before_the_player_runs
        battle = ReplayBattle.new(battlers, [[:None, 0, nil, -1], [:UseMove, 0, nil, 0], [], [:SwitchOut, 1, nil]])
        battle.pbCommandPhase

        assert_equal [ROLL, [:display, "Sleuth predicts that Right will switch out!"], [:run, 0]], battle.events
    end
end
