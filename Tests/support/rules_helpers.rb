# Shared by the tests of the Cable Club and Battle Frontier rules, which check real Pokémon
# against rule classes. A test class includes it for make_pokemon.
module RulesHelpers
    GameTemp = Struct.new(:in_battle)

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
end
