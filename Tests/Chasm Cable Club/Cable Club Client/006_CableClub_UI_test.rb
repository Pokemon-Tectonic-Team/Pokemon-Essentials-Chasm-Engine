require "tmpdir"
require_relative "../../support/test_helper"
require_relative "../../support/graphics_folder"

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

# Connecting to the server and finding the partner.
class CableClubConnectingTest < Minitest::Test
    include RulesHelpers
    include CableClubSessionFakes

    def setup
        setup_party
        $PokemonGlobal = PokemonGlobalMetadata.allocate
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

    # Tries to connect with two friends saved, picking the given entry and
    # typing typed if asked for an ID.
    # @return [Array] the IDs connected to
    def connected_picking(entry, typed: nil)
        friends = $PokemonGlobal.cable_club_friends_list
        friends.add("11111", "Val")
        friends.add("22222", "Yezera")
        $PokemonGlobal.last_partner_id = "99999"
        connected = []
        @screen.stub(:pbMessage, ->(_text, commands, _cancel) { commands.index(entry) }) do
            @screen.stub(:pbEnterText, typed) do
                @screen.stub(:pbConnectServer, ->(id) { connected.push(id) }) { @screen.pbAttemptConnection }
            end
        end
        connected
    end

    # The ID last connected to is the one offered as a friend after a battle.
    def test_a_saved_friend_can_be_connected_to_by_name
        assert_equal [["22222"], "22222"], [connected_picking("Yezera (22222)"), $PokemonGlobal.last_partner_id]
    end

    def test_an_id_can_still_be_typed_with_friends_saved
        assert_equal [["54321"], "54321"], [connected_picking("Enter ID", typed: "54321"), $PokemonGlobal.last_partner_id]
    end

    def test_cancelling_the_choice_of_partner_connects_to_nobody
        assert_equal [[], [], "99999"], [connected_picking("Cancel"), @scene.shown, $PokemonGlobal.last_partner_id]
    end

    def test_an_invalid_typed_id_connects_to_nobody
        assert_equal [[], ["Please enter a valid trainer ID of 5 digits."], "99999"],
            [connected_picking("Enter ID", typed: "123"), @scene.shown, $PokemonGlobal.last_partner_id]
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

    def test_a_partner_with_different_plugins_is_refused_with_the_differences
        refused = ->(_partner_id) { raise Connection::Disconnected, "different plugins\nOnly you have Cheats" }
        left = attempt(refused)

        assert_equal [false, ["I'm sorry, you and the other trainer must have the same plugins installed."],
                      ["Issues:\n- Only you have Cheats"]], [left, @scene.shown, @messages]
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

    # A plugin whose meta.txt gives no version is sent with an empty one.
    def test_the_plugins_and_party_are_sent_then_the_partner_is_met
        connection = connection("found,1,Val,PLAYER,2,3,0,0")
        versions = { "Chasm Battle" => nil, "A Mod" => "1.2" }
        PluginManager.stub(:plugins, versions.keys) do
            PluginManager.stub(:version, ->(name) { versions[name] }) do
                CableClub.stub(:write_pkmn, ->(writer, pkmn) { writer.str(pkmn.name) }) do
                    @screen.await_server(connection, "54321")
                end
            end
        end
        find = "find,#{Settings::GAME_VERSION},2,Chasm Battle,,A Mod,1.2,54321,Luna,#{$Trainer.id},PLAYER,0,0,1," \
               "#{$Trainer.party[0].name}"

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

    DOUBLES_RECORD = "Doubles,Two at once,0,2,6,,,0,0".freeze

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

    # The partner is already a friend, so no battle ends in an offer to save them.
    def setup
        setup_party
        $PokemonGlobal = PokemonGlobalMetadata.allocate
        $PokemonGlobal.last_partner_id = "54321"
        $PokemonGlobal.cable_club_friends_list.add("54321", "Val")
        @scene = ScriptedScene.new
    end

    def teardown
        $Trainer = $PokemonTemp = $PokemonGlobal = nil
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

    # The partner's whole team goes too, for counting tribes.
    def test_the_battle_is_fought_with_the_teams_in_their_chosen_orders
        rules = PokemonOnlineRules.new
        screen = HubScreen.new(@scene, partner_party: %i[first second third], battle_settings: [["Doubles", "", rules], 0])
        fought = nil
        battle = lambda { |_connection, _client_id, battle_rules, mine, partner, theirs, opponent_standby_party:, **|
            fought = [battle_rules, mine, partner.name, theirs, opponent_standby_party]
            false
        }
        CableClub.stub(:do_battle, battle) { screen.do_battle(connection, [0], [1, 0]) }

        assert_equal [rules, $Trainer.party, "Val", %i[second first], %i[first second third]], fought
        assert_equal [:choose_activity], screen.menus
    end

    # For the Poké X-Ray, which may only list what the player has seen.
    def test_the_battle_is_told_the_partners_whole_team_only_after_a_team_preview
        previewed = [0, 30].map do |seconds|
            rules = PokemonOnlineRules.new
            rules.setTeamPreview(seconds)
            screen = HubScreen.new(@scene, partner_party: %i[first second], battle_settings: [["Doubles", "", rules], 0])
            seen = :not_fought
            battle = lambda { |*, previewed_opponent_party:, **|
                seen = previewed_opponent_party
                false
            }
            CableClub.stub(:do_battle, battle) { screen.do_battle(connection, [0], [1]) }
            seen
        end

        assert_equal [nil, %i[first second]], previewed
    end

    def test_a_desync_in_battle_waits_for_the_partner_to_recover
        screen = HubScreen.new(@scene, partner_party: %i[first second], battle_settings: [["Doubles", "", PokemonOnlineRules.new], 0])
        sides = nil
        resynced = []
        battle = lambda { |_connection, _client_id, _rules, mine, _partner, theirs, **|
            sides = [mine, theirs]
            true
        }
        CableClub.stub(:do_battle, battle) do
            screen.stub(:pbResync, ->(_connection) { resynced.push(:resync) }) { screen.do_battle(connection, nil, nil) }
        end

        assert_equal [[$Trainer.party, %i[first second]], [:resync], []], [sides, resynced, screen.menus]
    end
