#===============================================================================
# Core lister script
#===============================================================================
def pbListWindow(cmds, width = Graphics.width / 2, color = false)
    if color
        list = Window_CommandPokemonAlternatingColor.newWithSize(cmds, 0, 0, width, Graphics.height)
    else
        list = Window_CommandPokemon.newWithSize(cmds, 0, 0, width, Graphics.height)
    end
    list.index     = 0
    list.rowHeight = 24
    pbSetSmallFont(list.contents)
    list.refresh
    return list
end

def pbListScreen(title, lister, listWidth = Graphics.width / 2)
    viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
    viewport.z = 99_999
    list = pbListWindow([], listWidth)
    list.viewport = viewport
    list.z        = 2
    title = Window_UnformattedTextPokemon.newWithSize(title,
      listWidth, 0, Graphics.width - listWidth, 64, viewport)
    title.z = 2
    lister.setViewport(viewport)
    selectedIndex = -1
    commands = lister.commands
    selindex = lister.startIndex
    if commands.empty?
        value = lister.value(-1)
        lister.dispose
        title.dispose
        list.dispose
        viewport.dispose
        return value
    end
    list.commands = commands
    list.index    = selindex
    loop do
        Graphics.update
        Input.update
        list.update
        if list.index != selectedIndex
            lister.refresh(list.index)
            selectedIndex = list.index
        end
        if Input.trigger?(Input::BACK)
            selectedIndex = -1
            break
        elsif Input.trigger?(Input::USE)
            break
        elsif Input.trigger?(Input::SPECIAL)
            inputText = pbEnterText(_INTL("Enter selection."), 0, 20).downcase
            if inputText.blank?
                next
            end

            newIndex = -1
            list.commands.each_with_index do |command, index|
                if command.to_s.downcase.include?(inputText)
                    newIndex = index
                    break
                end
            end

            if newIndex == -1
                pbMessage(_INTL("Could not find a command entry matching that input."))
            else
                list.index = newIndex
            end
        end
    end
    value = lister.value(selectedIndex)
    lister.dispose
    title.dispose
    list.dispose
    viewport.dispose
    Input.update
    return value
end

def pbListScreenBlock(title, lister)
    viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
    viewport.z = 99_999
    list = pbListWindow([], Graphics.width / 2)
    list.viewport = viewport
    list.z        = 2
    title = Window_UnformattedTextPokemon.newWithSize(title,
       Graphics.width / 2, 0, Graphics.width / 2, 64, viewport)
    title.z = 2
    lister.setViewport(viewport)
    selectedmap = -1
    commands = lister.commands
    selindex = lister.startIndex
    if commands.empty?
        value = lister.value(-1)
        lister.dispose
        title.dispose
        list.dispose
        viewport.dispose
        return value
    end
    list.commands = commands
    list.index = selindex
    loop do
        Graphics.update
        Input.update
        list.update
        if list.index != selectedmap
            lister.refresh(list.index)
            selectedmap = list.index
        end
        searchListWindow(list) if Input.trigger?(Input::SPECIAL)
        if Input.trigger?(Input::ACTION)
            yield(Input::ACTION, lister.value(selectedmap))
            list.commands = lister.commands
            if list.index == list.commands.length
                list.index = list.commands.length
            end
            lister.refresh(list.index)
        elsif Input.trigger?(Input::BACK)
            break
        elsif Input.trigger?(Input::USE)
            yield(Input::USE, lister.value(selectedmap))
            list.commands = lister.commands
            if list.index == list.commands.length
                list.index = list.commands.length
            end
            lister.refresh(list.index)
        end
    end
    lister.dispose
    title.dispose
    list.dispose
    viewport.dispose
    Input.update
end

