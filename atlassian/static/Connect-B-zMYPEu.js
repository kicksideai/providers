import { defineComponent as Z, ref as s, computed as B, onUnmounted as ee, openBlock as f, createElementBlock as m, createElementVNode as a, normalizeClass as q, withDirectives as h, withKeys as A, withModifiers as g, vModelText as z, toDisplayString as k, createCommentVNode as J, vModelSelect as te, Fragment as ae, vModelDynamic as Y } from "vue";
import { u as le, a as ne } from "./wc-runtime-CuuaQDIp.js";
import { api as F } from "@wippy-fe/proxy";
const oe = { class: "atl" }, se = {
  class: "atl-tabs",
  role: "tablist",
  "aria-label": "Atlassian authentication method"
}, ie = ["aria-selected", "disabled"], ue = ["aria-selected", "disabled"], re = { class: "atl-field" }, de = ["disabled"], ce = {
  key: 0,
  class: "atl-pane"
}, pe = ["disabled"], ve = {
  key: 0,
  class: "atl-warn"
}, fe = {
  key: 1,
  class: "atl-pane"
}, me = { class: "atl-field" }, be = ["placeholder", "disabled", "onKeydown"], ye = { class: "atl-field" }, we = ["disabled"], he = { class: "atl-field" }, ke = ["disabled", "onKeydown"], _e = { class: "atl-field" }, Ae = { class: "atl-pw-wrap" }, ge = ["type", "disabled", "onKeydown"], Ce = ["disabled", "aria-label", "aria-pressed"], Pe = {
  key: 1,
  class: "atl-field"
}, Se = { class: "atl-pw-wrap" }, Ue = ["type", "disabled", "onKeydown"], xe = ["disabled", "aria-label", "aria-pressed"], Ie = ["disabled"], Ke = {
  key: 2,
  class: "atl-error",
  role: "alert"
}, Oe = "kickside.atlassian.connection:atlassian_connection", Ve = /* @__PURE__ */ Z({
  __name: "Connect",
  setup(Te) {
    const G = le(), C = ne(), Q = [
      "read:me",
      "offline_access",
      "read:jira-work",
      "write:jira-work",
      "read:jira-user",
      "read:confluence-content.all",
      "write:confluence-content"
    ], u = s("oauth"), n = s(!1), r = s(""), d = s("");
    let o = null, P = null, c = "", p = "", S = !1, U = 0, E = !1;
    const L = s(""), x = s(""), v = s("cloud"), I = s(""), K = s(""), O = s(""), b = s(!1), y = s(!1), V = B(() => G.value.componentId || ""), D = B(() => L.value.trim() || "Atlassian");
    function i(t) {
      r.value = t, n.value = !1;
    }
    function M(t) {
      if (t)
        try {
          t.close();
        } catch {
        }
    }
    function T(t = !1) {
      P && (clearInterval(P), P = null), S && (window.removeEventListener("message", H), S = !1), t && M(o), o = null;
    }
    function _(t = !0) {
      U += 1, T(t), c = "", p = "", d.value = "";
    }
    function W(t) {
      if (typeof t != "string" || !t) return "";
      try {
        const e = new URL(t, window.location.href);
        return e.protocol === "http:" || e.protocol === "https:" ? e.origin : "";
      } catch {
        return "";
      }
    }
    function H(t) {
      const e = t.data;
      if (!(!e || e.type !== "oauth_result") && !(!o || t.source !== o) && !(!c || t.origin !== c) && !(!p || e.state_token !== p))
        if (T(!0), c = "", p = "", d.value = "", n.value = !1, e.success)
          r.value = "", C("oauth-result", { success: !0 });
        else {
          const l = e.error || "Atlassian authorization failed";
          r.value = l, C("oauth-result", { success: !1, error: l });
        }
    }
    function N() {
      S || (window.addEventListener("message", H), S = !0), P = setInterval(() => {
        let t = !1;
        try {
          t = !o || o.closed;
        } catch {
          t = !1;
        }
        if (!t) return;
        T(), c = "", p = "", d.value = "", n.value = !1;
        const e = "Atlassian authorization was cancelled before completion";
        r.value = e, C("oauth-result", { success: !1, error: e });
      }, 600);
    }
    async function R() {
      _();
      const t = U;
      r.value = "", n.value = !0, o = window.open("about:blank", "oauth_atlassian", "width=520,height=680,menubar=no,toolbar=no,location=no,status=no");
      try {
        const e = { name: D.value, scopes: Q };
        V.value && (e.component_id = V.value);
        const { data: l } = await F.post("/api/v1/oauth/providers/atlassian/init", e);
        if (E || t !== U) return;
        if (!l?.success || !l.authorization_url)
          return _(), i(l?.error || "Could not start Atlassian sign-in");
        const $ = W(l.redirect_uri), j = typeof l.state_token == "string" ? l.state_token : "";
        if (!$ || !j)
          return _(), i("OAuth response did not include a valid callback identity");
        c = $, p = j, o && !o.closed ? (N(), o.location.href = l.authorization_url) : (o = null, d.value = l.authorization_url, n.value = !1);
      } catch (e) {
        if (E || t !== U) return;
        _(), i(e instanceof Error ? e.message : String(e));
      }
    }
    function X() {
      if (!d.value || !c || !p) return;
      n.value = !0;
      const t = window.open(
        d.value,
        "oauth_atlassian",
        "width=520,height=680,menubar=no,toolbar=no,location=no,status=no"
      );
      if (!t || t.closed)
        return M(t), n.value = !1, i("Popup blocked — allow popups and retry");
      T(!0), o = t, d.value = "", N();
    }
    ee(() => {
      E = !0, _(), n.value = !1;
    });
    async function w() {
      if (r.value = "", !x.value.trim()) return i("Site URL is required");
      const t = { site_url: x.value.trim(), deployment: v.value };
      if (v.value === "server") {
        if (!O.value.trim()) return i("Personal access token is required");
        t.personal_access_token = O.value.trim();
      } else {
        if (!I.value.trim() || !K.value.trim()) return i("Email and API token are required");
        t.email = I.value.trim(), t.api_token = K.value.trim();
      }
      n.value = !0;
      try {
        const { data: e } = await F.post("/api/v1/connections", {
          impl_id: Oe,
          name: D.value,
          private_context: t
        });
        if (!e || e.success === !1) return i(e?.error || "Could not save connection");
        n.value = !1, C("connection-saved", { success: !0 });
      } catch (e) {
        i(e instanceof Error ? e.message : String(e));
      }
    }
    return (t, e) => (f(), m("div", oe, [
      a("div", se, [
        a("button", {
          type: "button",
          role: "tab",
          "aria-selected": u.value === "oauth",
          class: q(["atl-tab", { on: u.value === "oauth" }]),
          disabled: n.value,
          onClick: e[0] || (e[0] = (l) => u.value = "oauth")
        }, "Sign in with Atlassian", 10, ie),
        a("button", {
          type: "button",
          role: "tab",
          "aria-selected": u.value === "credential",
          class: q(["atl-tab", { on: u.value === "credential" }]),
          disabled: n.value,
          onClick: e[1] || (e[1] = (l) => u.value = "credential")
        }, "API token / PAT", 10, ue)
      ]),
      a("label", re, [
        e[11] || (e[11] = a("span", null, "Connection name", -1)),
        h(a("input", {
          "onUpdate:modelValue": e[2] || (e[2] = (l) => L.value = l),
          type: "text",
          placeholder: "Atlassian",
          disabled: n.value,
          onKeydown: e[3] || (e[3] = A(g((l) => u.value === "credential" ? w() : R(), ["prevent"]), ["enter"]))
        }, null, 40, de), [
          [z, L.value]
        ])
      ]),
      u.value === "oauth" ? (f(), m("div", ce, [
        e[13] || (e[13] = a("p", { class: "atl-hint" }, "Authorize KickSide to access your Atlassian Jira and Confluence. Opens a secure Atlassian sign-in window.", -1)),
        a("button", {
          type: "button",
          class: "atl-primary",
          disabled: n.value,
          onClick: R
        }, k(n.value ? "Connecting…" : "Connect Atlassian"), 9, pe),
        d.value ? (f(), m("div", ve, [
          e[12] || (e[12] = a("span", null, "Your browser blocked the popup.", -1)),
          a("button", {
            type: "button",
            onClick: X
          }, "Open authorization")
        ])) : J("", !0)
      ])) : (f(), m("div", fe, [
        a("label", me, [
          e[14] || (e[14] = a("span", null, "Site URL", -1)),
          h(a("input", {
            "onUpdate:modelValue": e[4] || (e[4] = (l) => x.value = l),
            type: "url",
            placeholder: v.value === "cloud" ? "https://your-org.atlassian.net" : "https://jira.company.com",
            disabled: n.value,
            onKeydown: A(g(w, ["prevent"]), ["enter"])
          }, null, 40, be), [
            [z, x.value]
          ]),
          a("em", null, k(v.value === "cloud" ? "Your Atlassian Cloud site base URL." : "Base URL of your Jira or Confluence Server / Data Center instance."), 1)
        ]),
        a("label", ye, [
          e[16] || (e[16] = a("span", null, "Deployment", -1)),
          h(a("select", {
            "onUpdate:modelValue": e[5] || (e[5] = (l) => v.value = l),
            disabled: n.value
          }, [...e[15] || (e[15] = [
            a("option", { value: "cloud" }, "Cloud (email + API token)", -1),
            a("option", { value: "server" }, "Server / Data Center (PAT)", -1)
          ])], 8, we), [
            [te, v.value]
          ])
        ]),
        v.value === "cloud" ? (f(), m(ae, { key: 0 }, [
          a("label", he, [
            e[17] || (e[17] = a("span", null, "Account email", -1)),
            h(a("input", {
              "onUpdate:modelValue": e[6] || (e[6] = (l) => I.value = l),
              type: "email",
              placeholder: "you@example.com",
              disabled: n.value,
              onKeydown: A(g(w, ["prevent"]), ["enter"])
            }, null, 40, ke), [
              [z, I.value]
            ])
          ]),
          a("label", _e, [
            e[18] || (e[18] = a("span", null, "API token", -1)),
            a("span", Ae, [
              h(a("input", {
                "onUpdate:modelValue": e[7] || (e[7] = (l) => K.value = l),
                type: b.value ? "text" : "password",
                autocomplete: "new-password",
                placeholder: "Atlassian API token",
                disabled: n.value,
                onKeydown: A(g(w, ["prevent"]), ["enter"])
              }, null, 40, ge), [
                [Y, K.value]
              ]),
              a("button", {
                type: "button",
                class: "atl-reveal",
                disabled: n.value,
                "aria-label": b.value ? "Hide API token" : "Show API token",
                "aria-pressed": b.value,
                onClick: e[8] || (e[8] = (l) => b.value = !b.value)
              }, k(b.value ? "Hide" : "Show"), 9, Ce)
            ])
          ])
        ], 64)) : (f(), m("label", Pe, [
          e[19] || (e[19] = a("span", null, "Personal access token", -1)),
          a("span", Se, [
            h(a("input", {
              "onUpdate:modelValue": e[9] || (e[9] = (l) => O.value = l),
              type: y.value ? "text" : "password",
              autocomplete: "new-password",
              placeholder: "Server/DC PAT",
              disabled: n.value,
              onKeydown: A(g(w, ["prevent"]), ["enter"])
            }, null, 40, Ue), [
              [Y, O.value]
            ]),
            a("button", {
              type: "button",
              class: "atl-reveal",
              disabled: n.value,
              "aria-label": y.value ? "Hide personal access token" : "Show personal access token",
              "aria-pressed": y.value,
              onClick: e[10] || (e[10] = (l) => y.value = !y.value)
            }, k(y.value ? "Hide" : "Show"), 9, xe)
          ])
        ])),
        a("button", {
          type: "button",
          class: "atl-primary",
          disabled: n.value,
          onClick: w
        }, k(n.value ? "Saving…" : "Save connection"), 9, Ie)
      ])),
      r.value ? (f(), m("p", Ke, k(r.value), 1)) : J("", !0)
    ]));
  }
});
export {
  Ve as default
};
//# sourceMappingURL=Connect-B-zMYPEu.js.map
