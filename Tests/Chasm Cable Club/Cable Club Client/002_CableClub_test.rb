require "tmpdir"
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

# Telling the other client about a desync, logging it, and asking the player to report it.
class CableClubDesyncReportTest < Minitest::Test
    # Sends nothing: the server has gone.
    class GoneConnection
        def send = raise(Connection::Disconnected, "server disconnected")
    end

    # The relay server's side of the connection: what the other client sent, in one recv.
    class PeerSocket
        def initialize(*lines) = @data = lines.map { |line| "#{line}\n" }.join
        def nread = @data.bytesize
        def recv(_max) = @data.slice!(0..)
    end

    def test_a_failed_desync_notice_is_only_warned_about
        warnings = []
        CableClub.stub(:echoln, ->(text) { warnings.push(text) }) do
            CableClub.notify_desync(GoneConnection.new, CableClub::DesyncError.new("RNG mismatch"))
        end

        assert_equal ["WARNING: Couldn't tell the other client about the desync (server disconnected)"], warnings
    end

    # The other client's record from before its resync is dropped, fields and all.
    def test_only_the_other_clients_resync_ends_the_wait
        connection = Connection.new(PeerSocket.new("ok,1,2", "resync"))

        assert_equal [false, true], [CableClub.read_resync(connection), CableClub.read_resync(connection)]
    end

    def test_a_desync_log_names_the_client_the_error_and_where_it_happened
        error = CableClub::DesyncError.new("RNG mismatch")
        error.set_backtrace(["002_CableClub.rb:1"])
        lines = Dir.mktmpdir do |dir|
            Dir.chdir(dir) { File.readlines(CableClub.write_desync_log(1, error), chomp: true) }
        end

        assert_equal ["Client ID: 1", "Error: RNG mismatch"], lines[2..3]
        assert_equal ["Backtrace:", "  002_CableClub.rb:1"], lines[-2..]
    end

    # @return [Array<String>] the messages the report shows
    def report(log_path)
        messages = []
        CableClub.stub(:pbMessage, ->(text) { messages.push(text) }) { CableClub.show_desync_report(log_path) }
        messages
    end

    def test_a_report_points_to_the_saved_log
        assert_equal "A log of the issue has been saved to:\nAnalysis/log.txt", report("Analysis/log.txt")[1]
    end

    def test_a_report_without_a_log_warns_that_it_will_be_hard_to_help
        assert report(nil).last.start_with?("Unfortunately, a log of the error could not be saved.")
    end
end