def pbListScreenExtra(title, lister, breakOnUse = true)
    viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
    viewport.z = 99_999
    list = pbListWindow([])
    list.viewport = viewport
    list.z        = 2
    title = Window_UnformattedTextPokemon.newWithSize(title,
       Graphics.width / 2, 0, Graphics.width / 2, 64, viewport)
    title.z = 2
    lister.setViewport(viewport)
    selectedmap = -1
    commands = lister.commands
    selindex = lister.startIndex
    if commands.empty?
        value = lister.value(-1)
        lister.dispose
        title.dispose
        list.dispose
        viewport.dispose
        return value
    end
    list.commands = commands
    list.index    = selindex
    loop do
        Graphics.update
        Input.update
        list.update
        lister.update
        if list.index != selectedmap
            lister.refresh(list.index)
            selectedmap = list.index
        end
        if Input.trigger?(Input::BACK)
            selectedmap = -1
            break
        elsif Input.trigger?(Input::USE) && breakOnUse
            break
        end
    end
    value = lister.value(selectedmap)
    finalListIndex = list.index
    lister.dispose
    title.dispose
    list.dispose
    viewport.dispose
    Input.update
    return value, finalListIndex
end

def pbListScreenGuide(title, lister, breakOnUse = true)
    viewport = Viewport.new(0, 0, Graphics.width, Graphics.height)
    viewport.z = 99_999
    list = pbListWindow([], Graphics.width / 2, true)
    list.viewport = viewport
    list.z        = 2
    list.y = 64
    list.height = Graphics.height - 64
    title = Window_UnformattedTextPokemon.newWithSize(title,
       0, 0, Graphics.width / 2, 64, viewport)
    title.z = 2
    lister.setViewport(viewport)
    selectedmap = -1
    commands = lister.commands
    selindex = lister.startIndex
    if commands.empty?
        value = lister.value(-1)
        lister.dispose
        title.dispose
        list.dispose
        viewport.dispose
        return value
    end
    list.commands = commands
    list.index    = selindex
    loop do
        Graphics.update
        Input.update
        list.update
        lister.update
        if list.index != selectedmap
            lister.refresh(list.index)
            selectedmap = list.index
        end
        if Input.trigger?(Input::BACK)
            selectedmap = -1
            break
        elsif Input.trigger?(Input::USE) && breakOnUse
            break
        end
    end
    value = lister.value(selectedmap)
    finalListIndex = list.index
    lister.dispose
    title.dispose
    list.dispose
    viewport.dispose
    Input.update
    return value, finalListIndex
end

#===============================================================================
#
#===============================================================================
class GraphicsLister
    def initialize(folder, selection)
        @sprite = IconSprite.new(0, 0)
        @sprite.bitmap = nil
        @sprite.x      = Graphics.width * 3 / 4
        @sprite.y      = ((Graphics.height - 64) / 2) + 64
        @sprite.z      = 2
        @folder = folder
        @selection = selection
        @commands = []
        @index = 0
    end

    def dispose
        @sprite.bitmap&.dispose
        @sprite.dispose
    end

    def setViewport(viewport)
        @sprite.viewport = viewport
    end

    def startIndex
        return @index
    end

    def commands
        @commands.clear
        Dir.chdir(@folder) {
            Dir.glob("*.png") { |f| @commands.push(f) }
            Dir.glob("*.PNG") { |f| @commands.push(f) }
            Dir.glob("*.gif") { |f| @commands.push(f) }
            Dir.glob("*.GIF") { |f| @commands.push(f) }
            #      Dir.glob("*.jpg") { |f| @commands.push(f) }
            #      Dir.glob("*.JPG") { |f| @commands.push(f) }
            #      Dir.glob("*.jpeg") { |f| @commands.push(f) }
            #      Dir.glob("*.JPEG") { |f| @commands.push(f) }
            #      Dir.glob("*.bmp") { |f| @commands.push(f) }
            #      Dir.glob("*.BMP") { |f| @commands.push(f) }
        }
        @commands.sort!
        @commands.length.times do |i|
            @index = i if @commands[i] == @selection
        end
        pbMessage(_INTL("There are no files.")) if @commands.empty?
        return @commands
    end

    def value(index)
        return (index < 0) ? "" : @commands[index]
    end

    def refresh(index)
        return if index < 0
        @sprite.setBitmap(@folder + @commands[index])
        sprite_width = @sprite.bitmap.width
        sprite_height = @sprite.bitmap.height
        @sprite.ox = sprite_width / 2
        @sprite.oy = sprite_height / 2
        scale_x = (Graphics.width / 2).to_f / sprite_width
        scale_y = (Graphics.height - 64).to_f / sprite_height
        if scale_x < 1.0 || scale_y < 1.0
            min_scale = [scale_x, scale_y].min
            @sprite.zoom_x = @sprite.zoom_y = min_scale
        else
            @sprite.zoom_x = @sprite.zoom_y = 1.0
        end
    end
