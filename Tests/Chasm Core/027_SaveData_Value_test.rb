require_relative "../support/test_helper"

class SaveDataValueTest < Minitest::Test
    def setup
        @values = SaveData.instance_variable_get(:@values)
        @original = @values.dup
        @values.replace([])
    end

    def teardown
        @values.replace(@original)
    end

    def register_test_value(&)
        SaveData.register(:test_value, &)
        return @values.last
    end

    def test_register_needs_a_block
        assert_raises(ArgumentError) { SaveData.register(:test_value) }
    end

    def test_register_needs_a_symbol_id
        assert_raises(ArgumentError) { SaveData.register("test_value") { save_value { 1 } } }
    end

    def test_a_value_needs_a_save_proc
        error = assert_raises(RuntimeError) { SaveData.register(:test_value) { load_value { |_v| nil } } }

        assert_match(/No save_value defined/, error.message)
    end

    def test_a_value_needs_a_load_proc
        error = assert_raises(RuntimeError) { SaveData.register(:test_value) { save_value { 1 } } }

        assert_match(/No load_value defined/, error.message)
    end

    # The save/load blocks run with the Value as self, so they keep their state in the test's
    # locals, which the blocks capture.
    def test_save_and_load_round_trip_the_value
        stored = 42
        loaded = nil
        value = register_test_value do
            save_value { stored }
            load_value { |v| loaded = v }
        end

        assert_equal 42, value.save
        value.load(7)

        assert_equal 7, loaded
    end

    def test_loading_a_wrong_class_is_refused
        value = register_test_value do
            ensure_class :Integer
            save_value { 1 }
            load_value { |_v| nil }
        end

        assert_raises(SaveData::InvalidValueError) { value.load("text") }
    end

    def test_saving_a_wrong_class_is_refused
        value = register_test_value do
            ensure_class :Integer
            save_value { "text" }
            load_value { |_v| nil }
        end

        assert_raises(SaveData::InvalidValueError) { value.save }
    end

    def test_an_ensured_class_accepts_its_own_class
        loaded = nil
        value = register_test_value do
            ensure_class :Integer
            save_value { 1 }
            load_value { |v| loaded = v }
        end
        value.load(42)

        assert_equal 42, loaded
    end

    def test_valid_checks_the_ensured_class
        value = register_test_value do
            ensure_class :Integer
            save_value { 1 }
            load_value { |_v| nil }
        end

        assert value.valid?(1)
        refute value.valid?("text")
    end

    def test_without_an_ensured_class_anything_is_valid
        value = register_test_value do
            save_value { 1 }
            load_value { |_v| nil }
        end

        assert value.valid?(nil)
    end

    def test_a_new_game_value_loads_when_defined
        loaded = nil
        value = register_test_value do
            save_value { 1 }
            load_value { |v| loaded = v }
            new_game_value { 99 }
        end

        assert_predicate value, :has_new_game_proc?
        value.load_new_game_value

        assert_equal 99, loaded
    end

    def test_a_new_game_value_is_needed_to_load_one
        value = register_test_value do
            save_value { 1 }
            load_value { |_v| nil }
        end

        refute_predicate value, :has_new_game_proc?
        assert_raises(RuntimeError) { value.load_new_game_value }
    end

    def test_bootup_is_off_unless_declared
        plain = register_test_value do
            save_value { 1 }
            load_value { |_v| nil }
        end
        SaveData.register(:bootup_value) do
            load_in_bootup
            save_value { 1 }
            load_value { |_v| nil }
        end

        refute_predicate plain, :load_in_bootup?
        assert_predicate @values.last, :load_in_bootup?
    end

    # The loaded flag stays unset so changing save files reloads every value
    def test_loading_leaves_the_value_unloaded_for_the_next_save
        value = register_test_value do
            save_value { 1 }
            load_value { |_v| nil }
        end
        value.load(1)

        refute_predicate value, :loaded?
    end

    def test_old_format_data_is_nil_without_a_proc
        value = register_test_value do
            save_value { 1 }
            load_value { |_v| nil }
        end

        assert_nil value.get_from_old_format(["data"])
    end

    def test_old_format_data_comes_from_the_proc
        value = register_test_value do
            save_value { 1 }
            load_value { |_v| nil }
            from_old_format { |old| old[1] }
        end

        assert_equal "second", value.get_from_old_format(["first", "second"])
    end

    def test_load_all_values_loads_each_value_and_fills_missing_ones
        loaded = nil
        missing = nil
        register_test_value do
            save_value { 1 }
            load_value { |v| loaded = v }
        end
        SaveData.register(:missing_value) do
            save_value { 1 }
            load_value { |v| missing = v }
            new_game_value { 99 }
        end
        SaveData.load_all_values({ test_value: 7 })

        assert_equal [7, 99], [loaded, missing]
    end

    def test_load_bootup_values_loads_only_bootup_values
        loaded = nil
        bootup = nil
        register_test_value do
            save_value { 1 }
            load_value { |v| loaded = v }
        end
        SaveData.register(:bootup_value) do
            load_in_bootup
            save_value { 1 }
            load_value { |v| bootup = v }
        end
        SaveData.load_bootup_values({ test_value: 7, bootup_value: 8 })

        assert_nil loaded
        assert_equal 8, bootup
    end

    def test_initialize_bootup_values_loads_the_new_game_values_of_bootup_values
        loaded = nil
        bootup = nil
        register_test_value do
            save_value { 1 }
            load_value { |v| loaded = v }
            new_game_value { 99 }
        end
        SaveData.register(:bootup_value) do
            load_in_bootup
            save_value { 1 }
            load_value { |v| bootup = v }
            new_game_value { 88 }
        end
        SaveData.initialize_bootup_values

        assert_nil loaded
        assert_equal 88, bootup
    end

    def test_load_new_game_values_loads_every_new_game_value
        loaded = nil
        register_test_value do
            save_value { 1 }
            load_value { |v| loaded = v }
            new_game_value { 99 }
        end
        SaveData.load_new_game_values

        assert_equal 99, loaded
    end

    def test_compile_save_hash_collects_each_values_save
        register_test_value do
            save_value { 42 }
            load_value { |_v| nil }
        end

        assert_equal({ test_value: 42 }, SaveData.compile_save_hash)
    end

    def test_valid_checks_every_value
        register_test_value do
            ensure_class :Integer
            save_value { 1 }
            load_value { |_v| nil }
        end

        assert SaveData.valid?({ test_value: 1 })
        refute SaveData.valid?({ test_value: "text" })
    end

    def test_change_filepath_replaces_the_constant
        original = SaveData::FILE_PATH
        SaveData.changeFILEPATH("other.rxdata")

        assert_equal "other.rxdata", SaveData::FILE_PATH
    ensure
        SaveData.send(:remove_const, :FILE_PATH)
        SaveData.const_set(:FILE_PATH, original)
    end

    def test_change_filepath_with_nil_keeps_the_path
        original = SaveData::FILE_PATH
        SaveData.changeFILEPATH(nil)

        assert_equal original, SaveData::FILE_PATH
    end
end
