require_relative "../support/test_helper"
require "json"
require "open3"
require "tmpdir"

# Checks .rubocop/patches/reparsed_equivalence_crlf.rb: cops verified by reparsing must flag the
# same offenses in a CRLF file as in an LF one. RuboCop runs in a subprocess, as in
# inline_tab_test.rb, so it doesn't replace the game's String#blank?.
class ReparsedEquivalenceCrlfTest < Minitest::Test
    REPO = File.expand_path("../..", __dir__)
    COPS = "Style/RedundantParentheses,Style/MethodCallWithoutArgsParentheses".freeze

    SOURCE = <<~RUBY.freeze
        class Probe
            def call(lowerCase)
                @peer = Peer.create()
                return (lowerCase) ? 1 : 2
            end
        end
    RUBY
    EXPECTED = [[3, 28, "Style/MethodCallWithoutArgsParentheses"], [4, 16, "Style/RedundantParentheses"]].freeze

    # Each file's offenses as [line, column, cop] triples, from one RuboCop run over both.
    def self.results
        @results ||= Dir.mktmpdir do |dir|
            File.binwrite(File.join(dir, "lf.rb"), SOURCE)
            File.binwrite(File.join(dir, "crlf.rb"), SOURCE.gsub("\n", "\r\n"))
            command = ["bundle", "exec", "rubocop", "--config", File.join(REPO, ".rubocop.yml"), "--only", COPS,
                       "--cache", "false", "--format", "json", dir]
            stdout, stderr, status = Open3.capture3({ "RUBYOPT" => nil }, *command, chdir: REPO)
            raise "RuboCop exited #{status.exitstatus}: #{stderr}" if status.exitstatus > 1

            JSON.parse(stdout)["files"].to_h do |file|
                offenses = file["offenses"].map do |offense|
                    [offense["location"]["line"], offense["location"]["column"], offense["cop_name"]]
                end
                [File.basename(file["path"], ".rb").to_sym, offenses.sort]
            end
        end
    end

    def test_flags_offenses_inside_a_method_in_an_lf_file
        assert_equal EXPECTED, self.class.results.fetch(:lf)
    end

    def test_flags_the_same_offenses_in_a_crlf_file
        assert_equal EXPECTED, self.class.results.fetch(:crlf)
    end
end