end

#===============================================================================
#
#===============================================================================
class MusicFileLister
    def initialize(bgm, setting)
        @oldbgm = getPlayingBGM
        @commands = []
        @bgm = bgm
        @setting = setting
        @index = 0
    end

    def dispose
        pbPlayBGM(@oldbgm)
    end

    def setViewport(viewport); end

    def getPlayingBGM
        $game_system&.getPlayingBGM
    end

    def pbPlayBGM(bgm)
        bgm ? pbBGMPlay(bgm) : pbBGMStop
    end

    def startIndex
        return @index
    end

    def commands
        folder = @bgm ? "Audio/BGM/" : "Audio/ME/"
        @commands.clear
        Dir.chdir(folder) {
            Dir.glob("*.mp3") { |f| @commands.push(f) }
            Dir.glob("*.MP3") { |f| @commands.push(f) }
            Dir.glob("*.ogg") { |f| @commands.push(f) }
            Dir.glob("*.OGG") { |f| @commands.push(f) }
            Dir.glob("*.wav") { |f| @commands.push(f) }
            Dir.glob("*.WAV") { |f| @commands.push(f) }
            Dir.glob("*.mid") { |f| @commands.push(f) }
            Dir.glob("*.MID") { |f| @commands.push(f) }
            Dir.glob("*.midi") { |f| @commands.push(f) }
            Dir.glob("*.MIDI") { |f| @commands.push(f) }
        }
        @commands.sort!
        @commands.length.times do |i|
            @index = i if @commands[i] == @setting
        end
        pbMessage(_INTL("There are no files.")) if @commands.empty?
        return @commands
    end

    def value(index)
        return (index < 0) ? "" : @commands[index]
    end

    def refresh(index)
        return if index < 0
        if @bgm
            pbPlayBGM(@commands[index])
        else
            pbPlayBGM("../../Audio/ME/#{@commands[index]}")
        end
    end
end

#===============================================================================
#
#===============================================================================
class MapLister
    def initialize(selmap, addGlobal = false)
        @sprite = SpriteWrapper.new
        @sprite.bitmap = nil
        @sprite.x      = Graphics.width * 3 / 4
        @sprite.y      = ((Graphics.height - 64) / 2) + 64
        @sprite.z      = -2
        @commands = []
        @maps = pbMapTree
        @addGlobalOffset = addGlobal ? 1 : 0
        @index = 0
        (0...@maps.length).each do |i|
            @index = i + @addGlobalOffset if @maps[i][0] == selmap
        end
    end

    def dispose
        @sprite.bitmap&.dispose
        @sprite.dispose
    end

    def setViewport(viewport)
        @sprite.viewport = viewport
    end

    def startIndex
        return @index
    end

    def commands
        @commands.clear
        if @addGlobalOffset == 1
            @commands.push(_INTL("[GLOBAL]"))
        end
        (0...@maps.length).each do |i|
            id, name, depth = @maps[i]
            @commands.push(format("%<indent>s%<id>03d %<name>s", indent: "  " * depth, id: id, name: name))
        end
        return @commands
    end

    def value(index)
        if (@addGlobalOffset == 1) && (index == 0)
            return 0
        end
        return (index < 0) ? -1 : @maps[index - @addGlobalOffset][0]
    end

    def refresh(index)
        @sprite.bitmap&.dispose
        return if index < 0
        return if index == 0 && @addGlobalOffset == 1
        @sprite.bitmap = createMinimap(@maps[index - @addGlobalOffset][0])
        @sprite.ox = @sprite.bitmap.width / 2
        @sprite.oy = @sprite.bitmap.height / 2
    end
