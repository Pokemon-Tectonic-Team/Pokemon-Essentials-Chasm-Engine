require_relative "../../support/test_helper"
require_relative "../../../.github/scripts/pr_report/simplecov_ignore_whitespace"

class SimplecovIgnoreWhitespaceTest < Minitest::Test
    # Returns the arguments it would have run git with
    class ArgumentGit
        prepend PrReport::SimplecovIgnoreWhitespace

        def capture(*argv) = argv
    end

    def test_is_prepended_onto_git
        assert_includes SimpleCov::CLI::Git.singleton_class.ancestors, PrReport::SimplecovIgnoreWhitespace
    end

    def test_the_changed_lines_diff_ignores_whitespace
        assert_equal ["-c", "x=y", "diff", "--ignore-all-space", "--unified=0", "HEAD"],
                     ArgumentGit.new.capture("-c", "x=y", "diff", "--unified=0", "HEAD")
    end

    def test_another_diff_is_left_alone
        assert_equal ["diff", "--name-only", "HEAD"], ArgumentGit.new.capture("diff", "--name-only", "HEAD")
    end

    def test_a_command_other_than_diff_is_left_alone
        assert_equal ["show", "--unified=0"], ArgumentGit.new.capture("show", "--unified=0")
    end
end
