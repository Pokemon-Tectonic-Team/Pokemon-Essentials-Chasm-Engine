require "tmpdir"
require_relative "../../support/test_helper"

# Recovering from a desync: each client goes back to the activity menu once, after the
# other client has recovered too.
class CableClubScreenResyncTest < Minitest::Test
    # The relay server's side of the connection: what the other client sent, in one recv,
    # and each line this client writes.
    class PeerSocket
        attr_reader :written

        def initialize(*lines)
            @data = lines.map { |line| "#{line}\n" }.join
            @written = []
        end

        def nread = @data.bytesize
        def recv(_max) = @data.slice!(0..)
        def wait_writable = self
        def write_nonblock(line) = @written.push(line.chomp)
    end

    # Draws nothing.
    class QuietScene
        def change_state(_text = nil); end
        def pbUpdate; end
        def pbDisplayDots(_text); end
    end

    # A screen already connected to a partner, which records the activity menu it goes to.
    class ConnectedScreen < CableClubScreen
        attr_reader :menus

        def initialize(client_id) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @scene = QuietScene.new
            @client_id = client_id
            @partner_name = "Val"
            @menus = []
        end

        def choose_activity(_connection) = @menus.push(:choose_activity)
        def await_choose_activity(_connection) = @menus.push(:await_choose_activity)
    end

    def run(...)
        @reports = []
        CableClub.stub(:write_desync_log, nil) do
            CableClub.stub(:show_desync_report, ->(path) { @reports.push(path) }) { super }
        end
    end

    # `cancelled` answers update, which is true once the player presses B and confirms
    # "Disconnect?".
    def recover(screen, connection, error, cancelled: false)
        screen.stub(:update, cancelled) do
            screen.stub(:pbMessage, nil) { screen.pbRecoverFromDesync(connection, error) }
        end
    end

    # The other client sent its own :desync, and a record from before it detected the desync.
    def test_a_desync_both_clients_detected_is_recovered_from_once
        socket = PeerSocket.new("ok", "desync,Unknown message: battle", "resync")
        screen = ConnectedScreen.new(1)
        recover(screen, Connection.new(socket), CableClub::DesyncError.new("Unknown message: ok"))

        assert_equal [["desync,Unknown message: ok", "resync"], [nil], [:await_choose_activity]],
            [socket.written, @reports, screen.menus]
    end

    def test_a_desync_the_other_client_reported_is_not_sent_back
        socket = PeerSocket.new("resync")
        screen = ConnectedScreen.new(0)
        error = CableClub::DesyncError.new("The other trainer's game desynced: RNG call count mismatch")
        error.remote = true
        recover(screen, Connection.new(socket), error)

        assert_equal [["resync"], [:choose_activity]], [socket.written, screen.menus]
    end

    def test_cancelling_the_wait_for_the_other_client_shows_no_menu
        screen = ConnectedScreen.new(0)
        recover(screen, Connection.new(PeerSocket.new), CableClub::DesyncError.new("Unknown message: ok"), cancelled: true)

        assert_empty screen.menus
    end
end

# The activity menu client 0 chooses from.
class CableClubActivityMenuTest < Minitest::Test
    # A screen with only a scene, which draws nothing.
    class MenuScreen < CableClubScreen
        def initialize # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
            @scene = CableClubScreenResyncTest::QuietScene.new
        end
    end

    # The player cancels the menu, declines "Disconnect?" with B and, still holding it,
    # picks Battle. update asks whenever B is held, as it does after declining.
    def test_declining_to_disconnect_asks_once
        screen = MenuScreen.new
        answers = [-1, 0]
        prompts = []
        decline = lambda { |text|
            prompts.push(text)
            false
        }
        screen.stub(:pbShowCommands, ->(*) { answers.shift }) do
            screen.stub(:pbConfirmSerious, decline) do
                screen.stub(:update, -> { screen.pbConfirmSerious("Disconnect?") }) do
                    screen.stub(:choose_battle_settings, nil) { screen.choose_activity(nil) }
                end
            end
        end

        assert_equal ["Disconnect?"], prompts
    end

    def test_cancelling_the_menu_and_confirming_disconnects
        screen = MenuScreen.new
        socket = CableClubScreenResyncTest::PeerSocket.new
        screen.stub(:pbShowCommands, ->(*) { -1 }) do
            screen.stub(:pbConfirmSerious, true) { screen.choose_activity(Connection.new(socket)) }
        end

        assert_empty socket.written
    end
