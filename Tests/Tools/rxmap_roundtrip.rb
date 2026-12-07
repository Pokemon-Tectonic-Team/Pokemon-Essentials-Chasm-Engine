# Round-trips every tracked data file in a folder (those MapFilter::FILTERED_NAME names) through
# rxmap: to text, back to data, and to text again. Each file must decode to the same values as the original, and its text must
# come back unchanged. A file stored as text must be canonical, and is converted to data first.
# Prints "checked <count>", then a line for each file that failed.
#
#   ruby Tests/Tools/rxmap_roundtrip.rb <Data folder>
#
# Run by rxmap_test.rb in its own process, since it loads maps through rxmap's own stand-ins for
# RMXP's classes rather than the test harness's.
require_relative "../../Tools/rxmap/rxmap"

# Left out of the text on purpose, so they come back different
NOT_KEPT = { "RPG::System" => [:@magic_number, :@edit_map_id], "PBAnimations" => [:@selected] }.freeze

# A map's values as plain arrays, ignoring instance variable order, hash order, string encodings
# and which objects are shared
def comparable(value)
    case value
    when String then [:string, value.b]
    when Float then [:float, [value].pack("E")]
    when Integer, true, false, nil then value
    when Hash then [:hash, value.keys.sort.map { |key| [key, comparable(value[key])] }]
    when Table, Color, Tone then [value.class.name, value._dump(0)]
    else
        elements = value.map { |element| comparable(element) } if value.is_a?(Array)
        # A subclass of Array, such as PBAnimation, also has instance variables
        return elements if value.instance_of?(Array)

        ivars = value.instance_variables.sort - NOT_KEPT.fetch(value.class.name, [])
        ivars = ivars.map { |ivar| [ivar, comparable(value.instance_variable_get(ivar))] }
        [value.class.name, elements, ivars]
    end
end

folder = ARGV.fetch(0)
maps = Dir.glob("#{folder.tr('\\', '/')}/{Map[0-9]*,CommonEvents,MapInfos,Tilesets,System,PkmnAnimations,Animations}.rxdata")
puts "checked #{maps.size}"
maps.each do |path|
    data = File.binread(path)
    # A map stored as text, as in a checkout without the filter, such as CI's: git stores it canonical
    unless data.start_with?(RxMap::MARSHAL_HEADER)
        stored = data
        data = RxMap.to_map(stored)
        next puts "#{File.basename(path)}: stored text isn't canonical" if RxMap.to_text(data) != stored
    end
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
