require_relative "../support/test_helper"

class GameSwitchesTest < Minitest::Test
    def teardown
        GlobalStateHandlers::GlobalSwitchChanged.clear
    end

    def test_an_unset_switch_is_off
        refute Game_Switches.new[1]
    end

    def test_a_switch_turns_on_and_off
        switches = Game_Switches.new
        switches[1] = true

        assert switches[1]
        switches[1] = false

        refute switches[1]
    end

    def test_a_nil_entry_reads_as_off
        switches = Game_Switches.new
        switches[1] = nil

        refute switches[1]
    end

    def test_the_last_storable_id_is_5000
        switches = Game_Switches.new
        switches[5000] = true

        assert switches[5000]
    end

    def test_an_id_over_5000_is_not_stored
        switches = Game_Switches.new
        switches[5001] = true

        refute switches[5001]
    end

    def test_setting_a_switch_triggers_its_handler_even_over_5000
        seen = []
        GlobalStateHandlers::GlobalSwitchChanged.add(5001, ->(id, value) { seen.push([id, value]) })
        Game_Switches.new[5001] = true

        assert_equal [[5001, true]], seen
    end
end
