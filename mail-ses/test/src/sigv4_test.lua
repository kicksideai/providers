-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- AWS's published Signature Version 4 example. The key and the access key ID
-- are AWS documentation values, not credentials.
local test = require("test")
local sigv4 = require("sigv4")

local SECRET = "wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY"
local SIGNATURE = "5d672d79c15b13162d9279b0855cfba6789a8edb4c82c400e06b5924a6f2b5d7"

local function hex(bytes)
    return (bytes:gsub(".", function(char) return string.format("%02x", char:byte()) end))
end

local function iam_request(overrides)
    local request = {
        method = "GET", host = "iam.amazonaws.com", path = "/",
        query = {Action = "ListUsers", Version = "2010-05-08"},
        headers = {["Content-Type"] = "application/x-www-form-urlencoded; charset=utf-8"},
        body = "", access_key_id = "AKIDEXAMPLE", secret_access_key = SECRET,
        region = "us-east-1", service = "iam", amz_date = "20150830T123600Z",
    }
    for key, value in pairs(overrides or {}) do request[key] = value end
    return request
end

return {run = test.run_cases(function()
    test.describe("Amazon SES request signing", function()
        test.it("derives the AWS example signing key", function()
            test.eq("c4afb1cc5771d871763a393e44b703571b55cc28424d1a5e86da6ed3c154a4b9",
                hex(assert(sigv4.signing_key(SECRET, "20150830", "us-east-1", "iam"))))
        end)

        test.it("signs the AWS ListUsers example", function()
            local signed = assert(sigv4.sign(iam_request()))
            test.eq(SIGNATURE, signed.signature)
            test.eq("content-type;host;x-amz-date", signed.signed_headers)
            test.eq("20150830T123600Z", signed.headers["X-Amz-Date"])
            test.eq("AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/iam/aws4_request, "
                .. "SignedHeaders=content-type;host;x-amz-date, Signature=" .. SIGNATURE, signed.headers.Authorization)
        end)

        test.it("signs the body", function()
            local post = assert(sigv4.sign(iam_request({method = "POST", query = {}, body = "{}"})))
            local other = assert(sigv4.sign(iam_request({method = "POST", query = {}, body = "{ }"})))
            test.neq(SIGNATURE, post.signature)
            test.neq(post.signature, other.signature)
        end)

        test.it("sorts and encodes the query string", function()
            test.eq("a=x%20y&b=2&c%20d=~-_.", sigv4.canonical_query({b = "2", a = "x y", ["c d"] = "~-_."}))
            test.eq("", sigv4.canonical_query(nil))
            test.eq("a%2Fb%2Bc", sigv4.encode("a/b+c"))
        end)

        test.it("refuses a malformed timestamp or missing fields", function()
            local signed, err = sigv4.sign(iam_request({amz_date = "2015-08-30T12:36:00Z"}))
            test.is_nil(signed)
            test.not_nil(err)
            test.is_nil(sigv4.sign(iam_request({secret_access_key = ""})))
            test.is_nil(sigv4.sign(iam_request({region = ""})))
        end)
    end)
end)}
