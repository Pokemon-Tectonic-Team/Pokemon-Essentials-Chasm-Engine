require_relative "../support/test_helper"
require_relative "scene_map_fakes"

# One frame of the map scene, run with no events running and the player already loaded in
class SceneMapUpdateTest < Minitest::Test
    include SceneMapFakes

    def setup
        $game_temp = Temp.new(transfer_loaded_in: true, message_window_showing: false)
        $game_player = Player.new
        $game_system = System.new
        $game_screen = Screen.new
        $PokemonGlobal = Global.new
        $PokemonTemp = PokemonTemp.new
        @scene = Scene_Map.allocate
        @calls = []
        @transitions = []
    end

    def teardown
        SceneMapFakes.clear_globals
    end

    # Runs a frame with the given button pressed, recording what the frame calls outside the scene
    def update(button: nil, saving_allowed: true)
        record = ->(name) { ->(*) { @calls.push(name) } }
        Input.stub(:trigger?, ->(pressed) { pressed == button }) do
            Graphics.stub(:transition, ->(*args) { @transitions.push(args) }) do
                @scene.stub(:updateMaps, nil) do
                    @scene.stub(:pbMapInterpreter, Interpreter.new) do
                        @scene.stub(:updateSpritesets, nil) do
                            @scene.stub(:pbMapInterpreterRunning?, false) do
                                @scene.stub(:savingAllowed?, saving_allowed) do
                                    @scene.stub(:showSaveBlockMessage, record[:save_blocked]) do
                                        @scene.stub(:call_save, record[:save]) { @scene.update }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    def test_a_named_transition_uses_its_graphic
        $game_temp.transition_processing = true
        $game_temp.transition_name = "Fade"

        update

        assert_equal [[40, "Graphics/Transitions/Fade"]], @transitions
        refute $game_temp.transition_processing
    end

    def test_an_unnamed_transition_is_a_plain_fade
        $game_temp.transition_processing = true
        $game_temp.transition_name = ""

        update

        assert_equal [[20]], @transitions
    end

    def test_the_save_button_saves_where_saving_is_allowed
        update(button: Input::AUX1)

        assert_equal [:save], @calls
        assert $game_temp.menu_beep
    end

    def test_the_save_button_says_why_saving_is_not_allowed
        update(button: Input::AUX1, saving_allowed: false)

        assert_equal [:save_blocked], @calls
    end

    def test_the_save_button_does_nothing_while_the_menu_is_disabled
        $game_system.menu_disabled = true

        update(button: Input::AUX1)

        assert_empty @calls
    end

    def test_the_save_button_does_nothing_while_the_player_moves
        $game_player.moving = true

        update(button: Input::AUX1)

        assert_empty @calls
    end

    def test_followers_keep_to_the_player_s_speed
        events = [FollowerEvent.new(1, false), FollowerEvent.new(1, false)]
        $PokemonGlobal = Global.new(events)
        $PokemonTemp = PokemonTemp.new(events)

        update

        assert_equal [3, 3], events.map(&:move_speed)
    end

    def test_a_follower_on_a_set_route_keeps_its_own_speed
        events = [FollowerEvent.new(1, true)]
        $PokemonGlobal = Global.new(events)
        $PokemonTemp = PokemonTemp.new(events)

        update

        assert_equal [1], events.map(&:move_speed)
    end
end
