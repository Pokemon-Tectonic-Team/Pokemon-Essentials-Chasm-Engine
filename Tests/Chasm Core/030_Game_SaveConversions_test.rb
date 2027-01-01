require_relative "../support/test_helper"

class GameSaveConversionsTest < Minitest::Test
    # A game_player stand-in; the conversion reads Game_Map's tile size and derives the real
    # move speed through get_speed_from_speed_index, which a test stubs.
    class ConversionPlayer
        attr_accessor :width, :height, :sprite_size, :pattern_surf, :lock_pattern, :move_speed, :move_speed_real

        def initialize(move_speed)
            @move_speed = move_speed
        end

        def get_speed_from_speed_index(_index)
            raise "get_speed_from_speed_index needs a stub"
        end
    end

    class ConversionBag
        attr_reader :pockets, :registeredItems

        def initialize(pockets, registered_items)
            @pockets = pockets
            @registeredItems = registered_items
        end

        def registeredIndex
            return nil
        end
    end

    class ConversionMetadata
        attr_accessor :bridge, :encounter_version, :pcItemStorage, :mailbox, :phoneNumbers, :partner,
                      :daycare, :roamPokemon, :purifyChamber, :hallOfFame, :triads

        def initialize
            @phoneNumbers = []
            @purifyChamber = PurifyChamber.new
        end

        class PurifyChamber
            attr_reader :sets

            def initialize
                @sets = []
            end
        end
    end

    def conversion(id)
        conversions = SaveData.instance_variable_get(:@conversions)
        return conversions.values.flat_map { |by_version| by_version.values.flatten }.find { |c| c.id == id }
    end

    def test_define_versions_adds_the_missing_versions
        save_data = {}
        conversion(:v19_define_versions).run(save_data)

        assert_equal({ essentials_version: Essentials::VERSION, game_version: Settings::GAME_VERSION }, save_data)
    end

    def test_define_versions_keeps_existing_versions
        save_data = { essentials_version: "19", game_version: "0.5.0" }
        conversion(:v19_define_versions).run(save_data)

        assert_equal({ essentials_version: "19", game_version: "0.5.0" }, save_data)
    end

    # The regression for the real-move-speed fix: the conversion must derive move_speed_real
    # from move_speed, not leave the old speed index in place.
    def test_converting_the_player_sets_the_real_move_speed
        player = ConversionPlayer.new(4)
        player.stub(:get_speed_from_speed_index, ->(index) { index + 10 }) do
            conversion(:v19_convert_game_player).run_single(player, :game_player)
        end

        assert_equal 14, player.move_speed_real
    end

    def test_converting_the_player_sets_the_sprite_defaults
        player = ConversionPlayer.new(4)
        player.stub(:get_speed_from_speed_index, ->(_) { 8 }) do
            conversion(:v19_convert_game_player).run_single(player, :game_player)
        end

        assert_attributes({ width: 1, height: 1, sprite_size: [Game_Map::TILE_WIDTH, Game_Map::TILE_HEIGHT],
                            pattern_surf: 0, lock_pattern: false }, player)
    end

    def test_converting_the_player_keeps_existing_pattern_settings
        player = ConversionPlayer.new(4)
        player.pattern_surf = 2
        player.lock_pattern = true
        player.stub(:get_speed_from_speed_index, ->(_) { 8 }) do
            conversion(:v19_convert_game_player).run_single(player, :game_player)
        end

        assert_attributes({ pattern_surf: 2, lock_pattern: true }, player)
    end

    def test_converting_the_bag_keeps_known_items_and_drops_unknown_ones
        create_item(id: :POTION)
        bag = ConversionBag.new([[[:POTION, 2], [:MISSING, 1], nil, [0, 1]]], [:POTION, :MISSING, 0, nil])
        conversion(:v19_convert_bag).run_single(bag, :bag)

        assert_equal [[[:POTION, 2], [0, 1]]], bag.pockets
        assert_equal [:POTION], bag.registeredItems
    end

    def test_converting_metadata_adds_the_encounter_defaults
        global = ConversionMetadata.new
        conversion(:v19_convert_global_metadata).run_single(global, :global_metadata)

        assert_attributes({ bridge: 0, encounter_version: 0 }, global)
    end

    def test_converting_metadata_resolves_pc_item_ids
        create_item(id: :POTION)
        global = ConversionMetadata.new
        global.pcItemStorage = Struct.new(:items).new([[:POTION, 2], [:MISSING, 1]])
        conversion(:v19_convert_global_metadata).run_single(global, :global_metadata)

        assert_equal [[:POTION, 2]], global.pcItemStorage.items
    end

    def test_fixing_phone_contacts_resolves_the_trainer_type
        GameData::TrainerType.register({ id: :YOUNGSTER })
        global = ConversionMetadata.new
        contact = ["Joey", "YOUNGSTER", 0, 0, 0, 0, 0, 0]
        global.phoneNumbers = [contact]
        conversion(:v19_1_fix_phone_contacts).run_single(global, :global_metadata)

        assert_equal :YOUNGSTER, contact[1]
    end
end
