# Converts RPG Maker XP's tracked data files (those MapFilter::FILTERED_NAME names) to a
# line-based text and back, so that git can store, diff and merge them as text while RMXP and the
# game keep reading .rxdata. "Map" in names and comments stands for any of them where the kind
# doesn't matter.
#
#   ruby rxmap.rb text < Map001.rxdata > Map001.txt
#   ruby rxmap.rb map < Map001.txt > Map001.rxdata
#   git config filter.rxmap.process "ruby rxmap.rb process"
#
# Every file has exactly one text, so encoding the decoded text gives the text back.
#
# It runs on the game's bundled Ruby 3.1, which has no standard library: core Ruby only, and
# nothing newer than Ruby 3.1. It defines stand-ins for RMXP's classes only where the
# game hasn't defined them, so it reads Table, Color and Tone only through _dump and _load.
module RxMap
    VERSION = 1

    class Error < StandardError; end

    def self.define_class(owner, name, superclass = Object, &body)
        return owner.const_get(name, false) if owner.const_defined?(name, false)
        return owner.const_set(name, Class.new(superclass, &body))
    end

    # A Table, Color or Tone kept as the bytes its _dump gives
    RAW_CLASS = proc do
        def self._load(data)
            object = allocate
            object.instance_variable_set(:@data, data)
            return object
        end

        def _dump(_level)
            return @data
        end
    end

    define_class(Object, :Table, &RAW_CLASS)
    define_class(Object, :Color, &RAW_CLASS)
    define_class(Object, :Tone, &RAW_CLASS)
    Object.const_set(:RPG, Module.new) unless Object.const_defined?(:RPG, false)
    define_class(::RPG, :Map)
    define_class(::RPG, :AudioFile)
    define_class(::RPG, :Event)
    define_class(::RPG::Event, :Page)
    define_class(::RPG::Event::Page, :Condition)
    define_class(::RPG::Event::Page, :Graphic)
    define_class(::RPG, :EventCommand)
    define_class(::RPG, :MoveRoute)
    define_class(::RPG, :MoveCommand)
    define_class(::RPG, :CommonEvent)
    define_class(::RPG, :MapInfo)
    define_class(::RPG, :Tileset)
    define_class(::RPG, :System)
    define_class(::RPG::System, :Words)
    define_class(::RPG::System, :TestBattler)
    define_class(::RPG, :Animation)
    define_class(::RPG::Animation, :Frame)
    define_class(::RPG::Animation, :Timing)
    # Essentials' animation classes: arrays, but holding their contents in @array
    define_class(Object, :PBAnimations, Array)
    define_class(Object, :PBAnimation, Array)
    define_class(Object, :PBAnimTiming)

    # Every RMXP event command but the derived 0 and 509
    COMMANDS = {
        101 => "Text", 401 => "Text+", 102 => "Choices", 402 => "When", 403 => "WhenCancel", 404 => "EndChoices",
        103 => "InputNumber", 104 => "TextOptions", 105 => "ButtonInput", 106 => "Wait", 108 => "Comment",
        408 => "Comment+", 111 => "If", 411 => "Else", 412 => "EndIf", 112 => "Loop", 413 => "EndLoop",
        113 => "BreakLoop", 115 => "Exit", 116 => "EraseEvent", 117 => "CallCommon", 118 => "Label",
        119 => "JumpToLabel", 121 => "Switch", 122 => "Variable", 123 => "SelfSwitch", 124 => "Timer", 125 => "Gold",
        126 => "Items", 127 => "Weapons", 128 => "Armor", 129 => "Party", 131 => "Windowskin", 132 => "BattleBGM",
        133 => "BattleEndME", 134 => "SaveAccess", 135 => "MenuAccess", 136 => "EncounterAccess",
        201 => "Transfer", 202 => "SetEventLocation", 203 => "ScrollMap", 204 => "MapSettings", 205 => "FogTone",
        206 => "FogOpacity", 207 => "Animation", 208 => "Transparent", 209 => "MoveRoute", 210 => "WaitForMove",
        221 => "PrepareTransition", 222 => "Transition", 223 => "ScreenTone", 224 => "ScreenFlash",
        225 => "ScreenShake", 231 => "ShowPicture", 232 => "MovePicture", 233 => "RotatePicture",
        234 => "PictureTone", 235 => "ErasePicture", 236 => "Weather", 241 => "PlayBGM", 242 => "FadeBGM",
        245 => "PlayBGS", 246 => "FadeBGS", 247 => "MemorizeAudio", 248 => "RestoreAudio", 249 => "PlayME",
        250 => "PlaySE", 251 => "StopSE", 301 => "Battle", 601 => "IfWin", 602 => "IfEscape", 603 => "IfLose",
        604 => "EndBattle", 302 => "Shop", 605 => "Shop+", 303 => "NameInput", 311 => "ChangeHP", 312 => "ChangeSP",
        313 => "ChangeState", 314 => "RecoverAll", 315 => "ChangeEXP", 316 => "ChangeLevel",
        317 => "ChangeParameters", 318 => "ChangeSkills", 319 => "ChangeEquipment", 320 => "ChangeActorName",
        321 => "ChangeActorClass", 322 => "ChangeActorGraphic", 331 => "ChangeEnemyHP", 332 => "ChangeEnemySP",
        333 => "ChangeEnemyState", 334 => "EnemyRecoverAll", 335 => "EnemyAppearance", 336 => "EnemyTransform",
        337 => "BattleAnimation", 338 => "DealDamage", 339 => "ForceAction", 340 => "AbortBattle",
        351 => "CallMenu", 352 => "CallSave", 353 => "GameOver", 354 => "ReturnToTitle", 355 => "Script",
        655 => "Script+",
    }.freeze
    COMMAND_CODES = COMMANDS.invert.freeze

    # Every RMXP move route step but the derived 0
    STEPS = {
        1 => "Down", 2 => "Left", 3 => "Right", 4 => "Up", 5 => "DownLeft", 6 => "DownRight", 7 => "UpLeft",
        8 => "UpRight", 9 => "Random", 10 => "TowardPlayer", 11 => "AwayFromPlayer", 12 => "Forward",
        13 => "Backward", 14 => "Jump", 15 => "Wait", 16 => "TurnDown", 17 => "TurnLeft", 18 => "TurnRight",
        19 => "TurnUp", 20 => "TurnRight90", 21 => "TurnLeft90", 22 => "Turn180", 23 => "TurnRandom90",
        24 => "TurnRandom", 25 => "TurnTowardPlayer", 26 => "TurnAwayFromPlayer", 27 => "SwitchOn",
        28 => "SwitchOff", 29 => "Speed", 30 => "Frequency", 31 => "WalkAnimeOn", 32 => "WalkAnimeOff",
        33 => "StepAnimeOn", 34 => "StepAnimeOff", 35 => "DirectionFixOn", 36 => "DirectionFixOff", 37 => "ThroughOn",
        38 => "ThroughOff", 39 => "AlwaysOnTopOn", 40 => "AlwaysOnTopOff", 41 => "Graphic", 42 => "Opacity",
        43 => "Blending", 44 => "PlaySE", 45 => "Script",
    }.freeze
    STEP_CODES = STEPS.invert.freeze

    # Commands that end a block. RMXP puts an empty command, one level deeper, before each, except
    # before a choice's first branch.
    BLOCK_ENDS = [402, 403, 404, 411, 412, 413, 602, 603, 604].freeze
    CHOICES = 102
    MOVE_ROUTE = 209
    MOVE_STEP = 509

    MAP_IVARS = [:@tileset_id, :@width, :@height, :@autoplay_bgm, :@bgm, :@autoplay_bgs, :@bgs, :@encounter_list,
                 :@encounter_step, :@data, :@events].freeze
    # Map fields in text order. Width and height come from the tiles.
    MAP_FIELDS = ["tileset_id", "autoplay_bgm", "bgm", "autoplay_bgs", "bgs", "encounter_list", "encounter_step"].freeze
    EVENT_IVARS = [:@id, :@name, :@x, :@y, :@pages].freeze
    PAGE_IVARS = [:@condition, :@graphic, :@move_type, :@move_speed, :@move_frequency, :@move_route, :@walk_anime,
                  :@step_anime, :@direction_fix, :@through, :@always_on_top, :@trigger, :@list].freeze
    ROUTE_IVARS = [:@repeat, :@skippable, :@list].freeze
    STEP_IVARS = [:@code, :@parameters].freeze
    COMMAND_IVARS = [:@code, :@indent, :@parameters].freeze
    AUDIO_IVARS = [:@name, :@volume, :@pitch].freeze

    # A new RMXP page's values, in text order. A field with this value is left out.
    CONDITION_DEFAULTS = {
        "switch1_valid" => false, "switch2_valid" => false, "variable_valid" => false, "self_switch_valid" => false,
        "switch1_id" => 1, "switch2_id" => 1, "variable_id" => 1, "variable_value" => 0, "self_switch_ch" => "A",
    }.freeze
    GRAPHIC_DEFAULTS = {
        "tile_id" => 0, "character_name" => "", "character_hue" => 0, "direction" => 2, "pattern" => 0,
        "opacity" => 255, "blend_type" => 0,
    }.freeze
    # move_route, between move_frequency and walk_anime, is written by itself.
    PAGE_DEFAULTS = {
        "move_type" => 0, "move_speed" => 3, "move_frequency" => 3, "walk_anime" => true, "step_anime" => false,
        "direction_fix" => false, "through" => false, "always_on_top" => false, "trigger" => 0,
    }.freeze
    PAGE_FIELDS_BEFORE_ROUTE = ["move_type", "move_speed", "move_frequency"].freeze
    # In the order RMXP writes them
    COMMON_IVARS = [:@name, :@list, :@trigger, :@switch_id, :@id].freeze
    COMMON_DEFAULTS = { "trigger" => 0, "switch_id" => 1 }.freeze
    # In the order RMXP writes them
    INFO_IVARS = [:@scroll_x, :@name, :@expanded, :@order, :@scroll_y, :@parent_id].freeze
    # In the order RMXP writes them
    TILESET_IVARS = [:@panorama_hue, :@terrain_tags, :@name, :@fog_sy, :@fog_opacity, :@panorama_name, :@priorities,
                     :@fog_sx, :@fog_hue, :@autotile_names, :@passages, :@fog_zoom, :@fog_name, :@id, :@tileset_name,
                     :@battleback_name, :@fog_blend_type].freeze
    # A new RMXP tileset's values, in text order. A field with this value is left out.
    TILESET_DEFAULTS = {
        "tileset_name" => "", "autotile_names" => [""] * 7, "panorama_name" => "", "panorama_hue" => 0,
        "fog_name" => "", "fog_hue" => 0, "fog_opacity" => 64, "fog_blend_type" => 0, "fog_zoom" => 200,
        "fog_sx" => 0, "fog_sy" => 0, "battleback_name" => "",
    }.freeze
    # A tileset's tables by their name in the text, in text order
    TILESET_TABLES = { "Passages" => :@passages, "Priorities" => :@priorities, "TerrainTags" => :@terrain_tags }.freeze
    # A tileset's table starts with 8 blocks of 48 autotile IDs: the first for no autotile, then one
    # block for each autotile, with one value for the whole block. Tile 0's priority is always 5.
    AUTOTILE_BLOCK = 48
    AUTOTILES = 7
    TILES_START = AUTOTILE_BLOCK * (AUTOTILES + 1)
    TILESET_ROW = 8
    BLANK_TILE_PRIORITY = 5
    # In the order RMXP writes them. @_ is in every project, its use unknown.
    SYSTEM_IVARS = [:@variables, :@cancel_se, :@magic_number, :@escape_se, :@battle_end_me, :@start_map_id, :@shop_se,
                    :@gameover_name, :@words, :@switches, :@decision_se, :@edit_map_id, :@battle_start_se, :@battle_bgm,
                    :@test_troop_id, :@equip_se, :@title_name, :@enemy_collapse_se, :@cursor_se, :@elements, :@start_y,
                    :@battler_hue, :@load_se, :@title_bgm, :@buzzer_se, :@windowskin_name, :@test_battlers, :@_,
                    :@battleback_name, :@party_members, :@actor_collapse_se, :@gameover_me, :@battler_name, :@save_se,
                    :@battle_transition, :@start_x].freeze
    # System fields in text order, all always written. magic_number and edit_map_id aren't: RMXP
    # changes both on every save, so they would conflict on almost every merge.
    SYSTEM_FIELDS = ["start_map_id", "start_x", "start_y", "party_members", "title_name", "title_bgm", "gameover_name",
                     "gameover_me", "windowskin_name", "battle_transition", "battleback_name", "battler_name",
                     "battler_hue", "battle_bgm", "battle_end_me", "cursor_se", "decision_se", "cancel_se", "buzzer_se",
                     "equip_se", "shop_se", "save_se", "load_se", "battle_start_se", "escape_se", "actor_collapse_se",
                     "enemy_collapse_se", "elements", "test_troop_id", "test_battlers", "_"].freeze
    # In RMXP's database order, written as words.<name>
    WORDS_FIELDS = ["gold", "hp", "sp", "str", "dex", "agi", "int", "atk", "pdef", "mdef", "weapon", "armor1", "armor2",
                    "armor3", "armor4", "attack", "skill", "guard", "item", "equip"].freeze
    WORDS_IVARS = WORDS_FIELDS.map { |name| :"@#{name}" }.freeze
    # Written as one array per battler, in this order
    TEST_BATTLER_IVARS = [:@actor_id, :@level, :@weapon_id, :@armor1_id, :@armor2_id, :@armor3_id, :@armor4_id].freeze
    # Switch and variable names by their block's name in the text
    SYSTEM_NAMES = { "Switches" => :@switches, "Variables" => :@variables }.freeze
    # @selected, the animation editor's cursor, isn't written: the editor changes it on every save
    ANIMATIONS_IVARS = [:@array, :@selected].freeze
    # In the order Essentials writes them. @targets is optional: only some animations have it.
    ANIMATION_IVARS = [:@array, :@graphic, :@name, :@id, :@position, :@hue, :@scope, :@timing, :@targets].freeze
    # An animation's fields line, in text order. id is left out at NO_ANIMATION_ID; targets is
    # written only where the animation has it.
    ANIMATION_FIELDS = { "graphic" => :@graphic, "hue" => :@hue, "position" => :@position, "scope" => :@scope,
                         "id" => :@id, "targets" => :@targets }.freeze
    ANIMATION_REQUIRED = ["graphic", "hue", "position", "scope"].freeze
    NO_ANIMATION_ID = -1
    # In the order Essentials writes them. Older timings lack the background fields and duration,
    # which is kept apart from their being nil.
    TIMING_IVARS = [:@bgX, :@name, :@flashColor, :@colorGreen, :@timingType, :@pitch, :@flashScope, :@colorRed, :@frame,
                    :@opacity, :@volume, :@colorAlpha, :@bgY, :@duration, :@flashDuration, :@colorBlue].freeze
    # A timing's fields in text order, each written where the timing has it, then flash
    TIMING_FIELDS = { "frame" => :@frame, "type" => :@timingType, "name" => :@name, "volume" => :@volume,
                      "pitch" => :@pitch, "bg_x" => :@bgX, "bg_y" => :@bgY, "opacity" => :@opacity, "red" => :@colorRed,
                      "green" => :@colorGreen, "blue" => :@colorBlue, "alpha" => :@colorAlpha,
                      "duration" => :@duration }.freeze
    TIMING_REQUIRED = ["frame", "type", "name", "volume", "pitch"].freeze
    # Written as one flash field: scope, duration, then the color's four doubles
    TIMING_FLASH = [:@flashScope, :@flashDuration, :@flashColor].freeze
    # A cel is AnimationPlayer.rb's AnimFrame: 27 values, of which 9 and 10 are always nil and left out
    CEL_SIZE = 27
    CEL_UNUSED = [9, 10].freeze

    # Animations.rxdata's RPG::Animation, in the order RMXP writes it more often
    MAP_ANIMATION_IVARS = [:@name, :@animation_name, :@frames, :@frame_max, :@position, :@timings, :@id,
                           :@animation_hue].freeze
    MAP_ANIMATION_FIELDS = ["animation_name", "animation_hue", "position"].freeze
    FRAME_IVARS = [:@cell_max, :@cell_data].freeze
    MAP_TIMING_IVARS = [:@flash_color, :@condition, :@flash_scope, :@se, :@flash_duration, :@frame].freeze
    # A timing's fields in text order, then flash as in PkmnAnimations
    MAP_TIMING_FIELDS = { "frame" => :@frame, "condition" => :@condition, "se" => :@se }.freeze
    MAP_TIMING_FLASH = [:@flash_scope, :@flash_duration, :@flash_color].freeze
    # A cel's values: pattern, x, y, zoom, angle, mirror, opacity, blend
    CEL_FIELDS = 8

    # A tracked data file's text: the data's class tells the files apart
    def self.to_text(data)
        begin
            object = Marshal.load(data) # rubocop:disable Security/MarshalLoad -- data from the user's own checkout
        rescue StandardError => e
            raise Error, "not a tracked data file: #{e.message}"
        end
        # First, as PBAnimations is an Array
        return Encoder.new.animations_text(object) if object.is_a?(::PBAnimations)
        return Encoder.new.tileset_text(object) if object.is_a?(Array) && object.any?(::RPG::Tileset)
        return Encoder.new.map_animations_text(object) if object.is_a?(Array) && object.any?(::RPG::Animation)
        return Encoder.new.common_text(object) if object.is_a?(Array)
        return Encoder.new.info_text(object) if object.is_a?(Hash)
        return Encoder.new.system_text(object) if object.is_a?(::RPG::System)
        return Encoder.new.map_text(object)
    end

    # The tracked data file whose kind the text's first line names
    def self.to_map(text)
        return Marshal.dump(Decoder.new(text).decode)
    end

    # The instance variables an object must have exactly, as a hash from each to its value
    def self.fields(object, klass, ivars)
        raise Error, "expected #{klass}, found #{object.class}" unless object.is_a?(klass)
        extra = object.instance_variables - ivars
        raise Error, "#{object.class} has unexpected #{extra.join(', ')}" unless extra.empty?
        missing = ivars - object.instance_variables
        raise Error, "#{object.class} lacks #{missing.join(', ')}" unless missing.empty?
        values = {}
        ivars.each { |ivar| values[ivar] = object.instance_variable_get(ivar) }
        return values
    end

    def self.build(klass, ivars, values)
        object = klass.allocate
        ivars.each_with_index { |ivar, index| object.instance_variable_set(ivar, values[index]) }
        return object
    end

    # Whether a block end follows its choice command directly, with no empty command between
    def self.first_choice?(previous, code, indent)
        return previous && previous[0] == CHOICES && previous[1] == indent && [402, 403].include?(code)
    end

    class Encoder
        ESCAPED = /["\\\x00-\x1f\x7f]/

        def map_text(map)
            values = RxMap.fields(map, ::RPG::Map, MAP_IVARS)
            lines = ["rxmap #{VERSION}"]
            MAP_FIELDS.each do |name|
                value = values[:"@#{name}"]
                next if name == "encounter_list" && value == []
                lines << "#{name} #{value_text(value)}"
            end
            events = values[:@events]
            raise Error, "events aren't a hash" unless events.is_a?(Hash)
            raise Error, "an event key isn't an integer" unless events.keys.all?(Integer)
            events.keys.sort.each do |id|
                lines << ""
                event_lines(id, events[id], lines)
            end
            tile_lines(values, lines)
            return lines.join("\n") << "\n"
        end

        # CommonEvents.rxdata: an array of common events by ID, with nothing at 0. Commands sit one
        # level below their common event, level with its fields.
        def common_text(events)
            raise Error, "the common events lack their empty first entry" unless !events.empty? && events[0].nil?
            lines = ["rxcommon #{VERSION}"]
            events.each_with_index do |event, id|
                next if id == 0
                values = RxMap.fields(event, ::RPG::CommonEvent, COMMON_IVARS)
                raise Error, "it has ID #{values[:@id].inspect}" unless values[:@id] == id
                raise Error, "its name isn't a string" unless values[:@name].is_a?(String)
                lines << "" << "CommonEvent #{id} #{quote(values[:@name])}"
                field_lines("", values, COMMON_DEFAULTS, lines, "  ")
                list_lines(values[:@list], lines, 1)
            rescue Error => e
                raise Error, "common event #{id}: #{e.message}"
            end
            return lines.join("\n") << "\n"
        end

        # MapInfos.rxdata: a hash from map ID to the map's place in RMXP's map tree. Each map is one
        # line, in the tree's order and indented under its parent, which stand for its order and
        # parent_id: adding a map then adds one line rather than renumbering every map below it.
        def info_text(infos)
            raise Error, "a map info key isn't a positive integer" unless infos.keys.all? { |id| id.is_a?(Integer) && id > 0 }
            values = {}
            children = Hash.new { |hash, id| hash[id] = [] }
            infos.each do |id, info|
                values[id] = RxMap.fields(info, ::RPG::MapInfo, INFO_IVARS)
                v = values[id]
                raise Error, "its name isn't a string" unless v[:@name].is_a?(String)
                raise Error, "expanded isn't true or false" unless [true, false].include?(v[:@expanded])
                [:@order, :@parent_id, :@scroll_x, :@scroll_y].each do |ivar|
                    raise Error, "#{ivar.to_s[1..]} isn't an integer" unless v[ivar].is_a?(Integer)
                end
                parent = v[:@parent_id]
                raise Error, "its parent #{parent} isn't a map" unless parent == 0 || infos.key?(parent)
                children[parent] << id
            rescue Error => e
                raise Error, "map #{id}: #{e.message}"
            end
            children.each_value { |ids| ids.sort_by! { |id| values[id][:@order] } }
            lines = ["rxinfos #{VERSION}", ""]
            visit = lambda do |id, depth|
                v = values[id]
                place = lines.size - 1
                raise Error, "map #{id} has order #{v[:@order]} but is map #{place} in the tree" unless v[:@order] == place
                expanded = v[:@expanded] ? " expanded" : ""
                lines << "#{'  ' * depth}Map #{id} #{quote(v[:@name])}#{expanded} scroll #{v[:@scroll_x]} #{v[:@scroll_y]}"
                children[id].each { |child| visit.call(child, depth + 1) }
            end
            children[0].each { |id| visit.call(id, 0) }
            raise Error, "a map's parents form a loop" unless lines.size - 2 == infos.size
            return lines.join("\n") << "\n"
        end

        # Tilesets.rxdata: an array of tilesets by ID, with nothing at 0. Each table is written as a
        # line of its autotiles' values, then a numbered line per row of the tileset's image: rows
        # repeat often, and the numbers keep git from matching the wrong ones.
        def tileset_text(tilesets)
            raise Error, "the tilesets lack their empty first entry" unless tilesets[0].nil?
            lines = ["rxtiles #{VERSION}"]
            tilesets.each_with_index do |tileset, id|
                next if id == 0
                values = RxMap.fields(tileset, ::RPG::Tileset, TILESET_IVARS)
                raise Error, "it has ID #{values[:@id].inspect}" unless values[:@id] == id
                raise Error, "its name isn't a string" unless values[:@name].is_a?(String)
                lines << "" << "Tileset #{id} #{quote(values[:@name])}"
                field_lines("", values, TILESET_DEFAULTS, lines, "  ")
                sizes = TILESET_TABLES.map { |name, ivar| tileset_table_lines(name, values[ivar], lines) }
                raise Error, "its tables differ in size" unless sizes.uniq.size == 1
            rescue Error => e
                raise Error, "tileset #{id}: #{e.message}"
            end
            return lines.join("\n") << "\n"
        end

        # A tileset table's lines, leaving out an empty one, and its size
        def tileset_table_lines(name, table, lines)
            raise Error, "#{name} isn't a Table" unless table.is_a?(::Table)
            data = table._dump(0)
            dimensions, width, height, depth, size = data.unpack("V5")
            fits = data.bytesize >= 20 && dimensions == 1 && height == 1 && depth == 1 && size == width &&
                   data.bytesize == 20 + (2 * size)
            raise Error, "#{name} isn't a one-dimensional table" unless fits
            raise Error, "#{name} doesn't hold whole rows" unless size >= TILES_START && (size - TILES_START) % TILESET_ROW == 0
            values = data.unpack("@20v*")
            blank = Array.new(AUTOTILE_BLOCK, 0)
            blank[0] = BLANK_TILE_PRIORITY if name == "Priorities"
            raise Error, "#{name} isn't #{blank[0]} for the blank tile and 0 for no autotile" unless values[0, AUTOTILE_BLOCK] == blank
            autotiles = Array.new(AUTOTILES) do |index|
                block = values[AUTOTILE_BLOCK * (index + 1), AUTOTILE_BLOCK]
                raise Error, "#{name} differs within autotile #{index + 1}" unless block.uniq.size == 1
                block[0]
            end
            rows = values[TILES_START..].each_slice(TILESET_ROW).to_a
            return size if rows.empty? && autotiles.all?(0)
            lines << "  #{name}"
            lines << "    autotiles #{autotiles.join(' ')}" unless autotiles.all?(0)
            rows.each_with_index { |row, index| lines << "    #{index}: #{row.join(' ')}" }
            return size
        end

        # System.rxdata: the project's settings, then its switch and variable names. Each name is a
        # numbered line, and an empty one is left out: names are looked up by number.
        def system_text(system)
            values = RxMap.fields(system, ::RPG::System, SYSTEM_IVARS)
            lines = ["rxsystem #{VERSION}"]
            SYSTEM_FIELDS.each do |name|
                value = values[:"@#{name}"]
                value = test_battler_values(value) if name == "test_battlers"
                lines << "#{name} #{value_text(value)}"
            end
            words = RxMap.fields(values[:@words], ::RPG::System::Words, WORDS_IVARS)
            WORDS_FIELDS.each { |name| lines << "words.#{name} #{value_text(words[:"@#{name}"])}" }
            SYSTEM_NAMES.each do |block, ivar|
                names = values[ivar]
                valid = names.is_a?(Array) && !names.empty? && names[0].nil? && names[1..].all?(String)
                raise Error, "#{block.downcase} aren't names after an empty first entry" unless valid
                lines << "" << "#{block} #{names.size - 1}"
                names.each_with_index { |name, id| lines << "  #{id} #{quote(name)}" if id > 0 && !name.empty? }
            end
            return lines.join("\n") << "\n"
        end

        def test_battler_values(battlers)
            raise Error, "test_battlers isn't an array" unless battlers.is_a?(Array)
            return battlers.map do |battler|
                values = RxMap.fields(battler, ::RPG::System::TestBattler, TEST_BATTLER_IVARS).values
                raise Error, "a test battler's value isn't an integer" unless values.all?(Integer)
                values
            end
        end

        # PkmnAnimations.rxdata: the battle animations in the editor's order, which names don't
        # settle, as names repeat. Frames aren't numbered, since inserting one renumbers the rest;
        # each cel is a line numbered by its slot, as slots leave gaps.
        def animations_text(animations)
            values = RxMap.fields(animations, ::PBAnimations, ANIMATIONS_IVARS)
            raise Error, "the animations hold values outside @array" unless Array.instance_method(:empty?).bind_call(animations)
            raise Error, "the animations' @array isn't an array" unless values[:@array].instance_of?(Array)
            lines = ["rxanims #{VERSION}"]
            values[:@array].each_with_index do |animation, index|
                animation_lines(animation, lines)
            rescue Error => e
                raise Error, "animation #{index}: #{e.message}"
            end
            return lines.join("\n") << "\n"
        end

        def animation_lines(animation, lines)
            ivars = ANIMATION_IVARS
            ivars -= [:@targets] unless animation.instance_variable_defined?(:@targets)
            values = RxMap.fields(animation, ::PBAnimation, ivars)
            raise Error, "it holds values outside @array" unless Array.instance_method(:empty?).bind_call(animation)
            raise Error, "its name isn't a string" unless values[:@name].is_a?(String)
            fields = ANIMATION_FIELDS.filter_map do |name, ivar|
                next unless values.key?(ivar)
                next if ivar == :@id && values[ivar].eql?(NO_ANIMATION_ID)
                "#{name} #{value_text(values[ivar])}"
            end
            lines << "" << "Animation #{quote(values[:@name])}" << "  #{fields.join(' ')}"
            raise Error, "its timings aren't an array" unless values[:@timing].instance_of?(Array)
            values[:@timing].each { |timing| lines << "  Timing #{timing_text(timing)}" }
            raise Error, "its frames aren't an array" unless values[:@array].instance_of?(Array)
            values[:@array].each_with_index do |frame, index|
                raise Error, "frame #{index} isn't an array" unless frame.instance_of?(Array)
                used = (frame.rindex { |cel| !cel.nil? } || -1) + 1
                lines << (frame.size == used ? "  Frame" : "  Frame slots #{frame.size}")
                frame.each_with_index do |cel, slot|
                    lines << "    #{slot}: #{cel_text(cel)}" unless cel.nil?
                rescue Error => e
                    raise Error, "frame #{index}, slot #{slot}: #{e.message}"
                end
            end
        end

        def timing_text(timing)
            ivars = TIMING_IVARS.select do |ivar|
                timing.instance_variable_defined?(ivar) || TIMING_FLASH.include?(ivar) ||
                    TIMING_REQUIRED.include?(TIMING_FIELDS.key(ivar))
            end
            values = RxMap.fields(timing, ::PBAnimTiming, ivars)
            parts = TIMING_FIELDS.filter_map { |name, ivar| "#{name} #{value_text(values[ivar])}" if values.key?(ivar) }
            scope, duration, color = values.values_at(*TIMING_FLASH)
            raise Error, "a timing's flash color isn't a Color" unless color.is_a?(::Color)
            parts << "flash #{value_text(scope)} #{value_text(duration)} #{doubles_text(color).delete(',')}"
            return parts.join(" ")
        end

        def cel_text(cel)
            fits = cel.instance_of?(Array) && cel.size == CEL_SIZE && CEL_UNUSED.all? { |index| cel[index].nil? }
            raise Error, "a cel isn't #{CEL_SIZE} values with #{CEL_UNUSED.join(' and ')} nil" unless fits
            return cel.each_with_index.filter_map { |value, index|
                next if CEL_UNUSED.include?(index)
                raise Error, "a cel's value isn't a number" unless value.is_a?(Integer) || value.is_a?(Float)
                value.is_a?(Integer) ? value.to_s : value_text(value)
            }.join(" ")
        end

        # Animations.rxdata: RMXP's animations by ID, with nothing at 0, which events show on the
        # map. Frames aren't numbered, as in PkmnAnimations. A cel is a line of its values numbered
        # by its slot, written even where its pattern is -1 (none), as RMXP keeps the rest.
        def map_animations_text(animations)
            raise Error, "the animations lack their empty first entry" unless animations[0].nil?
            lines = ["rxmapanims #{VERSION}"]
            animations.each_with_index do |animation, id|
                map_animation_lines(id, animation, lines) if id > 0
            rescue Error => e
                raise Error, "animation #{id}: #{e.message}"
            end
            return lines.join("\n") << "\n"
        end

        def map_animation_lines(id, animation, lines)
            values = RxMap.fields(animation, ::RPG::Animation, MAP_ANIMATION_IVARS)
            raise Error, "it has ID #{values[:@id].inspect}" unless values[:@id] == id
            raise Error, "its name isn't a string" unless values[:@name].is_a?(String)
            frames = values[:@frames]
            raise Error, "its frames aren't an array" unless frames.instance_of?(Array)
            raise Error, "its frame_max isn't its #{frames.size} frames" unless values[:@frame_max] == frames.size
            raise Error, "its timings aren't an array" unless values[:@timings].instance_of?(Array)
            fields = MAP_ANIMATION_FIELDS.map { |name| "#{name} #{value_text(values[:"@#{name}"])}" }
            lines << "" << "Animation #{id} #{quote(values[:@name])}" << "  #{fields.join(' ')}"
            values[:@timings].each { |timing| lines << "  Timing #{map_timing_text(timing)}" }
            frames.each_with_index do |frame, index|
                lines << "  Frame"
                frame_cels(frame).each_with_index { |cel, slot| lines << "    #{slot}: #{cel.join(' ')}" }
            rescue Error => e
                raise Error, "frame #{index}: #{e.message}"
            end
        end

        def map_timing_text(timing)
            values = RxMap.fields(timing, ::RPG::Animation::Timing, MAP_TIMING_IVARS)
            parts = MAP_TIMING_FIELDS.map { |name, ivar| "#{name} #{value_text(values[ivar])}" }
            scope, duration, color = values.values_at(*MAP_TIMING_FLASH)
            raise Error, "a timing's flash color isn't a Color" unless color.is_a?(::Color)
            parts << "flash #{value_text(scope)} #{value_text(duration)} #{doubles_text(color).delete(',')}"
            return parts.join(" ")
        end

        # A frame's cels, from its table's columns: one per cel, a row per value
        def frame_cels(frame)
            values = RxMap.fields(frame, ::RPG::Animation::Frame, FRAME_IVARS)
            count = values[:@cell_max]
            raise Error, "its cell_max isn't an integer" unless count.is_a?(Integer)
            raise Error, "its cells aren't a Table" unless values[:@cell_data].is_a?(::Table)
            data = values[:@cell_data]._dump(0)
            fits = data.bytesize == 20 + (2 * count * CEL_FIELDS) &&
                   data.unpack("V5") == [2, count, CEL_FIELDS, 1, count * CEL_FIELDS]
            raise Error, "its cells aren't a table of #{count} cels by #{CEL_FIELDS}" unless fits
            cells = data.unpack("@20s<*")
            return Array.new(count) { |cel| Array.new(CEL_FIELDS) { |field| cells[cel + (field * count)] } }
        end

        def tile_lines(values, lines)
            table = values[:@data]
            raise Error, "the tiles aren't a Table" unless table.is_a?(::Table)
            data = table._dump(0)
            dimensions, width, height, depth, size = data.unpack("V5")
            fits = data.bytesize >= 20 && dimensions == 3 && size == width * height * depth && data.bytesize == 20 + (2 * size)
            raise Error, "the tiles aren't a three-dimensional table" unless fits
            raise Error, "the map has no tiles" if size == 0
            raise Error, "the map's width and height differ from its tiles'" unless values[:@width] == width && values[:@height] == height
            tiles = data.unpack("@20v*")
            depth.times do |layer|
                lines << "" << "Layer #{layer}"
                height.times { |row| lines << "  #{tiles[((layer * height) + row) * width, width].join(' ')}" }
            end
        end

        def event_lines(id, event, lines)
            values = RxMap.fields(event, ::RPG::Event, EVENT_IVARS)
            raise Error, "event #{id} has ID #{values[:@id].inspect}" unless values[:@id] == id
            name = values[:@name]
            x = values[:@x]
            y = values[:@y]
            raise Error, "event #{id}'s name isn't a string" unless name.is_a?(String)
            raise Error, "event #{id}'s position isn't integers" unless x.is_a?(Integer) && y.is_a?(Integer)
            lines << "Event #{id} #{quote(name)} at #{x},#{y}"
            raise Error, "event #{id}'s pages aren't an array" unless values[:@pages].is_a?(Array)
            values[:@pages].each_with_index do |page, index|
                page_lines(page, lines)
            rescue Error => e
                raise Error, "event #{id}, page #{index + 1}: #{e.message}"
            end
        end

        def page_lines(page, lines)
            values = RxMap.fields(page, ::RPG::Event::Page, PAGE_IVARS)
            lines << "  Page"
            condition = RxMap.fields(values[:@condition], ::RPG::Event::Page::Condition,
                                     CONDITION_DEFAULTS.keys.map { |name| :"@#{name}" })
            field_lines("condition.", condition, CONDITION_DEFAULTS, lines)
            graphic = RxMap.fields(values[:@graphic], ::RPG::Event::Page::Graphic,
                                   GRAPHIC_DEFAULTS.keys.map { |name| :"@#{name}" })
            field_lines("graphic.", graphic, GRAPHIC_DEFAULTS, lines)
            PAGE_DEFAULTS.each_key do |name|
                field_lines("", values, { name => PAGE_DEFAULTS[name] }, lines)
                next unless name == PAGE_FIELDS_BEFORE_ROUTE.last
                repeat, skippable, steps = route_parts(values[:@move_route])
                next if repeat == true && skippable == false && steps.empty?
                lines << "    move_route repeat #{repeat}, skippable #{skippable}"
                steps.each { |step| lines << "      #{step}" }
            end
            list_lines(values[:@list], lines)
        end

        def field_lines(prefix, values, defaults, lines, pad = "    ")
            defaults.each do |name, default|
                value = values[:"@#{name}"]
                next if value.instance_of?(default.class) && value == default
                lines << "#{pad}#{prefix}#{name} #{value_text(value)}"
            end
        end

        # A move route's repeat and skippable flags and its steps' text
        def route_parts(route)
            values = RxMap.fields(route, ::RPG::MoveRoute, ROUTE_IVARS)
            repeat = values[:@repeat]
            skippable = values[:@skippable]
            raise Error, "a move route's flags aren't true or false" unless [true, false].include?(repeat) && [true, false].include?(skippable)
            steps = values[:@list]
            raise Error, "a move route's steps aren't an array" unless steps.is_a?(Array)
            *steps, last = steps
            raise Error, "a move route doesn't end with an empty step" unless last && step_text(last) == "Step 0"
            return repeat, skippable, steps.map { |step| step_text(step) }
        end

        # A step's line, or "Step 0" for the empty step that ends a route
        def step_text(step)
            values = RxMap.fields(step, ::RPG::MoveCommand, STEP_IVARS)
            code = values[:@code]
            parameters = values[:@parameters]
            raise Error, "a move step's code isn't an integer" unless code.is_a?(Integer)
            raise Error, "a move step's parameters aren't an array" unless parameters.is_a?(Array)
            return "Step 0" if code == 0 && parameters.empty?
            raise Error, "an empty move step has parameters, or is mid-route" if code == 0
            raise Error, "a move step has a negative code" if code < 0
            return "Step #{STEPS[code] || code}#{parameters_text(parameters)}"
        end

        # Writes a command list whose indent 0 is depth levels in
        def list_lines(list, lines, depth = 2)
            raise Error, "the command list isn't an array" unless list.is_a?(Array)
            commands = list.map do |command|
                values = RxMap.fields(command, ::RPG::EventCommand, COMMAND_IVARS)
                code, indent, parameters = values.values
                raise Error, "a command's code isn't an integer" unless code.is_a?(Integer)
                raise Error, "command #{code}'s indent isn't a whole number" unless indent.is_a?(Integer) && indent >= 0
                raise Error, "command #{code}'s parameters aren't an array" unless parameters.is_a?(Array)
                [code, indent, parameters]
            end
            raise Error, "the command list doesn't end with an empty command" unless commands.pop == [0, 0, []]
            index = 0
            while index < commands.size
                code, indent, parameters = commands[index]
                if code == 0
                    following = commands[index + 1]
                    fits = parameters.empty? && following && BLOCK_ENDS.include?(following[0]) && following[1] == indent - 1
                    raise Error, "command #{index + 1} is an empty command that doesn't end a block" unless fits
                elsif code < 0
                    raise Error, "command #{index + 1} has a negative code"
                elsif BLOCK_ENDS.include?(code)
                    # Decoding puts an empty command back unless the command written before is the choice opening this branch
                    empty = index > 0 && commands[index - 1] == [0, indent + 1, []]
                    written = commands[index - (empty ? 2 : 1)] if index >= (empty ? 2 : 1)
                    if empty == RxMap.first_choice?(written, code, indent)
                        raise Error, "command #{index + 1} ends a block #{empty ? 'with' : 'without'} an empty command before it"
                    end
                end
                if code == MOVE_ROUTE
                    index += route_command_lines(commands, index, lines, depth)
                elsif code == MOVE_STEP
                    raise Error, "command #{index + 1} is a move step that doesn't follow its move route"
                elsif code != 0
                    lines << "#{'  ' * (indent + depth)}#{COMMANDS[code] || code}#{parameters_text(parameters)}"
                end
                index += 1
            end
        end

        # Writes a MoveRoute command and checks the step commands after it. Returns their count.
        def route_command_lines(commands, index, lines, depth)
            _code, indent, parameters = commands[index]
            raise Error, "command #{index + 1} isn't a character and a move route" unless parameters.size == 2
            repeat, skippable, steps = route_parts(parameters[1])
            pad = "  " * (indent + depth)
            lines << "#{pad}MoveRoute #{value_text(parameters[0])}, repeat #{repeat}, skippable #{skippable}"
            steps.each_with_index do |step, offset|
                lines << "#{pad}  #{step}"
                following = commands[index + 1 + offset]
                fits = following && following[0] == MOVE_STEP && following[1] == indent && following[2].size == 1 &&
                       step_text(following[2][0]) == step
                raise Error, "command #{index + 1}'s step commands don't match its route" unless fits
            end
            return steps.size
        end

        def parameters_text(parameters)
            return "" if parameters.empty?
            return " #{list_text(parameters)}"
        end

        def list_text(values)
            return values.map { |value| value_text(value) }.join(", ")
        end

        def value_text(value)
            case value
            when String
                return quote(value)
            when Integer, true, false, nil
                return value.inspect
            when Float
                raise Error, "#{value} can't be written" unless value.finite?
                return value.to_s
            when Array
                return "[#{list_text(value)}]"
            when ::RPG::AudioFile
                audio = RxMap.fields(value, ::RPG::AudioFile, AUDIO_IVARS)
                return "Audio(#{list_text(audio.values)})"
            when ::Tone
                return "Tone(#{doubles_text(value)})"
            when ::Color
                return "Color(#{doubles_text(value)})"
            else
                raise Error, "a #{value.class} can't be written"
            end
        end

        # Four doubles. Each is written exactly, as a whole number where it is one.
        def doubles_text(value)
            data = value._dump(0)
            raise Error, "a #{value.class} isn't four doubles" unless data.bytesize == 32
            return data.unpack("E4").map { |double|
                raise Error, "#{double} can't be written" unless double.finite?
                double.to_s.sub(/\.0\z/, "")
            }.join(", ")
        end

        # Quoted, escaping only quotes, backslashes, control characters and invalid UTF-8 bytes
        def quote(string)
            text = string.dup.force_encoding(Encoding::UTF_8)
            return "\"#{escape(text)}\"" if text.valid_encoding?
            parts = text.each_char.map { |char| char.valid_encoding? ? escape(char) : hex(char) }
            return "\"#{parts.join}\""
        end

        def escape(text)
            return text.gsub(ESCAPED) { |char|
                if char == "\n"
                    "\\n"
                elsif ["\"", "\\"].include?(char)
                    "\\#{char}"
                else
                    hex(char)
                end
            }
        end

        def hex(char)
            return char.bytes.map { |byte| format("\\x%02X", byte) }.join
        end
    end

    # Reads a text a line at a time. Lines are kept as bytes, since indexing UTF-8 is slow.
    class Decoder
        NAME = /\G([A-Z][A-Za-z0-9]*\+?|\d+)/n
        TOKEN = /\G[-+.\w]+/n
        # Numbers only as the encoder writes them: no leading zeros, and no -0 integer. A float's -0
        # is its own value. Floats are checked by writing them again, since a pattern can't tell
        # Ruby's shortest digits from longer ones.
        WHOLE = /(?:0|[1-9]\d*)/n
        SIGNED = /(?:0|-?[1-9]\d*)/n
        INTEGER = /\A#{SIGNED}\z/n
        TILE_ROW = /\A  #{WHOLE}( #{WHOLE})*\z/n
        LAYER = /\ALayer (#{WHOLE})\z/n
        STRING_RUN = /\G[^"\\]*/n
        HEX_ESCAPE = /\G\\x(\h\h)/n

        # A float written as Encoder#value_text writes one, or nil
        def self.float(token)
            value = token.to_f
            return value if value.to_s == token
        end

        # A double written as Encoder#doubles_text writes one, or nil
        def self.double(token)
            value = token.to_f
            return value if value.to_s.sub(/\.0\z/, "") == token
        end

        def initialize(text)
            @text = text.b
        end

        # The tracked data file whose kind the first line names
        def decode
            @fields = {}
            @events = {}
            @layers = []
            @commons = [nil]
            @infos = {}
            @ancestors = []
            @tilesets = [nil]
            @tileset = nil
            @system_names = {}
            @names = nil
            @animations = []
            @map_animations = [nil]
            @frame = nil
            @event = nil
            @page = nil
            @layer = nil
            kind = nil
            @text.split("\n", -1).each_with_index do |line, index|
                line = line.chomp("\r")
                next if line.empty?
                begin
                    case kind
                    when "rxmap" then read_line(line)
                    when "rxcommon" then read_common_line(line)
                    when "rxinfos" then read_info_line(line)
                    when "rxtiles" then read_tileset_line(line)
                    when "rxsystem" then read_system_line(line)
                    when "rxanims" then read_animation_line(line)
                    when "rxmapanims" then read_map_animation_line(line)
                    else
                        kinds = "rxmap|rxcommon|rxinfos|rxtiles|rxsystem|rxanims|rxmapanims"
                        kind, version = line.match(/\A(#{kinds}) (#{WHOLE})\z/n)&.captures
                        raise Error, "not a tracked data file's text" unless kind
                        raise Error, "written by #{kind} #{version}, but this is #{kind} #{VERSION}" unless version.to_i == VERSION
                    end
                rescue Error => e
                    raise Error, "line #{index + 1}: #{e.message}"
                end
            end
            raise Error, "not a tracked data file's text" unless kind
            finish_page
            return build_map if kind == "rxmap"
            return @commons if kind == "rxcommon"
            return build_tilesets if kind == "rxtiles"
            return build_system if kind == "rxsystem"
            return build_animations if kind == "rxanims"
            return build_map_animations if kind == "rxmapanims"
            return @infos
        end

        def read_map_animation_line(line)
            spaces = line[/\A */n].size
            animation = @map_animations.last
            if spaces == 0 && line.start_with?("Animation ")
                parser = Parser.new(line, 10)
                id = parser.integer
                parser.expect(" ")
                name = parser.string
                parser.finish
                raise Error, "animation #{id} should be animation #{@map_animations.size}" unless id == @map_animations.size
                @map_animations << { id: id, name: name, fields: nil, timings: [], frames: [] }
                @frame = nil
            elsif spaces == 2 && animation && line == "  Frame"
                @frame = []
                animation[:frames] << @frame
            elsif spaces == 2 && animation && line.start_with?("  Timing ")
                raise Error, "a timing after a frame" if @frame
                animation[:timings] << read_pairs(Parser.new(line, 9), MAP_TIMING_FIELDS.keys + ["flash"])
            elsif spaces == 2 && animation && !animation[:fields]
                raise Error, "the animation's fields after its timings or frames" unless animation[:timings].empty? && !@frame
                animation[:fields] = read_pairs(Parser.new(line, 2), MAP_ANIMATION_FIELDS)
            elsif spaces == 4 && @frame && (match = line.match(/\A    (#{WHOLE}): ((#{SIGNED} ){#{CEL_FIELDS - 1}}#{SIGNED})\z/n))
                raise Error, "slot #{match[1]} should be slot #{@frame.size}" unless match[1] == @frame.size.to_s
                @frame << match[2].split.map { |value|
                    raise Error, "#{value} doesn't fit 16 bits" unless value.size <= 6 && (-0x8000..0x7FFF).cover?(value.to_i)
                    value.to_i
                }
            else
                raise Error, "unexpected line"
            end
        end

        def build_map_animations
            return @map_animations.map do |animation|
                next nil unless animation
                begin
                    build_map_animation(animation)
                rescue Error => e
                    raise Error, "animation #{animation[:id]}: #{e.message}"
                end
            end
        end

        def build_map_animation(animation)
            fields = animation[:fields] || raise(Error, "it lacks its fields line")
            missing = MAP_ANIMATION_FIELDS - fields.keys
            raise Error, "it lacks #{missing.join(', ')}" unless missing.empty?
            frames = animation[:frames].map do |cels|
                count = cels.size
                values = Array.new(count * CEL_FIELDS)
                cels.each_with_index { |cel, slot| cel.each_with_index { |value, field| values[slot + (field * count)] = value } }
                table = ::Table._load([2, count, CEL_FIELDS, 1, values.size].pack("V5") + values.pack("s<*"))
                RxMap.build(::RPG::Animation::Frame, FRAME_IVARS, [count, table])
            end
            timings = animation[:timings].map do |pairs|
                missing = MAP_TIMING_FIELDS.keys + ["flash"] - pairs.keys
                raise Error, "a timing lacks #{missing.join(', ')}" unless missing.empty?
                scope, duration, color = pairs["flash"]
                RxMap.build(::RPG::Animation::Timing, MAP_TIMING_IVARS,
                            [color, pairs["condition"], scope, pairs["se"], duration, pairs["frame"]])
            end
            values = [animation[:name], fields["animation_name"], frames, frames.size, fields["position"], timings,
                      animation[:id], fields["animation_hue"]]
            return RxMap.build(::RPG::Animation, MAP_ANIMATION_IVARS, values)
        end

        def read_animation_line(line)
            spaces = line[/\A */n].size
            animation = @animations.last
            if spaces == 0 && line.start_with?("Animation ")
                parser = Parser.new(line, 10)
                name = parser.string
                parser.finish
                @animations << { name: name, fields: nil, timings: [], frames: [] }
                @frame = nil
            elsif spaces == 2 && animation && (match = line.match(/\A  Frame(?: slots (#{WHOLE}))?\z/n))
                @frame = { slots: match[1]&.to_i, cels: {} }
                animation[:frames] << @frame
            elsif spaces == 2 && animation && line.start_with?("  Timing ")
                raise Error, "a timing after a frame" if @frame
                animation[:timings] << read_pairs(Parser.new(line, 9), TIMING_FIELDS.keys + ["flash"])
            elsif spaces == 2 && animation && !animation[:fields]
                raise Error, "the animation's fields after its timings or frames" unless animation[:timings].empty? && !@frame
                animation[:fields] = read_pairs(Parser.new(line, 2), ANIMATION_FIELDS.keys)
            elsif spaces == 4 && @frame && (match = line.match(/\A    (#{WHOLE}): /n))
                slot = match[1].to_i
                last = @frame[:cels].keys.last
                raise Error, "slot #{slot} should come after slot #{last}" if last && slot <= last
                @frame[:cels][slot] = cel_values(line[match.end(0)..])
            else
                raise Error, "unexpected line"
            end
        end

        # A line's `name value` pairs, each name at most once
        def read_pairs(parser, names)
            pairs = {}
            loop do
                name = parser.scan(/\G[a-z_]+/n)
                raise Error, "unknown field #{name || parser.rest.inspect}" unless names.include?(name)
                raise Error, "#{name} appears twice" if pairs.key?(name)
                parser.expect(" ")
                pairs[name] = name == "flash" ? read_flash(parser) : parser.value
                break if parser.done?
                parser.expect(" ")
            end
            return pairs
        end

        # A timing's flash scope, duration and color
        def read_flash(parser)
            scope = parser.value
            parser.expect(" ")
            duration = parser.value
            doubles = Array.new(4) do
                parser.expect(" ")
                token = parser.scan(TOKEN)
                value = token && Decoder.double(token)
                raise Error, "expected a number in flash" unless value
                value
            end
            return [scope, duration, ::Color._load(doubles.pack("E4"))]
        end

        def cel_values(text)
            tokens = text.split(" ", -1)
            raise Error, "a cel has #{tokens.size} values, not #{CEL_SIZE - CEL_UNUSED.size}" unless tokens.size == CEL_SIZE - CEL_UNUSED.size
            values = tokens.map do |token|
                next token.to_i if token.match?(INTEGER)
                Decoder.float(token) || raise(Error, "a cel's value #{token} isn't a number")
            end
            CEL_UNUSED.each { |index| values.insert(index, nil) }
            return values
        end

        # @selected, the editor's cursor, starts on the first animation
        def build_animations
            list = @animations.each_with_index.map do |animation, index|
                build_animation(animation)
            rescue Error => e
                raise Error, "animation #{index}: #{e.message}"
            end
            animations = ::PBAnimations.allocate
            animations.instance_variable_set(:@array, list)
            animations.instance_variable_set(:@selected, 0)
            return animations
        end

        def build_animation(animation)
            fields = animation[:fields] || raise(Error, "it lacks its fields line")
            missing = ANIMATION_REQUIRED - fields.keys
            raise Error, "it lacks #{missing.join(', ')}" unless missing.empty?
            frames = animation[:frames].each_with_index.map do |frame, index|
                used = frame[:cels].empty? ? 0 : frame[:cels].keys.last + 1
                raise Error, "frame #{index} has #{frame[:slots]} slots, but a cel in slot #{used - 1}" if frame[:slots] && frame[:slots] < used
                cels = Array.new(frame[:slots] || used)
                frame[:cels].each { |slot, cel| cels[slot] = cel }
                cels
            end
            timings = animation[:timings].map { |pairs| build_timing(pairs) }
            object = ::PBAnimation.allocate
            ANIMATION_IVARS.each do |ivar|
                next if ivar == :@targets && !fields.key?("targets")
                value = case ivar
                        when :@array then frames
                        when :@name then animation[:name]
                        when :@timing then timings
                        when :@id then fields.fetch("id", NO_ANIMATION_ID)
                        else fields.fetch(ANIMATION_FIELDS.key(ivar))
                        end
                object.instance_variable_set(ivar, value)
            end
            return object
        end

        def build_timing(pairs)
            missing = TIMING_REQUIRED + ["flash"] - pairs.keys
            raise Error, "a timing lacks #{missing.join(', ')}" unless missing.empty?
            flash = TIMING_FLASH.zip(pairs["flash"]).to_h
            timing = ::PBAnimTiming.allocate
            TIMING_IVARS.each do |ivar|
                if flash.key?(ivar)
                    timing.instance_variable_set(ivar, flash[ivar])
                elsif pairs.key?(name = TIMING_FIELDS.key(ivar))
                    timing.instance_variable_set(ivar, pairs[name])
                end
            end
            return timing
        end

        # A System field, or a Switches or Variables block and its numbered names
        def read_system_line(line)
            if (match = line.match(/\A(#{SYSTEM_NAMES.keys.join('|')}) (#{WHOLE})\z/n))
                block = match[1]
                raise Error, "#{block} appears twice" if @system_names.key?(block)
                @names = @system_names[block] = { size: match[2].to_i, names: {} }
            elsif @names && line.start_with?("  ")
                parser = Parser.new(line, 2)
                id = parser.integer
                parser.expect(" ")
                name = parser.string
                parser.finish
                last = @names[:names].keys.last || 0
                raise Error, "#{id} should come after #{last}" unless id > last
                raise Error, "#{id} is beyond the #{@names[:size]} slots" unless id <= @names[:size]
                @names[:names][id] = name
            elsif (name = line[/\A([a-z_.0-9]+)(?= )/n, 1]) && system_field?(name)
                raise Error, "#{name} after the names" if @names
                raise Error, "#{name} appears twice" if @fields.key?(name)
                @fields[name] = Parser.new(line, name.size + 1).only_value
            else
                raise Error, "unexpected line"
            end
        end

        def system_field?(name)
            return SYSTEM_FIELDS.include?(name) || (name.start_with?("words.") && WORDS_FIELDS.include?(name[6..]))
        end

        # magic_number, which the game compares with a save's to tell whether the data changed, is
        # taken from the text; edit_map_id, the map RMXP opens on, is the start map.
        def build_system
            missing = SYSTEM_FIELDS + WORDS_FIELDS.map { |name| "words.#{name}" } - @fields.keys
            raise Error, "System lacks #{missing.join(', ')}" unless missing.empty?
            names = SYSTEM_NAMES.keys.map do |block|
                found = @system_names[block] || raise(Error, "System lacks #{block}")
                [nil] + Array.new(found[:size]) { |index| found[:names].fetch(index + 1) { "" } }
            end
            battlers = @fields["test_battlers"]
            raise Error, "test_battlers isn't an array" unless battlers.is_a?(Array)
            battlers = battlers.map do |values|
                fits = values.is_a?(Array) && values.size == TEST_BATTLER_IVARS.size && values.all?(Integer)
                raise Error, "a test battler isn't #{TEST_BATTLER_IVARS.size} integers" unless fits
                RxMap.build(::RPG::System::TestBattler, TEST_BATTLER_IVARS, values)
            end
            words = RxMap.build(::RPG::System::Words, WORDS_IVARS, WORDS_FIELDS.map { |name| @fields["words.#{name}"] })
            values = SYSTEM_IVARS.map do |ivar|
                case ivar
                when :@variables then names[1]
                when :@switches then names[0]
                when :@words then words
                when :@test_battlers then battlers
                when :@magic_number then text_hash
                when :@edit_map_id then @fields["start_map_id"]
                else @fields.fetch(ivar.to_s[1..])
                end
            end
            return RxMap.build(::RPG::System, SYSTEM_IVARS, values)
        end

        # FNV-1a over the text, kept to 30 bits so that Marshal writes it as a plain integer. Carriage
        # returns, which a checkout may add, are skipped: a string holds one only escaped.
        def text_hash
            hash = 0x811C9DC5
            @text.each_byte { |byte| hash = ((hash ^ byte) * 0x01000193) & 0xFFFFFFFF unless byte == 13 }
            return hash & 0x3FFFFFFF
        end

        def read_tileset_line(line)
            spaces = line[/\A */n].size
            tileset = @tileset
            if spaces == 0 && line.start_with?("Tileset ")
                parser = Parser.new(line, 8)
                id = parser.integer
                parser.expect(" ")
                name = parser.string
                parser.finish
                raise Error, "tileset #{id} should be tileset #{@tilesets.size}" unless id == @tilesets.size
                @tileset = { id: id, name: name, fields: {}, tables: {}, table: nil }
                @tilesets << @tileset
            elsif spaces == 2 && tileset && TILESET_TABLES.key?(table_name = line[2..])
                raise Error, "#{table_name} appears twice" if tileset[:tables].key?(table_name)
                tileset[:table] = tileset[:tables][table_name] = { autotiles: nil, rows: [] }
            elsif spaces == 2 && tileset && (name = line[/\A  ([a-z_]+)(?= )/n, 1]) && TILESET_DEFAULTS.key?(name)
                raise Error, "#{name} after a table" if tileset[:table]
                raise Error, "#{name} appears twice" if tileset[:fields].key?(name)
                tileset[:fields][name] = Parser.new(line, name.size + 3).only_value
            elsif spaces == 4 && tileset && tileset[:table]
                read_tileset_table_line(line, tileset[:table])
            else
                raise Error, "unexpected line"
            end
        end

        def read_tileset_table_line(line, table)
            if (values = line[/\A    autotiles ((#{WHOLE} ){#{AUTOTILES - 1}}#{WHOLE})\z/n, 1])
                raise Error, "autotiles after a row" unless table[:rows].empty?
                raise Error, "autotiles appear twice" if table[:autotiles]
                table[:autotiles] = tile_values(values)
            elsif (match = line.match(/\A    (#{WHOLE}): ((#{WHOLE} ){#{TILESET_ROW - 1}}#{WHOLE})\z/n))
                raise Error, "row #{match[1]} should be row #{table[:rows].size}" unless match[1] == table[:rows].size.to_s
                table[:rows] << tile_values(match[2])
            else
                raise Error, "a tileset table's line isn't autotiles or a row of #{TILESET_ROW}"
            end
        end

        def tile_values(text)
            return text.split.map { |tile|
                raise Error, "#{tile} doesn't fit 16 bits" unless tile.size <= 5 && tile.to_i <= 0xFFFF
                tile.to_i
            }
        end

        def build_tilesets
            return @tilesets.map do |tileset|
                next nil unless tileset
                begin
                    rows = tileset[:tables].values.map { |table| table[:rows].size }.max || 0
                    tables = TILESET_TABLES.keys.map do |name|
                        table = tileset[:tables].fetch(name, { autotiles: nil, rows: [] })
                        raise Error, "#{name} has #{table[:rows].size} rows, not #{rows}" unless table[:rows].size == rows
                        blank = Array.new(AUTOTILE_BLOCK, 0)
                        blank[0] = BLANK_TILE_PRIORITY if name == "Priorities"
                        autotiles = (table[:autotiles] || Array.new(AUTOTILES, 0)).flat_map { |value| [value] * AUTOTILE_BLOCK }
                        values = blank + autotiles + table[:rows].flatten
                        ::Table._load([1, values.size, 1, 1, values.size].pack("V5") + values.pack("v*"))
                    end
                    # Copied, since Marshal would otherwise share one autotile_names array between
                    # tilesets, and RMXP may change it in place
                    defaults = TILESET_DEFAULTS.transform_values { |value| value.is_a?(Array) ? value.map(&:dup) : value.dup }
                    f = defaults.merge(tileset[:fields])
                    values = [f["panorama_hue"], tables[2], tileset[:name], f["fog_sy"], f["fog_opacity"], f["panorama_name"],
                              tables[1], f["fog_sx"], f["fog_hue"], f["autotile_names"], tables[0], f["fog_zoom"],
                              f["fog_name"], tileset[:id], f["tileset_name"], f["battleback_name"], f["fog_blend_type"]]
                    RxMap.build(::RPG::Tileset, TILESET_IVARS, values)
                rescue Error => e
                    raise Error, "tileset #{tileset[:id]}: #{e.message}"
                end
            end
        end

        # A map's line in the tree: its depth is its indent, and its order is its line's place
        def read_info_line(line)
            spaces = line[/\A */n].size
            depth = spaces / 2
            raise Error, "unexpected line" unless spaces.even? && line[spaces, 4] == "Map "
            raise Error, "indented below no map" if depth > @ancestors.size
            parser = Parser.new(line, spaces + 4)
            id = parser.integer
            raise Error, "map #{id} isn't a positive ID" unless id > 0
            raise Error, "map #{id} appears twice" if @infos.key?(id)
            parser.expect(" ")
            name = parser.string
            expanded = !parser.scan(/\G expanded/n).nil?
            parser.expect(" scroll ")
            scroll_x = parser.integer
            parser.expect(" ")
            scroll_y = parser.integer
            parser.finish
            parent = depth == 0 ? 0 : @ancestors[depth - 1]
            @ancestors = @ancestors[0, depth] << id
            values = [scroll_x, name, expanded, @infos.size + 1, scroll_y, parent]
            @infos[id] = RxMap.build(::RPG::MapInfo, INFO_IVARS, values)
        end

        def read_common_line(line)
            spaces = line[/\A */n].size
            if spaces == 0 && line.start_with?("CommonEvent ")
                finish_page
                parser = Parser.new(line, 12)
                id = parser.integer
                parser.expect(" ")
                name = parser.string
                parser.finish
                raise Error, "common event #{id} should be common event #{@commons.size}" unless id == @commons.size
                @page = { fields: {}, commands: [], route: nil, base: 2, common: [id, name] }
            elsif spaces >= 2 && @page
                read_page_line(line, spaces)
            else
                raise Error, "unexpected line"
            end
        end

        def read_line(line)
            spaces = line[/\A */n].size
            if spaces == 0
                finish_page
                @event = nil
                @layer = nil
                read_top_line(line)
            elsif spaces == 2 && @layer
                raise Error, "a tile row isn't numbers" unless line =~ TILE_ROW
                @layer << line.split.map { |tile|
                    raise Error, "tile #{tile} doesn't fit 16 bits" unless tile.size <= 5 && tile.to_i <= 0xFFFF
                    tile.to_i
                }
            elsif spaces == 2 && line == "  Page" && @event
                finish_page
                @page = { fields: {}, commands: [], route: nil, base: 4 }
            elsif spaces >= 4 && @page
                read_page_line(line, spaces)
            else
                raise Error, "unexpected line"
            end
        end

        def read_top_line(line)
            if line.start_with?("Event ")
                parser = Parser.new(line, 6)
                id = parser.integer
                parser.expect(" ")
                name = parser.string
                parser.expect(" at ")
                x = parser.integer
                parser.expect(",")
                y = parser.integer
                parser.finish
                raise Error, "event #{id} appears twice" if @events.key?(id)
                @event = [id, name, x, y, []]
                @events[id] = @event
            elsif (number = line[LAYER, 1])
                raise Error, "layer #{number} should be layer #{@layers.size}" unless number.to_i == @layers.size
                @layer = []
                @layers << @layer
            elsif (name = line[/\A[a-z_]+(?= )/n]) && MAP_FIELDS.include?(name)
                raise Error, "#{name} appears twice" if @fields.key?(name)
                @fields[name] = Parser.new(line, name.size + 1).only_value
            else
                raise Error, "unexpected line"
            end
        end

        # A line of a map's page, or of a common event, which is read as a page with only its own
        # fields, whose fields and indent 0 are at its base spaces
        def read_page_line(line, spaces)
            page = @page
            if line[spaces, 5] == "Step " || (line.bytesize == spaces + 4 && line[spaces, 4] == "Step")
                route = page[:route]
                raise Error, "a step without a move route above it" unless route && route[:spaces] == spaces
                route[:steps] << read_step(Parser.new(line, spaces + 5))
                return
            end
            page[:route] = nil
            if spaces == page[:base] && (name = line.byteslice(spaces..)[/\A[a-z][a-z0-9_.]*(?= |\z)/n])
                read_page_field(line, name)
            else
                raise Error, "an indent that isn't a whole level" if spaces.odd?
                read_command(line, spaces)
            end
        end

        def read_page_field(line, name)
            page = @page
            raise Error, "#{name} after a command" unless page[:commands].empty?
            raise Error, "#{name} appears twice" if page[:fields].key?(name)
            parser = Parser.new(line, page[:base] + name.size)
            if name == "move_route" && !page[:common]
                parser.expect(" ")
                value = read_route_flags(parser)
                page[:route] = { spaces: page[:base] + 2, steps: value[2] }
            elsif page[:common] ? COMMON_DEFAULTS.key?(name) : known_page_field?(name)
                parser.expect(" ")
                value = parser.only_value
            else
                raise Error, "unknown field #{name}"
            end
            page[:fields][name] = value
        end

        def known_page_field?(name)
            prefix, field = name.split(".", 2)
            return CONDITION_DEFAULTS.key?(field) if prefix == "condition" && field
            return GRAPHIC_DEFAULTS.key?(field) if prefix == "graphic" && field
            return !field && PAGE_DEFAULTS.key?(name)
        end

        # "repeat true, skippable false", as the two flags and an empty list for the steps below
        def read_route_flags(parser)
            parser.expect("repeat ")
            repeat = parser.boolean
            parser.expect(", skippable ")
            skippable = parser.boolean
            parser.finish
            return [repeat, skippable, []]
        end

        def read_step(parser)
            name = parser.name
            code = STEP_CODES[name]
            unless code
                raise Error, "unknown step #{name}" unless name =~ INTEGER
                code = name.to_i
                raise Error, "step #{code} should be written as #{STEPS[code]}" if STEPS.key?(code)
                raise Error, "the empty step is never written" if code == 0
            end
            return RxMap.build(::RPG::MoveCommand, STEP_IVARS, [code, parser.parameters])
        end

        def read_command(line, spaces)
            commands = @page[:commands]
            indent = (spaces - @page[:base]) / 2
            parser = Parser.new(line, spaces)
            name = parser.name
            code = COMMAND_CODES[name]
            unless code
                raise Error, "unknown command #{name}" unless name =~ INTEGER
                code = name.to_i
                raise Error, "command #{code} should be written as #{COMMANDS[code]}" if COMMANDS.key?(code)
                raise Error, "command #{code} is never written" if [0, MOVE_STEP].include?(code)
            end
            if code == MOVE_ROUTE
                parser.expect(" ")
                character = parser.value
                parser.expect(", ")
                route = read_route_flags(parser)
                @page[:route] = { spaces: spaces + 2, steps: route[2] }
                commands << [code, indent, [character, route]]
            else
                commands << [code, indent, parser.parameters]
            end
        end

        def finish_page
            page = @page
            return unless page
            @page = nil
            return finish_common(page) if page[:common]
            fields = page[:fields]
            condition = CONDITION_DEFAULTS.map { |name, default| fields.fetch("condition.#{name}", default) }
            graphic = GRAPHIC_DEFAULTS.map { |name, default| fields.fetch("graphic.#{name}", default) }
            route = build_route(fields.fetch("move_route", [true, false, []]))
            values = [
                RxMap.build(::RPG::Event::Page::Condition, CONDITION_DEFAULTS.keys.map { |name| :"@#{name}" }, condition),
                RxMap.build(::RPG::Event::Page::Graphic, GRAPHIC_DEFAULTS.keys.map { |name| :"@#{name}" }, graphic),
            ]
            PAGE_DEFAULTS.each do |name, default|
                values << fields.fetch(name, default)
                values << route if name == PAGE_FIELDS_BEFORE_ROUTE.last
            end
            values << build_list(page[:commands])
            @event[4] << RxMap.build(::RPG::Event::Page, PAGE_IVARS, values)
        end

        def finish_common(page)
            id, name = page[:common]
            fields = page[:fields]
            values = [name, build_list(page[:commands]), fields.fetch("trigger", COMMON_DEFAULTS["trigger"]),
                      fields.fetch("switch_id", COMMON_DEFAULTS["switch_id"]), id]
            @commons << RxMap.build(::RPG::CommonEvent, COMMON_IVARS, values)
        end

        def build_route(flags)
            repeat, skippable, steps = flags
            list = steps + [RxMap.build(::RPG::MoveCommand, STEP_IVARS, [0, []])]
            return RxMap.build(::RPG::MoveRoute, ROUTE_IVARS, [repeat, skippable, list])
        end

        # The commands with the derived empty commands and move steps put back
        def build_list(commands)
            list = []
            previous = nil
            commands.each do |code, indent, parameters|
                if BLOCK_ENDS.include?(code) && !RxMap.first_choice?(previous, code, indent)
                    list << command(0, indent + 1, [])
                end
                previous = [code, indent]
                if code == MOVE_ROUTE
                    route = build_route(parameters[1])
                    list << command(code, indent, [parameters[0], route])
                    route.instance_variable_get(:@list)[0...-1].each { |step| list << command(MOVE_STEP, indent, [step]) }
                else
                    list << command(code, indent, parameters)
                end
            end
            list << command(0, 0, [])
            return list
        end

        def command(code, indent, parameters)
            return RxMap.build(::RPG::EventCommand, COMMAND_IVARS, [code, indent, parameters])
        end

        def build_map
            MAP_FIELDS.each do |name|
                raise Error, "the map lacks #{name}" unless @fields.key?(name) || name == "encounter_list"
            end
            raise Error, "the map has no tiles" if @layers.empty? || @layers[0].empty?
            height = @layers[0].size
            width = @layers[0][0].size
            same = @layers.all? { |layer| layer.size == height && layer.all? { |row| row.size == width } }
            raise Error, "the layers' rows differ in length or number" unless same
            tiles = [3, width, height, @layers.size, width * height * @layers.size].pack("V5") + @layers.flatten.pack("v*")
            events = {}
            @events.keys.sort.each { |id| events[id] = RxMap.build(::RPG::Event, EVENT_IVARS, @events[id]) }
            f = @fields
            values = [f["tileset_id"], width, height, f["autoplay_bgm"], f["bgm"], f["autoplay_bgs"], f["bgs"],
                      f.fetch("encounter_list", []), f["encounter_step"], ::Table._load(tiles), events]
            return RxMap.build(::RPG::Map, MAP_IVARS, values)
        end
    end

    # Reads values from one line, as bytes, from a position on
    class Parser
        def initialize(line, position)
            @line = line
            @position = position
        end

        def finish
            raise Error, "unexpected #{rest.inspect}" unless done?
        end

        def done?
            return @position == @line.bytesize
        end

        def rest
            return @line[@position..]
        end

        def expect(literal)
            raise Error, "expected #{literal.inspect} at column #{@position + 1}" unless @line[@position, literal.bytesize] == literal
            @position += literal.bytesize
        end

        def scan(regex)
            match = regex.match(@line, @position)
            return nil unless match
            @position = match.end(0)
            return match[0]
        end

        def name
            return scan(Decoder::NAME) || raise(Error, "expected a name at column #{@position + 1}")
        end

        # A line's remaining values, after a space, or none
        def parameters
            return [] if @position == @line.bytesize
            expect(" ")
            values = [value]
            until @position == @line.bytesize
                expect(", ")
                values << value
            end
            return values
        end

        def only_value
            result = value
            finish
            return result
        end

        def integer
            result = value
            raise Error, "expected an integer" unless result.is_a?(Integer)
            return result
        end

        def boolean
            result = value
            raise Error, "expected true or false" unless [true, false].include?(result)
            return result
        end

        def value
            case @line.getbyte(@position)
            when 34 # "
                return string
            when 91 # [
                return array
            end
            token = scan(Decoder::TOKEN) || raise(Error, "expected a value at column #{@position + 1}")
            case token
            when "true" then return true
            when "false" then return false
            when "nil" then return nil
            when "Audio" then return audio
            when "Tone" then return ::Tone._load(doubles.pack("E4"))
            when "Color" then return ::Color._load(doubles.pack("E4"))
            when Decoder::INTEGER then return token.to_i
            end
            return Decoder.float(token) || raise(Error, "unknown value #{token}")
        end

        def string
            expect("\"")
            result = "".b
            loop do
                result << scan(Decoder::STRING_RUN)
                case @line.getbyte(@position)
                when nil
                    raise Error, "a string isn't closed"
                when 34 # "
                    @position += 1
                    return result.force_encoding(Encoding::UTF_8)
                end
                if (byte = scan(Decoder::HEX_ESCAPE))
                    result << byte[2, 2].hex.chr
                else
                    escaped = @line[@position + 1]
                    raise Error, "unknown escape at column #{@position + 1}" unless ["n", "\"", "\\"].include?(escaped)
                    result << (escaped == "n" ? "\n" : escaped)
                    @position += 2
                end
            end
        end

        def array
            expect("[")
            values = []
            until @line.getbyte(@position) == 93 # ]
                expect(", ") unless values.empty?
                values << value
            end
            @position += 1
            return values
        end

        def audio
            expect("(")
            name = value
            expect(", ")
            volume = value
            expect(", ")
            pitch = value
            expect(")")
            return RxMap.build(::RPG::AudioFile, AUDIO_IVARS, [name, volume, pitch])
        end

        def doubles
            expect("(")
            values = Array.new(4) do |index|
                expect(", ") if index > 0
                token = scan(Decoder::TOKEN)
                value = token && Decoder.double(token)
                raise Error, "expected a number at column #{@position + 1}" unless value
                value
            end
            expect(")")
            return values
        end
    end

    MARSHAL_HEADER = "\x04\x08".b.freeze
    CONFLICT_MARKER = /^(?:<<<<<<<|>>>>>>>)(?: |$)/n
    # What reading text can raise: deeply nested lists overflow the parser's stack
    PARSE_ERRORS = [StandardError, SystemStackError].freeze

    # What git stores for a working-tree file. Text comes back unchanged when it has conflict markers
    # or doesn't parse, since `git diff` cleans a conflicted file and fails if clean does; CI and the
    # debug boot catch it instead, and text that doesn't parse is reported to the block. Text that
    # parses, such as a resolved merge, is stored canonical.
    def self.clean(data)
        return to_text(data) if data.start_with?(MARSHAL_HEADER)
        return data if data.match?(CONFLICT_MARKER)
        begin
            return to_text(to_map(data))
        rescue *PARSE_ERRORS => e
            yield e.message if block_given?
            return data
        end
    end

    # What git writes to the working tree for a stored file. Conflicted text stays text until it's
    # resolved, and a map stored as binary, as before the migration, is already what RMXP reads. An
    # empty file comes back empty, as clean stores one as it is.
    def self.smudge(data)
        return data if data.empty? || data.start_with?(MARSHAL_HEADER) || data.match?(CONFLICT_MARKER)
        return to_map(data)
    end

    # git's long-running filter process ("Long Running Filter Process" in gitattributes(5)), which
    # serves every file of a git command from one Ruby start
    class Filter
        MAX_DATA = 65_516

        def initialize(input, output)
            @input = input
            @output = output
        end

        def run
            handshake
            while (headers = read_list(true))
                serve(headers)
            end
        end

        def handshake
            hello = read_list
            raise Error, "not git's filter protocol" unless hello[0] == "git-filter-client" && hello.include?("version=2")
            write_list(["git-filter-server", "version=2"])
            write_list(read_list & ["capability=clean", "capability=smudge"])
        end

        def serve(headers)
            fields = headers.to_h do |header|
                key, value = header.split("=", 2)
                [key, value]
            end
            data = read_content
            begin
                case fields["command"]
                when "clean"
                    result = RxMap.clean(data) { |message| warn "rxmap: #{fields['pathname']}: stored as it is: #{message}" }
                when "smudge" then result = RxMap.smudge(data)
                else raise Error, "unknown command #{fields['command'].inspect}"
                end
            rescue *PARSE_ERRORS => e
                warn "rxmap: #{fields['pathname']}: #{e.message}"
                write_list(["status=error"])
                return
            end
            write_list(["status=success"])
            write_content(result)
            write_list([])
        end

        # The next packet's data, :flush, or nil at the end of input
        def read_packet
            length = @input.read(4)
            return nil if length.nil?
            raise Error, "a packet length isn't four hex digits" unless length =~ /\A\h{4}\z/n
            size = length.to_i(16)
            return :flush if size == 0
            raise Error, "packet length #{size} is reserved" if size < 4
            data = @input.read(size - 4)
            raise Error, "a packet is cut short" unless data && data.bytesize == size - 4
            return data
        end

        # The lines up to the next flush, or nil if input ends first and that's allowed
        def read_list(end_allowed = false)
            lines = []
            loop do
                packet = read_packet
                return nil if packet.nil? && end_allowed && lines.empty?
                raise Error, "git's input ended mid-request" if packet.nil?
                return lines if packet == :flush
                lines << packet.chomp
            end
        end

        def read_content
            data = "".b
            loop do
                packet = read_packet
                raise Error, "git's input ended mid-file" if packet.nil?
                return data if packet == :flush
                data << packet
            end
        end

        def write_list(lines)
            lines.each { |line| write_packet("#{line}\n") }
            @output.write("0000")
            @output.flush
        end

        def write_content(data)
            data = data.b
            (0...data.bytesize).step(MAX_DATA) { |start| write_packet(data.byteslice(start, MAX_DATA)) }
            @output.write("0000")
        end

        def write_packet(data)
            @output.write(format("%04x", data.bytesize + 4))
            @output.write(data)
        end
    end
end

if $0 == __FILE__
    begin
        $stdin.binmode
        $stdout.binmode
        case ARGV
        when ["text"] then $stdout.write(RxMap.to_text($stdin.read))
        when ["map"] then $stdout.write(RxMap.to_map($stdin.read))
        when ["process"] then RxMap::Filter.new($stdin, $stdout).run
        else
            warn "usage: ruby rxmap.rb text|map < input > output, or ruby rxmap.rb process as git's filter"
            exit 2
        end
    rescue RxMap::Error, SystemStackError => e
        warn "rxmap: #{e.message}"
        exit 1
    rescue Errno::EPIPE
        exit 1
    end
end
