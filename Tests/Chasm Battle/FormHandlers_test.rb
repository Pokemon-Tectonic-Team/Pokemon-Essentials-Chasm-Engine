require_relative "../support/test_helper"

class FormHandlersTest < Minitest::Test
    include RulesHelpers

    # The handler procs are defined at the top level, so the game methods they call run on main.
    MAIN = TOPLEVEL_BINDING.receiver

    # A Pokémon as the handlers read it: a species, a form, a name and moves.
    Mon = Struct.new(:species, :form, :name, :moves)

    def teardown
        MultipleForms.instance_variable_set(:@formSpecies, @handlers) if @handlers
    end

    # MultipleForms

    # Runs the block with an empty handler registry, put back in teardown.
    def with_empty_registry
        @handlers = MultipleForms.instance_variable_get(:@formSpecies)
        MultipleForms.instance_variable_set(:@formSpecies, SpeciesHandlerHash.new)
        yield
    end

    def test_a_conditional_registration_answers_for_each_species_it_matches
        get_form = proc { 1 }
        with_empty_registry do
            MultipleForms.registerIf(proc { |species| species.to_s.start_with?("TEST") }, { "getForm" => get_form })

            assert_equal [get_form, get_form, nil], [MultipleForms.hasFunction?(:TESTMON, "getForm"),
                                                     MultipleForms.getFunction(:TESTOTHER, "getForm"),
                                                     MultipleForms.getFunction(:TESTMON, "onSetForm")]
            refute MultipleForms.hasFunction?(:PIDGEY, "getForm")
        end
    end

    def test_a_pokemon_is_looked_up_by_its_species
        create_species(id: :PIDGEY, happiness: 0)
        get_form = proc { 1 }
        with_empty_registry do
            MultipleForms.register(:PIDGEY, { "getForm" => get_form })
            pokemon = make_pokemon(:PIDGEY)

            assert_equal [get_form, get_form], [MultipleForms.hasFunction?(pokemon, "getForm"), MultipleForms.getFunction(pokemon, "getForm")]
        end
    end

    # Spinda's spots

    # A bitmap of one colour that records each pixel read and set.
    class Bitmap
        attr_reader :read, :set

        def initialize(red, green, blue)
            @colour = [red, green, blue]
            @read = []
            @set = []
        end

        def get_pixel(x, y) = (@read << [x, y]) && Color.new(*@colour)
        def set_pixel(x, y, color) = @set << [x, y, color.red, color.green, color.blue]
    end

    def test_a_spot_tints_each_marked_pixel_as_a_clamped_two_by_two_block
        bitmap = Bitmap.new(250, 100, 50)
        drawSpot(bitmap, [[0, 1]], 2, 3, 10, -115, -5)

        assert_equal [[6, 6, 255, 0, 45], [7, 6, 255, 0, 45], [6, 7, 255, 0, 45], [7, 7, 255, 0, 45]], bitmap.set
    end

    def spinda_spots(shiny)
        bitmap = Bitmap.new(200, 200, 200)
        pbSpindaSpots(Struct.new(:aestheticsID, :shiny?).new(0x00000021, shiny), bitmap)
        bitmap
    end

    def test_spindas_first_spot_is_placed_by_the_low_bits_and_tinted_by_shininess
        normal = spinda_spots(false)
        shiny = spinda_spots(true)

        assert_equal [74, 52], normal.read.first # b=2 and a=1 offset by 33 and 25, plus spot1's first marked column (2), doubled
        assert_equal [[200, 85, 125], [125, 190, 50]], [normal.set.first.last(3), shiny.set.first.last(3)]
    end

    # Per-species handlers

    def test_random_creation_forms_cover_each_species_range
        forms = MAIN.stub(:rand, ->(n) { n - 1 }) do
            %i[BASCULIN ORICORIO MINIOR].map { |species| MultipleForms.call("getFormOnCreation", Mon.new(species)) }
        end

        assert_equal [1, 3, 6], forms
    end

    def test_kyurems_fused_forms_glow_on_entering_battle
        forms = [0, 1, 2].map { |form| MultipleForms.call("getFormOnEnteringBattle", Mon.new(:KYUREM, form), false) }

        assert_equal [nil, 3, 4], forms
    end

    # A Pokémon of species knowing the moves given, all registered, with species' form moves listed.
    def mon_with_moves(species, known, form_moves)
        (known + form_moves).uniq.each do |id|
            create_move(id: id, name: id.to_s.capitalize, total_pp: 10) unless GameData::Move.exists?(id)
        end
        create_species(id: species)
        GameData::Species::FORM_SPECIFIC_MOVES[species] = form_moves
        Mon.new(species, 0, "Mon", known.map { |id| Pokemon::Move.new(id) })
    end

    def set_form(pokemon, form, old_form)
        messages = []
        MAIN.stub(:pbMessage, ->(text) { messages << text }) { MultipleForms.call("onSetForm", pokemon, form, old_form) }
        [pokemon.moves.map(&:id), messages]
    end

    def test_a_new_form_replaces_the_old_forms_move
        [[:ROTOM, %i[NONE HEATMOVE WASHMOVE]], [:URSHIFU, %i[WICKEDBLOW SURGINGSTRIKES]]].each do |species, form_moves|
            pokemon = mon_with_moves(species, [:TACKLE, form_moves[0]], form_moves)
            moves, messages = set_form(pokemon, form_moves.length - 1, 0)

            assert_equal [[:TACKLE, form_moves.last], 2], [moves, messages.length], species
        end
    end

    def test_returning_to_the_base_form_without_a_form_move_changes_nothing
        %i[ROTOM KYUREM NECROZMA].each do |species|
            pokemon = mon_with_moves(species, [:TACKLE], %i[NONE FORMMOVE])

            assert_equal [[:TACKLE], []], set_form(pokemon, 0, 1), species
        end
    end
end
