import { u as B, a as D, W as G } from "./index-R95R_fpu.js";
import { defineComponent as P, ref as s, watch as T, computed as m, onMounted as M, openBlock as t, createElementBlock as o, createElementVNode as p, normalizeClass as V, toDisplayString as u, createCommentVNode as c } from "vue";
import { loadByTagName as j, api as q, define as I } from "@wippy-fe/proxy";
const U = { class: "gpick" }, L = { class: "gfield" }, O = ["value"], W = { key: 0 }, F = {
  key: 1,
  class: "ghint"
}, J = {
  key: 2,
  class: "gerr",
  role: "alert"
}, K = {
  key: 3,
  class: "gerr"
}, R = /* @__PURE__ */ P({
  __name: "GooglePicker",
  setup(f) {
    const b = B(), w = D(), d = s([]), a = s(""), k = s(!1), l = s(""), x = s("");
    T(
      () => b.value.config,
      (e) => {
        a.value = e?.connection_id || "";
      },
      { immediate: !0 }
    );
    const i = m(
      () => d.value.find((e) => e.component_id === a.value)
    ), y = m(
      () => JSON.stringify({ connection_id: a.value })
    );
    function g(e) {
      if (!e) return "";
      const r = String(e.connection_state || e.status || "").toLowerCase(), n = Number(e.expires_at || 0);
      return n > 0 && n <= Math.floor(Date.now() / 1e3) ? "expired" : r === "authenticated" || r === "active" || r === "connected" ? "connected" : r || "unknown";
    }
    function _(e) {
      const r = g(e);
      return r ? r === "connected" ? "Connected" : r === "expired" ? "Token expired" : r === "needs_reauth" || r === "reauth_required" ? "Reconnect required" : r === "disabled" ? "Disabled" : r === "unknown" ? "Unknown" : r.replace(/_/g, " ") : "";
    }
    function C(e) {
      return e?.scopes_granted ? Array.isArray(e.scopes_granted) ? e.scopes_granted : String(e.scopes_granted).split(/\s+/).filter(Boolean) : [];
    }
    function S(e) {
      return e === "openid" ? "Sign in" : e.includes("/auth/gmail") ? "Gmail" : e.includes("/auth/drive") ? "Drive" : e.includes("/auth/calendar") ? "Calendar" : e.includes("/auth/documents") ? "Docs" : e.includes("/auth/spreadsheets") ? "Sheets" : e.includes("/auth/presentations") ? "Slides" : e.includes("/auth/contacts") ? "Contacts" : e.includes("/auth/analytics") ? "Analytics" : e.includes("/auth/webmasters") ? "Search Console" : e.includes("/auth/userinfo.email") ? "Email" : e.includes("/auth/userinfo.profile") ? "Profile" : e.replace(/^https:\/\/www\.googleapis\.com\/auth\//, "");
    }
    function h(e) {
      const r = [...new Set(C(e).map(S))], n = r.length || Number(e?.scope_count || 0);
      if (!n) return "";
      if (!r.length) return `${n} scope${n === 1 ? "" : "s"}`;
      const z = r.slice(0, 4).join(", "), A = r.length > 4 ? ` +${r.length - 4}` : "";
      return `${z}${A}`;
    }
    function E() {
      w("config-changed", { connection_id: a.value || void 0 });
    }
    function N(e) {
      const r = e.detail;
      a.value = r?.connection_id || "", E();
    }
    async function $() {
      k.value = !0, l.value = "";
      try {
        const { data: e } = await q.get(
          "/api/v1/connections?provider=google&limit=100"
        );
        d.value = e?.connections ?? [];
      } catch (e) {
        l.value = e instanceof Error ? e.message : String(e);
      } finally {
        k.value = !1;
      }
    }
    return M(async () => {
      try {
        await j("wc-connection-picker", { timeoutMs: 8e3 });
      } catch (e) {
        x.value = e instanceof Error ? e.message : "Connection picker unavailable";
      }
      await $();
    }), (e, r) => (t(), o("div", U, [
      p("label", L, [
        r[0] || (r[0] = p("span", null, "Google connection", -1)),
        p("wc-connection-picker", {
          source: "/api/v1/connections",
          providers: "google",
          "reply-only": "false",
          placeholder: "Auto-select default",
          value: y.value,
          onChange: N
        }, null, 40, O)
      ]),
      i.value ? (t(), o("div", {
        key: 0,
        class: V(["gmeta", `state-${g(i.value)}`])
      }, [
        p("span", null, u(_(i.value)), 1),
        h(i.value) ? (t(), o("span", W, " · " + u(h(i.value)), 1)) : c("", !0)
      ], 2)) : c("", !0),
      !d.value.length && !k.value ? (t(), o("p", F, " No Google connection yet. ")) : c("", !0),
      x.value ? (t(), o("p", J, " Connection picker unavailable: " + u(x.value), 1)) : c("", !0),
      l.value ? (t(), o("p", K, u(l.value), 1)) : c("", !0)
    ]));
  }
}), H = ':host,:root{--kx-surface-1: color-mix(in srgb, var(--p-content-background) 96%, var(--p-text-color) 4%);--kx-surface-2: color-mix(in srgb, var(--p-content-background) 92%, var(--p-text-color) 8%);--kx-surface-3: color-mix(in srgb, var(--p-content-background) 86%, var(--p-text-color) 14%);--kx-surface-4: color-mix(in srgb, var(--p-content-background) 78%, var(--p-text-color) 22%);--kx-border-strong: color-mix(in srgb, var(--p-content-border-color) 60%, var(--p-text-color) 40%);--kx-border-stronger: color-mix(in srgb, var(--p-content-border-color) 30%, var(--p-text-color) 70%);--kx-text-faint: color-mix(in srgb, var(--p-text-muted-color) 70%, var(--p-content-background) 30%);--kx-text-fainter: color-mix(in srgb, var(--p-text-muted-color) 45%, var(--p-content-background) 55%);--kx-wash-primary: color-mix(in srgb, var(--p-primary-color) 12%, var(--p-content-background) 88%);--kx-wash-success: color-mix(in srgb, var(--p-success-500) 12%, var(--p-content-background) 88%);--kx-wash-info: color-mix(in srgb, var(--p-info-500) 12%, var(--p-content-background) 88%);--kx-wash-warn: color-mix(in srgb, var(--p-warn-500) 12%, var(--p-content-background) 88%);--kx-wash-danger: color-mix(in srgb, var(--p-danger-500) 12%, var(--p-content-background) 88%);--kx-wash-help: color-mix(in srgb, var(--p-help-500) 12%, var(--p-content-background) 88%);--kx-ink-end: black;--kx-ink-darkest: 0;--kx-ink-lightest: .43;--kx-ink-danger: color-mix(in srgb, var(--p-danger-500) 40%, var(--kx-ink-end));--kx-ink-warn: color-mix(in srgb, var(--p-warn-500) 40%, var(--kx-ink-end));--kx-ink-success: color-mix(in srgb, var(--p-success-500) 40%, var(--kx-ink-end));--kx-ink-info: color-mix(in srgb, var(--p-info-500) 40%, var(--kx-ink-end));--kx-ink-help: color-mix(in srgb, var(--p-help-500) 40%, var(--kx-ink-end));--kx-font-heading: "Outfit", system-ui, sans-serif;--kx-font-body: "Inter", system-ui, sans-serif;--kx-radius-4: 4px;--kx-radius-6: 6px;--kx-radius-8: 8px;--kx-radius-10: 10px;--kx-radius-14: 14px;--kx-radius-16: 16px;--kx-radius-tag: var(--p-content-border-radius, 6px);--kx-control-height: 34px;--kx-control-height-sm: 30px;--kx-rail-width: 264px;--kx-reading-measure: 880px;--kx-row-height: 32px;--kx-shadow-sm: 0 1px 2px rgba(0, 0, 0, .08);--kx-shadow-md: 0 4px 24px rgba(0, 0, 0, .12);--kx-shadow-lg: 0 16px 60px rgba(0, 0, 0, .18);--kx-overlay-hover: color-mix(in srgb, var(--p-text-color) 7%, transparent);--kx-overlay-subtle: color-mix(in srgb, var(--p-text-color) 4%, transparent)}@supports (color: oklch(from red clamp(0,l,1) c h)){:host,:root{--kx-ink-danger: oklch(from var(--p-danger-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-warn: oklch(from var(--p-warn-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-success: oklch(from var(--p-success-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-info: oklch(from var(--p-info-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-help: oklch(from var(--p-help-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h)}}@media(prefers-color-scheme:dark){:host(:not(.w-theme-light)),:root:not(.w-theme-light){--kx-shadow-sm: 0 1px 2px rgba(0, 0, 0, .35);--kx-shadow-md: 0 4px 24px rgba(0, 0, 0, .45);--kx-shadow-lg: 0 16px 60px rgba(0, 0, 0, .6);--kx-ink-end: white;--kx-ink-darkest: .76;--kx-ink-lightest: 1}}:host(.w-theme-dark),:root.w-theme-dark{--kx-shadow-sm: 0 1px 2px rgba(0, 0, 0, .35);--kx-shadow-md: 0 4px 24px rgba(0, 0, 0, .45);--kx-shadow-lg: 0 16px 60px rgba(0, 0, 0, .6);--kx-ink-end: white;--kx-ink-darkest: .76;--kx-ink-lightest: 1}.gpick{display:grid;gap:8px;color:var(--p-text-color);font:13px/1.4 system-ui,-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif}.gfield{display:grid;gap:6px}.gfield span{font-size:12px;font-weight:650;color:var(--p-text-muted-color)}.gfield wc-connection-picker{display:block;width:100%;min-height:36px}.gmeta{width:fit-content;border-radius:6px;padding:4px 8px;font-size:12px;color:var(--p-text-muted-color);background:color-mix(in srgb,var(--p-text-color) 6%,transparent)}.gmeta.state-connected{color:var(--kx-ink-success);background:color-mix(in srgb,var(--p-success-500) 12%,transparent)}.gmeta.state-expired,.gmeta.state-needs_reauth,.gmeta.state-reauth_required{color:var(--kx-ink-danger);background:color-mix(in srgb,var(--p-danger-500) 12%,transparent)}.ghint,.gerr{margin:0;font-size:12px}.ghint{color:var(--p-text-muted-color)}.gerr{color:var(--kx-ink-danger)}', Q = { props: { type: "object", properties: { config: { type: "object", default: {}, description: "Trait context with optional connection_id.", properties: { connection_id: { type: "string" } } } } } }, X = {
  wippy: Q
};
class v extends G {
  static get wippyConfig() {
    return {
      propsSchema: X.wippy.props,
      hostCssKeys: ["themeConfigUrl"],
      inlineCss: H
    };
  }
  static get vueConfig() {
    return { rootComponent: R };
  }
}
async function re() {
  return v;
}
I(import.meta.url, v);
export {
  re as webComponent
};
//# sourceMappingURL=google_picker.js.map
