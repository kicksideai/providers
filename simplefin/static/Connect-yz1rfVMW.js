import { defineComponent as $, ref as d, computed as b, openBlock as o, createElementBlock as s, withModifiers as A, toDisplayString as r, createCommentVNode as l, createElementVNode as t, createTextVNode as v, withDirectives as S, vModelText as P, vModelDynamic as U, Fragment as V, renderList as T } from "vue";
import { api as h } from "@wippy-fe/proxy";
import { u as j, a as H } from "./wc-runtime-BuDW3rhq.js";
const O = {
  key: 0,
  class: "sf-lead"
}, q = {
  key: 1,
  class: "sf-steps"
}, G = {
  key: 2,
  class: "sf-field"
}, K = {
  key: 3,
  class: "sf-field"
}, z = { class: "sf-secret" }, J = ["type"], Q = ["aria-label"], W = {
  key: 4,
  class: "sf-note"
}, X = {
  key: 5,
  class: "sf-feedback error",
  role: "alert"
}, Y = {
  key: 6,
  class: "sf-feedback success",
  role: "status"
}, Z = { class: "sf-feedback-body" }, ee = {
  key: 0,
  class: "sf-accounts"
}, te = { class: "sf-account-name" }, ne = { class: "sf-account-balance" }, oe = ["disabled"], se = {
  key: 0,
  class: "sf-spinner",
  "aria-hidden": "true"
}, ae = "kickside.simplefin.connection:simplefin_connection", ie = "https://bridge.simplefin.org", pe = /* @__PURE__ */ $({
  __name: "Connect",
  setup(re) {
    const I = j(), w = H(), y = d("SimpleFIN"), p = d(""), f = d(!1), k = d(!1), c = d(""), u = d(null), i = d("");
    function _() {
      w("connection-saved", { success: !0, component_id: i.value });
    }
    const g = b(() => String(I.value.componentId ?? "")), m = b(() => g.value !== ""), C = b(() => k.value ? m.value ? "Claiming new token…" : "Claiming token…" : m.value ? "Claim and replace credential" : "Claim and connect");
    function N(n) {
      const e = n?.response;
      return e?.data?.error ? e.data.error : n instanceof Error ? n.message : String(n);
    }
    function x() {
      return p.value.trim() ? "" : "Paste the setup token from SimpleFIN Bridge.";
    }
    async function F(n) {
      const { data: e } = await h.post(`/api/v1/connections/${encodeURIComponent(n)}/discover_resources`, {});
      if (!e?.success) throw new Error(e?.error || "The connection was created but its accounts could not be listed.");
      u.value = Array.isArray(e.resources) ? e.resources : [];
    }
    async function B() {
      const { data: n } = await h.post("/api/v1/connections", {
        impl_id: ae,
        name: y.value.trim() || "SimpleFIN",
        private_context: { setup_token: p.value.trim() },
        validate: !0
      });
      if (!n?.success) throw new Error(n?.error || "SimpleFIN did not accept the setup token.");
      return String(n.component_id);
    }
    async function E() {
      const { data: n } = await h.put(`/api/v1/simplefin/connections/${encodeURIComponent(g.value)}`, {
        setup_token: p.value.trim(),
        name: y.value.trim() || void 0
      });
      if (!n?.success) throw new Error(n?.error || "SimpleFIN did not accept the new setup token.");
      return String(n.component_id || g.value);
    }
    async function M() {
      if (c.value = x(), u.value = null, i.value = "", !c.value) {
        k.value = !0;
        try {
          const n = m.value ? await E() : await B();
          i.value = n, await F(n), p.value = "";
        } catch (n) {
          c.value = N(n), w("connection-saved", { success: !1, error: c.value });
        } finally {
          k.value = !1;
        }
      }
    }
    function R(n) {
      return n.metadata?.account_name || n.name;
    }
    function D(n) {
      return n.metadata?.org?.name || n.metadata?.org?.domain || "";
    }
    function L(n) {
      const e = n.metadata;
      if (!e?.balance) return n.description || "";
      const a = Number(e.balance);
      return `${Number.isFinite(a) ? a.toLocaleString(void 0, { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : e.balance} ${e.currency || ""}`.trim();
    }
    return (n, e) => (o(), s("form", {
      class: "sf",
      "aria-label": "SimpleFIN connection",
      onSubmit: A(M, ["prevent"])
    }, [
      i.value ? l("", !0) : (o(), s("p", O, r(m.value ? "Paste a fresh one-time setup token from SimpleFIN Bridge to replace this connection’s stored credential." : "SimpleFIN Bridge links your banks once and issues a one-time setup token. KickSide claims it server-side and stores only the resulting private access URL."), 1)),
      i.value ? l("", !0) : (o(), s("ol", q, [
        t("li", null, [
          e[4] || (e[4] = v("Sign in at ", -1)),
          t("a", {
            href: ie,
            target: "_blank",
            rel: "noopener"
          }, "bridge.simplefin.org"),
          e[5] || (e[5] = v(" and link your institutions.", -1))
        ]),
        e[6] || (e[6] = t("li", null, [
          v("Open "),
          t("strong", null, "My Account → Apps → New App"),
          v(" and copy the one-time setup token.")
        ], -1)),
        e[7] || (e[7] = t("li", null, "Paste it below to verify and list your shared accounts.", -1))
      ])),
      !m.value && !i.value ? (o(), s("label", G, [
        e[8] || (e[8] = t("span", null, "Connection name", -1)),
        S(t("input", {
          "onUpdate:modelValue": e[0] || (e[0] = (a) => y.value = a),
          class: "sf-input",
          autocomplete: "off",
          placeholder: "SimpleFIN"
        }, null, 512), [
          [P, y.value]
        ])
      ])) : l("", !0),
      i.value ? l("", !0) : (o(), s("label", K, [
        e[9] || (e[9] = t("span", null, [
          v("Setup token "),
          t("em", null, "Required")
        ], -1)),
        t("span", z, [
          S(t("input", {
            "onUpdate:modelValue": e[1] || (e[1] = (a) => p.value = a),
            class: "sf-input",
            type: f.value ? "text" : "password",
            autocomplete: "off",
            spellcheck: "false",
            placeholder: "Paste SimpleFIN setup token",
            onInput: e[2] || (e[2] = (a) => c.value = "")
          }, null, 40, J), [
            [U, p.value]
          ]),
          t("button", {
            type: "button",
            class: "sf-reveal",
            "aria-label": f.value ? "Hide token" : "Show token",
            onClick: e[3] || (e[3] = (a) => f.value = !f.value)
          }, r(f.value ? "Hide" : "Show"), 9, Q)
        ]),
        e[10] || (e[10] = t("small", null, "A setup token works exactly once. If it was already used, create a new one at the bridge.", -1))
      ])),
      i.value ? l("", !0) : (o(), s("p", W, [...e[11] || (e[11] = [
        t("svg", {
          viewBox: "0 0 24 24",
          fill: "none",
          stroke: "currentColor",
          "stroke-width": "2",
          "stroke-linecap": "round",
          "stroke-linejoin": "round",
          "aria-hidden": "true"
        }, [
          t("rect", {
            x: "5",
            y: "11",
            width: "14",
            height: "10",
            rx: "2"
          }),
          t("path", { d: "M8 11V7a4 4 0 0 1 8 0v4" })
        ], -1),
        t("span", null, "Read-only. SimpleFIN cannot move money, and the credential stays in this connection's private context, never in agent prompts.", -1)
      ])])),
      c.value ? (o(), s("div", X, [
        e[13] || (e[13] = t("svg", {
          viewBox: "0 0 24 24",
          fill: "none",
          stroke: "currentColor",
          "stroke-width": "2",
          "stroke-linecap": "round",
          "stroke-linejoin": "round",
          "aria-hidden": "true"
        }, [
          t("circle", {
            cx: "12",
            cy: "12",
            r: "9"
          }),
          t("path", { d: "M12 8v4" }),
          t("path", { d: "M12 16h.01" })
        ], -1)),
        t("div", null, [
          e[12] || (e[12] = t("strong", null, "Could not connect", -1)),
          t("small", null, r(c.value), 1)
        ])
      ])) : l("", !0),
      u.value ? (o(), s("div", Y, [
        e[14] || (e[14] = t("svg", {
          viewBox: "0 0 24 24",
          fill: "none",
          stroke: "currentColor",
          "stroke-width": "2.2",
          "stroke-linecap": "round",
          "stroke-linejoin": "round",
          "aria-hidden": "true"
        }, [
          t("path", { d: "M5 12l5 5 9-10" })
        ], -1)),
        t("div", Z, [
          t("strong", null, r(m.value ? "Credential replaced" : "Connected"), 1),
          t("small", null, r(u.value.length === 0 ? "The bridge shares no accounts yet. Link an institution at bridge.simplefin.org and adjust which accounts it shares." : `${u.value.length} account${u.value.length === 1 ? "" : "s"} shared by the bridge. Sources and the SimpleFIN Reader trait can use this connection now.`), 1),
          u.value.length ? (o(), s("ul", ee, [
            (o(!0), s(V, null, T(u.value, (a) => (o(), s("li", {
              key: a.id,
              class: "sf-account"
            }, [
              t("div", te, [
                t("span", null, r(R(a)), 1),
                t("small", null, r(D(a)), 1)
              ]),
              t("span", ne, r(L(a)), 1)
            ]))), 128))
          ])) : l("", !0)
        ])
      ])) : l("", !0),
      i.value ? (o(), s("button", {
        key: 7,
        class: "sf-submit",
        type: "button",
        onClick: _
      }, "Done")) : (o(), s("button", {
        key: 8,
        class: "sf-submit",
        type: "submit",
        disabled: k.value
      }, [
        k.value ? (o(), s("span", se)) : l("", !0),
        v(" " + r(C.value), 1)
      ], 8, oe))
    ], 32));
  }
});
export {
  pe as default
};
//# sourceMappingURL=Connect-yz1rfVMW.js.map
