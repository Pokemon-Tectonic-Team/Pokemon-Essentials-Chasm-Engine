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

    def test_a_desync_log_that_cant_be_written_gives_no_path
        path = Dir.mktmpdir do |dir|
            Dir.chdir(dir) do
                File.write("Analysis", "")
                CableClub.write_desync_log(1, CableClub::DesyncError.new("RNG mismatch"))
            end
        end

        assert_nil path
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
    Trainer = Struct.new(:party, :standby_party) do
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
        def applyBattleMode(_battle); end
        def unadjustLevels(_party, _partnerParty, levels) = @log.push([:unadjust, levels])
    end

    class Scene
        def initialize(log) = @log = log
        def pbEndBattle(result) = @log.push([:end, result])
    end

    # A battle whose start runs outcome.
    class OnlineBattle
        attr_writer :endSpeechesWin, :endSpeeches, :items, :internalBattle

        def initialize(log, outcome, single)
            @log = log
            @outcome = outcome
            @single = single
        end

        def registerRules; end
        def singleBattle? = @single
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
    # The intro's style goes in @intro_styles, and the opponent's previewed and whole teams that
    # the battle was built with in @previewed_team and @opponent_team. Building the battle sets
    # the player's standby party, as the real one does.
    def do_battle(outcome, single: true)
        battle = OnlineBattle.new(@log, lambda {
            [@mine, @theirs].each(&:removeItems)
            outcome.call
        }, single)
        @intro_styles = []
        stubs = {
            :pbNewBattleScene => Scene.new(@log),
            :pbGetTrainerBattleBGM => "bgm",
            :setBattleRule => nil,
            :pbPrepareBattle => nil,
            :pbBattleAnimation => lambda { |_bgm, style, _foes, &block|
                @intro_styles.push(style)
                block.call
            },
            :pbSceneStandby => ->(&block) { block.call },
            :pbMessage => ->(text) { @log.push([:message, text]) },
            :notify_desync => ->(_connection, error) { @log.push([:notified, error.message]) },
            :show_desync_report => ->(path) { @log.push([:report, path]) },
        }
        build = lambda { |*, previewed_opponent_party:, opponent_standby_party:|
            @previewed_team = previewed_opponent_party
            @opponent_team = opponent_standby_party
            $Trainer.standby_party = $Trainer.party
            battle
        }
        run = proc do
            CableClub.do_battle(:connection, 0, Rules.new(@log), [@mine], Partner.new("Win", "Lose"), [@theirs],
                                previewed_opponent_party: %i[previewed], opponent_standby_party: %i[picked benched])
        end
        stubbed = stubs.reduce(run) { |inner, (name, value)| proc { CableClub.stub(name, value, &inner) } }
        PokeBattle_CableClub.stub(:new, build, &stubbed)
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

    def test_the_battle_is_built_with_the_opponents_previewed_and_whole_teams
        do_battle(-> {})

        assert_equal [%i[previewed], %i[picked benched]], [@previewed_team, @opponent_team]
    end

    # Left set, it would be counted for tribes after the player's party is replaced.
    def test_the_players_standby_party_lasts_only_for_the_battle
        during = nil
        do_battle(-> { during = $Trainer.standby_party })

        assert_equal [[@mine], nil], [during, $Trainer.standby_party]
    end

    def test_a_disconnect_clears_the_players_standby_party
        assert_raises(Connection::Disconnected) { do_battle(-> { raise Connection::Disconnected, "server disconnected" }) }
        assert_nil $Trainer.standby_party
    end

    def test_singles_and_doubles_open_with_their_own_intros
        do_battle(-> {})
        single = @intro_styles
        do_battle(-> {}, single: false)

        assert_equal [[1], [3]], [single, @intro_styles]
    end

    def test_a_disconnect_is_raised_once_the_battle_is_saved
        assert_raises(Connection::Disconnected) { do_battle(-> { raise Connection::Disconnected, "server disconnected" }) }
        assert_equal [[:end, 0], *PUT_BACK], @log
    end
end

