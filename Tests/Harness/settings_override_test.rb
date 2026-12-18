require_relative "../support/test_helper"

class SettingsOverrideTest < Minitest::Test
    def test_the_block_sees_the_value_given
        assert_equal "9.9.9", with_setting(:GAME_VERSION, "9.9.9") { Settings::GAME_VERSION }
    end

    def test_the_original_value_comes_back_after_the_block
        original = Settings::GAME_VERSION
        with_setting(:GAME_VERSION, "9.9.9") { nil }

        assert_equal original, Settings::GAME_VERSION
    end

    def test_the_original_value_comes_back_when_the_block_raises
        original = Settings::GAME_VERSION
        assert_raises(RuntimeError) { with_setting(:GAME_VERSION, "9.9.9") { raise "failed" } }

        assert_equal original, Settings::GAME_VERSION
    end

    def test_another_module_s_setting_can_be_swapped
        original = CableClub::ENABLE_RECORD_MIXER
        seen = with_setting(:ENABLE_RECORD_MIXER, !original, owner: CableClub) { CableClub::ENABLE_RECORD_MIXER }

        assert_equal [!original, original], [seen, CableClub::ENABLE_RECORD_MIXER]
    end

    def test_a_setting_that_does_not_exist_is_refused
        assert_raises(HarnessError) { with_setting(:NOT_A_SETTING, true) { nil } }
        refute Settings.const_defined?(:NOT_A_SETTING, false)
    end
end
