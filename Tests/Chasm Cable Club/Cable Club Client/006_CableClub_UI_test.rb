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
end