# Where to connect, and the battle rules' arguments on the wire.
class CableClubServerInfoTest < Minitest::Test
    def teardown
        $Trainer = nil
    end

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
        assert_equal ["example.org", 1234], server_info("; Cable Club\nhost = example.org\nport = 1234\n")
    end

    def test_a_port_out_of_range_is_ignored
        assert_equal CableClub::PORT, server_info("port = 70000\n")[1]
    end

    def test_rule_arguments_arrive_as_they_were_sent
        hinted = CableClub.apply_args_type_hint(3, true, "Uber", :NORMAL, 1.5).flatten.map(&:to_s)

        assert_equal [3, true, "Uber", :NORMAL, 1.5], CableClub.process_args_type_hint(*hinted)
    end

    def test_pokemon_are_ordered_from_each_clients_side
        assert_equal([[0, 1, 2, 3, 4, 5], [1, 0, 3, 2, 5, 4]], [0, 1].map { |id| CableClub.pokemon_order(id) })
    end

    def test_only_the_two_clients_have_an_order
        error = assert_raises(RuntimeError) { CableClub.pokemon_order(2) }

        assert_equal "Unknown client_id: 2", error.message
    end

    def test_the_language_is_the_saves
        $Trainer = Struct.new(:language).new(1)

        assert_equal 1, CableClub.local_language
    end

    def test_with_no_save_the_language_is_the_default
        $Trainer = nil

        assert_equal 2, CableClub.local_language
    end
end

# Sending a ruleset between clients. The server sends its own in the same order.
class CableClubRulesetWireTest < Minitest::Test
    def wire_line(battle_rule)
        writer = RecordWriter.new
        CableClub.write_battle_rule(writer, battle_rule)
        writer.line!.chomp
    end

    def test_a_ruleset_round_trips_between_clients
        rules = PokemonOnlineRules.new
        rules.setTeamPreview(30)
        rules.setNumberRange(2, 4)
        rules.setLevelAdjustment(FixedLevelAdjustment, 70)
        rules.setBattleMode("double")
        rules.addPokemonRule(BannedSpeciesRestriction, :MEWTWO, :MEW)
        rules.addTeamRule(RestrictedLegendsRestriction, 1)
        name, desc, sent = CableClub.parse_battle_rule(RecordParser.new(wire_line(["Cup", "A test ruleset", rules])))

        assert_equal ["Cup", "A test ruleset", 30, 2, 4],
            [name, desc, sent.team_preview, sent.ruleset.minLength, sent.ruleset.maxLength]
        assert_equal rules.rules_hash, sent.rules_hash
    end

    def test_a_ruleset_with_no_rules_round_trips_between_clients
        rules = PokemonOnlineRules.new
        _name, _desc, sent = CableClub.parse_battle_rule(RecordParser.new(wire_line(["Plain", "No rules", rules])))

        assert_equal rules.rules_hash, sent.rules_hash
    end

    def test_a_sent_ruleset_builds_only_rule_classes
        Dir.mktmpdir do |dir|
            path = "#{dir}/made"
            file_clause = [File, *CableClub.apply_args_type_hint(path, "w")]
            rules = PokemonOnlineRules.new
            rules.rules_hash.merge!(level_adjust: file_clause, pokemon: [file_clause], team: [file_clause])
            _name, _desc, sent = CableClub.parse_battle_rule(RecordParser.new(wire_line(["Bad", "x", rules])))

            assert_equal [PokemonOnlineRules.new.rules_hash, false], [sent.rules_hash, File.exist?(path)]
        end
    end
end

