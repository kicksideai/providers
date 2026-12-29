<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Automations

Each browser puts its events on its own thread. In Automations, choose one of them as the source, and the browser:

- **Page needs a person**
  - **Event:** `help.requested`
  - **What it has:** The fields of an inbox item, the end of the time, and `card` with the live page as a component
- **Page request ended**
  - **Event:** `help.ended`
  - **What it has:** The outcome, and the same key as the request
- **Browser run started, ended**
  - **Event:** `run.started`, `run.ended`
  - **What it has:** The run and its person. A page that nobody closed ends its run, too: it was idle, its time was over, or its browser failed. When the app stops, no event comes
- **Sign-in saved**
  - **Event:** `sign_in.saved`
  - **What it has:** The end of the sign-in

The events are `kickside.browser_sessions.events:*`, and the sources `kickside.browser_sessions:page_needs_person`, `page_request_ended`, `run_started`, `run_ended` and `sign_in_saved`. No event has a part of a page or of a sign-in.

**Your own way to the inbox.** The card comes to the inbox without an automation. To decide this in your own workflow, turn off the card in the settings of the browser, and make two automations to "Create Inbox Item", from "Page needs a person" and from "Page request ended". No field needs a value: the first makes the item with the live page, and the second closes it. With the card still on, both ways give one item, because they have the same key.

**In another place.** `card` is `{ tag, title, props }`: the component `kickside-browser` with its properties. Each place of KickSide that shows components can show it. Only the person of the page can act on it. For anybody else, it says that the page waits for another person.

A workflow of your own starts from the same sources, with "Run Workflow" as the target of the automation. Its steps are in [Workflows](workflows.md).

A message in another place, for example in Discord, is an automation from "Page needs a person". This module sends none.
