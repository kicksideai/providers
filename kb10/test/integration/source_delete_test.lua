-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- What a source's deletion does to the stored document, for both sinks that
-- write files into a knowledge base.
local artifact_cleanup = require("artifact_cleanup")
local artifacts = require("artifacts")
local contract = require("contract")
local fixture = require("source_checkpoint_fixture")
local funcs = require("funcs")
local hash = require("hash")
local jobs = require("jobs")
local json = require("json")
local models = require("models")
local owner = require("projection_owner")
local process = require("process")
local projections = require("projections")
local provision = require("provision")
local security = require("security")
local store = require("store")
local test = require("test")
local uploads = require("uploads")
local uuid = require("uuid")

local KEPT = "This document was changed after the import, so it was kept. Delete it in the knowledge base if you no longer need it."

local function define(name: string, binding: string, build: (any, string) -> any)
    test.it("removes, leaves or keeps the document of a deleted source file through the " .. name .. " sink", function()
        local id, user_id = uuid.v7(), uuid.v7()
        local model = "kb10-source-delete-" .. id
        local upload_ids = {}
        assert(models.upsert_card({name = model, provider_id = "app:checkpoint_model_provider", provider_model = model,
            capabilities = {"embed"}, dimensions = 512, max_tokens = 4096}))
        assert(store.create_store(id, model, {summary_model = false, chunk_enrichment_model = false}))
        owner.create(user_id, id, "kickside.kb10:embeddable", "kickside.kb10:embeddable", {class = "knowledge_base"})
        local registered = fixture.in_db(function(db)
            assert(db:execute([[CREATE TABLE IF NOT EXISTS kb10_checkpoint_model (
                model TEXT PRIMARY KEY, online INTEGER NOT NULL, calls INTEGER NOT NULL, failures INTEGER NOT NULL)]]))
            assert(db:execute("INSERT INTO kb10_checkpoint_model (model,online,calls,failures) VALUES ($1,1,0,0)", {model}))
            return assert(assert(db:query([[SELECT id AS cursor_id,job_id,projection_id
                FROM kickside_projection_cursor WHERE thread_id=$1 AND cursor_key='source']], {id}))[1])
        end)
        local actor = assert(security.new_actor(user_id, {security_groups = {"app:user"}}))
        local scope = assert(security.named_scope("wippy.security:process"))
        assert(provision.ensure_user(actor, scope, user_id))
        local sink = assert(assert(contract.get("kickside.data:writable")):with_actor(actor):with_scope(scope):open(binding))

        local context = {upload = function(content: string): string
            local upload_id = uuid.v7()
            upload_ids[#upload_ids + 1] = upload_id
            assert(uploads.create(upload_id, user_id, #content, "text/plain", "app:uploads", "fixture.txt",
                "document", {filename = "Drive fixture.txt"}, "completed", hash.sha256(upload_id .. ":" .. content)))
            assert(artifacts.create_artifact({upload_id = upload_id, kind = "markdown", role = "primary",
                mime_type = "text/plain", content = content, storage_id = "app:uploads"}))
            return upload_id
        end}
        local function write(origin: string, op: string, identity: string, key: string, input: any, receipt: any?): any
            local answer
            for _ = 1, 5 do
                answer = assert(sink:write({origin = origin, config = {kb_id = id}, sink_op = op, identity_key = identity,
                    idempotency_key = key, resume_effect = false, input = input,
                    dest_ref = receipt and receipt.dest_ref, dest_version = receipt and receipt.dest_version}))
                if answer.success or not (answer.error and answer.error.retriable == true and answer.error.code == "conflict") then
                    return answer
                end
            end
            return answer
        end
        local function deliver(origin: string, identity: string, content: string): any
            local answer = write(origin, "upsert", identity, origin .. ":" .. identity, build(context, content))
            test.is_true(answer.success, tostring(answer.error and answer.error.message))
            return answer
        end
        local function remove(identity: string, receipt: any): any
            return write("first", "delete", identity, "first:delete:" .. identity, {}, receipt)
        end
        local function change(identity: string, content: string): ()
            local queued, err = funcs.new():with_actor(actor):with_scope(scope):with_context({kb_ids = {id}})
                :call("kickside.knowledge.traits:kb_embed_tool", {title = "Reference", content = content, external_id = identity})
            test.is_nil(err, tostring(err))
            test.is_true(queued.success)
        end
        -- document(identity) -> the text the base holds once every event is applied.
        local function document(identity: string): string?
            for _, root in ipairs(fixture.wait_state(registered, id, fixture.caught_up).roots) do
                if root.external_id == identity then return root.content end
            end
            return nil
        end
        local function forget_events(identity: string): ()
            fixture.in_db(function(db)
                assert(db:execute("DELETE FROM kickside_event WHERE thread_id=$1 AND external_id=$2", {id, identity}))
            end)
        end
        local function removed(answer: any): ()
            test.is_true(answer.success, tostring(answer.error and answer.error.message))
            test.eq(answer.result, "deleted")
        end
        local function kept(answer: any): ()
            test.is_false(answer.success)
            test.eq(answer.error.message, KEPT)
            test.eq(answer.error.code, "conflict")
            test.is_false(answer.error.retriable)
        end

        local scheduler
        local ok, err = pcall(function()
            scheduler = assert(process.spawn_monitored("kickside.core.jobs.service:worker", "app:processes"))
            assert(jobs.nudge_workers())
            for _, retained in ipairs({true, false}) do
                local suffix = retained and ":retained" or ":pruned"
                local own, replaced, changed = "own" .. suffix, "replaced" .. suffix, "changed" .. suffix

                local first_own = deliver("first", own, "The delivered text.")
                local first_replaced = deliver("first", replaced, "The first folder's text.")
                local first_changed = deliver("first", changed, "The imported text.")
                test.eq(document(own), "The delivered text.")
                deliver("second", replaced, "The second folder's text.")
                change(changed, "The text an agent corrected.")
                test.eq(document(replaced), "The second folder's text.")
                test.eq(document(changed), "The text an agent corrected.")
                if not retained then
                    for _, identity in ipairs({own, replaced, changed}) do forget_events(identity) end
                end

                removed(remove(own, first_own))
                test.is_nil(document(own))
                removed(remove(replaced, first_replaced))
                test.eq(document(replaced), "The second folder's text.")
                kept(remove(changed, first_changed))
                test.eq(document(changed), "The text an agent corrected.")
            end
        end)
        if scheduler then process.terminate(scheduler) end
        fixture.in_db(function(db)
            assert(projections.remove_projection(db, id, {projection_id = registered.projection_id}))
            assert(db:execute("DELETE FROM kb10_checkpoint_model WHERE model=$1", {model}))
            assert(db:execute("DELETE FROM kickside_event WHERE thread_id=$1", {id}))
            assert(db:execute("DELETE FROM kickside_thread WHERE id=$1", {id}))
            owner.cleanup(db, user_id, id)
        end)
        assert(store.delete_store(id))
        assert(models.delete_card(model))
        for _, upload_id in ipairs(upload_ids) do
            assert(select(2, artifact_cleanup.delete_for_upload(upload_id)) == nil)
            fixture.in_db(function(db) assert(db:execute("DELETE FROM kickside_uploads WHERE uuid=$1", {upload_id})) end)
        end
        if not ok then error(err) end
    end)
end

return {run = test.run_cases(function()
    test.describe("Source deletion", function()
        define("upload", "kickside.knowledge.sink:kb_upload_sink", function(context, content)
            return {upload_id = context.upload(content), source_version = "1"}
        end)
        define("plain", "kickside.knowledge.sink:kb_embed_sink", function(_, content)
            return {title = "Reference", content = content, content_type = "text/plain"}
        end)
    end)
end)}
