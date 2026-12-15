require_relative "../../../support/test_helper"

# INVESTIGATOR's alert.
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

    # Samples the last foe, recording messages and rolls in order in events.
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
    end

    # Stands in for a battler's Pokémon.
    FakePokemon = Struct.new(:extraMovesPerTurn)

    def battlers(abilities: [:INVESTIGATOR])
        user = AlertBattler.new(index: 0, name: "Sleuth", abilities: abilities, pokemon: FakePokemon.new(1))
        left = AlertBattler.new(index: 1, name: "Left", pokemon: FakePokemon.new(1))
        right = AlertBattler.new(index: 3, name: "Right", pokemon: FakePokemon.new(1))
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
end