end

#===============================================================================
#
#===============================================================================
class SpeciesLister
    def initialize(selection = 0, includeNew = false)
        @selection = selection
        @commands = []
        @ids = []
        @includeNew = includeNew
        @index = 0
    end

    def dispose; end
    def setViewport(viewport); end

    def startIndex
        return @index
    end

    # Sorted alphabetically
    def commands
        @commands.clear
        @ids.clear
        cmds = []
        GameData::Species.each do |species|
            next if species.form != 0
            cmds.push([species.id_number, species.id, species.real_name])
        end
        cmds.sort! { |a, b| a[2].downcase <=> b[2].downcase }
        if @includeNew
            @commands.push(_INTL("[NEW SPECIES]"))
            @ids.push(true)
        end
        cmds.each do |i|
            @commands.push(format("%<id>03d: %<name>s", id: i[0], name: i[2]))
            @ids.push(i[1])
        end
        @index = @selection
        @index = @commands.length - 1 if @index >= @commands.length
        @index = 0 if @index < 0
        return @commands
    end

    def value(index)
        return nil if index < 0
        return @ids[index]
    end

    def refresh(index); end
end

#===============================================================================
#
#===============================================================================
class ItemLister
    def initialize(selection = 0, includeNew = false)
        @sprite = ItemIconSprite.new(Graphics.width * 3 / 4, Graphics.height / 2, nil)
        @sprite.z = 2
        @selection = selection
        @commands = []
        @ids = []
        @includeNew = includeNew
        @index = 0
    end

    def dispose
        @sprite.bitmap&.dispose
        @sprite.dispose
    end

    def setViewport(viewport)
        @sprite.viewport = viewport
    end

    def startIndex
        return @index
    end

    # Sorted alphabetically
    def commands
        @commands.clear
        @ids.clear
        cmds = GameData::Item.map do |item|
            [item.id_number, item.id, item.real_name]
        end
        cmds.sort! { |a, b| a[2].downcase <=> b[2].downcase }
        if @includeNew
            @commands.push(_INTL("[NEW ITEM]"))
            @ids.push(true)
        end
        cmds.each do |i|
            @commands.push(format("%<id>03d: %<name>s", id: i[0], name: i[2]))
            @ids.push(i[1])
        end
        @index = @selection
        @index = @commands.length - 1 if @index >= @commands.length
        @index = 0 if @index < 0
        return @commands
    end

    def value(index)
        return nil if index < 0
        return @ids[index]
    end

    def refresh(index)
        @sprite.item = @ids[index].is_a?(Symbol) ? @ids[index] : nil
    end
end

