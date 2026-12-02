local test=require("test")
local source=require("source")
local F="application/vnd.google-apps.folder"
local function fixture()
 local state={token="anchor",gets=0,lists=0,changes=0,events={}}
 local root={id="root",mimeType=F,driveId="shared",capabilities={canListChildren=true}}
 local folder={id="child",name="Child",mimeType=F,driveId="shared",parents={"root"}}
 local file={id="doc",name="Spec",mimeType="application/vnd.google-apps.document",version="1",driveId="shared",parents={"child"}}
 local api={
  get_file=function(_,id) state.gets=state.gets+1; return {success=true,data=id=="root" and root or (id=="child" and folder or (id=="outside" and {id="outside",name="Outside",mimeType=F,driveId="shared"} or file))} end,
  list_files=function(_,q) state.lists=state.lists+1; return {success=true,data={files=q:find("root",1,true) and (state.root_files or {folder}) or (state.child_files or {file})}} end,
  list_changes=function(_,_,token) state.changes=state.changes+1; if state.expired then return {success=false,status_code=410} end;
   if state.pages then return {success=true,data=assert(state.pages[token])} end
   return {success=true,data={changes=state.events,newStartPageToken="next"}} end,
  start_changes=function() return {success=true,data={startPageToken=state.token}} end,
  export_file=function() return {success=true,data={text="body"}} end,
 }
 local deps={drive=api,connect=function()return {get_info=function()return {provider="google",scopes_granted="https://www.googleapis.com/auth/drive.readonly"} end}end}
 local config={connection_id="conn",folder_id="root",include_subfolders=true}
 return state,deps,config,file,folder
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
