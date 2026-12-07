# Checks every file in the git index that .gitattributes gives the rxmap filter: each must be
# stored as map text that the converter reads back. A stored map that is binary was committed
# without the filter configured, and one with conflict markers was committed unresolved; clean
# passes both through rather than fail `git diff`, so this is where they are caught. Before
# .gitattributes names the filter, nothing is checked. Prints "checked <count>", then a line for
# each file that failed, and exits 1 if any did. "Map" here stands for any tracked data file
# (MapFilter::FILTERED_NAME).
#
#   ruby .github/scripts/check_maps.rb [repository]
require "open3"
require_relative "../../Tools/rxmap/rxmap"

module CheckMaps
    # Why the stored file isn't valid map text, or nil if it is
    def self.problem(data)
        return "stored as binary: commit it where the debug boot has installed the filter" if data.start_with?(RxMap::MARSHAL_HEADER)
        return "has conflict markers" if data.match?(RxMap::CONFLICT_MARKER)
        RxMap.to_map(data)
        return nil
    # Deeply nested lists overflow the parser's stack
    rescue StandardError, SystemStackError, ScriptError => e
        return "doesn't parse: #{e.message}"
    end

    # Each filtered path in the index and its problem, or nil
    def self.check(repository)
        entries, error, status = Open3.capture3("git", "ls-files", "-s", "-z", "--", ":(attr:filter=rxmap)", chdir: repository, binmode: true)
        raise "git ls-files failed: #{error}" unless status.success?
        stages = Hash.new { |hash, path| hash[path] = {} }
        entries.split("\0").each do |entry|
            info, path = entry.split("\t", 2)
            _mode, oid, stage = info.split
            stages[path][stage] = oid
        end
        merged = stages.filter_map { |path, oids| [path, oids["0"]] if oids.key?("0") }
        found = merged.map(&:first).zip(blobs(repository, merged.map(&:last))).to_h
        return stages.keys.map { |path| [path, found.key?(path) ? problem(found[path]) : "unmerged"] }
    end

    # The content of each blob, read through one git process
    def self.blobs(repository, oids)
        return [] if oids.empty?
        output, error, status = Open3.capture3("git", "cat-file", "--batch", stdin_data: oids.map { |oid| "#{oid}\n" }.join, chdir: repository, binmode: true)
        raise "git cat-file failed: #{error}" unless status.success?
        offset = 0
        return oids.map do |oid|
            header_end = output.index("\n", offset)
            _oid, type, size = output[offset...header_end].split
            raise "git cat-file has no blob #{oid}" unless type == "blob"
            size = size.to_i
            offset = header_end + 1 + size + 1
            output[(header_end + 1), size]
        end
    end
end

if $0 == __FILE__
    results = CheckMaps.check(ARGV.fetch(0, "."))
    puts "checked #{results.size}"
    failures = results.select { |_path, problem| problem }
    failures.each { |path, problem| puts "#{path}: #{problem}" }
    exit(failures.empty? ? 0 : 1)
end