end

# Holding B while waiting asks before giving up, in words for what is being waited on.
class CableClubScreenUpdateTest < Minitest::Test
    def test_each_state_asks_in_its_own_words
        screen = CableClubActivityMenuTest::MenuScreen.new
        asked = []
        Input.stub(:press?, true) do
            screen.stub(:pbConfirmSerious, ->(text) { asked.push(text) && false }) do
                %i[await_server await_partner choose_activity].each do |state|
                    screen.change_state(state)
                    screen.update
                end
            end
        end

        assert_equal ["Abort connection?", "Abort search?", "Disconnect?"], asked
    end
end

# The fakes the tests of a session's states share.
module CableClubSessionFakes
    # Records what it shows, and answers each menu with the next of the given answers.
    class ScriptedScene < CableClubScreenResyncTest::QuietScene
        attr_reader :shown, :prompts, :dots, :settings_offered

        def initialize(*answers, battle_settings: nil)
            super()
            @answers = answers
            @battle_settings = battle_settings
            @shown = []
            @prompts = []
            @dots = []
        end

        def pbDisplay(text) = @shown.push(text)
        def pbDisplayDots(text) = @dots.push(text)
        def pbHideMessageBox; end

        def pbShowCommands(text, _commands, _cancel)
            raise "No answer left for #{text.inspect}" if @answers.empty?

            @prompts.push(text)
            @answers.shift
        end

        def pbSelectBattleSettings(*offered)
            @settings_offered = offered
            @battle_settings
        end
    end

    # A screen connected to Val, with the given session state, which records the activity
    # menu it returns to rather than showing it. Gives up if it waits long on Val.
    class HubScreen < CableClubScreen
        attr_reader :menus

        def initialize(scene, client_id: 0, **state)
            super(scene)
            @client_id = client_id
            @partner_name = "Val"
            @partner_trainertype = :PLAYER
            @partner_win_text = 0
            @partner_lose_text = 0
            state.each { |name, value| instance_variable_set(:"@#{name}", value) }
            @menus = []
            @frames = 0
        end

        def choose_activity(_connection) = @menus.push(:choose_activity)
        def await_choose_activity(_connection) = @menus.push(:await_choose_activity)

        def update
            raise "Still waiting after 100 frames" if (@frames += 1) > 100

            false
        end
    end

    # A connection to Val, who has sent the given lines. What this client sends is in
    # @socket.written.
    def connection(*lines)
        @socket = CableClubScreenResyncTest::PeerSocket.new(*lines)
        Connection.new(@socket)
    end

    # Runs the given method as CableClubScreen defines it, for a method HubScreen replaces.
    def real(screen, name, *args) = CableClubScreen.instance_method(name).bind_call(screen, *args)

    # Runs the block with pbRecoverFromDesync recording each desync's message in @recovered.
    def recording_desyncs(screen, &)
        @recovered = []
        screen.stub(:pbRecoverFromDesync, ->(_connection, error) { @recovered.push(error.message) }, &)
    end

    # A new Pokédex reads the regional Dexes through $PokemonTemp, which the game loads from a file.
    PokemonTemp = Struct.new(:regionalDexes)

    # Sets up $Trainer with one Eevee, and a Pidgey to offer it. The test clears $Trainer and
    # $PokemonTemp in teardown.
    def setup_party
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        create_species(id: :PIDGEY, abilities: [:RUNAWAY], happiness: 0)
        $PokemonTemp = PokemonTemp.new([])
        $Trainer = Player.new("Luna", :PLAYER)
        $Trainer.party = [make_pokemon(:EEVEE)]
        @pidgey = make_pokemon(:PIDGEY)
    end
end

