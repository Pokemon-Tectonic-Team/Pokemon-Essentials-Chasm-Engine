require_relative "../../support/test_helper"

# Player#to_record and its load through Trainer.from_record: the player's battle state as plain
# data, for VS Recorder.
class PlayerTest < Minitest::Test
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

    def player
        trainer = Player.new("Luna", :PLAYER)
        trainer.id = 99
        trainer.party = [make_pokemon(:EEVEE, level: 15)]
        trainer.badges[0] = true
        trainer.money = 1234
        trainer.pokedex.set_owned(:PIDGEY)
        trainer
    end

    def test_a_player_round_trips_through_its_record
        record = player.to_record

        assert_equal record, Trainer.from_record(record).to_record
    end

    def test_a_loaded_player_keeps_its_state
        loaded = Trainer.from_record(player.to_record)

        assert_attributes({ class: Player, name: "Luna", id: 99, money: 1234, badge_count: 1 }, loaded)
    end

    # Battles ask the Pokédex whether a species is owned, so the owned species are recorded.
    def test_a_loaded_player_owns_the_same_species
        loaded = Trainer.from_record(player.to_record)

        assert_equal [true, false], [loaded.owned?(:PIDGEY), loaded.owned?(:EEVEE)]
    end

    def test_a_loaded_player_keeps_its_party
        loaded = Trainer.from_record(player.to_record)

        assert_equal [:EEVEE], loaded.party.map(&:species)
    end
end
