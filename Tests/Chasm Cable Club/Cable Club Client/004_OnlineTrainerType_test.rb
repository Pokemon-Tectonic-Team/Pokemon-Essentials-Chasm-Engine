require_relative "../../support/test_helper"

# The look and lines a player shows other players online, until chosen.
class OnlineTrainerTypeTest < Minitest::Test
    # A new Pokédex reads the regional Dexes through $PokemonTemp, which the game loads from a file.
    PokemonTemp = Struct.new(:regionalDexes)

    def setup
        $PokemonTemp = PokemonTemp.new([])
        @player = Player.new("Luna", :PLAYER)
    end

    def teardown
        $PokemonTemp = nil
    end

    def test_a_new_player_is_seen_online_as_their_own_trainer_type_with_the_first_lines
        assert_equal [:PLAYER, 0, 0], [@player.online_trainer_type, @player.online_win_text, @player.online_lose_text]
    end

    def test_a_chosen_look_and_lines_are_kept
        @player.online_trainer_type = :ACETRAINER
        @player.online_win_text = 2
        @player.online_lose_text = 3

        assert_equal [:ACETRAINER, 2, 3], [@player.online_trainer_type, @player.online_win_text, @player.online_lose_text]
    end
end
