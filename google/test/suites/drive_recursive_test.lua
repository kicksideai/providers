-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local test = require("test")
local source = require("source")
local google_types = require("types")
local F = "application/vnd.google-apps.folder"

type Connection = google_types.Connection
type Result = google_types.Result
type File = {id: string, name: string, mimeType: string, driveId: string, parents: {string}?, version: string?}
type FixtureState = {
    token: string, gets: integer, lists: integer, changes: integer, events: {unknown},
    root_files: {unknown}?, child_files: {unknown}?, expired: boolean?, pages: {[string]: unknown}?,
}

local function fixture()
    local state: FixtureState = {token = "anchor", gets = 0, lists = 0, changes = 0, events = {}}
    local root = {id = "root", mimeType = F, driveId = "shared", capabilities = {canListChildren = true}}
    local folder: File = {id = "child", name = "Child", mimeType = F, driveId = "shared", parents = {"root"}}
    local file: File = {id = "doc", name = "Spec", mimeType = "application/vnd.google-apps.document",
        version = "1", driveId = "shared", parents = {"child"}}
    local outside = {id = "outside", name = "Outside", mimeType = F, driveId = "shared"}
    local api = {
        get_file = function(_conn: Connection, id: string, _fields: string?): (Result?, error?)
            state.gets = state.gets + 1
            local item = id == "root" and root or (id == "child" and folder or (id == "outside" and outside or file))
            return {success = true, data = item}, nil
        end,
        list_files = function(_conn: Connection, query: string?, _limit: number?, _token: string?,
                _fields: string?, _corpus: string?): (Result?, error?)
            state.lists = state.lists + 1
            local at_root = query and query:find("root", 1, true)
            local rows = at_root and (state.root_files or {folder}) or (state.child_files or {file})
            return {success = true, data = {files = rows}}, nil
        end,
        list_changes = function(_conn: Connection, _drive: string?, token: string, _limit: number,
                _fields: string, _removed: boolean?): (Result?, error?)
            state.changes = state.changes + 1
            if state.expired then return {success = false, status_code = 410}, nil end
            if state.pages then return {success = true, data = assert(state.pages[token])}, nil end
            return {success = true, data = {changes = state.events, newStartPageToken = "next"}}, nil
        end,
        start_changes = function(_conn: Connection, _drive: string?): (Result?, error?)
            return {success = true, data = {startPageToken = state.token}}, nil
        end,
        export_file = function(_conn: Connection, _id: string, _mime: string, _max: number?): (Result?, error?)
            return {success = true, data = {text = "body"}}, nil
        end,
        read_file = function(_conn: Connection, _id: string, _mime: string?, _max: number?): (Result?, error?)
            error("Unexpected raw file read in recursive Drive fixture")
        end,
        list_shared_drives = function(_conn: Connection, _limit: number, _token: string?): (Result?, error?)
            error("Unexpected shared drive listing in recursive Drive fixture")
        end,
    }
    local deps = {drive = api, connect = function(_id: string?): (Connection?, error?)
        return {
            get_access_token = function(_request: google_types.TokenRequest?): (google_types.AccessToken?, error?)
                error("Unexpected OAuth token request in Drive fixture")
            end,
            get_info = function(_request: unknown?): (unknown?, error?)
                return {provider = "google", scopes_granted = "https://www.googleapis.com/auth/drive.readonly"}, nil
            end,
        }, nil
    end}
    local config = {connection_id = "conn", folder_id = "root", include_subfolders = true}
    return state, deps, config, file, folder
