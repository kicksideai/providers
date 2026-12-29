-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- The tables of the browsers, their sign-ins, the history of agents and the open requests to a person. All times are Unix seconds, and each
-- column with the name sealed, and the icons, hold encrypted text.
return require("migration").define(function()
    migration("Create the tables of the browser sessions", function()
        local TABLES = {
            -- One row for each browser component. owner_id and name are the key of its sign-in.
            [[CREATE TABLE kickside_browsers (
                component_id TEXT NOT NULL PRIMARY KEY,
                owner_id TEXT NOT NULL,
                name TEXT NOT NULL,
                icon TEXT,
                UNIQUE (owner_id, name)
            )]],
            -- One row for each sign-in of a person.
            [[CREATE TABLE kickside_browser_sessions (
                actor_id TEXT NOT NULL,
                name TEXT NOT NULL,
                version TEXT NOT NULL,
                sealed TEXT NOT NULL,
                bytes BIGINT NOT NULL,
                cookies BIGINT NOT NULL,
                origins BIGINT NOT NULL,
                saved_at BIGINT NOT NULL,
                expires_at BIGINT NOT NULL,
                last_used_at BIGINT,
                PRIMARY KEY (actor_id, name)
            )]],
            "CREATE INDEX kickside_browser_sessions_expires ON kickside_browser_sessions (expires_at)",
            -- A run is one page of an agent. keep_until is set when its browser has days of its own. picture_file and picture_tag are its
            -- last picture, so a step that shows the same picture shares the file. result is failed, refused, cancelled or expired, and
            -- empty when all is well. source is chat or workflow, and empty for anything else, such as an agent outside of the app.
            [[CREATE TABLE kickside_browser_runs (
                actor_id TEXT NOT NULL,
                page_id TEXT NOT NULL,
                browser_id TEXT,
                started_at BIGINT NOT NULL,
                last_at BIGINT NOT NULL,
                keep_until BIGINT,
                steps BIGINT NOT NULL,
                bytes BIGINT NOT NULL,
                ended BIGINT NOT NULL,
                result TEXT,
                source TEXT,
                icon TEXT,
                picture_file TEXT,
                picture_tag TEXT,
                PRIMARY KEY (actor_id, page_id)
            )]],
            "CREATE INDEX kickside_browser_runs_actor ON kickside_browser_runs (actor_id, started_at DESC, page_id)",
            "CREATE INDEX kickside_browser_runs_browser ON kickside_browser_runs (browser_id, started_at)",
            "CREATE INDEX kickside_browser_runs_page ON kickside_browser_runs (page_id)",
            "CREATE INDEX kickside_browser_runs_open ON kickside_browser_runs (last_at, page_id) WHERE ended = 0",
            "CREATE INDEX kickside_browser_runs_sweep ON kickside_browser_runs (started_at) WHERE keep_until IS NULL",
            "CREATE INDEX kickside_browser_runs_keep ON kickside_browser_runs (keep_until)",
            -- picture_file is the address of the picture of the step, in the folder or in the bucket.
            [[CREATE TABLE kickside_browser_run_steps (
                actor_id TEXT NOT NULL,
                page_id TEXT NOT NULL,
                step BIGINT NOT NULL,
                at BIGINT NOT NULL,
                sealed TEXT NOT NULL,
                picture_file TEXT,
                PRIMARY KEY (actor_id, page_id, step),
                FOREIGN KEY (actor_id, page_id) REFERENCES kickside_browser_runs (actor_id, page_id)
            )]],
            "CREATE INDEX kickside_browser_run_steps_picture ON kickside_browser_run_steps (actor_id, page_id, step) WHERE picture_file IS NOT NULL",
            -- The picture files that no step has. The sweep deletes them.
            "CREATE TABLE kickside_browser_loose_pictures (file TEXT NOT NULL PRIMARY KEY, due BIGINT NOT NULL)",
            "CREATE INDEX kickside_browser_loose_pictures_due ON kickside_browser_loose_pictures (due)",
            -- A page and its request live in memory. This row lets the next start of the app take down the card and tell the flow that
            -- waits. flow_id and signal_id are empty without a flow.
            [[CREATE TABLE kickside_browser_requests (
                actor_id TEXT NOT NULL,
                handoff_id TEXT NOT NULL,
                page_id TEXT NOT NULL,
                browser_id TEXT,
                flow_id TEXT,
                signal_id TEXT,
                ends BIGINT NOT NULL,
                PRIMARY KEY (actor_id, handoff_id)
            )]],
        }
        local NAMES = { "kickside_browser_requests", "kickside_browser_loose_pictures", "kickside_browser_run_steps", "kickside_browser_runs",
            "kickside_browser_sessions", "kickside_browsers" }
        local function run(db, statement)
            local _, err = db:execute(statement)
            if err then error("browser sessions migration failed: " .. tostring(err)) end
        end
        for _, dialect in ipairs({ "postgres", "sqlite" }) do
            database(dialect, function()
                up(function(db)
                    for _, statement in ipairs(TABLES) do run(db, statement) end
                end)
                down(function(db)
                    for _, name in ipairs(NAMES) do run(db, "DROP TABLE IF EXISTS " .. name) end
                end)
            end)
        end
    end)
end)
