import { defineComponent as J, ref as p, computed as x, onMounted as re, openBlock as s, createElementBlock as i, createElementVNode as e, withDirectives as S, vModelText as U, createCommentVNode as k, Fragment as z, renderList as H, normalizeClass as O, toDisplayString as f, unref as D, createTextVNode as M, onBeforeUnmount as ie, createBlock as ue, withModifiers as de, vModelDynamic as G, vModelSelect as ce } from "vue";
import { api as B } from "@wippy-fe/proxy";
import { u as ve, a as pe } from "./wc-runtime-BSKB6yGs.js";
const me = {
  oauth: "OAuth",
  bearer: "Bearer",
  header: "API key",
  none: "Public"
};
function fe(g) {
  return me[g] || g;
}
function K(g, d, y) {
  if (y && g.regions?.length) {
    const m = g.regions.find((c) => c.id === y);
    if (m) return m.url;
  }
  return d === "oauth" && g.oauth_url ? g.oauth_url : g.url;
}
function he(g, d) {
  const y = (d.query || "").trim().toLowerCase(), m = (d.category || "").trim().toLowerCase(), c = (d.tag || "").trim().toLowerCase();
  return g.filter((o) => {
    if (m && m !== "all") {
      if (m === "recommended") {
        if (!o.recommended) return !1;
      } else if (o.category !== m)
        return !1;
    }
    return c && !o.tags.some((h) => h.toLowerCase() === c) ? !1 : y ? o.id.toLowerCase().includes(y) || o.name.toLowerCase().includes(y) || o.description.toLowerCase().includes(y) || o.category.toLowerCase().includes(y) || o.tags.some((h) => h.toLowerCase().includes(y)) : !0;
  });
}
function Q(g) {
  const d = g.trim().split(/\s+/).filter(Boolean);
  return d.length >= 2 ? (d[0][0] + d[1][0]).toUpperCase() : (d[0] || "?").slice(0, 2).toUpperCase();
}
async function ge() {
  const d = (await B.get("/api/v1/mcp-client/catalog"))?.data;
  if (!d?.success || !Array.isArray(d.servers))
    throw new Error(d?.error || "Could not load the MCP server catalog.");
  return {
    servers: d.servers,
    categories: Array.isArray(d.categories) ? d.categories : [],
    total: Number(d.total ?? d.servers.length)
  };
}
const ye = {
  class: "mcp server-catalog",
  "aria-label": "Remote MCP server catalog"
}, be = { class: "catalog-top" }, ke = { class: "search catalog-search" }, Ce = {
  class: "category-strip",
  role: "tablist",
  "aria-label": "Server categories"
}, _e = ["aria-selected", "onClick"], we = {
  key: 0,
  class: "server-grid",
  "aria-busy": "true",
  "aria-label": "Loading server catalog"
}, Pe = {
  key: 1,
  class: "feedback error",
  role: "alert"
}, Ae = { class: "error-actions" }, $e = {
  key: 2,
  class: "empty connection-empty"
}, Se = {
  key: 3,
  class: "server-grid"
}, Me = ["data-cat", "onClick"], Ee = { class: "server-card-head" }, Te = ["data-cat"], Le = { class: "server-title-wrap" }, Re = {
  key: 0,
  class: "verified-mark",
  title: "Verified official endpoint",
  "aria-label": "Verified"
}, Ue = { class: "server-badges" }, Ve = { class: "meta-pill" }, xe = {
  key: 0,
  class: "meta-pill subtle"
}, ze = ["title"], Ie = { class: "catalog-foot" }, qe = { class: "footnote" }, He = /* @__PURE__ */ J({
  __name: "CatalogPicker",
  props: {
    servers: {},
    categories: {}
  },
  emits: ["choose", "custom"],
  setup(g, { emit: d }) {
    const y = g, m = d;
    function c(b) {
      m("choose", b);
    }
    const o = p(y.servers ?? []), h = p(y.categories ?? []), _ = p(!y.servers), C = p(""), v = p(""), u = p("all"), L = x(() => [
      { id: "all", label: "All" },
      { id: "recommended", label: "Recommended" },
      ...h.value
    ]), E = x(
      () => he(o.value, {
        query: v.value,
        category: u.value
      })
    );
    async function w() {
      if (y.servers) {
        o.value = y.servers, h.value = y.categories ?? [], _.value = !1, C.value = "";
        return;
      }
      _.value = !0, C.value = "";
      try {
        const b = await ge();
        o.value = b.servers, h.value = b.categories;
      } catch (b) {
        C.value = b instanceof Error ? b.message : String(b);
      } finally {
        _.value = !1;
      }
    }
    return re(() => {
      w();
    }), (b, l) => (s(), i("div", ye, [
      e("div", be, [
        l[6] || (l[6] = e("div", null, [
          e("div", { class: "section-title" }, "Choose a remote MCP server"),
          e("small", { class: "catalog-sub" }, "Curated Streamable HTTP endpoints with verified authentication, or add any custom server.")
        ], -1)),
        e("button", {
          type: "button",
          class: "custom-link",
          onClick: l[0] || (l[0] = (r) => m("custom"))
        }, "Custom server")
      ]),
      e("div", ke, [
        l[7] || (l[7] = e("span", { "aria-hidden": "true" }, "⌕", -1)),
        S(e("input", {
          "onUpdate:modelValue": l[1] || (l[1] = (r) => v.value = r),
          type: "search",
          autocomplete: "off",
          placeholder: "Search servers, categories, or tags…",
          "aria-label": "Search MCP server catalog"
        }, null, 512), [
          [U, v.value]
        ]),
        v.value ? (s(), i("button", {
          key: 0,
          type: "button",
          class: "clear-search",
          "aria-label": "Clear search",
          onClick: l[2] || (l[2] = (r) => v.value = "")
        }, "×")) : k("", !0)
      ]),
      e("div", Ce, [
        (s(!0), i(z, null, H(L.value, (r) => (s(), i("button", {
          key: r.id,
          type: "button",
          role: "tab",
          class: O(["cat-pill", { active: u.value === r.id }]),
          "aria-selected": u.value === r.id,
          onClick: (A) => u.value = r.id
        }, f(r.label), 11, _e))), 128))
      ]),
      _.value ? (s(), i("div", we, [
        (s(), i(z, null, H(6, (r) => e("div", {
          key: r,
          class: "server-card skeleton-card"
        })), 64))
      ])) : C.value ? (s(), i("div", Pe, [
        l[9] || (l[9] = e("span", null, "!", -1)),
        e("div", null, [
          l[8] || (l[8] = e("strong", null, "Catalog unavailable", -1)),
          e("small", null, f(C.value), 1),
          e("div", Ae, [
            e("button", {
              type: "button",
              class: "inline-btn",
              onClick: w
            }, "Retry"),
            e("button", {
              type: "button",
              class: "inline-btn",
              onClick: l[3] || (l[3] = (r) => m("custom"))
            }, "Connect custom server")
          ])
        ])
      ])) : E.value.length === 0 ? (s(), i("div", $e, [
        l[10] || (l[10] = e("strong", null, "No matching servers", -1)),
        l[11] || (l[11] = e("small", null, "Try another search or category, or connect any Streamable HTTP endpoint manually.", -1)),
        e("button", {
          type: "button",
          class: "custom-link",
          onClick: l[4] || (l[4] = (r) => m("custom"))
        }, "Add custom MCP server")
      ])) : (s(), i("div", Se, [
        (s(!0), i(z, null, H(E.value, (r) => (s(), i("button", {
          key: r.id,
          type: "button",
          class: "server-card",
          "data-cat": r.category,
          onClick: (A) => c(r)
        }, [
          e("div", Ee, [
            e("span", {
              class: "server-avatar",
              "data-cat": r.category,
              "aria-hidden": "true"
            }, f(D(Q)(r.name)), 9, Te),
            e("span", Le, [
              e("strong", null, [
                M(f(r.name) + " ", 1),
                r.verified ? (s(), i("span", Re, "✓")) : k("", !0)
              ]),
              e("span", Ue, [
                e("span", Ve, f(D(fe)(r.auth_type)), 1),
                r.regions?.length ? (s(), i("span", xe, f(r.regions.map((A) => A.id.toUpperCase()).join(" / ")), 1)) : k("", !0)
              ])
            ])
          ]),
          e("small", {
            class: "server-desc",
            title: r.description
          }, f(r.description), 9, ze)
        ], 8, Me))), 128))
      ])),
      e("div", Ie, [
        e("small", qe, f(E.value.length) + " of " + f(o.value.length) + " servers", 1),
        e("button", {
          type: "button",
          class: "secondary-btn",
          onClick: l[5] || (l[5] = (r) => m("custom"))
        }, "Connect a custom MCP server →")
      ])
    ]));
  }
});
function Be() {
  let g = () => {
  };
  async function d(y) {
    g();
    const m = window.open("about:blank", "_blank", "width=540,height=720");
    if (!m) throw new Error("Allow popups for KickSide and try signing in again.");
    let c = !1, o = () => {
    }, h, _;
    function C() {
      c = !0, h && window.removeEventListener("message", h), _ && clearInterval(_), m?.close();
    }
    g = () => {
      C(), o(new Error("Authorization cancelled."));
    };
    try {
      const { data: v } = await B.post("/api/v1/oauth/providers/mcp_remote/init", y);
      if (c) throw new Error("Authorization cancelled.");
      if (!v?.success || !v.authorization_url || !v.state_token || !v.redirect_uri)
        throw new Error(v?.error || "The server could not start OAuth authorization.");
      const u = new URL(v.redirect_uri), L = new URL(v.authorization_url);
      if (!["https:", "http:"].includes(u.protocol) || !["https:", "http:"].includes(L.protocol))
        throw new Error("Invalid OAuth authorization response.");
      await new Promise((E, w) => {
        o = w, h = (l) => {
          l.source !== m || l.origin !== u.origin || l.data?.type !== "oauth_result" || l.data?.state_token !== v.state_token || (l.data.success === !0 ? E() : w(new Error(l.data.error || "Authorization was declined.")));
        }, window.addEventListener("message", h);
        const b = Date.now() + 3e5;
        _ = setInterval(() => {
          m.closed ? w(new Error("Authorization window closed before completion.")) : Date.now() > b && w(new Error("Authorization timed out. Try signing in again."));
        }, 500), m.location.href = L.href;
      });
    } finally {
      C();
    }
  }
  return { start: d, cancel: () => g() };
}
const Oe = {
  key: 0,
  class: "preset-nav"
}, Ne = ["disabled"], Ke = ["href"], De = {
  key: 1,
  class: "preset-banner"
}, Xe = ["data-cat"], Fe = { class: "preset-copy" }, je = {
  key: 0,
  class: "verified-mark",
  title: "Verified official endpoint"
}, Ge = {
  class: "section",
  "aria-labelledby": "mcp-server-heading"
}, Je = { class: "field" }, Qe = {
  key: 0,
  class: "field"
}, We = {
  class: "region-strip",
  role: "radiogroup",
  "aria-label": "Server region"
}, Ye = ["aria-checked", "onClick"], Ze = { class: "field" }, et = ["readonly"], tt = {
  class: "section",
  "aria-labelledby": "mcp-auth-heading"
}, at = {
  class: "auth-grid",
  role: "radiogroup",
  "aria-label": "Authentication method"
}, ot = ["disabled", "aria-checked", "onClick"], lt = {
  key: 0,
  class: "footnote"
}, nt = {
  key: 1,
  class: "field secret-field"
}, st = { class: "secret-wrap" }, rt = ["type"], it = ["aria-label", "aria-pressed"], ut = {
  key: 2,
  class: "header-pair"
}, dt = { class: "field" }, ct = { class: "field secret-field" }, vt = { class: "secret-wrap" }, pt = ["type"], mt = ["aria-label", "aria-pressed"], ft = { class: "advanced-box" }, ht = ["aria-expanded"], gt = { class: "advanced-toggle-label" }, yt = {
  key: 0,
  class: "adv-badge"
}, bt = { class: "field" }, kt = { class: "field" }, Ct = { class: "field" }, _t = { class: "field" }, wt = { class: "field" }, Pt = {
  key: 2,
  class: "feedback error",
  role: "alert"
}, At = {
  key: 3,
  class: "feedback success",
  role: "status"
}, $t = ["disabled"], St = {
  key: 0,
  class: "spinner"
}, Lt = /* @__PURE__ */ J({
  __name: "Connect",
  setup(g) {
    const d = [
      ["oauth", "Sign in with OAuth", "Authorize your account"],
      ["none", "No authentication", "Public or network-protected"],
      ["bearer", "Access token", "Paste an existing bearer token"],
      ["header", "API key", "Custom request header"]
    ], y = ve(), m = pe(), c = x(() => y.value.componentId || ""), o = p(null), h = p(""), _ = p(c.value ? "form" : "catalog"), C = p("Remote MCP"), v = p(""), u = p("oauth"), L = p(""), E = p(""), w = p("none"), b = p(""), l = Be();
    ie(() => l.cancel());
    const r = p(""), A = p("X-API-Key"), I = p(""), R = p("2025-11-25"), P = p(!1), q = p(!1), X = `mcp-adv-${Math.random().toString(36).slice(2, 9)}`, V = p(!1), T = p(""), $ = p(null), F = x(() => {
      let n = 0;
      u.value === "oauth" && (L.value.trim() && (n += 1), E.value && (n += 1), w.value !== "none" && (n += 1), b.value.trim() && (n += 1));
      const t = o.value?.protocol_version || "2025-11-25";
      return R.value.trim() && R.value.trim() !== t && (n += 1), n;
    }), W = x(() => {
      if (!o.value) return d;
      const n = new Set(o.value.supported_auth);
      return d.filter(([t]) => n.has(t));
    }), N = x(() => !!o.value && !c.value), Y = x(
      () => V.value ? "Connecting…" : u.value === "oauth" ? c.value ? "Sign in again" : "Sign in with OAuth" : c.value ? "Verify and reconnect" : "Verify and connect"
    );
    function Z(n) {
      o.value = n, h.value = n.regions?.[0]?.id || "", C.value = n.name, u.value = n.auth_type, A.value = n.header_name || "X-API-Key", R.value = n.protocol_version || "2025-11-25", v.value = K(n, n.auth_type, h.value), T.value = "", $.value = null, _.value = "form";
    }
    function ee() {
      o.value = null, h.value = "", C.value = "Remote MCP", v.value = "", u.value = "oauth", A.value = "X-API-Key", R.value = "2025-11-25", T.value = "", $.value = null, _.value = "form";
    }
    function te() {
      o.value = null, h.value = "", T.value = "", $.value = null, _.value = "catalog";
    }
    function ae(n) {
      h.value = n, o.value && (v.value = K(o.value, u.value, n)), $.value = null;
    }
    function oe(n) {
      u.value = n, o.value && (v.value = K(o.value, n, h.value)), T.value = "", $.value = null;
    }
    function le() {
      if (!v.value.trim()) return "Enter the MCP server endpoint.";
      try {
        const n = new URL(v.value.trim());
        if (!["http:", "https:"].includes(n.protocol)) return "The endpoint must use HTTP or HTTPS.";
      } catch {
        return "Enter a valid MCP endpoint URL.";
      }
      return u.value === "bearer" && !r.value.trim() ? "Enter the access token." : u.value === "header" && (!A.value.trim() || !I.value.trim()) ? "Enter both the API-key header and value." : "";
    }
    function j() {
      return {
        auth_type: u.value,
        endpoint_url: v.value.trim(),
        bearer_token: u.value === "bearer" ? r.value.trim() : "",
        header_name: u.value === "header" ? A.value.trim() : "",
        header_value: u.value === "header" ? I.value.trim() : "",
        protocol_version: R.value.trim() || "2025-11-25"
      };
    }
    async function ne() {
      if (T.value = le(), $.value = null, !T.value) {
        V.value = !0;
        try {
          if (u.value === "oauth") {
            await l.start({
              name: C.value.trim() || "Remote MCP",
              scopes: b.value.trim() ? b.value.trim().split(/\s+/) : [],
              ...c.value ? { component_id: c.value } : {},
              provider_options: {
                endpoint_url: v.value.trim(),
                protocol_version: R.value.trim(),
                client_id: L.value.trim(),
                client_secret: E.value,
                token_endpoint_auth_method: w.value
              }
            }), m("connection-saved", { success: !0, ...c.value ? { component_id: c.value } : {} });
            return;
          }
          const n = C.value.trim() || "Remote MCP";
          let t;
          c.value ? t = await B.put(`/api/v1/mcp-client/connections/${encodeURIComponent(c.value)}`, {
            name: n,
            private_context: j()
          }) : o.value ? t = await B.post(`/api/v1/mcp-client/catalog/${encodeURIComponent(o.value.id)}/connect`, {
            name: n,
            auth_type: u.value,
            region: h.value || void 0,
            bearer_token: u.value === "bearer" ? r.value.trim() : void 0,
            header_name: u.value === "header" ? A.value.trim() : void 0,
            header_value: u.value === "header" ? I.value.trim() : void 0,
            validate: !0
          }) : t = await B.post("/api/v1/connections", {
            impl_id: "kickside.mcp_client:remote_connection",
            name: n,
            private_context: j(),
            validate: !0
          });
          const a = t.data;
          if (!a?.success) throw new Error(a?.error || "The server could not be verified.");
          $.value = { toolCount: Number(a.tool_count ?? 0) }, m("connection-saved", { success: !0, component_id: a.component_id || c.value });
        } catch (n) {
          T.value = n instanceof Error ? n.message : String(n), m("connection-saved", { success: !1, error: T.value });
        } finally {
          V.value = !1;
        }
      }
    }
    return (n, t) => _.value === "catalog" && !c.value ? (s(), ue(He, {
      key: 0,
      onChoose: Z,
      onCustom: ee
    })) : (s(), i("form", {
      key: 1,
      class: "mcp connect",
      "aria-label": "Remote MCP connection",
      onSubmit: de(ne, ["prevent"])
    }, [
      c.value ? k("", !0) : (s(), i("div", Oe, [
        e("button", {
          type: "button",
          class: "back-btn",
          disabled: V.value,
          onClick: te
        }, "← Server catalog", 8, Ne),
        o.value?.docs_url ? (s(), i("a", {
          key: 0,
          class: "docs-link",
          href: o.value.docs_url,
          target: "_blank",
          rel: "noopener noreferrer"
        }, "Setup docs ↗", 8, Ke)) : k("", !0)
      ])),
      o.value && !c.value ? (s(), i("div", De, [
        e("span", {
          class: "server-avatar",
          "data-cat": o.value.category,
          "aria-hidden": "true"
        }, f(D(Q)(o.value.name)), 9, Xe),
        e("span", Fe, [
          e("strong", null, [
            M(f(o.value.name) + " ", 1),
            o.value.verified ? (s(), i("span", je, "✓")) : k("", !0)
          ]),
          e("small", null, f(o.value.description), 1)
        ])
      ])) : k("", !0),
      e("section", Ge, [
        t[17] || (t[17] = e("div", {
          id: "mcp-server-heading",
          class: "section-title"
        }, "Server details", -1)),
        e("label", Je, [
          t[14] || (t[14] = e("span", null, "Connection name", -1)),
          S(e("input", {
            "onUpdate:modelValue": t[0] || (t[0] = (a) => C.value = a),
            autocomplete: "off",
            placeholder: "Engineering tools"
          }, null, 512), [
            [U, C.value]
          ])
        ]),
        o.value?.regions?.length && !c.value ? (s(), i("div", Qe, [
          t[15] || (t[15] = e("span", null, "Region", -1)),
          e("div", We, [
            (s(!0), i(z, null, H(o.value.regions, (a) => (s(), i("button", {
              key: a.id,
              type: "button",
              class: O(["cat-pill", { active: h.value === a.id }]),
              role: "radio",
              "aria-checked": h.value === a.id,
              onClick: (se) => ae(a.id)
            }, f(a.label), 11, Ye))), 128))
          ])
        ])) : k("", !0),
        e("label", Ze, [
          e("span", null, [
            t[16] || (t[16] = M("Streamable HTTP endpoint ", -1)),
            e("em", null, f(N.value ? "Curated" : "Required"), 1)
          ]),
          S(e("input", {
            "onUpdate:modelValue": t[1] || (t[1] = (a) => v.value = a),
            readonly: N.value,
            type: "url",
            inputmode: "url",
            autocomplete: "url",
            placeholder: "https://mcp.example.com/mcp",
            onInput: t[2] || (t[2] = (a) => $.value = null)
          }, null, 40, et), [
            [U, v.value]
          ]),
          e("small", null, f(N.value ? "Pinned to the verified official endpoint." : "The exact MCP endpoint, not the provider homepage."), 1)
        ])
      ]),
      e("section", tt, [
        t[23] || (t[23] = e("div", {
          id: "mcp-auth-heading",
          class: "section-title"
        }, "Authentication", -1)),
        e("div", at, [
          (s(!0), i(z, null, H(W.value, (a) => (s(), i("button", {
            key: a[0],
            type: "button",
            disabled: V.value,
            class: O(["auth-card", { active: u.value === a[0] }]),
            role: "radio",
            "aria-checked": u.value === a[0],
            onClick: (se) => oe(a[0])
          }, [
            t[18] || (t[18] = e("span", { class: "radio-dot" }, null, -1)),
            e("strong", null, f(a[1]), 1),
            e("small", null, f(a[2]), 1)
          ], 10, ot))), 128))
        ]),
        u.value === "oauth" ? (s(), i("p", lt, "Sign in on the server’s authorization page and choose the access to grant. KickSide renews the connection automatically when supported.")) : k("", !0),
        u.value === "bearer" ? (s(), i("label", nt, [
          t[19] || (t[19] = e("span", null, [
            M("Access token "),
            e("em", null, "Required")
          ], -1)),
          e("span", st, [
            S(e("input", {
              "onUpdate:modelValue": t[3] || (t[3] = (a) => r.value = a),
              type: P.value ? "text" : "password",
              autocomplete: "new-password",
              placeholder: "Paste a token issued for this MCP server"
            }, null, 8, rt), [
              [G, r.value]
            ]),
            e("button", {
              type: "button",
              class: "reveal",
              "aria-label": P.value ? "Hide token" : "Show token",
              "aria-pressed": P.value,
              onClick: t[4] || (t[4] = (a) => P.value = !P.value)
            }, f(P.value ? "Hide" : "Show"), 9, it)
          ]),
          t[20] || (t[20] = e("small", null, [
            M("Sent as "),
            e("code", null, "Authorization: Bearer"),
            M(" on every MCP request.")
          ], -1))
        ])) : k("", !0),
        u.value === "header" ? (s(), i("div", ut, [
          e("label", dt, [
            t[21] || (t[21] = e("span", null, [
              M("Header name "),
              e("em", null, "Required")
            ], -1)),
            S(e("input", {
              "onUpdate:modelValue": t[5] || (t[5] = (a) => A.value = a),
              autocomplete: "off",
              placeholder: "X-API-Key"
            }, null, 512), [
              [U, A.value]
            ])
          ]),
          e("label", ct, [
            t[22] || (t[22] = e("span", null, [
              M("Header value "),
              e("em", null, "Required")
            ], -1)),
            e("span", vt, [
              S(e("input", {
                "onUpdate:modelValue": t[6] || (t[6] = (a) => I.value = a),
                type: P.value ? "text" : "password",
                autocomplete: "new-password"
              }, null, 8, pt), [
                [G, I.value]
              ]),
              e("button", {
                type: "button",
                class: "reveal",
                "aria-label": P.value ? "Hide header value" : "Show header value",
                "aria-pressed": P.value,
                onClick: t[7] || (t[7] = (a) => P.value = !P.value)
              }, f(P.value ? "Hide" : "Show"), 9, mt)
            ])
          ])
        ])) : k("", !0),
        t[24] || (t[24] = e("p", { class: "security-note" }, [
          e("span", { "aria-hidden": "true" }, "◆"),
          M(" Credentials stay on the server and never enter agent prompts.")
        ], -1))
      ]),
      e("div", ft, [
        e("button", {
          type: "button",
          class: "advanced-toggle",
          "aria-expanded": q.value,
          "aria-controls": X,
          onClick: t[8] || (t[8] = (a) => q.value = !q.value)
        }, [
          e("span", gt, [
            t[25] || (t[25] = M(" Advanced protocol settings ", -1)),
            F.value ? (s(), i("span", yt, f(F.value) + " customized", 1)) : k("", !0)
          ]),
          (s(), i("svg", {
            class: O(["adv-chevron", { open: q.value }]),
            viewBox: "0 0 16 16",
            fill: "none",
            stroke: "currentColor",
            "stroke-width": "1.8",
            "stroke-linecap": "round",
            "stroke-linejoin": "round",
            "aria-hidden": "true"
          }, [...t[26] || (t[26] = [
            e("path", { d: "M4 6l4 4 4-4" }, null, -1)
          ])], 2))
        ], 8, ht),
        q.value ? (s(), i("section", {
          key: 0,
          id: X,
          class: "advanced"
        }, [
          u.value === "oauth" ? (s(), i(z, { key: 0 }, [
            e("label", bt, [
              t[27] || (t[27] = e("span", null, "OAuth client id", -1)),
              S(e("input", {
                "onUpdate:modelValue": t[9] || (t[9] = (a) => L.value = a),
                autocomplete: "off"
              }, null, 512), [
                [U, L.value]
              ]),
              t[28] || (t[28] = e("small", null, "Leave blank for automatic client registration. Some services require a registered client.", -1))
            ]),
            e("label", kt, [
              t[29] || (t[29] = e("span", null, "OAuth client secret", -1)),
              S(e("input", {
                "onUpdate:modelValue": t[10] || (t[10] = (a) => E.value = a),
                type: "password",
                autocomplete: "new-password"
              }, null, 512), [
                [U, E.value]
              ])
            ]),
            e("label", Ct, [
              t[31] || (t[31] = e("span", null, "Client authentication", -1)),
              S(e("select", {
                "onUpdate:modelValue": t[11] || (t[11] = (a) => w.value = a)
              }, [...t[30] || (t[30] = [
                e("option", { value: "none" }, "Public client (PKCE)", -1),
                e("option", { value: "client_secret_post" }, "Client secret in request body", -1),
                e("option", { value: "client_secret_basic" }, "Client secret with HTTP Basic", -1)
              ])], 512), [
                [ce, w.value]
              ])
            ]),
            e("label", _t, [
              t[32] || (t[32] = e("span", null, "Requested scopes", -1)),
              S(e("input", {
                "onUpdate:modelValue": t[12] || (t[12] = (a) => b.value = a),
                autocomplete: "off"
              }, null, 512), [
                [U, b.value]
              ]),
              t[33] || (t[33] = e("small", null, "Space-separated permissions. Leave blank to use the server’s requested permissions.", -1))
            ])
          ], 64)) : k("", !0),
          e("label", wt, [
            t[34] || (t[34] = e("span", null, "MCP protocol version", -1)),
            S(e("input", {
              "onUpdate:modelValue": t[13] || (t[13] = (a) => R.value = a),
              autocomplete: "off"
            }, null, 512), [
              [U, R.value]
            ]),
            t[35] || (t[35] = e("small", null, "The server may negotiate another supported version during initialization.", -1))
          ])
        ])) : k("", !0)
      ]),
      T.value ? (s(), i("div", Pt, [
        t[37] || (t[37] = e("span", null, "!", -1)),
        e("div", null, [
          t[36] || (t[36] = e("strong", null, "Connection failed", -1)),
          e("small", null, f(T.value), 1)
        ])
      ])) : k("", !0),
      $.value ? (s(), i("div", At, [
        t[39] || (t[39] = e("span", null, "✓", -1)),
        e("div", null, [
          t[38] || (t[38] = e("strong", null, "Connection verified", -1)),
          e("small", null, f($.value.toolCount ? `${$.value.toolCount} tools discovered and ready.` : "The MCP handshake completed successfully."), 1)
        ])
      ])) : k("", !0),
      t[40] || (t[40] = e("p", { class: "footnote" }, "A worker starts only while this connection is in use.", -1)),
      e("button", {
        class: "primary",
        type: "submit",
        disabled: V.value
      }, [
        V.value ? (s(), i("span", St)) : k("", !0),
        M(f(Y.value), 1)
      ], 8, $t)
    ], 32));
  }
});
export {
  Lt as default
};
