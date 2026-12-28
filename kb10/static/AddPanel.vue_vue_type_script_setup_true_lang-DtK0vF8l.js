import { ref as R, watch as we, computed as W, defineComponent as X, openBlock as u, createElementBlock as f, createElementVNode as r, renderSlot as fe, createTextVNode as O, toDisplayString as _, createCommentVNode as T, normalizeClass as q, createVNode as C, unref as i, withKeys as ft, onBeforeUnmount as _e, createBlock as $e, Transition as He, withCtx as Se, withModifiers as ce, isRef as Fe, Fragment as se, renderList as de, onMounted as Xe, normalizeStyle as pt, withDirectives as be, vModelText as ke, vModelSelect as mt } from "vue";
import { on as Je, api as Q, host as ne } from "@wippy-fe/proxy";
import { Icon as M } from "@iconify/vue";
import { _ as qe } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
function ts(e) {
  return (e || "").trim().toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "section";
}
function Ye(e, n = "") {
  const t = e || {};
  return t.label || t.title || t.source_ref?.title || t.filename || t.original_filename || t.source_url || n;
}
function ns(e) {
  const n = e.metadata;
  if (n?.status === "failed") {
    const t = ae(n.source_title) || ae(n.filename) || ae(n.original_filename) || ae(n.source_url);
    if (t) return t;
  }
  return Ye(e.metadata, e.id);
}
function xe(e) {
  return Ye(e.metadata, "");
}
function Be(e) {
  return e && typeof e == "object" && !Array.isArray(e) ? e : {};
}
function ae(e) {
  return typeof e == "string" ? e.trim() : "";
}
function as(e) {
  const n = Be(e.metadata), t = { ...Be(n.source_ref) };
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
function Ue(e, n) {
  return e ? e.length > n ? e.slice(0, n).trimEnd() + "…" : e : "";
}
const vt = /engine .*not installed|no .*engine|unavailable/i;
function ss(e) {
  return vt.test(e || "");
}
const os = "This knowledge base's engine is not installed; its contents are unavailable.", ht = ["image/", "audio/", "video/"], bt = /* @__PURE__ */ new Set([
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
function ls(e) {
  const n = (e || "").toLowerCase();
  return ht.some((t) => n.startsWith(t)) || bt.has(n);
}
function is(e) {
  const n = e || {}, t = n.source_ref && typeof n.source_ref == "object" ? n.source_ref : {}, s = t.upload_id || n.upload_id;
  if (typeof s == "string" && s.trim()) return s.trim();
  const a = typeof t.external_id == "string" && t.external_id || typeof n.external_id == "string" && n.external_id || "";
  return a.startsWith("upload:") ? a.slice(7) : "";
}
function rs(e) {
  const n = e.metadata || {}, s = String(n.original_mime_type || n.source_mime || "").toLowerCase() || (e.content_type || "").toLowerCase();
  return n.source_url ? "tabler:world" : s === "application/pdf" ? "tabler:file-type-pdf" : s.includes("wordprocessingml") || s === "application/msword" ? "tabler:file-type-docx" : s.includes("spreadsheet") || s.includes("excel") ? "tabler:file-type-xls" : s === "text/csv" ? "tabler:table" : s === "application/json" ? "tabler:json" : s.includes("presentation") || s.includes("powerpoint") ? "tabler:presentation" : s === "text/html" ? "tabler:file-code" : s.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function cs(e) {
  if (!e) return "";
  const n = new Date(e), t = n.getTime();
  if (Number.isNaN(t)) return "";
  const s = Date.now() - t, a = Math.round(s / 1e3);
  if (a < 45) return "just now";
  const l = Math.round(a / 60);
  if (l < 60) return `${l}m ago`;
  const c = Math.round(l / 60);
  if (c < 24) return `${c}h ago`;
  const p = Math.round(c / 24);
  return p < 7 ? `${p}d ago` : n.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function ge(e) {
  return !!e && typeof e == "object" && !Array.isArray(e);
}
function yt(e, n) {
  return e;
}
function kt(e, n, t) {
  if (n !== void 0 && !n) return null;
  const s = ge(e) ? e : {}, a = [
    s,
    ge(s.data) ? s.data : null,
    ge(s.payload) ? s.payload : null,
    ge(s.detail) ? s.detail : null
  ].filter(Boolean);
  for (const l of a) {
    if (l.event !== "component.meta.changed" && l.event !== "component.deleting" && l.event !== "component.deleted") continue;
    const c = String(l.component_id || ""), p = String(s.topic || l.topic || "");
    if (n === void 0) {
      if (!c && (!p.startsWith("component.") || p === "component.")) continue;
    } else if (c && c !== n || !c && p !== `component.${n}`) continue;
    const m = c || n || p.slice(10);
    return l.event === "component.deleting" && typeof l.deletion_job_id == "string" && l.deletion_job_id ? { event: l.event, component_id: m, deletion_job_id: l.deletion_job_id } : l.event !== "component.meta.changed" ? { event: l.event, component_id: m } : {
      event: "component.meta.changed",
      component_id: m,
      meta: yt(ge(l.meta) ? l.meta : {}),
      deleted: Array.isArray(l.deleted) ? l.deleted.map(String) : []
    };
  }
  return null;
}
function gt(e, n, t) {
  if (!e) return null;
  const s = Je(`component.${e}`, (a) => {
    const l = kt(a, e);
    l && (l.event === "component.meta.changed" ? n(l) : t?.(l));
  });
  return typeof s == "function" ? s : null;
}
function us(e) {
  if (typeof e != "object" || !e) return "";
  const { count: n, truncated: t, status: s } = e, a = s === "invalid" ? "Indexing stopped" : s === "paused" ? "Indexing paused" : s === "active" ? "Indexing" : "", l = a === "Indexing" ? "" : a;
  if (typeof n != "number" || !Number.isSafeInteger(n) || n < 0) return l;
  if (n === 0) return t === !0 ? a ? `${a} — waiting count unknown` : "Waiting count unknown" : l;
  const c = n > 100 || t === !0, p = `${Math.min(n, 100)}${c ? "+" : ""}`;
  return `${a ? `${a} — ` : ""}${p} ${n === 1 && !c ? "change" : "changes"} waiting`;
}
const wt = 2;
function ds(e) {
  const n = R(null), t = R("");
  let s = 0;
  async function a() {
    const c = e(), p = ++s;
    if (n.value = null, t.value = "", !!c)
      try {
        const { data: m } = await Q.get(`/api/v1/knowledge/${encodeURIComponent(c)}`);
        if (p !== s) return;
        if (!m?.success || typeof m.access_level != "number") {
          t.value = m?.error || "Could not read your access to this knowledge base";
          return;
        }
        n.value = m.access_level;
      } catch (m) {
        if (p !== s) return;
        t.value = m?.response?.data?.error || m?.message || "Could not read your access to this knowledge base", ne.handleError(m?.response?.status === 401 ? "auth-expired" : "other", m);
      }
  }
  we(e, () => {
    a();
  }, { immediate: !0 });
  const l = W(() => n.value !== null && (n.value & wt) !== 0);
  return { accessLevel: n, canWrite: l, error: t };
}
const _t = { class: "kx-shell" }, $t = { class: "kx-rail" }, xt = { class: "kx-main" }, fs = /* @__PURE__ */ X({
  __name: "KbShell",
  setup(e) {
    return (n, t) => (u(), f("div", _t, [
      r("aside", $t, [
        fe(n.$slots, "rail")
      ]),
      r("main", xt, [
        fe(n.$slots, "default")
      ])
    ]));
  }
}), Ct = { class: "kx-railhead" }, St = { class: "kx-railhead-title" }, Et = { key: 0 }, Tt = { class: "kx-railhead-acts" }, ps = /* @__PURE__ */ X({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(e) {
    return (n, t) => (u(), f("div", Ct, [
      r("span", St, [
        O(_(e.title), 1),
        e.count !== void 0 ? (u(), f("b", Et, _(e.count), 1)) : T("", !0)
      ]),
      r("div", Tt, [
        fe(n.$slots, "actions")
      ])
    ]));
  }
}), Mt = ["aria-label", "title", "disabled"], Te = /* @__PURE__ */ X({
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
    return (s, a) => (u(), f("button", {
      class: q(["kx-iconbtn", [
        e.variant === "bordered" && "bordered",
        e.variant === "danger" && "danger",
        e.size === "sm" && "sm",
        e.size === "lg" && "lg",
        e.active && "on"
      ]]),
      "aria-label": e.label,
      title: e.label,
      disabled: e.disabled,
      onClick: a[0] || (a[0] = (l) => t("click"))
    }, [
      C(i(M), {
        icon: e.icon,
        class: q(e.spin && "spin"),
        "aria-hidden": "true"
      }, null, 8, ["icon", "class"])
    ], 10, Mt));
  }
}), Rt = { class: "kx-search" }, At = ["value", "placeholder"], We = /* @__PURE__ */ X({
  __name: "SearchField",
  props: {
    modelValue: {},
    placeholder: {}
  },
  emits: ["update:modelValue", "enter", "clear"],
  setup(e, { emit: n }) {
    const t = n;
    return (s, a) => (u(), f("div", Rt, [
      C(i(M), {
        class: "kx-search-ico",
        icon: "tabler:search",
        "aria-hidden": "true"
      }),
      r("input", {
        class: "kx-search-input",
        type: "text",
        value: e.modelValue,
        placeholder: e.placeholder || "Search…",
        onInput: a[0] || (a[0] = (l) => t("update:modelValue", l.target.value)),
        onKeyup: a[1] || (a[1] = ft((l) => t("enter"), ["enter"]))
      }, null, 40, At),
      e.modelValue ? (u(), f("button", {
        key: 0,
        class: "kx-search-clear",
        "aria-label": "Clear",
        onClick: a[2] || (a[2] = (l) => {
          t("update:modelValue", ""), t("clear");
        })
      }, [
        C(i(M), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])) : T("", !0)
    ]));
  }
}), ms = /* @__PURE__ */ X({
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
    return (s, a) => (u(), f("div", {
      class: q(["kx-notice", e.tone])
    }, [
      C(i(M), {
        icon: i(t),
        "aria-hidden": "true"
      }, null, 8, ["icon"]),
      r("span", null, [
        fe(s.$slots, "default")
      ])
    ], 2));
  }
}), It = ["aria-label"], Lt = { class: "kx-drawer-h" }, Nt = { class: "kx-drawer-title" }, Ut = { class: "kx-drawer-b" }, vs = /* @__PURE__ */ X({
  __name: "KbDrawer",
  props: {
    open: { type: Boolean },
    title: {},
    icon: {}
  },
  emits: ["close"],
  setup(e, { emit: n }) {
    const t = e, s = n;
    function a(l) {
      l.key === "Escape" && s("close");
    }
    return we(() => t.open, (l) => {
      l ? window.addEventListener("keydown", a) : window.removeEventListener("keydown", a);
    }), _e(() => window.removeEventListener("keydown", a)), (l, c) => (u(), $e(He, { name: "kx-drawer" }, {
      default: Se(() => [
        e.open ? (u(), f("div", {
          key: 0,
          class: "kx-drawer-mask",
          onClick: c[1] || (c[1] = ce((p) => s("close"), ["self"]))
        }, [
          r("aside", {
            class: "kx-drawer",
            role: "dialog",
            "aria-label": e.title
          }, [
            r("div", Lt, [
              r("span", Nt, [
                C(i(M), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                O(_(e.title), 1)
              ]),
              C(Te, {
                icon: "tabler:x",
                label: "Close",
                onClick: c[0] || (c[0] = (p) => s("close"))
              })
            ]),
            r("div", Ut, [
              fe(l.$slots, "default")
            ])
          ], 8, It)
        ])) : T("", !0)
      ]),
      _: 3
    }));
  }
}), Pt = ["aria-label"], Ot = { class: "kx-modal-h" }, Dt = { class: "kx-modal-h-ico" }, zt = { class: "kx-modal-h-text" }, Ft = { class: "kx-modal-h-title" }, qt = {
  key: 0,
  class: "kx-modal-h-sub"
}, Bt = { class: "kx-modal-body" }, Wt = { class: "kx-modal-foot" }, hs = /* @__PURE__ */ X({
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
    function a(l) {
      l.key === "Escape" && !t.busy && s("cancel");
    }
    return we(() => t.open, (l) => {
      l ? window.addEventListener("keydown", a) : window.removeEventListener("keydown", a);
    }), _e(() => window.removeEventListener("keydown", a)), (l, c) => (u(), $e(He, { name: "kx-modal" }, {
      default: Se(() => [
        e.open ? (u(), f("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: c[3] || (c[3] = ce((p) => !e.busy && s("cancel"), ["self"]))
        }, [
          r("div", {
            class: q(["kx-modal", { danger: e.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": e.title
          }, [
            r("div", Ot, [
              r("span", Dt, [
                C(i(M), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              r("span", zt, [
                r("span", Ft, _(e.title), 1),
                e.subtitle ? (u(), f("span", qt, _(e.subtitle), 1)) : T("", !0)
              ]),
              C(Te, {
                icon: "tabler:x",
                label: "Close",
                disabled: e.busy,
                onClick: c[0] || (c[0] = (p) => s("cancel"))
              }, null, 8, ["disabled"])
            ]),
            r("div", Bt, [
              fe(l.$slots, "default")
            ]),
            r("div", Wt, [
              C(qe, {
                variant: "ghost",
                disabled: e.busy,
                onClick: c[1] || (c[1] = (p) => s("cancel"))
              }, {
                default: Se(() => [
                  O(_(e.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              C(qe, {
                variant: e.danger ? "danger" : "primary",
                loading: e.busy,
                disabled: e.busy,
                onClick: c[2] || (c[2] = (p) => s("confirm"))
              }, {
                default: Se(() => [
                  O(_(e.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, Pt)
        ])) : T("", !0)
      ]),
      _: 3
    }));
  }
});
function jt(e) {
  const n = R(""), t = R([]), s = R(""), a = R(""), l = R(""), c = R(null), p = R(!1), m = R(""), y = R(!1);
  let g = null;
  function I() {
    g && (clearTimeout(g), g = null), n.value = "", t.value = [], s.value = "", a.value = "", l.value = "", c.value = null, y.value = !1, m.value = "";
  }
  async function L(N = 20) {
    const j = e(), D = n.value.trim();
    if (!D || !j) {
      t.value = [], y.value = !1;
      return;
    }
    p.value = !0, m.value = "", c.value = null, a.value = "", l.value = "", y.value = !0;
    try {
      const { data: $ } = await Q.get(`/api/v1/kb10/${encodeURIComponent(j)}/search?q=${encodeURIComponent(D)}&limit=${N}`);
      if ($?.success) {
        t.value = $.results || [], s.value = "", c.value = $.retrieval?.analysis?.status === "unavailable" ? $.retrieval.analysis : null;
        const V = $.retrieval?.rerank;
        V?.status === "degraded" && (l.value = V.reason === "length" ? "Reranking reached the model output limit. Showing retrieval order." : "Reranking could not complete. Showing retrieval order.");
      } else m.value = $?.error || "search failed";
    } catch ($) {
      m.value = $?.response?.data?.error || $?.message || "search error", ne.handleError($?.response?.status === 401 ? "auth-expired" : "other", $);
    } finally {
      p.value = !1;
    }
  }
  async function A(N = 8) {
    const j = e(), D = n.value.trim();
    if (!D || !j) {
      t.value = [], s.value = "", y.value = !1;
      return;
    }
    p.value = !0, m.value = "", c.value = null, s.value = "", a.value = "", l.value = "", y.value = !0;
    try {
      const { data: $ } = await Q.post(`/api/v1/knowledge/${encodeURIComponent(j)}/ask`, { query: D, limit: N });
      $?.success ? (t.value = $.results || [], $.mode === "query" ? a.value = $.answer : s.value = String($.answer || "")) : m.value = $?.error || "ask failed";
    } catch ($) {
      const V = $?.response?.data;
      m.value = V?.error || $?.message || "ask error", ne.handleError($?.response?.status === 401 ? "auth-expired" : "other", $);
    } finally {
      p.value = !1;
    }
  }
  function U(N = 300) {
    if (g && clearTimeout(g), !n.value.trim()) {
      t.value = [], y.value = !1;
      return;
    }
    g = setTimeout(() => L(), N);
  }
  return _e(() => {
    g && clearTimeout(g);
  }), { query: n, results: t, answer: s, queryNotice: a, rerankNotice: l, analysisUnavailable: c, loading: p, error: m, performed: y, run: L, ask: A, runDebounced: U, clear: I };
}
function Pe(e) {
  return e == null ? "" : `${Math.round(e * 100)}%`;
}
const Vt = {
  key: 0,
  class: "kc-search-pop"
}, Kt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Gt = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, Ht = {
  key: 2,
  class: "kc-search-state err"
}, Xt = {
  key: 3,
  class: "kc-search-hits"
}, Jt = ["onMousedown"], Yt = { class: "kc-search-hit-h" }, Qt = {
  key: 0,
  class: "kc-search-r-doc"
}, Zt = { class: "kc-search-hit-kind" }, en = {
  key: 1,
  class: "kc-search-hit-score"
}, tn = { class: "kc-search-hit-body" }, nn = {
  key: 4,
  class: "kc-search-state"
}, an = {
  key: 5,
  class: "kc-search-state"
}, sn = {
  key: 1,
  class: "kc-search-panel"
}, on = { class: "kc-search-bar" }, ln = {
  key: 0,
  class: "kc-search-modes"
}, rn = { class: "kc-search-field" }, cn = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, un = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, dn = {
  key: 2,
  class: "kc-search-state",
  role: "status"
}, fn = {
  key: 3,
  class: "kc-search-err"
}, pn = {
  key: 4,
  class: "kc-search-skel"
}, mn = {
  key: 0,
  class: "kc-ans"
}, vn = { class: "kc-ans-h" }, hn = { class: "kc-ans-body" }, bn = {
  key: 0,
  class: "kc-ans-sim"
}, yn = { class: "kc-search-results" }, kn = {
  key: 0,
  class: "kc-search-results-h"
}, gn = ["onClick"], wn = { class: "kc-search-r-h" }, _n = {
  key: 0,
  class: "kc-search-r-doc"
}, $n = { class: "kc-search-hit-kind" }, xn = {
  key: 1,
  class: "kc-search-r-llm"
}, Cn = {
  key: 2,
  class: "kc-search-hit-score"
}, Sn = { class: "kc-search-r-body" }, En = {
  key: 0,
  class: "kc-search-r-open"
}, Tn = {
  key: 6,
  class: "kc-search-zero"
}, Mn = {
  key: 7,
  class: "kc-search-zero"
}, Rn = { class: "kc-search-zero-t" }, bs = /* @__PURE__ */ X({
  __name: "KbSearch",
  props: {
    kbId: {},
    layout: { default: "panel" },
    ask: { type: Boolean },
    placeholder: {}
  },
  emits: ["open", "close"],
  setup(e, { emit: n }) {
    const t = e, s = n, { query: a, results: l, answer: c, queryNotice: p, rerankNotice: m, analysisUnavailable: y, loading: g, error: I, performed: L, run: A, ask: U, runDebounced: N, clear: j } = jt(() => t.kbId), D = R("search"), $ = R(!1), V = R(""), K = W(() => t.layout === "panel" && t.ask && D.value === "ask"), J = W(() => K.value && !p.value), ue = W(() => g.value ? "tabler:hourglass" : K.value ? "tabler:sparkles" : "tabler:arrow-right"), Z = W(() => l.value[0]), Y = W(() => J.value ? l.value.slice(1) : l.value), pe = W(() => t.layout === "rail" && $.value && a.value.trim() !== "" && (g.value || L.value || !!I.value));
    function H() {
      a.value.trim() && (V.value = a.value.trim(), K.value ? U(8) : A(20));
    }
    function z() {
      t.layout === "rail" && N(300);
    }
    function me(B) {
      D.value = B, L.value && a.value.trim() && H();
    }
    function ee(B) {
      s("open", B), t.layout === "rail" && (j(), $.value = !1);
    }
    return (B, S) => e.layout === "rail" ? (u(), f("div", {
      key: 0,
      class: "kc-search-rail",
      onFocusin: S[2] || (S[2] = (E) => $.value = !0),
      onFocusout: S[3] || (S[3] = (E) => $.value = !1)
    }, [
      C(We, {
        modelValue: i(a),
        "onUpdate:modelValue": [
          S[0] || (S[0] = (E) => Fe(a) ? a.value = E : null),
          z
        ],
        placeholder: e.placeholder || "Search…",
        onEnter: S[1] || (S[1] = (E) => i(A)(20)),
        onClear: i(j)
      }, null, 8, ["modelValue", "placeholder", "onClear"]),
      pe.value ? (u(), f("div", Vt, [
        i(y) ? (u(), f("p", Kt, "Showing direct matches. No model is assigned to " + _(i(y).model) + ".", 1)) : T("", !0),
        i(m) ? (u(), f("p", Gt, _(i(m)), 1)) : T("", !0),
        i(I) ? (u(), f("div", Ht, [
          C(i(M), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          r("span", null, _(i(I)), 1)
        ])) : i(l).length ? (u(), f("div", Xt, [
          (u(!0), f(se, null, de(i(l), (E) => (u(), f("button", {
            key: E.id,
            class: "kc-search-hit",
            onMousedown: ce((oe) => ee(E), ["prevent"])
          }, [
            r("span", Yt, [
              i(xe)(E) ? (u(), f("span", Qt, [
                C(i(M), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                O(_(i(xe)(E)), 1)
              ])) : T("", !0),
              r("span", Zt, _(E.node_type || "result"), 1),
              E.similarity != null ? (u(), f("span", en, _(i(Pe)(E.similarity)), 1)) : T("", !0)
            ]),
            r("span", tn, _(i(Ue)(E.content, 160)), 1)
          ], 40, Jt))), 128))
        ])) : i(L) && !i(g) ? (u(), f("div", nn, [
          C(i(M), {
            icon: "tabler:search-off",
            "aria-hidden": "true"
          }),
          S[9] || (S[9] = r("span", null, "No passages matched.", -1))
        ])) : i(g) ? (u(), f("div", an, [
          C(i(M), {
            icon: "tabler:hourglass",
            class: "kc-search-busy-ico",
            "aria-hidden": "true"
          }),
          S[10] || (S[10] = r("span", null, "Searching…", -1))
        ])) : T("", !0)
      ])) : T("", !0)
    ], 32)) : (u(), f("div", sn, [
      r("div", on, [
        e.ask ? (u(), f("div", ln, [
          r("button", {
            class: q(["kc-search-mode", { on: D.value === "search" }]),
            onClick: S[4] || (S[4] = (E) => me("search"))
          }, [
            C(i(M), {
              icon: "tabler:search",
              "aria-hidden": "true"
            }),
            S[11] || (S[11] = O(" Search ", -1))
          ], 2),
          r("button", {
            class: q(["kc-search-mode", { on: D.value === "ask" }]),
            onClick: S[5] || (S[5] = (E) => me("ask"))
          }, [
            C(i(M), {
              icon: "tabler:message-question",
              "aria-hidden": "true"
            }),
            S[12] || (S[12] = O(" Ask ", -1))
          ], 2)
        ])) : T("", !0),
        r("div", rn, [
          C(We, {
            modelValue: i(a),
            "onUpdate:modelValue": S[6] || (S[6] = (E) => Fe(a) ? a.value = E : null),
            placeholder: K.value ? "Ask this knowledge base a question…" : "Search every indexed passage…",
            onEnter: H
          }, null, 8, ["modelValue", "placeholder"])
        ]),
        C(Te, {
          icon: ue.value,
          label: K.value ? "Ask" : "Search",
          variant: "bordered",
          active: i(g),
          disabled: !i(a).trim() || i(g),
          onClick: H
        }, null, 8, ["icon", "label", "active", "disabled"]),
        C(Te, {
          icon: "tabler:x",
          label: "Close search",
          onClick: S[7] || (S[7] = (E) => s("close"))
        })
      ]),
      i(y) ? (u(), f("p", cn, "Showing direct matches. No model is assigned to " + _(i(y).model) + ".", 1)) : T("", !0),
      i(m) ? (u(), f("p", un, _(i(m)), 1)) : T("", !0),
      i(p) ? (u(), f("p", dn, _(i(p)), 1)) : T("", !0),
      i(I) ? (u(), f("div", fn, [
        C(i(M), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        r("span", null, _(i(I)), 1)
      ])) : i(g) ? (u(), f("div", pn, [
        (u(), f(se, null, de(3, (E) => r("div", {
          key: E,
          class: "kc-search-skel-row"
        })), 64))
      ])) : i(l).length ? (u(), f(se, { key: 5 }, [
        J.value ? (u(), f("div", mn, [
          r("div", vn, [
            C(i(M), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            O(" " + _(i(c) ? "Answer" : "Best match") + ' for "' + _(V.value) + '"', 1)
          ]),
          r("p", hn, _(i(c) || i(Ue)(Z.value?.content, 700)), 1),
          Z.value?.parent_id ? (u(), f("button", {
            key: 0,
            class: "kc-ans-src",
            onClick: S[8] || (S[8] = (E) => ee(Z.value))
          }, [
            C(i(M), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            S[13] || (S[13] = O(" Open source document ", -1)),
            Z.value?.similarity != null ? (u(), f("span", bn, _(i(Pe)(Z.value?.similarity)), 1)) : T("", !0)
          ])) : T("", !0)
        ])) : T("", !0),
        r("div", yn, [
          J.value && Y.value.length ? (u(), f("div", kn, "Sources")) : T("", !0),
          (u(!0), f(se, null, de(Y.value, (E) => (u(), f("button", {
            key: E.id,
            class: q(["kc-search-result", { link: !!E.parent_id }]),
            onClick: (oe) => ee(E)
          }, [
            r("div", wn, [
              i(xe)(E) ? (u(), f("span", _n, [
                C(i(M), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                O(_(i(xe)(E)), 1)
              ])) : T("", !0),
              r("span", $n, _(E.node_type || "passage"), 1),
              E.llm_score != null ? (u(), f("span", xn, "Relevance " + _(Math.round(E.llm_score)), 1)) : T("", !0),
              E.similarity != null ? (u(), f("span", Cn, _(i(Pe)(E.similarity)), 1)) : T("", !0)
            ]),
            r("p", Sn, _(i(Ue)(E.content, 360)), 1),
            E.parent_id ? (u(), f("span", En, [
              C(i(M), {
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              }),
              S[14] || (S[14] = O(" Open document", -1))
            ])) : T("", !0)
          ], 10, gn))), 128))
        ])
      ], 64)) : i(L) ? (u(), f("div", Tn, [
        C(i(M), {
          icon: "tabler:search-off",
          "aria-hidden": "true"
        }),
        S[15] || (S[15] = r("div", { class: "kc-search-zero-t" }, "No matches", -1)),
        S[16] || (S[16] = r("div", { class: "kc-search-zero-s" }, "Try different terms or rephrase your question.", -1))
      ])) : (u(), f("div", Mn, [
        C(i(M), {
          icon: K.value ? "tabler:message-question" : "tabler:search",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        r("div", Rn, _(K.value ? "Ask your knowledge base" : "Search your knowledge base"), 1)
      ]))
    ]));
  }
}), An = {
  key: 0,
  class: "kp-pill-dot",
  "aria-hidden": "true"
}, ys = /* @__PURE__ */ X({
  __name: "StatusPill",
  props: {
    severity: { default: "secondary" },
    icon: {},
    dot: { type: Boolean }
  },
  setup(e) {
    return (n, t) => (u(), f("span", {
      class: q(["kp-pill", `kp-pill-${e.severity}`])
    }, [
      e.dot ? (u(), f("span", An)) : e.icon ? (u(), $e(i(M), {
        key: 1,
        icon: e.icon,
        "aria-hidden": "true"
      }, null, 8, ["icon"])) : T("", !0),
      fe(n.$slots, "default")
    ], 2));
  }
}), In = {
  key: 0,
  class: "kb-menu-title"
}, Ln = {
  key: 0,
  class: "kb-menu-sep",
  role: "separator"
}, Nn = ["disabled", "onClick"], ks = /* @__PURE__ */ X({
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
    const t = e, s = n, a = W(() => {
      const m = t.items.filter((A) => !A.divider).length, y = t.items.filter((A) => A.divider).length, g = (t.title ? 30 : 0) + 10 + m * 34 + y * 9, I = Math.max(8, Math.min(t.x, window.innerWidth - 224 - 8)), L = Math.max(8, Math.min(t.y, window.innerHeight - g - 8));
      return { left: `${I}px`, top: `${L}px`, width: "224px" };
    });
    function l(p) {
      p.key === "Escape" && s("close");
    }
    Xe(() => window.addEventListener("keydown", l)), _e(() => window.removeEventListener("keydown", l));
    function c(p) {
      p.disabled || p.divider || (s("pick", p.id), s("close"));
    }
    return (p, m) => e.open ? (u(), f("div", {
      key: 0,
      class: "kb-menu-backdrop",
      onMousedown: m[2] || (m[2] = (y) => s("close")),
      onContextmenu: m[3] || (m[3] = ce((y) => s("close"), ["prevent"])),
      onWheel: m[4] || (m[4] = ce((y) => s("close"), ["prevent"]))
    }, [
      r("div", {
        class: "kb-menu",
        style: pt(a.value),
        role: "menu",
        onMousedown: m[0] || (m[0] = ce(() => {
        }, ["stop"])),
        onContextmenu: m[1] || (m[1] = ce(() => {
        }, ["prevent", "stop"]))
      }, [
        e.title ? (u(), f("div", In, _(e.title), 1)) : T("", !0),
        (u(!0), f(se, null, de(e.items, (y, g) => (u(), f(se, {
          key: y.id + ":" + g
        }, [
          y.divider ? (u(), f("div", Ln)) : (u(), f("button", {
            key: 1,
            class: q(["kb-menu-item", { danger: y.danger, disabled: y.disabled }]),
            disabled: y.disabled,
            role: "menuitem",
            onClick: (I) => c(y)
          }, [
            y.icon ? (u(), $e(i(M), {
              key: 0,
              icon: y.icon,
              class: "kb-menu-ic",
              "aria-hidden": "true"
            }, null, 8, ["icon"])) : T("", !0),
            r("span", null, _(y.label), 1)
          ], 10, Nn))
        ], 64))), 128))
      ], 36)
    ], 32)) : T("", !0);
  }
}), Un = { class: "kx-empty kx-empty-spacious" }, Pn = { class: "kx-empty-title" }, On = {
  key: 0,
  class: "kx-empty-sub"
}, gs = /* @__PURE__ */ X({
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
    return (s, a) => (u(), f("div", Un, [
      r("div", {
        class: q(["kx-empty-ico", e.tone === "muted" ? "muted" : "primary"])
      }, [
        C(i(M), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ], 2),
      r("div", Pn, _(e.title), 1),
      e.hint ? (u(), f("div", On, _(e.hint), 1)) : T("", !0),
      e.cta ? (u(), f("button", {
        key: 1,
        class: "kx-btn kx-btn-primary kx-empty-cta",
        onClick: a[0] || (a[0] = (l) => t("cta"))
      }, [
        e.ctaIcon ? (u(), $e(i(M), {
          key: 0,
          icon: e.ctaIcon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : T("", !0),
        O(" " + _(e.cta), 1)
      ])) : T("", !0)
    ]));
  }
}), Qe = /* @__PURE__ */ new Set([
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
]), Ze = /* @__PURE__ */ new Set([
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
]), et = /* @__PURE__ */ new Set([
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
]), tt = /* @__PURE__ */ new Set([
  "application/json",
  "application/javascript",
  "application/xml"
]), Dn = [
  ...Array.from(Qe),
  ...Array.from(Ze)
].map((e) => `.${e}`), zn = [
  ...Dn,
  "text/*",
  ...Array.from(tt),
  ...Array.from(et)
].join(","), Fn = "This file type is not supported for knowledge ingestion. Use text, Markdown, CSV, JSON, HTML, PDF, or Office documents.";
function qn(e) {
  const n = String(e || "").toLowerCase().split("/").pop() || "", t = n.lastIndexOf(".");
  return t >= 0 ? n.slice(t + 1) : "";
}
function Bn(e) {
  const n = String(e.type || "").toLowerCase();
  if (n.startsWith("text/") || et.has(n) || tt.has(n)) return !0;
  const t = qn(e.name);
  return Qe.has(t) || Ze.has(t);
}
const je = ["uploading", "processing", "retrying"], Ve = ["error", "failed", "enqueue_failed"], Wn = ["pending", "uploaded", "queued", "processing"], Oe = "Upload could not be confirmed. Retry this file to continue.";
function jn(e, n) {
  const t = R([]), s = R(!1), a = R(""), l = R("");
  let c = 0;
  const p = (o) => `${o}${++c}`, m = /* @__PURE__ */ new Map(), y = /* @__PURE__ */ new Map(), g = [];
  let I, L = !1;
  const A = W(() => s.value || t.value.some((o) => je.includes(o.status)));
  function U() {
    a.value = "", l.value = "";
  }
  function N() {
    m.clear();
    for (const o of y.values()) o();
    I !== void 0 && clearTimeout(I), I = void 0, L = !1;
    for (const o of g.splice(0)) clearTimeout(o);
    t.value = [];
  }
  function j() {
    t.value = t.value.filter((o) => o.status !== "done");
  }
  function D(o, d) {
    t.value = t.value.map((h) => h.key === o ? { ...h, ...d } : h);
  }
  function $(o) {
    return t.value.find((d) => d.key === o && d.targetKb === e());
  }
  function V(o) {
    return o.status === "error" && o.targetKb === e() && !o.needsFileSelection && (!!o.uuid || m.has(o.key));
  }
  function K() {
    for (const o of g.splice(0)) clearTimeout(o);
    for (const o of [2500, 8e3, 2e4]) g.push(setTimeout(() => n(!1), o));
  }
  function J() {
    const o = t.value.filter((d) => d.status === "done").length;
    a.value = o > 1 ? `Added ${o} items to the library.` : "Added to the library.";
  }
  function ue() {
    return t.value.some((o) => o.targetKb && je.includes(o.status));
  }
  function Z() {
    !L || ue() || (L = !1, I !== void 0 && clearTimeout(I), I = void 0, n(!1), K());
  }
  function Y(o, d, h = !1) {
    $(o) && (D(o, { status: "error", error: d, needsFileSelection: h }), Z());
  }
  function pe(o) {
    const d = t.value.find((h) => h.key === o);
    !d || d.status === "done" || (D(o, { status: "done", error: void 0 }), J(), L = !0, ue() && I === void 0 && (I = setTimeout(() => {
      I = void 0, n(!1);
    }, 2500)), Z());
  }
  function H(o, d) {
    t.value = [...t.value, { key: p("q"), name: o, uuid: d, status: "done" }], J(), n(!0), K();
  }
  function z(o) {
    return !!o && typeof o == "object" && !Array.isArray(o);
  }
  function me(o) {
    const d = z(o) ? o : {};
    return String(d.topic || "");
  }
  function ee(o) {
    const d = z(o) ? o : {}, h = [
      d,
      z(d.data) ? d.data : null,
      z(d.payload) ? d.payload : null,
      z(d.detail) ? d.detail : null
    ].filter(Boolean);
    for (const k of h)
      if (typeof k.uuid == "string" && typeof k.status == "string") return k;
    return {};
  }
  function B(o, d) {
    if (!z(o)) return d;
    const h = o.details;
    return (z(h) ? [h.details, h.message, h.error, o.error] : [h, o.error]).find((x) => typeof x == "string" && !!x.trim()) || d;
  }
  function S(o) {
    return `/api/v1/uploads/${encodeURIComponent(o)}`;
  }
  async function E(o) {
    try {
      const { data: d } = await Q.get(S(o)), h = z(d?.upload) ? d.upload : z(d) ? d : {};
      if (h.uuid !== o || typeof h.status != "string") throw new Error(Oe);
      return h;
    } catch (d) {
      if (d?.response?.status === 404) return;
      throw d;
    }
  }
  function oe(o, d, h, k = !1) {
    if (!$(o)) return;
    m.delete(o), y.get(o)?.(), D(o, { status: "processing", error: void 0, needsFileSelection: !1 });
    const x = `upload:${d}`, P = [];
    let ie, te = k;
    function F() {
      y.delete(o), ie?.();
      for (const G of P) clearTimeout(G);
    }
    function ye(G, re = !1) {
      if (y.get(o) !== F || !$(o)) return;
      const Ne = String(G.status);
      Wn.includes(Ne) && (te = !1), Ve.includes(Ne) && (!te || re) ? (F(), Y(o, String(G.error || G.error_details || "File processing failed"))) : Ne === "completed" && (F(), pe(o));
    }
    async function Le(G = !1) {
      try {
        const re = await E(d);
        re && ye(re, G);
      } catch {
      }
    }
    if (y.set(o, F), h && ye(h), !y.has(o)) return;
    const ze = Je("@message", (G) => {
      if (me(G) !== x) return;
      const re = ee(G);
      re.uuid === d && (k && re.status !== "completed" ? Le() : ye(re));
    });
    typeof ze == "function" && (ie = ze), h || Le();
    for (const G of [1500, 5e3, 15e3]) P.push(setTimeout(() => {
      Le(G === 15e3);
    }, G));
  }
  function Ae(o) {
    const d = o.meta || {};
    String(d.status || "") === "error" && (l.value = String(d.last_error || "Embedding failed"));
  }
  let le = null, ve = 0;
  function Ie(o) {
    const d = ++ve;
    if (le && (le(), le = null), !o) return;
    const h = gt(o, Ae);
    if (d !== ve) {
      h && h();
      return;
    }
    le = h;
  }
  we(() => e(), (o) => {
    Ie(o);
  }, { immediate: !0 }), _e(() => {
    N(), ve++, le && le();
  });
  async function w(o, d, h, k = !1) {
    try {
      const x = await E(d);
      if (x) {
        oe(o, d, x);
        return;
      }
    } catch {
    }
    Y(o, h, k);
  }
  async function v(o, d, h, k) {
    D(o, { status: "uploading", error: void 0 });
    try {
      const x = new FormData();
      x.append("file", h), x.append("upload_token", k);
      const { data: P } = await Q.post("/api/v1/uploads", x, {
        headers: { "Content-Type": "multipart/form-data" }
      });
      P?.success && P.uuid === d ? oe(o, d) : await w(o, d, B(P, Oe));
    } catch (x) {
      const P = x?.response?.data, ie = x?.response?.status, te = ie === 400, F = B(P, x?.message || "Upload failed");
      te && m.delete(o), await w(
        o,
        d,
        te ? `${F}. Select this file again to start a new upload.` : F,
        te
      ), ie === 401 && ne.handleError("auth-expired", x);
    }
  }
  async function b(o, d) {
    const h = m.get(o);
    if (h)
      try {
        const { data: k } = await Q.post(`/api/v1/knowledge/${encodeURIComponent(d)}/upload-token`);
        if (!$(o)) return;
        if (!k?.success || typeof k.upload_token != "string" || !k.upload_token || typeof k.upload_id != "string" || !k.upload_id) {
          Y(o, B(k, "Could not get an upload token and file ID"));
          return;
        }
        h.token = k.upload_token, D(o, { uuid: k.upload_id }), await v(o, k.upload_id, h.file, k.upload_token);
      } catch (k) {
        Y(o, B(k?.response?.data, k?.message || "Could not get an upload token")), k?.response?.status === 401 && ne.handleError("auth-expired", k);
      }
  }
  async function he(o) {
    const d = $(o);
    if (!d?.targetKb || !V(d)) return;
    const h = d.uuid;
    if (!h) {
      D(o, { status: "uploading", error: void 0 }), await b(o, d.targetKb);
      return;
    }
    D(o, { status: "retrying", error: void 0 });
    try {
      const k = await E(h);
      if (!$(o)) return;
      if (k)
        if (!Ve.includes(String(k.status)))
          oe(o, h, k);
        else {
          m.delete(o);
          const { data: x } = await Q.post(`${S(h)}/retry`);
          x?.success && x.upload_id === h ? oe(o, h, void 0, !0) : await w(o, h, x?.error || "Could not retry file processing");
        }
      else {
        const x = m.get(o);
        x?.token ? await v(o, h, x.file, x.token) : Y(o, "Upload not found. Select this file again to start a new upload.", !0);
      }
    } catch (k) {
      await w(o, h, k?.response?.data?.error || Oe), k?.response?.status === 401 && ne.handleError("auth-expired", k);
    }
  }
  function De(o) {
    const d = e();
    if (d) {
      U();
      for (const h of Array.from(o)) {
        if (!Bn(h)) {
          l.value = Fn;
          continue;
        }
        const k = p("f");
        m.set(k, { file: h }), t.value = [...t.value, { key: k, name: h.name, targetKb: d, status: "uploading" }], b(k, d);
      }
    }
  }
  function it(o) {
    De([o]);
  }
  async function rt(o = 100, d = 0) {
    const { data: h } = await Q.get(`/api/v1/uploads/list?limit=${o}&offset=${d}`), x = (Array.isArray(h?.uploads) ? h.uploads : []).map((P) => ({
      uuid: String(P.uuid),
      filename: String(P.filename || P.meta && P.meta.filename || P.uuid),
      mime_type: P.mime_type,
      size: P.size,
      status: P.status,
      created_at: P.created_at
    }));
    return { uploads: x, total: Number(h?.meta?.total ?? x.length) };
  }
  async function ct(o, d) {
    const h = e();
    if (!(!h || !o.length)) {
      U(), s.value = !0;
      try {
        const { data: k } = await Q.post(`/api/v1/knowledge/${encodeURIComponent(h)}/ingest-upload`, {
          upload_ids: o.map((F) => F.uuid),
          ...d ? { reingest: !0 } : {}
        }, d ? { headers: { "Idempotency-Key": d } } : void 0);
        if (d && k?.reingest !== !0) {
          l.value = "Re-ingest requires an updated Knowledge service";
          return;
        }
        const x = Array.isArray(k?.results) ? k.results : [], P = (F) => o.find((ye) => ye.uuid === F)?.name || F;
        let ie = !1;
        for (const F of x)
          F?.success && (ie = !0, H(P(String(F.upload_id)), String(F.upload_id)));
        const te = d ? x.find((F) => F?.success === !1) : void 0;
        (te || !ie) && (l.value = te?.error || k?.error || "Could not ingest the selected uploads");
      } catch (k) {
        l.value = k?.response?.data?.error || k?.message || "Ingest error", ne.handleError(k?.response?.status === 401 ? "auth-expired" : "other", k);
      } finally {
        s.value = !1;
      }
    }
  }
  async function ut(o, d, h) {
    const k = e();
    if (!(!o.trim() || !k)) {
      U(), s.value = !0;
      try {
        const x = d.trim() ? { title: d.trim() } : void 0, { data: P } = await Q.post(`/api/v1/knowledge/${encodeURIComponent(k)}/ingest`, { content: o, content_type: h, metadata: x });
        P?.success ? H(d.trim() || "Pasted text") : l.value = P?.error || "Ingestion failed";
      } catch (x) {
        l.value = x?.response?.data?.error || x?.message || "Ingestion error", ne.handleError(x?.response?.status === 401 ? "auth-expired" : "other", x);
      } finally {
        s.value = !1;
      }
    }
  }
  async function dt(o, d) {
    const h = e(), k = o.trim();
    if (!k || !h) return !1;
    U(), s.value = !0;
    try {
      const { data: x } = await Q.post(`/api/v1/kb10/${encodeURIComponent(h)}/documents`, {
        title: k,
        content: d,
        content_type: "text/markdown"
      });
      return x?.success ? (n(!0), K(), !0) : (l.value = x?.error || "Could not create document", !1);
    } catch (x) {
      return l.value = x?.response?.data?.error || x?.message || "Could not create document", ne.handleError(x?.response?.status === 401 ? "auth-expired" : "other", x), !1;
    } finally {
      s.value = !1;
    }
  }
  return {
    items: t,
    busy: A,
    okMsg: W(() => a.value),
    errMsg: W(() => l.value),
    reset: U,
    clearItems: N,
    clearDone: j,
    uploadFile: it,
    uploadFiles: De,
    canRetry: V,
    retryFile: he,
    listMyUploads: rt,
    ingestExistingUploads: ct,
    ingestText: ut,
    createDocument: dt
  };
}
const nt = /* @__PURE__ */ new Set(["http:", "https:", "mailto:"]), Vn = /^data:image\/(png|jpeg|jpg|gif|webp);base64,[a-z0-9+/=\s]+$/i, Kn = /* @__PURE__ */ new Set([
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
]), Gn = {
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
function Me(e) {
  return e.replace(/&#x([0-9a-f]+);?/gi, (n, t) => {
    const s = Number.parseInt(t, 16);
    return Number.isFinite(s) && s >= 0 && s <= 127 ? String.fromCharCode(s) : "";
  }).replace(/&#(\d+);?/g, (n, t) => {
    const s = Number.parseInt(t, 10);
    return Number.isFinite(s) && s >= 0 && s <= 127 ? String.fromCharCode(s) : "";
  }).replace(/&([a-z]+);/gi, (n, t) => Gn[t.toLowerCase()] ?? n);
}
function Re(e) {
  let n = "";
  for (let t = 0; t < e.length; t++) {
    const s = e.charCodeAt(t);
    s > 32 && s !== 127 && (n += e[t]);
  }
  return n;
}
function at(e) {
  let n = e.trim();
  return n.startsWith("<") && n.endsWith(">") && (n = n.slice(1, -1).trim()), n;
}
function st(e) {
  const n = Re(Me(e));
  return n.startsWith("//") || n.startsWith("/\\") || n.startsWith("\\");
}
function ot(e) {
  const n = at(e);
  if (!n || st(n)) return !1;
  const t = Re(Me(n));
  if (!t) return !1;
  if (t.startsWith("#") || t.startsWith("/") && !t.startsWith("//")) return !0;
  const s = t.match(/^([a-z][a-z0-9+.-]*:)/i);
  return s ? nt.has(s[1].toLowerCase()) : !0;
}
function Hn(e) {
  const n = at(e);
  if (!n || st(n)) return !1;
  const t = Re(Me(n));
  if (!t) return !1;
  if (t.startsWith("/") && !t.startsWith("//")) return !0;
  if (t.toLowerCase().startsWith("data:")) return Vn.test(t);
  const s = t.match(/^([a-z][a-z0-9+.-]*:)/i);
  if (!s) return !0;
  const a = s[1].toLowerCase();
  return a === "http:" || a === "https:";
}
function Xn(e) {
  if (!e || /[\s"'<>]/.test(e)) return !1;
  const t = Re(Me(e)).match(/^([a-z][a-z0-9+.-]*:)/i);
  return !t || !nt.has(t[1].toLowerCase()) ? !1 : ot(e);
}
function Jn(e) {
  const n = e.trim().toLowerCase();
  return n === "br" || n === "br/" || n === "br /" || n === "hr" || n === "hr/" || n === "hr /";
}
function Yn(e, n) {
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
function Qn(e) {
  let n = "", t = 0;
  const s = e.length;
  for (; t < s; ) {
    const a = e.indexOf("<", t);
    if (a < 0) {
      n += e.slice(t);
      break;
    }
    a > t && (n += e.slice(t, a));
    const l = e[a + 1] || "";
    if (!l || !/^[a-z/!?]$/i.test(l))
      n += "<", t = a + 1;
    else if (e.startsWith("<!--", a)) {
      const c = e.indexOf("-->", a + 4);
      t = c >= 0 ? c + 3 : s;
    } else if (l === "!" || l === "?") {
      const c = e.indexOf(">", a + 2);
      t = c >= 0 ? c + 1 : s;
    } else {
      const c = Yn(e, a);
      if (c < 0)
        n += "&lt;", t = a + 1;
      else {
        const p = e.slice(a + 1, c);
        if (Xn(p) || Jn(p))
          n += e.slice(a, c + 1), t = c + 1;
        else {
          const m = p.startsWith("/"), y = (m ? p.slice(1) : p).match(/^\s*([a-z][a-z0-9:-]*)/i), g = y ? y[1].toLowerCase() : "", I = /\/\s*$/.test(p);
          if (!m && !I && Kn.has(g)) {
            let L = c + 1, A = -1;
            for (; L < s; ) {
              const U = e.indexOf("</", L);
              if (U < 0) break;
              const N = e.indexOf(">", U + 2);
              if (N < 0) break;
              if (e.slice(U + 2, N).trim().toLowerCase() === g) {
                A = N + 1;
                break;
              }
              L = U + 2;
            }
            t = A >= 0 ? A : s;
          } else
            t = c + 1;
        }
      }
    }
  }
  return n;
}
function Ce(e) {
  let n = e;
  for (let t = 0; t < 6; t++) {
    const s = Qn(n);
    if (s === n) break;
    n = s;
  }
  return n;
}
function lt(e) {
  return e === " " || e === "	" || e === "\r" || e === `
` || e === "\f" || e === "\v";
}
function Ee(e, n) {
  for (; n < e.length && lt(e[n]); ) n++;
  return n;
}
function Zn(e, n) {
  let t = 1, s = n + 1;
  for (; s < e.length; ) {
    const a = e[s];
    if (a === "\\")
      s += 2;
    else if (a === "[")
      t++, s++;
    else if (a === "]") {
      if (t--, t === 0) return s;
      s++;
    } else
      s++;
  }
  return -1;
}
function Ke(e, n) {
  const t = e[n], s = t === "(" ? ")" : t;
  let a = n + 1;
  for (; a < e.length; ) {
    const l = e[a];
    if (l === "\\")
      a += 2;
    else if (l === s) {
      const c = Ee(e, a + 1);
      return c < e.length && e[c] === ")" ? { closeParen: c, titleRaw: e.slice(n, a + 1) } : null;
    } else
      a++;
  }
  return null;
}
function ea(e, n) {
  const t = e.length, s = Ee(e, n);
  if (s >= t) return null;
  if (e[s] === "<") {
    let c = s + 1;
    for (; c < t; ) {
      const p = e[c];
      if (p === "\\")
        c += 2;
      else if (p === ">") {
        const m = Ee(e, c + 1);
        if (m < t && e[m] === ")")
          return { dest: e.slice(s + 1, c), titleRaw: null, closeParen: m };
        if (m < t && (e[m] === '"' || e[m] === "'" || e[m] === "(")) {
          const y = Ke(e, m);
          if (y)
            return { dest: e.slice(s + 1, c), titleRaw: y.titleRaw, closeParen: y.closeParen };
        }
        break;
      } else
        c++;
    }
  }
  let a = 0, l = s;
  for (; l < t; ) {
    const c = e[l];
    if (c === "\\")
      l += 2;
    else if (c === "(")
      a++, l++;
    else if (c === ")") {
      if (a === 0)
        return { dest: e.slice(s, l).trim(), titleRaw: null, closeParen: l };
      a--, l++;
    } else if (a === 0 && lt(c)) {
      const p = Ee(e, l);
      if (p < t && e[p] === ")")
        return { dest: e.slice(s, l).trim(), titleRaw: null, closeParen: p };
      if (p < t && (e[p] === '"' || e[p] === "'" || e[p] === "(")) {
        const m = Ke(e, p);
        if (m)
          return { dest: e.slice(s, l).trim(), titleRaw: m.titleRaw, closeParen: m.closeParen };
      }
      l = p;
    } else
      l++;
  }
  return null;
}
function Ge(e) {
  let n = "", t = "";
  const s = () => {
    t && (n += Ce(t), t = "");
  };
  let a = 0;
  const l = e.length;
  for (; a < l; ) {
    const c = e[a] === "!" && e[a + 1] === "[", p = !c && e[a] === "[";
    if (!c && !p) {
      t += e[a++];
      continue;
    }
    const m = c ? a + 1 : a, y = Zn(e, m);
    if (y < 0 || e[y + 1] !== "(") {
      t += e[a++];
      continue;
    }
    const g = ea(e, y + 2);
    if (!g) {
      t += e[a++];
      continue;
    }
    s();
    const I = e.slice(m + 1, y), L = Ce(I);
    if (c)
      if (!Hn(g.dest))
        n += L ? `[blocked image: ${L}]` : "";
      else {
        let A = e.slice(y + 2, g.closeParen);
        if (g.titleRaw) {
          const U = Ce(g.titleRaw), N = A.lastIndexOf(g.titleRaw);
          N >= 0 && (A = A.slice(0, N) + U + A.slice(N + g.titleRaw.length));
        }
        n += `![${L}](${A})`;
      }
    else if (!ot(g.dest))
      n += L;
    else {
      let A = e.slice(y + 2, g.closeParen);
      if (g.titleRaw) {
        const U = Ce(g.titleRaw), N = A.lastIndexOf(g.titleRaw);
        N >= 0 && (A = A.slice(0, N) + U + A.slice(N + g.titleRaw.length));
      }
      n += `[${L}](${A})`;
    }
    a = g.closeParen + 1;
  }
  return s(), n;
}
function ta(e) {
  let n = "", t = 0;
  const s = e.length;
  for (; t < s; ) {
    const a = e.indexOf("`", t);
    if (a < 0) {
      n += Ge(e.slice(t));
      break;
    }
    a > t && (n += Ge(e.slice(t, a)));
    let l = a;
    for (; l < s && e[l] === "`"; ) l++;
    const c = e.slice(a, l), p = e.indexOf(c, l);
    p >= 0 ? (n += e.slice(a, p + c.length), t = p + c.length) : (n += c, t = l);
  }
  return n;
}
function na(e) {
  if (!e) return "";
  const n = e.replace(/\r\n/g, `
`).replace(/\r/g, `
`).split(`
`), t = [];
  let s = [], a = !1, l = "";
  const c = () => {
    s.length && (t.push(ta(s.join(`
`))), s = []);
  };
  for (const p of n) {
    const m = p.match(/^\s*(```+|~~~+)/);
    if (m) {
      const y = m[1][0];
      a ? (y === l && (a = !1, l = ""), t.push(p)) : (c(), a = !0, l = y, t.push(p));
    } else a ? t.push(p) : s.push(p);
  }
  return c(), t.join(`
`);
}
const aa = { class: "ap" }, sa = {
  class: "ap-modes",
  role: "tablist"
}, oa = ["aria-selected", "onClick"], la = {
  key: 0,
  class: "ap-msg err"
}, ia = {
  key: 1,
  class: "ap-pane"
}, ra = ["accept"], ca = {
  key: 2,
  class: "ap-pane"
}, ua = { class: "ap-form" }, da = { class: "ap-field" }, fa = { class: "ap-field" }, pa = { class: "ap-label-row" }, ma = {
  key: 0,
  class: "ap-count"
}, va = { class: "ap-actions" }, ha = { class: "ap-hint" }, ba = ["disabled"], ya = {
  key: 3,
  class: "ap-pane"
}, ka = { class: "ap-uploads-bar" }, ga = ["disabled"], wa = ["disabled"], _a = {
  key: 0,
  class: "ap-uploads-state"
}, $a = {
  key: 1,
  class: "ap-uploads-state err"
}, xa = {
  key: 2,
  class: "ap-uploads-state"
}, Ca = {
  key: 3,
  class: "ap-uploads"
}, Sa = ["aria-pressed", "onClick"], Ea = { class: "ap-upload-main" }, Ta = { class: "ap-upload-name" }, Ma = { class: "ap-upload-meta" }, Ra = {
  key: 0,
  class: "mono"
}, Aa = { key: 1 }, Ia = {
  key: 4,
  class: "ap-pane"
}, La = { class: "ap-form" }, Na = { class: "ap-grid2" }, Ua = { class: "ap-field" }, Pa = ["placeholder"], Oa = { class: "ap-field" }, Da = { class: "ap-field" }, za = { class: "ap-label-row" }, Fa = {
  key: 0,
  class: "ap-count"
}, qa = ["placeholder"], Ba = { class: "ap-actions" }, Wa = { class: "ap-hint" }, ja = ["disabled"], Va = {
  key: 5,
  class: "ap-items"
}, Ka = { class: "ap-items-h" }, Ga = { class: "ap-items-list" }, Ha = ["title"], Xa = { class: "ap-item-status" }, Ja = ["aria-label", "onClick"], ws = /* @__PURE__ */ X({
  __name: "AddPanel",
  props: {
    kbId: {},
    noun: {}
  },
  emits: ["changed"],
  setup(e, { emit: n }) {
    const t = e, s = n, a = jn(() => t.kbId, (w) => s("changed", w)), l = R("file"), c = [
      { id: "file", label: "Upload files", icon: "tabler:cloud-upload" },
      { id: "doc", label: "New document", icon: "tabler:file-plus" },
      { id: "text", label: "Paste text", icon: "tabler:text-plus" },
      { id: "uploads", label: "My uploads", icon: "tabler:folder" }
    ], p = W(() => t.noun || "content");
    function m(w) {
      a.reset(), l.value = w, w === "uploads" && ue();
    }
    const y = R(null), g = R(!1);
    function I() {
      y.value?.click();
    }
    function L(w) {
      const v = w.target.files;
      v?.length && a.uploadFiles(v), y.value && (y.value.value = "");
    }
    function A(w) {
      w.preventDefault(), g.value = !1;
      const v = w.dataTransfer?.files;
      v?.length && a.uploadFiles(v);
    }
    const U = R([]), N = R(!1), j = R(""), D = R(""), $ = R({}), V = R(), K = W(() => {
      const w = D.value.trim().toLowerCase();
      return w ? U.value.filter((v) => v.filename.toLowerCase().includes(w)) : U.value;
    }), J = W(() => Object.values($.value).filter(Boolean).length);
    async function ue() {
      N.value = !0, j.value = "";
      try {
        const { uploads: w } = await a.listMyUploads(200, 0);
        U.value = w;
      } catch (w) {
        j.value = w?.message || "Could not load your uploads";
      } finally {
        N.value = !1;
      }
    }
    function Z(w) {
      $.value = { ...$.value, [w]: !$.value[w] };
    }
    async function Y(w = !1) {
      const v = U.value.filter((b) => $.value[b.uuid]).map((b) => ({ uuid: b.uuid, name: b.filename }));
      if (v.length) {
        if (w) {
          const b = JSON.stringify([t.kbId, ...v.map(({ uuid: he }) => he)]);
          V.value?.selection !== b && (V.value = { selection: b, key: crypto.randomUUID() }), await a.ingestExistingUploads(v, V.value.key);
        } else
          await a.ingestExistingUploads(v);
        a.errMsg.value || ($.value = {}, V.value = void 0);
      }
    }
    function pe(w) {
      return !w || w <= 0 ? "" : w < 1024 ? `${w} B` : w < 1024 * 1024 ? `${(w / 1024).toFixed(0)} KB` : `${(w / 1024 / 1024).toFixed(1)} MB`;
    }
    const H = R(""), z = R("");
    async function me() {
      const w = H.value.trim();
      if (!w || a.busy.value) return;
      await a.createDocument(w, na(z.value)) && (H.value = "", z.value = "");
    }
    const ee = R(""), B = R(""), S = R("text/plain"), E = W(() => B.value.length);
    async function oe() {
      B.value.trim() && (await a.ingestText(B.value, ee.value, S.value), a.errMsg.value || (B.value = "", ee.value = ""));
    }
    const Ae = {
      uploading: "Uploading…",
      processing: "Processing…",
      retrying: "Retrying…",
      done: "Added",
      error: "Failed"
    };
    function le(w) {
      return w === "done" ? "tabler:circle-check" : w === "error" ? "tabler:alert-circle" : "tabler:loader-2";
    }
    const ve = W(() => [
      ...a.items.value.filter((w) => w.status === "error"),
      ...a.items.value.filter((w) => w.status !== "error")
    ]), Ie = W(() => a.items.value.some((w) => w.status === "done"));
    return Xe(() => {
      l.value === "uploads" && ue();
    }), we(() => t.kbId, () => {
      a.clearItems(), a.reset();
    }), (w, v) => (u(), f("div", aa, [
      r("div", sa, [
        (u(), f(se, null, de(c, (b) => r("button", {
          key: b.id,
          class: q(["ap-mode", { on: l.value === b.id }]),
          role: "tab",
          "aria-selected": l.value === b.id,
          onClick: (he) => m(b.id)
        }, [
          C(i(M), {
            icon: b.icon,
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          r("span", null, _(b.label), 1)
        ], 10, oa)), 64))
      ]),
      i(a).errMsg.value ? (u(), f("div", la, [
        C(i(M), { icon: "tabler:alert-circle" }),
        O(_(i(a).errMsg.value), 1)
      ])) : T("", !0),
      l.value === "file" ? (u(), f("section", ia, [
        r("input", {
          ref_key: "fileInput",
          ref: y,
          type: "file",
          class: "ap-file",
          multiple: "",
          accept: i(zn),
          onChange: L
        }, null, 40, ra),
        r("button", {
          type: "button",
          class: q(["ap-drop", { over: g.value }]),
          onClick: I,
          onDragover: v[0] || (v[0] = ce((b) => g.value = !0, ["prevent"])),
          onDragleave: v[1] || (v[1] = (b) => g.value = !1),
          onDrop: A
        }, [
          C(i(M), {
            icon: "tabler:cloud-upload",
            class: "ap-drop-ico",
            "aria-hidden": "true"
          }),
          v[11] || (v[11] = r("span", { class: "ap-drop-t" }, "Drop files or click to browse", -1)),
          v[12] || (v[12] = r("span", { class: "ap-drop-s" }, "Upload several at once — PDF, Word, Excel, PowerPoint, and plain text.", -1))
        ], 34)
      ])) : l.value === "doc" ? (u(), f("section", ca, [
        r("div", ua, [
          r("div", da, [
            v[13] || (v[13] = r("label", {
              class: "ap-label",
              for: "ap-doc-title"
            }, "Title", -1)),
            be(r("input", {
              id: "ap-doc-title",
              "onUpdate:modelValue": v[2] || (v[2] = (b) => H.value = b),
              class: "ap-input",
              type: "text",
              placeholder: "Give this document a title",
              autocomplete: "off",
              maxlength: "240"
            }, null, 512), [
              [ke, H.value]
            ])
          ]),
          r("div", fa, [
            r("div", pa, [
              v[14] || (v[14] = r("label", {
                class: "ap-label",
                for: "ap-doc-body"
              }, "Markdown content", -1)),
              z.value.length ? (u(), f("span", ma, _(z.value.length.toLocaleString()) + " chars", 1)) : T("", !0)
            ]),
            be(r("textarea", {
              id: "ap-doc-body",
              "onUpdate:modelValue": v[3] || (v[3] = (b) => z.value = b),
              class: "ap-textarea",
              rows: "12",
              placeholder: `# Heading

Write your document in Markdown…`
            }, null, 512), [
              [ke, z.value]
            ])
          ]),
          r("div", va, [
            r("span", ha, [
              C(i(M), {
                icon: "tabler:history",
                "aria-hidden": "true"
              }),
              v[15] || (v[15] = O(" Versioned automatically and indexed incrementally.", -1))
            ]),
            r("button", {
              class: "ap-submit",
              disabled: !H.value.trim() || i(a).busy.value,
              onClick: me
            }, [
              C(i(M), {
                icon: i(a).busy.value ? "tabler:loader-2" : "tabler:file-plus",
                class: q(i(a).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              O(" " + _(i(a).busy.value ? "Creating…" : "Create document"), 1)
            ], 8, ba)
          ])
        ])
      ])) : l.value === "uploads" ? (u(), f("section", ya, [
        r("div", ka, [
          be(r("input", {
            "onUpdate:modelValue": v[4] || (v[4] = (b) => D.value = b),
            class: "ap-input",
            type: "text",
            placeholder: "Filter your uploads…",
            autocomplete: "off"
          }, null, 512), [
            [ke, D.value]
          ]),
          r("button", {
            class: "ap-submit",
            disabled: !J.value || i(a).busy.value,
            onClick: v[5] || (v[5] = (b) => Y())
          }, [
            C(i(M), {
              icon: i(a).busy.value ? "tabler:loader-2" : "tabler:plus",
              class: q(i(a).busy.value && "spin"),
              "aria-hidden": "true"
            }, null, 8, ["icon", "class"]),
            O(" " + _(J.value ? `Add ${J.value} selected` : "Add selected"), 1)
          ], 8, ga),
          r("button", {
            class: "ap-submit",
            disabled: !J.value || i(a).busy.value,
            onClick: v[6] || (v[6] = (b) => Y(!0))
          }, [
            C(i(M), {
              icon: "tabler:refresh",
              "aria-hidden": "true"
            }),
            v[16] || (v[16] = O(" Re-ingest selected ", -1))
          ], 8, wa)
        ]),
        N.value ? (u(), f("div", _a, [
          C(i(M), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          v[17] || (v[17] = O(" Loading your uploads…", -1))
        ])) : j.value ? (u(), f("div", $a, [
          C(i(M), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          O(" " + _(j.value), 1)
        ])) : K.value.length ? (u(), f("ul", Ca, [
          (u(!0), f(se, null, de(K.value, (b) => (u(), f("li", {
            key: b.uuid
          }, [
            r("button", {
              type: "button",
              class: q(["ap-upload", { on: $.value[b.uuid] }]),
              "aria-pressed": !!$.value[b.uuid],
              onClick: (he) => Z(b.uuid)
            }, [
              C(i(M), {
                class: "ap-upload-check",
                icon: $.value[b.uuid] ? "tabler:square-check" : "tabler:square",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              C(i(M), {
                class: "ap-upload-ico",
                icon: "tabler:file-text",
                "aria-hidden": "true"
              }),
              r("span", Ea, [
                r("span", Ta, _(b.filename), 1),
                r("span", Ma, [
                  b.mime_type ? (u(), f("span", Ra, _(b.mime_type), 1)) : T("", !0),
                  pe(b.size) ? (u(), f("span", Aa, _(pe(b.size)), 1)) : T("", !0)
                ])
              ])
            ], 10, Sa)
          ]))), 128))
        ])) : (u(), f("div", xa, [
          C(i(M), {
            icon: "tabler:folder-off",
            "aria-hidden": "true"
          }),
          v[18] || (v[18] = O(" No uploads found.", -1))
        ]))
      ])) : (u(), f("section", Ia, [
        r("div", La, [
          r("div", Na, [
            r("div", Ua, [
              v[19] || (v[19] = r("label", {
                class: "ap-label",
                for: "ap-title"
              }, [
                O("Title "),
                r("span", { class: "ap-opt" }, "optional")
              ], -1)),
              be(r("input", {
                id: "ap-title",
                "onUpdate:modelValue": v[7] || (v[7] = (b) => ee.value = b),
                class: "ap-input",
                type: "text",
                placeholder: `Give this ${p.value} a title`,
                autocomplete: "off"
              }, null, 8, Pa), [
                [ke, ee.value]
              ])
            ]),
            r("div", Oa, [
              v[21] || (v[21] = r("label", {
                class: "ap-label",
                for: "ap-format"
              }, "Format", -1)),
              be(r("select", {
                id: "ap-format",
                "onUpdate:modelValue": v[8] || (v[8] = (b) => S.value = b),
                class: "ap-input"
              }, [...v[20] || (v[20] = [
                r("option", { value: "text/plain" }, "Plain text", -1),
                r("option", { value: "text/markdown" }, "Markdown", -1),
                r("option", { value: "text/html" }, "HTML", -1)
              ])], 512), [
                [mt, S.value]
              ])
            ])
          ]),
          r("div", Da, [
            r("div", za, [
              v[22] || (v[22] = r("label", {
                class: "ap-label",
                for: "ap-content"
              }, "Content", -1)),
              E.value ? (u(), f("span", Fa, _(E.value.toLocaleString()) + " chars", 1)) : T("", !0)
            ]),
            be(r("textarea", {
              id: "ap-content",
              "onUpdate:modelValue": v[9] || (v[9] = (b) => B.value = b),
              class: "ap-textarea",
              rows: "12",
              placeholder: `Paste or write the ${p.value} to add to this knowledge base…`
            }, null, 8, qa), [
              [ke, B.value]
            ])
          ]),
          r("div", Ba, [
            r("span", Wa, [
              C(i(M), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              v[23] || (v[23] = O(" Content is chunked and embedded automatically.", -1))
            ]),
            r("button", {
              class: "ap-submit",
              disabled: !B.value.trim() || i(a).busy.value,
              onClick: oe
            }, [
              C(i(M), {
                icon: i(a).busy.value ? "tabler:loader-2" : "tabler:upload",
                class: q(i(a).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              O(" " + _(i(a).busy.value ? "Adding…" : "Add to knowledge base"), 1)
            ], 8, ja)
          ])
        ])
      ])),
      ve.value.length ? (u(), f("div", Va, [
        r("div", Ka, [
          v[24] || (v[24] = r("span", null, "Progress", -1)),
          Ie.value && !i(a).busy.value ? (u(), f("button", {
            key: 0,
            type: "button",
            class: "ap-items-clear",
            onClick: v[10] || (v[10] = (b) => i(a).clearDone())
          }, "Clear done")) : T("", !0)
        ]),
        r("ul", Ga, [
          (u(!0), f(se, null, de(ve.value, (b) => (u(), f("li", {
            key: b.key,
            class: q(["ap-item", b.status])
          }, [
            C(i(M), {
              class: q(["ap-item-ic", !["done", "error"].includes(b.status) && "spin"]),
              icon: le(b.status),
              "aria-hidden": "true"
            }, null, 8, ["class", "icon"]),
            r("span", {
              class: "ap-item-name",
              title: b.name
            }, _(b.name), 9, Ha),
            r("span", Xa, _(b.error || Ae[b.status]), 1),
            i(a).canRetry(b) ? (u(), f("button", {
              key: 0,
              type: "button",
              class: "ap-items-clear ap-item-retry",
              "aria-label": `Retry ${b.name}`,
              onClick: (he) => i(a).retryFile(b.key)
            }, "Retry", 8, Ja)) : T("", !0)
          ], 2))), 128))
        ])
      ])) : T("", !0)
    ]));
  }
});
export {
  os as E,
  ms as _,
  fs as a,
  bs as b,
  as as c,
  Te as d,
  We as e,
  us as f,
  rs as g,
  ys as h,
  ss as i,
  gs as j,
  ps as k,
  ks as l,
  vs as m,
  ns as n,
  ws as o,
  hs as p,
  ts as q,
  cs as r,
  gt as s,
  Ue as t,
  ds as u,
  is as v,
  ls as w
};