# do_battle: an online battle from its intro until both parties are put back, however it ends.
class CableClubDoBattleTest < Minitest::Test
    include RulesHelpers

    Partner = Struct.new(:win_text, :lose_text)
    Trainer = Struct.new(:party) do
        def heal_party = party.each(&:heal)
    end
    # $PokemonTemp: the battle's rules, and the levels the start of a battle records.
    BattleTemp = Struct.new(:cleared, :evolutionLevels) do
        def clearBattleRules = self.cleared = true
    end

    # The level changes the rules make and undo.
    class Rules
        def initialize(log) = @log = log
        def adjustLevels(_party, _partnerParty) = :old_levels
        def applyBattleRules(_battle); end
        def unadjustLevels(_party, _partnerParty, levels) = @log.push([:unadjust, levels])
    end

    class Scene
        def initialize(log) = @log = log
        def pbEndBattle(result) = @log.push([:end, result])
    end

    # A battle whose start runs outcome.
    class OnlineBattle
        attr_writer :endSpeechesWin, :endSpeeches, :items, :internalBattle

        def initialize(log, outcome)
            @log = log
            @outcome = outcome
        end

        def registerRules; end
        def singleBattle? = true
        def pbStartBattle = @outcome.call
        def pbDumpDesyncLog(_error) = "Analysis/desync.txt"
        def saveBattle(name) = @log.push([:saved, name])
    end

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_item(id: :LEFTOVERS)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        @log = []
        @mine = make_pokemon(:EEVEE, item: :LEFTOVERS)
        @theirs = make_pokemon(:EEVEE, item: :LEFTOVERS)
        $Trainer = $player = Trainer.new([@mine])
        $PokemonTemp = BattleTemp.new(false)
    end

    def teardown
        $Trainer = $player = $PokemonTemp = nil
    end

    # Runs do_battle over a battle whose start, after taking both Pokémon's items, runs outcome.
    def do_battle(outcome)
        battle = OnlineBattle.new(@log, lambda {
            [@mine, @theirs].each(&:removeItems)
            outcome.call
        })
        stubs = {
            :pbNewBattleScene => Scene.new(@log),
            :pbGetTrainerBattleBGM => "bgm",
            :setBattleRule => nil,
            :pbPrepareBattle => nil,
            :pbBattleAnimation => ->(_bgm, _style, _foes, &block) { block.call },
            :pbSceneStandby => ->(&block) { block.call },
            :pbMessage => ->(text) { @log.push([:message, text]) },
            :notify_desync => ->(_connection, error) { @log.push([:notified, error.message]) },
            :show_desync_report => ->(path) { @log.push([:report, path]) },
        }
        run = proc { CableClub.do_battle(:connection, 0, Rules.new(@log), [@mine], Partner.new("Win", "Lose"), [@theirs]) }
        stubbed = stubs.reduce(run) { |inner, (name, value)| proc { CableClub.stub(name, value, &inner) } }
        PokeBattle_CableClub.stub(:new, battle, &stubbed)
    end

    PUT_BACK = [[:unadjust, :old_levels], [:saved, "Last online battle"]].freeze

    def test_a_finished_battle_puts_both_parties_back_and_is_saved
        desynced = do_battle(-> {})

        assert_equal [false, PUT_BACK], [desynced, @log]
        assert_equal [[:LEFTOVERS], [:LEFTOVERS]], [@mine.items, @theirs.items]
    end

    # Ends like an aborted battle, so the session stays open for a rematch.
    def test_a_desync_is_told_to_the_other_client_and_reported_before_the_battle_ends
        desynced = do_battle(-> { raise CableClub::DesyncError, "RNG mismatch" })
        expected = [[:notified, "RNG mismatch"],
                    [:message, "I'm sorry, the connection with the other trainer became out of sync, so the battle has been ended early."],
                    [:report, "Analysis/desync.txt"], [:end, 0], *PUT_BACK]

        assert_equal [true, expected], [desynced, @log]
    end

    def test_a_disconnect_is_raised_once_the_battle_is_saved
        assert_raises(Connection::Disconnected) { do_battle(-> { raise Connection::Disconnected, "server disconnected" }) }
        assert_equal [[:end, 0], *PUT_BACK], @log
    end
end

# Where to connect, and the battle rules' arguments on the wire.
class CableClubServerInfoTest < Minitest::Test
    # @return [Array] the host and port read with serverinfo.ini holding text
    def server_info(text)
        Dir.mktmpdir do |dir|
            Dir.chdir(dir) do
                File.write("serverinfo.ini", text)
                CableClub.get_server_info
            end
        end
    end

    def test_the_server_info_file_sets_the_host_and_port
        assert_equal ["example.org", 1234], server_info("host = example.org\nport = 1234\n")
    end

    def test_a_port_out_of_range_is_ignored
        assert_equal CableClub::PORT, server_info("port = 70000\n")[1]
    end

    def test_rule_arguments_arrive_as_they_were_sent
        hinted = CableClub.apply_args_type_hint(3, true, "Uber", :NORMAL, 1.5).flatten.map(&:to_s)

        assert_equal [3, true, "Uber", :NORMAL], CableClub.process_args_type_hint(*hinted)
    end

    def test_pokemon_are_ordered_from_each_clients_side
        assert_equal([[0, 1, 2, 3, 4, 5], [1, 0, 3, 2, 5, 4]], [0, 1].map { |id| CableClub.pokemon_order(id) })
    end

    def test_with_no_save_the_language_is_the_default
        $Trainer = nil

        assert_equal 2, CableClub.local_language
    end
end
