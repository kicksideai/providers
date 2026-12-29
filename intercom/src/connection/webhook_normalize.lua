-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
-- Pure metadata-only Intercom webhook payload normalizer.
-- Zero service import, zero secret access, zero outbound HTTP policies.

local json = require("json")

local M = {}

local function str_or_nil(v: any): string?
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

local function id_str(v: any): string?
    if type(v) == "string" and v ~= "" then return v end
    if type(v) == "number" and v == math.floor(v) then return tostring(math.floor(v)) end
    return nil
end

function M.normalize_webhook_payload(args: any): (any?, error?)
    local raw_payload: any = args
    if type(args) == "table" and (args :: { [string]: any }).payload ~= nil then
        raw_payload = (args :: { [string]: any }).payload
    end

    local obj: { [string]: any }
    if type(raw_payload) == "string" then
        if raw_payload == "" then
            return nil, errors.new({ kind = errors.INVALID, message = "Webhook payload string must not be empty" })
        end
        local decoded, d_err = json.decode(raw_payload)
        if d_err or type(decoded) ~= "table" then
            return nil, errors.new({ kind = errors.INVALID, message = "Webhook payload is not valid JSON object" })
        end
        obj = decoded :: { [string]: any }
    elseif type(raw_payload) == "table" then
        obj = raw_payload :: { [string]: any }
    else
        return nil, errors.new({ kind = errors.INVALID, message = "Webhook payload must be a JSON string or table" })
    end

    local event_type = str_or_nil(obj.type)
    local topic = str_or_nil(obj.topic)
    local event_id = id_str(obj.id)
    if event_type ~= "notification_event" or not topic or not event_id then
        return nil, errors.new({
            kind = errors.INVALID,
            message = "Intercom webhook payload must be a notification_event with id and topic",
        })
    end

    local data_wrap = type(obj.data) == "table" and (obj.data :: { [string]: any }) or {}
    local item = type(data_wrap.item) == "table" and (data_wrap.item :: { [string]: any }) or {}
    local item_type = str_or_nil(item.type)
    local item_id = id_str(item.id)

    local source = type(item.source) == "table" and (item.source :: { [string]: any }) or {}
    local author = type(source.author) == "table" and (source.author :: { [string]: any }) or {}

    local author_type = str_or_nil(author.type)
    local is_contact_author = author_type == "user" or author_type == "lead" or author_type == "contact"

    local conversation_id: string? = nil
    local contact_id: string? = nil
    if item_type == "conversation" then
        conversation_id = item_id
    elseif item_type == "contact" or item_type == "user" or item_type == "lead" then
        contact_id = item_id
    end
    if not conversation_id then
        conversation_id = id_str(item.conversation_id)
    end
    if not contact_id then
        contact_id = id_str(item.contact_id) or (is_contact_author and id_str(author.id) or nil)
    end

    return {
        success = true,
        event = {
            id = event_id,
            type = event_type,
            topic = topic,
            app_id = str_or_nil(obj.app_id),
            created_at = tonumber(obj.created_at),
            first_sent_at = tonumber(obj.first_sent_at),
            delivery_attempts = tonumber(obj.delivery_attempts),
            item = {
                type = item_type,
                id = item_id,
                state = str_or_nil(item.state),
                priority = str_or_nil(item.priority),
                created_at = tonumber(item.created_at),
                updated_at = tonumber(item.updated_at),
                conversation_id = conversation_id,
                contact_id = contact_id,
                author_type = str_or_nil(author.type),
            },
        },
    }, nil
end

return M
