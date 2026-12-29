-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Connection and kickside.cloudflare:client contract methods for kickside/cloudflare.

local base = require("base")
local service = require("service")
local ctx = require("ctx")

local M = {}

local function deadline_str(): string?
    local d = ctx.get("deadline")
    return type(d) == "string" and d or nil
end

function M.test_connection(_args: unknown): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.test_connection(id, deadline_str())
end

function M.discover_resources(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.discover_resources(id, args, deadline_str())
end

function M.verify_token(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.verify_token(id, args, deadline_str())
end

function M.list_accounts(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_accounts(id, args, deadline_str())
end

function M.get_account(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_account(id, args, deadline_str())
end

function M.list_r2_buckets(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_r2_buckets(id, args, deadline_str())
end

function M.get_r2_bucket(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_r2_bucket(id, args, deadline_str())
end

function M.create_r2_bucket(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_r2_bucket(id, args, deadline_str())
end

function M.delete_r2_bucket(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.delete_r2_bucket(id, args, deadline_str())
end

function M.get_r2_bucket_cors(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_r2_bucket_cors(id, args, deadline_str())
end

function M.put_r2_bucket_cors(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.put_r2_bucket_cors(id, args, deadline_str())
end

function M.delete_r2_bucket_cors(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.delete_r2_bucket_cors(id, args, deadline_str())
end

function M.get_r2_bucket_lifecycle(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_r2_bucket_lifecycle(id, args, deadline_str())
end

function M.put_r2_bucket_lifecycle(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.put_r2_bucket_lifecycle(id, args, deadline_str())
end

function M.delete_r2_bucket_lifecycle(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.delete_r2_bucket_lifecycle(id, args, deadline_str())
end

function M.get_r2_bucket_domains(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_r2_bucket_domains(id, args, deadline_str())
end

function M.list_zones(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_zones(id, args, deadline_str())
end

function M.get_zone(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_zone(id, args, deadline_str())
end

function M.list_dns_records(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_dns_records(id, args, deadline_str())
end

function M.get_dns_record(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.get_dns_record(id, args, deadline_str())
end

function M.create_dns_record(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.create_dns_record(id, args, deadline_str())
end

function M.update_dns_record(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.update_dns_record(id, args, deadline_str())
end

function M.delete_dns_record(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.delete_dns_record(id, args, deadline_str())
end

function M.purge_cache(args: any): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.purge_cache(id, args, deadline_str())
end

function M.list_workers(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_workers(id, args, deadline_str())
end

function M.list_kv_namespaces(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_kv_namespaces(id, args, deadline_str())
end

function M.list_tunnels(args: any?): (any?, error?)
    local id, err = base.component_id()
    if not id then return nil, err end
    return service.list_tunnels(id, args, deadline_str())
end

return M
