<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Another store, and use in code

## Another store

The encrypted table is one binding of the contract `wippy.browser:session_store`. An app can keep the sign-ins in another place, for example a secret manager. It writes a binding with the functions `load`, `check`, `save`, `list` and `delete`, and names it in its own dependency on `wippy/browser`. The choice of the app wins over the one of this module, and the page, the card and the tools stay the same: the page "Browser" asks the store which browsers are signed in. The history (`wippy.browser.history:run_history`) and the notice (`wippy.browser.notice:handoff_notice`) change in the same way:

```yaml
- name: dep.browser
  kind: ns.dependency
  component: wippy/browser
  version: "*"
  parameters:
    - name: wippy.browser.store:session_store
      value: my_app.sessions:binding
```

With another history, `wippy/browser` records there, and the pages "History" and the tools of this module show only the runs of the encrypted table. The rules of a store, a notice and a history are in the guide "Sessions and handoff" of `wippy/browser`. The guarantees of the README about encryption, the end of a sign-in and the limits are the ones of the table. Sign-ins do not move from one store to the other.

## Use in code

```lua
local browser = contract.get("wippy.browser:browser"):open()
local sessions = contract.get("wippy.browser:sessions"):open()

local page = browser:open({ url = "https://shop.example/", session = "shop" })
-- The person signs in, for example in a handoff.
sessions:save({ page_id = page.page_id })
```

The next `open` with `session = "shop"` starts signed in. Save again after the work, because many sites renew their cookies. An agent does the same with the tools of `wippy/browser`.
