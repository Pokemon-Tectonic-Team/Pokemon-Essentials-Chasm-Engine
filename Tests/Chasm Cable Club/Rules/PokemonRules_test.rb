require_relative "../../support/test_helper"

class PokemonRulesTest < Minitest::Test
    include RulesHelpers

    def setup
        create_species(id: :PIKACHU)
        create_species(id: :ARCEUS, flags: ["Legendary"])
        create_move(id: :JUDGMENT, flags: ["Empowered"], total_pp: 10)
        create_move(id: :THUNDERBOLT, total_pp: 15)
        create_item(id: :SOULDEW, name: "Soul Dew")
    end

    def test_every_listed_rule_has_builder_metadata
        assert_builder_metadata PokemonRuleMetadata.classes
    end

    def test_no_legendary_restriction_names_the_legendary
        assert_equal ["Arceus is a legendary Pokémon, which isn't allowed."],
            NoLegendaryRestriction.new.errorMessage(make_pokemon(:ARCEUS))
    end

    def test_primeval_move_restriction_names_the_primeval_move
        arceus = make_pokemon(:ARCEUS, name: "Arcy", moves: [:JUDGMENT, :THUNDERBOLT])

        assert_equal ["Arcy knows Judgment, a Primeval move, which isn't allowed."], PrimevalMoveRestriction.new.errorMessage(arceus)
    end

    def test_banned_move_restriction_names_every_banned_move_known
        arceus = make_pokemon(:ARCEUS, name: "Arcy", moves: [:JUDGMENT, :THUNDERBOLT])

        assert_equal ["Arcy knows Judgment, which isn't allowed.", "Arcy knows Thunderbolt, which isn't allowed."],
            BannedMoveRestriction.new(:JUDGMENT, :THUNDERBOLT).errorMessage(arceus).sort
    end

    def test_banned_item_restriction_names_the_item
        holder = make_pokemon(:PIKACHU, name: "Holder", item: :SOULDEW)

        assert_equal ["Holder is holding Soul Dew, which isn't allowed."], BannedItemRestriction.new(:SOULDEW).errorMessage(holder)
    end

    def test_maximum_level_restriction_shows_the_level
        tall = make_pokemon(:PIKACHU, name: "Tall", level: 65)

        assert_equal ["Tall is level 65, above the maximum of 50."], MaximumLevelRestriction.new(50).errorMessage(tall)
    end
end
