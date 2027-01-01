require_relative "../support/test_helper"

class GameSaveValuesTest < Minitest::Test
    def teardown
        $game_switches = $game_variables = $game_self_switches = $game_system = nil
        $game_version = $SaveVersion = nil
    end

    def saveValue(id)
        return SaveData.instance_variable_get(:@values).find { |value| value.id == id }
    end

    def test_frame_count_saves_and_loads_the_graphics_counter
        value = saveValue(:frame_count)
        original = Graphics.frame_count
        Graphics.frame_count = 123

        assert_equal 123, value.save
        value.load(45)

        assert_equal 45, Graphics.frame_count
    ensure
        Graphics.frame_count = original
    end

    def test_a_new_game_starts_the_frame_count_at_zero
        original = Graphics.frame_count
        saveValue(:frame_count).load_new_game_value

        assert_equal 0, Graphics.frame_count
    ensure
        Graphics.frame_count = original
    end

    def test_a_new_game_gets_fresh_switches_variables_and_self_switches
        saveValue(:switches).load_new_game_value
        saveValue(:variables).load_new_game_value
        saveValue(:self_switches).load_new_game_value

        assert_instance_of Game_Switches, $game_switches
        assert_instance_of Game_Variables, $game_variables
        assert_instance_of Game_SelfSwitches, $game_self_switches
    end

    def test_switches_save_and_load_the_global
        switches = Game_Switches.new
        $game_switches = switches

        assert_same switches, saveValue(:switches).save
        replacement = Game_Switches.new
        saveValue(:switches).load(replacement)

        assert_same replacement, $game_switches
    end

    def test_game_system_loads_in_bootup_with_a_fresh_system
        value = saveValue(:game_system)

        assert_predicate value, :load_in_bootup?
        value.load_new_game_value

        assert_instance_of Game_System, $game_system
    end

    def test_game_version_saves_the_settings_version
        assert_equal Settings::GAME_VERSION, saveValue(:game_version).save
    end

    def test_game_version_loads_into_its_global
        saveValue(:game_version).load("9.9.9")

        assert_equal "9.9.9", $game_version
    end

    def test_essentials_version_saves_the_engine_version_in_bootup
        value = saveValue(:essentials_version)

        assert_equal Essentials::VERSION, value.save
        assert_predicate value, :load_in_bootup?
    end

    def test_essentials_version_loads_into_save_version
        saveValue(:essentials_version).load("19.1")

        assert_equal "19.1", $SaveVersion
    end

    def test_the_old_format_indices
        old = Array.new(16) { |i| "slot#{i}" }
        ids = [:player, :frame_count, :game_system, :switches, :variables, :self_switches, :essentials_version]

        assert_equal(["slot0", "slot1", "slot2", "slot5", "slot6", "slot7", "slot15"],
                     ids.map { |id| saveValue(id).get_from_old_format(old) })
    end

    def test_game_version_has_no_old_format
        assert_nil saveValue(:game_version).get_from_old_format([])
    end

    def test_player_reads_the_first_old_slot
        assert_equal "trainer", saveValue(:player).get_from_old_format(["trainer"])
    end
end
