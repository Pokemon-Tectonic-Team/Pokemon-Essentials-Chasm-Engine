require_relative "../../support/test_helper"

class PokeBattleCatchingTest < Minitest::Test
    CaughtPokemon = Struct.new(:happiness)

    # The end of a battle in which one Pokémon was caught.
    class CatchBattle < PokeBattle_Battle
        attr_accessor :is_replayed, :ballsUsed
        attr_reader :registered

        def initialize(caught, is_replayed:) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state
            @caughtPokemon = [caught]
            @is_replayed = is_replayed
            @ballsUsed = 3
            @registered = []
        end

        def pbPlayer = self
        def pokedex = self

        # The first thing storing a catch does. Stops there, before the prompts.
        def register(pkmn)
            @registered.push(pkmn)
            throw :registered
        end
    end

    def setup
        $PokemonGlobal = PokemonGlobalMetadata.allocate
        @caught = CaughtPokemon.new(70)
    end

    def teardown
        $PokemonGlobal = nil
    end

    def registered_at_end(is_replayed:)
        battle = CatchBattle.new(@caught, is_replayed: is_replayed)
        catch(:registered) { battle.pbRecordAndStoreCaughtPokemon }
        battle.registered
    end

    def test_a_catch_is_registered_at_the_battles_end
        assert_equal [@caught], registered_at_end(is_replayed: false)
    end

    def test_a_replayed_catch_is_not_registered_or_stored
        assert_empty registered_at_end(is_replayed: true)
    end

    def test_a_catch_is_counted_for_its_ball
        BallHandlers.onCatch(:FRIENDBALL, CatchBattle.new(@caught, is_replayed: false), @caught)

        assert_equal({ FRIENDBALL: 1 }, $PokemonGlobal.capture_counts_per_ball)
    end

    def test_a_replayed_catch_has_its_balls_effect_but_is_not_counted
        battle = CatchBattle.new(@caught, is_replayed: true)
        BallHandlers.onCatch(:FRIENDBALL, battle, @caught)

        assert_equal [200, 0, nil], [@caught.happiness, battle.ballsUsed, $PokemonGlobal.capture_counts_per_ball]
    end

    # A release build can turn critical captures off; the save's dex isn't read then.
    def test_critical_captures_have_no_chance_when_turned_off
        battle = CatchBattle.new(@caught, is_replayed: false)
        chances = [true, false].map do |enabled|
            with_setting(:ENABLE_CRITICAL_CAPTURES, enabled) do
                battle.stub(:debugControl, false) do
                    battle.stub(:captureThresholdCalc, 100) do
                        battle.stub(:criticalCaptureChance, 8) do
                            battle.stub(:pbHasItem?, false) { battle.throwConditions(@caught, nil, nil, :POKEBALL)[:critical_chance] }
                        end
                    end
                end
            end
        end

        assert_equal [8, 0], chances
    end

    # The chance shown is that of all four shakes passing.
    def test_the_capture_chance_is_each_shakes_chance_to_the_fourth
        battle = CatchBattle.new(@caught, is_replayed: false)
        chance = battle.stub(:captureThresholdCalc, PokeBattle_Battle::CATCH_BASE_CHANCE / 2) do
            battle.captureChanceCalc(@caught, nil, nil, :POKEBALL)
        end

        assert_in_delta 0.0625, chance
    end

    def threshold(status, statusCount = 0) = PokeBattle_Battle.captureThresholdCalcInternals(status, statusCount, 50, 100, 45)

    # Poison starts as any other status and grows with its count, past sleep's bonus.
    def test_poison_helps_a_capture_more_the_longer_it_has_lasted
        assert_equal threshold(:BURN), threshold(:POISON)
        assert_operator threshold(:POISON, 4), :>, threshold(:SLEEP)
    end
end

# The debug capture test, which throws at a battler in a battle built for real.
class CaptureTestTest < Minitest::Test
    include RulesHelpers

    PokemonTemp = Struct.new(:regionalDexes)

    def setup
        create_type(id: :PSYCHIC)
        create_ability(id: :PRESSURE)
        create_species(id: :MEWTWO, types: [:PSYCHIC], abilities: [:PRESSURE], happiness: 0, gender_ratio: :Genderless)
        GameData::TrainerType.register({ id: :PLAYER })
        %i[CATCHINGCHARM MAGNETICGAUNTLET].each { |id| create_item(id: id) }
        $PokemonTemp = PokemonTemp.new([])
        $Trainer = Player.new("Luna", :PLAYER)
        $Trainer.party = [make_pokemon(:MEWTWO)]
        @tester = NPCTrainer.new("Tester", :BATTLEGIRL)
        @tester.party = [make_pokemon(:MEWTWO)]
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    # Every shake passes at the base chance, so every throw catches.
    def test_the_capture_rate_is_reported_over_the_trials
        lines = []
        stub(:pbNewBattleScene, nil) do
            stub(:pbLoadTrainer, @tester) do
                PokeBattle_Battle.stub(:captureThresholdCalcInternals, PokeBattle_Battle::CATCH_BASE_CHANCE) do
                    stub(:echoln, ->(line) { lines.push(line) }) { runCaptureTest(:MEWTWO, 50, 0.2, :SLEEP, :ULTRABALL, 3) }
                end
            end
        end

        assert_equal "The pokemon was captured 100.0 percent of the time in 3 trials.", lines[-2]
    end
end
