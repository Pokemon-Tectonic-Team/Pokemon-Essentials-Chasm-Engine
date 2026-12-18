require_relative "../../support/test_helper"

# Pokemon#to_record and Pokemon.from_record: a Pokémon's state as plain data. Also the item queries.
class PokemonTest < Minitest::Test
    include RulesHelpers

    BASE_STATS = { HP: 39, ATTACK: 52, DEFENSE: 43, SPECIAL_ATTACK: 60, SPECIAL_DEFENSE: 50, SPEED: 65 }.freeze
    PLAIN_DATA = [Hash, Array, Integer, Float, String, Symbol, TrueClass, FalseClass, NilClass].freeze

    def setup
        create_type(id: :NORMAL)
        create_type(id: :FIRE)
        create_ability(id: :BLAZE)
        create_ability(id: :SOLARPOWER)
        create_item(id: :LEFTOVERS)
        create_item(id: :CHARCOAL)
        create_item(id: :PRISM, flags: ["TypeSetting"])
        create_move(id: :EMBER, type: :FIRE, total_pp: 25)
        create_move(id: :SCRATCH, total_pp: 35)
        # No happiness, so reading a Pokémon rolls no traits, likes or dislikes.
        create_species(id: :CHARMANDER, type1: :FIRE, abilities: [:BLAZE, :SOLARPOWER], happiness: 0, base_stats: BASE_STATS.dup)
        create_species(id: :EEVEE, abilities: [:BLAZE], happiness: 0)
        GameData::Trait.register({ id: :BRAVE, id_number: 0, real_name: "Brave" })
        GameData::Like.register({ id: :NAPS, id_number: 0, real_name: "Naps" })
    end

    def charmander
        pokemon = make_pokemon(:CHARMANDER, name: +"Char", level: 30, item: :LEFTOVERS, moves: %i[EMBER SCRATCH])
        pokemon.ability_index = 1
        pokemon.ev[:ATTACK] = 7
        pokemon.hp -= 5
        pokemon.moves[0].pp = 3
        pokemon.owner = Pokemon::Owner.new(1234, "Luna", 1, 2)
        pokemon
    end

    def plain_data?(value)
        return false unless PLAIN_DATA.include?(value.class)
        return value.all? { |key, entry| plain_data?(key) && plain_data?(entry) } if value.is_a?(Hash)
        return value.all? { |entry| plain_data?(entry) } if value.is_a?(Array)
        true
    end

    def test_a_pokemon_round_trips_through_its_record
        record = charmander.to_record

        assert_equal record, Pokemon.from_record(record).to_record
    end

    def test_a_loaded_pokemon_keeps_its_state
        loaded = Pokemon.from_record(charmander.to_record)

        assert_attributes({ species: :CHARMANDER, level: 30, name: "Char", items: [:LEFTOVERS], ability_id: :SOLARPOWER,
                            hp: charmander.totalhp - 5, personalID: loaded.personalID, }, loaded)
    end

    def test_a_loaded_pokemon_keeps_its_moves_and_owner
        loaded = Pokemon.from_record(charmander.to_record)

        assert_equal [[:EMBER, 3], [:SCRATCH, 35], [1234, "Luna", 1, 2]],
            loaded.moves.map { |move| [move.id, move.pp] } + [[loaded.owner.id, loaded.owner.name, loaded.owner.gender, loaded.owner.language]]
    end

    def test_a_record_is_plain_data
        assert plain_data?(charmander.to_record), "the record holds an object that isn't plain data"
    end

    # Each container in the record is a copy, so editing the record leaves the Pokémon alone.
    def test_a_record_shares_no_containers_with_its_pokemon
        pokemon = charmander
        record = pokemon.to_record
        record[:ev][:ATTACK] = 99
        record[:items].push(:CHARCOAL)

        assert_equal [7, [:LEFTOVERS]], [pokemon.ev[:ATTACK], pokemon.items]
    end

    def test_a_loaded_pokemon_shares_no_containers_with_its_record
        record = charmander.to_record
        loaded = Pokemon.from_record(record)
        loaded.ev[:ATTACK] = 99

        assert_equal 7, record[:ev][:ATTACK]
    end

    def test_traits_and_likes_are_recorded_by_id
        pokemon = charmander
        pokemon.Trait1 = GameData::Trait.get(:BRAVE)
        pokemon.Like = GameData::Like.get(:NAPS)

        assert_equal [:BRAVE, nil, :NAPS], pokemon.to_record.values_at(:Trait1, :Trait2, :Like)
    end

    def test_traits_and_likes_load_as_their_records
        pokemon = charmander
        pokemon.Trait1 = GameData::Trait.get(:BRAVE)
        pokemon.Like = GameData::Like.get(:NAPS)
        loaded = Pokemon.from_record(pokemon.to_record)

        assert_equal([GameData::Trait.get(:BRAVE), GameData::Like.get(:NAPS), nil],
            %i[@Trait1 @Like @Dislike].map { |ivar| loaded.instance_variable_get(ivar) })
    end

    def test_a_fused_pokemon_round_trips_with_its_fusion
        pokemon = charmander
        pokemon.fused = make_pokemon(:EEVEE, name: +"Vee", level: 12)
        loaded = Pokemon.from_record(pokemon.to_record)

        assert_equal [:EEVEE, "Vee", 12], [loaded.fused.species, loaded.fused.name, loaded.fused.level]
    end

    def test_an_unfused_pokemon_records_no_fusion
        assert_nil charmander.to_record[:fused]
    end

    # A partial record's missing fields take a new Pokémon's defaults.
    def test_keys_missing_from_a_record_keep_a_new_pokemons_defaults
        loaded = Pokemon.from_record({ species: :CHARMANDER, level: 20 })

        assert_attributes({ level: 20, items: [], moves: [], name: "Charmander", hp: loaded.totalhp }, loaded)
    end

    def test_a_record_with_no_level_loads_at_level_one
        assert_equal 1, Pokemon.from_record({ species: :CHARMANDER }).level
    end

    # Stats are restored as recorded, not worked out again.
    def test_a_loaded_pokemon_keeps_its_recorded_stats
        record = charmander.to_record.merge(totalhp: 999, attack: 5)
        loaded = Pokemon.from_record(record)

        assert_equal [999, 5], [loaded.totalhp, loaded.attack]
    end

    # An avatar's or a trainer's ability can differ from the one its index gives, and is kept.
    def test_a_recorded_ability_is_kept_over_its_index
        pokemon = charmander
        pokemon.ability = :BLAZE

        loaded = Pokemon.from_record(pokemon.to_record)

        assert_equal [:BLAZE, 1], [loaded.ability_id, loaded.ability_index]
    end

    def test_a_record_with_no_ability_takes_it_from_the_index
        assert_equal :SOLARPOWER, Pokemon.from_record(charmander.to_record.merge(ability: nil)).ability_id
    end

    # Values go through the setters, which drop what the game doesn't know.
    def test_unknown_first_moves_and_natures_are_dropped
        loaded = Pokemon.from_record({ species: :CHARMANDER, first_moves: %i[EMBER NOSUCHMOVE], nature: :NOSUCHNATURE })

        assert_equal [[:EMBER], nil], [loaded.first_moves, loaded.nature_id]
    end

    # A name equal to the species name is no nickname.
    def test_a_species_name_loads_as_no_nickname
        refute_predicate Pokemon.from_record({ species: :CHARMANDER, name: +"Charmander" }), :nicknamed?
    end

    def test_a_move_round_trips_through_its_record
        move = Pokemon::Move.new(:EMBER)
        move.pp_mult = 1.5
        move.pp = 30

        assert_equal({ id: :EMBER, pp: 30, pp_mult: 1.5 }, Pokemon::Move.from_record(move.to_record).to_record)
    end

    # PP above the move's base total survives, since the multiplier is restored before the PP.
    def test_a_loaded_move_keeps_pp_above_its_base_total
        move = Pokemon::Move.new(:EMBER)
        move.pp_mult = 2.0
        move.pp = 50
        loaded = Pokemon::Move.from_record(move.to_record)

        assert_equal [50, 50], [loaded.pp, loaded.total_pp]
    end

    # The name given may be frozen or shared, so it is left as it was.
    def test_a_nickname_drops_percent_signs_from_a_copy
        given = "Ch%ar"
        pokemon = charmander
        pokemon.name = given

        assert_equal ["Char", "Ch%ar"], [pokemon.name, given]
    end

    def test_a_move_with_only_an_id_loads_at_full_pp
        move = Pokemon::Move.from_record({ id: :EMBER })

        assert_equal [25, 25], [move.pp, move.total_pp]
    end

    def test_an_owner_round_trips_through_its_record
        owner = Pokemon::Owner.from_record(Pokemon::Owner.new(77, "Val", 0, 3).to_record)

        assert_attributes({ id: 77, name: "Val", gender: 0, language: 3 }, owner)
    end

    def test_a_type_setting_item_is_the_type_setter_item
        assert_equal :PRISM, make_pokemon(:CHARMANDER, item: :PRISM).typeSetterItem
    end

    def test_with_no_type_setting_item_there_is_no_type_setter_item
        assert_nil charmander.typeSetterItem
    end

    # What form= reads from the player: the Pokédex, which notes what it registers.
    Pokedex = Struct.new(:registered) do
        def register(pokemon) = registered.push(pokemon)
    end
    PlayerWithDex = Struct.new(:pokedex)

    def test_a_new_form_is_registered_in_the_players_pokedex
        pokemon = charmander
        $Trainer = PlayerWithDex.new(Pokedex.new([]))
        pokemon.form = 1

        assert_equal [pokemon], $Trainer.pokedex.registered
    ensure
        $Trainer = nil
    end

    # Such as a Pokémon built before the player exists, or for a Cable Club peer.
    def test_a_form_is_set_without_a_player_or_pokedex
        pokemon = charmander
        forms = [nil, PlayerWithDex.new(nil)].map do |player|
            $Trainer = player
            pokemon.form = 1
            pokemon.form
        end

        assert_equal [1, 1], forms
    ensure
        $Trainer = nil
    end

    # The fear icon comes after the fainted one, which follows the statuses' own.
    def test_an_afraid_pokemon_shows_the_fear_icon
        pokemon = charmander
        pokemon.becomeAfraid

        assert_equal (GameData::Status::DATA.keys.length / 2) + 1, pokemon.getStatusImageIndex
    end

    # The mini icons have no blank first entry, so each is one lower.
    def test_a_fainted_pokemon_shows_the_fainted_icon_one_lower_when_mini
        pokemon = charmander
        pokemon.hp = 0
        fainted = GameData::Status::DATA.keys.length / 2

        assert_equal [fainted, fainted - 1], [pokemon.getStatusImageIndex, pokemon.getStatusImageIndex(true)]
    end

    def test_extra_moves_and_abilities_are_reported_once_added
        pokemon = charmander
        before = [pokemon.hasExtraMoves?, pokemon.hasExtraAbilities?]
        pokemon.addExtraMove(:EMBER)
        pokemon.addExtraAbility(:BLAZE)

        assert_equal [[false, false], [true, true]], [before, [pokemon.hasExtraMoves?, pokemon.hasExtraAbilities?]]
    end

    def test_taking_a_ribbon_removes_only_that_one
        %i[CHAMPION EFFORT].each_with_index { |id, number| GameData::Ribbon.register({ id: id, id_number: number }) }
        pokemon = charmander
        %i[CHAMPION EFFORT].each { |id| pokemon.giveRibbon(id) }
        pokemon.takeRibbon(:CHAMPION)

        assert_equal [:EFFORT], pokemon.ribbons
    end

    def test_choosing_no_ball_keeps_the_pokemon_in_its_own
        create_item(id: :POKEBALL, name: "Poké Ball")
        pokemon = charmander
        messages = []
        pokemon.stub(:pbMessage, ->(message) { messages.push(message) }) do
            pokemon.stub(:pbChoosePokeball, nil) { pokemon.stub(:pbGet, :NONE) { pokemon.switchBall } }
        end

        assert_equal ["Choose the Poké Ball to put Char into.", "You decide to keep Char in its Poké Ball."], messages
    end

    def test_choosing_another_ball_uses_it_up_and_moves_the_pokemon_into_it
        create_item(id: :POKEBALL, name: "Poké Ball")
        create_item(id: :GREATBALL, name: "Great Ball")
        pokemon = charmander
        pokemon.poke_ball = :POKEBALL
        deleted = []
        pokemon.stub(:pbMessage, nil) do
            pokemon.stub(:pbChoosePokeball, nil) do
                pokemon.stub(:pbGet, :GREATBALL) do
                    pokemon.stub(:pbDeleteItem, ->(item) { deleted.push(item) }) { pokemon.stub(:pbSEPlay, nil) { pokemon.switchBall } }
                end
            end
        end

        assert_equal [:GREATBALL, [:GREATBALL]], [pokemon.poke_ball, deleted]
    end
end