#===============================================================================
#
#===============================================================================
class TrainerTypeLister
    def initialize(selection = 0, includeNew = false)
        @sprite = IconSprite.new(Graphics.width * 3 / 4, ((Graphics.height - 64) / 2) + 64)
        @sprite.z = 2
        @selection = selection
        @commands = []
        @ids = []
        @includeNew = includeNew
        @index = 0
    end

    def dispose
        @sprite.bitmap&.dispose
        @sprite.dispose
    end

    def setViewport(viewport)
        @sprite.viewport = viewport
    end

    def startIndex
        return @index
    end

    def commands
        @commands.clear
        @ids.clear
        cmds = GameData::TrainerType.map do |tr_type|
            [tr_type.id_number, tr_type.id, tr_type.real_name]
        end
        cmds.sort! { |a, b| a[2] == b[2] ? a[0] <=> b[0] : a[2].downcase <=> b[2].downcase }
        if @includeNew
            @commands.push(_INTL("[NEW TRAINER TYPE]"))
            @ids.push(true)
        end
        cmds.each do |t|
            @commands.push(format("%<id>03d: %<name>s", id: t[0], name: t[2]))
            @ids.push(t[1])
        end
        @index = @selection
        @index = @commands.length - 1 if @index >= @commands.length
        @index = 0 if @index < 0
        return @commands
    end

    def value(index)
        return nil if index < 0
        return @ids[index]
    end

    def refresh(index)
        @sprite.bitmap&.dispose
        return if index < 0
        begin
            @sprite.setBitmap(GameData::TrainerType.front_sprite_filename(@ids[index]), 0)
        rescue StandardError
            @sprite.setBitmap(nil)
        end
        if @sprite.bitmap
            @sprite.ox = @sprite.bitmap.width / 2
            @sprite.oy = @sprite.bitmap.height / 2
        end
    end
end

#===============================================================================
# Modified TrainerTypeLister for public facing
#===============================================================================

class CCTrainerTypeLister
    def initialize(selection = 0)
        size = 200
        @sprite = IconWindow.new((Graphics.width * 3 / 4) - (size / 2), ((Graphics.height - 64) / 2) + 64 - (size / 2), size, size)
        @sprite.z = 2
        @selection = selection
        @commands = []
        @ids = []
        @index = 0
    end

    def dispose
        @sprite.contents&.dispose
        @sprite.dispose
    end

    def setViewport(viewport)
        @sprite.viewport = viewport
    end

    def startIndex
        return @index
    end

    def commands
        @commands.clear
        @ids.clear
        cmds = []
        GameData::TrainerType.cableClubClasses.each do |id|
            tr_type = GameData::TrainerType.get(id)
            label = tr_type.cable_club_name ? "#{tr_type.cable_club_name} (#{tr_type.real_name})" : tr_type.real_name
            cmds.push([id, label])
        end
        cmds.each do |t|
            @commands.push(t[1])
            @ids.push(t[0])
        end
        @index = @selection
        @index = @commands.length - 1 if @index >= @commands.length
        @index = 0 if @index < 0
        return @commands
    end

    def value(index)
        return nil if index < 0
        return @ids[index]
    end

    def refresh(index)
        @sprite.contents&.dispose
        return if index < 0
        begin
            @sprite.setBitmap(GameData::TrainerType.front_sprite_filename(@ids[index]), 0)
        rescue StandardError
            @sprite.setBitmap(nil)
        end
        # if @sprite.contents
        #   @sprite.ox = @sprite.contents.width / 2
        #   @sprite.oy = @sprite.contents.height / 2
        # end
    end
end

