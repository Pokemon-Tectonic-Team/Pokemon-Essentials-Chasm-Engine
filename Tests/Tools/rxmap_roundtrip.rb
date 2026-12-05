# Round-trips every map in a folder through rxmap: map to text, back to a map, and to text again.
# Each map must decode to the same values as the original, and its text must come back unchanged.
# Prints "checked <count>", then a line for each map that failed.
#
#   ruby Tests/Tools/rxmap_roundtrip.rb <Data folder>
#
# Run by rxmap_test.rb in its own process, since it loads maps through rxmap's own stand-ins for
# RMXP's classes rather than the test harness's.
require_relative "../../Tools/rxmap/rxmap"

# A map's values as plain arrays, ignoring instance variable order, hash order, string encodings
# and which objects are shared
def comparable(value)
    case value
    when String then [:string, value.b]
    when Float then [:float, [value].pack("E")]
    when Integer, true, false, nil then value
    when Array then value.map { |element| comparable(element) }
    when Hash then [:hash, value.keys.sort.map { |key| [key, comparable(value[key])] }]
    when Table, Color, Tone then [value.class.name, value._dump(0)]
    else
        ivars = value.instance_variables.sort.map { |ivar| [ivar, comparable(value.instance_variable_get(ivar))] }
        [value.class.name, ivars]
    end
end

folder = ARGV.fetch(0)
maps = Dir.glob("#{folder.tr('\\', '/')}/Map[0-9]*.rxdata")
puts "checked #{maps.size}"
maps.each do |path|
    data = File.binread(path)
    text = RxMap.to_text(data)
    decoded = RxMap.to_map(text)
    # rubocop:disable Security/MarshalLoad -- maps from the checkout, and rxmap's own output
    if comparable(Marshal.load(decoded)) != comparable(Marshal.load(data))
        # rubocop:enable Security/MarshalLoad
        puts "#{File.basename(path)}: decodes to different values"
    elsif RxMap.to_text(decoded) != text
        puts "#{File.basename(path)}: text changes on a second round trip"
    end
rescue RxMap::Error => e
    puts "#{File.basename(path)}: #{e.message}"
end
