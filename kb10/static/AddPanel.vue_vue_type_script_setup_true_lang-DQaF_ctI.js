import { ref as T, watch as _e, computed as j, defineComponent as X, openBlock as c, createElementBlock as d, createElementVNode as l, renderSlot as pe, createTextVNode as U, toDisplayString as k, createCommentVNode as E, normalizeClass as F, createVNode as $, unref as o, withKeys as at, onBeforeUnmount as $e, createBlock as we, Transition as Oe, withCtx as Ce, withModifiers as ce, isRef as De, Fragment as ne, renderList as de, onMounted as ze, normalizeStyle as st, withDirectives as ye, vModelText as ke, vModelSelect as nt } from "vue";
import { on as Ve, api as Y, host as ae } from "@wippy-fe/proxy";
import { Icon as M } from "@iconify/vue";
import { _ as Fe } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
function Fs(e) {
  return (e || "").trim().toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "section";
}
function We(e, t = "") {
  const a = e || {};
  return a.label || a.title || a.source_ref?.title || a.filename || a.original_filename || a.source_url || t;
}
function Ps(e) {
  const t = e.metadata;
  if (t?.status === "failed") {
    const a = se(t.source_title) || se(t.filename) || se(t.original_filename) || se(t.source_url);
    if (a) return a;
  }
  return We(e.metadata, e.id);
}
function xe(e) {
  return We(e.metadata, "");
}
function Pe(e) {
  return e && typeof e == "object" && !Array.isArray(e) ? e : {};
}
function se(e) {
  return typeof e == "string" ? e.trim() : "";
}
function js(e) {
  const t = Pe(e.metadata), a = { ...Pe(t.source_ref) };
  return delete a.thread_id, delete a.thread_event_id, delete a.thread_event_seq, delete a.external_version, {
    external_id: e.external_id || t.external_id || a.external_id || e.id,
    upload_id: se(a.upload_id) || se(t.upload_id) || void 0,
    source_url: se(a.source_url) || se(a.url) || se(t.source_url) || void 0,
    metadata: {
      title: t.title || t.filename || t.source_url,
      node_id: e.id
    },
    source_ref: Object.keys(a).length ? a : void 0
  };
}
function Le(e, t) {
  return e ? e.length > t ? e.slice(0, t).trimEnd() + "…" : e : "";
}
const ot = /engine .*not installed|no .*engine|unavailable/i;
function qs(e) {
  return ot.test(e || "");
}
const Bs = "This knowledge base's engine is not installed; its contents are unavailable.", it = ["image/", "audio/", "video/"], lt = /* @__PURE__ */ new Set([
  "application/pdf",
  "application/json",
  "application/xml",
  "application/javascript",
  "application/x-yaml",
  "application/sql",
  "application/xhtml+xml",
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  "application/vnd.ms-excel",
  "application/vnd.oasis.opendocument.spreadsheet",
  "application/vnd.openxmlformats-officedocument.presentationml.presentation",
  "application/vnd.ms-powerpoint",
  "application/vnd.oasis.opendocument.presentation"
]);
function Os(e) {
  const t = (e || "").toLowerCase();
  return it.some((a) => t.startsWith(a)) || lt.has(t);
}
function zs(e) {
  const t = e || {}, a = t.source_ref && typeof t.source_ref == "object" ? t.source_ref : {}, i = a.upload_id || t.upload_id;
  if (typeof i == "string" && i.trim()) return i.trim();
  const n = typeof a.external_id == "string" && a.external_id || typeof t.external_id == "string" && t.external_id || "";
  return n.startsWith("upload:") ? n.slice(7) : "";
}
function Vs(e) {
  const t = e.metadata || {}, i = String(t.original_mime_type || t.source_mime || "").toLowerCase() || (e.content_type || "").toLowerCase();
  return t.source_url ? "tabler:world" : i === "application/pdf" ? "tabler:file-type-pdf" : i.includes("wordprocessingml") || i === "application/msword" ? "tabler:file-type-docx" : i.includes("spreadsheet") || i.includes("excel") ? "tabler:file-type-xls" : i === "text/csv" ? "tabler:table" : i === "application/json" ? "tabler:json" : i.includes("presentation") || i.includes("powerpoint") ? "tabler:presentation" : i === "text/html" ? "tabler:file-code" : i.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function Ws(e) {
  if (!e) return "";
  const t = new Date(e), a = t.getTime();
  if (Number.isNaN(a)) return "";
  const i = Date.now() - a, n = Math.round(i / 1e3);
  if (n < 45) return "just now";
  const r = Math.round(n / 60);
  if (r < 60) return `${r}m ago`;
  const y = Math.round(r / 60);
  if (y < 24) return `${y}h ago`;
  const w = Math.round(y / 24);
  return w < 7 ? `${w}d ago` : t.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function ge(e) {
  return !!e && typeof e == "object" && !Array.isArray(e);
}
function rt(e, t) {
  return e;
}
function ct(e, t, a) {
  if (t !== void 0 && !t) return null;
  const i = ge(e) ? e : {}, n = [
    i,
    ge(i.data) ? i.data : null,
    ge(i.payload) ? i.payload : null,
    ge(i.detail) ? i.detail : null
  ].filter(Boolean);
  for (const r of n) {
    if (r.event !== "component.meta.changed" && r.event !== "component.deleting" && r.event !== "component.deleted") continue;
    const y = String(r.component_id || ""), w = String(i.topic || r.topic || "");
    if (t === void 0) {
      if (!y && (!w.startsWith("component.") || w === "component.")) continue;
    } else if (y && y !== t || !y && w !== `component.${t}`) continue;
    const h = y || t || w.slice(10);
    return r.event === "component.deleting" && typeof r.deletion_job_id == "string" && r.deletion_job_id ? { event: r.event, component_id: h, deletion_job_id: r.deletion_job_id } : r.event !== "component.meta.changed" ? { event: r.event, component_id: h } : {
      event: "component.meta.changed",
      component_id: h,
      meta: rt(ge(r.meta) ? r.meta : {}),
      deleted: Array.isArray(r.deleted) ? r.deleted.map(String) : []
    };
  }
  return null;
}
function ut(e, t, a) {
  if (!e) return null;
  const i = Ve(`component.${e}`, (n) => {
    const r = ct(n, e);
    r && (r.event === "component.meta.changed" ? t(r) : a?.(r));
  });
  return typeof i == "function" ? i : null;
}
function Ks(e) {
  if (typeof e != "object" || !e) return "";
  const { count: t, truncated: a, status: i } = e, n = i === "invalid" ? "Indexing stopped" : i === "paused" ? "Indexing paused" : i === "active" ? "Indexing" : "", r = n === "Indexing" ? "" : n;
  if (typeof t != "number" || !Number.isSafeInteger(t) || t < 0) return r;
  if (t === 0) return a === !0 ? n ? `${n} — waiting count unknown` : "Waiting count unknown" : r;
  const y = t > 100 || a === !0, w = `${Math.min(t, 100)}${y ? "+" : ""}`;
  return `${n ? `${n} — ` : ""}${w} ${t === 1 && !y ? "change" : "changes"} waiting`;
}
const dt = 2;
function Gs(e) {
  const t = T(null), a = T("");
  let i = 0;
  async function n() {
    const y = e(), w = ++i;
    if (t.value = null, a.value = "", !!y)
      try {
        const { data: h } = await Y.get(`/api/v1/knowledge/${encodeURIComponent(y)}`);
        if (w !== i) return;
        if (!h?.success || typeof h.access_level != "number") {
          a.value = h?.error || "Could not read your access to this knowledge base";
          return;
        }
        t.value = h.access_level;
      } catch (h) {
        if (w !== i) return;
        a.value = h?.response?.data?.error || h?.message || "Could not read your access to this knowledge base", ae.handleError(h?.response?.status === 401 ? "auth-expired" : "other", h);
      }
  }
  _e(e, () => {
    n();
  }, { immediate: !0 });
  const r = j(() => t.value !== null && (t.value & dt) !== 0);
  return { accessLevel: t, canWrite: r, error: a };
}
const pt = { class: "kx-shell" }, ft = { class: "kx-rail" }, mt = { class: "kx-main" }, Hs = /* @__PURE__ */ X({
  __name: "KbShell",
  setup(e) {
    return (t, a) => (c(), d("div", pt, [
      l("aside", ft, [
        pe(t.$slots, "rail")
      ]),
      l("main", mt, [
        pe(t.$slots, "default")
      ])
    ]));
  }
}), vt = { class: "kx-railhead" }, ht = { class: "kx-railhead-title" }, yt = { key: 0 }, bt = { class: "kx-railhead-acts" }, Xs = /* @__PURE__ */ X({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(e) {
    return (t, a) => (c(), d("div", vt, [
      l("span", ht, [
        U(k(e.title), 1),
        e.count !== void 0 ? (c(), d("b", yt, k(e.count), 1)) : E("", !0)
      ]),
      l("div", bt, [
        pe(t.$slots, "actions")
      ])
    ]));
  }
}), kt = ["aria-label", "title", "disabled"], Se = /* @__PURE__ */ X({
  __name: "IconButton",
  props: {
    icon: {},
    label: {},
    active: { type: Boolean },
    disabled: { type: Boolean },
    variant: { default: "plain" },
    size: { default: "md" },
    spin: { type: Boolean }
  },
  emits: ["click"],
  setup(e, { emit: t }) {
    const a = t;
    return (i, n) => (c(), d("button", {
      class: F(["kx-iconbtn", [
        e.variant === "bordered" && "bordered",
        e.variant === "danger" && "danger",
        e.size === "sm" && "sm",
        e.size === "lg" && "lg",
        e.active && "on"
      ]]),
      "aria-label": e.label,
      title: e.label,
      disabled: e.disabled,
      onClick: n[0] || (n[0] = (r) => a("click"))
    }, [
      $(o(M), {
        icon: e.icon,
        class: F(e.spin && "spin"),
        "aria-hidden": "true"
      }, null, 8, ["icon", "class"])
    ], 10, kt));
  }
}), gt = { class: "kx-search" }, _t = ["value", "placeholder"], je = /* @__PURE__ */ X({
  __name: "SearchField",
  props: {
    modelValue: {},
    placeholder: {}
  },
  emits: ["update:modelValue", "enter", "clear"],
  setup(e, { emit: t }) {
    const a = t;
    return (i, n) => (c(), d("div", gt, [
      $(o(M), {
        class: "kx-search-ico",
        icon: "tabler:search",
        "aria-hidden": "true"
      }),
      l("input", {
        class: "kx-search-input",
        type: "text",
        value: e.modelValue,
        placeholder: e.placeholder || "Search…",
        onInput: n[0] || (n[0] = (r) => a("update:modelValue", r.target.value)),
        onKeyup: n[1] || (n[1] = at((r) => a("enter"), ["enter"]))
      }, null, 40, _t),
      e.modelValue ? (c(), d("button", {
        key: 0,
        class: "kx-search-clear",
        "aria-label": "Clear",
        onClick: n[2] || (n[2] = (r) => {
          a("update:modelValue", ""), a("clear");
        })
      }, [
        $(o(M), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])) : E("", !0)
    ]));
  }
}), Js = /* @__PURE__ */ X({
  __name: "KbNotice",
  props: {
    tone: { default: "info" },
    icon: {}
  },
  setup(e) {
    const t = e, a = t.icon || {
      info: "tabler:info-circle",
      warn: "tabler:alert-triangle",
      error: "tabler:alert-circle",
      help: "tabler:bulb"
    }[t.tone];
    return (i, n) => (c(), d("div", {
      class: F(["kx-notice", e.tone])
    }, [
      $(o(M), {
        icon: o(a),
        "aria-hidden": "true"
      }, null, 8, ["icon"]),
      l("span", null, [
        pe(i.$slots, "default")
      ])
    ], 2));
  }
}), $t = ["aria-label"], wt = { class: "kx-drawer-h" }, xt = { class: "kx-drawer-title" }, Ct = { class: "kx-drawer-b" }, Qs = /* @__PURE__ */ X({
  __name: "KbDrawer",
  props: {
    open: { type: Boolean },
    title: {},
    icon: {}
  },
  emits: ["close"],
  setup(e, { emit: t }) {
    const a = e, i = t;
    function n(r) {
      r.key === "Escape" && i("close");
    }
    return _e(() => a.open, (r) => {
      r ? window.addEventListener("keydown", n) : window.removeEventListener("keydown", n);
    }), $e(() => window.removeEventListener("keydown", n)), (r, y) => (c(), we(Oe, { name: "kx-drawer" }, {
      default: Ce(() => [
        e.open ? (c(), d("div", {
          key: 0,
          class: "kx-drawer-mask",
          onClick: y[1] || (y[1] = ce((w) => i("close"), ["self"]))
        }, [
          l("aside", {
            class: "kx-drawer",
            role: "dialog",
            "aria-label": e.title
          }, [
            l("div", wt, [
              l("span", xt, [
                $(o(M), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                U(k(e.title), 1)
              ]),
              $(Se, {
                icon: "tabler:x",
                label: "Close",
                onClick: y[0] || (y[0] = (w) => i("close"))
              })
            ]),
            l("div", Ct, [
              pe(r.$slots, "default")
            ])
          ], 8, $t)
        ])) : E("", !0)
      ]),
      _: 3
    }));
  }
}), St = ["aria-label"], Et = { class: "kx-modal-h" }, Mt = { class: "kx-modal-h-ico" }, Tt = { class: "kx-modal-h-text" }, At = { class: "kx-modal-h-title" }, Lt = {
  key: 0,
  class: "kx-modal-h-sub"
}, Ut = { class: "kx-modal-body" }, It = { class: "kx-modal-foot" }, Ys = /* @__PURE__ */ X({
  __name: "KbConfirm",
  props: {
    open: { type: Boolean },
    title: {},
    subtitle: {},
    icon: { default: "tabler:alert-circle" },
    danger: { type: Boolean },
    busy: { type: Boolean },
    confirmLabel: { default: "Confirm" },
    cancelLabel: { default: "Cancel" }
  },
  emits: ["confirm", "cancel"],
  setup(e, { emit: t }) {
    const a = e, i = t;
    function n(r) {
      r.key === "Escape" && !a.busy && i("cancel");
    }
    return _e(() => a.open, (r) => {
      r ? window.addEventListener("keydown", n) : window.removeEventListener("keydown", n);
    }), $e(() => window.removeEventListener("keydown", n)), (r, y) => (c(), we(Oe, { name: "kx-modal" }, {
      default: Ce(() => [
        e.open ? (c(), d("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: y[3] || (y[3] = ce((w) => !e.busy && i("cancel"), ["self"]))
        }, [
          l("div", {
            class: F(["kx-modal", { danger: e.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": e.title
          }, [
            l("div", Et, [
              l("span", Mt, [
                $(o(M), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              l("span", Tt, [
                l("span", At, k(e.title), 1),
                e.subtitle ? (c(), d("span", Lt, k(e.subtitle), 1)) : E("", !0)
              ]),
              $(Se, {
                icon: "tabler:x",
                label: "Close",
                disabled: e.busy,
                onClick: y[0] || (y[0] = (w) => i("cancel"))
              }, null, 8, ["disabled"])
            ]),
            l("div", Ut, [
              pe(r.$slots, "default")
            ]),
            l("div", It, [
              $(Fe, {
                variant: "ghost",
                disabled: e.busy,
                onClick: y[1] || (y[1] = (w) => i("cancel"))
              }, {
                default: Ce(() => [
                  U(k(e.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              $(Fe, {
                variant: e.danger ? "danger" : "primary",
                loading: e.busy,
                disabled: e.busy,
                onClick: y[2] || (y[2] = (w) => i("confirm"))
              }, {
                default: Ce(() => [
                  U(k(e.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, St)
        ])) : E("", !0)
      ]),
      _: 3
    }));
  }
});
function Nt(e) {
  const t = T(""), a = T([]), i = T(""), n = T(""), r = T(""), y = T(null), w = T(!1), h = T(""), S = T(!1);
  let A = null;
  function I() {
    A && (clearTimeout(A), A = null), t.value = "", a.value = [], i.value = "", n.value = "", r.value = "", y.value = null, S.value = !1, h.value = "";
  }
  async function q(V = 20) {
    const B = e(), N = t.value.trim();
    if (!N || !B) {
      a.value = [], S.value = !1;
      return;
    }
    w.value = !0, h.value = "", y.value = null, n.value = "", r.value = "", S.value = !0;
    try {
      const { data: g } = await Y.get(`/api/v1/kb10/${B}/search?q=${encodeURIComponent(N)}&limit=${V}`);
      if (g?.success) {
        a.value = g.results || [], i.value = "", y.value = g.retrieval?.analysis?.status === "unavailable" ? g.retrieval.analysis : null;
        const O = g.retrieval?.rerank;
        O?.status === "degraded" && (r.value = O.reason === "length" ? "Reranking reached the model output limit. Showing retrieval order." : "Reranking could not complete. Showing retrieval order.");
      } else h.value = g?.error || "search failed";
    } catch (g) {
      h.value = g?.response?.data?.error || g?.message || "search error", ae.handleError(g?.response?.status === 401 ? "auth-expired" : "other", g);
    } finally {
      w.value = !1;
    }
  }
  async function G(V = 8) {
    const B = e(), N = t.value.trim();
    if (!N || !B) {
      a.value = [], i.value = "", S.value = !1;
      return;
    }
    w.value = !0, h.value = "", y.value = null, i.value = "", n.value = "", r.value = "", S.value = !0;
    try {
      const { data: g } = await Y.post(`/api/v1/knowledge/${B}/ask`, { query: N, limit: V });
      g?.success ? (a.value = g.results || [], g.mode === "query" ? n.value = g.answer : i.value = String(g.answer || "")) : h.value = g?.error || "ask failed";
    } catch (g) {
      const O = g?.response?.data;
      h.value = O?.error || g?.message || "ask error", ae.handleError(g?.response?.status === 401 ? "auth-expired" : "other", g);
    } finally {
      w.value = !1;
    }
  }
  function z(V = 300) {
    if (A && clearTimeout(A), !t.value.trim()) {
      a.value = [], S.value = !1;
      return;
    }
    A = setTimeout(() => q(), V);
  }
  return $e(() => {
    A && clearTimeout(A);
  }), { query: t, results: a, answer: i, queryNotice: n, rerankNotice: r, analysisUnavailable: y, loading: w, error: h, performed: S, run: q, ask: G, runDebounced: z, clear: I };
}
function Ue(e) {
  return e == null ? "" : `${Math.round(e * 100)}%`;
}
const Rt = {
  key: 0,
  class: "kc-search-pop"
}, Dt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Ft = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, Pt = {
  key: 2,
  class: "kc-search-state err"
}, jt = {
  key: 3,
  class: "kc-search-hits"
}, qt = ["onMousedown"], Bt = { class: "kc-search-hit-h" }, Ot = {
  key: 0,
  class: "kc-search-r-doc"
}, zt = { class: "kc-search-hit-kind" }, Vt = {
  key: 1,
  class: "kc-search-hit-score"
}, Wt = { class: "kc-search-hit-body" }, Kt = {
  key: 4,
  class: "kc-search-state"
}, Gt = {
  key: 5,
  class: "kc-search-state"
}, Ht = {
  key: 1,
  class: "kc-search-panel"
}, Xt = { class: "kc-search-bar" }, Jt = {
  key: 0,
  class: "kc-search-modes"
}, Qt = { class: "kc-search-field" }, Yt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Zt = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, ea = {
  key: 2,
  class: "kc-search-state",
  role: "status"
}, ta = {
  key: 3,
  class: "kc-search-err"
}, aa = {
  key: 4,
  class: "kc-search-skel"
}, sa = {
  key: 0,
  class: "kc-ans"
}, na = { class: "kc-ans-h" }, oa = { class: "kc-ans-body" }, ia = {
  key: 0,
  class: "kc-ans-sim"
}, la = { class: "kc-search-results" }, ra = {
  key: 0,
  class: "kc-search-results-h"
}, ca = ["onClick"], ua = { class: "kc-search-r-h" }, da = {
  key: 0,
  class: "kc-search-r-doc"
}, pa = { class: "kc-search-hit-kind" }, fa = {
  key: 1,
  class: "kc-search-r-llm"
}, ma = {
  key: 2,
  class: "kc-search-hit-score"
}, va = { class: "kc-search-r-body" }, ha = {
  key: 0,
  class: "kc-search-r-open"
}, ya = {
  key: 6,
  class: "kc-search-zero"
}, ba = {
  key: 7,
  class: "kc-search-zero"
}, ka = { class: "kc-search-zero-t" }, Zs = /* @__PURE__ */ X({
  __name: "KbSearch",
  props: {
    kbId: {},
    layout: { default: "panel" },
    ask: { type: Boolean },
    placeholder: {}
  },
  emits: ["open", "close"],
  setup(e, { emit: t }) {
    const a = e, i = t, { query: n, results: r, answer: y, queryNotice: w, rerankNotice: h, analysisUnavailable: S, loading: A, error: I, performed: q, run: G, ask: z, runDebounced: V, clear: B } = Nt(() => a.kbId), N = T("search"), g = T(!1), O = T(""), W = j(() => a.layout === "panel" && a.ask && N.value === "ask"), J = j(() => W.value && !w.value), ue = j(() => A.value ? "tabler:hourglass" : W.value ? "tabler:sparkles" : "tabler:arrow-right"), Z = j(() => r.value[0]), Q = j(() => J.value ? r.value.slice(1) : r.value), fe = j(() => a.layout === "rail" && g.value && n.value.trim() !== "" && (A.value || q.value || !!I.value));
    function H() {
      n.value.trim() && (O.value = n.value.trim(), W.value ? z(8) : G(20));
    }
    function R() {
      a.layout === "rail" && V(300);
    }
    function me(P) {
      N.value = P, q.value && n.value.trim() && H();
    }
    function ee(P) {
      i("open", P), a.layout === "rail" && (B(), g.value = !1);
    }
    return (P, x) => e.layout === "rail" ? (c(), d("div", {
      key: 0,
      class: "kc-search-rail",
      onFocusin: x[2] || (x[2] = (C) => g.value = !0),
      onFocusout: x[3] || (x[3] = (C) => g.value = !1)
    }, [
      $(je, {
        modelValue: o(n),
        "onUpdate:modelValue": [
          x[0] || (x[0] = (C) => De(n) ? n.value = C : null),
          R
        ],
        placeholder: e.placeholder || "Search…",
        onEnter: x[1] || (x[1] = (C) => o(G)(20)),
        onClear: o(B)
      }, null, 8, ["modelValue", "placeholder", "onClear"]),
      fe.value ? (c(), d("div", Rt, [
        o(S) ? (c(), d("p", Dt, "Showing direct matches. No model is assigned to " + k(o(S).model) + ".", 1)) : E("", !0),
        o(h) ? (c(), d("p", Ft, k(o(h)), 1)) : E("", !0),
        o(I) ? (c(), d("div", Pt, [
          $(o(M), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          l("span", null, k(o(I)), 1)
        ])) : o(r).length ? (c(), d("div", jt, [
          (c(!0), d(ne, null, de(o(r), (C) => (c(), d("button", {
            key: C.id,
            class: "kc-search-hit",
            onMousedown: ce((oe) => ee(C), ["prevent"])
          }, [
            l("span", Bt, [
              o(xe)(C) ? (c(), d("span", Ot, [
                $(o(M), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                U(k(o(xe)(C)), 1)
              ])) : E("", !0),
              l("span", zt, k(C.node_type || "result"), 1),
              C.similarity != null ? (c(), d("span", Vt, k(o(Ue)(C.similarity)), 1)) : E("", !0)
            ]),
            l("span", Wt, k(o(Le)(C.content, 160)), 1)
          ], 40, qt))), 128))
        ])) : o(q) && !o(A) ? (c(), d("div", Kt, [
          $(o(M), {
            icon: "tabler:search-off",
            "aria-hidden": "true"
          }),
          x[9] || (x[9] = l("span", null, "No passages matched.", -1))
        ])) : o(A) ? (c(), d("div", Gt, [
          $(o(M), {
            icon: "tabler:hourglass",
            class: "kc-search-busy-ico",
            "aria-hidden": "true"
          }),
          x[10] || (x[10] = l("span", null, "Searching…", -1))
        ])) : E("", !0)
      ])) : E("", !0)
    ], 32)) : (c(), d("div", Ht, [
      l("div", Xt, [
        e.ask ? (c(), d("div", Jt, [
          l("button", {
            class: F(["kc-search-mode", { on: N.value === "search" }]),
            onClick: x[4] || (x[4] = (C) => me("search"))
          }, [
            $(o(M), {
              icon: "tabler:search",
              "aria-hidden": "true"
            }),
            x[11] || (x[11] = U(" Search ", -1))
          ], 2),
          l("button", {
            class: F(["kc-search-mode", { on: N.value === "ask" }]),
            onClick: x[5] || (x[5] = (C) => me("ask"))
          }, [
            $(o(M), {
              icon: "tabler:message-question",
              "aria-hidden": "true"
            }),
            x[12] || (x[12] = U(" Ask ", -1))
          ], 2)
        ])) : E("", !0),
        l("div", Qt, [
          $(je, {
            modelValue: o(n),
            "onUpdate:modelValue": x[6] || (x[6] = (C) => De(n) ? n.value = C : null),
            placeholder: W.value ? "Ask this knowledge base a question…" : "Search every indexed passage…",
            onEnter: H
          }, null, 8, ["modelValue", "placeholder"])
        ]),
        $(Se, {
          icon: ue.value,
          label: W.value ? "Ask" : "Search",
          variant: "bordered",
          active: o(A),
          disabled: !o(n).trim() || o(A),
          onClick: H
        }, null, 8, ["icon", "label", "active", "disabled"]),
        $(Se, {
          icon: "tabler:x",
          label: "Close search",
          onClick: x[7] || (x[7] = (C) => i("close"))
        })
      ]),
      o(S) ? (c(), d("p", Yt, "Showing direct matches. No model is assigned to " + k(o(S).model) + ".", 1)) : E("", !0),
      o(h) ? (c(), d("p", Zt, k(o(h)), 1)) : E("", !0),
      o(w) ? (c(), d("p", ea, k(o(w)), 1)) : E("", !0),
      o(I) ? (c(), d("div", ta, [
        $(o(M), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        l("span", null, k(o(I)), 1)
      ])) : o(A) ? (c(), d("div", aa, [
        (c(), d(ne, null, de(3, (C) => l("div", {
          key: C,
          class: "kc-search-skel-row"
        })), 64))
      ])) : o(r).length ? (c(), d(ne, { key: 5 }, [
        J.value ? (c(), d("div", sa, [
          l("div", na, [
            $(o(M), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            U(" " + k(o(y) ? "Answer" : "Best match") + ' for "' + k(O.value) + '"', 1)
          ]),
          l("p", oa, k(o(y) || o(Le)(Z.value?.content, 700)), 1),
          Z.value?.parent_id ? (c(), d("button", {
            key: 0,
            class: "kc-ans-src",
            onClick: x[8] || (x[8] = (C) => ee(Z.value))
          }, [
            $(o(M), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            x[13] || (x[13] = U(" Open source document ", -1)),
            Z.value?.similarity != null ? (c(), d("span", ia, k(o(Ue)(Z.value?.similarity)), 1)) : E("", !0)
          ])) : E("", !0)
        ])) : E("", !0),
        l("div", la, [
          J.value && Q.value.length ? (c(), d("div", ra, "Sources")) : E("", !0),
          (c(!0), d(ne, null, de(Q.value, (C) => (c(), d("button", {
            key: C.id,
            class: F(["kc-search-result", { link: !!C.parent_id }]),
            onClick: (oe) => ee(C)
          }, [
            l("div", ua, [
              o(xe)(C) ? (c(), d("span", da, [
                $(o(M), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                U(k(o(xe)(C)), 1)
              ])) : E("", !0),
              l("span", pa, k(C.node_type || "passage"), 1),
              C.llm_score != null ? (c(), d("span", fa, "Relevance " + k(Math.round(C.llm_score)), 1)) : E("", !0),
              C.similarity != null ? (c(), d("span", ma, k(o(Ue)(C.similarity)), 1)) : E("", !0)
            ]),
            l("p", va, k(o(Le)(C.content, 360)), 1),
            C.parent_id ? (c(), d("span", ha, [
              $(o(M), {
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              }),
              x[14] || (x[14] = U(" Open document", -1))
            ])) : E("", !0)
          ], 10, ca))), 128))
        ])
      ], 64)) : o(q) ? (c(), d("div", ya, [
        $(o(M), {
          icon: "tabler:search-off",
          "aria-hidden": "true"
        }),
        x[15] || (x[15] = l("div", { class: "kc-search-zero-t" }, "No matches", -1)),
        x[16] || (x[16] = l("div", { class: "kc-search-zero-s" }, "Try different terms or rephrase your question.", -1))
      ])) : (c(), d("div", ba, [
        $(o(M), {
          icon: W.value ? "tabler:message-question" : "tabler:search",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        l("div", ka, k(W.value ? "Ask your knowledge base" : "Search your knowledge base"), 1)
      ]))
    ]));
  }
}), ga = {
  key: 0,
  class: "kp-pill-dot",
  "aria-hidden": "true"
}, en = /* @__PURE__ */ X({
  __name: "StatusPill",
  props: {
    severity: { default: "secondary" },
    icon: {},
    dot: { type: Boolean }
  },
  setup(e) {
    return (t, a) => (c(), d("span", {
      class: F(["kp-pill", `kp-pill-${e.severity}`])
    }, [
      e.dot ? (c(), d("span", ga)) : e.icon ? (c(), we(o(M), {
        key: 1,
        icon: e.icon,
        "aria-hidden": "true"
      }, null, 8, ["icon"])) : E("", !0),
      pe(t.$slots, "default")
    ], 2));
  }
}), _a = {
  key: 0,
  class: "kb-menu-title"
}, $a = {
  key: 0,
  class: "kb-menu-sep",
  role: "separator"
}, wa = ["disabled", "onClick"], tn = /* @__PURE__ */ X({
  __name: "NodeMenu",
  props: {
    open: { type: Boolean },
    x: {},
    y: {},
    title: {},
    items: {}
  },
  emits: ["pick", "close"],
  setup(e, { emit: t }) {
    const a = e, i = t, n = j(() => {
      const h = a.items.filter((G) => !G.divider).length, S = a.items.filter((G) => G.divider).length, A = (a.title ? 30 : 0) + 10 + h * 34 + S * 9, I = Math.max(8, Math.min(a.x, window.innerWidth - 224 - 8)), q = Math.max(8, Math.min(a.y, window.innerHeight - A - 8));
      return { left: `${I}px`, top: `${q}px`, width: "224px" };
    });
    function r(w) {
      w.key === "Escape" && i("close");
    }
    ze(() => window.addEventListener("keydown", r)), $e(() => window.removeEventListener("keydown", r));
    function y(w) {
      w.disabled || w.divider || (i("pick", w.id), i("close"));
    }
    return (w, h) => e.open ? (c(), d("div", {
      key: 0,
      class: "kb-menu-backdrop",
      onMousedown: h[2] || (h[2] = (S) => i("close")),
      onContextmenu: h[3] || (h[3] = ce((S) => i("close"), ["prevent"])),
      onWheel: h[4] || (h[4] = ce((S) => i("close"), ["prevent"]))
    }, [
      l("div", {
        class: "kb-menu",
        style: st(n.value),
        role: "menu",
        onMousedown: h[0] || (h[0] = ce(() => {
        }, ["stop"])),
        onContextmenu: h[1] || (h[1] = ce(() => {
        }, ["prevent", "stop"]))
      }, [
        e.title ? (c(), d("div", _a, k(e.title), 1)) : E("", !0),
        (c(!0), d(ne, null, de(e.items, (S, A) => (c(), d(ne, {
          key: S.id + ":" + A
        }, [
          S.divider ? (c(), d("div", $a)) : (c(), d("button", {
            key: 1,
            class: F(["kb-menu-item", { danger: S.danger, disabled: S.disabled }]),
            disabled: S.disabled,
            role: "menuitem",
            onClick: (I) => y(S)
          }, [
            S.icon ? (c(), we(o(M), {
              key: 0,
              icon: S.icon,
              class: "kb-menu-ic",
              "aria-hidden": "true"
            }, null, 8, ["icon"])) : E("", !0),
            l("span", null, k(S.label), 1)
          ], 10, wa))
        ], 64))), 128))
      ], 36)
    ], 32)) : E("", !0);
  }
}), xa = { class: "kx-empty kx-empty-spacious" }, Ca = { class: "kx-empty-title" }, Sa = {
  key: 0,
  class: "kx-empty-sub"
}, an = /* @__PURE__ */ X({
  __name: "EmptyState",
  props: {
    icon: {},
    title: {},
    hint: {},
    cta: {},
    ctaIcon: {},
    tone: {}
  },
  emits: ["cta"],
  setup(e, { emit: t }) {
    const a = t;
    return (i, n) => (c(), d("div", xa, [
      l("div", {
        class: F(["kx-empty-ico", e.tone === "muted" ? "muted" : "primary"])
      }, [
        $(o(M), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ], 2),
      l("div", Ca, k(e.title), 1),
      e.hint ? (c(), d("div", Sa, k(e.hint), 1)) : E("", !0),
      e.cta ? (c(), d("button", {
        key: 1,
        class: "kx-btn kx-btn-primary kx-empty-cta",
        onClick: n[0] || (n[0] = (r) => a("cta"))
      }, [
        e.ctaIcon ? (c(), we(o(M), {
          key: 0,
          icon: e.ctaIcon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : E("", !0),
        U(" " + k(e.cta), 1)
      ])) : E("", !0)
    ]));
  }
}), Ke = /* @__PURE__ */ new Set([
  "pdf",
  "docx",
  "doc",
  "pptx",
  "ppt",
  "xlsx",
  "xls",
  "rtf",
  "odt",
  "ods",
  "odp",
  "epub"
]), Ge = /* @__PURE__ */ new Set([
  "txt",
  "md",
  "markdown",
  "html",
  "htm",
  "css",
  "js",
  "json",
  "xml",
  "py",
  "lua",
  "rb",
  "php",
  "java",
  "c",
  "cpp",
  "cs",
  "go",
  "sh",
  "bat",
  "ps1",
  "yml",
  "yaml",
  "toml",
  "sql",
  "csv",
  "tsv"
]), He = /* @__PURE__ */ new Set([
  "application/pdf",
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
  "application/msword",
  "application/vnd.openxmlformats-officedocument.presentationml.presentation",
  "application/vnd.ms-powerpoint",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
  "application/vnd.ms-excel",
  "application/rtf",
  "application/vnd.oasis.opendocument.text",
  "application/vnd.oasis.opendocument.spreadsheet",
  "application/vnd.oasis.opendocument.presentation",
  "application/epub+zip"
]), Xe = /* @__PURE__ */ new Set([
  "application/json",
  "application/javascript",
  "application/xml"
]), Ea = [
  ...Array.from(Ke),
  ...Array.from(Ge)
].map((e) => `.${e}`), Ma = [
  ...Ea,
  "text/*",
  ...Array.from(Xe),
  ...Array.from(He)
].join(","), Ta = "This file type is not supported for knowledge ingestion. Use text, Markdown, CSV, JSON, HTML, PDF, or Office documents.";
function Aa(e) {
  const t = String(e || "").toLowerCase().split("/").pop() || "", a = t.lastIndexOf(".");
  return a >= 0 ? t.slice(a + 1) : "";
}
function La(e) {
  const t = String(e.type || "").toLowerCase();
  if (t.startsWith("text/") || He.has(t) || Xe.has(t)) return !0;
  const a = Aa(e.name);
  return Ke.has(a) || Ge.has(a);
}
const qe = ["uploading", "processing", "retrying"], Be = ["error", "failed", "enqueue_failed"], Ua = ["pending", "uploaded", "queued", "processing"], Ie = "Upload could not be confirmed. Retry this file to continue.";
function Ia(e, t) {
  const a = T([]), i = T(!1), n = T(""), r = T("");
  let y = 0;
  const w = (s) => `${s}${++y}`, h = /* @__PURE__ */ new Map(), S = /* @__PURE__ */ new Map(), A = [];
  let I, q = !1;
  const G = j(() => i.value || a.value.some((s) => qe.includes(s.status)));
  function z() {
    n.value = "", r.value = "";
  }
  function V() {
    h.clear();
    for (const s of S.values()) s();
    I !== void 0 && clearTimeout(I), I = void 0, q = !1;
    for (const s of A.splice(0)) clearTimeout(s);
    a.value = [];
  }
  function B() {
    a.value = a.value.filter((s) => s.status !== "done");
  }
  function N(s, u) {
    a.value = a.value.map((f) => f.key === s ? { ...f, ...u } : f);
  }
  function g(s) {
    return a.value.find((u) => u.key === s && u.targetKb === e());
  }
  function O(s) {
    return s.status === "error" && s.targetKb === e() && !s.needsFileSelection && (!!s.uuid || h.has(s.key));
  }
  function W() {
    for (const s of A.splice(0)) clearTimeout(s);
    for (const s of [2500, 8e3, 2e4]) A.push(setTimeout(() => t(!1), s));
  }
  function J() {
    const s = a.value.filter((u) => u.status === "done").length;
    n.value = s > 1 ? `Added ${s} items to the library.` : "Added to the library.";
  }
  function ue() {
    return a.value.some((s) => s.targetKb && qe.includes(s.status));
  }
  function Z() {
    !q || ue() || (q = !1, I !== void 0 && clearTimeout(I), I = void 0, t(!1), W());
  }
  function Q(s, u, f = !1) {
    g(s) && (N(s, { status: "error", error: u, needsFileSelection: f }), Z());
  }
  function fe(s) {
    const u = a.value.find((f) => f.key === s);
    !u || u.status === "done" || (N(s, { status: "done", error: void 0 }), J(), q = !0, ue() && I === void 0 && (I = setTimeout(() => {
      I = void 0, t(!1);
    }, 2500)), Z());
  }
  function H(s, u) {
    a.value = [...a.value, { key: w("q"), name: s, uuid: u, status: "done" }], J(), t(!0), W();
  }
  function R(s) {
    return !!s && typeof s == "object" && !Array.isArray(s);
  }
  function me(s) {
    const u = R(s) ? s : {};
    return String(u.topic || "");
  }
  function ee(s) {
    const u = R(s) ? s : {}, f = [
      u,
      R(u.data) ? u.data : null,
      R(u.payload) ? u.payload : null,
      R(u.detail) ? u.detail : null
    ].filter(Boolean);
    for (const v of f)
      if (typeof v.uuid == "string" && typeof v.status == "string") return v;
    return {};
  }
  function P(s, u) {
    if (!R(s)) return u;
    const f = s.details;
    return (R(f) ? [f.details, f.message, f.error, s.error] : [f, s.error]).find((_) => typeof _ == "string" && !!_.trim()) || u;
  }
  function x(s) {
    return `/api/v1/uploads/${encodeURIComponent(s)}`;
  }
  async function C(s) {
    try {
      const { data: u } = await Y.get(x(s)), f = R(u?.upload) ? u.upload : R(u) ? u : {};
      if (f.uuid !== s || typeof f.status != "string") throw new Error(Ie);
      return f;
    } catch (u) {
      if (u?.response?.status === 404) return;
      throw u;
    }
  }
  function oe(s, u, f, v = !1) {
    if (!g(s)) return;
    h.delete(s), S.get(s)?.(), N(s, { status: "processing", error: void 0, needsFileSelection: !1 });
    const _ = `upload:${u}`, L = [];
    let le, te = v;
    function D() {
      S.delete(s), le?.();
      for (const K of L) clearTimeout(K);
    }
    function be(K, re = !1) {
      if (S.get(s) !== D || !g(s)) return;
      const Ae = String(K.status);
      Ua.includes(Ae) && (te = !1), Be.includes(Ae) && (!te || re) ? (D(), Q(s, String(K.error || K.error_details || "File processing failed"))) : Ae === "completed" && (D(), fe(s));
    }
    async function Te(K = !1) {
      try {
        const re = await C(u);
        re && be(re, K);
      } catch {
      }
    }
    if (S.set(s, D), f && be(f), !S.has(s)) return;
    const Re = Ve("@message", (K) => {
      if (me(K) !== _) return;
      const re = ee(K);
      re.uuid === u && (v && re.status !== "completed" ? Te() : be(re));
    });
    typeof Re == "function" && (le = Re), f || Te();
    for (const K of [1500, 5e3, 15e3]) L.push(setTimeout(() => {
      Te(K === 15e3);
    }, K));
  }
  function Ee(s) {
    const u = s.meta || {};
    String(u.status || "") === "error" && (r.value = String(u.last_error || "Embedding failed"));
  }
  let ie = null, ve = 0;
  function Me(s) {
    const u = ++ve;
    if (ie && (ie(), ie = null), !s) return;
    const f = ut(s, Ee);
    if (u !== ve) {
      f && f();
      return;
    }
    ie = f;
  }
  _e(() => e(), (s) => {
    Me(s);
  }, { immediate: !0 }), $e(() => {
    V(), ve++, ie && ie();
  });
  async function b(s, u, f, v = !1) {
    try {
      const _ = await C(u);
      if (_) {
        oe(s, u, _);
        return;
      }
    } catch {
    }
    Q(s, f, v);
  }
  async function p(s, u, f, v) {
    N(s, { status: "uploading", error: void 0 });
    try {
      const _ = new FormData();
      _.append("file", f), _.append("upload_token", v);
      const { data: L } = await Y.post("/api/v1/uploads", _, {
        headers: { "Content-Type": "multipart/form-data" }
      });
      L?.success && L.uuid === u ? oe(s, u) : await b(s, u, P(L, Ie));
    } catch (_) {
      const L = _?.response?.data, le = _?.response?.status, te = le === 400, D = P(L, _?.message || "Upload failed");
      te && h.delete(s), await b(
        s,
        u,
        te ? `${D}. Select this file again to start a new upload.` : D,
        te
      ), le === 401 && ae.handleError("auth-expired", _);
    }
  }
  async function m(s, u) {
    const f = h.get(s);
    if (f)
      try {
        const { data: v } = await Y.post(`/api/v1/knowledge/${encodeURIComponent(u)}/upload-token`);
        if (!g(s)) return;
        if (!v?.success || typeof v.upload_token != "string" || !v.upload_token || typeof v.upload_id != "string" || !v.upload_id) {
          Q(s, P(v, "Could not get an upload token and file ID"));
          return;
        }
        f.token = v.upload_token, N(s, { uuid: v.upload_id }), await p(s, v.upload_id, f.file, v.upload_token);
      } catch (v) {
        Q(s, P(v?.response?.data, v?.message || "Could not get an upload token")), v?.response?.status === 401 && ae.handleError("auth-expired", v);
      }
  }
  async function he(s) {
    const u = g(s);
    if (!u?.targetKb || !O(u)) return;
    const f = u.uuid;
    if (!f) {
      N(s, { status: "uploading", error: void 0 }), await m(s, u.targetKb);
      return;
    }
    N(s, { status: "retrying", error: void 0 });
    try {
      const v = await C(f);
      if (!g(s)) return;
      if (v)
        if (!Be.includes(String(v.status)))
          oe(s, f, v);
        else {
          h.delete(s);
          const { data: _ } = await Y.post(`${x(f)}/retry`);
          _?.success && _.upload_id === f ? oe(s, f, void 0, !0) : await b(s, f, _?.error || "Could not retry file processing");
        }
      else {
        const _ = h.get(s);
        _?.token ? await p(s, f, _.file, _.token) : Q(s, "Upload not found. Select this file again to start a new upload.", !0);
      }
    } catch (v) {
      await b(s, f, v?.response?.data?.error || Ie), v?.response?.status === 401 && ae.handleError("auth-expired", v);
    }
  }
  function Ne(s) {
    const u = e();
    if (u) {
      z();
      for (const f of Array.from(s)) {
        if (!La(f)) {
          r.value = Ta;
          continue;
        }
        const v = w("f");
        h.set(v, { file: f }), a.value = [...a.value, { key: v, name: f.name, targetKb: u, status: "uploading" }], m(v, u);
      }
    }
  }
  function Qe(s) {
    Ne([s]);
  }
  async function Ye(s = 100, u = 0) {
    const { data: f } = await Y.get(`/api/v1/uploads/list?limit=${s}&offset=${u}`), _ = (Array.isArray(f?.uploads) ? f.uploads : []).map((L) => ({
      uuid: String(L.uuid),
      filename: String(L.filename || L.meta && L.meta.filename || L.uuid),
      mime_type: L.mime_type,
      size: L.size,
      status: L.status,
      created_at: L.created_at
    }));
    return { uploads: _, total: Number(f?.meta?.total ?? _.length) };
  }
  async function Ze(s, u) {
    const f = e();
    if (!(!f || !s.length)) {
      z(), i.value = !0;
      try {
        const { data: v } = await Y.post(`/api/v1/knowledge/${f}/ingest-upload`, {
          upload_ids: s.map((D) => D.uuid),
          ...u ? { reingest: !0 } : {}
        }, u ? { headers: { "Idempotency-Key": u } } : void 0);
        if (u && v?.reingest !== !0) {
          r.value = "Re-ingest requires an updated Knowledge service";
          return;
        }
        const _ = Array.isArray(v?.results) ? v.results : [], L = (D) => s.find((be) => be.uuid === D)?.name || D;
        let le = !1;
        for (const D of _)
          D?.success && (le = !0, H(L(String(D.upload_id)), String(D.upload_id)));
        const te = u ? _.find((D) => D?.success === !1) : void 0;
        (te || !le) && (r.value = te?.error || v?.error || "Could not ingest the selected uploads");
      } catch (v) {
        r.value = v?.response?.data?.error || v?.message || "Ingest error", ae.handleError(v?.response?.status === 401 ? "auth-expired" : "other", v);
      } finally {
        i.value = !1;
      }
    }
  }
  async function et(s, u, f) {
    const v = e();
    if (!(!s.trim() || !v)) {
      z(), i.value = !0;
      try {
        const _ = u.trim() ? { title: u.trim() } : void 0, { data: L } = await Y.post(`/api/v1/knowledge/${v}/ingest`, { content: s, content_type: f, metadata: _ });
        L?.success ? H(u.trim() || "Pasted text") : r.value = L?.error || "Ingestion failed";
      } catch (_) {
        r.value = _?.response?.data?.error || _?.message || "Ingestion error", ae.handleError(_?.response?.status === 401 ? "auth-expired" : "other", _);
      } finally {
        i.value = !1;
      }
    }
  }
  async function tt(s, u) {
    const f = e(), v = s.trim();
    if (!v || !f) return !1;
    z(), i.value = !0;
    try {
      const { data: _ } = await Y.post(`/api/v1/kb10/${f}/documents`, {
        title: v,
        content: u,
        content_type: "text/markdown"
      });
      return _?.success ? (t(!0), W(), !0) : (r.value = _?.error || "Could not create document", !1);
    } catch (_) {
      return r.value = _?.response?.data?.error || _?.message || "Could not create document", ae.handleError(_?.response?.status === 401 ? "auth-expired" : "other", _), !1;
    } finally {
      i.value = !1;
    }
  }
  return {
    items: a,
    busy: G,
    okMsg: j(() => n.value),
    errMsg: j(() => r.value),
    reset: z,
    clearItems: V,
    clearDone: B,
    uploadFile: Qe,
    uploadFiles: Ne,
    canRetry: O,
    retryFile: he,
    listMyUploads: Ye,
    ingestExistingUploads: Ze,
    ingestText: et,
    createDocument: tt
  };
}
const Na = /* @__PURE__ */ new Set(["http:", "https:", "mailto:"]), Ra = /^data:image\/(png|jpeg|jpg|gif|webp);base64,[a-z0-9+/=\s]+$/i;
function Je(e) {
  let t = "";
  for (let a = 0; a < e.length; a++) {
    const i = e.charCodeAt(a);
    i >= 32 && i !== 127 && (t += e[a]);
  }
  return t.trim();
}
function Da(e) {
  const t = Je(e);
  if (!t) return !1;
  if (t.startsWith("#") || t.startsWith("/") && !t.startsWith("//")) return !0;
  const a = t.match(/^([a-z][a-z0-9+.-]*:)/i);
  return a ? Na.has(a[1].toLowerCase()) : !t.startsWith("//");
}
function Fa(e) {
  const t = Je(e);
  if (!t) return !1;
  if (t.startsWith("/") && !t.startsWith("//")) return !0;
  if (t.toLowerCase().startsWith("data:")) return Ra.test(t);
  const a = t.match(/^([a-z][a-z0-9+.-]*:)/i);
  if (!a) return !t.startsWith("//");
  const i = a[1].toLowerCase();
  return i === "http:" || i === "https:";
}
function Pa(e) {
  if (!e) return "";
  let t = e.replace(/\r\n/g, `
`).replace(/\r/g, `
`);
  return t = t.replace(/<\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*>[\s\S]*?<\s*\/\s*\1\s*>/gi, ""), t = t.replace(/<\s*\/?\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*\/?>/gi, ""), t = t.replace(/(<[a-z][^>]*?)\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, "$1"), t = t.replace(/!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (a, i, n, r) => Fa(n) ? r ? `![${i}](${n} "${r}")` : `![${i}](${n})` : i ? `[blocked image: ${i}]` : ""), t = t.replace(/(^|[^!])\[([^\]]+)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (a, i, n, r, y) => Da(r) ? y ? `${i}[${n}](${r} "${y}")` : `${i}[${n}](${r})` : `${i}${n}`), t;
}
const ja = { class: "ap" }, qa = {
  class: "ap-modes",
  role: "tablist"
}, Ba = ["aria-selected", "onClick"], Oa = {
  key: 0,
  class: "ap-msg err"
}, za = {
  key: 1,
  class: "ap-pane"
}, Va = ["accept"], Wa = {
  key: 2,
  class: "ap-pane"
}, Ka = { class: "ap-form" }, Ga = { class: "ap-field" }, Ha = { class: "ap-field" }, Xa = { class: "ap-label-row" }, Ja = {
  key: 0,
  class: "ap-count"
}, Qa = { class: "ap-actions" }, Ya = { class: "ap-hint" }, Za = ["disabled"], es = {
  key: 3,
  class: "ap-pane"
}, ts = { class: "ap-uploads-bar" }, as = ["disabled"], ss = ["disabled"], ns = {
  key: 0,
  class: "ap-uploads-state"
}, os = {
  key: 1,
  class: "ap-uploads-state err"
}, is = {
  key: 2,
  class: "ap-uploads-state"
}, ls = {
  key: 3,
  class: "ap-uploads"
}, rs = ["aria-pressed", "onClick"], cs = { class: "ap-upload-main" }, us = { class: "ap-upload-name" }, ds = { class: "ap-upload-meta" }, ps = {
  key: 0,
  class: "mono"
}, fs = { key: 1 }, ms = {
  key: 4,
  class: "ap-pane"
}, vs = { class: "ap-form" }, hs = { class: "ap-grid2" }, ys = { class: "ap-field" }, bs = ["placeholder"], ks = { class: "ap-field" }, gs = { class: "ap-field" }, _s = { class: "ap-label-row" }, $s = {
  key: 0,
  class: "ap-count"
}, ws = ["placeholder"], xs = { class: "ap-actions" }, Cs = { class: "ap-hint" }, Ss = ["disabled"], Es = {
  key: 5,
  class: "ap-items"
}, Ms = { class: "ap-items-h" }, Ts = { class: "ap-items-list" }, As = ["title"], Ls = { class: "ap-item-status" }, Us = ["aria-label", "onClick"], sn = /* @__PURE__ */ X({
  __name: "AddPanel",
  props: {
    kbId: {},
    noun: {}
  },
  emits: ["changed"],
  setup(e, { emit: t }) {
    const a = e, i = t, n = Ia(() => a.kbId, (b) => i("changed", b)), r = T("file"), y = [
      { id: "file", label: "Upload files", icon: "tabler:cloud-upload" },
      { id: "doc", label: "New document", icon: "tabler:file-plus" },
      { id: "text", label: "Paste text", icon: "tabler:text-plus" },
      { id: "uploads", label: "My uploads", icon: "tabler:folder" }
    ], w = j(() => a.noun || "content");
    function h(b) {
      n.reset(), r.value = b, b === "uploads" && ue();
    }
    const S = T(null), A = T(!1);
    function I() {
      S.value?.click();
    }
    function q(b) {
      const p = b.target.files;
      p?.length && n.uploadFiles(p), S.value && (S.value.value = "");
    }
    function G(b) {
      b.preventDefault(), A.value = !1;
      const p = b.dataTransfer?.files;
      p?.length && n.uploadFiles(p);
    }
    const z = T([]), V = T(!1), B = T(""), N = T(""), g = T({}), O = T(), W = j(() => {
      const b = N.value.trim().toLowerCase();
      return b ? z.value.filter((p) => p.filename.toLowerCase().includes(b)) : z.value;
    }), J = j(() => Object.values(g.value).filter(Boolean).length);
    async function ue() {
      V.value = !0, B.value = "";
      try {
        const { uploads: b } = await n.listMyUploads(200, 0);
        z.value = b;
      } catch (b) {
        B.value = b?.message || "Could not load your uploads";
      } finally {
        V.value = !1;
      }
    }
    function Z(b) {
      g.value = { ...g.value, [b]: !g.value[b] };
    }
    async function Q(b = !1) {
      const p = z.value.filter((m) => g.value[m.uuid]).map((m) => ({ uuid: m.uuid, name: m.filename }));
      if (p.length) {
        if (b) {
          const m = JSON.stringify([a.kbId, ...p.map(({ uuid: he }) => he)]);
          O.value?.selection !== m && (O.value = { selection: m, key: crypto.randomUUID() }), await n.ingestExistingUploads(p, O.value.key);
        } else
          await n.ingestExistingUploads(p);
        n.errMsg.value || (g.value = {}, O.value = void 0);
      }
    }
    function fe(b) {
      return !b || b <= 0 ? "" : b < 1024 ? `${b} B` : b < 1024 * 1024 ? `${(b / 1024).toFixed(0)} KB` : `${(b / 1024 / 1024).toFixed(1)} MB`;
    }
    const H = T(""), R = T("");
    async function me() {
      const b = H.value.trim();
      if (!b || n.busy.value) return;
      await n.createDocument(b, Pa(R.value)) && (H.value = "", R.value = "");
    }
    const ee = T(""), P = T(""), x = T("text/plain"), C = j(() => P.value.length);
    async function oe() {
      P.value.trim() && (await n.ingestText(P.value, ee.value, x.value), n.errMsg.value || (P.value = "", ee.value = ""));
    }
    const Ee = {
      uploading: "Uploading…",
      processing: "Processing…",
      retrying: "Retrying…",
      done: "Added",
      error: "Failed"
    };
    function ie(b) {
      return b === "done" ? "tabler:circle-check" : b === "error" ? "tabler:alert-circle" : "tabler:loader-2";
    }
    const ve = j(() => [
      ...n.items.value.filter((b) => b.status === "error"),
      ...n.items.value.filter((b) => b.status !== "error")
    ]), Me = j(() => n.items.value.some((b) => b.status === "done"));
    return ze(() => {
      r.value === "uploads" && ue();
    }), _e(() => a.kbId, () => {
      n.clearItems(), n.reset();
    }), (b, p) => (c(), d("div", ja, [
      l("div", qa, [
        (c(), d(ne, null, de(y, (m) => l("button", {
          key: m.id,
          class: F(["ap-mode", { on: r.value === m.id }]),
          role: "tab",
          "aria-selected": r.value === m.id,
          onClick: (he) => h(m.id)
        }, [
          $(o(M), {
            icon: m.icon,
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          l("span", null, k(m.label), 1)
        ], 10, Ba)), 64))
      ]),
      o(n).errMsg.value ? (c(), d("div", Oa, [
        $(o(M), { icon: "tabler:alert-circle" }),
        U(k(o(n).errMsg.value), 1)
      ])) : E("", !0),
      r.value === "file" ? (c(), d("section", za, [
        l("input", {
          ref_key: "fileInput",
          ref: S,
          type: "file",
          class: "ap-file",
          multiple: "",
          accept: o(Ma),
          onChange: q
        }, null, 40, Va),
        l("button", {
          type: "button",
          class: F(["ap-drop", { over: A.value }]),
          onClick: I,
          onDragover: p[0] || (p[0] = ce((m) => A.value = !0, ["prevent"])),
          onDragleave: p[1] || (p[1] = (m) => A.value = !1),
          onDrop: G
        }, [
          $(o(M), {
            icon: "tabler:cloud-upload",
            class: "ap-drop-ico",
            "aria-hidden": "true"
          }),
          p[11] || (p[11] = l("span", { class: "ap-drop-t" }, "Drop files or click to browse", -1)),
          p[12] || (p[12] = l("span", { class: "ap-drop-s" }, "Upload several at once — PDF, Word, Excel, PowerPoint, and plain text.", -1))
        ], 34)
      ])) : r.value === "doc" ? (c(), d("section", Wa, [
        l("div", Ka, [
          l("div", Ga, [
            p[13] || (p[13] = l("label", {
              class: "ap-label",
              for: "ap-doc-title"
            }, "Title", -1)),
            ye(l("input", {
              id: "ap-doc-title",
              "onUpdate:modelValue": p[2] || (p[2] = (m) => H.value = m),
              class: "ap-input",
              type: "text",
              placeholder: "Give this document a title",
              autocomplete: "off",
              maxlength: "240"
            }, null, 512), [
              [ke, H.value]
            ])
          ]),
          l("div", Ha, [
            l("div", Xa, [
              p[14] || (p[14] = l("label", {
                class: "ap-label",
                for: "ap-doc-body"
              }, "Markdown content", -1)),
              R.value.length ? (c(), d("span", Ja, k(R.value.length.toLocaleString()) + " chars", 1)) : E("", !0)
            ]),
            ye(l("textarea", {
              id: "ap-doc-body",
              "onUpdate:modelValue": p[3] || (p[3] = (m) => R.value = m),
              class: "ap-textarea",
              rows: "12",
              placeholder: `# Heading

Write your document in Markdown…`
            }, null, 512), [
              [ke, R.value]
            ])
          ]),
          l("div", Qa, [
            l("span", Ya, [
              $(o(M), {
                icon: "tabler:history",
                "aria-hidden": "true"
              }),
              p[15] || (p[15] = U(" Versioned automatically and indexed incrementally.", -1))
            ]),
            l("button", {
              class: "ap-submit",
              disabled: !H.value.trim() || o(n).busy.value,
              onClick: me
            }, [
              $(o(M), {
                icon: o(n).busy.value ? "tabler:loader-2" : "tabler:file-plus",
                class: F(o(n).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              U(" " + k(o(n).busy.value ? "Creating…" : "Create document"), 1)
            ], 8, Za)
          ])
        ])
      ])) : r.value === "uploads" ? (c(), d("section", es, [
        l("div", ts, [
          ye(l("input", {
            "onUpdate:modelValue": p[4] || (p[4] = (m) => N.value = m),
            class: "ap-input",
            type: "text",
            placeholder: "Filter your uploads…",
            autocomplete: "off"
          }, null, 512), [
            [ke, N.value]
          ]),
          l("button", {
            class: "ap-submit",
            disabled: !J.value || o(n).busy.value,
            onClick: p[5] || (p[5] = (m) => Q())
          }, [
            $(o(M), {
              icon: o(n).busy.value ? "tabler:loader-2" : "tabler:plus",
              class: F(o(n).busy.value && "spin"),
              "aria-hidden": "true"
            }, null, 8, ["icon", "class"]),
            U(" " + k(J.value ? `Add ${J.value} selected` : "Add selected"), 1)
          ], 8, as),
          l("button", {
            class: "ap-submit",
            disabled: !J.value || o(n).busy.value,
            onClick: p[6] || (p[6] = (m) => Q(!0))
          }, [
            $(o(M), {
              icon: "tabler:refresh",
              "aria-hidden": "true"
            }),
            p[16] || (p[16] = U(" Re-ingest selected ", -1))
          ], 8, ss)
        ]),
        V.value ? (c(), d("div", ns, [
          $(o(M), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          p[17] || (p[17] = U(" Loading your uploads…", -1))
        ])) : B.value ? (c(), d("div", os, [
          $(o(M), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          U(" " + k(B.value), 1)
        ])) : W.value.length ? (c(), d("ul", ls, [
          (c(!0), d(ne, null, de(W.value, (m) => (c(), d("li", {
            key: m.uuid
          }, [
            l("button", {
              type: "button",
              class: F(["ap-upload", { on: g.value[m.uuid] }]),
              "aria-pressed": !!g.value[m.uuid],
              onClick: (he) => Z(m.uuid)
            }, [
              $(o(M), {
                class: "ap-upload-check",
                icon: g.value[m.uuid] ? "tabler:square-check" : "tabler:square",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              $(o(M), {
                class: "ap-upload-ico",
                icon: "tabler:file-text",
                "aria-hidden": "true"
              }),
              l("span", cs, [
                l("span", us, k(m.filename), 1),
                l("span", ds, [
                  m.mime_type ? (c(), d("span", ps, k(m.mime_type), 1)) : E("", !0),
                  fe(m.size) ? (c(), d("span", fs, k(fe(m.size)), 1)) : E("", !0)
                ])
              ])
            ], 10, rs)
          ]))), 128))
        ])) : (c(), d("div", is, [
          $(o(M), {
            icon: "tabler:folder-off",
            "aria-hidden": "true"
          }),
          p[18] || (p[18] = U(" No uploads found.", -1))
        ]))
      ])) : (c(), d("section", ms, [
        l("div", vs, [
          l("div", hs, [
            l("div", ys, [
              p[19] || (p[19] = l("label", {
                class: "ap-label",
                for: "ap-title"
              }, [
                U("Title "),
                l("span", { class: "ap-opt" }, "optional")
              ], -1)),
              ye(l("input", {
                id: "ap-title",
                "onUpdate:modelValue": p[7] || (p[7] = (m) => ee.value = m),
                class: "ap-input",
                type: "text",
                placeholder: `Give this ${w.value} a title`,
                autocomplete: "off"
              }, null, 8, bs), [
                [ke, ee.value]
              ])
            ]),
            l("div", ks, [
              p[21] || (p[21] = l("label", {
                class: "ap-label",
                for: "ap-format"
              }, "Format", -1)),
              ye(l("select", {
                id: "ap-format",
                "onUpdate:modelValue": p[8] || (p[8] = (m) => x.value = m),
                class: "ap-input"
              }, [...p[20] || (p[20] = [
                l("option", { value: "text/plain" }, "Plain text", -1),
                l("option", { value: "text/markdown" }, "Markdown", -1),
                l("option", { value: "text/html" }, "HTML", -1)
              ])], 512), [
                [nt, x.value]
              ])
            ])
          ]),
          l("div", gs, [
            l("div", _s, [
              p[22] || (p[22] = l("label", {
                class: "ap-label",
                for: "ap-content"
              }, "Content", -1)),
              C.value ? (c(), d("span", $s, k(C.value.toLocaleString()) + " chars", 1)) : E("", !0)
            ]),
            ye(l("textarea", {
              id: "ap-content",
              "onUpdate:modelValue": p[9] || (p[9] = (m) => P.value = m),
              class: "ap-textarea",
              rows: "12",
              placeholder: `Paste or write the ${w.value} to add to this knowledge base…`
            }, null, 8, ws), [
              [ke, P.value]
            ])
          ]),
          l("div", xs, [
            l("span", Cs, [
              $(o(M), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              p[23] || (p[23] = U(" Content is chunked and embedded automatically.", -1))
            ]),
            l("button", {
              class: "ap-submit",
              disabled: !P.value.trim() || o(n).busy.value,
              onClick: oe
            }, [
              $(o(M), {
                icon: o(n).busy.value ? "tabler:loader-2" : "tabler:upload",
                class: F(o(n).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              U(" " + k(o(n).busy.value ? "Adding…" : "Add to knowledge base"), 1)
            ], 8, Ss)
          ])
        ])
      ])),
      ve.value.length ? (c(), d("div", Es, [
        l("div", Ms, [
          p[24] || (p[24] = l("span", null, "Progress", -1)),
          Me.value && !o(n).busy.value ? (c(), d("button", {
            key: 0,
            type: "button",
            class: "ap-items-clear",
            onClick: p[10] || (p[10] = (m) => o(n).clearDone())
          }, "Clear done")) : E("", !0)
        ]),
        l("ul", Ts, [
          (c(!0), d(ne, null, de(ve.value, (m) => (c(), d("li", {
            key: m.key,
            class: F(["ap-item", m.status])
          }, [
            $(o(M), {
              class: F(["ap-item-ic", !["done", "error"].includes(m.status) && "spin"]),
              icon: ie(m.status),
              "aria-hidden": "true"
            }, null, 8, ["class", "icon"]),
            l("span", {
              class: "ap-item-name",
              title: m.name
            }, k(m.name), 9, As),
            l("span", Ls, k(m.error || Ee[m.status]), 1),
            o(n).canRetry(m) ? (c(), d("button", {
              key: 0,
              type: "button",
              class: "ap-items-clear ap-item-retry",
              "aria-label": `Retry ${m.name}`,
              onClick: (he) => o(n).retryFile(m.key)
            }, "Retry", 8, Us)) : E("", !0)
          ], 2))), 128))
        ])
      ])) : E("", !0)
    ]));
  }
});
export {
  Bs as E,
  Js as _,
  Hs as a,
  Zs as b,
  js as c,
  Se as d,
  je as e,
  Ks as f,
  Vs as g,
  en as h,
  qs as i,
  an as j,
  Xs as k,
  tn as l,
  Qs as m,
  Ps as n,
  sn as o,
  Ys as p,
  Fs as q,
  Ws as r,
  ut as s,
  Le as t,
  Gs as u,
  zs as v,
  Os as w
};
