#############################
#
# HTTP utility functions
#
#############################
def pbPostData(url, postdata, filename = nil, _depth = 0)
    if url[%r{^http://([^/]+)(.*)$}]
        host = Regexp.last_match(1)
        userAgent = "Mozilla/5.0 (Windows; U; Windows NT 5.1; en-US; rv:1.9.0.14) Gecko/2009082707 Firefox/3.0.14"
        body = postdata.map { |key, value|
            keyString   = key.to_s
            valueString = value.to_s
            keyString.gsub!(/[^a-zA-Z0-9_.-]/n) { |s| format("%%%02x", s.ord) }
            valueString.gsub!(/[^a-zA-Z0-9_.-]/n) { |s| format("%%%02x", s.ord) }
            next "#{keyString}=#{valueString}"
        }.join("&")
        ret = begin
            HTTPLite.post_body(
                url,
      body,
      "application/x-www-form-urlencoded",
      {
        "Host" => host, # might not be necessary
        "Proxy-Connection" => "Close",
        "Content-Length" => body.bytesize.to_s,
        "Pragma" => "no-cache",
        "User-Agent" => userAgent
      }
            )
        rescue StandardError
            ""
        end
        return ret if !ret.is_a?(Hash)
        return "" if ret[:status] != 200
        return ret[:body] if !filename
        File.binwrite(filename, ret[:body])
        return ""
    end
    return ""
end

def pbDownloadData(url, filename = nil, authorization = nil, _depth = 0, &_block)
    headers = {
      "Proxy-Connection" => "Close",
      "Pragma" => "no-cache",
      "User-Agent" => "Mozilla/5.0 (Windows; U; Windows NT 5.1; en-US; rv:1.9.0.14) Gecko/2009082707 Firefox/3.0.14"
    }
    headers["authorization"] = authorization if authorization
    ret = begin
        HTTPLite.get(url, headers)
    rescue StandardError
        ""
    end
    return ret if !ret.is_a?(Hash)
    return "" if ret[:status] != 200
    return ret[:body] if !filename
    File.binwrite(filename, ret[:body])
    return ""
end

def pbDownloadToString(url)
    data = pbDownloadData(url)
    return data
rescue StandardError
    return ""
end

def pbDownloadToFile(url, file)
    pbDownloadData(url, file)
rescue StandardError
    nil
end

def pbPostToString(url, postdata)
    data = pbPostData(url, postdata)
    return data
rescue StandardError
    return ""
end

def pbPostToFile(url, postdata, file)
    pbPostData(url, postdata, file)
rescue StandardError
    nil
end
