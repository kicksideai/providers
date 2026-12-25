import { defineComponent as Q, ref as l, computed as A, onUnmounted as W, openBlock as f, createElementBlock as m, createElementVNode as o, normalizeClass as N, withDirectives as g, vModelText as X, vModelRadio as R, vModelCheckbox as Z, toDisplayString as P, createCommentVNode as D, withKeys as ee, withModifiers as te, vModelDynamic as oe } from "vue";
import { u as ne, a as ae } from "./wc-runtime-BSKB6yGs.js";
import { api as K } from "@wippy-fe/proxy";
const se = { class: "gh" }, le = {
  class: "gh-tabs",
  role: "tablist",
  "aria-label": "GitHub authentication method"
}, ie = ["aria-selected", "disabled"], ue = ["aria-selected", "disabled"], re = { class: "gh-field" }, de = ["disabled"], ce = {
  key: 0,
  class: "gh-pane"
}, pe = {
  class: "gh-pick",
  role: "radiogroup",
  "aria-label": "Repository access"
}, ve = { class: "gh-choice" }, he = ["disabled"], be = { class: "gh-choice" }, fe = ["disabled"], me = { class: "gh-check" }, ge = ["disabled"], _e = ["disabled"], ke = {
  key: 0,
  class: "gh-warn"
}, ye = {
  key: 1,
  class: "gh-pane"
}, we = { class: "gh-field" }, Ce = { class: "gh-pw-wrap" }, Pe = ["type", "disabled", "onKeydown"], He = ["disabled", "aria-label", "aria-pressed"], Ge = ["disabled"], Se = {
  key: 2,
  class: "gh-error",
  role: "alert"
}, xe = "kickside.github.connection:github_connection", Ee = /* @__PURE__ */ Q({
  __name: "Connect",
  setup(Ae) {
    const O = ne(), _ = ae(), $ = ["read:user", "user:email"], r = l("oauth"), a = l(!1), i = l(""), u = l(""), H = l(""), h = l("public_repo"), G = l(!1), S = l(""), v = l(!1);
    let s = null, k = null, d = "", c = "", y = !1, w = 0, x = !1;
    const B = A(() => O.value.providerId || "github"), U = A(() => O.value.componentId || ""), z = A(() => H.value.trim() || "GitHub");
    function p(t) {
      i.value = t, a.value = !1;
    }
    function q() {
      const t = [...$, h.value];
      return G.value && t.push("read:org"), t;
    }
    function E(t) {
      if (t)
        try {
          t.close();
        } catch {
        }
    }
    function C(t = !1) {
      k && (clearInterval(k), k = null), y && (window.removeEventListener("message", T), y = !1), t && E(s), s = null;
    }
    function T(t) {
      const e = t.data;
      if (!(!e || e.type !== "oauth_result") && !(!s || t.source !== s) && !(!d || t.origin !== d) && !(!c || e.state_token !== c))
        if (C(!0), d = "", c = "", a.value = !1, u.value = "", e.success)
          i.value = "", _("oauth-result", { success: !0 });
        else {
          const n = e.error || "GitHub authorization failed";
          i.value = n, _("oauth-result", { success: !1, error: n });
        }
    }
    function F() {
      k = setInterval(() => {
        let t = !1;
        try {
          t = !s || s.closed;
        } catch {
          t = !1;
        }
        if (!t) return;
        C(), d = "", c = "", a.value = !1, u.value = "";
        const e = "GitHub authorization was cancelled before completion";
        i.value = e, _("oauth-result", { success: !1, error: e });
      }, 800);
    }
    function I() {
      y || (window.addEventListener("message", T), y = !0), F();
    }
    function b(t = !0) {
      w += 1, C(t), d = "", c = "", u.value = "";
    }
    function Y(t) {
      if (typeof t != "string" || !t) return "";
      try {
        const e = new URL(t, window.location.href);
        return e.protocol === "http:" || e.protocol === "https:" ? e.origin : "";
      } catch {
        return "";
      }
    }
    async function j() {
      b();
      const t = w;
      i.value = "", a.value = !0, s = window.open("about:blank", "oauth_github", "width=520,height=680,menubar=no,toolbar=no,location=no,status=no");
      try {
        const e = { name: z.value, scopes: q() };
        U.value && (e.component_id = U.value);
        const { data: n } = await K.post(`/api/v1/oauth/providers/${encodeURIComponent(B.value)}/init`, e);
        if (x || t !== w) return;
        if (!n?.success || !n.authorization_url)
          return b(), p(n?.error || "Could not start GitHub sign-in");
        const V = Y(n.redirect_uri), L = typeof n.state_token == "string" ? n.state_token : "";
        if (!V || !L)
          return b(), p("OAuth response did not include a valid callback identity");
        d = V, c = L, s && !s.closed ? (I(), s.location.href = n.authorization_url) : (s = null, u.value = n.authorization_url, a.value = !1);
      } catch (e) {
        if (x || t !== w) return;
        b(), p(e instanceof Error ? e.message : String(e));
      }
    }
    function J() {
      if (!u.value || !d || !c) return;
      a.value = !0;
      const t = window.open(u.value, "oauth_github", "width=520,height=680,menubar=no,toolbar=no,location=no,status=no");
      if (!t || t.closed)
        return E(t), a.value = !1, p("Popup blocked - allow popups and retry");
      C(!0), s = t, u.value = "", I();
    }
    async function M() {
      i.value = "";
      const t = S.value.trim();
      if (!t) return p("Personal access token is required");
      a.value = !0;
      try {
        const { data: e } = await K.post("/api/v1/connections", {
          impl_id: xe,
          name: z.value,
          private_context: { token: t },
          validate: !0
        });
        if (!e || e.success === !1) return p(e?.error || "Could not save GitHub connection");
        a.value = !1, _("connection-saved", { success: !0 });
      } catch (e) {
        p(e instanceof Error ? e.message : String(e));
      }
    }
    return W(() => {
      x = !0, b(), a.value = !1;
    }), (t, e) => (f(), m("div", se, [
      o("div", le, [
        o("button", {
          type: "button",
          role: "tab",
          "aria-selected": r.value === "oauth",
          class: N(["gh-tab", { on: r.value === "oauth" }]),
          disabled: a.value,
          onClick: e[0] || (e[0] = (n) => r.value = "oauth")
        }, "GitHub OAuth", 10, ie),
        o("button", {
          type: "button",
          role: "tab",
          "aria-selected": r.value === "pat",
          class: N(["gh-tab", { on: r.value === "pat" }]),
          disabled: a.value,
          onClick: e[1] || (e[1] = (n) => r.value = "pat")
        }, "Personal access token", 10, ue)
      ]),
      o("label", re, [
        e[8] || (e[8] = o("span", null, "Connection name", -1)),
        g(o("input", {
          "onUpdate:modelValue": e[2] || (e[2] = (n) => H.value = n),
          type: "text",
          placeholder: "GitHub",
          disabled: a.value
        }, null, 8, de), [
          [X, H.value]
        ])
      ]),
      r.value === "oauth" ? (f(), m("div", ce, [
        e[13] || (e[13] = o("p", { class: "gh-hint" }, "Authorize KickSide with a GitHub OAuth App. This is the preferred path for repository agents and automations.", -1)),
        o("div", pe, [
          o("label", ve, [
            g(o("input", {
              "onUpdate:modelValue": e[3] || (e[3] = (n) => h.value = n),
              type: "radio",
              value: "public_repo",
              disabled: a.value
            }, null, 8, he), [
              [R, h.value]
            ]),
            e[9] || (e[9] = o("span", null, [
              o("strong", null, "Public repositories"),
              o("em", null, "Use GitHub's public_repo scope.")
            ], -1))
          ]),
          o("label", be, [
            g(o("input", {
              "onUpdate:modelValue": e[4] || (e[4] = (n) => h.value = n),
              type: "radio",
              value: "repo",
              disabled: a.value
            }, null, 8, fe), [
              [R, h.value]
            ]),
            e[10] || (e[10] = o("span", null, [
              o("strong", null, "Private and public repositories"),
              o("em", null, "Use GitHub's broader repo scope.")
            ], -1))
          ])
        ]),
        o("label", me, [
          g(o("input", {
            "onUpdate:modelValue": e[5] || (e[5] = (n) => G.value = n),
            type: "checkbox",
            disabled: a.value
          }, null, 8, ge), [
            [Z, G.value]
          ]),
          e[11] || (e[11] = o("span", null, "Read organization membership when repository access depends on teams.", -1))
        ]),
        o("button", {
          class: "gh-primary",
          type: "button",
          disabled: a.value,
          onClick: j
        }, P(a.value ? "Connecting..." : "Sign in with GitHub"), 9, _e),
        u.value ? (f(), m("div", ke, [
          e[12] || (e[12] = o("span", null, "Your browser blocked the popup.", -1)),
          o("button", {
            type: "button",
            onClick: J
          }, "Open authorization")
        ])) : D("", !0)
      ])) : (f(), m("div", ye, [
        e[15] || (e[15] = o("p", { class: "gh-hint" }, "Use a fine-grained or classic GitHub token only when OAuth is unavailable. The token is stored in the connection private context.", -1)),
        o("label", we, [
          e[14] || (e[14] = o("span", null, "Personal access token", -1)),
          o("span", Ce, [
            g(o("input", {
              "onUpdate:modelValue": e[6] || (e[6] = (n) => S.value = n),
              type: v.value ? "text" : "password",
              autocomplete: "new-password",
              placeholder: "github_pat_...",
              disabled: a.value,
              onKeydown: ee(te(M, ["prevent"]), ["enter"])
            }, null, 40, Pe), [
              [oe, S.value]
            ]),
            o("button", {
              type: "button",
              class: "gh-reveal",
              disabled: a.value,
              "aria-label": v.value ? "Hide token" : "Show token",
              "aria-pressed": v.value,
              onClick: e[7] || (e[7] = (n) => v.value = !v.value)
            }, P(v.value ? "Hide" : "Show"), 9, He)
          ])
        ]),
        o("button", {
          class: "gh-primary",
          type: "button",
          disabled: a.value,
          onClick: M
        }, P(a.value ? "Saving..." : "Save token connection"), 9, Ge)
      ])),
      i.value ? (f(), m("p", Se, P(i.value), 1)) : D("", !0)
    ]));
  }
});
export {
  Ee as default
};
//# sourceMappingURL=Connect-D7QXlY35.js.map
