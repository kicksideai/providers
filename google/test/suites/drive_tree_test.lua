-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local tree = require("tree")
local json = require("json")
local folder = "application/vnd.google-apps.folder"
return {run = test.run_cases(function()
    test.describe("Drive tree cursor", function()
        test.it("walks paginated nested folders without losing siblings", function()
            local s = tree.start("root")
            local rows, err
            s, rows, err = tree.advance(s, {{id="a",name="A",mimeType=folder,parents={"root"}}}, "page2")
            test.is_nil(err); test.eq(s.current, "root"); test.eq(s.page_token, "page2")
            s = assert(tree.restore(json.decode(assert(json.encode(s)))))
            s, rows, err = tree.advance(s, {{id="b",name="B",mimeType=folder,parents={"root"}}}, nil)
            test.is_nil(err); test.eq(s.current, "a")
            s = assert(tree.restore(json.decode(assert(json.encode(s)))))
            s, rows, err = tree.advance(s, {{id="f",name="doc",mimeType="text/plain",parents={"a"}}}, nil)
            test.is_nil(err); test.eq(rows[1].path[1], "A"); test.eq(s.current, "b")
            s, rows, err = tree.advance(s, {}, nil)
            test.is_nil(err); test.is_nil(s.current)
        end)
        test.it("restores empty paths and queues and rejects inconsistent seen folders", function()
            local state = assert(tree.restore(json.decode(
                '{"current":"root","path":[],"pending":{},"seen":{"root":true},"count":1}')))
            test.eq(state.current, "root")
            test.eq(#state.path, 0)
            test.eq(#state.pending, 0)
            test.not_nil(tree.restore(json.decode(
                '{"current":"root","path":{},"pending":[],"seen":{"root":true},"count":1}')))
            state.count = 2
            test.is_nil(tree.restore(state))
            state.count = 1
            state.pending = {{id = "child", path = {"Child"}}}
            test.is_nil(tree.restore(state))
            state.seen.child = true
            state.count = 2
            test.not_nil(tree.restore(state))
        end)
        test.it("refuses repeated folders and wrong parents", function()
            local s = tree.start("root")
            local _, _, err = tree.advance(s, {{id="root",name="cycle",mimeType=folder,parents={"root"}}}, nil)
            test.not_nil(err)
            s = tree.start("root")
            _, _, err = tree.advance(s, {{id="f",name="doc",mimeType="text/plain",parents={"other"}}}, nil)
            test.not_nil(err)
        end)
        test.it("refuses an oversized tree without yielding a partial page", function()
            local s = tree.start("root")
            s.count = 5000
            local next_state, rows, err = tree.advance(s, {{id="child",name="Child",mimeType=folder,parents={"root"}}}, nil)
            test.is_nil(next_state); test.is_nil(rows); test.not_nil(err)
        end)
    end)
end)}
