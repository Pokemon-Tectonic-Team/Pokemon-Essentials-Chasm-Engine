require_relative "../support/test_helper"

class InputTest < Minitest::Test
    def test_the_action_aliases_name_their_buttons
        assert_equal [Input::C, Input::B, Input::A], [Input::USE, Input::BACK, Input::ACTION]
    end

    def test_the_jump_and_aux_aliases_name_their_buttons
        assert_equal [Input::X, Input::Y, Input::Z, Input::L, Input::R],
                     [Input::JUMPUP, Input::JUMPDOWN, Input::SPECIAL, Input::AUX1, Input::AUX2]
    end

    def test_update_runs_the_aliased_original_update
        calls = 0
        Input.stub(:update_KGC_ScreenCapture, -> { calls += 1 }) { Input.update }

        assert_equal 1, calls
    end

    def test_update_takes_a_screen_capture_on_f8
        captured = 0
        Input.stub(:trigger?, ->(button) { button == Input::F8 }) do
            Input.stub(:pbScreenCapture, ->(*) { captured += 1 }) { Input.update }
        end

        assert_equal 1, captured
    end

    def test_update_takes_no_capture_without_f8
        captured = 0
        Input.stub(:pbScreenCapture, ->(*) { captured += 1 }) { Input.update }

        assert_equal 0, captured
    end
end

class MouseTest < Minitest::Test
    def test_the_position_is_the_inputs_mouse_position
        Input.stub(:mouse_x, 12) do
            Input.stub(:mouse_y, 34) do
                assert_equal [12, 34], Mouse.getMousePos
            end
        end
    end

    def test_no_position_when_the_mouse_leaves_the_window
        System.stub(:mouse_in_window, false) do
            assert_nil Mouse.getMousePos
        end
    end

    def test_catch_anywhere_reports_a_position_outside_the_window
        System.stub(:mouse_in_window, false) do
            assert_equal [0, 0], Mouse.getMousePos(true)
        end
    end
end
