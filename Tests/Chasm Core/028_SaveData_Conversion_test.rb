require_relative "../support/test_helper"
require "fileutils"
require "tmpdir"

class SaveDataConversionTest < Minitest::Test
    def setup
        @dir = Dir.mktmpdir("conversions")
        @conversions = SaveData.instance_variable_get(:@conversions)
        SaveData.instance_variable_set(:@conversions, { essentials: {}, game: {} })
    end

    def teardown
        SaveData.instance_variable_set(:@conversions, @conversions)
        FileUtils.remove_entry(@dir)
    end

    def register_conversion(id, &)
        SaveData.register_conversion(id, &)
        conversions = SaveData.instance_variable_get(:@conversions)
        return conversions.values.flat_map { |by_version| by_version.values.flatten }.find { |c| c.id == id }
    end

    def test_a_conversion_needs_a_condition
        error = assert_raises(RuntimeError) { SaveData.register_conversion(:no_condition) { to_all { |_d| nil } } }

        assert_match(/missing a condition/, error.message)
    end

    def test_a_conversion_takes_only_one_condition
        error = assert_raises(RuntimeError) do
            SaveData.register_conversion(:two_conditions) do
                essentials_version 19
                game_version "1.0.0"
            end
        end

        assert_match(/Multiple conditions/, error.message)
    end

    def test_should_run_only_below_the_trigger_version
        conversion = register_conversion(:test) { game_version "1.1.0" }

        assert conversion.should_run?("1.0.0")
        refute conversion.should_run?("1.1.0")
        refute conversion.should_run?("2.0.0")
    end

    def test_run_converts_the_named_value
        conversion = register_conversion(:test) do
            game_version "1.0.0"
            to_value(:counter) { |v| v[:count] += 1 }
        end
        save_data = { counter: { count: 1 } }
        conversion.run(save_data)

        assert_equal 2, save_data[:counter][:count]
    end

    def test_run_needs_the_named_value_in_the_save
        conversion = register_conversion(:test) do
            game_version "1.0.0"
            to_value(:counter) { |_v| nil }
        end

        assert_raises(RuntimeError) { conversion.run({}) }
    end

    def test_to_all_receives_the_whole_save
        conversion = register_conversion(:test) do
            game_version "1.0.0"
            to_all { |data| data[:added] = true }
        end
        save_data = {}
        conversion.run(save_data)

        assert save_data[:added]
    end

    def test_run_single_converts_only_the_matching_key
        conversion = register_conversion(:test) do
            game_version "1.0.0"
            to_value(:counter) { |v| v[:count] += 1 }
            to_value(:other) { |v| v[:count] += 10 }
        end
        object = { count: 0 }
        conversion.run_single(object, :counter)

        assert_equal 1, object[:count]
    end

    def test_a_value_takes_only_one_conversion_proc
        error = assert_raises(RuntimeError) do
            SaveData.register_conversion(:test) do
                game_version "1.0.0"
                to_value(:counter) { |_v| nil }
                to_value(:counter) { |_v| nil }
            end
        end

        assert_match(/Multiple to_value definitions/, error.message)
    end

    def test_the_save_takes_only_one_all_proc
        error = assert_raises(RuntimeError) do
            SaveData.register_conversion(:test) do
                game_version "1.0.0"
                to_all { |_d| nil }
                to_all { |_d| nil }
            end
        end

        assert_match(/Multiple to_all definitions/, error.message)
    end

    def test_display_title_names_the_conversion
        conversion = register_conversion(:test) do
            game_version "1.0.0"
            display_title "Converting things"
        end

        assert_equal "Converting things", conversion.title
    end

    def test_get_conversions_sorts_by_version_and_skips_newer_saves
        register_conversion(:first) { game_version "1.0.0" }
        register_conversion(:second) { game_version "2.0.0" }

        assert_equal [:second], SaveData.get_conversions({ game_version: "1.5.0" }).map(&:id)
        assert_equal [:first, :second], SaveData.get_conversions({}).map(&:id)
    end

    def test_get_conversions_defaults_the_essentials_version_to_pre_v19
        register_conversion(:test) { essentials_version 19 }

        assert_equal [:test], SaveData.get_conversions({}).map(&:id)
        assert_empty SaveData.get_conversions({ essentials_version: "19.1" })
    end

    def test_run_conversions_without_conversions_does_nothing
        path = File.join(@dir, "Game.rxdata")

        refute SaveData.run_conversions({ game_version: "9.9.9" }, path)
        refute_path_exists "#{path}.bak"
    end

    def test_run_conversions_backs_up_converts_and_stamps_the_versions
        path = File.join(@dir, "Game.rxdata")
        register_conversion(:test) do
            game_version "1.0.0"
            to_all { |d| d[:converted] = true }
        end
        save_data = { game_version: "0.9.0" }

        assert SaveData.run_conversions(save_data, path)
        assert_equal({ converted: true, essentials_version: Essentials::VERSION, game_version: Settings::GAME_VERSION },
                     save_data.slice(:converted, :essentials_version, :game_version))
        assert_equal "0.9.0", Marshal.load(File.binread("#{path}.bak"))[:game_version] # rubocop:disable Security/MarshalLoad -- the file the conversion just wrote
    end

    def test_run_single_conversions_applies_the_matching_value_procs
        register_conversion(:test) do
            game_version "1.0.0"
            to_value(:counter) { |v| v[:count] += 1 }
            to_value(:other) { |v| v[:count] += 10 }
        end
        object = { count: 0 }
        SaveData.run_single_conversions(object, :counter, { game_version: "0.9.0" })

        assert_equal 1, object[:count]
    end
end
