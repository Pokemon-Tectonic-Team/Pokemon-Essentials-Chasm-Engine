module RPG
    module Cache
        def self.debug
            t = Time.now
            filename = t.strftime("%H %M %S.%L.txt")
            File.open("cache_#{filename}", "wb") { |f|
                @cache.each do |key, value|
                    if !value
                        f.write("#{key} (nil)\r\n")
                    elsif value.disposed?
                        f.write("#{key} (disposed)\r\n")
                    else
                        f.write("#{key} (#{value.refcount}, #{value.width}x#{value.height})\r\n")
                    end
                end
            }
        end

        def self.setKey(key, obj)
            @cache[key] = obj
        end

        def self.fromCache(i)
            return nil if !@cache.include?(i)
            obj = @cache[i]
            return nil if obj&.disposed?
            return obj
        end

        def self.load_bitmap(folder_name, filename, hue = 0)
            path = folder_name + filename
            key = hue == 0 ? path : [path, hue]
            ret = fromCache(key)
            if ret
                ret.addRef
                return ret
            end
            if hue != 0
                base = load_bitmap(folder_name, filename)
                ret = base.copy
                ret.hue_change(hue)
                base.dispose
            elsif filename == ""
                ret = BitmapWrapper.new(32, 32)
            else
                ret = BitmapWrapper.new(path)
            end
            @cache[key] = ret
            return ret
        end

        # Forgets every image except those marked by retain, which would otherwise be loaded again as
        # new copies. An undisposed image that nothing refers to is freed by the garbage collection,
        # so anything kept here needlessly would never be freed.
        def self.clear
            @cache = @cache.select { |_key, bitmap| bitmap && !bitmap.disposed? && bitmap.never_dispose }
            GC.start
        end

        # Keeps every loaded image loaded while the block runs, so that one the block disposes and
        # then loads again is reused.
        def self.hold_loaded
            held = @cache.values.reject { |bitmap| !bitmap || bitmap.disposed? }
            held.each(&:addRef)
            yield
        ensure
            held&.each(&:dispose)
        end

        def self.tileEx(filename, tile_id, hue, width = 1, height = 1)
            key = [filename, tile_id, hue, width, height]
            ret = fromCache(key)
            if ret
                ret.addRef
            else
                ret = BitmapWrapper.new(32 * width, 32 * height)
                # Loading a large tileset takes long enough to stutter, so use the map's copy if it has one
                loaded_tilesets = $scene.map_renderer&.tilesets if $scene.is_a?(Scene_Map)
                if !loaded_tilesets&.draw_tiles(ret, filename, tile_id, width, height)
                    x = (tile_id - 384) % 8 * 32
                    y = (((tile_id - 384) / 8) - height + 1) * 32
                    tileset = yield(filename)
                    ret.blt(0, 0, tileset, Rect.new(x, y, 32 * width, 32 * height))
                    tileset.dispose
                end
                ret.hue_change(hue) if hue != 0
                @cache[key] = ret
            end
            return ret
        end

        def self.tile(filename, tile_id, hue)
            return tileEx(filename, tile_id, hue) { |f| tileset(f) }
        end

        def self.transition(filename)
            load_bitmap("Graphics/Transitions/", filename)
        end

        def self.retain(folder_name, filename = "", hue = 0)
            path = folder_name + filename
            ret = fromCache(path)
            if hue > 0
                key = [path, hue]
                ret2 = fromCache(key)
                if ret2
                    ret2.never_dispose = true
                    return
                end
            end
            ret.never_dispose = true if ret
        end
    end
end

class BitmapWrapper < Bitmap
    attr_reader   :refcount
    attr_accessor :never_dispose

    def dispose
        return if disposed?
        @refcount -= 1
        super if @refcount <= 0 && !never_dispose
    end

    def initialize(*arg)
        super
        @refcount = 1
    end

    def resetRef
        @refcount = 1
    end

    def copy
        bm = clone
        bm.resetRef
        return bm
    end

    def addRef
        @refcount += 1
    end
end
