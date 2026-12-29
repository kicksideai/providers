local test = require("test")
local sink = require("sink")
local real_gmail = require("gmail")
local failure_classification = require("failure_classification")
local registry = require("registry")
local json = require("json")

local function writable_output_schema(): string
 local entry = assert(registry.get("kickside.data:writable"))
 for _, method in ipairs(entry.data.methods) do
  if method.name == "write" then return method.output_schemas[1].definition end
 end
 error("Missing kickside.data:writable write output schema")
end

local function assert_schema(result: any)
 local encoded, encode_err = json.encode(result)
 test.is_nil(encode_err)
 local valid, schema_err = json.validate_string(writable_output_schema(), encoded)
 test.is_nil(schema_err, tostring(schema_err))
 test.is_true(valid, "response must satisfy kickside.data:writable output schema: " .. tostring(encoded))
end

local function fake()
 local f: any = { calls={} }; function f.connect(id) f.calls[#f.calls+1]={connect=id}; return {},nil end; return f
end
local function deps(f)
 local gm = {}
 function gm.get_header(headers,name)
  for _,h in ipairs(headers or {}) do if tostring(h.name):lower()==name:lower() then return h.value end end
 end
 function gm.find_draft_by_message_id(_,message_id)
  f.calls[#f.calls+1]={find=message_id}
  if f.recovered then return {success=true,data=f.recovered} end
  return {success=true,data=nil}
 end
 function gm.create_draft(_,m) f.calls[#f.calls+1]={create=m}; return {success=true,data={id="d1",message={threadId="t1"}}} end
 return { transport=f, gmail=gm }
end
local function define()
 test.describe("Gmail draft sink", function()
  test.it("uses destination receipt for update", function()
   local f=fake(); local d=deps(f)
   function d.gmail.update_draft(_,id,m) f.calls[#f.calls+1]={update=id}; return {success=true,data={id=id,message={threadId="t1"}}} end
   local r=sink.write({origin="auto-1",config={connection_id="g"},sink_op="update",identity_key="draft-1",idempotency_key="draft-1@2",dest_ref={draft_id="d1"},input={to="recipient@example.test"}},d)
   assert_schema(r)
   test.eq(r.success,true); test.eq(r.dest_ref.draft_id,"d1"); test.eq(f.calls[2].update,"d1")
  end)
  test.it("creates a draft with a fake transport and never sends", function()
   local f=fake(); local r=sink.write({origin="auto-1",config={connection_id="google-1"},identity_key="approval",idempotency_key="approval-1",input={to="recipient@example.test",body="Approved"}},deps(f))
   assert_schema(r)
   test.eq(r.success,true); test.eq(r.result,"created"); test.eq(r.dest_ref.draft_id,"d1")
   test.eq(f.calls[3].create.to,"recipient@example.test")
   test.ok(f.calls[3].create.message_id:find("@draft.local>",1,true) ~= nil)
   test.ok(f.calls[3].create.idempotency_digest ~= "")
  end)
  test.it("requires a valid writing origin matching automation_ref", function()
   local f=fake()
   local missing=sink.write({config={connection_id="g"},identity_key="approval",idempotency_key="approval-1",input={to="recipient@example.test"}},deps(f))
   assert_schema(missing)
   test.eq(missing.success,false); test.eq(missing.error.code,"invalid_request"); test.eq(missing.error.retriable,false); test.eq(#f.calls,0)
   local mismatch=sink.write({origin="auto-1",automation_ref={id="auto-2"},config={connection_id="g"},identity_key="approval",idempotency_key="approval-1",input={to="recipient@example.test"}},deps(f))
   assert_schema(mismatch)
   test.eq(mismatch.success,false); test.eq(mismatch.error.code,"invalid_request"); test.eq(mismatch.error.retriable,false); test.eq(#f.calls,0)
  end)
  test.it("requires a configured account and recipient", function()
   test.eq(sink.write({origin="auto-1",identity_key="k",idempotency_key="ik",input={to="a"}},deps(fake())).success,false)
   test.eq(sink.write({origin="auto-1",identity_key="k",idempotency_key="ik",config={connection_id="g"},input={}},deps(fake())).success,false)
  end)
  test.it("requires an idempotency key for create", function()
   local r=sink.write({origin="auto-1",config={connection_id="g"},input={to="recipient@example.test"}},deps(fake()))
   assert_schema(r)
   test.eq(r.success,false); test.eq(r.error.retriable,false)
  end)
  test.it("recovers an already-created draft without creating another and conforms to writable schema", function()
   local f=fake()
   local first=sink.write({origin="auto-1",config={connection_id="g"},identity_key="approval",idempotency_key="approval-1",input={to="recipient@example.test",body="Approved"}},deps(f))
   local created=f.calls[3].create
   f.recovered={id="existing-draft",message={threadId="existing-thread",payload={headers={
    {name="X-Wippy-Idempotency-Digest",value=created.idempotency_digest},
   }}}}
   local second=sink.write({origin="auto-1",config={connection_id="g"},identity_key="approval",idempotency_key="approval-1",input={to="recipient@example.test",body="Approved"}},deps(f))
   assert_schema(first)
   assert_schema(second)
   test.eq(first.result,"created"); test.eq(second.result,"created"); test.is_nil(second.replayed)
   test.eq(second.dest_ref.draft_id,"existing-draft"); test.eq(#f.calls,5)
  end)
  test.it("rejects reuse of a key with a different payload", function()
   local f=fake()
   f.recovered={id="existing-draft",message={payload={headers={
    {name="X-Wippy-Idempotency-Digest",value="different"},
   }}}}
   local r=sink.write({origin="auto-1",config={connection_id="g"},identity_key="approval",idempotency_key="approval-1",input={to="recipient@example.test",body="Approved"}},deps(f))
   assert_schema(r)
   test.eq(r.success,false); test.eq(r.error.retriable,false); test.eq(r.error.code,"conflict")
  end)
  test.it("classifies permanent 4xx errors as non-retriable and transient errors as retriable", function()
   for _, case in ipairs({
    { res = {success=false, status_code=400, error="bad request"}, code="invalid_request", retriable=false, scope="item" },
    { res = {success=false, status_code=401, error="unauthorized"}, code="auth_expired", retriable=false, scope="connection", auth_expired=true },
    { res = {success=false, status_code=403, error="forbidden"}, code="permission_denied", retriable=false, scope="flow" },
    { res = {success=false, status_code=404, error="not found"}, code="not_found", retriable=false, scope="flow" },
    { res = {success=false, status_code=429, error="rate limited", error_kind="rate_limited", retry_after_ms=5000.7}, code="rate_limited", retriable=true, scope="provider", retry_after_ms=5000 },
    { res = {success=false, status_code=429, error="rate limited neg", error_kind="rate_limited", retry_after_ms=-10}, code="rate_limited", retriable=true, scope="provider", retry_after_ms=0 },
    { res = {success=false, status_code=429, error="rate limited nan", error_kind="rate_limited", retry_after_ms=0/0}, code="rate_limited", retriable=true, scope="provider", retry_after_ms=nil },
    { res = {success=false, status_code=503, error="backend unavailable"}, code="provider_unavailable", retriable=true, scope="provider" },
    { res = {success=false, status_code=200, error="malformed JSON", error_kind="invalid_response"}, code="provider_unavailable", retriable=true, scope="provider" },
   }) do
    local f=fake(); local d=deps(f)
    function d.gmail.create_draft() return case.res end
    local r=sink.write({origin="auto-1",config={connection_id="g"},identity_key="k",idempotency_key="ik",input={to="a@example.test",body="hi"}},d)
    assert_schema(r)
    test.eq(r.success,false)
    test.eq(r.error.code,case.code)
    test.eq(r.error.retriable,case.retriable)
    test.eq(r.error.scope,case.scope)
    if case.auth_expired then test.eq(r.error.auth_expired,true) end
    test.eq(r.retry_after_ms,case.retry_after_ms)
   end
  end)
  test.it("classifies typed call_err and connect errors accurately", function()
   for _, case in ipairs({
    { err = errors.new({kind=errors.PERMISSION_DENIED, message="needs reauth"}), code="auth_expired", retriable=false, scope="connection", auth_expired=true },
    { err = errors.new({kind=errors.INVALID, message="invalid payload"}), code="invalid_request", retriable=false, scope="item" },
    { err = errors.new({kind=errors.RATE_LIMITED, message="throttled", details={retry_after_ms=2500}}), code="rate_limited", retriable=true, scope="provider", retry_after_ms=2500 },
    { err = errors.new({kind=errors.UNAVAILABLE, message="network timeout"}), code="provider_unavailable", retriable=true, scope="provider" },
   }) do
    local f=fake(); local d=deps(f)
    function d.gmail.create_draft() return nil, case.err end
    local r=sink.write({origin="auto-1",config={connection_id="g"},identity_key="k",idempotency_key="ik",input={to="a@example.test",body="hi"}},d)
    assert_schema(r)
    test.eq(r.success,false)
    test.eq(r.error.code,case.code)
    test.eq(r.error.retriable,case.retriable)
    test.eq(r.error.scope,case.scope)
    if case.auth_expired then test.eq(r.error.auth_expired,true) end
    if case.retry_after_ms then test.eq(r.retry_after_ms,case.retry_after_ms) end

    local rf=fake(); local rd=deps(rf)
    function rd.gmail.find_draft_by_message_id() return nil, case.err end
    local rr=sink.write({origin="auto-1",config={connection_id="g"},identity_key="k",idempotency_key="ik",input={to="a@example.test",body="hi"}},rd)
    assert_schema(rr)
    test.eq(rr.error.code,case.code)
    test.eq(rr.error.retriable,case.retriable)
   end

   for _, case in ipairs({
    { err = errors.new({kind=errors.UNAVAILABLE, message="db busy"}), code="provider_unavailable", retriable=true, scope="provider" },
    { err = errors.new({kind=errors.TIMEOUT, message="connect timeout"}), code="provider_unavailable", retriable=true, scope="provider" },
    { err = errors.new({kind=errors.INVALID, message="bad component id"}), code="invalid_config", retriable=false, scope="flow" },
    { err = errors.new({kind=errors.NOT_FOUND, message="connection deleted"}), code="invalid_config", retriable=false, scope="flow" },
   }) do
    local f=fake(); function f.connect() return nil, case.err end
    local r=sink.write({origin="auto-1",config={connection_id="g"},identity_key="k",idempotency_key="ik",input={to="a@example.test"}},deps(f))
    assert_schema(r)
    test.eq(r.success,false)
    test.eq(r.error.code,case.code)
    test.eq(r.error.retriable,case.retriable)
    test.eq(r.error.scope,case.scope)
   end
  end)
  test.it("passes through capacity-scoped RATE_LIMITED errors without details.code shadowing", function()
   local cap_err = errors.new({
    kind = errors.RATE_LIMITED,
    retryable = true,
    message = "connection capacity wait",
    details = {
     code = "connection_capacity_wait",
     scope = "capacity",
     connection_id = "g",
     retry_at_ms = 1893456000123,
     retry_after_ms = 4200,
    },
   })
   local function assert_capacity_passthrough(res: any, err: any, expected_code: string)
    test.is_nil(res)
    test.not_nil(err)
    test.is_true(errors.is(err, errors.RATE_LIMITED))
    local details = err:details()
    test.eq(details.scope, "capacity")
    test.eq(details.code, expected_code)
    test.eq(details.retry_at_ms, 1893456000123)
    test.eq(details.retry_after_ms, 4200)
    local classified = failure_classification.classify(err)
    test.eq(classified.kind, errors.RATE_LIMITED)
    test.eq(classified.scope, "capacity")
    test.eq(classified.retriable, true)
    test.eq(classified.retry_after_ms, 4200)
    test.eq(failure_classification.capacity_floor(err), 1893456000123)
   end

   -- 1. call_err on write path
   local f = fake(); local d = deps(f)
   function d.gmail.create_draft() return nil, cap_err end
   local r, err = sink.write({origin="auto-1",config={connection_id="g"},identity_key="k",idempotency_key="ik",input={to="a@example.test",body="hi"}},d)
   assert_capacity_passthrough(r, err, "connection_capacity_wait")

   -- 2. call_err on recovery path
   local rf = fake(); local rd = deps(rf)
   function rd.gmail.find_draft_by_message_id() return nil, cap_err end
   local rr, rerr = sink.write({origin="auto-1",config={connection_id="g"},identity_key="k",idempotency_key="ik",input={to="a@example.test",body="hi"}},rd)
   assert_capacity_passthrough(rr, rerr, "connection_capacity_wait")

   -- 3. connect() capacity error
   local cf = fake(); function cf.connect() return nil, cap_err end
   local cr, cerr = sink.write({origin="auto-1",config={connection_id="g"},identity_key="k",idempotency_key="ik",input={to="a@example.test",body="hi"}},deps(cf))
   assert_capacity_passthrough(cr, cerr, "connection_capacity_wait")

   -- 4. from_result with capacity details (e.g. provider_capacity)
   local pf = fake(); local pd = deps(pf)
   function pd.gmail.create_draft()
    return {
     success = false,
     status_code = 429,
     error = "provider capacity",
     error_kind = "rate_limited",
     retry_after_ms = 4200,
     details = {
      code = "provider_capacity",
      scope = "capacity",
      retry_at_ms = 1893456000123,
      retry_after_ms = 4200,
     },
    }
   end
   local pr, perr = sink.write({origin="auto-1",config={connection_id="g"},identity_key="k",idempotency_key="ik",input={to="a@example.test",body="hi"}},pd)
   assert_capacity_passthrough(pr, perr, "provider_capacity")
  end)
  test.it("classifies invalid draft_id on delete as permanent invalid_request", function()
   local f=fake()
   local r=sink.write({origin="auto-1",config={connection_id="g"},sink_op="delete",identity_key="approval",idempotency_key="del-bad",dest_ref={draft_id="../other"},input={}},{transport=f, gmail=real_gmail})
   assert_schema(r)
   test.eq(r.success,false)
   test.eq(r.error.code,"invalid_request")
   test.eq(r.error.retriable,false)
   test.eq(r.error.scope,"item")
  end)
  test.it("deletes a draft and removes it from the fixture store", function()
   local drafts={}
   local f=fake(); local d=deps(f)
   function d.gmail.create_draft(_,m)
    f.calls[#f.calls+1]={create=m}
    drafts["d1"]={id="d1",message={threadId="t1",payload={headers={
     {name="Message-ID",value=m.message_id},
     {name="X-Wippy-Idempotency-Digest",value=m.idempotency_digest},
    }}}}
    return {success=true,data={id="d1",message={threadId="t1"}}}
   end
   function d.gmail.find_draft_by_message_id(_,message_id)
    f.calls[#f.calls+1]={find=message_id}
    for _,item in pairs(drafts) do
     if d.gmail.get_header(item.message.payload.headers,"Message-ID")==message_id then return {success=true,data=item} end
    end
    return {success=true,data=nil}
   end
   function d.gmail.delete_draft(_,id)
    f.calls[#f.calls+1]={delete=id}
    if not drafts[id] then return {success=false,status_code=404,error="not found"} end
    drafts[id]=nil
    return {success=true,data={id=id,deleted=true}}
   end
   local created=sink.write({origin="auto-1",config={connection_id="g"},identity_key="approval",idempotency_key="approval-del-1",input={to="recipient@example.test",body="Remove me"}},d)
   assert_schema(created)
   test.eq(created.success,true); test.eq(created.result,"created")
   local message_id=f.calls[3].create.message_id
   local deleted=sink.write({origin="auto-1",config={connection_id="g"},sink_op="delete",identity_key="approval",idempotency_key="approval-del-2",dest_ref={draft_id=created.dest_ref.draft_id},input={}},d)
   assert_schema(deleted)
   test.eq(deleted.success,true); test.eq(deleted.result,"deleted"); test.is_nil(deleted.dest_ref)
   test.eq(f.calls[5].delete,"d1"); test.is_nil(drafts["d1"])
   test.is_nil(d.gmail.find_draft_by_message_id({},message_id).data)
   local missing=sink.write({origin="auto-1",config={connection_id="g"},sink_op="delete",identity_key="approval",idempotency_key="approval-del-3",input={}},d)
   assert_schema(missing)
   test.eq(missing.success,false); test.eq(missing.error.retriable,false)
  end)
  test.it("returns the refusal of a connection its caller may not use", function()
   local refusal=errors.new({kind=errors.PERMISSION_DENIED,message="ask the owner"})
   local f=fake(); function f.connect() return nil,refusal end
   local r,err=sink.write({origin="auto-1",config={connection_id="g"},identity_key="approval",idempotency_key="approval-1",input={to="recipient@example.test"}},deps(f))
   test.is_nil(r); test.eq(err,refusal); test.eq(#f.calls,0)
  end)
 end)
end
local cases=test.run_cases(define); return {run=function(o) return cases(o) end}
