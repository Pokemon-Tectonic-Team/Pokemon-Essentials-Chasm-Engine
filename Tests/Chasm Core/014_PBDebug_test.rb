require_relative "../support/test_helper"
require "fileutils"
require "tmpdir"

class PBDebugTest < Minitest::Test
    def setup
        @debug = $DEBUG
        @internal = $INTERNAL
        @dir = Dir.mktmpdir("pbdebug")
        FileUtils.mkdir_p(File.join(@dir, "Data"))
        @cwd = Dir.pwd
        Dir.chdir(@dir)
    end

    def teardown
        Dir.chdir(@cwd)
        $DEBUG = @debug
        $INTERNAL = @internal
        FileUtils.remove_entry(@dir)
    end

    # What PBDebug echoes while the block runs
    def echoed(&)
        lines = []
        PBDebug.stub(:echoln, ->(text) { lines.push(text) }, &)
        return lines
    end

    def test_log_is_silent_without_debug
        $DEBUG = false

        assert_empty(echoed { PBDebug.log("message") })
    end

    def test_log_echoes_in_debug
        $DEBUG = true
        $INTERNAL = false

        assert_equal(["message\n"], echoed { PBDebug.log("message") })
    end

    def test_log_writes_the_internal_log_and_flushes_it
        $DEBUG = true
        $INTERNAL = true
        PBDebug.log("message")

        assert_equal ["message\r\n"].to_s, File.binread("Data/debuglog.txt")
        assert_empty PBDebug.instance_variable_get(:@log)
    end

    def test_flush_clears_the_log_without_writing_outside_debug
        $DEBUG = false
        PBDebug.instance_variable_set(:@log, ["kept"])
        PBDebug.flush

        assert_empty PBDebug.instance_variable_get(:@log)
        refute_path_exists "Data/debuglog.txt"
    end

    def test_dump_writes_in_debug_and_internal
        $DEBUG = true
        $INTERNAL = true
        PBDebug.dump("dumped")

        assert_equal "dumped\r\n", File.binread("Data/dumplog.txt")
    end

    def test_dump_is_silent_without_debug
        $DEBUG = false
        PBDebug.dump("dumped")

        refute_path_exists "Data/dumplog.txt"
    end

    def test_logonerr_returns_true_when_the_block_passes
        assert(PBDebug.logonerr { :ok })
    end

    def test_logonerr_logs_the_exception_and_returns_false
        $DEBUG = true
        $INTERNAL = false
        lines = echoed do
            PBDebug.stub(:pbSEPlay, ->(*) {}) do
                PBDebug.stub(:pbPrintException, ->(*) {}) do
                    refute(PBDebug.logonerr { raise "boom" })
                end
            end
        end

        assert_equal "**Exception: boom\n", lines[1]
    end

    def test_logonerr_plays_the_close_sound
        played = []
        PBDebug.stub(:pbSEPlay, ->(name, *) { played.push(name) }) do
            PBDebug.stub(:pbPrintException, ->(*) {}) do
                PBDebug.logonerr { raise "boom" }
            end
        end

        assert_equal ["PC close"], played
    end
end
