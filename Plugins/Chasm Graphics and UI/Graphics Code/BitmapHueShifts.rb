def shiftBitmapHue(baseBitmap, hueShift)
    ret = baseBitmap.copy
    baseBitmap.dispose
    if ret.respond_to?("each")
        ret.each { |bitmap| bitmap.hue_change(hueShift) }
    else
        ret.hue_change(hueShift)
    end
    return ret
end

def shiftBitmapShade(baseBitmap, shadeShift)
    ret = baseBitmap.copy
    baseBitmap.dispose
    if ret.respond_to?("each")
        ret.each { |bitmap| shade_change(bitmap, shadeShift) }
    else
        shade_change(ret, shadeShift)
    end
    return ret
end

# Works on the bitmap's raw bytes, as get_pixel and set_pixel are several times slower.
def shade_change(bitmap, shift)
    return if shift == 0
    shiftMult = 1 + (shift / 255.0)
    contrastShift = (shift * (1.0 / 2.0)).abs
    contrastFactor = (259.0 * (contrastShift + 255.0)) / (255.0 * (259.0 - contrastShift))
    # What each possible value of a colour channel becomes
    red = (0..255).map do |value|
        value *= shiftMult # Increase brightness
        value = (contrastFactor * (value - 128)) + 128 # Increase contrast
        value.round.clamp(0, 255)
    end
    green = red.map { |value| value << 8 }
    blue = red.map { |value| value << 16 }
    # Each pixel is one little-endian integer, with red in its lowest byte and alpha in its highest
    pixels = bitmap.raw_data.unpack("V*")
    pixels.map! do |pixel|
        alpha = pixel & 0xFF000000
        next pixel if alpha == 0
        alpha | red[pixel & 0xFF] | green[(pixel >> 8) & 0xFF] | blue[(pixel >> 16) & 0xFF]
    end
    bitmap.raw_data = pixels.pack("V*")
end

def shiftPokemonBitmapHue(baseBitmap, pokemon)
    return shiftBitmapHue(baseBitmap, pokemon.hueShift)
end

def shiftPokemonBitmapShade(baseBitmap, pokemon)
    return shiftBitmapShade(baseBitmap, pokemon.shadeShift)
end

def shiftSpeciesBitmapHue(baseBitmap, species)
    species_data = GameData::Species.get(species)
    firstSpecies = species_data.get_line_start
    hueShift = hue_shift_from_id(firstSpecies.id_number)
    ret = baseBitmap.copy
    baseBitmap.dispose
    ret.each { |bitmap| bitmap.hue_change(hueShift) }
    return ret
end

def hue_shift_from_id(id)
    shift = ((((id << 16) ^ 1_000_000_000_063) >> 8) ^ 6_597_069_766_657) >> 8
    if id.even?
        shift = 30 + (shift % 60)
    else
        shift = 330 - (shift % 60)
    end
    return shift
end
