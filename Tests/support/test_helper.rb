# The one file every test requires. Sets up gems and coverage, loads the core scripts and plugin
# files tests use and the battle fakes over them, and resets game state before every test.
repo_root = File.expand_path("../..", __dir__)

ENV["BUNDLE_GEMFILE"] = File.join(repo_root, "Gemfile")
require "bundler/setup"
# Child processes (rxmap, git's filter and hook, CI scripts) need no gems, and Bundler's environment
# doubles each child Ruby's startup. This process keeps its gems.
ENV.replace(Bundler.original_env)
# Git, whether a test runs it or the code under test does, reads only the test repository's config: a
# developer's global core.hooksPath would otherwise send hook tests into their real hooks folder.
ENV["GIT_CONFIG_GLOBAL"] = File::NULL
ENV["GIT_CONFIG_NOSYSTEM"] = "1"
# A test folder git doesn't take for a repository, such as one with only a .git/config, must not send it
# looking above the temporary folder, where a repository's config or hooks would be the real ones.
require "tmpdir"
ENV["GIT_CEILING_DIRECTORIES"] = Dir.tmpdir

# Started before anything it measures is loaded.
if %w[1 all].include?(ENV["COVERAGE"])
    require "simplecov"
    SimpleCov.start do
        root repo_root
        enable_coverage :branch
        # SimpleCov's default hidden_filter drops every path under a dot folder, .github/ included.
        remove_filter(/\A\..*/) or raise "SimpleCov's hidden-folder filter has changed; update this line"
        skip "Tests/Harness/"
        skip(/_test\.rb\z/)
        formats :html, :json
        cover "Plugins/**/*.rb" if ENV["COVERAGE"] == "all"
    end
end

require "minitest/autorun"
require "minitest/mock"
require_relative "harness_error"
require_relative "runtime_stubs"
require_relative "core_scripts"
require_relative "plugin_files"
require_relative "plugin_loader"
require_relative "test_reset"
require_relative "record_factories"
require_relative "move_factory"
require_relative "assertions"
require_relative "rules_helpers"

CoreScripts.load(File.join(repo_root, "Data", "Scripts.rxdata"), PluginFiles::CORE_SCRIPTS)
require_relative "localisation_stubs"
PluginLoader.load(repo_root, PluginFiles::PLUGIN_FILES)
require_relative "test_battler"
require_relative "test_battle"
require_relative "option_test_battle"
require_relative "weather_test_battle"

TestReset.baseline = StateSnapshot.take
Minitest::Test.include(TestReset)
Minitest::Test.include(RecordFactories)
Minitest::Test.include(MoveFactory)
Minitest::Test.include(Assertions)