end
return {run=test.run_cases(function()
 test.describe("recursive Drive source",function()
  test.it("walks descendants and verifies their ancestry before fetching",function()
   local _,deps,config=fixture()
   local first=assert(source.pull({config=config},deps));test.is_true(first.has_more);test.eq(#first.items,0)
   local second=assert(source.pull({config=config,cursor=first.next_cursor},deps));test.is_true(second.has_more);test.eq(#second.items,1)
   local item=second.items[1];test.eq(item.payload.attachment.ref.relative_path,"Child/Spec")
   local fetched,err=source.fetch({component_id="conn",ref=item.payload.attachment.ref},deps)
   test.is_nil(err,tostring(err));test.eq(fetched.bytes,"body");test.eq(fetched.relative_path,"Child/Spec")
  end)
  test.it("rejects persisted path and pending objects before any Drive request", function()
   local state, deps, config = fixture()
   local first = assert(source.pull({config = config}, deps))
   first.next_cursor.walk.path = {folder = "Child"}
   local gets, lists, changes = state.gets, state.lists, state.changes
   local resumed, err = source.pull({config = config, cursor = first.next_cursor}, deps)
   test.is_nil(resumed)
   test.eq(err:details().code, "google_drive_cursor")
   test.eq(state.gets, gets)
   test.eq(state.lists, lists)
   test.eq(state.changes, changes)

   local first_keys = assert(source.pull_keys({config = config}, deps))
   first_keys.next_cursor.walk.pending = {later = {id = "later", path = {"Later"}}}
   gets, lists, changes = state.gets, state.lists, state.changes
   resumed, err = source.pull_keys({config = config, cursor = first_keys.next_cursor}, deps)
   test.is_nil(resumed)
   test.eq(err:details().code, "google_drive_cursor")
   test.eq(state.gets, gets)
   test.eq(state.lists, lists)
   test.eq(state.changes, changes)
  end)
  test.it("keeps single-file and recursive folder selectors distinct",function()
   local _,deps,config=fixture()
   local single=assert(source.pull({config={connection_id="conn",file_id="doc"}},deps))
   test.eq(#single.items,1);test.is_nil(single.items[1].payload.attachment.ref.folder_id)
   local a=assert(source.pull({config=config},deps));local b=assert(source.pull({config=config,cursor=a.next_cursor},deps))
   test.eq(b.items[1].item_key,single.items[1].item_key)
   test.eq(b.items[1].payload.attachment.ref.folder_id,"root")
   test.is_true(b.items[1].payload.attachment.ref.include_subfolders)
  end)
  test.it("reads only the change feed when idle and rebuilds on a changed folder",function()
   local state,deps,config,file,folder=fixture()
   local a=assert(source.pull({config=config},deps)); local b=assert(source.pull({config=config,cursor=a.next_cursor},deps))
   state.gets=0;state.lists=0;state.changes=0
   local idle=assert(source.pull({config=config,cursor=b.next_cursor},deps))
   test.is_false(idle.has_more);test.eq(state.lists,0);test.eq(state.changes,1);test.eq(state.gets,1)
   state.gets=0;state.lists=0;state.changes=0;state.events={{fileId="doc",file=file}}
   local edit=assert(source.pull({config=config,cursor=idle.next_cursor},deps))
   test.eq(#edit.items,1);test.eq(state.lists,0);test.eq(state.changes,1);test.eq(state.gets,2)
   state.gets=0;state.lists=0;state.changes=0;state.events={{fileId="child",file=folder}}
   local move=assert(source.pull({config=config,cursor=edit.next_cursor},deps))
   test.is_true(move.has_more);test.eq(state.lists,0);test.eq(state.changes,1);test.eq(state.gets,1)
   local rebuilt=assert(source.pull({config=config,cursor=move.next_cursor},deps));test.eq(state.lists,1);test.is_true(rebuilt.has_more)
  end)
  test.it("refuses an expired cursor rather than silently skipping changes",function()
   local state,deps,config=fixture()
   local a=assert(source.pull({config=config},deps));local b=assert(source.pull({config=config,cursor=a.next_cursor},deps))
   state.expired=true
   local out,err=source.pull({config=config,cursor=b.next_cursor},deps)
   test.is_nil(out);test.not_nil(err);test.eq(err:details().code,"google_drive_cursor_expired")
  end)
  test.it("does not delete when a changed file's ancestry cannot be established",function()
   local state,deps,config,file=fixture();config.propagate_removals=true
   local a=assert(source.pull({config=config},deps));local b=assert(source.pull({config=config,cursor=a.next_cursor},deps))
   file.parents=nil;state.events={{fileId="doc",file=file}}
   local page=assert(source.pull({config=config,cursor=b.next_cursor},deps))
   test.eq(#page.items,0)
  end)
  test.it("drains change pages before rebuilding a changed tree",function()
   local state,deps,config,_,folder=fixture()
   local a=assert(source.pull({config=config},deps));local b=assert(source.pull({config=config,cursor=a.next_cursor},deps))
   state.pages={anchor={changes={{fileId="child",file=folder}},nextPageToken="page2"},
    page2={changes={},newStartPageToken="next"}}
   state.lists=0
   local first=assert(source.pull({config=config,cursor=b.next_cursor},deps))
   test.eq(first.next_cursor.phase,"tree_changes");test.is_true(first.next_cursor.rebuild)
   local second=assert(source.pull({config=config,cursor=first.next_cursor},deps))
   test.eq(second.next_cursor.phase,"tree_listing");test.eq(state.lists,0)
  end)
  test.it("does not rebuild for unrelated or moved-out folders",function()
   local state,deps,config,_,folder=fixture();config.propagate_removals=true
   local a=assert(source.pull({config=config},deps));local b=assert(source.pull({config=config,cursor=a.next_cursor},deps))
   local unrelated={id="other",name="Other",mimeType=F,driveId="shared",parents={"outside"}}
   state.events={{fileId="other",file=unrelated}}
   local idle=assert(source.pull({config=config,cursor=b.next_cursor},deps))
   test.is_false(idle.has_more)
   folder.parents={"outside"};state.events={{fileId="child",file=folder}}
   local moved=assert(source.pull({config=config,cursor=idle.next_cursor},deps))
   test.is_false(moved.has_more);test.eq(moved.next_cursor.phase,"tree_changes")
  end)
  test.it("restarts a partial key walk if a queued folder moves during enumeration",function()
   local state,deps,config,_,folder=fixture()
   local first=assert(source.pull_keys({config=config},deps));test.is_true(first.has_more)
   folder.parents=nil;state.token="changed"
   local page,err=source.pull_keys({config=config,cursor=first.next_cursor},deps)
   test.is_nil(err,tostring(err));test.is_true(page.has_more);test.eq(#page.keys,0);test.eq(page.next_cursor.phase,"tree_restart")
  end)
  test.it("holds a changing tree from reconciliation and refuses moved descendants",function()
   local state,deps,config,_,folder=fixture()
   local first=assert(source.pull_keys({config=config},deps));test.is_true(first.has_more)
   state.token="changed"
   local second=assert(source.pull_keys({config=config,cursor=first.next_cursor},deps));test.is_true(second.has_more);test.eq(#second.keys,0)
   local p1=assert(source.pull({config=config},deps));local p2=assert(source.pull({config=config,cursor=p1.next_cursor},deps))
   folder.parents={"elsewhere"}
   local out,err=source.fetch({component_id="conn",ref=p2.items[1].payload.attachment.ref},deps)
   test.is_nil(out);test.not_nil(err)
  end)
  test.it("omits a moved subtree while preserving the path of files that remain",function()
   local state,deps,config,file=fixture()
   local first=assert(source.pull({config=config},deps));local second=assert(source.pull({config=config,cursor=first.next_cursor},deps))
   test.eq(second.items[1].payload.attachment.ref.relative_path,"Child/Spec")
   state.root_files={{id="rootdoc",name="Retained",mimeType="text/plain",version="1",driveId="shared",parents={"root"}}}
   local keys=assert(source.pull_keys({config=config},deps))
   test.is_false(keys.has_more);test.eq(#keys.keys,1);test.eq(keys.keys[1],"google:drive:rootdoc")
   local page=assert(source.pull({config=config},deps))
   test.eq(#page.items,1);test.eq(page.items[1].payload.attachment.ref.relative_path,"Retained")
   test.eq(file.id,"doc")
  end)
 end)
end)}
