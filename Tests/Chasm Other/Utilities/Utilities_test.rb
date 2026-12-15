require "tmpdir"
require_relative "../../support/test_helper"

class UtilitiesTest < Minitest::Test
    def test_make_folder_creates_a_missing_folder
        Dir.mktmpdir do |dir|
            path = File.join(dir, "new")

            makeFolder(path)

            assert Dir.exist?(path)
        end
    end

    def test_make_folder_leaves_an_existing_folder_alone
        Dir.mktmpdir do |dir|
            path = File.join(dir, "old")
            Dir.mkdir(path)
            File.write(File.join(path, "kept.txt"), "x")

            makeFolder(path)

            assert_path_exists File.join(path, "kept.txt")
        end
    end
end
