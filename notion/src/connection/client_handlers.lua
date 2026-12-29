-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local implementation = require("implementation")
return {
    run_read = implementation.run_read,
    run_write = implementation.run_write,
    search = implementation.search,
    get_page = implementation.get_page,
    get_page_markdown = implementation.get_page_markdown,
    query_data_source = implementation.query_data_source,
    list_block_children = implementation.list_block_children,
    create_page = implementation.create_page,
    update_page = implementation.update_page,
    update_page_markdown = implementation.update_page_markdown,
    append_block_children = implementation.append_block_children,
    create_comment = implementation.create_comment,
}
