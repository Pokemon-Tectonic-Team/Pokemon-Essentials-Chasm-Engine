require_relative "../support/test_helper"
require "fileutils"
require "tmpdir"

class HTTPUtilitiesTest < Minitest::Test
    def setup
        @dir = Dir.mktmpdir("http")
    end

    def teardown
        FileUtils.remove_entry(@dir)
    end

    def test_post_data_encodes_the_keys_and_values
        sent = nil
        answer = { status: 200, body: "ok" }

        HTTPLite.stub(:post_body, ->(url, body, type, headers) {
            sent = [url, body, type, headers]
            answer
        }) do
            # pbPostData gsubs key.to_s and value.to_s in place. Ruby 4.0 yields frozen string
            # hash keys, so the keys go in as symbols, whose to_s is a fresh mutable string.
            assert_equal "ok", pbPostData("http://example.com/post", { :"a b" => +"c&d" })
        end

        assert_equal ["http://example.com/post", "a%20b=c%26d", "application/x-www-form-urlencoded"], sent.first(3)
        assert_equal "example.com", sent[3]["Host"]
    end

    # The percent-encoding must stay literal: a backslash in a value must not act as a gsub
    # back-reference (the escape-sequence fix).
    def test_post_data_encodes_backslashes_literally
        sent = nil
        HTTPLite.stub(:post_body, ->(_url, body, *) {
            sent = body
            { status: 200, body: "" }
        }) do
            pbPostData("http://example.com", { k: +"\\1&" })
        end

        assert_equal "k=%5c1%26", sent
    end

    def test_post_data_returns_empty_for_a_non_http_url
        assert_equal "", pbPostData("ftp://example.com", {})
    end

    def test_post_data_returns_empty_for_a_failed_status
        HTTPLite.stub(:post_body, { status: 404, body: "missing" }) do
            assert_equal "", pbPostData("http://example.com", {})
        end
    end

    def test_post_data_returns_empty_when_the_request_raises
        HTTPLite.stub(:post_body, ->(*) { raise "offline" }) do
            assert_equal "", pbPostData("http://example.com", {})
        end
    end

    def test_post_data_passes_a_non_hash_answer_through
        HTTPLite.stub(:post_body, "raw answer") do
            assert_equal "raw answer", pbPostData("http://example.com", {})
        end
    end

    def test_post_data_writes_the_body_to_a_file
        path = File.join(@dir, "post.dat")

        HTTPLite.stub(:post_body, { status: 200, body: "contents" }) do
            assert_equal "", pbPostData("http://example.com", {}, path)
        end

        assert_equal "contents", File.binread(path)
    end

    def test_download_data_sends_the_authorization_header
        sent = nil

        HTTPLite.stub(:get, ->(_url, headers) {
            sent = headers
            { status: 200, body: "data" }
        }) do
            assert_equal "data", pbDownloadData("http://example.com", nil, "token")
        end

        assert_equal "token", sent["authorization"]
    end

    def test_download_data_returns_empty_for_a_failed_status
        HTTPLite.stub(:get, { status: 500, body: "error" }) do
            assert_equal "", pbDownloadData("http://example.com")
        end
    end

    def test_download_data_returns_empty_when_the_request_raises
        HTTPLite.stub(:get, ->(*) { raise "offline" }) do
            assert_equal "", pbDownloadData("http://example.com")
        end
    end

    def test_download_data_writes_the_body_to_a_file
        path = File.join(@dir, "download.dat")

        HTTPLite.stub(:get, { status: 200, body: "contents" }) do
            assert_equal "", pbDownloadData("http://example.com", path)
        end

        assert_equal "contents", File.binread(path)
    end

    def test_download_to_string_returns_the_body
        stub(:pbDownloadData, ->(_url) { "data" }) do
            assert_equal "data", pbDownloadToString("http://example.com")
        end
    end

    def test_download_to_string_returns_empty_on_error
        stub(:pbDownloadData, ->(_url) { raise "offline" }) do
            assert_equal "", pbDownloadToString("http://example.com")
        end
    end

    def test_download_to_file_writes_the_body
        path = File.join(@dir, "download.dat")
        stub(:pbDownloadData, ->(_url, file) { File.binwrite(file, "data") }) do
            pbDownloadToFile("http://example.com", path)
        end

        assert_equal "data", File.binread(path)
    end

    def test_post_to_string_returns_the_body
        stub(:pbPostData, ->(_url, _data) { "answer" }) do
            assert_equal "answer", pbPostToString("http://example.com", {})
        end
    end

    def test_post_to_file_writes_the_body
        path = File.join(@dir, "post.dat")
        stub(:pbPostData, ->(_url, _data, file) { File.binwrite(file, "answer") }) do
            pbPostToFile("http://example.com", {}, path)
        end

        assert_equal "answer", File.binread(path)
    end
end
