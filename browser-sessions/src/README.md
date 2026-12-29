<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Browser sessions

Sign in to a website once in KickSide, and let your agents continue there as you. The module adds these things to [wippy/browser](https://hub.wippy.ai/wippy/browser):

- **Browsers**, on a page in the menu. Each one has a name, a start page, its own saved sign-in, its own history and its own settings. A person can share it. What waits for the person stands at the top of the page.
- **Steps that wait for your yes**, such as an order or a payment. The browser stops the button itself, whatever the agent says, and asks you with the total and the card that the page shows.
- **A card in the chat and in the inbox** when an agent needs the person, for example because a website asks for a human. The card shows the browser page itself, or only the check. The person acts there and gives the page back, and the agent goes on.
- **What your agents did**: each page that an agent opened, step by step, with a picture after each step.
- **The agent "Web assistant"** for the chat. Ask it for a product, and it looks on the website. It never buys.
- **Events** of each browser, as the start of automations and workflows.
- **Two steps for workflows**: "Visit a website" opens a page signed in, works on it and reads it, and "Wait for a person in the browser" stops the workflow until the person has helped.
- **Traits** for your own agents: "Browse with saved sign-ins", "Browsers", and "Browsers, with changes".
- **A key preset for agents outside of KickSide**, over MCP. A key can be for some browsers only.
- **An encrypted store** for the sign-ins. They stay after a restart.

## Guides

- [Browsers](https://hub.wippy.ai/kickside/browser-sessions/wiki/guides/browsers.md): make one, its settings, and share it
- [Steps that wait for you](https://hub.wippy.ai/kickside/browser-sessions/wiki/guides/steps.md): orders and payments, and a check of your own
- [The page and the card](https://hub.wippy.ai/kickside/browser-sessions/wiki/guides/page.md): sign in, and help an agent
- [What your agents did](https://hub.wippy.ai/kickside/browser-sessions/wiki/guides/history.md): the history, how long it stays, and where the pictures are
- [Automations](https://hub.wippy.ai/kickside/browser-sessions/wiki/guides/automations.md): the events of a browser
- [Workflows](https://hub.wippy.ai/kickside/browser-sessions/wiki/guides/workflows.md): visit a website, and wait for a person
- [Agents, also from outside](https://hub.wippy.ai/kickside/browser-sessions/wiki/guides/agents.md): the traits, the tools, and a key for MCP
- [Another store, and use in code](https://hub.wippy.ai/kickside/browser-sessions/wiki/guides/developers.md)

## What it needs

- KickSide with a PostgreSQL or SQLite database.
- A place where the browsers run. The module `wippy/browser` runs them, and has a driver for each place:
  - **Docker** on the server is the default. The standard KickSide container has no `docker` program, so it needs a setup step.
  - **Kubernetes** needs no Docker and no privileged pod. Each browser is two pods, and the app needs `kubectl`, rights in one namespace, an image in a registry, and network policies in the cluster.

  The guides [Install and first start](https://hub.wippy.ai/wippy/browser/wiki/guides/install.md) and [Browsers in Kubernetes](https://hub.wippy.ai/wippy/browser/wiki/guides/kubernetes.md) show both. This module is the same in both places.
- Up to 2 GB of memory for each person whose browser is open at that moment, by default. A browser that nobody uses ends by itself.

Without such a place the module still installs. Its page and its history work, and a browser that opens says what is missing.

## Install

1. Install the module. It installs `wippy/browser`, and sets itself as its session store, its notice, its history and its guard for steps that wait. For the settings page of `wippy/browser`, the app has its own dependency on it that names the router, the server and the administrators:

   ```yaml
   - name: dep.browser
     kind: ns.dependency
     component: wippy/browser
     version: "*"
     parameters:
       - name: wippy.browser.admin:router
         value: app:api
       - name: wippy.browser.admin:ui_server
         value: app:gateway
       - name: wippy.browser.admin:admin_groups
         value: [app.security:admin]
   ```

2. In System, Settings, Browsers, turn on Chromium, Firefox or WebKit. Lightpanda draws no picture, so a person cannot use it.
3. In the same place, add the websites to "Allowed pages". Add the hosts that they need, too, for example the host of a sign-in with another account.
4. Give a model the class `balanced`, or name another one in `agent_model`, for the agent "Web assistant". The model reads the pages that the agent opens.
5. Give the permission "Use the browser" to the people whose agents may use the browser. The page "Browser" needs no permission: each member can have browsers for the allowed websites.

`target_db`, `picture_folder`, `api_router` and `ui_server` have no default: the app names them.

A person has one open page at a time by default. While an agent works on a page, the person cannot open a second one. The setting `pages_per_user` changes this.

- `target_db`
  - **Default:** none, usually `app:db`
  - **Use:** The database with the tables (PostgreSQL or SQLite)
- `picture_folder`
  - **Default:** none, usually `app:uploads`
  - **Use:** The folder (`fs.directory`) for the pictures of the history. They go to `browser-pictures` in it
- `picture_bucket`
  - **Default:** empty
  - **Use:** An S3 bucket (`cloudstorage.s3`). When it is set, new pictures go there
- `agent_model`
  - **Default:** `class:balanced`
  - **Use:** The model of the agent "Web assistant"
- `api_router`
  - **Default:** none, usually `app:api`
  - **Use:** The HTTP router for signed-in users
- `ui_server`
  - **Default:** none, usually `app:gateway`
  - **Use:** The HTTP server of the page
- `user_security_scope`
  - **Default:** `kickside.security.groups:members`
  - **Use:** The group whose people have the page and their own browsers
- `allow_http`
  - **Default:** `false`
  - **Use:** Lets a person sign in to a website without https. Only for tests
- `encryption_key_variable`
  - **Default:** `ENCRYPTION_KEY`
  - **Use:** The name of the environment variable with the key. KickSide makes this key at its first start

## What it guarantees

- A session belongs to a browser, and the browser to one person. Nobody else can use, replace or delete it before this person shares the browser. An agent that works for a person has the access of that person.
- The cookies and stored values are encrypted with AES-256-GCM. The text is bound to its owner, name and version, so a row that someone copies to another owner does not open.
- The database, the logs, the errors and the lists show no cookie. The tables do show the actor, the name, the size, the number of cookies and the times of a session, and the page id, the number of steps, the size and the times of a run. The steps of a run and the files of its pictures are encrypted in the same way.
- A missing key, a wrong key, a damaged row or a database that does not answer is an error. The browser then opens no page in place of the signed-in one.
- A session ends 30 days after its last save, or after the days of the setting. The site can end the sign-in earlier.
- The functions of the page work with the access of the person who calls them. They give an agent no right. A password that the person types goes to the website through the server, and is in no log, no list and no card.
- A person has at most 50 browsers with a sign-in of at most 1 MiB each, and at most 200 runs with 200 MB. The oldest runs make room. A run has at most 500 steps, and goes on without pictures when it alone fills the space. An administrator changes these numbers in the settings of the app.

## What to know

- A person who has the database and the key can read the sessions. Keep a backup of the database and the key in different places.
- Somebody who had Write on a browser can have seen the pages of its website. To end the access for certain, take away the share, and sign out on the website.
- With another key, the old sessions do not open. Delete them, and sign in again.
- A backup keeps the sessions of its day. A restore brings back sessions that were deleted later. Sign out on the site to end a sign-in for certain.
- The history holds what an agent typed, without what stands in a password field, and pictures of the pages that it saw, for example your orders. Delete a run, or keep fewer days, when you do not want this.
- A session has cookies, local storage and IndexedDB. A database with a key that must not leave its device, or with a file, is left out, and its site asks for the sign-in again.