# The trade, party and summary screens a session opens, each behind a fade.
class CableClubScreensTest < Minitest::Test
    include RulesHelpers

    # A new Pokédex reads the regional Dexes through $PokemonTemp, which the game loads from a file.
    PokemonTemp = Struct.new(:regionalDexes)

    # Records the calls made to it, answering with the given values.
    class Screen
        def initialize(log, answers = {})
            @log = log
            @answers = answers
        end

        def method_missing(name, *args)
            @log.push([name, *args])
            @answers[name]
        end

        # Not to call, or stub would call it rather than return it.
        def respond_to_missing?(name, _include_private = false) = name != :call
    end

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        create_species(id: :PIDGEY, abilities: [:RUNAWAY], happiness: 0, gender_ratio: :AlwaysMale)
        $PokemonTemp = PokemonTemp.new([])
        $Trainer = Player.new("Luna", :PLAYER)
        $Trainer.party = [make_pokemon(:EEVEE)]
        @log = []
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    def faded = ->(_z, &block) { block.call }

    def run(...) = CableClub.stub(:pbFadeOutIn, faded) { CableClub.stub(:pbFadeOutInWithMusic, faded) { super } }

    # Runs the block with the party scene and screen built over $Trainer's party as screen.
    def with_party_screen(screen, &)
        PokemonParty_Scene.stub(:new, :party_scene) do
            PokemonPartyScreen.stub(:new, ->(scene, party) { @log.push([:screen, scene, party]) && screen }, &)
        end
    end

    def test_a_traded_pokemon_takes_the_place_of_the_one_sent
        mine = $Trainer.party[0]
        theirs = make_pokemon(:PIDGEY)
        PokemonTrade_Scene.stub(:new, Screen.new(@log)) do
            CableClub.do_trade(0, Struct.new(:name).new("Blue"), theirs)
        end

        assert_equal [[:pbStartScreen, mine, theirs, "Luna", "Blue"], [:pbTrade], [:pbEndScreen]], @log
        assert_equal [[theirs], true], [$Trainer.party, $Trainer.owned?(:PIDGEY)]
    end

    def test_the_pokemon_chosen_from_the_party_is_returned_once_it_closes
        screen = Screen.new(@log, pbChoosePokemon: 0)
        chosen = with_party_screen(screen) { CableClub.choose_pokemon }
        expected = [[:screen, :party_scene, $Trainer.party], [:pbStartScene, "Choose a Pokémon.", false],
                    [:pbChoosePokemon], [:pbEndScene]]

        assert_equal [0, expected], [chosen, @log]
    end

    def test_the_team_is_chosen_from_the_party_under_the_ruleset
        screen = Screen.new(@log, pbPokemonMultipleEntryScreenOrder: [0])
        order = with_party_screen(screen) { CableClub.choose_team(:ruleset) }

        assert_equal [[0], [:pbPokemonMultipleEntryScreenOrder, :ruleset]], [order, @log.last]
    end

    def test_a_pokemon_is_checked_alone_in_its_summary
        pkmn = make_pokemon(:PIDGEY)
        PokemonSummary_Scene.stub(:new, :summary_scene) do
            new_screen = ->(scene, **opts) { @log.push([:screen, scene, opts]) && Screen.new(@log) }
            PokemonSummaryScreen.stub(:new, new_screen) { CableClub.check_pokemon(pkmn) }
        end

        assert_equal [[:screen, :summary_scene, { markings: false }], [:pbStartScreen, [pkmn], 0]], @log
    end
end

