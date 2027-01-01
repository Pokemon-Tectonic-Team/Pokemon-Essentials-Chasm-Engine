require_relative "../support/test_helper"
require "fileutils"
require "tmpdir"

class SaveDataTest < Minitest::Test
    def setup
        @dir = Dir.mktmpdir("savedata")
        @path = File.join(@dir, "Game.rxdata")
        @values = SaveData.instance_variable_get(:@values)
        @original = @values.dup
        @values.replace([])
        @conversions = SaveData.instance_variable_get(:@conversions)
        SaveData.instance_variable_set(:@conversions, { essentials: {}, game: {} })
    end

    def teardown
        @values.replace(@original)
        SaveData.instance_variable_set(:@conversions, @conversions)
        FileUtils.remove_entry(@dir)
    end

    def test_exists_reads_the_save_path
        File.stub(:file?, ->(path) { path == SaveData::FILE_PATH }) do
            assert_predicate SaveData, :exists?
        end
        File.stub(:file?, false) do
            refute_predicate SaveData, :exists?
        end
    end

    def test_get_data_from_file_reads_a_hash_save
        File.binwrite(@path, Marshal.dump({ player: "Val" }))

        assert_equal({ player: "Val" }, SaveData.get_data_from_file(@path))
    end

    def test_get_data_from_file_collects_pre_v19_streams
        File.binwrite(@path, Marshal.dump("first") + Marshal.dump("second"))

        assert_equal ["first", "second"], SaveData.get_data_from_file(@path)
    end

    def test_get_data_from_file_needs_a_string_path
        assert_raises(ArgumentError) { SaveData.get_data_from_file(42) }
    end

    def test_to_hash_format_selects_each_values_old_data
        SaveData.register(:test_value) do
            save_value { 1 }
            load_value { |_v| nil }
            from_old_format { |old| old[1] }
        end

        assert_equal({ test_value: "second" }, SaveData.to_hash_format(["first", "second"]))
    end

    def test_to_hash_format_skips_values_with_no_old_data
        SaveData.register(:test_value) do
            save_value { 1 }
            load_value { |_v| nil }
            from_old_format { |_old| nil }
        end

        assert_empty SaveData.to_hash_format(["first"])
    end

    def test_save_to_file_marshals_the_compiled_values
        SaveData.register(:test_value) do
            save_value { 42 }
            load_value { |_v| nil }
        end
        SaveData.save_to_file(@path)

        assert_equal({ test_value: 42 }, Marshal.load(File.binread(@path))) # rubocop:disable Security/MarshalLoad -- the file the test just wrote
    end

    def test_save_backup_writes_the_bak_file
        SaveData.register(:test_value) do
            save_value { 42 }
            load_value { |_v| nil }
        end
        SaveData.save_backup(@path)

        assert_equal({ test_value: 42 }, Marshal.load(File.binread("#{@path}.bak"))) # rubocop:disable Security/MarshalLoad -- the file the test just wrote
    end

    def test_delete_file_removes_the_save_and_its_backup
        File.binwrite(@path, "save")
        File.binwrite("#{@path}.bak", "backup")
        SaveData.delete_file(@path)

        refute_path_exists @path
        refute_path_exists "#{@path}.bak"
    end

    def test_delete_file_copes_without_a_backup
        File.binwrite(@path, "save")
        SaveData.delete_file(@path)

        refute_path_exists @path
    end

    def test_read_from_file_leaves_an_old_save_unconverted_by_default
        File.binwrite(@path, Marshal.dump({ game_version: "0.0.0", player: "kept" }))

        assert_equal({ game_version: "0.0.0", player: "kept" }, SaveData.read_from_file(@path))
    end

    def test_read_from_file_converts_a_pre_v19_array_save
        SaveData.register(:test_value) do
            save_value { 1 }
            load_value { |_v| nil }
            from_old_format { |old| old[0] }
        end
        File.binwrite(@path, Marshal.dump("old"))

        assert_equal({ test_value: "old" }, SaveData.read_from_file(@path))
    end

    def test_read_from_file_converts_and_resaves_an_old_save
        SaveData.register_conversion(:test_conversion) do
            game_version Settings::GAME_VERSION
            to_all { |data| data[:converted] = true }
        end
        File.binwrite(@path, Marshal.dump({ essentials_version: "19.1", game_version: "0.0.0", kept: true }))
        SaveData.stub(:removeIllegalElementsFromAllPokemon, ->(_data) { false }) do
            data = SaveData.read_from_file(@path, true)

            assert_equal [Settings::GAME_VERSION, true], [data[:game_version], data[:converted]]
        end
        assert_equal Settings::GAME_VERSION, Marshal.load(File.binread(@path))[:game_version] # rubocop:disable Security/MarshalLoad -- the file the test just wrote
    end

    def test_read_from_file_resaves_when_illegal_elements_were_removed
        File.binwrite(@path, Marshal.dump({ essentials_version: "19.1", game_version: "0.0.0" }))
        SaveData.stub(:removeIllegalElementsFromAllPokemon, ->(data) { data[:cleaned] = true }) do
            SaveData.read_from_file(@path, true)
        end

        assert Marshal.load(File.binread(@path))[:cleaned] # rubocop:disable Security/MarshalLoad -- the file the test just wrote
    end
end
