require_relative "../support/test_helper"

class GameSelfSwitchesTest < Minitest::Test
    def test_an_unset_self_switch_is_off
        refute Game_SelfSwitches.new[[1, 2, "A"]]
    end

    def test_a_self_switch_turns_on_and_off
        switches = Game_SelfSwitches.new
        switches[[1, 2, "A"]] = true

        assert switches[[1, 2, "A"]]
        switches[[1, 2, "A"]] = false

        refute switches[[1, 2, "A"]]
    end

    def test_only_true_counts_as_on
        switches = Game_SelfSwitches.new
        switches[[1, 2, "A"]] = "yes"

        refute switches[[1, 2, "A"]]
    end

    def test_self_switches_on_different_events_are_independent
        switches = Game_SelfSwitches.new
        switches[[1, 2, "A"]] = true

        refute switches[[1, 3, "A"]]
        refute switches[[1, 2, "B"]]
    end
end
