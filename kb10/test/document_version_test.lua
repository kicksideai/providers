-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local funcs = require("funcs")
local json = require("json")
local owner = require("projection_owner")
local security = require("security")
local sql = require("sql")
local store = require("store")
local test = require("test")
local uuid = require("uuid")

local READER = "kickside.kb10.injection:read_document_version"

local function define()
    test.describe("Current version of a stored document", function()
        test.it("names the version, answers a missing document and refuses other people", function()
            local id, user_id = uuid.v7(), uuid.v7()
            assert(store.create_store(id, "", {}, {}))
            owner.create(user_id, id, "kickside.kb10:embeddable", "kickside.kb10:embeddable", {class = "knowledge_base"})
            local db = assert(sql.get("app:db"))
            local function insert(external_id: string, version: string?): ()
                assert(db:execute([[INSERT INTO kb10_nodes
                    (id,store_id,parent_id,node_type,content,content_type,metadata,source_scope,external_source,external_id)
                    VALUES ($1,$2,NULL,'document','fixture','text/plain',$3,'','knowledge.kb',$4)]],
                    {uuid.v7(), id, assert(json.encode({external_source = "knowledge.kb", external_id = external_id,
                        external_version = version})), external_id}))
            end
            local function read(actor_id: string, external_id: string): (any, any)
                return funcs.new():with_actor(security.new_actor(actor_id, {security_groups = {"app:user"}}))
                    :with_scope(assert(security.named_scope("wippy.security:process")))
                    :call(READER, {kb_id = id, external_id = external_id})
            end
            local ok, failure = pcall(function()
                insert("versioned", "delivery:first:1")
                insert("unversioned", nil)
                local versioned = assert(read(user_id, "versioned"))
                test.is_true(versioned.exists)
                test.eq(versioned.external_version, "delivery:first:1")
                local unversioned = assert(read(user_id, "unversioned"))
                test.is_true(unversioned.exists)
                test.is_nil(unversioned.external_version)
                test.is_false(assert(read(user_id, "missing")).exists)
                local refused, refusal = read(uuid.v7(), "versioned")
                test.is_nil(refused)
                test.not_nil(refusal)
                -- Read-only user must also be refused (WRITE required).
                local reader_id = uuid.v7()
                assert(db:execute([[INSERT INTO kickside_component_access
                    (access_id, subject_id, subject_type, component_id, source_component_id, access_mask, inherited, created_at)
                    VALUES ($1, $2, 'user', $3, $4, 1, 0, 0)]], {uuid.v7(), reader_id, id, id}))
                local ro_res, ro_err = read(reader_id, "versioned")
                test.is_nil(ro_res)
                test.not_nil(ro_err)
                local invalid, invalid_err = read(user_id, "")
                test.is_nil(invalid)
                test.contains(tostring(invalid_err), "invalid Knowledge document identity")
            end)
            owner.cleanup(db, user_id, id)
            db:release()
            assert(store.delete_store(id))
            if not ok then error(failure) end
        end)
    end)
end

return {run = test.run_cases(define)}