#===============================================================================
#
#===============================================================================
class TrainerBattleLister
    def initialize(selection, includeNew)
        @sprite = IconSprite.new(Graphics.width * 3 / 4, (Graphics.height / 2) + 32)
        @sprite.z = 2
        @pkmnList = Window_UnformattedTextPokemon.newWithSize("",
          Graphics.width / 2, Graphics.height - 64, Graphics.width / 2, 64)
        @pkmnList.z = 3
        @selection = selection
        @commands = []
        @ids = []
        @includeNew = includeNew
        @index = 0
    end

    def dispose
        @sprite.bitmap&.dispose
        @sprite.dispose
        @pkmnList.dispose
    end

    def setViewport(viewport)
        @sprite.viewport = viewport
        @pkmnList.viewport = viewport
    end

    def startIndex
        return @index
    end

    def commands
        @commands.clear
        @ids.clear
        cmds = GameData::Trainer.map do |trainer|
            [trainer.id_number, trainer.trainer_type, trainer.real_name, trainer.version]
        end
        cmds.sort! { |a, b|
            if a[1] == b[1]
                if a[2] == b[2]
                    (a[3] == b[3]) ? a[0] <=> b[0] : a[3] <=> b[3]
                else
                    a[2].downcase <=> b[2].downcase
                end
            else
                a[1].to_s.downcase <=> b[1].to_s.downcase
            end
        }
        if @includeNew
            @commands.push(_INTL("[NEW TRAINER BATTLE]"))
            @ids.push(true)
        end
        cmds.each do |t|
            if t[3] > 0
                @commands.push(_INTL("{1} {2} ({3}) x{4}",
                   GameData::TrainerType.get(t[1]).name, t[2], t[3],
                   GameData::Trainer.get(t[1], t[2], t[3]).pokemon.length))
            else
                @commands.push(_INTL("{1} {2} x{3}",
                   GameData::TrainerType.get(t[1]).name, t[2],
                   GameData::Trainer.get(t[1], t[2], t[3]).pokemon.length))
            end
            @ids.push([t[1], t[2], t[3]])
        end
        @index = @selection
        @index = @commands.length - 1 if @index >= @commands.length
        @index = 0 if @index < 0
        return @commands
    end

    def value(index)
        return nil if index < 0
        return @ids[index]
    end

    def refresh(index)
        # Refresh trainer sprite
        @sprite.bitmap&.dispose
        return if index < 0
        begin
            if @ids[index].is_a?(Array)
                @sprite.setBitmap(GameData::TrainerType.front_sprite_filename(@ids[index][0]), 0)
            else
                @sprite.setBitmap(nil)
            end
        rescue StandardError
            @sprite.setBitmap(nil)
        end
        if @sprite.bitmap
            @sprite.ox = @sprite.bitmap.width / 2
            @sprite.oy = @sprite.bitmap.height
        end
        # Refresh list of Pokémon
        text = ""
        if !@includeNew || index > 0
            tr_data = GameData::Trainer.get(@ids[index][0], @ids[index][1], @ids[index][2])
            if tr_data
                realTrainer = tr_data.to_trainer
                realTrainer.party.each_with_index do |pkmn, i|
                    text += "\r\n" if i > 0
                    text += format("%<name>s Lv.%<level>d", name: pkmn.species_data.real_name, level: pkmn.level)
                end
            end
        end
        @pkmnList.text = text
        @pkmnList.resizeHeightToFit(text, Graphics.width / 2)
        @pkmnList.y = Graphics.height - @pkmnList.height
    end
end

#===============================================================================
# List all members of a class
#===============================================================================
# Displays a list of all Pokémon species, and returns the ID of the species
# selected (or nil if the selection was canceled). "default", if specified, is
# the ID of the species to initially select. Pressing Input::ACTION will toggle
# the list sorting between numerical and alphabetical.
def pbChooseSpeciesList(default = nil)
    commands = []
    GameData::Species.each { |s| commands.push([s.id_number, s.real_name, s.id]) if s.form == 0 }
    return pbChooseList(commands, default, nil, -1)
end

def pbChooseSpeciesFormList(default = nil)
    commands = []
    GameData::Species.each do |s|
        name = (s.form == 0) ? s.real_name : format("%<name>s_%<form>d", name: s.real_name, form: s.form)
        commands.push([s.id_number, name, s.id])
    end
    return pbChooseList(commands, default, nil, -1)
end

# Displays a list of all moves, and returns the ID of the move selected (or nil
# if the selection was canceled). "default", if specified, is the ID of the move
# to initially select. Pressing Input::ACTION will toggle the list sorting
# between numerical and alphabetical.
def pbChooseMoveList(default = nil)
    commands = GameData::Move.map { |i| [i.id_number, i.real_name, i.id] }
    return pbChooseList(commands, default, nil, -1)
end