# Reading the .rules files, such as those in OnlinePresets/.
class CableClubRuleFilesTest < Minitest::Test
    PRESETS = File.expand_path("../../../OnlinePresets", __dir__)

    def run(...) = Dir.mktmpdir { |dir| Dir.chdir(dir) { super } }

    def load_text(text)
        File.write("cup.rules", text)
        CableClub.load_rule_file("cup.rules")
    end

    # @return [Array] the values the block raises RuleFileError for
    def refused(values)
        values.select do |value|
            yield(value)
            false
        rescue CableClub::RuleFileError
            true
        end
    end

    def test_the_singles_preset_reads
        name, desc, rules = CableClub.load_rule_file("#{PRESETS}/singles.rules")
        expected = { battle_mode: nil, pokemon: [[NoLegendaryRestriction]], team: [],
                     level_adjust: [FixedLevelAdjustment, [:int, 70]] }

        assert_equal ["Restricted Singles", "Single battle w/ no legendaries @ Lv 70", 30, [1, 6], expected],
            [name, desc, rules.team_preview, [rules.ruleset.minLength, rules.ruleset.maxLength], rules.rules_hash]
    end

    def test_the_doubles_preset_reads
        name, _desc, rules = CableClub.load_rule_file("#{PRESETS}/doubles.rules")

        assert_equal ["Restricted Doubles", "double", [[RestrictedLegendsRestriction, [:int, 1]]]],
            [name, rules.battle_mode, rules.rules_hash[:team]]
    end

    def test_a_repeated_key_gives_a_rule_per_line
        _name, _desc, rules = load_text(<<~RULE)
            [Light Cup]
            # Both of these apply, and the unknown one is skipped.
            Description = Max level 50

            PartySize = 3,3
            PokemonRules = MaximumLevelRestriction,50
            PokemonRules = NoSuchRestriction
            PokemonRules = BannedSpeciesRestriction,MEWTWO,MEW
        RULE

        assert_equal [MaximumLevelRestriction, BannedSpeciesRestriction], rules.rules_hash[:pokemon].map(&:first)
    end

    def test_a_file_builds_only_rule_classes_of_each_key_s_kind
        File.write("cup.rules", <<~RULE)
            [Bad Cup]
            Description = x
            PartySize = 1,6
            LevelAdjustment = File,"made","w"
            PokemonRules = File,"made","w"
            PokemonRules = SpeciesClause
            TeamRules = File,"made","w"
            TeamRules = NoLegendaryRestriction
        RULE
        unknown = []
        _name, _desc, rules = CableClub.load_rule_file("cup.rules", unknown)

        assert_equal [PokemonOnlineRules.new.rules_hash, %w[File File SpeciesClause File NoLegendaryRestriction], false],
            [rules.rules_hash, unknown, File.exist?("made")]
    end

    def test_a_file_is_read_as_utf_8_with_or_without_a_byte_order_mark
        text = "[Pokémon Cup]\nDescription = x\nPartySize = 3,3\n"

        assert_equal(["Pokémon Cup"] * 2, [text, "\uFEFF#{text}"].map { |contents| load_text(contents).first })
    end

    def test_a_clause_s_arguments_are_read_by_their_look
        assert_equal ["Foo", [-1, 1.5, true, false, "a,b", :MEW]],
            CableClub.parse_rule_clause("Foo, -1, 1.5, true, false, \"a,b\", MEW")
    end

    def test_party_size_is_read_as_min_and_max
        assert_equal([[2, 4], [0, 6]], [" 2 , 4 ", "0,6"].map { |value| CableClub.parse_party_size(value) })
    end

    def test_invalid_party_sizes_are_refused
        sizes = ["3", "a,3", "-1,3", "5,3", "0,0", "1,7", "1,2,3", "٣,٣", ""]

        assert_equal(sizes, refused(sizes) { |size| CableClub.parse_party_size(size) })
    end

    def test_malformed_files_are_refused
        valid = "[Cup]\nDescription = x\nPartySize = 3,3\n"
        texts = ["Description = x\nPartySize = 3,3\n", "#{valid}[Heavy Cup]\n", "[Cup]\nPartySize = 3,3\n",
                 "[Cup]\nDescription = x\n", "#{valid}PokemonRules\n", "#{valid}PokemonRules = ,50\n"]

        assert_equal(texts, refused(texts) { |text| load_text(text) })
    end

    def test_a_refused_file_says_why
        error = assert_raises(CableClub::RuleFileError) { load_text("[Cup]\nDescription = x\nPartySize = 3\n") }

        assert_includes error.message, "invalid PartySize \"3\""
    end

    def test_name_and_description_escapes_are_read
        name, desc, _rules = load_text("[A \\\\ B]\nDescription = say \\\"hi\\\"\nPartySize = 1,6\n")

        assert_equal ["A \\ B", "say \"hi\""], [name, desc]
    end

    def test_unknown_or_dangling_escapes_are_refused
        texts = ["a\\n", "a\\", "\\x"]

        assert_equal(texts, refused(texts) { |text| CableClub.unescape_rule_text(text) })
    end

    def test_an_escaped_quote_does_not_end_a_quoted_field
        assert_equal [["Foo", "\"a\\\",b\"", "C"], "a\",b"],
            [CableClub.split_rule_fields("Foo,\"a\\\",b\",C"), CableClub.infer_rule_arg("\"a\\\",b\"")]
    end

    def test_an_unterminated_quote_is_refused
        fields = ["Foo,\"a,b", "Foo,\"a\\\""]

        assert_equal(fields, refused(fields) { |text| CableClub.split_rule_fields(text) })
    end

    def test_loading_the_local_presets_skips_and_reports_bad_files
        Dir.mkdir(CableClub::FOLDER_FOR_BATTLE_PRESETS)
        File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/good.rules", "[Good]\nDescription = x\nPartySize = 1,6\n")
        File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/bad.rules", "[Bad]\nDescription = x\nPartySize = 9,9\n")
        echoed = []
        errors = []
        rules = CableClub.stub(:echoln, ->(text) { echoed.push(text) }) { CableClub.load_local_rules(errors) }

        assert_equal([[["Good", "good.rules"]], ["bad.rules"], 1], [rules.map { |rule| [rule[0], rule[3]] }, errors, echoed.length])
        assert_match(/bad\.rules.*invalid PartySize/, echoed.first)
    end

    def test_loading_the_local_presets_names_each_file_s_unknown_rules
        Dir.mkdir(CableClub::FOLDER_FOR_BATTLE_PRESETS)
        File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/known.rules", "[Known]\nDescription = x\nPartySize = 1,6\n")
        File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/new.rules", <<~RULE)
            [New]
            Description = x
            PartySize = 1,6
            LevelAdjustment = NoSuchAdjustment,50
            PokemonRules = NoSuchRestriction
            PokemonRules = MaximumLevelRestriction,50
            TeamRules = NoSuchRestriction
            TeamRules = NoSuchTeamRule
        RULE
        unknown = {}
        rules = CableClub.load_local_rules([], unknown)

        assert_equal [["Known", "New"], { "new.rules" => ["NoSuchAdjustment", "NoSuchRestriction", "NoSuchTeamRule"] }],
            [rules.map(&:first).sort, unknown]
    end

    def test_with_no_presets_folder_there_are_no_local_presets
        assert_empty CableClub.load_local_rules
    end
