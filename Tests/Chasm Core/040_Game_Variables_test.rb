require_relative "../support/test_helper"

class GameVariablesTest < Minitest::Test
    def teardown
        GlobalStateHandlers::GlobalVariableChanged.clear
    end

    def test_an_unset_variable_is_zero
        assert_equal 0, Game_Variables.new[1]
    end

    def test_a_variable_holds_its_value
        variables = Game_Variables.new
        variables[1] = "text"

        assert_equal "text", variables[1]
        variables[1] = 42

        assert_equal 42, variables[1]
    end

    def test_a_nil_entry_reads_as_zero
        variables = Game_Variables.new
        variables[1] = nil

        assert_equal 0, variables[1]
    end

    def test_the_last_storable_id_is_5000
        variables = Game_Variables.new
        variables[5000] = 42

        assert_equal 42, variables[5000]
    end

    def test_an_id_over_5000_is_not_stored
        variables = Game_Variables.new
        variables[5001] = 42

        assert_equal 0, variables[5001]
    end

    def test_setting_a_variable_triggers_its_handler_even_over_5000
        seen = []
        GlobalStateHandlers::GlobalVariableChanged.add(5001, ->(id, value) { seen.push([id, value]) })
        Game_Variables.new[5001] = 42

        assert_equal [[5001, 42]], seen
    end
end
