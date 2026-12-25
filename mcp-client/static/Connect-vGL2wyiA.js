import { defineComponent as G, ref as p, computed as x, onMounted as ne, openBlock as s, createElementBlock as r, createElementVNode as e, withDirectives as $, vModelText as R, createCommentVNode as k, Fragment as z, renderList as H, normalizeClass as K, toDisplayString as f, unref as D, createTextVNode as M, onBeforeUnmount as se, createBlock as re, withModifiers as ie, vModelDynamic as F, vModelSelect as ue } from "vue";
import { api as O } from "@wippy-fe/proxy";
import { u as de, a as ce } from "./wc-runtime-BSKB6yGs.js";
const ve = {
  oauth: "OAuth",
  bearer: "Bearer",
  header: "API key",
  none: "Public"
};
function pe(y) {
  return ve[y] || y;
}
function N(y, d, g) {
  if (g && y.regions?.length) {
    const m = y.regions.find((c) => c.id === g);
    if (m) return m.url;
  }
  return d === "oauth" && y.oauth_url ? y.oauth_url : y.url;
}
function me(y, d) {
  const g = (d.query || "").trim().toLowerCase(), m = (d.category || "").trim().toLowerCase(), c = (d.tag || "").trim().toLowerCase();
  return y.filter((o) => {
    if (m && m !== "all") {
      if (m === "recommended") {
        if (!o.recommended) return !1;
      } else if (o.category !== m)
        return !1;
    }
    return c && !o.tags.some((h) => h.toLowerCase() === c) ? !1 : g ? o.id.toLowerCase().includes(g) || o.name.toLowerCase().includes(g) || o.description.toLowerCase().includes(g) || o.category.toLowerCase().includes(g) || o.tags.some((h) => h.toLowerCase().includes(g)) : !0;
  });
}
function J(y) {
  const d = y.trim().split(/\s+/).filter(Boolean);
  return d.length >= 2 ? (d[0][0] + d[1][0]).toUpperCase() : (d[0] || "?").slice(0, 2).toUpperCase();
}
async function fe() {
  const d = (await O.get("/api/v1/mcp-client/catalog"))?.data;
  if (!d?.success || !Array.isArray(d.servers))
    throw new Error(d?.error || "Could not load the MCP server catalog.");
  return {
    servers: d.servers,
    categories: Array.isArray(d.categories) ? d.categories : [],
    total: Number(d.total ?? d.servers.length)
  };
}
const he = {
  class: "mcp server-catalog",
  "aria-label": "Remote MCP server catalog"
}, ye = { class: "catalog-top" }, ge = { class: "search catalog-search" }, be = {
  class: "category-strip",
  role: "tablist",
  "aria-label": "Server categories"
}, ke = ["aria-selected", "onClick"], Ce = {
  key: 0,
  class: "server-grid",
  "aria-busy": "true",
  "aria-label": "Loading server catalog"
}, _e = {
  key: 1,
  class: "feedback error",
  role: "alert"
}, we = { class: "error-actions" }, Pe = {
  key: 2,
  class: "empty connection-empty"
}, Ae = {
  key: 3,
  class: "server-grid"
}, $e = ["data-cat", "onClick"], Se = { class: "server-card-head" }, Me = ["data-cat"], Ee = { class: "server-title-wrap" }, Te = {
  key: 0,
  class: "verified-mark",
  title: "Verified official endpoint",
  "aria-label": "Verified"
}, Le = { class: "server-badges" }, Re = { class: "meta-pill" }, Ue = {
  key: 0,
  class: "meta-pill subtle"
}, Ve = { class: "server-desc" }, xe = { class: "catalog-foot" }, ze = { class: "footnote" }, qe = /* @__PURE__ */ G({
  __name: "CatalogPicker",
  props: {
    servers: {},
    categories: {}
  },
  emits: ["choose", "custom"],
  setup(y, { emit: d }) {
    const g = y, m = d;
    function c(b) {
      m("choose", b);
    }
    const o = p(g.servers ?? []), h = p(g.categories ?? []), _ = p(!g.servers), C = p(""), v = p(""), i = p("all"), L = x(() => [
      { id: "all", label: "All" },
      { id: "recommended", label: "Recommended" },
      ...h.value
    ]), E = x(
      () => me(o.value, {
        query: v.value,
        category: i.value
      })
    );
    async function w() {
      if (g.servers) {
        o.value = g.servers, h.value = g.categories ?? [], _.value = !1, C.value = "";
        return;
      }
      _.value = !0, C.value = "";
      try {
        const b = await fe();
        o.value = b.servers, h.value = b.categories;
      } catch (b) {
        C.value = b instanceof Error ? b.message : String(b);
      } finally {
        _.value = !1;
      }
    }
    return ne(() => {
      w();
    }), (b, l) => (s(), r("div", he, [
      e("div", ye, [
        l[6] || (l[6] = e("div", null, [
          e("div", { class: "section-title" }, "Choose a remote MCP server"),
          e("small", { class: "catalog-sub" }, "Curated Streamable HTTP endpoints with verified authentication, or add any custom server.")
        ], -1)),
        e("button", {
          type: "button",
          class: "custom-link",
          onClick: l[0] || (l[0] = (n) => m("custom"))
        }, "Custom server")
      ]),
      e("div", ge, [
        l[7] || (l[7] = e("span", { "aria-hidden": "true" }, "⌕", -1)),
        $(e("input", {
          "onUpdate:modelValue": l[1] || (l[1] = (n) => v.value = n),
          type: "search",
          autocomplete: "off",
          placeholder: "Search servers, categories, or tags…",
          "aria-label": "Search MCP server catalog"
        }, null, 512), [
          [R, v.value]
        ]),
        v.value ? (s(), r("button", {
          key: 0,
          type: "button",
          class: "clear-search",
          "aria-label": "Clear search",
          onClick: l[2] || (l[2] = (n) => v.value = "")
        }, "×")) : k("", !0)
      ]),
      e("div", be, [
        (s(!0), r(z, null, H(L.value, (n) => (s(), r("button", {
          key: n.id,
          type: "button",
          role: "tab",
          class: K(["cat-pill", { active: i.value === n.id }]),
          "aria-selected": i.value === n.id,
          onClick: (P) => i.value = n.id
        }, f(n.label), 11, ke))), 128))
      ]),
      _.value ? (s(), r("div", Ce, [
        (s(), r(z, null, H(6, (n) => e("div", {
          key: n,
          class: "server-card skeleton-card"
        })), 64))
      ])) : C.value ? (s(), r("div", _e, [
        l[9] || (l[9] = e("span", null, "!", -1)),
        e("div", null, [
          l[8] || (l[8] = e("strong", null, "Catalog unavailable", -1)),
          e("small", null, f(C.value), 1),
          e("div", we, [
            e("button", {
              type: "button",
              class: "inline-btn",
              onClick: w
            }, "Retry"),
            e("button", {
              type: "button",
              class: "inline-btn",
              onClick: l[3] || (l[3] = (n) => m("custom"))
            }, "Connect custom server")
          ])
        ])
      ])) : E.value.length === 0 ? (s(), r("div", Pe, [
        l[10] || (l[10] = e("strong", null, "No matching servers", -1)),
        l[11] || (l[11] = e("small", null, "Try another search or category, or connect any Streamable HTTP endpoint manually.", -1)),
        e("button", {
          type: "button",
          class: "custom-link",
          onClick: l[4] || (l[4] = (n) => m("custom"))
        }, "Add custom MCP server")
      ])) : (s(), r("div", Ae, [
        (s(!0), r(z, null, H(E.value, (n) => (s(), r("button", {
          key: n.id,
          type: "button",
          class: "server-card",
          "data-cat": n.category,
          onClick: (P) => c(n)
        }, [
          e("div", Se, [
            e("span", {
              class: "server-avatar",
              "data-cat": n.category,
              "aria-hidden": "true"
            }, f(D(J)(n.name)), 9, Me),
            e("span", Ee, [
              e("strong", null, [
                M(f(n.name) + " ", 1),
                n.verified ? (s(), r("span", Te, "✓")) : k("", !0)
              ]),
              e("span", Le, [
                e("span", Re, f(D(pe)(n.auth_type)), 1),
                n.regions?.length ? (s(), r("span", Ue, f(n.regions.map((P) => P.id.toUpperCase()).join(" / ")), 1)) : k("", !0)
              ])
            ])
          ]),
          e("small", Ve, f(n.description), 1)
        ], 8, $e))), 128))
      ])),
      e("div", xe, [
        e("small", ze, f(E.value.length) + " of " + f(o.value.length) + " servers", 1),
        e("button", {
          type: "button",
          class: "secondary-btn",
          onClick: l[5] || (l[5] = (n) => m("custom"))
        }, "Connect a custom MCP server →")
      ])
    ]));
  }
});
function Ie() {
  let y = () => {
  };
  async function d(g) {
    y();
    const m = window.open("about:blank", "_blank", "width=540,height=720");
    if (!m) throw new Error("Allow popups for KickSide and try signing in again.");
    let c = !1, o = () => {
    }, h, _;
    function C() {
      c = !0, h && window.removeEventListener("message", h), _ && clearInterval(_), m?.close();
    }
    y = () => {
      C(), o(new Error("Authorization cancelled."));
    };
    try {
      const { data: v } = await O.post("/api/v1/oauth/providers/mcp_remote/init", g);
      if (c) throw new Error("Authorization cancelled.");
      if (!v?.success || !v.authorization_url || !v.state_token || !v.redirect_uri)
        throw new Error(v?.error || "The server could not start OAuth authorization.");
      const i = new URL(v.redirect_uri), L = new URL(v.authorization_url);
      if (!["https:", "http:"].includes(i.protocol) || !["https:", "http:"].includes(L.protocol))
        throw new Error("Invalid OAuth authorization response.");
      await new Promise((E, w) => {
        o = w, h = (l) => {
          l.source !== m || l.origin !== i.origin || l.data?.type !== "oauth_result" || l.data?.state_token !== v.state_token || (l.data.success === !0 ? E() : w(new Error(l.data.error || "Authorization was declined.")));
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
  return { start: d, cancel: () => y() };
}
const He = {
  key: 0,
  class: "preset-nav"
}, Oe = ["disabled"], Be = ["href"], Ne = {
  key: 1,
  class: "preset-banner"
}, Ke = ["data-cat"], De = { class: "preset-copy" }, Xe = {
  key: 0,
  class: "verified-mark",
  title: "Verified official endpoint"
}, Fe = {
  class: "section",
  "aria-labelledby": "mcp-server-heading"
}, Ge = { class: "field" }, Je = {
  key: 0,
  class: "field"
}, Qe = {
  class: "region-strip",
  role: "radiogroup",
  "aria-label": "Server region"
}, We = ["aria-checked", "onClick"], Ye = { class: "field" }, Ze = ["readonly"], je = {
  class: "section",
  "aria-labelledby": "mcp-auth-heading"
}, et = {
  class: "auth-grid",
  role: "radiogroup",
  "aria-label": "Authentication method"
}, tt = ["disabled", "aria-checked", "onClick"], at = {
  key: 0,
  class: "footnote"
}, ot = {
  key: 1,
  class: "field secret-field"
}, lt = { class: "secret-wrap" }, nt = ["type"], st = ["aria-label"], rt = {
  key: 2,
  class: "header-pair"
}, it = { class: "field" }, ut = { class: "field secret-field" }, dt = { class: "secret-wrap" }, ct = ["type"], vt = ["aria-expanded"], pt = {
  key: 2,
  class: "advanced"
}, mt = { class: "field" }, ft = { class: "field" }, ht = { class: "field" }, yt = { class: "field" }, gt = { class: "field" }, bt = {
  key: 3,
  class: "feedback error",
  role: "alert"
}, kt = {
  key: 4,
  class: "feedback success",
  role: "status"
}, Ct = ["disabled"], _t = {
  key: 0,
  class: "spinner"
}, $t = /* @__PURE__ */ G({
  __name: "Connect",
  setup(y) {
    const d = [
      ["oauth", "Sign in with OAuth", "Authorize your account"],
      ["none", "No authentication", "Public or network-protected"],
      ["bearer", "Access token", "Paste an existing bearer token"],
      ["header", "API key", "Custom request header"]
    ], g = de(), m = ce(), c = x(() => g.value.componentId || ""), o = p(null), h = p(""), _ = p(c.value ? "form" : "catalog"), C = p("Remote MCP"), v = p(""), i = p("oauth"), L = p(""), E = p(""), w = p("none"), b = p(""), l = Ie();
    se(() => l.cancel());
    const n = p(""), P = p("X-API-Key"), q = p(""), V = p("2025-11-25"), T = p(!1), I = p(!1), U = p(!1), S = p(""), A = p(null), Q = x(() => {
      if (!o.value) return d;
      const u = new Set(o.value.supported_auth);
      return d.filter(([t]) => u.has(t));
    }), B = x(() => !!o.value && !c.value), W = x(
      () => U.value ? "Connecting…" : i.value === "oauth" ? c.value ? "Sign in again" : "Sign in with OAuth" : c.value ? "Verify and reconnect" : "Verify and connect"
    );
    function Y(u) {
      o.value = u, h.value = u.regions?.[0]?.id || "", C.value = u.name, i.value = u.auth_type, P.value = u.header_name || "X-API-Key", V.value = u.protocol_version || "2025-11-25", v.value = N(u, u.auth_type, h.value), S.value = "", A.value = null, _.value = "form";
    }
    function Z() {
      o.value = null, h.value = "", C.value = "Remote MCP", v.value = "", i.value = "oauth", P.value = "X-API-Key", V.value = "2025-11-25", S.value = "", A.value = null, _.value = "form";
    }
    function j() {
      o.value = null, h.value = "", S.value = "", A.value = null, _.value = "catalog";
    }
    function ee(u) {
      h.value = u, o.value && (v.value = N(o.value, i.value, u)), A.value = null;
    }
    function te(u) {
      i.value = u, o.value && (v.value = N(o.value, u, h.value)), S.value = "", A.value = null;
    }
    function ae() {
      if (!v.value.trim()) return "Enter the MCP server endpoint.";
      try {
        const u = new URL(v.value.trim());
        if (!["http:", "https:"].includes(u.protocol)) return "The endpoint must use HTTP or HTTPS.";
      } catch {
        return "Enter a valid MCP endpoint URL.";
      }
      return i.value === "bearer" && !n.value.trim() ? "Enter the access token." : i.value === "header" && (!P.value.trim() || !q.value.trim()) ? "Enter both the API-key header and value." : "";
    }
    function X() {
      return {
        auth_type: i.value,
        endpoint_url: v.value.trim(),
        bearer_token: i.value === "bearer" ? n.value.trim() : "",
        header_name: i.value === "header" ? P.value.trim() : "",
        header_value: i.value === "header" ? q.value.trim() : "",
        protocol_version: V.value.trim() || "2025-11-25"
      };
    }
    async function oe() {
      if (S.value = ae(), A.value = null, !S.value) {
        U.value = !0;
        try {
          if (i.value === "oauth") {
            await l.start({
              name: C.value.trim() || "Remote MCP",
              scopes: b.value.trim() ? b.value.trim().split(/\s+/) : [],
              ...c.value ? { component_id: c.value } : {},
              provider_options: {
                endpoint_url: v.value.trim(),
                protocol_version: V.value.trim(),
                client_id: L.value.trim(),
                client_secret: E.value,
                token_endpoint_auth_method: w.value
              }
            }), m("connection-saved", { success: !0, ...c.value ? { component_id: c.value } : {} });
            return;
          }
          const u = C.value.trim() || "Remote MCP";
          let t;
          c.value ? t = await O.put(`/api/v1/mcp-client/connections/${encodeURIComponent(c.value)}`, {
            name: u,
            private_context: X()
          }) : o.value ? t = await O.post(`/api/v1/mcp-client/catalog/${encodeURIComponent(o.value.id)}/connect`, {
            name: u,
            auth_type: i.value,
            region: h.value || void 0,
            bearer_token: i.value === "bearer" ? n.value.trim() : void 0,
            header_name: i.value === "header" ? P.value.trim() : void 0,
            header_value: i.value === "header" ? q.value.trim() : void 0,
            validate: !0
          }) : t = await O.post("/api/v1/connections", {
            impl_id: "kickside.mcp_client:remote_connection",
            name: u,
            private_context: X(),
            validate: !0
          });
          const a = t.data;
          if (!a?.success) throw new Error(a?.error || "The server could not be verified.");
          A.value = { toolCount: Number(a.tool_count ?? 0) }, m("connection-saved", { success: !0, component_id: a.component_id || c.value });
        } catch (u) {
          S.value = u instanceof Error ? u.message : String(u), m("connection-saved", { success: !1, error: S.value });
        } finally {
          U.value = !1;
        }
      }
    }
    return (u, t) => _.value === "catalog" && !c.value ? (s(), re(qe, {
      key: 0,
      onChoose: Y,
      onCustom: Z
    })) : (s(), r("form", {
      key: 1,
      class: "mcp connect",
      "aria-label": "Remote MCP connection",
      onSubmit: ie(oe, ["prevent"])
    }, [
      c.value ? k("", !0) : (s(), r("div", He, [
        e("button", {
          type: "button",
          class: "back-btn",
          disabled: U.value,
          onClick: j
        }, "← Server catalog", 8, Oe),
        o.value?.docs_url ? (s(), r("a", {
          key: 0,
          class: "docs-link",
          href: o.value.docs_url,
          target: "_blank",
          rel: "noopener noreferrer"
        }, "Setup docs ↗", 8, Be)) : k("", !0)
      ])),
      o.value && !c.value ? (s(), r("div", Ne, [
        e("span", {
          class: "server-avatar",
          "data-cat": o.value.category,
          "aria-hidden": "true"
        }, f(D(J)(o.value.name)), 9, Ke),
        e("span", De, [
          e("strong", null, [
            M(f(o.value.name) + " ", 1),
            o.value.verified ? (s(), r("span", Xe, "✓")) : k("", !0)
          ]),
          e("small", null, f(o.value.description), 1)
        ])
      ])) : k("", !0),
      e("section", Fe, [
        t[17] || (t[17] = e("div", {
          id: "mcp-server-heading",
          class: "section-title"
        }, "Server details", -1)),
        e("label", Ge, [
          t[14] || (t[14] = e("span", null, "Connection name", -1)),
          $(e("input", {
            "onUpdate:modelValue": t[0] || (t[0] = (a) => C.value = a),
            autocomplete: "off",
            placeholder: "Engineering tools"
          }, null, 512), [
            [R, C.value]
          ])
        ]),
        o.value?.regions?.length && !c.value ? (s(), r("div", Je, [
          t[15] || (t[15] = e("span", null, "Region", -1)),
          e("div", Qe, [
            (s(!0), r(z, null, H(o.value.regions, (a) => (s(), r("button", {
              key: a.id,
              type: "button",
              class: K(["cat-pill", { active: h.value === a.id }]),
              role: "radio",
              "aria-checked": h.value === a.id,
              onClick: (le) => ee(a.id)
            }, f(a.label), 11, We))), 128))
          ])
        ])) : k("", !0),
        e("label", Ye, [
          e("span", null, [
            t[16] || (t[16] = M("Streamable HTTP endpoint ", -1)),
            e("em", null, f(B.value ? "Curated" : "Required"), 1)
          ]),
          $(e("input", {
            "onUpdate:modelValue": t[1] || (t[1] = (a) => v.value = a),
            readonly: B.value,
            type: "url",
            inputmode: "url",
            autocomplete: "url",
            placeholder: "https://mcp.example.com/mcp",
            onInput: t[2] || (t[2] = (a) => A.value = null)
          }, null, 40, Ze), [
            [R, v.value]
          ]),
          e("small", null, f(B.value ? "Pinned to the verified official endpoint." : "The exact MCP endpoint, not the provider homepage."), 1)
        ])
      ]),
      e("section", je, [
        t[23] || (t[23] = e("div", {
          id: "mcp-auth-heading",
          class: "section-title"
        }, "Authentication", -1)),
        e("div", et, [
          (s(!0), r(z, null, H(Q.value, (a) => (s(), r("button", {
            key: a[0],
            type: "button",
            disabled: U.value,
            class: K(["auth-card", { active: i.value === a[0] }]),
            role: "radio",
            "aria-checked": i.value === a[0],
            onClick: (le) => te(a[0])
          }, [
            t[18] || (t[18] = e("span", { class: "radio-dot" }, null, -1)),
            e("strong", null, f(a[1]), 1),
            e("small", null, f(a[2]), 1)
          ], 10, tt))), 128))
        ]),
        i.value === "oauth" ? (s(), r("p", at, "Sign in on the server’s authorization page and choose the access to grant. KickSide renews the connection automatically when supported.")) : k("", !0),
        i.value === "bearer" ? (s(), r("label", ot, [
          t[19] || (t[19] = e("span", null, [
            M("Access token "),
            e("em", null, "Required")
          ], -1)),
          e("span", lt, [
            $(e("input", {
              "onUpdate:modelValue": t[3] || (t[3] = (a) => n.value = a),
              type: T.value ? "text" : "password",
              autocomplete: "new-password",
              placeholder: "Paste a token issued for this MCP server"
            }, null, 8, nt), [
              [F, n.value]
            ]),
            e("button", {
              type: "button",
              class: "reveal",
              "aria-label": T.value ? "Hide token" : "Show token",
              onClick: t[4] || (t[4] = (a) => T.value = !T.value)
            }, f(T.value ? "Hide" : "Show"), 9, st)
          ]),
          t[20] || (t[20] = e("small", null, [
            M("Sent as "),
            e("code", null, "Authorization: Bearer"),
            M(" on every MCP request.")
          ], -1))
        ])) : k("", !0),
        i.value === "header" ? (s(), r("div", rt, [
          e("label", it, [
            t[21] || (t[21] = e("span", null, [
              M("Header name "),
              e("em", null, "Required")
            ], -1)),
            $(e("input", {
              "onUpdate:modelValue": t[5] || (t[5] = (a) => P.value = a),
              autocomplete: "off",
              placeholder: "X-API-Key"
            }, null, 512), [
              [R, P.value]
            ])
          ]),
          e("label", ut, [
            t[22] || (t[22] = e("span", null, [
              M("Header value "),
              e("em", null, "Required")
            ], -1)),
            e("span", dt, [
              $(e("input", {
                "onUpdate:modelValue": t[6] || (t[6] = (a) => q.value = a),
                type: T.value ? "text" : "password",
                autocomplete: "new-password"
              }, null, 8, ct), [
                [F, q.value]
              ]),
              e("button", {
                type: "button",
                class: "reveal",
                onClick: t[7] || (t[7] = (a) => T.value = !T.value)
              }, f(T.value ? "Hide" : "Show"), 1)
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
        "aria-expanded": I.value,
        onClick: t[8] || (t[8] = (a) => I.value = !I.value)
      }, [
        t[25] || (t[25] = e("span", null, "Advanced protocol settings", -1)),
        e("span", null, f(I.value ? "−" : "+"), 1)
      ], 8, vt),
      I.value ? (s(), r("section", pt, [
        i.value === "oauth" ? (s(), r(z, { key: 0 }, [
          e("label", mt, [
            t[26] || (t[26] = e("span", null, "OAuth client id", -1)),
            $(e("input", {
              "onUpdate:modelValue": t[9] || (t[9] = (a) => L.value = a),
              autocomplete: "off"
            }, null, 512), [
              [R, L.value]
            ]),
            t[27] || (t[27] = e("small", null, "Leave blank for automatic client registration. Some services require a registered client.", -1))
          ]),
          e("label", ft, [
            t[28] || (t[28] = e("span", null, "OAuth client secret", -1)),
            $(e("input", {
              "onUpdate:modelValue": t[10] || (t[10] = (a) => E.value = a),
              type: "password",
              autocomplete: "new-password"
            }, null, 512), [
              [R, E.value]
            ])
          ]),
          e("label", ht, [
            t[30] || (t[30] = e("span", null, "Client authentication", -1)),
            $(e("select", {
              "onUpdate:modelValue": t[11] || (t[11] = (a) => w.value = a)
            }, [...t[29] || (t[29] = [
              e("option", { value: "none" }, "Public client (PKCE)", -1),
              e("option", { value: "client_secret_post" }, "Client secret in request body", -1),
              e("option", { value: "client_secret_basic" }, "Client secret with HTTP Basic", -1)
            ])], 512), [
              [ue, w.value]
            ])
          ]),
          e("label", yt, [
            t[31] || (t[31] = e("span", null, "Requested scopes", -1)),
            $(e("input", {
              "onUpdate:modelValue": t[12] || (t[12] = (a) => b.value = a),
              autocomplete: "off"
            }, null, 512), [
              [R, b.value]
            ]),
            t[32] || (t[32] = e("small", null, "Space-separated permissions. Leave blank to use the server’s requested permissions.", -1))
          ])
        ], 64)) : k("", !0),
        e("label", gt, [
          t[33] || (t[33] = e("span", null, "MCP protocol version", -1)),
          $(e("input", {
            "onUpdate:modelValue": t[13] || (t[13] = (a) => V.value = a),
            autocomplete: "off"
          }, null, 512), [
            [R, V.value]
          ]),
          t[34] || (t[34] = e("small", null, "The server may negotiate another supported version during initialization.", -1))
        ])
      ])) : k("", !0),
      S.value ? (s(), r("div", bt, [
        t[36] || (t[36] = e("span", null, "!", -1)),
        e("div", null, [
          t[35] || (t[35] = e("strong", null, "Connection failed", -1)),
          e("small", null, f(S.value), 1)
        ])
      ])) : k("", !0),
      A.value ? (s(), r("div", kt, [
        t[38] || (t[38] = e("span", null, "✓", -1)),
        e("div", null, [
          t[37] || (t[37] = e("strong", null, "Connection verified", -1)),
          e("small", null, f(A.value.toolCount ? `${A.value.toolCount} tools discovered and ready.` : "The MCP handshake completed successfully."), 1)
        ])
      ])) : k("", !0),
      t[39] || (t[39] = e("p", { class: "footnote" }, "A worker starts only while this connection is in use.", -1)),
      e("button", {
        class: "primary",
        type: "submit",
        disabled: U.value
      }, [
        U.value ? (s(), r("span", _t)) : k("", !0),
        M(f(W.value), 1)
      ], 8, Ct)
    ], 32));
  }
});
export {
  $t as default
};
