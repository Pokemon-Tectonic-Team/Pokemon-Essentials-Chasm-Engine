require_relative "../../../support/test_helper"

# The Battle Guide lists battleGuideMainHash, then opens the section method its
# battleGuideMainDirectory entry names (BattleGuide.rb).
class BattleGuideTextTest < Minitest::Test
    def sections
        battleGuideMainDirectory.values.map { |entry| entry[1] }
    end

    def test_each_directory_entry_is_a_description_and_a_section_method
        malformed = battleGuideMainDirectory.reject do |heading, (description, section)|
            heading.is_a?(String) && description.is_a?(String) && section.is_a?(Symbol) && respond_to?(section, true)
        end

        assert_empty malformed
    end

    def test_each_section_is_a_nonempty_list_of_titled_texts
        malformed = sections.reject do |section|
            entries = send(section)
            entries.is_a?(Hash) && !entries.empty? &&
                entries.all? { |title, text| title.is_a?(String) && text.is_a?(String) && !title.empty? && !text.empty? }
        end

        assert_empty malformed
    end

    def test_every_section_method_is_listed_in_the_directory
        defined = Object.private_instance_methods.grep(/\AbattleGuide\w+Hash\z/) - [:battleGuideMainHash]

        assert_empty defined - sections
    end

    def test_the_main_hash_maps_each_heading_to_its_description_in_order
        expected = battleGuideMainDirectory.transform_values(&:first)

        assert_equal expected.to_a, battleGuideMainHash.to_a
    end

    def test_the_legendary_abilities_section_explains_eon_assist_and_eon_dew
        entries = battleGuideLegendaryAbilitiesHash

        assert_equal ["Latias/Latios: Eon Assist", "Eon Assist: Eon Dew"], entries.keys.grep(/Eon/)
    end
end
