import { defineComponent as L, openBlock as s, createElementBlock as k, Fragment as U, renderList as Y, normalizeClass as z, createBlock as m, unref as u, createCommentVNode as f, createTextVNode as S, toDisplayString as y, ref as w, computed as N, watch as F, onBeforeUnmount as G, onMounted as J, withModifiers as I, createVNode as C, withCtx as x, createElementVNode as j, toRaw as P } from "vue";
import { f as R, c as M, m as W, _ as Q, a as X, b as Z, d as K, e as D, u as ee, g as te, h as se, i as ae, j as ne, s as oe, n as le, p as re, k as ie, l as ue, o as A, q as ce, r as de, t as be, v as ve, w as H, x as me, y as ge } from "./lazy-mount-D3k2vllC.js";
import { Icon as fe } from "@iconify/vue";
const we = {
  class: "kx-tabs",
  role: "tablist"
}, ye = ["aria-selected", "tabindex", "onClick", "onKeydown"], ke = {
  key: 1,
  class: "kx-count"
}, he = /* @__PURE__ */ L({
  __name: "KxTabs",
  props: {
    tabs: {},
    active: {}
  },
  emits: ["select"],
  setup(e, { emit: q }) {
    const a = e, l = q;
    function r(i, p) {
      const n = i.key === "ArrowRight" ? 1 : i.key === "ArrowLeft" ? -1 : 0;
      if (!n && i.key !== "Home" && i.key !== "End") return;
      i.preventDefault();
      const c = a.tabs.length, g = i.key === "Home" ? 0 : i.key === "End" ? c - 1 : (p + n + c) % c, B = a.tabs[g];
      l("select", B.id), i.currentTarget.parentElement?.children[g]?.focus();
    }
    return (i, p) => (s(), k("div", we, [
      (s(!0), k(U, null, Y(e.tabs, (n, c) => (s(), k("button", {
        key: n.id,
        type: "button",
        class: z(["kx-tab", { on: e.active === n.id }]),
        role: "tab",
        "aria-selected": e.active === n.id,
        tabindex: e.active === n.id ? 0 : -1,
        onClick: (g) => l("select", n.id),
        onKeydown: (g) => r(g, c)
      }, [
        n.icon ? (s(), m(u(fe), {
          key: 0,
          icon: n.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : f("", !0),
        S(" " + y(n.label) + " ", 1),
        n.count !== void 0 ? (s(), k("span", ke, y(n.count), 1)) : f("", !0)
      ], 42, ye))), 128))
    ]));
  }
}), $e = {
  key: 1,
  class: "bs-muted",
  role: "status"
}, xe = /* @__PURE__ */ L({
  __name: "settings",
  props: {
    id: {},
    session: {}
  },
  emits: ["changed", "unsaved"],
  setup(e, { emit: q }) {
    const a = e, l = q, r = w(R({})), i = w(R({})), p = w(), n = w(!1), c = w(""), g = w(!1), B = w(!1), h = N(() => Object.keys(M(i.value, r.value)).length > 0), $ = N(() => h.value ? W(r.value) : "");
    F(h, (d) => {
      l("unsaved", d), d && (B.value = !1);
    });
    function E(d) {
      r.value = R(d), i.value = R(d), g.value = !0;
    }
    async function T(d) {
      n.value = !0, c.value = "";
      try {
        await d();
      } catch (b) {
        c.value = b.message;
      }
      n.value = !1;
    }
    const V = () => T(async () => {
      const d = { ...r.value }, b = await ee(a.id, M(i.value, d)), O = Object.entries(r.value).filter(([o, t]) => JSON.stringify(t) !== JSON.stringify(d[o]));
      E(b), Object.assign(r.value, Object.fromEntries(O)), B.value = !O.length, l("changed");
    });
    function _() {
      c.value = "", r.value = structuredClone(P(i.value));
    }
    return G(() => l("unsaved", !1)), J(() => T(async () => {
      const [d, b] = await Promise.all([te(a.id), se()]);
      p.value = b, E(d);
    })), (d, b) => g.value ? (s(), k("form", {
      key: 0,
      class: "bs-form bs-settings",
      onSubmit: I(V, ["prevent"])
    }, [
      C(Q, {
        modelValue: r.value,
        "onUpdate:modelValue": b[0] || (b[0] = (O) => r.value = O),
        usual: p.value
      }, {
        default: x(() => [
          C(X, {
            label: "Name for agents",
            help: "Agents, workflows and automations give this name to use the browser."
          }, {
            default: x(() => [
              C(Z, {
                "model-value": e.session,
                readonly: "",
                mono: ""
              }, null, 8, ["model-value"])
            ]),
            _: 1
          })
        ]),
        _: 1
      }, 8, ["modelValue", "usual"]),
      j("footer", null, [
        c.value || $.value ? (s(), m(K, {
          key: 0,
          tone: "error"
        }, {
          default: x(() => [
            S(y(c.value || $.value), 1)
          ]),
          _: 1
        })) : h.value || B.value ? (s(), k("span", $e, y(h.value ? "Not saved yet" : "Saved"), 1)) : f("", !0),
        h.value ? (s(), m(D, {
          key: 2,
          variant: "ghost",
          disabled: n.value,
          onClick: _
        }, {
          default: x(() => [...b[1] || (b[1] = [
            S("Discard", -1)
          ])]),
          _: 1
        }, 8, ["disabled"])) : f("", !0),
        C(D, {
          type: "submit",
          loading: n.value,
          disabled: !h.value || !!$.value
        }, {
          default: x(() => [...b[2] || (b[2] = [
            S("Save", -1)
          ])]),
          _: 1
        }, 8, ["loading", "disabled"])
      ])
    ], 32)) : (s(), m(K, {
      key: 1,
      tone: c.value ? "error" : void 0
    }, {
      default: x(() => [
        S(y(c.value || "Loading…"), 1)
      ]),
      _: 1
    }, 8, ["tone"]));
  }
}), Ce = { class: "bs-page" }, Se = { class: "bs-head" }, pe = ["title"], Be = { class: "bs-sub" }, Oe = { class: "bs-scroll" }, Te = /* @__PURE__ */ L({
  __name: "detail",
  props: {
    browser: {},
    requests: {},
    now: {},
    opening: { type: Boolean },
    settings: { type: Boolean }
  },
  emits: ["back", "tab", "act", "take", "run", "changed", "unsaved"],
  setup(e, { emit: q }) {
    const a = e, l = q, { runs: r, icons: i, people: p, cut: n, loaded: c, error: g, refresh: B, older: h } = ae(() => a.browser.browser_id), $ = w(null), E = N(() => ne(a.browser, (o) => l("act", o)).filter((o) => !["Open", "Sign in", "Share"].includes(o.label))), T = N(() => [{ id: "history", label: "History", icon: "tabler:history" }, ...a.browser.can_manage ? [{ id: "settings", label: "Settings", icon: "tabler:settings" }] : []]), V = w(0), _ = w("");
    J(async () => {
      const { browser: o } = a;
      o.can_manage && (V.value = await oe(o.browser_id)), o.owner_id && (_.value = (await le([o.owner_id]))[o.owner_id] || "");
    });
    const d = N(() => {
      if (a.browser.owner) return "";
      const o = _.value ? `Shared by ${_.value}` : "Shared with you";
      return a.browser.can_manage ? `${o}. You can change it.` : a.browser.can_use ? `${o}. Your agents can use it.` : `${o} to view.`;
    }), b = N(() => [
      a.browser.preview ? `last page ${re(a.browser.preview.url)}` : a.browser.site || "No start page",
      a.browser.expires_at && `kept until ${ie(a.browser.expires_at)}`,
      a.browser.last_used_at ? `last used ${ue(a.browser.last_used_at, a.now)}` : "never used",
      d.value
    ].filter(Boolean).join(" · "));
    function O(o) {
      const t = o.currentTarget.getBoundingClientRect();
      $.value = { x: t.left, y: t.bottom };
    }
    return (o, t) => (s(), k("div", Ce, [
      j("header", Se, [
        C(A, {
          icon: "tabler:arrow-left",
          label: "Back",
          onClick: t[0] || (t[0] = (v) => l("back"))
        }),
        C(ce, {
          icon: e.browser.icon,
          name: e.browser.title
        }, null, 8, ["icon", "name"]),
        j("h1", {
          class: "kx-cut",
          title: e.browser.title
        }, y(e.browser.title), 9, pe),
        C(de, { browser: e.browser }, null, 8, ["browser"]),
        j("span", Be, y(b.value), 1),
        e.browser.can_manage ? (s(), m(D, {
          key: 0,
          variant: "ghost",
          icon: "tabler:share",
          class: "bs-end",
          onClick: t[1] || (t[1] = (v) => l("act", "share"))
        }, {
          default: x(() => [
            S(y(V.value ? `Shared with ${V.value}` : "Share"), 1)
          ]),
          _: 1
        })) : f("", !0),
        e.browser.can_use && !e.browser.waiting ? (s(), m(D, {
          key: 1,
          loading: e.opening,
          disabled: !e.browser.site,
          title: e.browser.site ? void 0 : "Give it a start page first, in the settings.",
          onClick: t[2] || (t[2] = (v) => l("act", "open"))
        }, {
          default: x(() => [
            S(y(e.browser.signed_in ? "Open" : "Sign in"), 1)
          ]),
          _: 1
        }, 8, ["loading", "disabled", "title"])) : f("", !0),
        E.value.length ? (s(), k("span", {
          key: 2,
          onClick: O
        }, [
          C(A, {
            variant: "bordered",
            icon: "tabler:dots-vertical",
            label: "More actions"
          })
        ])) : f("", !0)
      ]),
      T.value.length > 1 ? (s(), m(he, {
        key: 0,
        class: "bs-tabs",
        tabs: T.value,
        active: e.settings && e.browser.can_manage ? "settings" : "history",
        onSelect: t[3] || (t[3] = (v) => l("tab", v === "settings"))
      }, null, 8, ["tabs", "active"])) : f("", !0),
      j("div", Oe, [
        e.requests.length ? (s(), m(be, {
          key: 0,
          requests: e.requests,
          now: e.now,
          onTake: t[4] || (t[4] = (v) => l("take", v))
        }, null, 8, ["requests", "now"])) : f("", !0),
        e.settings && e.browser.can_manage ? (s(), m(xe, {
          key: 1,
          id: e.browser.browser_id,
          session: e.browser.session,
          onChanged: t[5] || (t[5] = (v) => l("changed")),
          onUnsaved: t[6] || (t[6] = (v) => l("unsaved", v))
        }, null, 8, ["id", "session"])) : !u(c) || e.opening && !u(r).length ? (s(), m(ve, {
          key: 2,
          label: e.opening ? `Opening ${e.browser.site || "the website"}` : "Loading history"
        }, null, 8, ["label"])) : u(g) && !u(r).length ? (s(), m(H, {
          key: 3,
          icon: "tabler:plug-connected-x",
          tone: "error",
          title: "The history could not be loaded",
          hint: u(g),
          cta: "Try again",
          onCta: u(B)
        }, null, 8, ["hint", "onCta"])) : u(r).length ? (s(), k(U, { key: 5 }, [
          u(g) ? (s(), m(K, {
            key: 0,
            tone: "error"
          }, {
            default: x(() => [
              S(y(u(g)), 1)
            ]),
            _: 1
          })) : f("", !0),
          C(me, {
            runs: u(r),
            icons: u(i),
            people: u(p),
            requests: e.requests,
            onRun: t[7] || (t[7] = (v) => l("run", v))
          }, null, 8, ["runs", "icons", "people", "requests"]),
          u(n) ? (s(), k("button", {
            key: 1,
            type: "button",
            class: "bs-more",
            onClick: t[8] || (t[8] = //@ts-ignore
            (...v) => u(h) && u(h)(...v))
          }, "Show older pages")) : f("", !0)
        ], 64)) : (s(), m(H, {
          key: 4,
          icon: "tabler:history",
          title: "No history yet",
          hint: "Each page that an agent opens in this browser is kept here for some days, with a picture of each step."
        }))
      ]),
      $.value ? (s(), m(ge, {
        key: 1,
        x: $.value.x,
        y: $.value.y,
        items: E.value,
        onClose: t[9] || (t[9] = (v) => $.value = null)
      }, null, 8, ["x", "y", "items"])) : f("", !0)
    ]));
  }
});
export {
  Te as default
};