# The battle presets read from LocalPresets.
class CableClubLocalPresetsTest < Minitest::Test
    include CableClubSessionFakes

    DOUBLES = <<~RULES.freeze
        Restricted Doubles
        Double battle at Lv 70
        30
        2,6
        FixedLevelAdjustment;int;70
        1
        DoubleBattle
        1
        NonEggRestriction
        0
        0
    RULES

    def run(...) = Dir.mktmpdir { |dir| Dir.chdir(dir) { super } }

    def write_preset(filename, text)
        FileUtils.mkdir_p(CableClub::FOLDER_FOR_BATTLE_PRESETS)
        File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/#{filename}", text)
    end

    def test_a_preset_is_read_into_a_named_ruleset
        write_preset("doubles.rules", DOUBLES)
        name, desc, rules = HubScreen.new(ScriptedScene.new).load_local_rule("doubles.rules")
        expected = { battle: [[DoubleBattle]], pokemon: [[NonEggRestriction]], subset: [], team: [],
                     level_adjust: [FixedLevelAdjustment, [:int, 70]] }

        assert_equal ["Restricted Doubles", "Double battle at Lv 70", 30, [2, 6], expected],
            [name, desc, rules.team_preview, [rules.ruleset.minLength, rules.ruleset.maxLength], rules.rules_hash]
    end

    # A comma would split the name or description when the preset is sent.
    def test_a_preset_with_a_comma_in_its_name_or_description_is_not_read
        write_preset("name.rules", "Doubles, restricted\nTwo at once\n")
        write_preset("desc.rules", "Doubles\nTwo, at once\n")
        screen = HubScreen.new(ScriptedScene.new)

        assert_equal [nil, nil], [screen.load_local_rule("name.rules"), screen.load_local_rule("desc.rules")]
    end

    def test_the_presets_read_are_offered_when_choosing_a_battle
        write_preset("doubles.rules", DOUBLES)
        write_preset("broken.rules", "Doubles, restricted\n")
        scene = ScriptedScene.new
        screen = HubScreen.new(scene)
        screen.choose_battle_settings(nil)

        assert_equal [["Restricted Doubles"], [:choose_activity]], [scene.settings_offered[1].map(&:first), screen.menus]
    end
end

# Connecting to the server and finding the partner.
class CableClubConnectingTest < Minitest::Test
    include RulesHelpers
    include CableClubSessionFakes

    PokemonGlobal = Struct.new(:last_partner_id)

    def setup
        setup_party
        $PokemonGlobal = PokemonGlobal.new
        @scene = ScriptedScene.new
        @screen = HubScreen.new(@scene)
        @messages = []
    end

    def teardown
        $Trainer = $PokemonTemp = $PokemonGlobal = nil
    end

    # Enters partner ID 54321 and connects with connect, a lambda given the ID.
    def attempt(connect)
        @screen.stub(:pbEnterText, "54321") do
            @screen.stub(:pbMessage, ->(text) { @messages.push(text) }) do
                @screen.stub(:pbConnectServer, connect) { @screen.pbAttemptConnection }
            end
        end
    end

    def test_leaving_once_done_thanks_the_player
        left = attempt(->(_partner_id) {})

        assert_equal [true, ["Thank you for using the Cable Club. We hope to see you again soon."], "54321"],
            [left, @scene.shown, $PokemonGlobal.last_partner_id]
    end

    def test_a_party_the_server_refuses_is_shown_with_its_issues
        refused = ->(_partner_id) { raise Connection::Disconnected, "invalid party\nEevee is banned\nLevel too high" }
        left = attempt(refused)

        assert_equal [false, ["I'm sorry, your party contains Pokémon not allowed in the Cable Club."],
                      ["Issues:\n- Eevee is banned\n- Level too high"]], [left, @scene.shown, @messages]
    end

    def test_a_party_refused_with_no_issues_given_lists_none
        attempt(->(_partner_id) { raise Connection::Disconnected, "invalid party" })

        assert_empty @messages
    end

    def test_a_desync_with_no_state_to_recover_ends_the_session_with_a_report
        reports = []
        desynced = ->(_partner_id) { raise CableClub::DesyncError, "Unknown message: ok" }
        left = CableClub.stub(:write_desync_log, "desync.txt") do
            CableClub.stub(:show_desync_report, ->(path) { reports.push(path) }) { attempt(desynced) }
        end

        assert_equal [false, ["desync.txt"], 1], [left, reports, @messages.length]
    end

    def test_a_desync_while_connecting_is_told_to_the_partner_before_leaving
        opened = nil
        socket = CableClubScreenResyncTest::PeerSocket.new
        open = lambda { |host, port, &block|
            opened = [host, port]
            block.call(Connection.new(socket))
        }
        CableClub.stub(:get_server_info, ["host", 9999]) do
            Connection.stub(:open, open) do
                @screen.stub(:await_server, ->(*) { raise CableClub::DesyncError, "Unknown message: ok" }) do
                    assert_raises(CableClub::DesyncError) { @screen.pbConnectServer("54321") }
                end
            end
        end

        assert_equal [["host", 9999], ["desync,Unknown message: ok"]], [opened, socket.written]
    end

    def test_the_party_is_sent_then_the_partner_is_met
        connection = connection("found,1,Val,PLAYER,2,3,0,0")
        CableClub.stub(:write_pkmn, ->(writer, pkmn) { writer.str(pkmn.name) }) { @screen.await_server(connection, "54321") }
        find = "find,#{Settings::GAME_VERSION},54321,Luna,#{$Trainer.id},PLAYER,0,0,1,#{$Trainer.party[0].name}"

        assert_equal [[find], ["Val connected!"], [:await_choose_activity]], [@socket.written, @scene.shown, @screen.menus]
    end

    def test_anything_but_a_partner_found_while_searching_is_a_desync
        error = assert_raises(CableClub::DesyncError) { @screen.await_partner(connection("ok")) }

        assert_equal "Unknown message: ok", error.message
    end
