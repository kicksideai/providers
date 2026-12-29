<!-- SPDX-License-Identifier: LicenseRef-KickSide-Community-1.0 -->
# Steps that wait for you

An agent can fill a cart, but it cannot order. When it presses a button of a protected step, the browser holds the press, and a card asks you in the chat and in the inbox: what waits, the total, the payment and the delivery as the page shows them, and the page itself. **Confirm** presses the button one time. **Decline** presses nothing, and the agent learns it.

Each browser starts with two steps, and so does a page without a browser:

- **Place an order or pay**: buttons such as "Place your order" or "Pay now" on pages with `checkout`, `/payment` or `/buy/` in the address.
- **Buy at once**: buttons such as "Buy now" or "1-Click" on each page.

An administrator of the browser changes them in its settings, under **Ask me before**: turn a step off, or add one with its name, the words of its buttons and a part of the address. Without a button, each press on such a page waits. Without an address, the button waits on each page. No agent tool changes them.

The words are English. For a shop in another language, add its words, or name its checkout page without a button. A yes is good for one press and two minutes. With a step for each page, such as "Buy at once", an agent runs no code of its own in any page. When you turn such steps off, code on another page of the shop can send an order without a button.

## A check of your own

A module can look at a step before you do, for example to add which card is chosen, to allow small orders, or to refuse a shop. It brings a binding of the contract `kickside.browser_sessions:step_check`:

```yaml
- name: card_check
  kind: contract.binding
  meta: { title: Card and budget }
  contracts:
    - contract: kickside.browser_sessions:step_check
      methods:
        check: app.shop:check_card
```

```lua
-- input: browser_id, page_id, title, kind, control, url, show
return { action = "ask", message = "Is this the right card?", show = { { label = "Card", text = "Card of the company" } } }
```

`action` is `ask`, `allow` or `refuse`. The check then stands in the settings of each step, under "Check first with". It works with the access of the person. When it fails or takes more than five seconds, the card asks you. "You" is the person whose agent works, also in a shared browser.
