<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Browsers

A browser is a component of KickSide, with the access, the events and the retention of each component.

- **New browser** takes the address of a website and the settings below. **Create and sign in** opens the website, and keeps the sign-in after **Done**. **Create only** makes the browser without a sign-in. A sign-in that an agent saves under a new name makes a browser with this name.
- A browser shows its website, its state, its last use, the end of its sign-in and its history.
- **Settings** has the same form:
  - the website and the name
  - **Ask me before**: the steps that wait for you
  - **Websites they may open**: any website, or only the ones of a list, with their subdomains. A page that goes to another one is stopped, also while a person has it. Pictures and scripts of other websites still load
  - **Notes for agents**: an agent gets this text each time that it opens the browser
  - whether a card comes to the inbox when a page needs a person
  - **Changes of the sign-in**: whether the sign-in is saved again when the website changes it (see below)
  - the days to keep the sign-in and the history ("App default" follows the settings of the app)
  - **How pages look**: the size of the screen, the colours, the language and the time zone. They count from the next page. The phone has the size of a phone, and is no phone for the website
- An agent can change these settings when you ask for it, but not the steps, the websites and the notes: only a person changes these, on the page.
- **Delete browser** deletes its sign-in and its history, too, and closes the pages that you have open in it. The page of another person ends at its next step.

## What stays between visits

Each visit starts a new browser with what the one before left, also after a restart of the app: the cookies, with the ones that a normal browser drops when it closes, the local storage and the databases of the website (IndexedDB). While an agent uses a sign-in, the changes are saved after its steps and when the page closes, and the days to keep it start again.

- A person decides about their own turn: without "Save this sign-in", nothing of that page is saved from then on.
- **Not kept**: the storage of one tab (session storage), files that a website stores, saved passwords and passkeys. A database with a key that must not leave its device is left out. A website that ties its sign-in to such a key asks for it again.
- A page that nobody closes ends by itself. On a website that shows many others, a late change that is not in a cookie can be missing then.
- A sign-in has at most 1 MiB. When the databases of the websites are too large for it, they are left out.
- The website decides how long it accepts a sign-in. It can end it at any time, for example after a new password.

## Share a browser

Nobody else sees a browser before its owner shares it. **Share** opens the Share window of KickSide:

- **Read**: See the browser and its history, with the pictures of the pages
- **Write**: Let the own agents browse with it, **signed in as the owner**, and sign in again
- **Admin**: Change its settings, delete its sign-in and its history, and share it
- **Delete**: Delete the browser

The rights are apart from each other. Give Read together with each of the others.

When you take the share back, an open page of that person ends with their next step, 30 seconds later at the latest. Their steps stay in the history of the browser, and they see them no longer.

No screen shows the password or the cookies. A page cannot save the sign-in under another name or write it to a file. An agent with Write can do on the website what the owner can do there, so share only with people you trust with the account. The history says who used the browser. One open page at a time uses the sign-in, whoever opened it, because two would sign each other out on some websites. When an agent of another person needs help, that person gets the page, not the owner.

An agent gives the browser in the field `session` of `open`. For the owner this is the name for agents, such as `Shop`. For the others it is the id of the browser. `BrowserSessionsRead` with `list_browsers` gives the right value.
