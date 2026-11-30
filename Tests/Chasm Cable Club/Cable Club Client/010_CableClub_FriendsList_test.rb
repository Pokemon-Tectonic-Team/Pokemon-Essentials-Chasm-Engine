require_relative "../../support/test_helper"

# The friends list itself; the menus in the same file aren't covered.
class CableClubFriendsListTest < Minitest::Test
    def test_an_id_is_exactly_five_digits
        ids = ["12345", "00007", "1234", "123456", "12a45", "", nil]

        assert_equal(["12345", "00007"], ids.select { |id| CableClubFriendsList.valid_id?(id) })
    end

    def test_a_new_list_is_empty
        assert_empty CableClubFriendsList.new
    end

    def test_an_added_friend_is_found_by_id
        list = CableClubFriendsList.new
        list.add("12345", "Ash")

        assert_equal [false, true, "Ash", [["12345", "Ash"]]], [list.empty?, list.include?("12345"), list.name_for("12345"), list.to_a]
    end

    def test_adding_an_id_again_replaces_its_name
        list = CableClubFriendsList.new
        list.add("12345", "Ash")
        list.add("12345", "Red")

        assert_equal [["12345", "Red"]], list.to_a
    end

    def test_renaming_keeps_the_id
        list = CableClubFriendsList.new
        list.add("12345", "Ash")
        list.rename("12345", "Red")

        assert_equal [["12345", "Red"]], list.to_a
    end

    def test_changing_an_id_keeps_the_name
        list = CableClubFriendsList.new
        list.add("12345", "Ash")
        list.update_id("12345", "54321")

        assert_equal [["54321", "Ash"]], list.to_a
    end

    # The menu asks before changing an id to one already listed.
    def test_changing_an_id_to_a_listed_one_replaces_that_friend
        list = CableClubFriendsList.new
        list.add("11111", "Ash")
        list.add("22222", "Misty")
        list.update_id("11111", "22222")

        assert_equal [["22222", "Ash"]], list.to_a
    end

    def test_removing_the_only_friend_empties_the_list
        list = CableClubFriendsList.new
        list.add("12345", "Ash")
        list.remove("12345")

        assert_empty list
    end

    def test_friends_are_listed_in_the_order_added
        list = CableClubFriendsList.new
        list.add("11111", "Ash")
        list.add("22222", "Misty")
        list.add("33333", "Brock")

        assert_equal ["11111", "22222", "33333"], list.to_a.map(&:first)
    end
end