def pbChooseMoveListForSpecies(species, defaultMoveID = nil, onlyLegalMoves = false)
    commands = []
    # Get all legal moves
    legalMoves = GameData::Species.get(species).learnable_moves
    legalMoves.each do |move|
        move_data = GameData::Move.get(move)
        commands.push([move_data.id_number, move_data.name, move_data.id])
    end
    commands.sort! { |a, b| a[1] <=> b[1] }
    moveDefault = 0
    if defaultMoveID
        commands.each_with_index do |_item, i|
            moveDefault = i if moveDefault == 0 && i[2] == defaultMoveID
        end
    end
    unless onlyLegalMoves
        # Get all moves
        commands2 = GameData::Move.map do |move_data|
            [move_data.id_number, move_data.name, move_data.id]
        end
        commands2.sort! { |a, b| a[1] <=> b[1] }
        if defaultMoveID
            commands2.each_with_index do |_item, i|
                moveDefault = i if moveDefault == 0 && i[2] == defaultMoveID
            end
        end
        # Choose from all moves
        commands.concat(commands2)
    end
    return pbChooseList(commands, moveDefault, nil)
end

# Displays a list of all types, and returns the ID of the type selected (or nil
# if the selection was canceled). "default", if specified, is the ID of the type
# to initially select. Pressing Input::ACTION will toggle the list sorting
# between numerical and alphabetical.
def pbChooseTypeList(default = nil)
    commands = []
    GameData::Type.each { |t| commands.push([t.id_number, t.name, t.id]) if !t.pseudo_type }
    return pbChooseList(commands, default, nil, -1)
end

# Displays a list of all items, and returns the ID of the item selected (or nil
# if the selection was canceled). "default", if specified, is the ID of the item
# to initially select. Pressing Input::ACTION will toggle the list sorting
# between numerical and alphabetical.
def pbChooseItemList(default = nil)
    commands = GameData::Item.map { |i| [i.id_number, i.name, i.id] }
    return pbChooseList(commands, default, nil, -1)
end

# Displays a list of all abilities, and returns the ID of the ability selected
# (or nil if the selection was canceled). "default", if specified, is the ID of
# the ability to initially select. Pressing Input::ACTION will toggle the list
# sorting between numerical and alphabetical.
def pbChooseAbilityList(default = nil)
    commands = GameData::Ability.map { |a| [a.id_number, a.name, a.id] }
    return pbChooseList(commands, default, nil, -1)
end

def pbChooseBallList(defaultMoveID = nil)
    cmdwin = pbListWindow([], 200)
    commands = []
    moveDefault = 0
    $BallTypes.each_key do |key|
        item = GameData::Item.try_get($BallTypes[key])
        commands.push([$BallTypes[key], item.name]) if item
    end
    commands.sort! { |a, b| a[1] <=> b[1] }
    if defaultMoveID
        (0...commands.length).each do |i|
            moveDefault = i if commands[i][0] == defaultMoveID
        end
    end
    realcommands = commands.map do |i|
        i[1]
    end
    ret = pbCommands2(cmdwin, realcommands, -1, moveDefault, true)
    cmdwin.dispose
    return (ret >= 0) ? commands[ret][0] : defaultMoveID
end

#===============================================================================
# General list methods
#===============================================================================
def pbCommands2(cmdwindow, commands, cmdIfCancel, defaultindex = -1, noresize = false)
    cmdwindow.commands = commands
    cmdwindow.index    = defaultindex if defaultindex >= 0
    cmdwindow.x        = 0
    cmdwindow.y        = 0
    if noresize
        cmdwindow.height = Graphics.height
    else
        cmdwindow.width = Graphics.width / 2
    end
    cmdwindow.height   = Graphics.height if cmdwindow.height > Graphics.height
    cmdwindow.z        = 99_999
    cmdwindow.visible  = true
    cmdwindow.active   = true
    command = 0
    loop do
        Graphics.update
        Input.update
        cmdwindow.update
        if Input.trigger?(Input::BACK)
            if cmdIfCancel > 0
                command = cmdIfCancel - 1
                break
            elsif cmdIfCancel < 0
                command = cmdIfCancel
                break
            end
        elsif Input.trigger?(Input::USE)
            command = cmdwindow.index
            break
        end
    end
    ret = command
    cmdwindow.active = false
    return ret
