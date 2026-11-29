require_relative "../../support/test_helper"

# VS Recorder's file format: plain data, Marshal-dumped and deflated, holding parties and trainers
# as records.
class BattleRecordingFormatTest < Minitest::Test
    include RulesHelpers

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        create_species(id: :PIDGEY, abilities: [:RUNAWAY], happiness: 0)
    end

    def round_trip(data)
        PokeBattle_BattleRecorder.decode_record(PokeBattle_BattleRecorder.encode_record(data))
    end

    # A replay mutates the choice tuples in place, so nils and ragged lengths must survive.
    def test_plain_data_round_trips
        data = {
            :recorded_choices => [[[[:UseMove, 0, nil, 1, nil, :FIRE]], []], []],
            :recorded_switches => { 1 => [2, 0] },
            :rules => { "canLose" => true, "size" => "double", "turnstosurvive" => nil },
            :pp_mult => 1.5,
        }

        assert_equal data, round_trip(data)
    end

    def test_a_record_holding_an_object_is_refused
        bytes = PokeBattle_BattleRecorder.encode_record({ :player_info => Object.new })

        error = assert_raises(LoadError) { PokeBattle_BattleRecorder.decode_record(bytes) }
        assert_equal "Record holds a Object.", error.message
    end

    def test_a_file_in_the_old_format_is_refused
        bytes = Marshal.dump({ :version => "1.0" })

        error = assert_raises(LoadError) { PokeBattle_BattleRecorder.decode_record(bytes) }
        assert_equal "Record is not in this version's format.", error.message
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

    # A new Pokédex reads the regional Dexes through $PokemonTemp, which the game loads from a file.
    PokemonTemp = Struct.new(:regionalDexes)

    def test_the_player_loads_from_a_saved_record
        $PokemonTemp = PokemonTemp.new([])
        player = Player.new("Luna", :PLAYER)
        player.party = [make_pokemon(:EEVEE, level: 15)]
        player.badges[0] = true
        player.pokedex.set_owned(:PIDGEY)
        record = round_trip(PokeBattle_BattleRecorder.trainers_record([player]))

        assert_equal [player.to_record], PokeBattle_BattleRecorder.load_trainers(record).map(&:to_record)
    ensure
        $PokemonTemp = nil
    end

    # A wild battle's foe side has no trainers.
    def test_a_side_with_no_trainers_records_and_loads_as_nil
        assert_nil PokeBattle_BattleRecorder.load_trainers(round_trip(PokeBattle_BattleRecorder.trainers_record(nil)))
    end
end