end

# Offering and answering an activity, and choosing a battle's rules.
class CableClubActivityTest < Minitest::Test
    include CableClubSessionFakes

    DOUBLES_RECORD = "Doubles,Two at once,0,2,6,,0,0,0,0".freeze

    def test_the_partner_accepting_starts_the_activity
        screen = HubScreen.new(ScriptedScene.new)
        started = []
        screen.stub(:battle_check_team_preview, ->(_connection) { started.push(:battle) }) do
            screen.await_accept_activity(connection("ok"), :battle, :battle_check_team_preview)
        end

        assert_equal [:battle], started
    end

    def test_anything_but_an_answer_to_an_offer_is_a_desync
        screen = HubScreen.new(ScriptedScene.new)
        recording_desyncs(screen) { screen.await_accept_activity(connection("trade"), :battle, :battle_check_team_preview) }

        assert_equal ["Unknown message: trade"], @recovered
    end

    def test_a_battle_offer_shows_its_ruleset_and_can_be_declined
        scene = ScriptedScene.new(0, 2)
        screen = HubScreen.new(scene)
        real(screen, :await_choose_activity, connection("battle,1,#{DOUBLES_RECORD}"))

        assert_equal [["Val wants to battle!\nLocal Ruleset: Doubles"] * 2, ["Two at once"], ["cancel"], [:await_choose_activity]],
            [scene.prompts, scene.shown, @socket.written, screen.menus]
    end

    def test_anything_but_an_offer_while_waiting_for_one_is_a_desync
        screen = HubScreen.new(ScriptedScene.new)
        recording_desyncs(screen) { real(screen, :await_choose_activity, connection("ok")) }

        assert_equal ["Unknown message: ok"], @recovered
    end

    def test_giving_up_waiting_for_an_offer_answers_nothing
        screen = HubScreen.new(ScriptedScene.new)
        screen.stub(:update, true) { real(screen, :await_choose_activity, connection) }

        assert_equal [[], []], [@socket.written, screen.menus]
    end

    def test_the_chosen_ruleset_is_offered_to_the_partner
        rule = ["Doubles", "Two at once", PokemonOnlineRules.new.setNumberRange(2, 6)]
        screen = HubScreen.new(ScriptedScene.new(battle_settings: [rule, 1]))
        started = []
        screen.stub(:battle_check_team_preview, ->(_connection) { started.push(:battle) }) do
            screen.choose_battle_settings(connection("ok"))
        end

        assert_equal [["battle,1,#{DOUBLES_RECORD}"], [:battle]], [@socket.written, started]
    end
