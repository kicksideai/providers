import { defineComponent as Q, ref as p, computed as z, onMounted as re, openBlock as s, createElementBlock as i, createElementVNode as e, withDirectives as S, vModelText as U, createCommentVNode as k, Fragment as x, renderList as H, normalizeClass as K, toDisplayString as m, unref as D, createTextVNode as M, onBeforeUnmount as ie, createBlock as ue, withModifiers as de, vModelDynamic as J, vModelSelect as ce } from "vue";
import { api as O } from "@wippy-fe/proxy";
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
function N(g, d, y) {
  if (y && g.regions?.length) {
    const f = g.regions.find((c) => c.id === y);
    if (f) return f.url;
  }
  return d === "oauth" && g.oauth_url ? g.oauth_url : g.url;
}
function he(g, d) {
  const y = (d.query || "").trim().toLowerCase(), f = (d.category || "").trim().toLowerCase(), c = (d.tag || "").trim().toLowerCase();
  return g.filter((o) => {
    if (f && f !== "all") {
      if (f === "recommended") {
        if (!o.recommended) return !1;
      } else if (o.category !== f)
        return !1;
    }
    return c && !o.tags.some((h) => h.toLowerCase() === c) ? !1 : y ? o.id.toLowerCase().includes(y) || o.name.toLowerCase().includes(y) || o.description.toLowerCase().includes(y) || o.category.toLowerCase().includes(y) || o.tags.some((h) => h.toLowerCase().includes(y)) : !0;
  });
}
function W(g) {
  const d = g.trim().split(/\s+/).filter(Boolean);
  return d.length >= 2 ? (d[0][0] + d[1][0]).toUpperCase() : (d[0] || "?").slice(0, 2).toUpperCase();
}
async function ge() {
  const d = (await O.get("/api/v1/mcp-client/catalog"))?.data;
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
}, be = { class: "catalog-top" }, ke = { class: "search catalog-search" }, _e = {
  class: "category-strip",
  role: "tablist",
  "aria-label": "Server categories"
}, Ce = ["aria-selected", "onClick"], we = {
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
}, Ue = { class: "server-badges" }, Ve = { class: "meta-pill" }, ze = {
  key: 0,
  class: "meta-pill subtle"
}, xe = { class: "server-desc" }, Ie = { class: "catalog-foot" }, qe = { class: "footnote" }, He = /* @__PURE__ */ Q({
  __name: "CatalogPicker",
  props: {
    servers: {},
    categories: {}
  },
  emits: ["choose", "custom"],
  setup(g, { emit: d }) {
    const y = g, f = d;
    function c(b) {
      f("choose", b);
    }
    const o = p(y.servers ?? []), h = p(y.categories ?? []), C = p(!y.servers), _ = p(""), v = p(""), u = p("all"), L = z(() => [
      { id: "all", label: "All" },
      { id: "recommended", label: "Recommended" },
      ...h.value
    ]), E = z(
      () => he(o.value, {
        query: v.value,
        category: u.value
      })
    );
    async function w() {
      if (y.servers) {
        o.value = y.servers, h.value = y.categories ?? [], C.value = !1, _.value = "";
        return;
      }
      C.value = !0, _.value = "";
      try {
        const b = await ge();
        o.value = b.servers, h.value = b.categories;
      } catch (b) {
        _.value = b instanceof Error ? b.message : String(b);
      } finally {
        C.value = !1;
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
          onClick: l[0] || (l[0] = (r) => f("custom"))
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
      e("div", _e, [
        (s(!0), i(x, null, H(L.value, (r) => (s(), i("button", {
          key: r.id,
          type: "button",
          role: "tab",
          class: K(["cat-pill", { active: u.value === r.id }]),
          "aria-selected": u.value === r.id,
          onClick: (A) => u.value = r.id
        }, m(r.label), 11, Ce))), 128))
      ]),
      C.value ? (s(), i("div", we, [
        (s(), i(x, null, H(6, (r) => e("div", {
          key: r,
          class: "server-card skeleton-card"
        })), 64))
      ])) : _.value ? (s(), i("div", Pe, [
        l[9] || (l[9] = e("span", null, "!", -1)),
        e("div", null, [
          l[8] || (l[8] = e("strong", null, "Catalog unavailable", -1)),
          e("small", null, m(_.value), 1),
          e("div", Ae, [
            e("button", {
              type: "button",
              class: "inline-btn",
              onClick: w
            }, "Retry"),
            e("button", {
              type: "button",
              class: "inline-btn",
              onClick: l[3] || (l[3] = (r) => f("custom"))
            }, "Connect custom server")
          ])
        ])
      ])) : E.value.length === 0 ? (s(), i("div", $e, [
        l[10] || (l[10] = e("strong", null, "No matching servers", -1)),
        l[11] || (l[11] = e("small", null, "Try another search or category, or connect any Streamable HTTP endpoint manually.", -1)),
        e("button", {
          type: "button",
          class: "custom-link",
          onClick: l[4] || (l[4] = (r) => f("custom"))
        }, "Add custom MCP server")
      ])) : (s(), i("div", Se, [
        (s(!0), i(x, null, H(E.value, (r) => (s(), i("button", {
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
            }, m(D(W)(r.name)), 9, Te),
            e("span", Le, [
              e("strong", null, [
                M(m(r.name) + " ", 1),
                r.verified ? (s(), i("span", Re, "✓")) : k("", !0)
              ]),
              e("span", Ue, [
                e("span", Ve, m(D(fe)(r.auth_type)), 1),
                r.regions?.length ? (s(), i("span", ze, m(r.regions.map((A) => A.id.toUpperCase()).join(" / ")), 1)) : k("", !0)
              ])
            ])
          ]),
          e("small", xe, m(r.description), 1)
        ], 8, Me))), 128))
      ])),
      e("div", Ie, [
        e("small", qe, m(E.value.length) + " of " + m(o.value.length) + " servers", 1),
        e("button", {
          type: "button",
          class: "secondary-btn",
          onClick: l[5] || (l[5] = (r) => f("custom"))
        }, "Connect a custom MCP server →")
      ])
    ]));
  }
});
function Oe() {
  let g = () => {
  };
  async function d(y) {
    g();
    const f = window.open("about:blank", "_blank", "width=540,height=720");
    if (!f) throw new Error("Allow popups for KickSide and try signing in again.");
    let c = !1, o = () => {
    }, h, C;
    function _() {
      c = !0, h && window.removeEventListener("message", h), C && clearInterval(C), f?.close();
    }
    g = () => {
      _(), o(new Error("Authorization cancelled."));
    };
    try {
      const { data: v } = await O.post("/api/v1/oauth/providers/mcp_remote/init", y);
      if (c) throw new Error("Authorization cancelled.");
      if (!v?.success || !v.authorization_url || !v.state_token || !v.redirect_uri)
        throw new Error(v?.error || "The server could not start OAuth authorization.");
      const u = new URL(v.redirect_uri), L = new URL(v.authorization_url);
      if (!["https:", "http:"].includes(u.protocol) || !["https:", "http:"].includes(L.protocol))
        throw new Error("Invalid OAuth authorization response.");
      await new Promise((E, w) => {
        o = w, h = (l) => {
          l.source !== f || l.origin !== u.origin || l.data?.type !== "oauth_result" || l.data?.state_token !== v.state_token || (l.data.success === !0 ? E() : w(new Error(l.data.error || "Authorization was declined.")));
        }, window.addEventListener("message", h);
        const b = Date.now() + 3e5;
        C = setInterval(() => {
          f.closed ? w(new Error("Authorization window closed before completion.")) : Date.now() > b && w(new Error("Authorization timed out. Try signing in again."));
        }, 500), f.location.href = L.href;
      });
    } finally {
      _();
    }
  }
  return { start: d, cancel: () => g() };
}
const Be = {
  key: 0,
  class: "preset-nav"
}, Ne = ["disabled"], Ke = ["href"], De = {
  key: 1,
  class: "preset-banner"
}, Xe = ["data-cat"], Fe = { class: "preset-copy" }, Ge = {
  key: 0,
  class: "verified-mark",
  title: "Verified official endpoint"
}, Je = {
  class: "section",
  "aria-labelledby": "mcp-server-heading"
}, Qe = { class: "field" }, We = {
  key: 0,
  class: "field"
}, Ye = {
  class: "region-strip",
  role: "radiogroup",
  "aria-label": "Server region"
}, Ze = ["aria-checked", "onClick"], je = { class: "field" }, et = ["readonly"], tt = {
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
}, dt = { class: "field" }, ct = { class: "field secret-field" }, vt = { class: "secret-wrap" }, pt = ["type"], mt = ["aria-label", "aria-pressed"], ft = ["aria-expanded"], ht = { class: "advanced-toggle-label" }, gt = {
  key: 0,
  class: "adv-badge"
}, yt = { class: "field" }, bt = { class: "field" }, kt = { class: "field" }, _t = { class: "field" }, Ct = { class: "field" }, wt = {
  key: 3,
  class: "feedback error",
  role: "alert"
}, Pt = {
  key: 4,
  class: "feedback success",
  role: "status"
}, At = ["disabled"], $t = {
  key: 0,
  class: "spinner"
}, Tt = /* @__PURE__ */ Q({
  __name: "Connect",
  setup(g) {
    const d = [
      ["oauth", "Sign in with OAuth", "Authorize your account"],
      ["none", "No authentication", "Public or network-protected"],
      ["bearer", "Access token", "Paste an existing bearer token"],
      ["header", "API key", "Custom request header"]
    ], y = ve(), f = pe(), c = z(() => y.value.componentId || ""), o = p(null), h = p(""), C = p(c.value ? "form" : "catalog"), _ = p("Remote MCP"), v = p(""), u = p("oauth"), L = p(""), E = p(""), w = p("none"), b = p(""), l = Oe();
    ie(() => l.cancel());
    const r = p(""), A = p("X-API-Key"), I = p(""), R = p("2025-11-25"), P = p(!1), q = p(!1), X = `mcp-adv-${Math.random().toString(36).slice(2, 9)}`, V = p(!1), T = p(""), $ = p(null), F = z(() => {
      let n = 0;
      u.value === "oauth" && (L.value.trim() && (n += 1), E.value && (n += 1), w.value !== "none" && (n += 1), b.value.trim() && (n += 1));
      const t = o.value?.protocol_version || "2025-11-25";
      return R.value.trim() && R.value.trim() !== t && (n += 1), n;
    }), Y = z(() => {
      if (!o.value) return d;
      const n = new Set(o.value.supported_auth);
      return d.filter(([t]) => n.has(t));
    }), B = z(() => !!o.value && !c.value), Z = z(
      () => V.value ? "Connecting…" : u.value === "oauth" ? c.value ? "Sign in again" : "Sign in with OAuth" : c.value ? "Verify and reconnect" : "Verify and connect"
    );
    function j(n) {
      o.value = n, h.value = n.regions?.[0]?.id || "", _.value = n.name, u.value = n.auth_type, A.value = n.header_name || "X-API-Key", R.value = n.protocol_version || "2025-11-25", v.value = N(n, n.auth_type, h.value), T.value = "", $.value = null, C.value = "form";
    }
    function ee() {
      o.value = null, h.value = "", _.value = "Remote MCP", v.value = "", u.value = "oauth", A.value = "X-API-Key", R.value = "2025-11-25", T.value = "", $.value = null, C.value = "form";
    }
    function te() {
      o.value = null, h.value = "", T.value = "", $.value = null, C.value = "catalog";
    }
    function ae(n) {
      h.value = n, o.value && (v.value = N(o.value, u.value, n)), $.value = null;
    }
    function oe(n) {
      u.value = n, o.value && (v.value = N(o.value, n, h.value)), T.value = "", $.value = null;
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
    function G() {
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
              name: _.value.trim() || "Remote MCP",
              scopes: b.value.trim() ? b.value.trim().split(/\s+/) : [],
              ...c.value ? { component_id: c.value } : {},
              provider_options: {
                endpoint_url: v.value.trim(),
                protocol_version: R.value.trim(),
                client_id: L.value.trim(),
                client_secret: E.value,
                token_endpoint_auth_method: w.value
              }
            }), f("connection-saved", { success: !0, ...c.value ? { component_id: c.value } : {} });
            return;
          }
          const n = _.value.trim() || "Remote MCP";
          let t;
          c.value ? t = await O.put(`/api/v1/mcp-client/connections/${encodeURIComponent(c.value)}`, {
            name: n,
            private_context: G()
          }) : o.value ? t = await O.post(`/api/v1/mcp-client/catalog/${encodeURIComponent(o.value.id)}/connect`, {
            name: n,
            auth_type: u.value,
            region: h.value || void 0,
            bearer_token: u.value === "bearer" ? r.value.trim() : void 0,
            header_name: u.value === "header" ? A.value.trim() : void 0,
            header_value: u.value === "header" ? I.value.trim() : void 0,
            validate: !0
          }) : t = await O.post("/api/v1/connections", {
            impl_id: "kickside.mcp_client:remote_connection",
            name: n,
            private_context: G(),
            validate: !0
          });
          const a = t.data;
          if (!a?.success) throw new Error(a?.error || "The server could not be verified.");
          $.value = { toolCount: Number(a.tool_count ?? 0) }, f("connection-saved", { success: !0, component_id: a.component_id || c.value });
        } catch (n) {
          T.value = n instanceof Error ? n.message : String(n), f("connection-saved", { success: !1, error: T.value });
        } finally {
          V.value = !1;
        }
      }
    }
    return (n, t) => C.value === "catalog" && !c.value ? (s(), ue(He, {
      key: 0,
      onChoose: j,
      onCustom: ee
    })) : (s(), i("form", {
      key: 1,
      class: "mcp connect",
      "aria-label": "Remote MCP connection",
      onSubmit: de(ne, ["prevent"])
    }, [
      c.value ? k("", !0) : (s(), i("div", Be, [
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
        }, m(D(W)(o.value.name)), 9, Xe),
        e("span", Fe, [
          e("strong", null, [
            M(m(o.value.name) + " ", 1),
            o.value.verified ? (s(), i("span", Ge, "✓")) : k("", !0)
          ]),
          e("small", null, m(o.value.description), 1)
        ])
      ])) : k("", !0),
      e("section", Je, [
        t[17] || (t[17] = e("div", {
          id: "mcp-server-heading",
          class: "section-title"
        }, "Server details", -1)),
        e("label", Qe, [
          t[14] || (t[14] = e("span", null, "Connection name", -1)),
          S(e("input", {
            "onUpdate:modelValue": t[0] || (t[0] = (a) => _.value = a),
            autocomplete: "off",
            placeholder: "Engineering tools"
          }, null, 512), [
            [U, _.value]
          ])
        ]),
        o.value?.regions?.length && !c.value ? (s(), i("div", We, [
          t[15] || (t[15] = e("span", null, "Region", -1)),
          e("div", Ye, [
            (s(!0), i(x, null, H(o.value.regions, (a) => (s(), i("button", {
              key: a.id,
              type: "button",
              class: K(["cat-pill", { active: h.value === a.id }]),
              role: "radio",
              "aria-checked": h.value === a.id,
              onClick: (se) => ae(a.id)
            }, m(a.label), 11, Ze))), 128))
          ])
        ])) : k("", !0),
        e("label", je, [
          e("span", null, [
            t[16] || (t[16] = M("Streamable HTTP endpoint ", -1)),
            e("em", null, m(B.value ? "Curated" : "Required"), 1)
          ]),
          S(e("input", {
            "onUpdate:modelValue": t[1] || (t[1] = (a) => v.value = a),
            readonly: B.value,
            type: "url",
            inputmode: "url",
            autocomplete: "url",
            placeholder: "https://mcp.example.com/mcp",
            onInput: t[2] || (t[2] = (a) => $.value = null)
          }, null, 40, et), [
            [U, v.value]
          ]),
          e("small", null, m(B.value ? "Pinned to the verified official endpoint." : "The exact MCP endpoint, not the provider homepage."), 1)
        ])
      ]),
      e("section", tt, [
        t[23] || (t[23] = e("div", {
          id: "mcp-auth-heading",
          class: "section-title"
        }, "Authentication", -1)),
        e("div", at, [
          (s(!0), i(x, null, H(Y.value, (a) => (s(), i("button", {
            key: a[0],
            type: "button",
            disabled: V.value,
            class: K(["auth-card", { active: u.value === a[0] }]),
            role: "radio",
            "aria-checked": u.value === a[0],
            onClick: (se) => oe(a[0])
          }, [
            t[18] || (t[18] = e("span", { class: "radio-dot" }, null, -1)),
            e("strong", null, m(a[1]), 1),
            e("small", null, m(a[2]), 1)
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
              [J, r.value]
            ]),
            e("button", {
              type: "button",
              class: "reveal",
              "aria-label": P.value ? "Hide token" : "Show token",
              "aria-pressed": P.value,
              onClick: t[4] || (t[4] = (a) => P.value = !P.value)
            }, m(P.value ? "Hide" : "Show"), 9, it)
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
                [J, I.value]
              ]),
              e("button", {
                type: "button",
                class: "reveal",
                "aria-label": P.value ? "Hide header value" : "Show header value",
                "aria-pressed": P.value,
                onClick: t[7] || (t[7] = (a) => P.value = !P.value)
              }, m(P.value ? "Hide" : "Show"), 9, mt)
            ])
          ])
        ])) : k("", !0),
        t[24] || (t[24] = e("p", { class: "security-note" }, [
          e("span", { "aria-hidden": "true" }, "◆"),
          M(" Credentials stay on the server and never enter agent prompts.")
        ], -1))
      ]),
      e("button", {
        type: "button",
        class: "advanced-toggle",
        "aria-expanded": q.value,
        "aria-controls": X,
        onClick: t[8] || (t[8] = (a) => q.value = !q.value)
      }, [
        e("span", ht, [
          t[25] || (t[25] = M("Advanced protocol settings", -1)),
          F.value ? (s(), i("span", gt, m(F.value) + " customized", 1)) : k("", !0)
        ]),
        e("span", null, m(q.value ? "−" : "+"), 1)
      ], 8, ft),
      q.value ? (s(), i("section", {
        key: 2,
        id: X,
        class: "advanced"
      }, [
        u.value === "oauth" ? (s(), i(x, { key: 0 }, [
          e("label", yt, [
            t[26] || (t[26] = e("span", null, "OAuth client id", -1)),
            S(e("input", {
              "onUpdate:modelValue": t[9] || (t[9] = (a) => L.value = a),
              autocomplete: "off"
            }, null, 512), [
              [U, L.value]
            ]),
            t[27] || (t[27] = e("small", null, "Leave blank for automatic client registration. Some services require a registered client.", -1))
          ]),
          e("label", bt, [
            t[28] || (t[28] = e("span", null, "OAuth client secret", -1)),
            S(e("input", {
              "onUpdate:modelValue": t[10] || (t[10] = (a) => E.value = a),
              type: "password",
              autocomplete: "new-password"
            }, null, 512), [
              [U, E.value]
            ])
          ]),
          e("label", kt, [
            t[30] || (t[30] = e("span", null, "Client authentication", -1)),
            S(e("select", {
              "onUpdate:modelValue": t[11] || (t[11] = (a) => w.value = a)
            }, [...t[29] || (t[29] = [
              e("option", { value: "none" }, "Public client (PKCE)", -1),
              e("option", { value: "client_secret_post" }, "Client secret in request body", -1),
              e("option", { value: "client_secret_basic" }, "Client secret with HTTP Basic", -1)
            ])], 512), [
              [ce, w.value]
            ])
          ]),
          e("label", _t, [
            t[31] || (t[31] = e("span", null, "Requested scopes", -1)),
            S(e("input", {
              "onUpdate:modelValue": t[12] || (t[12] = (a) => b.value = a),
              autocomplete: "off"
            }, null, 512), [
              [U, b.value]
            ]),
            t[32] || (t[32] = e("small", null, "Space-separated permissions. Leave blank to use the server’s requested permissions.", -1))
          ])
        ], 64)) : k("", !0),
        e("label", Ct, [
          t[33] || (t[33] = e("span", null, "MCP protocol version", -1)),
          S(e("input", {
            "onUpdate:modelValue": t[13] || (t[13] = (a) => R.value = a),
            autocomplete: "off"
          }, null, 512), [
            [U, R.value]
          ]),
          t[34] || (t[34] = e("small", null, "The server may negotiate another supported version during initialization.", -1))
        ])
      ])) : k("", !0),
      T.value ? (s(), i("div", wt, [
        t[36] || (t[36] = e("span", null, "!", -1)),
        e("div", null, [
          t[35] || (t[35] = e("strong", null, "Connection failed", -1)),
          e("small", null, m(T.value), 1)
        ])
      ])) : k("", !0),
      $.value ? (s(), i("div", Pt, [
        t[38] || (t[38] = e("span", null, "✓", -1)),
        e("div", null, [
          t[37] || (t[37] = e("strong", null, "Connection verified", -1)),
          e("small", null, m($.value.toolCount ? `${$.value.toolCount} tools discovered and ready.` : "The MCP handshake completed successfully."), 1)
        ])
      ])) : k("", !0),
      t[39] || (t[39] = e("p", { class: "footnote" }, "A worker starts only while this connection is in use.", -1)),
      e("button", {
        class: "primary",
        type: "submit",
        disabled: V.value
      }, [
        V.value ? (s(), i("span", $t)) : k("", !0),
        M(m(Z.value), 1)
      ], 8, At)
    ], 32));
  }
});
export {
  Tt as default
};