end

# Offering to save the partner to the Friends List after a battle.
class CableClubSaveFriendTest < Minitest::Test
    include RulesHelpers
    include CableClubSessionFakes

    def setup
        setup_party
        $PokemonGlobal = PokemonGlobalMetadata.allocate
        $PokemonGlobal.last_partner_id = "54321"
        @friends = $PokemonGlobal.cable_club_friends_list
        @screen = HubScreen.new(ScriptedScene.new, partner_party: [])
        @asked = []
    end

    def teardown
        $Trainer = $PokemonTemp = $PokemonGlobal = nil
    end

    # Fights a battle, answering the offer with save and the name prompt with name.
    def battle(save: true, name: "Val", desynced: false)
        @screen.instance_variable_set(:@battle_settings, [["Doubles", "", PokemonOnlineRules.new], 0])
        @screen.stub(:pbConfirmMessage, ->(text) { @asked.push(text) && save }) do
            @screen.stub(:pbEnterText, name) do
                @screen.stub(:pbMessage, nil) do
                    @screen.stub(:pbResync, nil) do
                        CableClub.stub(:do_battle, desynced) { @screen.do_battle(connection, nil, nil) }
                    end
                end
            end
        end
    end

    def test_the_partner_is_saved_under_the_name_given
        battle(name: "Valerie")

        assert_equal [["Save Val to your Friends List?"], ["Valerie (54321)"], [:choose_activity]],
            [@asked, @friends.labels, @screen.menus]
    end

    def test_clearing_the_name_saves_the_partner_s_own
        battle(name: "")

        assert_equal ["Val (54321)"], @friends.labels
    end

    def test_declining_is_not_asked_again_after_a_rematch
        2.times { battle(save: false) }

        assert_equal [1, true], [@asked.length, @friends.empty?]
    end

    def test_a_listed_partner_is_not_offered
        @friends.add("54321", "Valerie")
        battle

        assert_equal [[], ["Valerie (54321)"]], [@asked, @friends.labels]
    end

    def test_message_codes_in_the_partner_s_name_are_neither_shown_nor_saved
        @screen.instance_variable_set(:@partner_name, "\\me[Val]")
        battle(name: "")

        assert_equal [["Save me[Val] to your Friends List?"], ["me[Val] (54321)"]], [@asked, @friends.labels]
    end

    # B still held from declining would otherwise ask to disconnect.
    def test_the_activity_menu_waits_for_b_to_be_released
        held = [true, true, false]
        Input.stub(:press?, ->(_button) { held.shift }) { battle(save: false) }

        assert_equal [[], [:choose_activity]], [held, @screen.menus]
    end

    def test_a_battle_that_desynced_offers_nothing
        battle(desynced: true)

        assert_empty @asked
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

    def test_mixing_records_is_offered_when_enabled_and_starts_once_accepted
        screen = HubScreen.new(ScriptedScene.new(1))
        mixed = []
        with_setting(:ENABLE_RECORD_MIXER, true, owner: CableClub) do
            screen.stub(:do_mix_records, ->(_connection) { mixed.push(:mixed) }) do
                real(screen, :choose_activity, connection("ok"))
            end
        end

        assert_equal [["record_mix"], [:mixed]], [@socket.written, mixed]
    end