end

# Choosing teams for a battle, and fighting it.
class CableClubBattleTest < Minitest::Test
    include RulesHelpers
    include CableClubSessionFakes

    def setup
        setup_party
        @scene = ScriptedScene.new
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    def team_screen = HubScreen.new(@scene, battle_settings: [["Doubles", "Two at once", PokemonOnlineRules.new], 0])

    # Runs the block with the player choosing the first Pokémon of their party.
    def choosing_first(&) = CableClub.stub(:choose_team, [0], &)

    def test_both_teams_chosen_start_the_battle_in_their_orders
        screen = team_screen
        battled = []
        choosing_first do
            screen.stub(:do_battle, ->(_connection, mine, theirs) { battled.push([mine, theirs]) }) do
                screen.battle_check_team_preview(connection("ok,2,1,0"))
            end
        end

        assert_equal [["ok,1,0"], [[[0], [1, 0]]]], [@socket.written, battled]
    end

    def test_the_partner_cancelling_their_team_choice_returns_to_the_menu
        screen = team_screen
        choosing_first { screen.battle_check_team_preview(connection("cancel")) }

        assert_equal [["I'm sorry, Val doesn't want to battle."], [:choose_activity]], [@scene.shown, screen.menus]
    end

    def test_anything_but_a_team_choice_is_a_desync
        screen = team_screen
        recording_desyncs(screen) { choosing_first { screen.battle_check_team_preview(connection("battle")) } }

        assert_equal ["Unknown message: battle"], @recovered
    end

    def test_the_battle_is_fought_with_the_teams_in_their_chosen_orders
        screen = HubScreen.new(@scene, partner_party: %i[first second], battle_settings: [["Doubles", "", :rules], 0])
        fought = nil
        battle = lambda { |_connection, _client_id, rules, mine, partner, theirs|
            fought = [rules, mine, partner.name, theirs]
            false
        }
        CableClub.stub(:do_battle, battle) { screen.do_battle(connection, [0], [1, 0]) }

        assert_equal [[:rules, $Trainer.party, "Val", %i[second first]], [:choose_activity]], [fought, screen.menus]
    end

    def test_a_desync_in_battle_waits_for_the_partner_to_recover
        screen = HubScreen.new(@scene, partner_party: %i[first second], battle_settings: [["Doubles", "", :rules], 0])
        sides = nil
        resynced = []
        battle = lambda { |_connection, _client_id, _rules, mine, _partner, theirs|
            sides = [mine, theirs]
            true
        }
        CableClub.stub(:do_battle, battle) do
            screen.stub(:pbResync, ->(_connection) { resynced.push(:resync) }) { screen.do_battle(connection, nil, nil) }
        end

        assert_equal [[$Trainer.party, %i[first second]], [:resync], []], [sides, resynced, screen.menus]
    end
end

