require_relative "../../support/test_helper"

class RegistrationErrorsTest < Minitest::Test
    include RulesHelpers

    CLAUSE_ERROR = "Pikachu1 and Pikachu2 can't both be Pikachu.".freeze

    def setup
        create_species(id: :PIKACHU)
        @party = [make_pokemon(:PIKACHU, name: "Pikachu1"), make_pokemon(:PIKACHU, name: "Pikachu2")]
    end

    def species_clause(min, max) = PokemonRuleSet.new.setNumberRange(min, max).addTeamRule(SpeciesClause.new)

    def test_they_say_why_no_team_is_valid
        assert_equal [CLAUSE_ERROR], species_clause(2, 2).registrationErrors(@party)
    end

    def test_a_party_bigger_than_the_team_is_not_a_problem
        @party.push(make_pokemon(:PIKACHU, name: "Pikachu3"))
        errors = species_clause(2, 2).registrationErrors(@party)

        assert_equal [CLAUSE_ERROR, "Pikachu1 and Pikachu3 can't both be Pikachu.",
                      "Pikachu2 and Pikachu3 can't both be Pikachu."], errors
    end

    def test_a_party_too_small_is_told_how_many_are_needed
        assert_includes species_clause(3, 6).registrationErrors(@party), "3 Pokémon are needed."
    end
end

# Both screens that pick a team, up to where they refuse one. The Cable Club's returns
# party positions and the Battle Frontier's returns Pokémon, but they refuse alike.
class TeamEntryRefusalTest < Minitest::Test
    include RulesHelpers

    # Answers each choice of party slot in turn. Like the real scene, it can only show a
    # message once started.
    class Scene
        attr_reader :shown

        def initialize(choices)
            @choices = choices
        end

        def pbStartScene(*) = @shown = []
        def pbDisplay(text) = @shown.push(text)
        def pbChoosePokemon = @choices.shift
        def pbAnnotate(*) = nil
        def pbSetHelpText(*) = nil
        def pbEndScene = nil
    end

    SCREENS = %i[pbPokemonMultipleEntryScreenOrder pbPokemonMultipleEntryScreenEx].freeze
    CONFIRM = Settings::MAX_PARTY_SIZE

    def setup
        create_species(id: :PIKACHU)
        @party = [make_pokemon(:PIKACHU)]
    end

    # What each screen returned, showed in its scene, and showed in message boxes.
    def refusals(minimum, choices)
        SCREENS.map do |entry|
            scene = Scene.new(choices.dup)
            screen = PokemonPartyScreen.new(scene, @party)
            messages = []
            ret = screen.stub(:pbMessage, ->(text, *) { messages.push(text) }) do
                screen.public_send(entry, PokemonRuleSet.new.setNumberRange(minimum, 6))
            end
            [ret, scene.shown, messages]
        end
    end

    def test_a_party_with_no_valid_team_is_refused_before_the_scene_starts
        refusal = [nil, nil, ["I'm sorry, you do not have a valid Pokémon team with these rules.",
                              "Issues:\n- 2 Pokémon are needed."]]

        assert_equal [refusal, refusal], refusals(2, [])
    end

    def test_confirming_an_invalid_team_lists_its_issues
        refusal = [nil, ["I'm sorry, this team isn't allowed."], ["Issues:\n- Choose a Pokémon."]]

        assert_equal [refusal, refusal], refusals(1, [CONFIRM, -1])
    end
end
