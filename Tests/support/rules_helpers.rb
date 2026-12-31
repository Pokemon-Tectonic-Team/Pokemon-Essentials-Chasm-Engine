# Shared by the tests of the Cable Club and Battle Frontier rules, which check real Pokémon
# against rule classes. A test class includes it for make_pokemon and assert_builder_metadata.
module RulesHelpers
    GameTemp = Struct.new(:in_battle)

    BUILDER_ARG_TYPES = %i[int level tenths species_list item_list move_list].freeze

    # Pokemon.new reads $PokemonBag (for :SHINYCHARM), and reading a form reads $game_temp.
    def before_setup
        super
        create_item(id: :SHINYCHARM)
        $PokemonBag = PokemonBag.new
        $game_temp = GameTemp.new(false)
    end

    def after_teardown
        $PokemonBag = nil
        $game_temp = nil
        super
    end

    # A real Pokémon of a registered species, with no moves but the given ones. Every species,
    # item and move named must be registered first.
    def make_pokemon(species, name: nil, level: 50, item: nil, moves: [], egg: false, fainted: false)
        pokemon = Pokemon.new(species, level, nil, false)
        pokemon.name = name
        pokemon.giveItem(item) if item
        moves.each { |move| pokemon.learn_move(move) }
        pokemon.steps_to_hatch = 1 if egg
        pokemon.hp = 0 if fainted
        pokemon
    end

    # The ruleset builder lists every class in a manifest by its builder_name, builder_desc and
    # builder_args, so each needs all three, well formed, and the manifest lists each class once.
    def assert_builder_metadata(classes)
        refute_empty classes, "the manifest is empty, so its register-on-extend hook registered nothing"
        assert_equal classes.uniq, classes, "the manifest lists a class twice"
        assert_empty classes.reject { |klass| RulesHelpers.builder_metadata?(klass) }, "classes with malformed builder metadata"
    end

    def self.builder_metadata?(klass)
        return false unless %i[builder_name builder_desc builder_args].all? { |name| klass.respond_to?(name) }
        return false unless [klass.builder_name, klass.builder_desc].all? { |text| text.is_a?(String) && !text.empty? }

        args = klass.builder_args
        args.is_a?(Array) && args.all? do |arg|
            arg.is_a?(Array) && BUILDER_ARG_TYPES.include?(arg[0]) && arg[1].is_a?(String) && !arg[1].empty?
        end
    end
end
