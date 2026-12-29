<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Workflows

A workflow of KickSide uses a browser with two steps of this module. They run on the engine of KickSide (`kickside/blocks` and `wippy/dataflow`), so they also work in a flow that a module starts without the visual editor. Each step has the rights of the person of the workflow, who needs the permission "Use the browser".

## Visit a website

`kickside.browser_sessions.blocks:block.visit` opens a page in a browser with its sign-in, does the steps, reads the page and closes it.

- **Browser** (`browser_id`): The browser whose sign-in the page uses. Without one, the visit is not signed in
- **Address** (`url`): Empty for the start page of the browser
- **Steps on the page** (`steps`): At most 50, each a `tool` or a function `fn` of the browser with its `args`, as in `steps` of `wippy/browser`
- **Read** (`read`): `text`, `structure` (with the names of the buttons and fields) or `nothing`. **Part of the page** (`selector`) and **Most letters** (`max_length`, 20000 by default) limit the text
- **Needs the sign-in** (`sign_in`): When the browser has no saved sign-in, its days are over, or the page that opens has a field for a password or a user name, the visit goes to "Needs a person" before its first step. A form that does not mark its name field (`autocomplete="username"`) and has no password field yet is not noticed
- **Keep the page open** (`keep_open`): For a later step that goes on with `page_id`

`url`, `browser_id` and `steps` of the input win over the settings of the step, so one step can visit each address of a list.

- **Done** has `url`, `title`, `text`, `cut` when the text goes on, and the `results` of the steps
- **Needs a person** has `page_id`, `reason` (`challenge`, `sign_in` or `approval`), `message` and the `steps` that are left. The page stays open
- **Failed** names the step that did not work. The page is closed

After an update of the browser, the first visit waits up to 10 minutes until it is built.

## Wait for a person in the browser

`kickside.browser_sessions.blocks:block.person` gives the open page to the person of the workflow, in the inbox and on the page "Browser". The workflow waits without using a process.

- **Time to wait** (`timeout`): From `10s` to `12h`, 30 minutes by default. The request ends with it, and the person cannot make it longer. A page never waits longer than the setting "Longest life of a page" under Browsers, which is 30 minutes by default, so raise it for a longer wait
- **Message** and **Reason**: What the person must do, when the step before does not say it

- **Done** has what a second "Visit a website" needs to go on: the page and the steps that are left
- **Not done**: The person said no, or the page ended before the time was over. The page is closed
- **Failed**: The time is over. The page is closed. When the page itself ended first, the port is "Not done" with `expired` or `page_ended`

The page is in the memory of its browser and does not survive a stop of the app. The wait then ends with "Not done" at the next start, with `page_ended` as the `outcome`, and the card leaves the inbox. The workflow can visit the website again from there.

## Connect them

1. "Visit a website", with the browser and the steps
2. From its port "Needs a person" to "Wait for a person in the browser"
3. From the port "Done" of the wait to a second "Visit a website". It does the steps that are left. Its own steps count only when the wait came after a page that was kept open
4. From the port "Done" of both visits to the next step

An output fits the next input as it is, so no edge needs a transform. An order that the person allowed is not sent again by the second visit. When a website can ask for a person twice, connect "Needs a person" of the second visit to another wait.

Connect "Needs a person" always. A page that nobody goes on with stays open until its idle time, and takes one of the few open pages of the person.

## Other steps

Each public tool of this module and of the short tool set of `wippy/browser` is a step, too, such as "Read browsers and their history" or "Close a page". For work that needs a judgement on each page, use the step "Agent" with the agent "Web assistant".
