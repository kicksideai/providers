import { ref as A, watch as _e, computed as j, defineComponent as X, openBlock as c, createElementBlock as d, createElementVNode as r, renderSlot as pe, createTextVNode as I, toDisplayString as g, createCommentVNode as E, normalizeClass as F, createVNode as x, unref as l, withKeys as ct, onBeforeUnmount as we, createBlock as $e, Transition as Ke, withCtx as Ce, withModifiers as ce, isRef as ze, Fragment as se, renderList as de, onMounted as Ge, normalizeStyle as ut, withDirectives as ye, vModelText as ke, vModelSelect as dt } from "vue";
import { on as He, api as Q, host as ne } from "@wippy-fe/proxy";
import { Icon as M } from "@iconify/vue";
import { _ as Pe } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
function Ja(e) {
  return (e || "").trim().toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "section";
}
function Xe(e, n = "") {
  const t = e || {};
  return t.label || t.title || t.source_ref?.title || t.filename || t.original_filename || t.source_url || n;
}
function Ya(e) {
  const n = e.metadata;
  if (n?.status === "failed") {
    const t = ae(n.source_title) || ae(n.filename) || ae(n.original_filename) || ae(n.source_url);
    if (t) return t;
  }
  return Xe(e.metadata, e.id);
}
function xe(e) {
  return Xe(e.metadata, "");
}
function Fe(e) {
  return e && typeof e == "object" && !Array.isArray(e) ? e : {};
}
function ae(e) {
  return typeof e == "string" ? e.trim() : "";
}
function Qa(e) {
  const n = Fe(e.metadata), t = { ...Fe(n.source_ref) };
  return delete t.thread_id, delete t.thread_event_id, delete t.thread_event_seq, delete t.external_version, {
    external_id: e.external_id || n.external_id || t.external_id || e.id,
    upload_id: ae(t.upload_id) || ae(n.upload_id) || void 0,
    source_url: ae(t.source_url) || ae(t.url) || ae(n.source_url) || void 0,
    metadata: {
      title: n.title || n.filename || n.source_url,
      node_id: e.id
    },
    source_ref: Object.keys(t).length ? t : void 0
  };
}
function Ie(e, n) {
  return e ? e.length > n ? e.slice(0, n).trimEnd() + "…" : e : "";
}
const pt = /engine .*not installed|no .*engine|unavailable/i;
function Za(e) {
  return pt.test(e || "");
}
const es = "This knowledge base's engine is not installed; its contents are unavailable.", ft = ["image/", "audio/", "video/"], mt = /* @__PURE__ */ new Set([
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
function ts(e) {
  const n = (e || "").toLowerCase();
  return ft.some((t) => n.startsWith(t)) || mt.has(n);
}
function ns(e) {
  const n = e || {}, t = n.source_ref && typeof n.source_ref == "object" ? n.source_ref : {}, s = t.upload_id || n.upload_id;
  if (typeof s == "string" && s.trim()) return s.trim();
  const a = typeof t.external_id == "string" && t.external_id || typeof n.external_id == "string" && n.external_id || "";
  return a.startsWith("upload:") ? a.slice(7) : "";
}
function as(e) {
  const n = e.metadata || {}, s = String(n.original_mime_type || n.source_mime || "").toLowerCase() || (e.content_type || "").toLowerCase();
  return n.source_url ? "tabler:world" : s === "application/pdf" ? "tabler:file-type-pdf" : s.includes("wordprocessingml") || s === "application/msword" ? "tabler:file-type-docx" : s.includes("spreadsheet") || s.includes("excel") ? "tabler:file-type-xls" : s === "text/csv" ? "tabler:table" : s === "application/json" ? "tabler:json" : s.includes("presentation") || s.includes("powerpoint") ? "tabler:presentation" : s === "text/html" ? "tabler:file-code" : s.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function ss(e) {
  if (!e) return "";
  const n = new Date(e), t = n.getTime();
  if (Number.isNaN(t)) return "";
  const s = Date.now() - t, a = Math.round(s / 1e3);
  if (a < 45) return "just now";
  const i = Math.round(a / 60);
  if (i < 60) return `${i}m ago`;
  const p = Math.round(i / 60);
  if (p < 24) return `${p}h ago`;
  const v = Math.round(p / 24);
  return v < 7 ? `${v}d ago` : n.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function ge(e) {
  return !!e && typeof e == "object" && !Array.isArray(e);
}
function vt(e, n) {
  return e;
}
function ht(e, n, t) {
  if (n !== void 0 && !n) return null;
  const s = ge(e) ? e : {}, a = [
    s,
    ge(s.data) ? s.data : null,
    ge(s.payload) ? s.payload : null,
    ge(s.detail) ? s.detail : null
  ].filter(Boolean);
  for (const i of a) {
    if (i.event !== "component.meta.changed" && i.event !== "component.deleting" && i.event !== "component.deleted") continue;
    const p = String(i.component_id || ""), v = String(s.topic || i.topic || "");
    if (n === void 0) {
      if (!p && (!v.startsWith("component.") || v === "component.")) continue;
    } else if (p && p !== n || !p && v !== `component.${n}`) continue;
    const h = p || n || v.slice(10);
    return i.event === "component.deleting" && typeof i.deletion_job_id == "string" && i.deletion_job_id ? { event: i.event, component_id: h, deletion_job_id: i.deletion_job_id } : i.event !== "component.meta.changed" ? { event: i.event, component_id: h } : {
      event: "component.meta.changed",
      component_id: h,
      meta: vt(ge(i.meta) ? i.meta : {}),
      deleted: Array.isArray(i.deleted) ? i.deleted.map(String) : []
    };
  }
  return null;
}
function yt(e, n, t) {
  if (!e) return null;
  const s = He(`component.${e}`, (a) => {
    const i = ht(a, e);
    i && (i.event === "component.meta.changed" ? n(i) : t?.(i));
  });
  return typeof s == "function" ? s : null;
}
function os(e) {
  if (typeof e != "object" || !e) return "";
  const { count: n, truncated: t, status: s } = e, a = s === "invalid" ? "Indexing stopped" : s === "paused" ? "Indexing paused" : s === "active" ? "Indexing" : "", i = a === "Indexing" ? "" : a;
  if (typeof n != "number" || !Number.isSafeInteger(n) || n < 0) return i;
  if (n === 0) return t === !0 ? a ? `${a} — waiting count unknown` : "Waiting count unknown" : i;
  const p = n > 100 || t === !0, v = `${Math.min(n, 100)}${p ? "+" : ""}`;
  return `${a ? `${a} — ` : ""}${v} ${n === 1 && !p ? "change" : "changes"} waiting`;
}
const bt = 2;
function is(e) {
  const n = A(null), t = A("");
  let s = 0;
  async function a() {
    const p = e(), v = ++s;
    if (n.value = null, t.value = "", !!p)
      try {
        const { data: h } = await Q.get(`/api/v1/knowledge/${encodeURIComponent(p)}`);
        if (v !== s) return;
        if (!h?.success || typeof h.access_level != "number") {
          t.value = h?.error || "Could not read your access to this knowledge base";
          return;
        }
        n.value = h.access_level;
      } catch (h) {
        if (v !== s) return;
        t.value = h?.response?.data?.error || h?.message || "Could not read your access to this knowledge base", ne.handleError(h?.response?.status === 401 ? "auth-expired" : "other", h);
      }
  }
  _e(e, () => {
    a();
  }, { immediate: !0 });
  const i = j(() => n.value !== null && (n.value & bt) !== 0);
  return { accessLevel: n, canWrite: i, error: t };
}
const kt = { class: "kx-shell" }, gt = { class: "kx-rail" }, _t = { class: "kx-main" }, ls = /* @__PURE__ */ X({
  __name: "KbShell",
  setup(e) {
    return (n, t) => (c(), d("div", kt, [
      r("aside", gt, [
        pe(n.$slots, "rail")
      ]),
      r("main", _t, [
        pe(n.$slots, "default")
      ])
    ]));
  }
}), wt = { class: "kx-railhead" }, $t = { class: "kx-railhead-title" }, xt = { key: 0 }, Ct = { class: "kx-railhead-acts" }, rs = /* @__PURE__ */ X({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(e) {
    return (n, t) => (c(), d("div", wt, [
      r("span", $t, [
        I(g(e.title), 1),
        e.count !== void 0 ? (c(), d("b", xt, g(e.count), 1)) : E("", !0)
      ]),
      r("div", Ct, [
        pe(n.$slots, "actions")
      ])
    ]));
  }
}), St = ["aria-label", "title", "disabled"], Se = /* @__PURE__ */ X({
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
  setup(e, { emit: n }) {
    const t = n;
    return (s, a) => (c(), d("button", {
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
      onClick: a[0] || (a[0] = (i) => t("click"))
    }, [
      x(l(M), {
        icon: e.icon,
        class: F(e.spin && "spin"),
        "aria-hidden": "true"
      }, null, 8, ["icon", "class"])
    ], 10, St));
  }
}), Et = { class: "kx-search" }, Mt = ["value", "placeholder"], Be = /* @__PURE__ */ X({
  __name: "SearchField",
  props: {
    modelValue: {},
    placeholder: {}
  },
  emits: ["update:modelValue", "enter", "clear"],
  setup(e, { emit: n }) {
    const t = n;
    return (s, a) => (c(), d("div", Et, [
      x(l(M), {
        class: "kx-search-ico",
        icon: "tabler:search",
        "aria-hidden": "true"
      }),
      r("input", {
        class: "kx-search-input",
        type: "text",
        value: e.modelValue,
        placeholder: e.placeholder || "Search…",
        onInput: a[0] || (a[0] = (i) => t("update:modelValue", i.target.value)),
        onKeyup: a[1] || (a[1] = ct((i) => t("enter"), ["enter"]))
      }, null, 40, Mt),
      e.modelValue ? (c(), d("button", {
        key: 0,
        class: "kx-search-clear",
        "aria-label": "Clear",
        onClick: a[2] || (a[2] = (i) => {
          t("update:modelValue", ""), t("clear");
        })
      }, [
        x(l(M), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])) : E("", !0)
    ]));
  }
}), cs = /* @__PURE__ */ X({
  __name: "KbNotice",
  props: {
    tone: { default: "info" },
    icon: {}
  },
  setup(e) {
    const n = e, t = n.icon || {
      info: "tabler:info-circle",
      warn: "tabler:alert-triangle",
      error: "tabler:alert-circle",
      help: "tabler:bulb"
    }[n.tone];
    return (s, a) => (c(), d("div", {
      class: F(["kx-notice", e.tone])
    }, [
      x(l(M), {
        icon: l(t),
        "aria-hidden": "true"
      }, null, 8, ["icon"]),
      r("span", null, [
        pe(s.$slots, "default")
      ])
    ], 2));
  }
}), Tt = ["aria-label"], At = { class: "kx-drawer-h" }, Lt = { class: "kx-drawer-title" }, Nt = { class: "kx-drawer-b" }, us = /* @__PURE__ */ X({
  __name: "KbDrawer",
  props: {
    open: { type: Boolean },
    title: {},
    icon: {}
  },
  emits: ["close"],
  setup(e, { emit: n }) {
    const t = e, s = n;
    function a(i) {
      i.key === "Escape" && s("close");
    }
    return _e(() => t.open, (i) => {
      i ? window.addEventListener("keydown", a) : window.removeEventListener("keydown", a);
    }), we(() => window.removeEventListener("keydown", a)), (i, p) => (c(), $e(Ke, { name: "kx-drawer" }, {
      default: Ce(() => [
        e.open ? (c(), d("div", {
          key: 0,
          class: "kx-drawer-mask",
          onClick: p[1] || (p[1] = ce((v) => s("close"), ["self"]))
        }, [
          r("aside", {
            class: "kx-drawer",
            role: "dialog",
            "aria-label": e.title
          }, [
            r("div", At, [
              r("span", Lt, [
                x(l(M), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                I(g(e.title), 1)
              ]),
              x(Se, {
                icon: "tabler:x",
                label: "Close",
                onClick: p[0] || (p[0] = (v) => s("close"))
              })
            ]),
            r("div", Nt, [
              pe(i.$slots, "default")
            ])
          ], 8, Tt)
        ])) : E("", !0)
      ]),
      _: 3
    }));
  }
}), It = ["aria-label"], Ut = { class: "kx-modal-h" }, Rt = { class: "kx-modal-h-ico" }, Dt = { class: "kx-modal-h-text" }, Ot = { class: "kx-modal-h-title" }, zt = {
  key: 0,
  class: "kx-modal-h-sub"
}, Pt = { class: "kx-modal-body" }, Ft = { class: "kx-modal-foot" }, ds = /* @__PURE__ */ X({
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
  setup(e, { emit: n }) {
    const t = e, s = n;
    function a(i) {
      i.key === "Escape" && !t.busy && s("cancel");
    }
    return _e(() => t.open, (i) => {
      i ? window.addEventListener("keydown", a) : window.removeEventListener("keydown", a);
    }), we(() => window.removeEventListener("keydown", a)), (i, p) => (c(), $e(Ke, { name: "kx-modal" }, {
      default: Ce(() => [
        e.open ? (c(), d("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: p[3] || (p[3] = ce((v) => !e.busy && s("cancel"), ["self"]))
        }, [
          r("div", {
            class: F(["kx-modal", { danger: e.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": e.title
          }, [
            r("div", Ut, [
              r("span", Rt, [
                x(l(M), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              r("span", Dt, [
                r("span", Ot, g(e.title), 1),
                e.subtitle ? (c(), d("span", zt, g(e.subtitle), 1)) : E("", !0)
              ]),
              x(Se, {
                icon: "tabler:x",
                label: "Close",
                disabled: e.busy,
                onClick: p[0] || (p[0] = (v) => s("cancel"))
              }, null, 8, ["disabled"])
            ]),
            r("div", Pt, [
              pe(i.$slots, "default")
            ]),
            r("div", Ft, [
              x(Pe, {
                variant: "ghost",
                disabled: e.busy,
                onClick: p[1] || (p[1] = (v) => s("cancel"))
              }, {
                default: Ce(() => [
                  I(g(e.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              x(Pe, {
                variant: e.danger ? "danger" : "primary",
                loading: e.busy,
                disabled: e.busy,
                onClick: p[2] || (p[2] = (v) => s("confirm"))
              }, {
                default: Ce(() => [
                  I(g(e.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, It)
        ])) : E("", !0)
      ]),
      _: 3
    }));
  }
});
function Bt(e) {
  const n = A(""), t = A([]), s = A(""), a = A(""), i = A(""), p = A(null), v = A(!1), h = A(""), _ = A(!1);
  let T = null;
  function L() {
    T && (clearTimeout(T), T = null), n.value = "", t.value = [], s.value = "", a.value = "", i.value = "", p.value = null, _.value = !1, h.value = "";
  }
  async function R(O = 20) {
    const W = e(), U = n.value.trim();
    if (!U || !W) {
      t.value = [], _.value = !1;
      return;
    }
    v.value = !0, h.value = "", p.value = null, a.value = "", i.value = "", _.value = !0;
    try {
      const { data: w } = await Q.get(`/api/v1/kb10/${W}/search?q=${encodeURIComponent(U)}&limit=${O}`);
      if (w?.success) {
        t.value = w.results || [], s.value = "", p.value = w.retrieval?.analysis?.status === "unavailable" ? w.retrieval.analysis : null;
        const V = w.retrieval?.rerank;
        V?.status === "degraded" && (i.value = V.reason === "length" ? "Reranking reached the model output limit. Showing retrieval order." : "Reranking could not complete. Showing retrieval order.");
      } else h.value = w?.error || "search failed";
    } catch (w) {
      h.value = w?.response?.data?.error || w?.message || "search error", ne.handleError(w?.response?.status === 401 ? "auth-expired" : "other", w);
    } finally {
      v.value = !1;
    }
  }
  async function q(O = 8) {
    const W = e(), U = n.value.trim();
    if (!U || !W) {
      t.value = [], s.value = "", _.value = !1;
      return;
    }
    v.value = !0, h.value = "", p.value = null, s.value = "", a.value = "", i.value = "", _.value = !0;
    try {
      const { data: w } = await Q.post(`/api/v1/knowledge/${W}/ask`, { query: U, limit: O });
      w?.success ? (t.value = w.results || [], w.mode === "query" ? a.value = w.answer : s.value = String(w.answer || "")) : h.value = w?.error || "ask failed";
    } catch (w) {
      const V = w?.response?.data;
      h.value = V?.error || w?.message || "ask error", ne.handleError(w?.response?.status === 401 ? "auth-expired" : "other", w);
    } finally {
      v.value = !1;
    }
  }
  function D(O = 300) {
    if (T && clearTimeout(T), !n.value.trim()) {
      t.value = [], _.value = !1;
      return;
    }
    T = setTimeout(() => R(), O);
  }
  return we(() => {
    T && clearTimeout(T);
  }), { query: n, results: t, answer: s, queryNotice: a, rerankNotice: i, analysisUnavailable: p, loading: v, error: h, performed: _, run: R, ask: q, runDebounced: D, clear: L };
}
function Ue(e) {
  return e == null ? "" : `${Math.round(e * 100)}%`;
}
const jt = {
  key: 0,
  class: "kc-search-pop"
}, qt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Wt = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, Vt = {
  key: 2,
  class: "kc-search-state err"
}, Kt = {
  key: 3,
  class: "kc-search-hits"
}, Gt = ["onMousedown"], Ht = { class: "kc-search-hit-h" }, Xt = {
  key: 0,
  class: "kc-search-r-doc"
}, Jt = { class: "kc-search-hit-kind" }, Yt = {
  key: 1,
  class: "kc-search-hit-score"
}, Qt = { class: "kc-search-hit-body" }, Zt = {
  key: 4,
  class: "kc-search-state"
}, en = {
  key: 5,
  class: "kc-search-state"
}, tn = {
  key: 1,
  class: "kc-search-panel"
}, nn = { class: "kc-search-bar" }, an = {
  key: 0,
  class: "kc-search-modes"
}, sn = { class: "kc-search-field" }, on = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, ln = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, rn = {
  key: 2,
  class: "kc-search-state",
  role: "status"
}, cn = {
  key: 3,
  class: "kc-search-err"
}, un = {
  key: 4,
  class: "kc-search-skel"
}, dn = {
  key: 0,
  class: "kc-ans"
}, pn = { class: "kc-ans-h" }, fn = { class: "kc-ans-body" }, mn = {
  key: 0,
  class: "kc-ans-sim"
}, vn = { class: "kc-search-results" }, hn = {
  key: 0,
  class: "kc-search-results-h"
}, yn = ["onClick"], bn = { class: "kc-search-r-h" }, kn = {
  key: 0,
  class: "kc-search-r-doc"
}, gn = { class: "kc-search-hit-kind" }, _n = {
  key: 1,
  class: "kc-search-r-llm"
}, wn = {
  key: 2,
  class: "kc-search-hit-score"
}, $n = { class: "kc-search-r-body" }, xn = {
  key: 0,
  class: "kc-search-r-open"
}, Cn = {
  key: 6,
  class: "kc-search-zero"
}, Sn = {
  key: 7,
  class: "kc-search-zero"
}, En = { class: "kc-search-zero-t" }, ps = /* @__PURE__ */ X({
  __name: "KbSearch",
  props: {
    kbId: {},
    layout: { default: "panel" },
    ask: { type: Boolean },
    placeholder: {}
  },
  emits: ["open", "close"],
  setup(e, { emit: n }) {
    const t = e, s = n, { query: a, results: i, answer: p, queryNotice: v, rerankNotice: h, analysisUnavailable: _, loading: T, error: L, performed: R, run: q, ask: D, runDebounced: O, clear: W } = Bt(() => t.kbId), U = A("search"), w = A(!1), V = A(""), K = j(() => t.layout === "panel" && t.ask && U.value === "ask"), J = j(() => K.value && !v.value), ue = j(() => T.value ? "tabler:hourglass" : K.value ? "tabler:sparkles" : "tabler:arrow-right"), Z = j(() => i.value[0]), Y = j(() => J.value ? i.value.slice(1) : i.value), fe = j(() => t.layout === "rail" && w.value && a.value.trim() !== "" && (T.value || R.value || !!L.value));
    function H() {
      a.value.trim() && (V.value = a.value.trim(), K.value ? D(8) : q(20));
    }
    function z() {
      t.layout === "rail" && O(300);
    }
    function me(B) {
      U.value = B, R.value && a.value.trim() && H();
    }
    function ee(B) {
      s("open", B), t.layout === "rail" && (W(), w.value = !1);
    }
    return (B, C) => e.layout === "rail" ? (c(), d("div", {
      key: 0,
      class: "kc-search-rail",
      onFocusin: C[2] || (C[2] = (S) => w.value = !0),
      onFocusout: C[3] || (C[3] = (S) => w.value = !1)
    }, [
      x(Be, {
        modelValue: l(a),
        "onUpdate:modelValue": [
          C[0] || (C[0] = (S) => ze(a) ? a.value = S : null),
          z
        ],
        placeholder: e.placeholder || "Search…",
        onEnter: C[1] || (C[1] = (S) => l(q)(20)),
        onClear: l(W)
      }, null, 8, ["modelValue", "placeholder", "onClear"]),
      fe.value ? (c(), d("div", jt, [
        l(_) ? (c(), d("p", qt, "Showing direct matches. No model is assigned to " + g(l(_).model) + ".", 1)) : E("", !0),
        l(h) ? (c(), d("p", Wt, g(l(h)), 1)) : E("", !0),
        l(L) ? (c(), d("div", Vt, [
          x(l(M), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          r("span", null, g(l(L)), 1)
        ])) : l(i).length ? (c(), d("div", Kt, [
          (c(!0), d(se, null, de(l(i), (S) => (c(), d("button", {
            key: S.id,
            class: "kc-search-hit",
            onMousedown: ce((oe) => ee(S), ["prevent"])
          }, [
            r("span", Ht, [
              l(xe)(S) ? (c(), d("span", Xt, [
                x(l(M), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                I(g(l(xe)(S)), 1)
              ])) : E("", !0),
              r("span", Jt, g(S.node_type || "result"), 1),
              S.similarity != null ? (c(), d("span", Yt, g(l(Ue)(S.similarity)), 1)) : E("", !0)
            ]),
            r("span", Qt, g(l(Ie)(S.content, 160)), 1)
          ], 40, Gt))), 128))
        ])) : l(R) && !l(T) ? (c(), d("div", Zt, [
          x(l(M), {
            icon: "tabler:search-off",
            "aria-hidden": "true"
          }),
          C[9] || (C[9] = r("span", null, "No passages matched.", -1))
        ])) : l(T) ? (c(), d("div", en, [
          x(l(M), {
            icon: "tabler:hourglass",
            class: "kc-search-busy-ico",
            "aria-hidden": "true"
          }),
          C[10] || (C[10] = r("span", null, "Searching…", -1))
        ])) : E("", !0)
      ])) : E("", !0)
    ], 32)) : (c(), d("div", tn, [
      r("div", nn, [
        e.ask ? (c(), d("div", an, [
          r("button", {
            class: F(["kc-search-mode", { on: U.value === "search" }]),
            onClick: C[4] || (C[4] = (S) => me("search"))
          }, [
            x(l(M), {
              icon: "tabler:search",
              "aria-hidden": "true"
            }),
            C[11] || (C[11] = I(" Search ", -1))
          ], 2),
          r("button", {
            class: F(["kc-search-mode", { on: U.value === "ask" }]),
            onClick: C[5] || (C[5] = (S) => me("ask"))
          }, [
            x(l(M), {
              icon: "tabler:message-question",
              "aria-hidden": "true"
            }),
            C[12] || (C[12] = I(" Ask ", -1))
          ], 2)
        ])) : E("", !0),
        r("div", sn, [
          x(Be, {
            modelValue: l(a),
            "onUpdate:modelValue": C[6] || (C[6] = (S) => ze(a) ? a.value = S : null),
            placeholder: K.value ? "Ask this knowledge base a question…" : "Search every indexed passage…",
            onEnter: H
          }, null, 8, ["modelValue", "placeholder"])
        ]),
        x(Se, {
          icon: ue.value,
          label: K.value ? "Ask" : "Search",
          variant: "bordered",
          active: l(T),
          disabled: !l(a).trim() || l(T),
          onClick: H
        }, null, 8, ["icon", "label", "active", "disabled"]),
        x(Se, {
          icon: "tabler:x",
          label: "Close search",
          onClick: C[7] || (C[7] = (S) => s("close"))
        })
      ]),
      l(_) ? (c(), d("p", on, "Showing direct matches. No model is assigned to " + g(l(_).model) + ".", 1)) : E("", !0),
      l(h) ? (c(), d("p", ln, g(l(h)), 1)) : E("", !0),
      l(v) ? (c(), d("p", rn, g(l(v)), 1)) : E("", !0),
      l(L) ? (c(), d("div", cn, [
        x(l(M), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        r("span", null, g(l(L)), 1)
      ])) : l(T) ? (c(), d("div", un, [
        (c(), d(se, null, de(3, (S) => r("div", {
          key: S,
          class: "kc-search-skel-row"
        })), 64))
      ])) : l(i).length ? (c(), d(se, { key: 5 }, [
        J.value ? (c(), d("div", dn, [
          r("div", pn, [
            x(l(M), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            I(" " + g(l(p) ? "Answer" : "Best match") + ' for "' + g(V.value) + '"', 1)
          ]),
          r("p", fn, g(l(p) || l(Ie)(Z.value?.content, 700)), 1),
          Z.value?.parent_id ? (c(), d("button", {
            key: 0,
            class: "kc-ans-src",
            onClick: C[8] || (C[8] = (S) => ee(Z.value))
          }, [
            x(l(M), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            C[13] || (C[13] = I(" Open source document ", -1)),
            Z.value?.similarity != null ? (c(), d("span", mn, g(l(Ue)(Z.value?.similarity)), 1)) : E("", !0)
          ])) : E("", !0)
        ])) : E("", !0),
        r("div", vn, [
          J.value && Y.value.length ? (c(), d("div", hn, "Sources")) : E("", !0),
          (c(!0), d(se, null, de(Y.value, (S) => (c(), d("button", {
            key: S.id,
            class: F(["kc-search-result", { link: !!S.parent_id }]),
            onClick: (oe) => ee(S)
          }, [
            r("div", bn, [
              l(xe)(S) ? (c(), d("span", kn, [
                x(l(M), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                I(g(l(xe)(S)), 1)
              ])) : E("", !0),
              r("span", gn, g(S.node_type || "passage"), 1),
              S.llm_score != null ? (c(), d("span", _n, "Relevance " + g(Math.round(S.llm_score)), 1)) : E("", !0),
              S.similarity != null ? (c(), d("span", wn, g(l(Ue)(S.similarity)), 1)) : E("", !0)
            ]),
            r("p", $n, g(l(Ie)(S.content, 360)), 1),
            S.parent_id ? (c(), d("span", xn, [
              x(l(M), {
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              }),
              C[14] || (C[14] = I(" Open document", -1))
            ])) : E("", !0)
          ], 10, yn))), 128))
        ])
      ], 64)) : l(R) ? (c(), d("div", Cn, [
        x(l(M), {
          icon: "tabler:search-off",
          "aria-hidden": "true"
        }),
        C[15] || (C[15] = r("div", { class: "kc-search-zero-t" }, "No matches", -1)),
        C[16] || (C[16] = r("div", { class: "kc-search-zero-s" }, "Try different terms or rephrase your question.", -1))
      ])) : (c(), d("div", Sn, [
        x(l(M), {
          icon: K.value ? "tabler:message-question" : "tabler:search",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        r("div", En, g(K.value ? "Ask your knowledge base" : "Search your knowledge base"), 1)
      ]))
    ]));
  }
}), Mn = {
  key: 0,
  class: "kp-pill-dot",
  "aria-hidden": "true"
}, fs = /* @__PURE__ */ X({
  __name: "StatusPill",
  props: {
    severity: { default: "secondary" },
    icon: {},
    dot: { type: Boolean }
  },
  setup(e) {
    return (n, t) => (c(), d("span", {
      class: F(["kp-pill", `kp-pill-${e.severity}`])
    }, [
      e.dot ? (c(), d("span", Mn)) : e.icon ? (c(), $e(l(M), {
        key: 1,
        icon: e.icon,
        "aria-hidden": "true"
      }, null, 8, ["icon"])) : E("", !0),
      pe(n.$slots, "default")
    ], 2));
  }
}), Tn = {
  key: 0,
  class: "kb-menu-title"
}, An = {
  key: 0,
  class: "kb-menu-sep",
  role: "separator"
}, Ln = ["disabled", "onClick"], ms = /* @__PURE__ */ X({
  __name: "NodeMenu",
  props: {
    open: { type: Boolean },
    x: {},
    y: {},
    title: {},
    items: {}
  },
  emits: ["pick", "close"],
  setup(e, { emit: n }) {
    const t = e, s = n, a = j(() => {
      const h = t.items.filter((q) => !q.divider).length, _ = t.items.filter((q) => q.divider).length, T = (t.title ? 30 : 0) + 10 + h * 34 + _ * 9, L = Math.max(8, Math.min(t.x, window.innerWidth - 224 - 8)), R = Math.max(8, Math.min(t.y, window.innerHeight - T - 8));
      return { left: `${L}px`, top: `${R}px`, width: "224px" };
    });
    function i(v) {
      v.key === "Escape" && s("close");
    }
    Ge(() => window.addEventListener("keydown", i)), we(() => window.removeEventListener("keydown", i));
    function p(v) {
      v.disabled || v.divider || (s("pick", v.id), s("close"));
    }
    return (v, h) => e.open ? (c(), d("div", {
      key: 0,
      class: "kb-menu-backdrop",
      onMousedown: h[2] || (h[2] = (_) => s("close")),
      onContextmenu: h[3] || (h[3] = ce((_) => s("close"), ["prevent"])),
      onWheel: h[4] || (h[4] = ce((_) => s("close"), ["prevent"]))
    }, [
      r("div", {
        class: "kb-menu",
        style: ut(a.value),
        role: "menu",
        onMousedown: h[0] || (h[0] = ce(() => {
        }, ["stop"])),
        onContextmenu: h[1] || (h[1] = ce(() => {
        }, ["prevent", "stop"]))
      }, [
        e.title ? (c(), d("div", Tn, g(e.title), 1)) : E("", !0),
        (c(!0), d(se, null, de(e.items, (_, T) => (c(), d(se, {
          key: _.id + ":" + T
        }, [
          _.divider ? (c(), d("div", An)) : (c(), d("button", {
            key: 1,
            class: F(["kb-menu-item", { danger: _.danger, disabled: _.disabled }]),
            disabled: _.disabled,
            role: "menuitem",
            onClick: (L) => p(_)
          }, [
            _.icon ? (c(), $e(l(M), {
              key: 0,
              icon: _.icon,
              class: "kb-menu-ic",
              "aria-hidden": "true"
            }, null, 8, ["icon"])) : E("", !0),
            r("span", null, g(_.label), 1)
          ], 10, Ln))
        ], 64))), 128))
      ], 36)
    ], 32)) : E("", !0);
  }
}), Nn = { class: "kx-empty kx-empty-spacious" }, In = { class: "kx-empty-title" }, Un = {
  key: 0,
  class: "kx-empty-sub"
}, vs = /* @__PURE__ */ X({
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
  setup(e, { emit: n }) {
    const t = n;
    return (s, a) => (c(), d("div", Nn, [
      r("div", {
        class: F(["kx-empty-ico", e.tone === "muted" ? "muted" : "primary"])
      }, [
        x(l(M), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ], 2),
      r("div", In, g(e.title), 1),
      e.hint ? (c(), d("div", Un, g(e.hint), 1)) : E("", !0),
      e.cta ? (c(), d("button", {
        key: 1,
        class: "kx-btn kx-btn-primary kx-empty-cta",
        onClick: a[0] || (a[0] = (i) => t("cta"))
      }, [
        e.ctaIcon ? (c(), $e(l(M), {
          key: 0,
          icon: e.ctaIcon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : E("", !0),
        I(" " + g(e.cta), 1)
      ])) : E("", !0)
    ]));
  }
}), Je = /* @__PURE__ */ new Set([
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
]), Ye = /* @__PURE__ */ new Set([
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
]), Qe = /* @__PURE__ */ new Set([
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
]), Ze = /* @__PURE__ */ new Set([
  "application/json",
  "application/javascript",
  "application/xml"
]), Rn = [
  ...Array.from(Je),
  ...Array.from(Ye)
].map((e) => `.${e}`), Dn = [
  ...Rn,
  "text/*",
  ...Array.from(Ze),
  ...Array.from(Qe)
].join(","), On = "This file type is not supported for knowledge ingestion. Use text, Markdown, CSV, JSON, HTML, PDF, or Office documents.";
function zn(e) {
  const n = String(e || "").toLowerCase().split("/").pop() || "", t = n.lastIndexOf(".");
  return t >= 0 ? n.slice(t + 1) : "";
}
function Pn(e) {
  const n = String(e.type || "").toLowerCase();
  if (n.startsWith("text/") || Qe.has(n) || Ze.has(n)) return !0;
  const t = zn(e.name);
  return Je.has(t) || Ye.has(t);
}
const je = ["uploading", "processing", "retrying"], qe = ["error", "failed", "enqueue_failed"], Fn = ["pending", "uploaded", "queued", "processing"], Re = "Upload could not be confirmed. Retry this file to continue.";
function Bn(e, n) {
  const t = A([]), s = A(!1), a = A(""), i = A("");
  let p = 0;
  const v = (o) => `${o}${++p}`, h = /* @__PURE__ */ new Map(), _ = /* @__PURE__ */ new Map(), T = [];
  let L, R = !1;
  const q = j(() => s.value || t.value.some((o) => je.includes(o.status)));
  function D() {
    a.value = "", i.value = "";
  }
  function O() {
    h.clear();
    for (const o of _.values()) o();
    L !== void 0 && clearTimeout(L), L = void 0, R = !1;
    for (const o of T.splice(0)) clearTimeout(o);
    t.value = [];
  }
  function W() {
    t.value = t.value.filter((o) => o.status !== "done");
  }
  function U(o, u) {
    t.value = t.value.map((m) => m.key === o ? { ...m, ...u } : m);
  }
  function w(o) {
    return t.value.find((u) => u.key === o && u.targetKb === e());
  }
  function V(o) {
    return o.status === "error" && o.targetKb === e() && !o.needsFileSelection && (!!o.uuid || h.has(o.key));
  }
  function K() {
    for (const o of T.splice(0)) clearTimeout(o);
    for (const o of [2500, 8e3, 2e4]) T.push(setTimeout(() => n(!1), o));
  }
  function J() {
    const o = t.value.filter((u) => u.status === "done").length;
    a.value = o > 1 ? `Added ${o} items to the library.` : "Added to the library.";
  }
  function ue() {
    return t.value.some((o) => o.targetKb && je.includes(o.status));
  }
  function Z() {
    !R || ue() || (R = !1, L !== void 0 && clearTimeout(L), L = void 0, n(!1), K());
  }
  function Y(o, u, m = !1) {
    w(o) && (U(o, { status: "error", error: u, needsFileSelection: m }), Z());
  }
  function fe(o) {
    const u = t.value.find((m) => m.key === o);
    !u || u.status === "done" || (U(o, { status: "done", error: void 0 }), J(), R = !0, ue() && L === void 0 && (L = setTimeout(() => {
      L = void 0, n(!1);
    }, 2500)), Z());
  }
  function H(o, u) {
    t.value = [...t.value, { key: v("q"), name: o, uuid: u, status: "done" }], J(), n(!0), K();
  }
  function z(o) {
    return !!o && typeof o == "object" && !Array.isArray(o);
  }
  function me(o) {
    const u = z(o) ? o : {};
    return String(u.topic || "");
  }
  function ee(o) {
    const u = z(o) ? o : {}, m = [
      u,
      z(u.data) ? u.data : null,
      z(u.payload) ? u.payload : null,
      z(u.detail) ? u.detail : null
    ].filter(Boolean);
    for (const b of m)
      if (typeof b.uuid == "string" && typeof b.status == "string") return b;
    return {};
  }
  function B(o, u) {
    if (!z(o)) return u;
    const m = o.details;
    return (z(m) ? [m.details, m.message, m.error, o.error] : [m, o.error]).find(($) => typeof $ == "string" && !!$.trim()) || u;
  }
  function C(o) {
    return `/api/v1/uploads/${encodeURIComponent(o)}`;
  }
  async function S(o) {
    try {
      const { data: u } = await Q.get(C(o)), m = z(u?.upload) ? u.upload : z(u) ? u : {};
      if (m.uuid !== o || typeof m.status != "string") throw new Error(Re);
      return m;
    } catch (u) {
      if (u?.response?.status === 404) return;
      throw u;
    }
  }
  function oe(o, u, m, b = !1) {
    if (!w(o)) return;
    h.delete(o), _.get(o)?.(), U(o, { status: "processing", error: void 0, needsFileSelection: !1 });
    const $ = `upload:${u}`, N = [];
    let le, te = b;
    function P() {
      _.delete(o), le?.();
      for (const G of N) clearTimeout(G);
    }
    function be(G, re = !1) {
      if (_.get(o) !== P || !w(o)) return;
      const Ne = String(G.status);
      Fn.includes(Ne) && (te = !1), qe.includes(Ne) && (!te || re) ? (P(), Y(o, String(G.error || G.error_details || "File processing failed"))) : Ne === "completed" && (P(), fe(o));
    }
    async function Le(G = !1) {
      try {
        const re = await S(u);
        re && be(re, G);
      } catch {
      }
    }
    if (_.set(o, P), m && be(m), !_.has(o)) return;
    const Oe = He("@message", (G) => {
      if (me(G) !== $) return;
      const re = ee(G);
      re.uuid === u && (b && re.status !== "completed" ? Le() : be(re));
    });
    typeof Oe == "function" && (le = Oe), m || Le();
    for (const G of [1500, 5e3, 15e3]) N.push(setTimeout(() => {
      Le(G === 15e3);
    }, G));
  }
  function Te(o) {
    const u = o.meta || {};
    String(u.status || "") === "error" && (i.value = String(u.last_error || "Embedding failed"));
  }
  let ie = null, ve = 0;
  function Ae(o) {
    const u = ++ve;
    if (ie && (ie(), ie = null), !o) return;
    const m = yt(o, Te);
    if (u !== ve) {
      m && m();
      return;
    }
    ie = m;
  }
  _e(() => e(), (o) => {
    Ae(o);
  }, { immediate: !0 }), we(() => {
    O(), ve++, ie && ie();
  });
  async function k(o, u, m, b = !1) {
    try {
      const $ = await S(u);
      if ($) {
        oe(o, u, $);
        return;
      }
    } catch {
    }
    Y(o, m, b);
  }
  async function f(o, u, m, b) {
    U(o, { status: "uploading", error: void 0 });
    try {
      const $ = new FormData();
      $.append("file", m), $.append("upload_token", b);
      const { data: N } = await Q.post("/api/v1/uploads", $, {
        headers: { "Content-Type": "multipart/form-data" }
      });
      N?.success && N.uuid === u ? oe(o, u) : await k(o, u, B(N, Re));
    } catch ($) {
      const N = $?.response?.data, le = $?.response?.status, te = le === 400, P = B(N, $?.message || "Upload failed");
      te && h.delete(o), await k(
        o,
        u,
        te ? `${P}. Select this file again to start a new upload.` : P,
        te
      ), le === 401 && ne.handleError("auth-expired", $);
    }
  }
  async function y(o, u) {
    const m = h.get(o);
    if (m)
      try {
        const { data: b } = await Q.post(`/api/v1/knowledge/${encodeURIComponent(u)}/upload-token`);
        if (!w(o)) return;
        if (!b?.success || typeof b.upload_token != "string" || !b.upload_token || typeof b.upload_id != "string" || !b.upload_id) {
          Y(o, B(b, "Could not get an upload token and file ID"));
          return;
        }
        m.token = b.upload_token, U(o, { uuid: b.upload_id }), await f(o, b.upload_id, m.file, b.upload_token);
      } catch (b) {
        Y(o, B(b?.response?.data, b?.message || "Could not get an upload token")), b?.response?.status === 401 && ne.handleError("auth-expired", b);
      }
  }
  async function he(o) {
    const u = w(o);
    if (!u?.targetKb || !V(u)) return;
    const m = u.uuid;
    if (!m) {
      U(o, { status: "uploading", error: void 0 }), await y(o, u.targetKb);
      return;
    }
    U(o, { status: "retrying", error: void 0 });
    try {
      const b = await S(m);
      if (!w(o)) return;
      if (b)
        if (!qe.includes(String(b.status)))
          oe(o, m, b);
        else {
          h.delete(o);
          const { data: $ } = await Q.post(`${C(m)}/retry`);
          $?.success && $.upload_id === m ? oe(o, m, void 0, !0) : await k(o, m, $?.error || "Could not retry file processing");
        }
      else {
        const $ = h.get(o);
        $?.token ? await f(o, m, $.file, $.token) : Y(o, "Upload not found. Select this file again to start a new upload.", !0);
      }
    } catch (b) {
      await k(o, m, b?.response?.data?.error || Re), b?.response?.status === 401 && ne.handleError("auth-expired", b);
    }
  }
  function De(o) {
    const u = e();
    if (u) {
      D();
      for (const m of Array.from(o)) {
        if (!Pn(m)) {
          i.value = On;
          continue;
        }
        const b = v("f");
        h.set(b, { file: m }), t.value = [...t.value, { key: b, name: m.name, targetKb: u, status: "uploading" }], y(b, u);
      }
    }
  }
  function st(o) {
    De([o]);
  }
  async function ot(o = 100, u = 0) {
    const { data: m } = await Q.get(`/api/v1/uploads/list?limit=${o}&offset=${u}`), $ = (Array.isArray(m?.uploads) ? m.uploads : []).map((N) => ({
      uuid: String(N.uuid),
      filename: String(N.filename || N.meta && N.meta.filename || N.uuid),
      mime_type: N.mime_type,
      size: N.size,
      status: N.status,
      created_at: N.created_at
    }));
    return { uploads: $, total: Number(m?.meta?.total ?? $.length) };
  }
  async function it(o, u) {
    const m = e();
    if (!(!m || !o.length)) {
      D(), s.value = !0;
      try {
        const { data: b } = await Q.post(`/api/v1/knowledge/${m}/ingest-upload`, {
          upload_ids: o.map((P) => P.uuid),
          ...u ? { reingest: !0 } : {}
        }, u ? { headers: { "Idempotency-Key": u } } : void 0);
        if (u && b?.reingest !== !0) {
          i.value = "Re-ingest requires an updated Knowledge service";
          return;
        }
        const $ = Array.isArray(b?.results) ? b.results : [], N = (P) => o.find((be) => be.uuid === P)?.name || P;
        let le = !1;
        for (const P of $)
          P?.success && (le = !0, H(N(String(P.upload_id)), String(P.upload_id)));
        const te = u ? $.find((P) => P?.success === !1) : void 0;
        (te || !le) && (i.value = te?.error || b?.error || "Could not ingest the selected uploads");
      } catch (b) {
        i.value = b?.response?.data?.error || b?.message || "Ingest error", ne.handleError(b?.response?.status === 401 ? "auth-expired" : "other", b);
      } finally {
        s.value = !1;
      }
    }
  }
  async function lt(o, u, m) {
    const b = e();
    if (!(!o.trim() || !b)) {
      D(), s.value = !0;
      try {
        const $ = u.trim() ? { title: u.trim() } : void 0, { data: N } = await Q.post(`/api/v1/knowledge/${b}/ingest`, { content: o, content_type: m, metadata: $ });
        N?.success ? H(u.trim() || "Pasted text") : i.value = N?.error || "Ingestion failed";
      } catch ($) {
        i.value = $?.response?.data?.error || $?.message || "Ingestion error", ne.handleError($?.response?.status === 401 ? "auth-expired" : "other", $);
      } finally {
        s.value = !1;
      }
    }
  }
  async function rt(o, u) {
    const m = e(), b = o.trim();
    if (!b || !m) return !1;
    D(), s.value = !0;
    try {
      const { data: $ } = await Q.post(`/api/v1/kb10/${m}/documents`, {
        title: b,
        content: u,
        content_type: "text/markdown"
      });
      return $?.success ? (n(!0), K(), !0) : (i.value = $?.error || "Could not create document", !1);
    } catch ($) {
      return i.value = $?.response?.data?.error || $?.message || "Could not create document", ne.handleError($?.response?.status === 401 ? "auth-expired" : "other", $), !1;
    } finally {
      s.value = !1;
    }
  }
  return {
    items: t,
    busy: q,
    okMsg: j(() => a.value),
    errMsg: j(() => i.value),
    reset: D,
    clearItems: O,
    clearDone: W,
    uploadFile: st,
    uploadFiles: De,
    canRetry: V,
    retryFile: he,
    listMyUploads: ot,
    ingestExistingUploads: it,
    ingestText: lt,
    createDocument: rt
  };
}
const et = /* @__PURE__ */ new Set(["http:", "https:", "mailto:"]), jn = /^data:image\/(png|jpeg|jpg|gif|webp);base64,[a-z0-9+/=\s]+$/i, qn = /* @__PURE__ */ new Set([
  "script",
  "style",
  "iframe",
  "object",
  "embed",
  "svg",
  "math",
  "template",
  "textarea",
  "title",
  "noscript"
]), Wn = {
  colon: ":",
  tab: "	",
  newline: `
`,
  sol: "/",
  bsol: "\\",
  amp: "&",
  lt: "<",
  gt: ">",
  quot: '"',
  apos: "'"
};
function Ee(e) {
  return e.replace(/&#x([0-9a-f]+);?/gi, (n, t) => {
    const s = Number.parseInt(t, 16);
    return Number.isFinite(s) && s >= 0 && s <= 127 ? String.fromCharCode(s) : "";
  }).replace(/&#(\d+);?/g, (n, t) => {
    const s = Number.parseInt(t, 10);
    return Number.isFinite(s) && s >= 0 && s <= 127 ? String.fromCharCode(s) : "";
  }).replace(/&([a-z]+);/gi, (n, t) => Wn[t.toLowerCase()] ?? n);
}
function Me(e) {
  let n = "";
  for (let t = 0; t < e.length; t++) {
    const s = e.charCodeAt(t);
    s > 32 && s !== 127 && (n += e[t]);
  }
  return n;
}
function tt(e) {
  let n = e.trim();
  return n.startsWith("<") && n.endsWith(">") && (n = n.slice(1, -1).trim()), n;
}
function nt(e) {
  const n = Me(Ee(e));
  return n.startsWith("//") || n.startsWith("/\\") || n.startsWith("\\");
}
function at(e) {
  const n = tt(e);
  if (!n || nt(n)) return !1;
  const t = Me(Ee(n));
  if (!t) return !1;
  if (t.startsWith("#") || t.startsWith("/") && !t.startsWith("//")) return !0;
  const s = t.match(/^([a-z][a-z0-9+.-]*:)/i);
  return s ? et.has(s[1].toLowerCase()) : !0;
}
function Vn(e) {
  const n = tt(e);
  if (!n || nt(n)) return !1;
  const t = Me(Ee(n));
  if (!t) return !1;
  if (t.startsWith("/") && !t.startsWith("//")) return !0;
  if (t.toLowerCase().startsWith("data:")) return jn.test(t);
  const s = t.match(/^([a-z][a-z0-9+.-]*:)/i);
  if (!s) return !0;
  const a = s[1].toLowerCase();
  return a === "http:" || a === "https:";
}
function Kn(e) {
  if (!e || /[\s"'<>]/.test(e)) return !1;
  const t = Me(Ee(e)).match(/^([a-z][a-z0-9+.-]*:)/i);
  return !t || !et.has(t[1].toLowerCase()) ? !1 : at(e);
}
function Gn(e) {
  const n = e.trim().toLowerCase();
  return n === "br" || n === "br/" || n === "br /" || n === "hr" || n === "hr/" || n === "hr /";
}
function Hn(e, n) {
  let t = "";
  for (let s = n + 1; s < e.length; s++) {
    const a = e[s];
    if (t)
      a === t && (t = "");
    else if (a === '"' || a === "'")
      t = a;
    else {
      if (a === ">")
        return s;
      if (a === "<")
        return -1;
    }
  }
  return -1;
}
function Xn(e) {
  let n = "", t = 0;
  const s = e.length;
  for (; t < s; ) {
    const a = e.indexOf("<", t);
    if (a < 0) {
      n += e.slice(t);
      break;
    }
    a > t && (n += e.slice(t, a));
    const i = e[a + 1] || "";
    if (!i || !/^[a-z/!?]$/i.test(i))
      n += "<", t = a + 1;
    else if (e.startsWith("<!--", a)) {
      const p = e.indexOf("-->", a + 4);
      t = p >= 0 ? p + 3 : s;
    } else if (i === "!" || i === "?") {
      const p = e.indexOf(">", a + 2);
      t = p >= 0 ? p + 1 : s;
    } else {
      const p = Hn(e, a);
      if (p < 0)
        n += "&lt;", t = a + 1;
      else {
        const v = e.slice(a + 1, p);
        if (Kn(v) || Gn(v))
          n += e.slice(a, p + 1), t = p + 1;
        else {
          const h = v.startsWith("/"), _ = (h ? v.slice(1) : v).match(/^\s*([a-z][a-z0-9:-]*)/i), T = _ ? _[1].toLowerCase() : "", L = /\/\s*$/.test(v);
          if (!h && !L && qn.has(T)) {
            let R = p + 1, q = -1;
            for (; R < s; ) {
              const D = e.indexOf("</", R);
              if (D < 0) break;
              const O = e.indexOf(">", D + 2);
              if (O < 0) break;
              if (e.slice(D + 2, O).trim().toLowerCase() === T) {
                q = O + 1;
                break;
              }
              R = D + 2;
            }
            t = q >= 0 ? q : s;
          } else
            t = p + 1;
        }
      }
    }
  }
  return n;
}
function We(e) {
  let n = e;
  for (let t = 0; t < 6; t++) {
    const s = Xn(n);
    if (s === n) break;
    n = s;
  }
  return n;
}
function Ve(e) {
  let n = e.replace(/!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (t, s, a, i) => Vn(a) ? i ? `![${s}](${a} "${i}")` : `![${s}](${a})` : s ? `[blocked image: ${s}]` : "");
  return n = n.replace(/(^|[^!])\[([^\]]+)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (t, s, a, i, p) => at(i) ? p ? `${s}[${a}](${i} "${p}")` : `${s}[${a}](${i})` : `${s}${a}`), n;
}
function Jn(e) {
  let n = "", t = 0;
  const s = e.length;
  for (; t < s; ) {
    const a = e.indexOf("`", t);
    if (a < 0) {
      n += We(Ve(e.slice(t)));
      break;
    }
    a > t && (n += We(Ve(e.slice(t, a))));
    let i = a;
    for (; i < s && e[i] === "`"; ) i++;
    const p = e.slice(a, i), v = e.indexOf(p, i);
    v >= 0 ? (n += e.slice(a, v + p.length), t = v + p.length) : (n += p, t = i);
  }
  return n;
}
function Yn(e) {
  if (!e) return "";
  const n = e.replace(/\r\n/g, `
`).replace(/\r/g, `
`).split(`
`), t = [];
  let s = [], a = !1, i = "";
  const p = () => {
    s.length && (t.push(Jn(s.join(`
`))), s = []);
  };
  for (const v of n) {
    const h = v.match(/^\s*(```+|~~~+)/);
    if (h) {
      const _ = h[1][0];
      a ? (_ === i && (a = !1, i = ""), t.push(v)) : (p(), a = !0, i = _, t.push(v));
    } else a ? t.push(v) : s.push(v);
  }
  return p(), t.join(`
`);
}
const Qn = { class: "ap" }, Zn = {
  class: "ap-modes",
  role: "tablist"
}, ea = ["aria-selected", "onClick"], ta = {
  key: 0,
  class: "ap-msg err"
}, na = {
  key: 1,
  class: "ap-pane"
}, aa = ["accept"], sa = {
  key: 2,
  class: "ap-pane"
}, oa = { class: "ap-form" }, ia = { class: "ap-field" }, la = { class: "ap-field" }, ra = { class: "ap-label-row" }, ca = {
  key: 0,
  class: "ap-count"
}, ua = { class: "ap-actions" }, da = { class: "ap-hint" }, pa = ["disabled"], fa = {
  key: 3,
  class: "ap-pane"
}, ma = { class: "ap-uploads-bar" }, va = ["disabled"], ha = ["disabled"], ya = {
  key: 0,
  class: "ap-uploads-state"
}, ba = {
  key: 1,
  class: "ap-uploads-state err"
}, ka = {
  key: 2,
  class: "ap-uploads-state"
}, ga = {
  key: 3,
  class: "ap-uploads"
}, _a = ["aria-pressed", "onClick"], wa = { class: "ap-upload-main" }, $a = { class: "ap-upload-name" }, xa = { class: "ap-upload-meta" }, Ca = {
  key: 0,
  class: "mono"
}, Sa = { key: 1 }, Ea = {
  key: 4,
  class: "ap-pane"
}, Ma = { class: "ap-form" }, Ta = { class: "ap-grid2" }, Aa = { class: "ap-field" }, La = ["placeholder"], Na = { class: "ap-field" }, Ia = { class: "ap-field" }, Ua = { class: "ap-label-row" }, Ra = {
  key: 0,
  class: "ap-count"
}, Da = ["placeholder"], Oa = { class: "ap-actions" }, za = { class: "ap-hint" }, Pa = ["disabled"], Fa = {
  key: 5,
  class: "ap-items"
}, Ba = { class: "ap-items-h" }, ja = { class: "ap-items-list" }, qa = ["title"], Wa = { class: "ap-item-status" }, Va = ["aria-label", "onClick"], hs = /* @__PURE__ */ X({
  __name: "AddPanel",
  props: {
    kbId: {},
    noun: {}
  },
  emits: ["changed"],
  setup(e, { emit: n }) {
    const t = e, s = n, a = Bn(() => t.kbId, (k) => s("changed", k)), i = A("file"), p = [
      { id: "file", label: "Upload files", icon: "tabler:cloud-upload" },
      { id: "doc", label: "New document", icon: "tabler:file-plus" },
      { id: "text", label: "Paste text", icon: "tabler:text-plus" },
      { id: "uploads", label: "My uploads", icon: "tabler:folder" }
    ], v = j(() => t.noun || "content");
    function h(k) {
      a.reset(), i.value = k, k === "uploads" && ue();
    }
    const _ = A(null), T = A(!1);
    function L() {
      _.value?.click();
    }
    function R(k) {
      const f = k.target.files;
      f?.length && a.uploadFiles(f), _.value && (_.value.value = "");
    }
    function q(k) {
      k.preventDefault(), T.value = !1;
      const f = k.dataTransfer?.files;
      f?.length && a.uploadFiles(f);
    }
    const D = A([]), O = A(!1), W = A(""), U = A(""), w = A({}), V = A(), K = j(() => {
      const k = U.value.trim().toLowerCase();
      return k ? D.value.filter((f) => f.filename.toLowerCase().includes(k)) : D.value;
    }), J = j(() => Object.values(w.value).filter(Boolean).length);
    async function ue() {
      O.value = !0, W.value = "";
      try {
        const { uploads: k } = await a.listMyUploads(200, 0);
        D.value = k;
      } catch (k) {
        W.value = k?.message || "Could not load your uploads";
      } finally {
        O.value = !1;
      }
    }
    function Z(k) {
      w.value = { ...w.value, [k]: !w.value[k] };
    }
    async function Y(k = !1) {
      const f = D.value.filter((y) => w.value[y.uuid]).map((y) => ({ uuid: y.uuid, name: y.filename }));
      if (f.length) {
        if (k) {
          const y = JSON.stringify([t.kbId, ...f.map(({ uuid: he }) => he)]);
          V.value?.selection !== y && (V.value = { selection: y, key: crypto.randomUUID() }), await a.ingestExistingUploads(f, V.value.key);
        } else
          await a.ingestExistingUploads(f);
        a.errMsg.value || (w.value = {}, V.value = void 0);
      }
    }
    function fe(k) {
      return !k || k <= 0 ? "" : k < 1024 ? `${k} B` : k < 1024 * 1024 ? `${(k / 1024).toFixed(0)} KB` : `${(k / 1024 / 1024).toFixed(1)} MB`;
    }
    const H = A(""), z = A("");
    async function me() {
      const k = H.value.trim();
      if (!k || a.busy.value) return;
      await a.createDocument(k, Yn(z.value)) && (H.value = "", z.value = "");
    }
    const ee = A(""), B = A(""), C = A("text/plain"), S = j(() => B.value.length);
    async function oe() {
      B.value.trim() && (await a.ingestText(B.value, ee.value, C.value), a.errMsg.value || (B.value = "", ee.value = ""));
    }
    const Te = {
      uploading: "Uploading…",
      processing: "Processing…",
      retrying: "Retrying…",
      done: "Added",
      error: "Failed"
    };
    function ie(k) {
      return k === "done" ? "tabler:circle-check" : k === "error" ? "tabler:alert-circle" : "tabler:loader-2";
    }
    const ve = j(() => [
      ...a.items.value.filter((k) => k.status === "error"),
      ...a.items.value.filter((k) => k.status !== "error")
    ]), Ae = j(() => a.items.value.some((k) => k.status === "done"));
    return Ge(() => {
      i.value === "uploads" && ue();
    }), _e(() => t.kbId, () => {
      a.clearItems(), a.reset();
    }), (k, f) => (c(), d("div", Qn, [
      r("div", Zn, [
        (c(), d(se, null, de(p, (y) => r("button", {
          key: y.id,
          class: F(["ap-mode", { on: i.value === y.id }]),
          role: "tab",
          "aria-selected": i.value === y.id,
          onClick: (he) => h(y.id)
        }, [
          x(l(M), {
            icon: y.icon,
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          r("span", null, g(y.label), 1)
        ], 10, ea)), 64))
      ]),
      l(a).errMsg.value ? (c(), d("div", ta, [
        x(l(M), { icon: "tabler:alert-circle" }),
        I(g(l(a).errMsg.value), 1)
      ])) : E("", !0),
      i.value === "file" ? (c(), d("section", na, [
        r("input", {
          ref_key: "fileInput",
          ref: _,
          type: "file",
          class: "ap-file",
          multiple: "",
          accept: l(Dn),
          onChange: R
        }, null, 40, aa),
        r("button", {
          type: "button",
          class: F(["ap-drop", { over: T.value }]),
          onClick: L,
          onDragover: f[0] || (f[0] = ce((y) => T.value = !0, ["prevent"])),
          onDragleave: f[1] || (f[1] = (y) => T.value = !1),
          onDrop: q
        }, [
          x(l(M), {
            icon: "tabler:cloud-upload",
            class: "ap-drop-ico",
            "aria-hidden": "true"
          }),
          f[11] || (f[11] = r("span", { class: "ap-drop-t" }, "Drop files or click to browse", -1)),
          f[12] || (f[12] = r("span", { class: "ap-drop-s" }, "Upload several at once — PDF, Word, Excel, PowerPoint, and plain text.", -1))
        ], 34)
      ])) : i.value === "doc" ? (c(), d("section", sa, [
        r("div", oa, [
          r("div", ia, [
            f[13] || (f[13] = r("label", {
              class: "ap-label",
              for: "ap-doc-title"
            }, "Title", -1)),
            ye(r("input", {
              id: "ap-doc-title",
              "onUpdate:modelValue": f[2] || (f[2] = (y) => H.value = y),
              class: "ap-input",
              type: "text",
              placeholder: "Give this document a title",
              autocomplete: "off",
              maxlength: "240"
            }, null, 512), [
              [ke, H.value]
            ])
          ]),
          r("div", la, [
            r("div", ra, [
              f[14] || (f[14] = r("label", {
                class: "ap-label",
                for: "ap-doc-body"
              }, "Markdown content", -1)),
              z.value.length ? (c(), d("span", ca, g(z.value.length.toLocaleString()) + " chars", 1)) : E("", !0)
            ]),
            ye(r("textarea", {
              id: "ap-doc-body",
              "onUpdate:modelValue": f[3] || (f[3] = (y) => z.value = y),
              class: "ap-textarea",
              rows: "12",
              placeholder: `# Heading

Write your document in Markdown…`
            }, null, 512), [
              [ke, z.value]
            ])
          ]),
          r("div", ua, [
            r("span", da, [
              x(l(M), {
                icon: "tabler:history",
                "aria-hidden": "true"
              }),
              f[15] || (f[15] = I(" Versioned automatically and indexed incrementally.", -1))
            ]),
            r("button", {
              class: "ap-submit",
              disabled: !H.value.trim() || l(a).busy.value,
              onClick: me
            }, [
              x(l(M), {
                icon: l(a).busy.value ? "tabler:loader-2" : "tabler:file-plus",
                class: F(l(a).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              I(" " + g(l(a).busy.value ? "Creating…" : "Create document"), 1)
            ], 8, pa)
          ])
        ])
      ])) : i.value === "uploads" ? (c(), d("section", fa, [
        r("div", ma, [
          ye(r("input", {
            "onUpdate:modelValue": f[4] || (f[4] = (y) => U.value = y),
            class: "ap-input",
            type: "text",
            placeholder: "Filter your uploads…",
            autocomplete: "off"
          }, null, 512), [
            [ke, U.value]
          ]),
          r("button", {
            class: "ap-submit",
            disabled: !J.value || l(a).busy.value,
            onClick: f[5] || (f[5] = (y) => Y())
          }, [
            x(l(M), {
              icon: l(a).busy.value ? "tabler:loader-2" : "tabler:plus",
              class: F(l(a).busy.value && "spin"),
              "aria-hidden": "true"
            }, null, 8, ["icon", "class"]),
            I(" " + g(J.value ? `Add ${J.value} selected` : "Add selected"), 1)
          ], 8, va),
          r("button", {
            class: "ap-submit",
            disabled: !J.value || l(a).busy.value,
            onClick: f[6] || (f[6] = (y) => Y(!0))
          }, [
            x(l(M), {
              icon: "tabler:refresh",
              "aria-hidden": "true"
            }),
            f[16] || (f[16] = I(" Re-ingest selected ", -1))
          ], 8, ha)
        ]),
        O.value ? (c(), d("div", ya, [
          x(l(M), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          f[17] || (f[17] = I(" Loading your uploads…", -1))
        ])) : W.value ? (c(), d("div", ba, [
          x(l(M), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          I(" " + g(W.value), 1)
        ])) : K.value.length ? (c(), d("ul", ga, [
          (c(!0), d(se, null, de(K.value, (y) => (c(), d("li", {
            key: y.uuid
          }, [
            r("button", {
              type: "button",
              class: F(["ap-upload", { on: w.value[y.uuid] }]),
              "aria-pressed": !!w.value[y.uuid],
              onClick: (he) => Z(y.uuid)
            }, [
              x(l(M), {
                class: "ap-upload-check",
                icon: w.value[y.uuid] ? "tabler:square-check" : "tabler:square",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              x(l(M), {
                class: "ap-upload-ico",
                icon: "tabler:file-text",
                "aria-hidden": "true"
              }),
              r("span", wa, [
                r("span", $a, g(y.filename), 1),
                r("span", xa, [
                  y.mime_type ? (c(), d("span", Ca, g(y.mime_type), 1)) : E("", !0),
                  fe(y.size) ? (c(), d("span", Sa, g(fe(y.size)), 1)) : E("", !0)
                ])
              ])
            ], 10, _a)
          ]))), 128))
        ])) : (c(), d("div", ka, [
          x(l(M), {
            icon: "tabler:folder-off",
            "aria-hidden": "true"
          }),
          f[18] || (f[18] = I(" No uploads found.", -1))
        ]))
      ])) : (c(), d("section", Ea, [
        r("div", Ma, [
          r("div", Ta, [
            r("div", Aa, [
              f[19] || (f[19] = r("label", {
                class: "ap-label",
                for: "ap-title"
              }, [
                I("Title "),
                r("span", { class: "ap-opt" }, "optional")
              ], -1)),
              ye(r("input", {
                id: "ap-title",
                "onUpdate:modelValue": f[7] || (f[7] = (y) => ee.value = y),
                class: "ap-input",
                type: "text",
                placeholder: `Give this ${v.value} a title`,
                autocomplete: "off"
              }, null, 8, La), [
                [ke, ee.value]
              ])
            ]),
            r("div", Na, [
              f[21] || (f[21] = r("label", {
                class: "ap-label",
                for: "ap-format"
              }, "Format", -1)),
              ye(r("select", {
                id: "ap-format",
                "onUpdate:modelValue": f[8] || (f[8] = (y) => C.value = y),
                class: "ap-input"
              }, [...f[20] || (f[20] = [
                r("option", { value: "text/plain" }, "Plain text", -1),
                r("option", { value: "text/markdown" }, "Markdown", -1),
                r("option", { value: "text/html" }, "HTML", -1)
              ])], 512), [
                [dt, C.value]
              ])
            ])
          ]),
          r("div", Ia, [
            r("div", Ua, [
              f[22] || (f[22] = r("label", {
                class: "ap-label",
                for: "ap-content"
              }, "Content", -1)),
              S.value ? (c(), d("span", Ra, g(S.value.toLocaleString()) + " chars", 1)) : E("", !0)
            ]),
            ye(r("textarea", {
              id: "ap-content",
              "onUpdate:modelValue": f[9] || (f[9] = (y) => B.value = y),
              class: "ap-textarea",
              rows: "12",
              placeholder: `Paste or write the ${v.value} to add to this knowledge base…`
            }, null, 8, Da), [
              [ke, B.value]
            ])
          ]),
          r("div", Oa, [
            r("span", za, [
              x(l(M), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              f[23] || (f[23] = I(" Content is chunked and embedded automatically.", -1))
            ]),
            r("button", {
              class: "ap-submit",
              disabled: !B.value.trim() || l(a).busy.value,
              onClick: oe
            }, [
              x(l(M), {
                icon: l(a).busy.value ? "tabler:loader-2" : "tabler:upload",
                class: F(l(a).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              I(" " + g(l(a).busy.value ? "Adding…" : "Add to knowledge base"), 1)
            ], 8, Pa)
          ])
        ])
      ])),
      ve.value.length ? (c(), d("div", Fa, [
        r("div", Ba, [
          f[24] || (f[24] = r("span", null, "Progress", -1)),
          Ae.value && !l(a).busy.value ? (c(), d("button", {
            key: 0,
            type: "button",
            class: "ap-items-clear",
            onClick: f[10] || (f[10] = (y) => l(a).clearDone())
          }, "Clear done")) : E("", !0)
        ]),
        r("ul", ja, [
          (c(!0), d(se, null, de(ve.value, (y) => (c(), d("li", {
            key: y.key,
            class: F(["ap-item", y.status])
          }, [
            x(l(M), {
              class: F(["ap-item-ic", !["done", "error"].includes(y.status) && "spin"]),
              icon: ie(y.status),
              "aria-hidden": "true"
            }, null, 8, ["class", "icon"]),
            r("span", {
              class: "ap-item-name",
              title: y.name
            }, g(y.name), 9, qa),
            r("span", Wa, g(y.error || Te[y.status]), 1),
            l(a).canRetry(y) ? (c(), d("button", {
              key: 0,
              type: "button",
              class: "ap-items-clear ap-item-retry",
              "aria-label": `Retry ${y.name}`,
              onClick: (he) => l(a).retryFile(y.key)
            }, "Retry", 8, Va)) : E("", !0)
          ], 2))), 128))
        ])
      ])) : E("", !0)
    ]));
  }
});
export {
  es as E,
  cs as _,
  ls as a,
  ps as b,
  Qa as c,
  Se as d,
  Be as e,
  os as f,
  as as g,
  fs as h,
  Za as i,
  vs as j,
  rs as k,
  ms as l,
  us as m,
  Ya as n,
  hs as o,
  ds as p,
  Ja as q,
  ss as r,
  yt as s,
  Ie as t,
  is as u,
  ns as v,
  ts as w
};
