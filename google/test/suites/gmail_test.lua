local test = require("test")
local gmail = require("gmail")
local transport = require("transport")

local function define_tests()
    test.describe("Gmail service", function()
        test.it("encodes an RFC822 message with headers and body", function()
            local raw = gmail._encode_rfc822({
                to = "alice@example.com",
                subject = "Hi",
                body = "Hello there",
            })
            test.ok(raw:find("To: alice@example.com", 1, true) ~= nil)
            test.ok(raw:find("Subject: Hi", 1, true) ~= nil)
            test.ok(raw:find("Content-Type: text/plain", 1, true) ~= nil)
            test.ok(raw:find("Hello there", 1, true) ~= nil)
        end)

        test.it("encodes deterministic idempotency headers on drafts", function()
            local raw = gmail._encode_rfc822({
                to = "recipient@example.test",
                subject = "Review",
                body = "Approved",
                message_id = "<wippy-digest@draft.local>",
                idempotency_digest = "content-digest",
            })
            test.ok(raw:find("Message-ID: <wippy-digest@draft.local>", 1, true) ~= nil)
            test.ok(raw:find("X-Wippy-Idempotency-Digest: content-digest", 1, true) ~= nil)
        end)

        test.it("prefers an HTML body and marks the content type", function()
            local raw = gmail._encode_rfc822({ to = "a@b.c", html = "<p>x</p>", body = "ignored" })
            test.ok(raw:find("Content-Type: text/html", 1, true) ~= nil)
            test.ok(raw:find("<p>x</p>", 1, true) ~= nil)
            test.ok(raw:find("ignored", 1, true) == nil)
        end)

        test.it("base64url-encodes without padding or url-unsafe chars", function()
            local enc = gmail._encode_base64url("subjects?>>")
            test.ok(enc:find("=", 1, true) == nil)
            test.ok(enc:find("+", 1, true) == nil)
            test.ok(enc:find("/", 1, true) == nil)
        end)

        test.it("round-trips base64url decode of an encoded payload", function()
            local original = "Hello, Gmail! +/="
            local decoded = gmail.decode_base64url(gmail._encode_base64url(original))
            test.eq(decoded, original)
        end)

        test.it("reads a header case-insensitively", function()
            local headers = { { name = "Subject", value = "Weekly" }, { name = "From", value = "x@y.z" } }
            test.eq(gmail.get_header(headers, "subject"), "Weekly")
            test.eq(gmail.get_header(headers, "FROM"), "x@y.z")
            test.is_nil(gmail.get_header(headers, "Cc"))
        end)

        test.it("extracts a plain-text body from a multipart payload", function()
            local payload = {
                parts = {
                    { mimeType = "text/html", body = { data = gmail._encode_base64url("<b>hi</b>") } },
                    { mimeType = "text/plain", body = { data = gmail._encode_base64url("plain hi") } },
                },
            }
            test.eq(gmail.extract_text_body(payload), "plain hi")
        end)

        test.it("returns the complete message body in the message record", function()
            local body = string.rep("abcdefgh", 2000)
            local message = {
                id = "message-1",
                threadId = "thread-1",
                payload = { headers = { { name = "To", value = "bob@example.test" } }, body = { data = gmail._encode_base64url(body) } },
            }
            local record: any = gmail.message_record(message)
            test.eq(record.id, "message-1")
            test.eq(record.threadId, "thread-1")
            test.eq(record.to, "bob@example.test")
            test.eq(record.body, body)
        end)

        test.it("rejects RFC 822 CR, LF, and NUL header injection before making any HTTP call", function()
            local http_calls = 0
            local orig_req = transport.request_json
            transport.request_json = function(): any
                http_calls = http_calls + 1
                return { success = true, data = {} }
            end
            local conn: any = { access_token = "token" }
            local fields = {
                "from", "to", "cc", "bcc", "reply_to",
                "message_id", "in_reply_to", "references", "idempotency_digest", "subject",
            }
            local payloads = {
                "victim@example.test\r\nBcc: attacker@evil.test",
                "victim@example.test\nBcc: attacker@evil.test",
                "victim@example.test\rBcc: attacker@evil.test",
                "victim@example.test\0Bcc: attacker@evil.test",
            }
            for _, field in ipairs(fields) do
                for _, bad in ipairs(payloads) do
                    local msg: any = { to = "ok@example.test", subject = "OK", body = "Body\r\nLine2" }
                    msg[field] = bad
                    local encoded, encode_err = gmail._encode_rfc822(msg)
                    test.is_nil(encoded, field .. " must reject CR/LF/NUL")
                    test.not_nil(encode_err)

                    local created = gmail.create_draft(conn, msg)
                    test.is_false(created.success, "create_draft must reject injected " .. field)
                    test.eq(created.status_code, 400)

                    local updated = gmail.update_draft(conn, "draft-1", msg)
                    test.is_false(updated.success, "update_draft must reject injected " .. field)
                    test.eq(updated.status_code, 400)
                end
            end
            transport.request_json = orig_req
            test.eq(http_calls, 0, "rejected header injections must make zero HTTP calls")
        end)

        test.it("rejects RFC 822 drafts exceeding 500 recipients before making any HTTP call", function()
            local http_calls = 0
            local orig_req = transport.request_json
            transport.request_json = function(): any
                http_calls = http_calls + 1
                return { success = true, data = {} }
            end
            local conn: any = { access_token = "token" }
            local addrs: { string } = {}
            for i = 1, 200 do addrs[i] = "u" .. tostring(i) .. "@example.test" end
            local msg: any = {
                to = table.concat(addrs, ", "),
                cc = table.concat(addrs, ", "),
                bcc = table.concat(addrs, ", "),
                subject = "Too many",
                body = "Hi",
            }
            local encoded, enc_err = gmail._encode_rfc822(msg)
            test.is_nil(encoded)
            test.not_nil(enc_err)
            test.is_true(tostring(enc_err):find("500", 1, true) ~= nil)

            local created = gmail.create_draft(conn, msg)
            test.is_false(created.success)
            test.eq(created.status_code, 400)
            transport.request_json = orig_req
            test.eq(http_calls, 0)
        end)

        test.it("strictly validates base64url payloads and rejects misplaced or excessive padding", function()
            local ok1, err1 = gmail.decode_base64url_strict(gmail._encode_base64url("hello world!"))
            test.is_nil(err1)
            test.eq(ok1, "hello world!")

            local ok2, err2 = gmail.decode_base64url_strict("YWJj")
            test.is_nil(err2)
            test.eq(ok2, "abc")

            local ok3, err3 = gmail.decode_base64url_strict("YQ==")
            test.is_nil(err3)
            test.eq(ok3, "a")

            local ok4, err4 = gmail.decode_base64url_strict("YWJ=")
            test.is_nil(err4)
            test.eq(ok4, "ab")

            for _, bad in ipairs({
                "YW=Jj",
                "YQ===",
                "YWJj=",
                "Y==",
                "YQ=",
                "YWJj!@#",
                "A",
            }) do
                local dec, derr = gmail.decode_base64url_strict(bad)
                test.is_nil(dec, "must reject invalid base64url: " .. bad)
                test.not_nil(derr, "must return error for: " .. bad)
            end
        end)
    end)
end

local run_cases = test.run_cases(define_tests)

local function run(options)
    return run_cases(options)
end

return { run = run }
