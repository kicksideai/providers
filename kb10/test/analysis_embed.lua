-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local ctx = require("ctx")

local function embed(args: any): any
    if args.model == "key-owner-encrypted-profile" then
        assert(ctx.all().api_key == "fixture-model-secret", "provider did not receive the decrypted profile key")
    end
    local vectors = {}
    for _ in ipairs(args.input) do
        local vector = {}
        for i = 1, 512 do vector[i] = i == 1 and 1 or 0 end
        vectors[#vectors + 1] = vector
    end
    return { success = true, result = { embeddings = vectors } }
end

return { embed = embed }
