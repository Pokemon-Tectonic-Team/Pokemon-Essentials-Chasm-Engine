require_relative "../../support/test_helper"

class UtilitiesMessagesTest < Minitest::Test
    def run(...) = stub(:pbMessage, ->(text, *) { @messages.push(text) }) { super }

    def setup
        @messages = []
    end

    def test_issues_are_listed_under_a_header_in_one_message
        pbMessageIssues(["Too many Pokémon.", "Species Clause."])

        assert_equal ["Issues:\n- Too many Pokémon.\n- Species Clause."], @messages
    end

    def test_no_issues_shows_no_message
        pbMessageIssues([])

        assert_empty @messages
    end
end