end

# The Cable Club's message box and menus.
class CableClubSceneTest < Minitest::Test
    def run(...) = GraphicsFolder.with { super }

    def setup
        @scene = CableClub_Scene.new
        @scene.pbStartScene
    end

    def teardown = @scene.pbEndScene

    def messagebox = @scene.instance_variable_get(:@sprites)["messagebox"]

    # Runs the block with Input.trigger? answering each button from the given lambda.
    def pressing(answer, &) = Input.stub(:trigger?, answer, &)

    # The player waits once the message is written out, then presses B.
    def test_a_message_stays_until_dismissed_once_written_out
        waited = false
        dismiss = lambda { |button|
            next false if messagebox.busy?
            next button == Input::B if waited

            waited = true if button == Input::C
            false
        }
        pressing(dismiss) { @scene.pbDisplay("Welcome to the Cable Club!") }

        assert_equal ["Welcome to the Cable Club!", true, true], [messagebox.text, messagebox.visible, waited]
    end

    def test_waiting_dots_cycle_every_eight_frames_until_hidden
        @scene.change_state
        @scene.pbDisplayDots("Connecting")
        texts = 24.times.map do
            @scene.pbUpdate
            messagebox.text
        end
        @scene.pbHideMessageBox
        @scene.pbUpdate

        assert_equal [["Connecting.", "Connecting..", "Connecting..."], "Connecting.", false],
            [texts.uniq, messagebox.text, messagebox.visible]
    end

    def test_a_menu_answers_the_highlighted_command_or_its_cancel_value
        choose = pressing(->(button) { button == Input::C }) { @scene.pbShowCommands("Choose.", %w[Battle Trade]) }
        cancelled = pressing(->(button) { button == Input::B }) do
            [@scene.pbShowCommands("Choose.", %w[Battle Trade], -1), @scene.pbShowCommands("Choose.", %w[Battle Trade], 2)]
        end

        assert_equal [0, [-1, 1]], [choose, cancelled]
    end
end

