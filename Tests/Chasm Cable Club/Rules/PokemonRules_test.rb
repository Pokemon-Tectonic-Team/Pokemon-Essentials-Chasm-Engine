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

    # The baby and unevolved form rules cache what they work out about each species in globals.
    def teardown
        $babySpeciesData.clear
        $canEvolve.clear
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

    def test_banned_item_restriction_finds_and_names_a_banned_second_item
        create_item(id: :LEFTOVERS)
        holder = make_pokemon(:PIKACHU, name: "Holder", item: :LEFTOVERS)
        holder.giveItem(:SOULDEW)
        rule = BannedItemRestriction.new(:SOULDEW)

        refute rule.isValid?(holder)
        assert_equal ["Holder is holding Soul Dew, which isn't allowed."], rule.errorMessage(holder)
    end

    def test_banned_item_restriction_allows_other_items_and_none
        create_item(id: :LEFTOVERS)
        pokemon = [make_pokemon(:PIKACHU, item: :LEFTOVERS), make_pokemon(:PIKACHU)]

        assert_equal([true, true], pokemon.map { |pkmn| BannedItemRestriction.new(:SOULDEW).isValid?(pkmn) })
    end

    def test_maximum_level_restriction_shows_the_level
        tall = make_pokemon(:PIKACHU, name: "Tall", level: 65)

        assert_equal ["Tall is level 65, above the maximum of 50."], MaximumLevelRestriction.new(50).errorMessage(tall)
    end

    def test_level_restrictions_allow_the_limit_itself
        team = [49, 50, 51].map { |level| make_pokemon(:PIKACHU, level: level) }
        allowed = [MinimumLevelRestriction, MaximumLevelRestriction].map { |rule| team.map { |pkmn| rule.new(50).isValid?(pkmn) } }

        assert_equal [[false, true, true], [true, true, false]], allowed
    end

    def test_minimum_level_restriction_shows_the_level
        small = make_pokemon(:PIKACHU, name: "Small", level: 5)

        assert_equal ["Small is level 5, below the minimum of 10."], MinimumLevelRestriction.new(10).errorMessage(small)
    end

    def test_no_legendary_restriction_refuses_legendaries_and_empty_slots
        allowed = [make_pokemon(:PIKACHU), make_pokemon(:ARCEUS), nil].map { |pkmn| NoLegendaryRestriction.new.isValid?(pkmn) }

        assert_equal [true, false, false], allowed
    end

    # Species heights and weights are in tenths of the rules' units.
    def test_height_restriction_allows_up_to_its_limit_in_metres
        create_species(id: :SHORT, height: 15)
        create_species(id: :LONG, height: 16)
        rule = HeightRestriction.new(1.5)
        long = make_pokemon(:LONG, name: "Longy")

        assert_equal [true, false], [rule.isValid?(make_pokemon(:SHORT)), rule.isValid?(long)]
        assert_equal ["Longy is 1.6m tall, taller than the 1.5m maximum."], rule.errorMessage(long)
    end

    def test_weight_restriction_allows_up_to_its_limit_in_kilograms
        create_species(id: :LIGHT, weight: 205)
        create_species(id: :HEAVY, weight: 206)
        rule = WeightRestriction.new(20.5)
        heavy = make_pokemon(:HEAVY, name: "Heft")

        assert_equal [true, false], [rule.isValid?(make_pokemon(:LIGHT)), rule.isValid?(heavy)]
        assert_equal ["Heft weighs 20.6kg, heavier than the 20.5kg maximum."], rule.errorMessage(heavy)
    end

    def test_baby_restriction_allows_only_the_first_of_a_line
        create_line
        raichu = make_pokemon(:RAICHU, name: "Rai")
        rule = BabyRestriction.new

        assert_equal [true, true, false], [rule.isValid?(make_pokemon(:PICHU)), rule.isValid?(make_pokemon(:TAUROS)), rule.isValid?(raichu)]
        assert_equal ["Rai isn't Raichu's baby form, which isn't allowed."], rule.errorMessage(raichu)
    end

    def test_unevolved_form_restriction_allows_only_a_first_form_that_evolves
        create_line
        team = %i[PICHU RAICHU TAUROS].map { |species| make_pokemon(species) }
        rule = UnevolvedFormRestriction.new

        assert_equal([true, false, false], team.map { |pkmn| rule.isValid?(pkmn) })
        assert_equal([["Raichu isn't an evolvable baby-form Pokémon."], ["Tauros's species has no further evolutions to grow into."]],
            team.last(2).map { |pkmn| rule.errorMessage(pkmn) })
    end

    def test_form_restrictions_answer_the_same_from_their_cache
        create_line
        team = %i[PICHU RAICHU TAUROS].map { |species| make_pokemon(species) }
        rules = [BabyRestriction.new, UnevolvedFormRestriction.new]
        first, second = Array.new(2) { rules.map { |rule| team.map { |pkmn| rule.isValid?(pkmn) } } }

        assert_equal [[true, false, true], [true, false, false]], first
        assert_equal first, second
    end

    def test_species_lists_allow_or_ban_the_species_named
        team = [make_pokemon(:PIKACHU), make_pokemon(:ARCEUS)]
        allowed = [SpeciesRestriction, BannedSpeciesRestriction].map { |rule| team.map { |pkmn| rule.new(:PIKACHU).isValid?(pkmn) } }

        assert_equal [[true, false], [false, true]], allowed
    end

    def test_species_lists_name_the_pokemon_and_its_species
        sparky = make_pokemon(:PIKACHU, name: "Sparky")

        assert_equal ["Sparky (Pikachu) isn't one of the allowed species."], SpeciesRestriction.new(:ARCEUS).errorMessage(sparky)
        assert_equal ["Sparky's species (Pikachu) isn't allowed."], BannedSpeciesRestriction.new(:PIKACHU).errorMessage(sparky)
    end

    def test_items_disallowed_clause_refuses_any_item_and_names_it
        holder = make_pokemon(:PIKACHU, name: "Holder", item: :SOULDEW)
        rule = ItemsDisallowedClause.new

        assert_equal [true, false], [rule.isValid?(make_pokemon(:PIKACHU)), rule.isValid?(holder)]
        assert_equal ["Holder is holding Soul Dew, but holding items isn't allowed."], rule.errorMessage(holder)
    end

    def test_move_restrictions_refuse_only_pokemon_knowing_a_banned_move
        team = [make_pokemon(:PIKACHU, moves: [:THUNDERBOLT]), make_pokemon(:ARCEUS, moves: %i[THUNDERBOLT JUDGMENT])]
        allowed = [BannedMoveRestriction.new(:JUDGMENT), PrimevalMoveRestriction.new].map { |rule| team.map { |pkmn| rule.isValid?(pkmn) } }

        assert_equal [[true, false]] * 2, allowed
    end

    private

    # Pichu evolves into Raichu, and Tauros doesn't evolve.
    def create_line
        create_species(id: :PICHU, evolutions: [[:RAICHU, :Level, 20, false]])
        create_species(id: :RAICHU, evolutions: [[:PICHU, :Level, 20, true]])
        create_species(id: :TAUROS)
    end
end
