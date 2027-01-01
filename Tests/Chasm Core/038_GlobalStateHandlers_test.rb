require_relative "../support/test_helper"

class GlobalStateHandlersTest < Minitest::Test
    def teardown
        GlobalStateHandlers::GlobalSwitchChanged.clear
        GlobalStateHandlers::GlobalVariableChanged.clear
    end

    def test_a_switch_handler_receives_the_id_and_value
        seen = []
        GlobalStateHandlers::GlobalSwitchChanged.add(7, ->(id, value) { seen.push([id, value]) })
        GlobalStateHandlers.triggerGlobalSwitchChanged(7, true)

        assert_equal [[7, true]], seen
    end

    def test_a_variable_handler_receives_the_id_and_value
        seen = []
        GlobalStateHandlers::GlobalVariableChanged.add(3, ->(id, value) { seen.push([id, value]) })
        GlobalStateHandlers.triggerGlobalVariableChanged(3, "value")

        assert_equal [[3, "value"]], seen
    end

    def test_an_id_with_no_handler_does_nothing
        assert_nil GlobalStateHandlers.triggerGlobalSwitchChanged(7, true)
        assert_nil GlobalStateHandlers.triggerGlobalVariableChanged(3, 1)
    end
end
