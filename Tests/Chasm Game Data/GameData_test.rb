require_relative "../support/test_helper"

class GameDataClassMethodsTest < Minitest::Test
    def test_register_stores_the_record_under_its_id_and_id_number
        record = GameData::Type.register({ id: :FIRE, id_number: 3 })

        assert_same record, GameData::Type::DATA[:FIRE]
        assert_same record, GameData::Type::DATA[3]
    end

    def test_register_without_an_id_number_stores_the_record_under_its_id_only
        record = GameData::Type.register({ id: :FIRE })

        assert_equal [:FIRE], GameData::Type::DATA.keys
        assert_same record, GameData::Type::DATA[:FIRE]
    end

    def test_each_yields_each_record_once_in_order_of_id_number
        GameData::Type.register({ id: :FIRE, id_number: 5 })
        GameData::Type.register({ id: :WATER, id_number: 0 })

        yielded = []
        GameData::Type.each { |type| yielded << type.id } # rubocop:disable Style/MapIntoArray -- the test drives each itself; map would test something else

        assert_equal [:WATER, :FIRE], yielded
    end

    def test_get_finds_a_record_by_id_id_number_string_or_itself
        record = GameData::Type.register({ id: :FIRE, id_number: 3 })

        found = [:FIRE, 3, "FIRE", record].map { |id| GameData::Type.get(id) }

        assert_equal [record] * 4, found
    end

    def test_an_unknown_id_raises_from_get_and_is_nil_from_try_get
        assert_raises(RuntimeError) { GameData::Type.get(:FIRE) }
        assert_nil GameData::Type.try_get(:FIRE)
        refute GameData::Type.exists?(:FIRE)
    end

    def test_nil_raises_from_get_only
        assert_raises(ArgumentError) { GameData::Type.get(nil) }
        assert_nil GameData::Type.try_get(nil)
        refute GameData::Type.exists?(nil)
    end

    # As with the randomizer's records, which are copies kept in the save file
    def test_a_record_passed_in_is_given_back_even_if_its_id_is_not_defined
        copy = GameData::Type.new({ id: :FIRE })

        assert_same copy, GameData::Type.get(copy)
    end

    def test_a_record_passed_in_exists_only_if_its_id_is_defined
        copy = GameData::Type.new({ id: :FIRE })

        refute GameData::Type.exists?(copy)
        GameData::Type.register({ id: :FIRE })

        assert GameData::Type.exists?(copy)
    end

    def test_an_id_of_the_wrong_kind_raises
        %i[get try_get exists?].each do |lookup|
            assert_raises(ArgumentError) { GameData::Type.public_send(lookup, 1.5) }
        end
    end

    def test_data_known_only_by_symbol_refuses_an_id_number
        record = GameData::Ability.register({ id: :BLAZE })

        assert_same record, GameData::Ability.get("BLAZE")
        assert_raises(ArgumentError) { GameData::Ability.get(1) }
    end

    def test_data_known_only_by_id_number_refuses_a_symbol
        data_class = new_data_class(GameData::ClassMethodsIDNumbers)
        record = data_class.register({ id: 4 })

        assert_same record, data_class.get(4)
        assert_raises(ArgumentError) { data_class.get(:FOUR) }
    end

    def test_data_known_only_by_id_number_finds_only_a_defined_number
        data_class = new_data_class(GameData::ClassMethodsIDNumbers)
        record = data_class.register({ id: 4 })

        assert_equal [true, false], [4, 5].map(&data_class.method(:exists?))
        assert_equal [record, nil], [4, 5].map(&data_class.method(:try_get))
    end

    private

    def new_data_class(class_methods)
        return Class.new do
            extend class_methods

            const_set(:DATA, {})

            def initialize(hash)
                @id = hash[:id]
            end
        end
    end
end
