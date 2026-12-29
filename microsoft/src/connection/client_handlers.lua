-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0
local implementation = require("implementation")
return {
    run_read = implementation.run_read,
    run_write = implementation.run_write,
    get_profile = implementation.get_profile,
    list_mail_folders = implementation.list_mail_folders,
    list_messages = implementation.list_messages,
    get_message = implementation.get_message,
    list_calendars = implementation.list_calendars,
    list_events = implementation.list_events,
    get_event = implementation.get_event,
    list_drive_items = implementation.list_drive_items,
    search_drive = implementation.search_drive,
    get_drive_item = implementation.get_drive_item,
    send_mail = implementation.send_mail,
    create_draft = implementation.create_draft,
    move_message = implementation.move_message,
    create_event = implementation.create_event,
    update_event = implementation.update_event,
    delete_event = implementation.delete_event,
}