end

# Writing the .rules files, checked against the reader where a value round-trips.
class CableClubRuleFileWritingTest < Minitest::Test
    def run(...) = Dir.mktmpdir { |dir| Dir.chdir(dir) { super } }

    def rules_of(min, max) = PokemonOnlineRules.new.setNumberRange(min, max)

    def written(name, desc, rules) = File.read(CableClub.write_rule_file_to_path("cup.rules", [name, desc, rules]))

    def written_and_loaded(name, desc, rules)
        CableClub.load_rule_file(CableClub.write_rule_file_to_path("cup.rules", [name, desc, rules]))
    end

    def test_a_clause_s_arguments_are_written_by_type
        assert_equal "NoLegendaryRestriction,70,1.5,true,false,MEWTWO,\"some text\"",
            CableClub.format_rule_clause(NoLegendaryRestriction, 70, 1.5, true, false, :MEWTWO, "some text")
    end

    def test_an_argument_of_another_type_cannot_be_written
        assert_raises(CableClub::RuleFileError) { CableClub.format_rule_arg(nil) }
    end

    def test_a_string_argument_s_quotes_and_backslashes_round_trip
        line = CableClub.format_rule_clause(NoLegendaryRestriction, "a\"b\\c,d")

        assert_equal "NoLegendaryRestriction,\"a\\\"b\\\\c,d\"", line
        assert_equal ["NoLegendaryRestriction", ["a\"b\\c,d"]], CableClub.parse_rule_clause(line)
    end

    def test_a_name_and_description_s_quotes_and_backslashes_round_trip
        texts = ["Cup \\ \"One\"", "C:\\ say \"hi\""]

        assert_equal texts, written_and_loaded(*texts, rules_of(1, 6)).first(2)
    end

    def test_a_line_break_is_refused_and_leaves_the_existing_file_alone
        File.write("cup.rules", "original")

        ["two\nlines", "two\rlines"].each do |desc|
            assert_raises(CableClub::RuleFileError) { written("Cup", desc, rules_of(1, 6)) }
        end

        assert_equal "original", File.read("cup.rules")
    end

    def test_writing_creates_the_presets_folder_and_reuses_it
        %w[a.rules b.rules].each { |filename| CableClub.write_rule_file(filename, ["Cup", "x", rules_of(1, 6)]) }

        assert_equal %w[a.rules b.rules], Dir.children(CableClub::FOLDER_FOR_BATTLE_PRESETS).sort
    end

    def test_a_full_ruleset_round_trips
        rules = rules_of(2, 4).setTeamPreview(30).setBattleMode("double").setLevelAdjustment(FixedLevelAdjustment, 70)
        rules.addPokemonRule(HeightRestriction, 1.5).addPokemonRule(BannedSpeciesRestriction, :MEWTWO, :MEW)
        rules.addTeamRule(SpeciesClause).addTeamRule(TotalLevelRestriction, 200)
        name, desc, loaded = written_and_loaded("Cup", "A test ruleset", rules)

        assert_equal ["Cup", "A test ruleset", 30, 2, 4],
            [name, desc, loaded.team_preview, loaded.ruleset.minLength, loaded.ruleset.maxLength]
        assert_equal rules.rules_hash, loaded.rules_hash
    end

    def test_unset_parts_are_left_out
        assert_equal "[Plain]\nDescription = x\nPartySize = 1,1\n", written("Plain", "x", rules_of(1, 1))
    end
end
