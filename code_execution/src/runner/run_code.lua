-- run_code: execute agent-authored Lua over a tool SDK, process-isolated.
--
-- Input  { input = <object>, config = { code, tool_ids?, method? } }
-- Output { ok = true, result } | { ok = false, error = { kind, message } }
--
-- The whitelist is resolved by `surface`: an EMPTY (or absent) tool_ids means EVERY tool
-- the ambient actor can reach (allow-all is the default); a NON-EMPTY list restricts the
-- SDK to that exact subset and rejects any id that is not a tool. Allow-all only widens
-- what the SDK POPULATES: every dispatch still runs under the ambient actor with the tool's
-- own gates, so no new authority is granted.
--
-- Explicit whitelist descriptors are injected as SDK context data; allow-all resolves
-- descriptors on demand. The sandbox is offered
-- ONLY `json` and the safe stdlib, no host classes. `ctx`, `funcs`, and `time` are private
-- to the `sdk` import (granted through eval's per-import modules), so user source cannot
-- require() them — the SDK is the only surface.
--
-- `run` injects the real `sdk` (dispatches tools). `dry_run` injects `sdk_sim` (schema-
-- shaped mocks, no dispatch) for a side-effect-free validation of generated code with
-- eager resolution and the same sandbox. Only these functions hold the
-- eval.* grants (see security/_index.yaml).

local ctx = require("ctx")
local eval_runner = require("eval_runner")
local funcs = require("funcs")
local time = require("time")
local surface = require("surface")

local SDK_LIB = "kickside.code_execution:sdk"
local SDK_SIM_LIB = "kickside.code_execution:sdk_sim"
local SDK_CONTEXT = "__kickside_code_execution_context"
-- The approval guard (wippy.agent:approval_guard): set on work that an agent started. The
-- sandbox has a context of its own, so the runner hands the key over.
local APPROVAL_GUARD_KEY = "tool_approval_guard"
local SDK_IMPORT_MODULES = { "ctx", "funcs", "json", "time" }
local SDK_SIM_IMPORT_MODULES = { "ctx", "json" }

-- Modules offered inside the sandbox: `json` for data only. The base libraries (string,
-- table, math) are always present. No process, storage, network, funcs, or time module is
-- offered to user code.
local SANDBOX_MODULES = { "json" }

local EVAL_LIMITS = {
    max_steps = 1000000,
}

local EXECUTION_TIMEOUT = "5s"
local SANDBOX_MEMORY_PREFIX = "__CX_MEMORY_LIMIT__:"
local SANDBOX_MEMORY_MESSAGE = "Code execution exceeded the sandbox memory limit."
local SANDBOX_MAX_SINGLE_BYTES = 2 * 1024 * 1024
local SANDBOX_MAX_TOTAL_BYTES = 16 * 1024 * 1024
local SANDBOX_MAX_TABLE_INSERTS = 200000
local SANDBOX_MAX_CONCAT_ITEMS = 200000
local M = {}

-- Single-line prologue (no newlines so user-code line numbers stay exact) that shadows
-- unbounded allocation helpers inside the sandbox before user source runs.
local function build_guarded_source(source: string): string
    local prologue = "local string,table,json,require=(function() "
        .. "local _err,_type,_tonum,_tostr,_sel,_pairs,_getmt,_floor,_pcall,_req="
        .. "error,type,tonumber,tostring,select,pairs,getmetatable,math.floor,pcall,require;"
        .. "local _max1,_maxt,_maxi,_maxc="
        .. tostring(SANDBOX_MAX_SINGLE_BYTES) .. ","
        .. tostring(SANDBOX_MAX_TOTAL_BYTES) .. ","
        .. tostring(SANDBOX_MAX_TABLE_INSERTS) .. ","
        .. tostring(SANDBOX_MAX_CONCAT_ITEMS) .. ";"
        .. "local _used,_ins=0,0;"
        .. "local function _oom() _err(" .. string.format("%q", SANDBOX_MEMORY_PREFIX .. SANDBOX_MEMORY_MESSAGE) .. ",0) end;"
        .. "local function _charge(n) if n~=n or n>_max1 then _oom() end;_used=_used+n;if _used>_maxt then _oom() end end;"
        .. "local _gs,_os=string,string;if _type(_os)=='table' then "
        .. "_gs={};for k,v in _pairs(_os) do _gs[k]=v end;"
        .. "local _srep,_sfmt,_sgsub,_schar=_os.rep,_os.format,_os.gsub,_os.char;"
        .. "_gs.rep=function(s,n,...) "
        .. "local st,cnt=_type(s),_tonum(n);"
        .. "if (st=='string' or st=='number') and cnt and cnt>0 then "
        .. "local sl=#_tostr(s);local c=_floor(cnt);"
        .. "if c>0 and sl>0 then local tot=c*sl;if tot~=tot or tot>_max1 then _oom() end;_charge(tot) end "
        .. "end;return _srep(s,n,...) end;"
        .. "_gs.format=function(...) local out=_sfmt(...);if _type(out)=='string' then _charge(#out) end;return out end;"
        .. "_gs.gsub=function(...) local out,c=_sgsub(...);if _type(out)=='string' then _charge(#out) end;return out,c end;"
        .. "_gs.char=function(...) _charge(_sel('#',...));return _schar(...) end;"
        .. "_pcall(function() _G.string=_gs end);"
        .. "_pcall(function() local mt=_getmt('');if _type(mt)=='table' then mt.__index=_gs end end) "
        .. "end;"
        .. "local _gt,_ot=table,table;if _type(_ot)=='table' then "
        .. "_gt={};for k,v in _pairs(_ot) do _gt[k]=v end;"
        .. "local _tcat,_tins=_ot.concat,_ot.insert;"
        .. "_gt.concat=function(t,sep,i,j) "
        .. "if _type(t)=='table' then "
        .. "local a=_tonum(i) or 1;local b=_tonum(j) or #t;"
        .. "if b>=a then "
        .. "if (b-a+1)>_maxc then _oom() end;"
        .. "local sl=sep~=nil and #_tostr(sep) or 0;local tot=0;"
        .. "for idx=a,b do local v=t[idx];if _type(v)=='string' or _type(v)=='number' then tot=tot+#_tostr(v)+(idx>a and sl or 0);if tot>_max1 then _oom() end end end;"
        .. "_charge(tot) end end;return _tcat(t,sep,i,j) end;"
        .. "_gt.insert=function(...) _ins=_ins+1;if _ins>_maxi then _oom() end;return _tins(...) end;"
        .. "_pcall(function() _G.table=_gt end) "
        .. "end;"
        .. "local _gj,_oj=json,json;local _greq=_req;if _type(_oj)=='table' then "
        .. "_gj={};for k,v in _pairs(_oj) do _gj[k]=v end;"
        .. "local _je,_jd=_oj.encode,_oj.decode;"
        .. "_gj.encode=function(...) local out,e=_je(...);if _type(out)=='string' then _charge(#out) end;return out,e end;"
        .. "_gj.decode=function(s,...) if _type(s)=='string' then _charge(#s) end;return _jd(s,...) end;"
        .. "_pcall(function() _G.json=_gj end);"
        .. "if _type(_req)=='function' then _greq=function(name) if name=='json' then return _gj end;return _req(name) end;_pcall(function() _G.require=_greq end) end "
        .. "end;"
        .. "return _gs,_gt,_gj,_greq end)();"
    return prologue .. source
end

local function is_str(v: any): boolean
    return type(v) == "string" and (v :: string) ~= ""
end

-- eval_error_kind: map a structured eval error to a stable kind string.
local function eval_error_kind(err: any): string
    if type(err) == "userdata" or type(err) == "table" then
        local ok, k = pcall(function(): any return (err :: any):kind() end)
        if ok and is_str(k) then return (k :: string):lower() end
    end
    return "internal"
end

local function fail(kind: string, message: string): any
    return { ok = false, error = { kind = kind, message = message } }
end

-- resolve_whitelist: validate declared subsets eagerly; real allow-all runs defer lookup.
local function resolve_whitelist(input: any, simulation: boolean): (any?, any?)
    if not is_str(input.source) then
        return nil, fail("invalid", "source is required")
    end
    if input.tool_ids ~= nil and type(input.tool_ids) ~= "table" then
        return nil, fail("invalid", "tool_ids must be an array")
    end
    local ids = surface.normalize_ids(input.tool_ids)
    if not simulation and #ids == 0 then return nil, nil end
    local tools, terr = surface.resolve_tools(ids)
    if terr then return nil, fail("invalid_tool", terr :: string) end
    return tools, nil
end

-- eval_with: resolve the whitelist and run the source with the chosen sdk import.
local function eval_with(input: any, sdk_id: string): any
    input = input or {}
    local tools, ferr = resolve_whitelist(input, sdk_id == SDK_SIM_LIB)
    if ferr then return ferr end

    local result, err = eval_runner.run({
        source = build_guarded_source(input.source),
        method = is_str(input.method) and input.method or nil,
        modules = SANDBOX_MODULES,
        imports = {
            sdk = {
                id = sdk_id,
                modules = sdk_id == SDK_LIB and SDK_IMPORT_MODULES or SDK_SIM_IMPORT_MODULES,
            },
        },
        context = {
            [SDK_CONTEXT] = {
                tools = tools,
                args = input.args,
            },
            [APPROVAL_GUARD_KEY] = (ctx.get(APPROVAL_GUARD_KEY)),
        },
        custom_modules = {
            -- Public convenience for user code; SDK internals read SDK_CONTEXT above.
            __cx_args = input.args,
        },
        limits = EVAL_LIMITS,
        -- allow_classes intentionally empty: process/storage/network stay blocked.
    })

    if err then
        local msg = tostring(err)
        if msg:find(SANDBOX_MEMORY_PREFIX, 1, true) then
            return fail("resource_exhausted", SANDBOX_MEMORY_MESSAGE)
        end
        return fail(eval_error_kind(err), msg)
    end
    return { ok = true, result = result }
end

local function bounded_eval(input: any, simulation: boolean): any
    local future, start_err = funcs.async("kickside.code_execution:run_code_worker", {
        input = input,
        simulation = simulation,
    })
    if start_err or not future then return fail(eval_error_kind(start_err), tostring(start_err)) end
    local response = future:response()
    local deadline = time.after(EXECUTION_TIMEOUT)
    local selected = channel.select({ response:case_receive(), deadline:case_receive() })
    if selected.channel == deadline then
        local cancelled, cancel_err = future:cancel()
        if cancel_err or cancelled == false then
            return fail(eval_error_kind(cancel_err), "Execution cancellation failed: " .. tostring(cancel_err))
        end
        return fail("timeout", "Code execution exceeds the 5-second limit.")
    end
    local result, result_err = future:result()
    if result_err then return fail(eval_error_kind(result_err), tostring(result_err)) end
    if not result then return fail("internal", "Code execution returns no result.") end
    local value, decode_err = result:data()
    if decode_err then return fail(eval_error_kind(decode_err), tostring(decode_err)) end
    return value
end

function M.execute(request: any): any
    return eval_with(request.input, request.simulation == true and SDK_SIM_LIB or SDK_LIB)
end

-- block_input: enforce the canonical function Block ABI. The incoming Flow value is the
-- sandbox argument object; executable settings belong exclusively to Block config.
local function block_input(request: any): (any?, any?)
    if type(request) ~= "table" then
        return nil, fail("invalid", "request must contain input and config objects")
    end
    local request_fields = { input = true, config = true }
    for key, _ in pairs(request) do
        if request_fields[key] ~= true then
            return nil, fail("invalid", "unsupported request field: " .. tostring(key))
        end
    end
    local config = request.config
    if type(config) ~= "table" then
        return nil, fail("invalid", "config must be an object")
    end
    local allowed = { code = true, tool_ids = true, method = true }
    for key, _ in pairs(config) do
        if allowed[key] ~= true then
            return nil, fail("invalid", "unsupported config field: " .. tostring(key))
        end
    end
    local input = request.input
    if type(input) ~= "table" then
        return nil, fail("invalid", "input must be an object")
    end
    return {
        source = config.code,
        tool_ids = config.tool_ids,
        method = config.method,
        args = input,
    }, nil
end

-- run: execute one canonical function Block invocation against the real SDK. The function
-- entry remains directly callable by agents and other native callers using the same ABI.
function M.run(request: any): any
    local input, err = block_input(request)
    if err then return err end
    return bounded_eval(input, false)
end

-- dry_run: resolve descriptors eagerly for the SIMULATION sdk (sdk_sim) in the same
-- sandbox; every tool call returns schema-shaped mock data and dispatches nothing.
-- Side-effect-free; the generator uses it to validate a draft.
function M.dry_run(input: any): any
    return bounded_eval(input, true)
end

return M
