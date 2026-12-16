require_relative "../../support/test_helper"

# write_pkmn and parse_pkmn: a Pokémon on the wire, as the relay server passes it between clients.
class CableClubPokemonTest < Minitest::Test
    include RulesHelpers

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_ability(id: :ADAPTABILITY)
        create_item(id: :LEFTOVERS)
        create_move(id: :TACKLE, total_pp: 35)
        create_move(id: :GROWL, total_pp: 40)
        # Always female, so its gender is read without a gender ratio record.
        create_species(id: :EEVEE, abilities: [:RUNAWAY, :ADAPTABILITY], happiness: 0, gender_ratio: :AlwaysFemale,
            base_stats: { HP: 55, ATTACK: 55, DEFENSE: 50, SPECIAL_ATTACK: 45, SPECIAL_DEFENSE: 65, SPEED: 55 })
    end

    def eevee(name: +"Vee", owner_name: "Luna")
        pokemon = make_pokemon(:EEVEE, name: name, level: 25, item: :LEFTOVERS, moves: %i[TACKLE GROWL])
        pokemon.personalID = 0x1234
        pokemon.owner = Pokemon::Owner.new(555, owner_name, 1, 2)
        pokemon.shiny = false
        pokemon.ability_index = 1
        pokemon.add_first_move(:TACKLE)
        { HP: 1, ATTACK: 2, DEFENSE: 3, SPECIAL_ATTACK: 4, SPECIAL_DEFENSE: 5, SPEED: 6 }.each { |stat, value| pokemon.ev[stat] = value }
        pokemon.cool = 3
        pokemon
    end

    def wire_line(pokemon)
        writer = RecordWriter.new
        CableClub.write_pkmn(writer, pokemon)
        writer.line!.chomp
    end

    def sent_and_parsed(pokemon) = CableClub.parse_pkmn(RecordParser.new(wire_line(pokemon)))

    # The wire format, field by field. The relay server reads the same fields in this order.
    def test_a_pokemon_is_written_in_the_wire_order
        pokemon = eevee
        expected = [
            "EEVEE", "25", "4660",            # species, level, personalID
            "555", "Luna", "1",               # owner id, name, gender
            pokemon.exp.to_s, "0",            # exp, form
            "LEFTOVERS", "", "NORMAL",        # both item slots, itemTypeChosen
            "2", "TACKLE", "GROWL",           # moves: count, then ids
            "1", "TACKLE",                    # first moves: count, then ids
            "1", "false", "ADAPTABILITY", "1", # gender, shiny, ability, ability index
            pokemon.nature_id.to_s, "",       # nature, nature for stats
            "1", "2", "3", "4", "5", "6",     # style values
            "0", "Vee", "POKEBALL", "0",      # happiness, name, ball, steps to hatch
            "0", "0", "", "25", "0",          # obtain method, map, text, level, hatched map
            "3", "0", "0", "0", "0", "0",     # contest stats
            "false",                          # fused
        ]

        assert_equal expected, wire_line(pokemon).split(",", -1)
    end

    # Writing what was parsed gives the same line, so a parse loses nothing the wire carries.
    def test_a_parsed_pokemon_writes_the_same_line
        line = wire_line(eevee)

        assert_equal line, wire_line(CableClub.parse_pkmn(RecordParser.new(line)))
    end

    def test_a_parsed_pokemon_keeps_its_identity
        parsed = sent_and_parsed(eevee)

        assert_attributes({ species: :EEVEE, level: 25, personalID: 0x1234, name: "Vee", items: [:LEFTOVERS],
                            ability_id: :ADAPTABILITY, first_moves: [:TACKLE], cool: 3, shiny?: false, }, parsed)
    end

    def test_a_parsed_pokemon_keeps_its_owner
        owner = sent_and_parsed(eevee).owner

        assert_attributes({ id: 555, name: "Luna", gender: 1 }, owner)
    end

    def test_a_parsed_pokemon_keeps_its_moves
        assert_equal %i[TACKLE GROWL], sent_and_parsed(eevee).moves.map(&:id)
    end

    # Current PP isn't sent, so each move arrives with full PP.
    def test_a_parsed_pokemon_has_full_pp
        pokemon = eevee
        pokemon.moves[1].pp = 2

        assert_equal([[35, 35], [40, 40]], sent_and_parsed(pokemon).moves.map { |move| [move.pp, move.total_pp] })
    end

    # HP isn't sent. Pokemon.new starts at full HP, and calc_stats keeps the missing HP, none.
    def test_a_parsed_pokemon_has_full_hp
        pokemon = eevee
        pokemon.hp = 10
        parsed = sent_and_parsed(pokemon)

        assert_equal parsed.totalhp, parsed.hp
    end

    # parse_pkmn runs calc_stats last, so the stats follow the style values sent.
    def test_a_parsed_pokemons_stats_follow_its_style_values
        pokemon = eevee
        pokemon.calc_stats
        parsed = sent_and_parsed(pokemon)

        assert_equal [pokemon.totalhp, pokemon.attack, pokemon.speed], [parsed.totalhp, parsed.attack, parsed.speed]
    end

    def test_a_parsed_pokemon_keeps_its_style_values
        parsed = sent_and_parsed(eevee)

        assert_equal({ HP: 1, ATTACK: 2, DEFENSE: 3, SPECIAL_ATTACK: 4, SPECIAL_DEFENSE: 5, SPEED: 6 }, parsed.ev)
    end

    # A name holding a comma or backslash would break the line, so a stand-in is sent.
    def test_unsafe_names_are_sent_as_stand_ins
        parsed = sent_and_parsed(eevee(name: +"V,ee", owner_name: "Lu\\na"))

        assert_equal ["Eevee", "Val"], [parsed.name, parsed.owner.name]
    end

    # The ability sent is dropped for the one its index gives.
    def test_a_parsed_pokemons_ability_follows_its_index
        pokemon = eevee
        pokemon.ability = :RUNAWAY

        assert_equal :ADAPTABILITY, sent_and_parsed(pokemon).ability_id
    end

    # The species name is sent for a Pokémon with no nickname, and arrives as no nickname.
    def test_a_pokemon_with_no_nickname_arrives_with_none
        refute_predicate sent_and_parsed(eevee(name: nil)), :nicknamed?
    end

    def test_a_fused_pokemons_stats_are_worked_out
        pokemon = eevee
        pokemon.fused = eevee(name: +"Fuse")
        pokemon.fused.calc_stats

        assert_equal pokemon.fused.attack, sent_and_parsed(pokemon).fused.attack
    end

    def test_a_fused_pokemon_is_sent_with_its_fusion
        pokemon = eevee
        pokemon.fused = eevee(name: +"Fuse")

        assert_equal "Fuse", sent_and_parsed(pokemon).fused.name
    end

    def test_a_party_is_sent_as_a_count_and_each_pokemon
        writer = RecordWriter.new
        writer.int(2)
        [eevee(name: +"One"), eevee(name: +"Two")].each { |pokemon| CableClub.write_pkmn(writer, pokemon) }
        party = CableClub.parse_party(RecordParser.new(writer.line!.chomp))

        assert_equal %w[One Two], party.map(&:name)
    end
end
