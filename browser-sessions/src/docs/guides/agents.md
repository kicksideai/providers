<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Agents, also from outside

## In KickSide

The trait "Browse with saved sign-ins" (`kickside.browser_sessions.traits:browsing`) gives an agent all it needs: it lists the browsers of its person, opens a page signed in, works on it, gives it to the person when only they may go on, and closes it. The agent "Web assistant" works in this way.

- `BrowserSessionsRead`: `list_browsers`, `get_browser`, `list_sign_ins`, `list_runs`, `get_run`, `get_picture`
- `BrowserSessionsManage`: `create_browser`, `update_browser`, `delete_browser`, `delete_sign_in`, `delete_run`

Two smaller traits are for agents that only look after the browsers: `kickside.browser_sessions.traits:reader` has the first tool, and `kickside.browser_sessions.traits:controller` has both. Each call has the access of the person of the agent. No tool shares a browser. A workflow can use an agent with these traits, for example to list each week the sign-ins that end soon. The actions for sign-ins go through the contract of `wippy/browser`, so they also work with the store of an app. The actions for runs read the encrypted table. They all need no permission of the person, because they give an agent no way to use a page.

## Over MCP

An agent outside of the app, such as a coding assistant on your computer, uses the same browsers over the MCP server of KickSide (`kickside/mcp`).

1. Make a key for MCP, and choose the preset "Browser" (`kickside.browser_sessions.traits:mcp_browser`). The key has the tools of the browser and no other tool of the app. A key without a preset can take the trait "Browse with saved sign-ins" with `use_trait`
2. Give the address and the key to the agent
3. The agent calls `BrowserSessionsRead` with `list_browsers`, and `BrowserOpen` with the `session` of a browser and the address in `url`

The agent works as you, with your browsers and the ones that people share with you. You need the permission "Use the browser". No tool gives a cookie or a password that you typed. A step that waits for your yes and a check for a human come to your inbox, as from any agent, and the agent waits with `BrowserControl` and `await`. The history shows each page and step.

A key that is limited to some components has only the browsers among them: their sign-ins, their pages and their history. It also opens a page without a browser, on the websites that the settings allow, and the history of such a page is not shown to it. Take the key back to end the access.
