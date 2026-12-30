require_relative "../../support/test_helper"

class CableClubFriendsListTest < Minitest::Test
    def list_of(friends)
        list = CableClubFriendsList.new
        friends.each { |id, name| list.add(id, name) }
        list
    end

    def test_an_id_is_exactly_five_digits
        ids = ["12345", "00007", "1234", "123456", "12a45", "12345\n", ""]

        assert_equal(["12345", "00007"], ids.select { |id| CableClubFriendsList.valid_id?(id) })
    end

    def test_friends_are_listed_in_the_order_added
        list = list_of("22222" => "Yezera", "11111" => "Val")

        assert_equal [%w[22222 11111], ["Yezera (22222)", "Val (11111)"]], [list.ids, list.labels]
    end

    def test_changing_an_id_keeps_the_friend_s_place
        list = list_of("11111" => "Val", "22222" => "Yezera")
        list.update_id("11111", "33333")

        assert_equal ["Val (33333)", "Yezera (22222)"], list.labels
    end

    # The menu asks before changing an ID to one already listed.
    def test_changing_an_id_to_a_listed_one_replaces_that_friend
        list = list_of("11111" => "Val", "22222" => "Yezera")
        list.update_id("11111", "22222")

        assert_equal ["Yezera (22222)"], list.labels
    end

    def test_the_list_is_kept_in_the_save
        metadata = PokemonGlobalMetadata.allocate
        metadata.cable_club_friends_list.add("11111", "Val")

        assert_equal ["Val (11111)"], Marshal.load(Marshal.dump(metadata)).cable_club_friends_list.labels
    end
end

# Managing the list through the PC's menus.
class CableClubFriendsMenuTest < Minitest::Test
    # Each prompt takes the next of @answers: a menu, the start of the entry to pick, or nil
    # to cancel it.
    def run(...)
        stub(:pbMessage, method(:answer_message)) do
            stub(:pbConfirmMessage, ->(text) { @shown.push(text) && @answers.shift }) do
                stub(:pbEnterText, ->(*) { @answers.shift }) { super }
            end
        end
    end

    def setup
        @shown = []
        $PokemonGlobal = PokemonGlobalMetadata.allocate
        @friends = $PokemonGlobal.cable_club_friends_list
    end

    def teardown
        $PokemonGlobal = nil
    end

    def answer_message(text, commands = nil, cancel = 0, _skin = nil, default = 0)
        @shown.push(text)
        return unless commands

        @highlighted = commands[default]
        wanted = @answers.shift
        return cancel.positive? ? cancel - 1 : cancel if wanted.nil?

        commands.index { |command| command.start_with?(wanted) } || flunk("#{wanted} isn't in #{commands}")
    end

    # Opens the list from the PC, gives the answers, then closes both menus.
    def manage(*answers)
        @answers = ["Friends List", *answers, "Cancel", "Cancel"]
        pbCableClubCustomMenu

        assert_empty @answers
    end

    def test_a_friend_is_added_under_the_name_given
        manage("Add Friend", "11111", "Ash")

        assert_equal [["Ash (11111)"], true], [@friends.labels, @shown.include?("Ash was added to your Friends List.")]
    end

    def test_backing_out_of_either_prompt_adds_nobody
        manage("Add Friend", "", "Add Friend", "11111", "")

        assert_empty @friends
    end

    def test_an_invalid_id_is_refused
        manage("Add Friend", "123")

        assert_equal [true, true], [@friends.empty?, @shown.include?("Please enter a valid trainer ID of 5 digits.")]
    end

    def test_adding_a_listed_id_asks_before_replacing_its_name
        @friends.add("11111", "Ash")
        manage("Add Friend", "11111", false, "Add Friend", "11111", true, "Red")

        assert_equal ["Red (11111)"], @friends.labels
        assert_equal 2, @shown.count("11111 is already on your Friends List as \"Ash\". Overwrite?")
    end

    def test_a_friend_is_renamed_unless_the_name_is_cleared
        @friends.add("11111", "Ash")
        manage("Edit Friends", "Ash", "Rename", "Red", "Rename", "", "Back")

        assert_equal ["Red (11111)"], @friends.labels
    end

    def test_a_friend_can_be_edited_further_after_changing_their_id
        @friends.add("11111", "Ash")
        manage("Edit Friends", "Ash", "Change ID", "33333", "Rename", "Red", "Back")

        assert_equal ["Red (33333)"], @friends.labels
    end

    def test_leaving_an_id_unchanged_asks_nothing
        @friends.add("11111", "Ash")
        manage("Edit Friends", "Ash", "Change ID", "11111", "Back")

        assert_equal [["Ash (11111)"], []], [@friends.labels, @shown.grep(/Overwrite/)]
    end

    def test_removing_the_only_friend_asks_first_and_leaves_nobody_to_edit
        @friends.add("11111", "Ash")
        manage("Edit Friends", "Ash", "Remove", false, "Remove", true)

        assert_empty @friends
    end

    def test_removing_the_only_friend_highlights_adding_another
        @friends.add("11111", "Ash")
        @answers = ["Edit Friends", "Ash", "Remove", true, "Cancel"]
        pbManageFriendsList

        assert_equal "Add Friend", @highlighted
    end

    def test_a_name_can_t_hold_message_codes
        manage("Add Friend", "11111", "\\me[Ash]")

        assert_equal ["me[Ash] (11111)"], @friends.labels
    end

    def test_cancelling_the_choice_of_friend_returns_to_the_menu
        @friends.add("11111", "Ash")
        manage("Edit Friends", nil)

        assert_equal ["Ash (11111)"], @friends.labels
    end
end