# Choosing a battle's rules from the standard ones and the presets.
class CableClubBattleSettingsTest < Minitest::Test
    include RulesHelpers
    include CableClubSessionFakes

    def setup
        setup_party
        @scene = CableClub_Scene.new
        @shown = []
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    # Picks the given answers in turn, and returns what pbSelectBattleSettings chose.
    def select(answers, partner_party, local_rules = nil, server_rules = nil)
        @scene.stub(:pbShowCommands, ->(*) { answers.shift }) do
            @scene.stub(:pbDisplay, ->(text) { @shown.push(text) }) do
                @scene.stub(:pbMessage, ->(text, *) { @shown.push(text) }) do
                    @scene.pbSelectBattleSettings(partner_party, local_rules, server_rules)
                end
            end
        end
    end

    def test_a_standard_battle_is_named_for_its_bracket
        (desc, _, rules), type = select([0, 0, 1], [@pidgey])

        assert_equal ["Single Battle (Lv. 70)", FixedLevelAdjustment, 0], [desc, rules.rules_hash[:level_adjust][0], type]
    end

    def test_a_ruleset_either_side_cannot_meet_is_refused_with_the_reasons
        $Trainer.party.push(make_pokemon(:EEVEE))
        chosen = select([0, 1, 0, 2, -1], [@pidgey])

        assert_equal [[nil, 0], ["I'm sorry, your partner does not have a valid Pokémon team with these rules.",
                                 "Issues:\n- 2 Pokémon are needed.",
                                 "I'm sorry, you do not have a valid Pokémon team with these rules.",
                                 "Issues:\n- 3 Pokémon are needed."]],
            [chosen, @shown]
    end

    def test_a_preset_either_side_cannot_meet_is_refused_with_the_reasons
        preset = ["Doubles", "Two at a time", PokemonOnlineRules.new.setNumberRange(2, 6)]
        select([1, 0, 1, 2, -1], [@pidgey], [preset])
        $Trainer.party.push(make_pokemon(:EEVEE))
        select([1, 0, 1, 2, -1], [@pidgey], [preset])

        assert_equal ["I'm sorry, you do not have a valid Pokémon team with these rules.",
                      "Issues:\n- 2 Pokémon are needed.",
                      "I'm sorry, your partner does not have a valid Pokémon team with these rules.",
                      "Issues:\n- 2 Pokémon are needed."], @shown
    end

    def test_a_preset_s_details_can_be_read_before_choosing_it
        preset = ["Singles", "One at a time", PokemonOnlineRules.new.setNumberRange(1, 6)]
        chosen = select([1, 0, 0, 1], [@pidgey], [preset])

        assert_equal [[preset, 1], ["One at a time"]], [chosen, @shown]
    end

    def test_backing_out_of_free_for_all_returns_to_the_ruleset_menu
        preset = ["Singles", "One at a time", PokemonOnlineRules.new.setNumberRange(1, 6)]

        assert_equal [preset, 1], select([0, -1, 1, 0, 1], [@pidgey], [preset])
    end

    def test_official_rules_are_offered_before_custom_rules
        custom = ["Custom", "x", PokemonOnlineRules.new.setNumberRange(1, 6)]
        official = ["Official", "x", PokemonOnlineRules.new.setNumberRange(1, 6)]
        chosen = [1, 2].map { |position| select([position, 0, 1], [@pidgey], [custom], [official]) }

        assert_equal [[official, 2], [custom, 1]], chosen
    end
end

# The battle presets read from LocalPresets.
class CableClubLocalPresetsTest < Minitest::Test
    include CableClubSessionFakes

    def run(...) = Dir.mktmpdir { |dir| Dir.chdir(dir) { super } }

    def test_the_presets_read_are_offered_when_choosing_a_battle
        Dir.mkdir(CableClub::FOLDER_FOR_BATTLE_PRESETS)
        File.write("#{CableClub::FOLDER_FOR_BATTLE_PRESETS}/cup.rules", "[Light Cup]\nDescription = x\nPartySize = 3,3\n")
        scene = ScriptedScene.new
        screen = HubScreen.new(scene)
        screen.choose_battle_settings(nil)

        assert_equal [["Light Cup"], [:choose_activity]], [scene.settings_offered[1].map(&:first), screen.menus]
    end
end