# Offering Pokémon for a trade, and making it.
class CableClubTradeTest < Minitest::Test
    include RulesHelpers
    include CableClubSessionFakes

    def setup
        setup_party
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    def trade_screen(scene) = HubScreen.new(scene, partner_party: [@pidgey], chosen_pokemon: 0)

    def test_both_offers_can_be_checked_before_denying_the_trade
        screen = trade_screen(ScriptedScene.new(0, 1, 3))
        checked = []
        CableClub.stub(:check_pokemon, ->(pkmn) { checked.push(pkmn) }) { screen.confirm_trade_pokemon(connection("ok,0")) }

        assert_equal [[@pidgey, $Trainer.party[0]], ["cancel"], [:choose_activity]], [checked, @socket.written, screen.menus]
    end

    def test_accepting_waits_for_the_partner_to_confirm
        scene = ScriptedScene.new(2)
        trade_screen(scene).confirm_trade_pokemon(connection("ok,0", "cancel"))

        assert_equal [["ok"], ["I'm sorry, Val denied the trade."]], [@socket.written, scene.shown]
    end

    def test_the_partner_offering_nothing_is_told
        scene = ScriptedScene.new
        trade_screen(scene).confirm_trade_pokemon(connection("cancel"))

        assert_equal ["I'm sorry, Val doesn't want to trade."], scene.shown
    end

    # The player would be left with only an Egg.
    def test_trading_the_last_able_pokemon_for_an_egg_is_refused
        @pidgey.steps_to_hatch = 100
        scene = ScriptedScene.new
        trade_screen(scene).confirm_trade_pokemon(connection("ok,0"))

        assert_equal [["I'm sorry, the trade was unable to be completed."], []], [scene.shown, scene.prompts]
    end

    # Neither side is left with only an Egg, since each keeps its Pokémon that can battle.
    def test_eggs_are_offered_by_kind_not_species
        egg = make_pokemon(:EEVEE)
        egg.steps_to_hatch = 100
        $Trainer.party.push(egg)
        @pidgey.steps_to_hatch = 100
        scene = ScriptedScene.new(3)
        screen = HubScreen.new(scene, partner_party: [make_pokemon(:PIDGEY), @pidgey], chosen_pokemon: 1)
        screen.confirm_trade_pokemon(connection("ok,1"))

        assert_equal 2, scene.prompts[0].scan("(Egg)").length
    end

    def test_anything_but_an_offer_is_a_desync
        screen = trade_screen(ScriptedScene.new)
        recording_desyncs(screen) { screen.confirm_trade_pokemon(connection("trade")) }

        assert_equal ["Unknown message: trade"], @recovered
    end

    def test_anything_but_a_confirmation_is_a_desync
        screen = trade_screen(ScriptedScene.new)
        recording_desyncs(screen) { screen.await_trade_partner(connection("trade")) }

        assert_equal ["Unknown message: trade"], @recovered
    end

    # Each client sends the Pokémon it received, as it is after the trade (evolved, say).
    def test_the_traded_pokemon_is_sent_back_once_received
        screen = HubScreen.new(ScriptedScene.new, partner_party: [@pidgey], chosen_pokemon: 0, partner_chosen: 0)
        traded = nil
        CableClub.stub(:do_trade, ->(index, partner, pkmn) { traded = [index, partner.name, pkmn] }) do
            CableClub.stub(:write_pkmn, ->(writer, pkmn) { writer.str(pkmn.name) }) do
                CableClub.stub(:parse_pkmn, lambda(&:str)) { screen.do_trade(connection("update,Pidgeotto")) }
            end
        end

        assert_equal [[0, "Val", @pidgey], ["update,#{$Trainer.party[0].name}"]], [traded, @socket.written]
    end

    def test_anything_but_the_partners_pokemon_after_a_trade_is_a_desync
        screen = HubScreen.new(ScriptedScene.new, partner_party: [@pidgey], chosen_pokemon: 0, partner_chosen: 0)
        CableClub.stub(:do_trade, nil) do
            CableClub.stub(:write_pkmn, nil) do
                recording_desyncs(screen) { screen.do_trade(connection("ok")) }
            end
        end

        assert_equal ["Unknown message: ok"], @recovered
    end
end

# Mixing records.
class CableClubRecordMixTest < Minitest::Test
    include CableClubSessionFakes

    def test_mixing_shows_its_progress_then_returns_to_the_menu
        scene = ScriptedScene.new
        screen = HubScreen.new(scene, client_id: 1)
        CableClub.stub(:do_mix_records, ->(_connection, &progress) { progress.call("Mixing") }) do
            screen.do_mix_records(connection)
        end

        assert_equal [["Mixing"], ["Record Mixing Completed!"], [:await_choose_activity]], [scene.dots, scene.shown, screen.menus]
    end

    def test_a_desync_while_mixing_is_recovered_from
        screen = HubScreen.new(ScriptedScene.new)
        desync = ->(_connection) { raise CableClub::DesyncError, "Unknown message: ok" }
        CableClub.stub(:do_mix_records, desync) do
            recording_desyncs(screen) { screen.do_mix_records(connection) }
        end

        assert_equal ["Unknown message: ok"], @recovered
    end
end