end

def pbChooseList(commands, default = 0, cancelValue = -1, sortType = 1)
    cmdwin = pbListWindow([])
    itemID = default
    itemIndex = 0
    sortMode = [sortType, 0].max # 0=ID, 1=alphabetical

    shouldSort = true
    loop do
        if shouldSort
            if sortMode == 0
                commands.sort! { |a, b| a[0] <=> b[0] }
            elsif sortMode == 1
                commands.sort! { |a, b| a[1] <=> b[1] }
            end
            if itemID.is_a?(Symbol)
                commands.each_with_index { |command, i| itemIndex = i if command[2] == itemID }
            elsif itemID && itemID > 0
                commands.each_with_index { |command, i| itemIndex = i if command[0] == itemID }
            end
            shouldSort = false
        end

        realcommands = []
        commands.each do |command|
            if sortType <= 0
                realcommands.push(format("%<id>03d: %<name>s", id: command[0], name: command[1]))
            else
                realcommands.push(command[1])
            end
        end

        cmd = pbCommandsSortable(cmdwin, realcommands, -1, itemIndex, sortType < 0)
        case cmd[0]
        when 0 # Chose an option or cancelled
            itemID = (cmd[1] < 0) ? cancelValue : (commands[cmd[1]][2] || commands[cmd[1]][0])
            break
        when 1   # Toggle sorting
            itemID = commands[cmd[1]][2] || commands[cmd[1]][0]
            sortMode = (sortMode + 1) % 2
            shouldSort = true
        when 2   # Go to first matching
            newItemIndex = searchListWindow(cmdwin) || cmd[1]
            if newItemIndex && newItemIndex >= 0
                itemIndex = newItemIndex
                itemID = commands[itemIndex][2] || commands[itemIndex][0]
                shouldSort = true
            end
        end
    end
    cmdwin.dispose
    return itemID
end

def pbCommandsSortable(cmdwindow, commands, cmdIfCancel, defaultindex = -1, sortable = false)
    cmdwindow.commands = commands
    cmdwindow.index    = defaultindex if defaultindex >= 0
    cmdwindow.x        = 0
    cmdwindow.y        = 0
    cmdwindow.width    = Graphics.width / 2 if cmdwindow.width < Graphics.width / 2
    cmdwindow.height   = Graphics.height
    cmdwindow.z        = 99_999
    cmdwindow.active   = true
    command = 0
    loop do
        Graphics.update
        Input.update
        cmdwindow.update
        if Input.trigger?(Input::ACTION) && sortable
            command = [1, cmdwindow.index]
            break
        elsif Input.trigger?(Input::BACK)
            command = [0, (cmdIfCancel > 0) ? cmdIfCancel - 1 : cmdIfCancel]
            break
        elsif Input.trigger?(Input::USE)
            command = [0, cmdwindow.index]
            break
        elsif Input.trigger?(Input::SPECIAL)
            command = [2, cmdwindow.index]
            break
        end
    end
    ret = command
    cmdwindow.active = false
    return ret
end

def searchListWindow(cmdwin)
    text = pbEnterText(_INTL("Enter selection."), 0, 30).downcase
    return if text.blank?
    newIndex = -1
    cmdwin.commands.each_with_index { |command, i|
        next if i == cmdwin.index
        if command.downcase.include?(text)
            newIndex = i
            break
        end
    }
    if newIndex < 0
        pbMessage(_INTL("Could not find a command entry matching that input."))
    else
        cmdwin.index = newIndex
    end
    return newIndex
end