# Each side's team, shown before a battle.
class TeamPreviewTest < Minitest::Test
    include RulesHelpers

    IMAGES = {
        "Graphics/Pictures/CableClub/bg_team_preview" => [512, 384],
        "Graphics/Pictures/CableClub/overlay_team_preview" => [512, 352],
        "Graphics/Pokemon/Icons/EEVEE" => [128, 64],
        "Graphics/Pokemon/Icons/PIDGEY" => [128, 64],
    }.freeze

    def run(...) = GraphicsFolder.with(IMAGES) { super }

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0, gender_ratio: :AlwaysFemale)
        create_species(id: :PIDGEY, abilities: [:RUNAWAY], happiness: 0, gender_ratio: :AlwaysMale)
        @mine = [make_pokemon(:EEVEE)]
        @theirs = [make_pokemon(:PIDGEY), make_pokemon(:PIDGEY)]
        @scene = TeamPreview_Scene.new
    end

    def teardown
        $Trainer = $PokemonTemp = nil
    end

    # The scene's sprites as the preview showed them; ending the scene empties the hash.
    def sprite(name) = (@sprites || @scene.instance_variable_get(:@sprites))[name]

    # Shows the preview with the given timer, the player pressing B once it has run a frame.
    def preview(timer)
        checks = 0
        previewTeam = @scene.method(:pbPreviewTeam)
        keepSprites = lambda {
            @sprites = @scene.instance_variable_get(:@sprites).dup
            previewTeam.call
        }
        Input.stub(:trigger?, ->(button) { button == Input::B && (checks += 1) > 1 }) do
            @scene.stub(:pbPreviewTeam, keepSprites) do
                TeamPreviewScreen.new(@scene).pbStartScreen(NPCTrainer.new("Luna", :PLAYER), @mine,
                    NPCTrainer.new("Val", :PLAYER), @theirs, timer)
            end
        end
    end

    def test_each_side_s_pokemon_are_laid_out_in_two_columns
        preview(30)
        icons = %w[party_l0 party_r0 party_r1].map { |name| [sprite(name).x, sprite(name).y] }

        assert_equal [[32, 52], [288, 52], [416, 52]], icons
    end

    def test_names_and_genders_are_written_under_each_side
        preview(30)
        texts = sprite("overlay").bitmap.texts.chunk_while { |a, b| a == b }.map(&:first) # Each text is drawn again for its shadow

        assert_equal %w[Luna Val Eevee ♀ Pidgey ♂ Pidgey ♂], texts
    end

    def test_the_preview_ends_when_its_timer_runs_out
        Input.stub(:trigger?, false) do
            @scene.pbStartScene(NPCTrainer.new("Luna", :PLAYER), @mine, NPCTrainer.new("Val", :PLAYER), @theirs, 0)
            @scene.pbPreviewTeam
        end

        assert_equal "00:00<r>Press ESC to skip", sprite("timer").text
    end

    def test_the_skip_hint_is_shown_beside_the_running_timer
        @scene.pbStartScene(NPCTrainer.new("Luna", :PLAYER), @mine, NPCTrainer.new("Val", :PLAYER), @theirs, 90)
        shown = nil
        skip = lambda { |button|
            shown = sprite("timer").text
            button == Input::B
        }
        Time.stub(:now, @scene.instance_variable_get(:@start) + 20) do
            Input.stub(:trigger?, skip) { @scene.pbPreviewTeam }
        end

        assert_equal "01:10<r>Press ESC to skip", shown
    end

    def test_the_battle_screen_shows_the_player_s_party_against_the_partner_s
        $PokemonTemp = CableClubSessionFakes::PokemonTemp.new([])
        $Trainer = Player.new("Luna", :PLAYER)
        $Trainer.party = @mine
        shown = []
        screen = Struct.new(:shown) { def pbStartScreen(*args) = shown.push(args) }.new(shown)
        cableClub = CableClub_Scene.new
        TeamPreviewScreen.stub(:new, screen) do
            cableClub.stub(:pbFadeOutIn, ->(_z, &block) { block.call }) do
                cableClub.pbTeamPreview(NPCTrainer.new("Val", :PLAYER), @theirs, 30)
            end
        end
        left, mine, right, theirs, timer = shown.first

        assert_equal [["Luna", @mine], ["Val", @theirs], 30], [[left.name, mine], [right.name, theirs], timer]
    end
end
