import { defineComponent as X, openBlock as u, createElementBlock as m, createElementVNode as r, renderSlot as xe, normalizeClass as q, createVNode as M, unref as l, withKeys as it, createCommentVNode as L, Fragment as re, renderList as ue, createBlock as Se, createTextVNode as P, toDisplayString as E, watch as ye, onBeforeUnmount as Ee, Transition as Ke, withCtx as We, withModifiers as Me, ref as O, computed as V, isRef as De, nextTick as lt, onMounted as Ge, withDirectives as he, vModelText as _e, vModelSelect as rt } from "vue";
import { Icon as U } from "@iconify/vue";
import { on as He, api as Y, host as le } from "@wippy-fe/proxy";
function Xe(e, n = "") {
  const t = e || {};
  return t.label || t.title || t.source_ref?.title || t.filename || t.original_filename || t.source_url || n;
}
function js(e) {
  const n = e.metadata;
  if (n?.status === "failed") {
    const t = ne(n.source_title) || ne(n.filename) || ne(n.original_filename) || ne(n.source_url);
    if (t) return t;
  }
  return Xe(e.metadata, e.id);
}
function ke(e) {
  return Xe(e.metadata, "");
}
function Pe(e) {
  return e && typeof e == "object" && !Array.isArray(e) ? e : {};
}
function ne(e) {
  return typeof e == "string" ? e.trim() : "";
}
function Vs(e) {
  const n = Pe(e.metadata), t = { ...Pe(n.source_ref) };
  return delete t.thread_id, delete t.thread_event_id, delete t.thread_event_seq, delete t.external_version, {
    external_id: e.external_id || n.external_id || t.external_id || e.id,
    upload_id: ne(t.upload_id) || ne(n.upload_id) || void 0,
    source_url: ne(t.source_url) || ne(t.url) || ne(n.source_url) || void 0,
    metadata: {
      title: n.title || n.filename || n.source_url,
      node_id: e.id
    },
    source_ref: Object.keys(t).length ? t : void 0
  };
}
function Le(e, n) {
  return e ? e.length > n ? e.slice(0, n).trimEnd() + "…" : e : "";
}
const ct = /engine .*not installed|no .*engine|unavailable/i;
function Ks(e) {
  return ct.test(e || "");
}
const Ws = "This knowledge base's engine is not installed; its contents are unavailable.", ve = {
  root: { fill: "#6366f1", stroke: "#4f46e5" },
  topic: { fill: "#8b5cf6", stroke: "#7c3aed" },
  technology: { fill: "#06b6d4", stroke: "#0891b2" },
  person: { fill: "#3b82f6", stroke: "#2563eb" },
  organization: { fill: "#f59e0b", stroke: "#d97706" },
  location: { fill: "#10b981", stroke: "#059669" },
  event: { fill: "#ef4444", stroke: "#dc2626" },
  process: { fill: "#14b8a6", stroke: "#0d9488" },
  product: { fill: "#f97316", stroke: "#ea580c" },
  document: { fill: "#94a3b8", stroke: "#64748b" }
};
function Gs(e) {
  if (e.node_type === "document") return ve.document;
  if (e.is_root) return ve.root;
  const n = (e.concept_type || "").toLowerCase();
  return ve[n] || ve.topic;
}
const ut = {
  subtopic_of: "subtopic",
  categorized_as: "in"
}, we = [262, 199, 24, 142, 348, 280, 48, 173, 217, 320, 96, 15];
function dt(e) {
  return e < we.length ? we[e] : Math.round((we[0] + (e - we.length + 1) * 137.508) % 360);
}
function $e(e, n, t) {
  return `hsl(${e} ${n}% ${t}%)`;
}
const Be = 34, ze = 88, pt = 78, ft = 38;
function Hs(e, n) {
  const t = new Map(e.map((d) => [d.id, d])), a = /* @__PURE__ */ new Map();
  for (const d of n)
    d.edge_type !== "subtopic_of" && d.edge_type !== "categorized_as" || t.has(d.from_node_id) && t.has(d.to_node_id) && a.set(d.from_node_id, d.to_node_id);
  const s = (d) => !!t.get(d)?.is_root;
  function o(d) {
    const T = /* @__PURE__ */ new Set();
    let w = d, R = 0;
    for (; !T.has(w); ) {
      T.add(w);
      const N = a.get(w);
      if (N === void 0 || s(N)) return { branch: w, depth: R };
      w = N, R++;
    }
    return { branch: w, depth: R };
  }
  const f = /* @__PURE__ */ new Map(), y = /* @__PURE__ */ new Map();
  for (const d of e) {
    if (d.is_root) continue;
    const T = o(d.id);
    f.set(d.id, T), y.set(T.branch, Math.max(y.get(T.branch) ?? 0, T.depth));
  }
  const k = [...new Set([...f.values()].map((d) => d.branch))].sort((d, T) => (t.get(d)?.label || "").localeCompare(t.get(T)?.label || "")), C = /* @__PURE__ */ new Map();
  k.forEach((d, T) => C.set(d, dt(T)));
  const c = (d, T, w) => d + (T - d) * w, g = /* @__PURE__ */ new Map();
  for (const d of e) {
    if (d.is_root) {
      g.set(d.id, { ...ve.root });
      continue;
    }
    const T = f.get(d.id);
    if (!T) {
      g.set(d.id, { ...ve.topic });
      continue;
    }
    const w = C.get(T.branch) ?? 220, R = Math.min(Math.max(y.get(T.branch) ?? 0, 1), 4), N = Math.min(1, T.depth / R);
    if (d.node_type === "document") {
      const F = Math.min(84, c(Be, ze, N) + 6);
      g.set(d.id, { fill: $e(w, 32, F), stroke: $e(w, 32, Math.max(50, F - 14)) });
    } else {
      const F = c(Be, ze, N), $ = c(pt, ft, N);
      g.set(d.id, { fill: $e(w, $, F), stroke: $e(w, $, Math.max(28, F - 17)) });
    }
  }
  return g;
}
const mt = /* @__PURE__ */ new Set(["subtopic_of", "categorized_as"]);
function Xs(e, n) {
  const t = /* @__PURE__ */ new Map();
  for (const c of e) t.set(c.id, c);
  const a = /* @__PURE__ */ new Map(), s = /* @__PURE__ */ new Set();
  for (const c of n) {
    if (!mt.has(c.edge_type || "") || !t.has(c.from_node_id) || !t.has(c.to_node_id)) continue;
    const g = a.get(c.to_node_id) || [];
    g.push(c.from_node_id), a.set(c.to_node_id, g), s.add(c.from_node_id);
  }
  const o = (c, g) => (t.get(c)?.label || "").localeCompare(t.get(g)?.label || "");
  function f(c, g, d) {
    const T = t.get(c);
    if (!T || d.has(c)) return null;
    d.add(c);
    const w = (a.get(c) || []).slice().sort(o), R = [];
    for (const N of w) {
      const F = f(N, g + 1, d);
      F && R.push(F);
    }
    return { concept: T, children: R, depth: g };
  }
  const y = e.filter((c) => c.is_root || !s.has(c.id)).map((c) => c.id).sort(o), k = /* @__PURE__ */ new Set(), C = [];
  for (const c of y) {
    const g = f(c, 0, k);
    g && C.push(g);
  }
  for (const c of e)
    if (!k.has(c.id)) {
      const g = f(c.id, 0, k);
      g && C.push(g);
    }
  return C;
}
function Js(e) {
  const n = /* @__PURE__ */ new Map(), t = /* @__PURE__ */ new Map(), a = (s, o) => {
    n.set(s.concept.id, s), o && t.set(s.concept.id, o);
    for (const f of s.children) a(f, s.concept.id);
  };
  for (const s of e) a(s, null);
  return { byId: n, parentOf: t };
}
function Qs(e) {
  return e ? e.children.map((t) => ({
    concept: t.concept,
    isFolder: t.children.length > 0,
    childCount: t.children.length
  })).sort((t, a) => t.isFolder !== a.isFolder ? t.isFolder ? -1 : 1 : (t.concept.label || t.concept.id).localeCompare(a.concept.label || a.concept.id)) : [];
}
function ht(e, n, t) {
  const a = [], s = /* @__PURE__ */ new Set();
  let o = e;
  for (; o && !s.has(o); ) {
    s.add(o);
    const f = n.get(o);
    if (!f) break;
    a.unshift(f.concept), o = t.get(o);
  }
  return a;
}
function Ys(e, n, t) {
  const a = e.trim().toLowerCase();
  if (!a) return [];
  const s = [];
  for (const o of n.values()) {
    if (!(o.concept.label || o.concept.id).toLowerCase().includes(a)) continue;
    const y = ht(o.concept.id, n, t);
    s.push({ concept: o.concept, isFolder: o.children.length > 0, path: y.slice(0, -1) });
  }
  return s.sort((o, f) => o.isFolder !== f.isFolder ? o.isFolder ? -1 : 1 : (o.concept.label || o.concept.id).localeCompare(f.concept.label || f.concept.id)).slice(0, 200);
}
function Zs(e) {
  return e.node_type === "document" ? "tabler:file-text" : e.is_root ? "tabler:hierarchy-2" : "tabler:point-filled";
}
const vt = {
  technology: "tabler:cpu",
  person: "tabler:user",
  organization: "tabler:building",
  location: "tabler:map-pin",
  event: "tabler:calendar-event",
  process: "tabler:route",
  product: "tabler:package",
  topic: "tabler:bookmark"
};
function eo(e) {
  return e.node_type === "document" ? "tabler:file-text" : e.is_root ? "tabler:hierarchy-2" : vt[(e.concept_type || "").toLowerCase()] || "tabler:folder";
}
function bt(e, n) {
  if (!e) return [];
  if (e.node_type === "document") return [e.id];
  const t = [], a = /* @__PURE__ */ new Set();
  for (const s of n)
    s.edge_type === "categorized_as" && s.to_node_id === e.id && !a.has(s.from_node_id) && (a.add(s.from_node_id), t.push(s.from_node_id));
  return t;
}
function to(e, n) {
  const t = [], a = /* @__PURE__ */ new Set();
  for (const s of n)
    s.edge_type === "categorized_as" && s.from_node_id === e && !a.has(s.to_node_id) && (a.add(s.to_node_id), t.push({ id: s.to_node_id, label: s.to_label || "" }));
  return t;
}
function no(e, n, t) {
  if (!e) return [];
  const a = [], s = /* @__PURE__ */ new Set();
  for (const o of n) {
    if (o.edge_type !== "subtopic_of" || o.to_node_id !== e.id || s.has(o.from_node_id)) continue;
    const f = t.get(o.from_node_id);
    f && (s.add(o.from_node_id), a.push(f));
  }
  return a.sort((o, f) => (o.label || "").localeCompare(f.label || ""));
}
function so(e, n, t) {
  if (!e) return [];
  const a = [], s = /* @__PURE__ */ new Set(), o = new Set(bt(e, n));
  for (const f of n) {
    if (f.edge_type === "subtopic_of" || f.edge_type === "categorized_as") continue;
    let y = "";
    if (f.from_node_id === e.id) y = f.to_node_id;
    else if (f.to_node_id === e.id) y = f.from_node_id;
    else continue;
    if (!y || s.has(y) || o.has(y)) continue;
    const k = t.get(y);
    k && (s.add(y), a.push({ concept: k, label: ut[f.edge_type || ""] || f.edge_type || "related" }));
  }
  return a;
}
function oo(e, n) {
  let t = 0;
  for (const a of n)
    a.edge_type === "subtopic_of" && a.to_node_id === e && t++;
  return t;
}
const _t = ["image/", "audio/", "video/"], gt = /* @__PURE__ */ new Set([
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
function ao(e) {
  const n = (e || "").toLowerCase();
  return _t.some((t) => n.startsWith(t)) || gt.has(n);
}
function io(e) {
  const n = e || {}, t = n.source_ref && typeof n.source_ref == "object" ? n.source_ref : {}, a = t.upload_id || n.upload_id;
  if (typeof a == "string" && a.trim()) return a.trim();
  const s = typeof t.external_id == "string" && t.external_id || typeof n.external_id == "string" && n.external_id || "";
  return s.startsWith("upload:") ? s.slice(7) : "";
}
function ge(e) {
  return !!e && typeof e == "object" && !Array.isArray(e);
}
function yt(e, n) {
  return e;
}
function kt(e, n, t) {
  if (n !== void 0 && !n) return null;
  const a = ge(e) ? e : {}, s = [
    a,
    ge(a.data) ? a.data : null,
    ge(a.payload) ? a.payload : null,
    ge(a.detail) ? a.detail : null
  ].filter(Boolean);
  for (const o of s) {
    if (o.event !== "component.meta.changed" && o.event !== "component.deleting" && o.event !== "component.deleted") continue;
    const f = String(o.component_id || ""), y = String(a.topic || o.topic || "");
    if (n === void 0) {
      if (!f && (!y.startsWith("component.") || y === "component.")) continue;
    } else if (f && f !== n || !f && y !== `component.${n}`) continue;
    const k = f || n || y.slice(10);
    return o.event === "component.deleting" && typeof o.deletion_job_id == "string" && o.deletion_job_id ? { event: o.event, component_id: k, deletion_job_id: o.deletion_job_id } : o.event !== "component.meta.changed" ? { event: o.event, component_id: k } : {
      event: "component.meta.changed",
      component_id: k,
      meta: yt(ge(o.meta) ? o.meta : {}),
      deleted: Array.isArray(o.deleted) ? o.deleted.map(String) : []
    };
  }
  return null;
}
function wt(e, n, t) {
  if (!e) return null;
  const a = He(`component.${e}`, (s) => {
    const o = kt(s, e);
    o && (o.event === "component.meta.changed" ? n(o) : t?.(o));
  });
  return typeof a == "function" ? a : null;
}
function lo(e) {
  if (typeof e != "object" || !e) return "";
  const { count: n, truncated: t, status: a } = e, s = a === "invalid" ? "Indexing stopped" : a === "paused" ? "Indexing paused" : a === "active" ? "Indexing" : "", o = s === "Indexing" ? "" : s;
  if (typeof n != "number" || !Number.isSafeInteger(n) || n < 0) return o;
  if (n === 0) return t === !0 ? s ? `${s} — waiting count unknown` : "Waiting count unknown" : o;
  const f = n > 100 || t === !0, y = `${Math.min(n, 100)}${f ? "+" : ""}`;
  return `${s ? `${s} — ` : ""}${y} ${n === 1 && !f ? "change" : "changes"} waiting`;
}
const $t = { class: "kx-shell" }, xt = { class: "kx-rail" }, Ct = { class: "kx-main" }, ro = /* @__PURE__ */ X({
  __name: "KbShell",
  setup(e) {
    return (n, t) => (u(), m("div", $t, [
      r("aside", xt, [
        xe(n.$slots, "rail")
      ]),
      r("main", Ct, [
        xe(n.$slots, "default")
      ])
    ]));
  }
}), St = ["aria-label", "title", "disabled"], Ce = /* @__PURE__ */ X({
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
    return (a, s) => (u(), m("button", {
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
      onClick: s[0] || (s[0] = (o) => t("click"))
    }, [
      M(l(U), {
        icon: e.icon,
        class: q(e.spin && "spin"),
        "aria-hidden": "true"
      }, null, 8, ["icon", "class"])
    ], 10, St));
  }
}), Et = { class: "kx-search" }, Mt = ["value", "placeholder"], qe = /* @__PURE__ */ X({
  __name: "SearchField",
  props: {
    modelValue: {},
    placeholder: {}
  },
  emits: ["update:modelValue", "enter", "clear"],
  setup(e, { emit: n }) {
    const t = n;
    return (a, s) => (u(), m("div", Et, [
      M(l(U), {
        class: "kx-search-ico",
        icon: "tabler:search",
        "aria-hidden": "true"
      }),
      r("input", {
        class: "kx-search-input",
        type: "text",
        value: e.modelValue,
        placeholder: e.placeholder || "Search…",
        onInput: s[0] || (s[0] = (o) => t("update:modelValue", o.target.value)),
        onKeyup: s[1] || (s[1] = it((o) => t("enter"), ["enter"]))
      }, null, 40, Mt),
      e.modelValue ? (u(), m("button", {
        key: 0,
        class: "kx-search-clear",
        "aria-label": "Clear",
        onClick: s[2] || (s[2] = (o) => {
          t("update:modelValue", ""), t("clear");
        })
      }, [
        M(l(U), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])) : L("", !0)
    ]));
  }
}), Tt = {
  class: "tb",
  role: "tablist"
}, At = ["aria-selected", "onClick"], It = {
  key: 1,
  class: "kx-count"
}, co = /* @__PURE__ */ X({
  __name: "KbTabs",
  props: {
    tabs: {},
    active: {}
  },
  emits: ["select"],
  setup(e, { emit: n }) {
    const t = n;
    return (a, s) => (u(), m("div", Tt, [
      (u(!0), m(re, null, ue(e.tabs, (o) => (u(), m("button", {
        key: o.id,
        class: q(["tb-tab", { on: e.active === o.id }]),
        role: "tab",
        "aria-selected": e.active === o.id,
        onClick: (f) => t("select", o.id)
      }, [
        o.icon ? (u(), Se(l(U), {
          key: 0,
          icon: o.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : L("", !0),
        P(" " + E(o.label) + " ", 1),
        o.count !== void 0 ? (u(), m("span", It, E(o.count), 1)) : L("", !0)
      ], 10, At))), 128))
    ]));
  }
}), uo = /* @__PURE__ */ X({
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
    return (a, s) => (u(), m("div", {
      class: q(["kx-notice", e.tone])
    }, [
      M(l(U), {
        icon: l(t),
        "aria-hidden": "true"
      }, null, 8, ["icon"]),
      r("span", null, [
        xe(a.$slots, "default")
      ])
    ], 2));
  }
}), Ut = ["aria-label"], Lt = { class: "kx-drawer-h" }, Ot = { class: "kx-drawer-title" }, Ft = { class: "kx-drawer-b" }, po = /* @__PURE__ */ X({
  __name: "KbDrawer",
  props: {
    open: { type: Boolean },
    title: {},
    icon: {}
  },
  emits: ["close"],
  setup(e, { emit: n }) {
    const t = e, a = n;
    function s(o) {
      o.key === "Escape" && a("close");
    }
    return ye(() => t.open, (o) => {
      o ? window.addEventListener("keydown", s) : window.removeEventListener("keydown", s);
    }), Ee(() => window.removeEventListener("keydown", s)), (o, f) => (u(), Se(Ke, { name: "kx-drawer" }, {
      default: We(() => [
        e.open ? (u(), m("div", {
          key: 0,
          class: "kx-drawer-mask",
          onClick: f[1] || (f[1] = Me((y) => a("close"), ["self"]))
        }, [
          r("aside", {
            class: "kx-drawer",
            role: "dialog",
            "aria-label": e.title
          }, [
            r("div", Lt, [
              r("span", Ot, [
                M(l(U), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                P(E(e.title), 1)
              ]),
              M(Ce, {
                icon: "tabler:x",
                label: "Close",
                onClick: f[0] || (f[0] = (y) => a("close"))
              })
            ]),
            r("div", Ft, [
              xe(o.$slots, "default")
            ])
          ], 8, Ut)
        ])) : L("", !0)
      ]),
      _: 3
    }));
  }
});
function Nt(e) {
  const n = O(""), t = O([]), a = O(""), s = O(""), o = O(""), f = O(null), y = O(!1), k = O(""), C = O(!1);
  let c = null;
  function g() {
    c && (clearTimeout(c), c = null), n.value = "", t.value = [], a.value = "", s.value = "", o.value = "", f.value = null, C.value = !1, k.value = "";
  }
  async function d(R = 20) {
    const N = e(), F = n.value.trim();
    if (!F || !N) {
      t.value = [], C.value = !1;
      return;
    }
    y.value = !0, k.value = "", f.value = null, s.value = "", o.value = "", C.value = !0;
    try {
      const { data: $ } = await Y.get(`/api/v1/kb10/${N}/search?q=${encodeURIComponent(F)}&limit=${R}`);
      if ($?.success) {
        t.value = $.results || [], a.value = "", f.value = $.retrieval?.analysis?.status === "unavailable" ? $.retrieval.analysis : null;
        const K = $.retrieval?.rerank;
        K?.status === "degraded" && (o.value = K.reason === "length" ? "Reranking reached the model output limit. Showing retrieval order." : "Reranking could not complete. Showing retrieval order.");
      } else k.value = $?.error || "search failed";
    } catch ($) {
      k.value = $?.response?.data?.error || $?.message || "search error", le.handleError($?.response?.status === 401 ? "auth-expired" : "other", $);
    } finally {
      y.value = !1;
    }
  }
  async function T(R = 8) {
    const N = e(), F = n.value.trim();
    if (!F || !N) {
      t.value = [], a.value = "", C.value = !1;
      return;
    }
    y.value = !0, k.value = "", f.value = null, a.value = "", s.value = "", o.value = "", C.value = !0;
    try {
      const { data: $ } = await Y.post(`/api/v1/knowledge/${N}/ask`, { query: F, limit: R });
      $?.success ? (t.value = $.results || [], $.mode === "query" ? s.value = $.answer : a.value = String($.answer || "")) : k.value = $?.error || "ask failed";
    } catch ($) {
      const K = $?.response?.data;
      k.value = K?.error || $?.message || "ask error", le.handleError($?.response?.status === 401 ? "auth-expired" : "other", $);
    } finally {
      y.value = !1;
    }
  }
  function w(R = 300) {
    if (c && clearTimeout(c), !n.value.trim()) {
      t.value = [], C.value = !1;
      return;
    }
    c = setTimeout(() => d(), R);
  }
  return Ee(() => {
    c && clearTimeout(c);
  }), { query: n, results: t, answer: a, queryNotice: s, rerankNotice: o, analysisUnavailable: f, loading: y, error: k, performed: C, run: d, ask: T, runDebounced: w, clear: g };
}
function Oe(e) {
  return e == null ? "" : `${Math.round(e * 100)}%`;
}
const Rt = {
  key: 0,
  class: "kc-search-pop"
}, Dt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Pt = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, Bt = {
  key: 2,
  class: "kc-search-state err"
}, zt = {
  key: 3,
  class: "kc-search-hits"
}, qt = ["onMousedown"], jt = { class: "kc-search-hit-h" }, Vt = {
  key: 0,
  class: "kc-search-r-doc"
}, Kt = { class: "kc-search-hit-kind" }, Wt = {
  key: 1,
  class: "kc-search-hit-score"
}, Gt = { class: "kc-search-hit-body" }, Ht = {
  key: 4,
  class: "kc-search-state"
}, Xt = {
  key: 5,
  class: "kc-search-state"
}, Jt = {
  key: 1,
  class: "kc-search-panel"
}, Qt = { class: "kc-search-bar" }, Yt = {
  key: 0,
  class: "kc-search-modes"
}, Zt = { class: "kc-search-field" }, en = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, tn = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, nn = {
  key: 2,
  class: "kc-search-state",
  role: "status"
}, sn = {
  key: 3,
  class: "kc-search-err"
}, on = {
  key: 4,
  class: "kc-search-skel"
}, an = {
  key: 0,
  class: "kc-ans"
}, ln = { class: "kc-ans-h" }, rn = { class: "kc-ans-body" }, cn = {
  key: 0,
  class: "kc-ans-sim"
}, un = { class: "kc-search-results" }, dn = {
  key: 0,
  class: "kc-search-results-h"
}, pn = ["onClick"], fn = { class: "kc-search-r-h" }, mn = {
  key: 0,
  class: "kc-search-r-doc"
}, hn = { class: "kc-search-hit-kind" }, vn = {
  key: 1,
  class: "kc-search-r-llm"
}, bn = {
  key: 2,
  class: "kc-search-hit-score"
}, _n = { class: "kc-search-r-body" }, gn = {
  key: 0,
  class: "kc-search-r-open"
}, yn = {
  key: 6,
  class: "kc-search-zero"
}, kn = {
  key: 7,
  class: "kc-search-zero"
}, wn = { class: "kc-search-zero-t" }, fo = /* @__PURE__ */ X({
  __name: "KbSearch",
  props: {
    kbId: {},
    layout: { default: "panel" },
    ask: { type: Boolean },
    placeholder: {}
  },
  emits: ["open", "close"],
  setup(e, { emit: n }) {
    const t = e, a = n, { query: s, results: o, answer: f, queryNotice: y, rerankNotice: k, analysisUnavailable: C, loading: c, error: g, performed: d, run: T, ask: w, runDebounced: R, clear: N } = Nt(() => t.kbId), F = O("search"), $ = O(!1), K = O(""), W = V(() => t.layout === "panel" && t.ask && F.value === "ask"), J = V(() => W.value && !y.value), ce = V(() => c.value ? "tabler:hourglass" : W.value ? "tabler:sparkles" : "tabler:arrow-right"), Z = V(() => o.value[0]), Q = V(() => J.value ? o.value.slice(1) : o.value), de = V(() => t.layout === "rail" && $.value && s.value.trim() !== "" && (c.value || d.value || !!g.value));
    function H() {
      s.value.trim() && (K.value = s.value.trim(), W.value ? w(8) : T(20));
    }
    function B() {
      t.layout === "rail" && R(300);
    }
    function pe(j) {
      F.value = j, d.value && s.value.trim() && H();
    }
    function ee(j) {
      a("open", j), t.layout === "rail" && (N(), $.value = !1);
    }
    return (j, A) => e.layout === "rail" ? (u(), m("div", {
      key: 0,
      class: "kc-search-rail",
      onFocusin: A[2] || (A[2] = (I) => $.value = !0),
      onFocusout: A[3] || (A[3] = (I) => $.value = !1)
    }, [
      M(qe, {
        modelValue: l(s),
        "onUpdate:modelValue": [
          A[0] || (A[0] = (I) => De(s) ? s.value = I : null),
          B
        ],
        placeholder: e.placeholder || "Search…",
        onEnter: A[1] || (A[1] = (I) => l(T)(20)),
        onClear: l(N)
      }, null, 8, ["modelValue", "placeholder", "onClear"]),
      de.value ? (u(), m("div", Rt, [
        l(C) ? (u(), m("p", Dt, "Showing direct matches. No model is assigned to " + E(l(C).model) + ".", 1)) : L("", !0),
        l(k) ? (u(), m("p", Pt, E(l(k)), 1)) : L("", !0),
        l(g) ? (u(), m("div", Bt, [
          M(l(U), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          r("span", null, E(l(g)), 1)
        ])) : l(o).length ? (u(), m("div", zt, [
          (u(!0), m(re, null, ue(l(o), (I) => (u(), m("button", {
            key: I.id,
            class: "kc-search-hit",
            onMousedown: Me((se) => ee(I), ["prevent"])
          }, [
            r("span", jt, [
              l(ke)(I) ? (u(), m("span", Vt, [
                M(l(U), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(E(l(ke)(I)), 1)
              ])) : L("", !0),
              r("span", Kt, E(I.node_type || "result"), 1),
              I.similarity != null ? (u(), m("span", Wt, E(l(Oe)(I.similarity)), 1)) : L("", !0)
            ]),
            r("span", Gt, E(l(Le)(I.content, 160)), 1)
          ], 40, qt))), 128))
        ])) : l(d) && !l(c) ? (u(), m("div", Ht, [
          M(l(U), {
            icon: "tabler:search-off",
            "aria-hidden": "true"
          }),
          A[9] || (A[9] = r("span", null, "No passages matched.", -1))
        ])) : l(c) ? (u(), m("div", Xt, [
          M(l(U), {
            icon: "tabler:hourglass",
            class: "kc-search-busy-ico",
            "aria-hidden": "true"
          }),
          A[10] || (A[10] = r("span", null, "Searching…", -1))
        ])) : L("", !0)
      ])) : L("", !0)
    ], 32)) : (u(), m("div", Jt, [
      r("div", Qt, [
        e.ask ? (u(), m("div", Yt, [
          r("button", {
            class: q(["kc-search-mode", { on: F.value === "search" }]),
            onClick: A[4] || (A[4] = (I) => pe("search"))
          }, [
            M(l(U), {
              icon: "tabler:search",
              "aria-hidden": "true"
            }),
            A[11] || (A[11] = P(" Search ", -1))
          ], 2),
          r("button", {
            class: q(["kc-search-mode", { on: F.value === "ask" }]),
            onClick: A[5] || (A[5] = (I) => pe("ask"))
          }, [
            M(l(U), {
              icon: "tabler:message-question",
              "aria-hidden": "true"
            }),
            A[12] || (A[12] = P(" Ask ", -1))
          ], 2)
        ])) : L("", !0),
        r("div", Zt, [
          M(qe, {
            modelValue: l(s),
            "onUpdate:modelValue": A[6] || (A[6] = (I) => De(s) ? s.value = I : null),
            placeholder: W.value ? "Ask this knowledge base a question…" : "Search every indexed passage…",
            onEnter: H
          }, null, 8, ["modelValue", "placeholder"])
        ]),
        M(Ce, {
          icon: ce.value,
          label: W.value ? "Ask" : "Search",
          variant: "bordered",
          active: l(c),
          disabled: !l(s).trim() || l(c),
          onClick: H
        }, null, 8, ["icon", "label", "active", "disabled"]),
        M(Ce, {
          icon: "tabler:x",
          label: "Close search",
          onClick: A[7] || (A[7] = (I) => a("close"))
        })
      ]),
      l(C) ? (u(), m("p", en, "Showing direct matches. No model is assigned to " + E(l(C).model) + ".", 1)) : L("", !0),
      l(k) ? (u(), m("p", tn, E(l(k)), 1)) : L("", !0),
      l(y) ? (u(), m("p", nn, E(l(y)), 1)) : L("", !0),
      l(g) ? (u(), m("div", sn, [
        M(l(U), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        r("span", null, E(l(g)), 1)
      ])) : l(c) ? (u(), m("div", on, [
        (u(), m(re, null, ue(3, (I) => r("div", {
          key: I,
          class: "kc-search-skel-row"
        })), 64))
      ])) : l(o).length ? (u(), m(re, { key: 5 }, [
        J.value ? (u(), m("div", an, [
          r("div", ln, [
            M(l(U), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            P(" " + E(l(f) ? "Answer" : "Best match") + ' for "' + E(K.value) + '"', 1)
          ]),
          r("p", rn, E(l(f) || l(Le)(Z.value?.content, 700)), 1),
          Z.value?.parent_id ? (u(), m("button", {
            key: 0,
            class: "kc-ans-src",
            onClick: A[8] || (A[8] = (I) => ee(Z.value))
          }, [
            M(l(U), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            A[13] || (A[13] = P(" Open source document ", -1)),
            Z.value?.similarity != null ? (u(), m("span", cn, E(l(Oe)(Z.value?.similarity)), 1)) : L("", !0)
          ])) : L("", !0)
        ])) : L("", !0),
        r("div", un, [
          J.value && Q.value.length ? (u(), m("div", dn, "Sources")) : L("", !0),
          (u(!0), m(re, null, ue(Q.value, (I) => (u(), m("button", {
            key: I.id,
            class: q(["kc-search-result", { link: !!I.parent_id }]),
            onClick: (se) => ee(I)
          }, [
            r("div", fn, [
              l(ke)(I) ? (u(), m("span", mn, [
                M(l(U), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(E(l(ke)(I)), 1)
              ])) : L("", !0),
              r("span", hn, E(I.node_type || "passage"), 1),
              I.llm_score != null ? (u(), m("span", vn, "Relevance " + E(Math.round(I.llm_score)), 1)) : L("", !0),
              I.similarity != null ? (u(), m("span", bn, E(l(Oe)(I.similarity)), 1)) : L("", !0)
            ]),
            r("p", _n, E(l(Le)(I.content, 360)), 1),
            I.parent_id ? (u(), m("span", gn, [
              M(l(U), {
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              }),
              A[14] || (A[14] = P(" Open document", -1))
            ])) : L("", !0)
          ], 10, pn))), 128))
        ])
      ], 64)) : l(d) ? (u(), m("div", yn, [
        M(l(U), {
          icon: "tabler:search-off",
          "aria-hidden": "true"
        }),
        A[15] || (A[15] = r("div", { class: "kc-search-zero-t" }, "No matches", -1)),
        A[16] || (A[16] = r("div", { class: "kc-search-zero-s" }, "Try different terms or rephrase your question.", -1))
      ])) : (u(), m("div", kn, [
        M(l(U), {
          icon: W.value ? "tabler:message-question" : "tabler:search",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        r("div", wn, E(W.value ? "Ask your knowledge base" : "Search your knowledge base"), 1)
      ]))
    ]));
  }
}), $n = ["aria-label"], xn = { class: "kc-orig-h" }, Cn = { class: "kc-orig-title" }, Sn = { class: "kc-orig-title-t" }, En = { class: "kc-orig-b" }, Mn = ["content-type", "source-url", "filename"], mo = /* @__PURE__ */ X({
  __name: "OriginalOverlay",
  props: {
    open: { type: Boolean },
    title: {},
    contentType: {},
    sourceUrl: {},
    filename: {},
    contained: { type: Boolean, default: !1 }
  },
  emits: ["close"],
  setup(e, { emit: n }) {
    const t = e, a = n, s = O(null);
    function o() {
      if (t.contained) return;
      const d = s.value;
      d && d.requestFullscreen && !document.fullscreenElement && d.requestFullscreen().catch(() => {
      });
    }
    function f() {
      document.fullscreenElement && document.exitFullscreen().catch(() => {
      });
    }
    function y(d) {
      d.key === "Escape" && a("close");
    }
    function k() {
      t.open && !document.fullscreenElement && a("close");
    }
    ye(() => t.open, (d) => {
      d ? (window.addEventListener("keydown", y), lt(o)) : (window.removeEventListener("keydown", y), f());
    });
    const C = O(""), c = O("");
    async function g() {
      if (C.value = "", c.value = "", !(!t.open || !t.sourceUrl))
        try {
          const { data: d } = await Y.get(t.sourceUrl);
          d?.success && typeof d.url == "string" && (C.value = d.url, c.value = typeof d.content_type == "string" ? d.content_type : "");
        } catch {
        }
    }
    return ye(() => [t.open, t.sourceUrl], g, { immediate: !0 }), Ge(() => {
      t.contained || document.addEventListener("fullscreenchange", k);
    }), Ee(() => {
      document.removeEventListener("fullscreenchange", k), window.removeEventListener("keydown", y), f();
    }), (d, T) => (u(), Se(Ke, { name: "kc-orig" }, {
      default: We(() => [
        e.open ? (u(), m("div", {
          key: 0,
          ref_key: "maskRef",
          ref: s,
          class: q(["kc-orig-mask", { "kc-orig-contained": e.contained }]),
          onClick: T[1] || (T[1] = Me((w) => a("close"), ["self"]))
        }, [
          r("section", {
            class: "kc-orig",
            role: "dialog",
            "aria-label": e.title
          }, [
            r("header", xn, [
              r("span", Cn, [
                M(l(U), {
                  icon: "tabler:file-search",
                  "aria-hidden": "true"
                }),
                r("span", Sn, E(e.title), 1)
              ]),
              M(Ce, {
                icon: "tabler:x",
                label: "Close",
                onClick: T[0] || (T[0] = (w) => a("close"))
              })
            ]),
            r("div", En, [
              C.value ? (u(), m("wc-resource-view", {
                key: C.value,
                class: "kc-orig-rv",
                "content-type": c.value || e.contentType,
                "source-url": C.value,
                filename: e.filename
              }, null, 8, Mn)) : L("", !0)
            ])
          ], 8, $n)
        ], 2)) : L("", !0)
      ]),
      _: 1
    }));
  }
}), ho = /* @__PURE__ */ X({
  __name: "ViewOriginalButton",
  props: {
    label: {}
  },
  emits: ["open"],
  setup(e, { emit: n }) {
    const t = n;
    return (a, s) => (u(), m("button", {
      type: "button",
      class: "kx-btn kx-btn-ghost sm",
      onClick: s[0] || (s[0] = (o) => t("open"))
    }, [
      M(l(U), {
        icon: "tabler:file-search",
        "aria-hidden": "true"
      }),
      r("span", null, E(e.label || "View original"), 1)
    ]));
  }
}), Tn = { class: "kc-docsum" }, An = { class: "kc-docsum-h" }, vo = /* @__PURE__ */ X({
  __name: "KbSummary",
  props: {
    text: {},
    label: { default: "Summary" },
    icon: { default: "tabler:file-description" },
    collapsible: { type: Boolean }
  },
  setup(e) {
    const n = e, t = O(!1), a = V(() => n.collapsible === !0 && n.text.length > 320);
    return (s, o) => (u(), m("section", Tn, [
      r("div", An, [
        M(l(U), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        P(" " + E(e.label), 1)
      ]),
      r("p", {
        class: q(["kc-docsum-b", { clamp: a.value && !t.value }])
      }, E(e.text), 3),
      a.value ? (u(), m("button", {
        key: 0,
        class: "kc-docsum-more",
        type: "button",
        onClick: o[0] || (o[0] = (f) => t.value = !t.value)
      }, E(t.value ? "Show less" : "Show more"), 1)) : L("", !0)
    ]));
  }
}), In = { class: "kx-empty kx-empty-spacious" }, Un = { class: "kx-empty-title" }, Ln = {
  key: 0,
  class: "kx-empty-sub"
}, bo = /* @__PURE__ */ X({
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
    return (a, s) => (u(), m("div", In, [
      r("div", {
        class: q(["kx-empty-ico", e.tone === "muted" ? "muted" : "primary"])
      }, [
        M(l(U), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ], 2),
      r("div", Un, E(e.title), 1),
      e.hint ? (u(), m("div", Ln, E(e.hint), 1)) : L("", !0),
      e.cta ? (u(), m("button", {
        key: 1,
        class: "kx-btn kx-btn-primary kx-empty-cta",
        onClick: s[0] || (s[0] = (o) => t("cta"))
      }, [
        e.ctaIcon ? (u(), Se(l(U), {
          key: 0,
          icon: e.ctaIcon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : L("", !0),
        P(" " + E(e.cta), 1)
      ])) : L("", !0)
    ]));
  }
}), On = /* @__PURE__ */ new Set(["http:", "https:", "mailto:"]), Fn = /^data:image\/(png|jpeg|jpg|gif|webp);base64,[a-z0-9+/=\s]+$/i;
function Je(e) {
  let n = "";
  for (let t = 0; t < e.length; t++) {
    const a = e.charCodeAt(t);
    a >= 32 && a !== 127 && (n += e[t]);
  }
  return n.trim();
}
function Nn(e) {
  const n = Je(e);
  if (!n) return !1;
  if (n.startsWith("#") || n.startsWith("/") && !n.startsWith("//")) return !0;
  const t = n.match(/^([a-z][a-z0-9+.-]*:)/i);
  return t ? On.has(t[1].toLowerCase()) : !n.startsWith("//");
}
function Rn(e) {
  const n = Je(e);
  if (!n) return !1;
  if (n.startsWith("/") && !n.startsWith("//")) return !0;
  if (n.toLowerCase().startsWith("data:")) return Fn.test(n);
  const t = n.match(/^([a-z][a-z0-9+.-]*:)/i);
  if (!t) return !n.startsWith("//");
  const a = t[1].toLowerCase();
  return a === "http:" || a === "https:";
}
function Dn(e) {
  if (!e) return "";
  let n = e.replace(/\r\n/g, `
`).replace(/\r/g, `
`);
  return n = n.replace(/<\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*>[\s\S]*?<\s*\/\s*\1\s*>/gi, ""), n = n.replace(/<\s*\/?\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*\/?>/gi, ""), n = n.replace(/(<[a-z][^>]*?)\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, "$1"), n = n.replace(/!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (t, a, s, o) => Rn(s) ? o ? `![${a}](${s} "${o}")` : `![${a}](${s})` : a ? `[blocked image: ${a}]` : ""), n = n.replace(/(^|[^!])\[([^\]]+)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (t, a, s, o, f) => Nn(o) ? f ? `${a}[${s}](${o} "${f}")` : `${a}[${s}](${o})` : `${a}${s}`), n;
}
function _o(e, n) {
  const t = (e || "").split(`
`), a = (n || "").split(`
`);
  if (t.length * a.length > 16e4) {
    let c = 0;
    const g = Math.min(t.length, a.length);
    for (; c < g && t[c] === a[c]; ) c++;
    let d = 0;
    for (; d < g - c && t[t.length - 1 - d] === a[a.length - 1 - d]; ) d++;
    const T = [];
    for (let w = 0; w < c; w++) T.push({ kind: "same", text: t[w] });
    for (let w = c; w < t.length - d; w++) T.push({ kind: "del", text: t[w] });
    for (let w = c; w < a.length - d; w++) T.push({ kind: "add", text: a[w] });
    for (let w = t.length - d; w < t.length; w++) T.push({ kind: "same", text: t[w] });
    return T;
  }
  const s = t.length, o = a.length, f = Array.from({ length: s + 1 }, () => new Uint16Array(o + 1));
  for (let c = s - 1; c >= 0; c--)
    for (let g = o - 1; g >= 0; g--)
      f[c][g] = t[c] === a[g] ? f[c + 1][g + 1] + 1 : Math.max(f[c + 1][g], f[c][g + 1]);
  const y = [];
  let k = 0, C = 0;
  for (; k < s && C < o; )
    t[k] === a[C] ? (y.push({ kind: "same", text: t[k] }), k++, C++) : f[k + 1][C] >= f[k][C + 1] ? y.push({ kind: "del", text: t[k++] }) : y.push({ kind: "add", text: a[C++] });
  for (; k < s; ) y.push({ kind: "del", text: t[k++] });
  for (; C < o; ) y.push({ kind: "add", text: a[C++] });
  return y;
}
const Qe = /* @__PURE__ */ new Set([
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
]), Ze = /* @__PURE__ */ new Set([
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
]), et = /* @__PURE__ */ new Set([
  "application/json",
  "application/javascript",
  "application/xml"
]), Pn = [
  ...Array.from(Qe),
  ...Array.from(Ye)
].map((e) => `.${e}`), Bn = [
  ...Pn,
  "text/*",
  ...Array.from(et),
  ...Array.from(Ze)
].join(","), zn = "This file type is not supported for knowledge ingestion. Use text, Markdown, CSV, JSON, HTML, PDF, or Office documents.";
function qn(e) {
  const n = String(e || "").toLowerCase().split("/").pop() || "", t = n.lastIndexOf(".");
  return t >= 0 ? n.slice(t + 1) : "";
}
function jn(e) {
  const n = String(e.type || "").toLowerCase();
  if (n.startsWith("text/") || Ze.has(n) || et.has(n)) return !0;
  const t = qn(e.name);
  return Qe.has(t) || Ye.has(t);
}
const je = ["uploading", "processing", "retrying"], Ve = ["error", "failed", "enqueue_failed"], Vn = ["pending", "uploaded", "queued", "processing"], Fe = "Upload could not be confirmed. Retry this file to continue.";
function Kn(e, n) {
  const t = O([]), a = O(!1), s = O(""), o = O("");
  let f = 0;
  const y = (i) => `${i}${++f}`, k = /* @__PURE__ */ new Map(), C = /* @__PURE__ */ new Map(), c = [];
  let g, d = !1;
  const T = V(() => a.value || t.value.some((i) => je.includes(i.status)));
  function w() {
    s.value = "", o.value = "";
  }
  function R() {
    k.clear();
    for (const i of C.values()) i();
    g !== void 0 && clearTimeout(g), g = void 0, d = !1;
    for (const i of c.splice(0)) clearTimeout(i);
    t.value = [];
  }
  function N() {
    t.value = t.value.filter((i) => i.status !== "done");
  }
  function F(i, p) {
    t.value = t.value.map((v) => v.key === i ? { ...v, ...p } : v);
  }
  function $(i) {
    return t.value.find((p) => p.key === i && p.targetKb === e());
  }
  function K(i) {
    return i.status === "error" && i.targetKb === e() && !i.needsFileSelection && (!!i.uuid || k.has(i.key));
  }
  function W() {
    for (const i of c.splice(0)) clearTimeout(i);
    for (const i of [2500, 8e3, 2e4]) c.push(setTimeout(() => n(!1), i));
  }
  function J() {
    const i = t.value.filter((p) => p.status === "done").length;
    s.value = i > 1 ? `Added ${i} items to the library.` : "Added to the library.";
  }
  function ce() {
    return t.value.some((i) => i.targetKb && je.includes(i.status));
  }
  function Z() {
    !d || ce() || (d = !1, g !== void 0 && clearTimeout(g), g = void 0, n(!1), W());
  }
  function Q(i, p, v = !1) {
    $(i) && (F(i, { status: "error", error: p, needsFileSelection: v }), Z());
  }
  function de(i) {
    const p = t.value.find((v) => v.key === i);
    !p || p.status === "done" || (F(i, { status: "done", error: void 0 }), J(), d = !0, ce() && g === void 0 && (g = setTimeout(() => {
      g = void 0, n(!1);
    }, 2500)), Z());
  }
  function H(i, p) {
    t.value = [...t.value, { key: y("q"), name: i, uuid: p, status: "done" }], J(), n(!0), W();
  }
  function B(i) {
    return !!i && typeof i == "object" && !Array.isArray(i);
  }
  function pe(i) {
    const p = B(i) ? i : {};
    return String(p.topic || "");
  }
  function ee(i) {
    const p = B(i) ? i : {}, v = [
      p,
      B(p.data) ? p.data : null,
      B(p.payload) ? p.payload : null,
      B(p.detail) ? p.detail : null
    ].filter(Boolean);
    for (const _ of v)
      if (typeof _.uuid == "string" && typeof _.status == "string") return _;
    return {};
  }
  function j(i, p) {
    if (!B(i)) return p;
    const v = i.details;
    return (B(v) ? [v.details, v.message, v.error, i.error] : [v, i.error]).find((S) => typeof S == "string" && !!S.trim()) || p;
  }
  function A(i) {
    return `/api/v1/uploads/${encodeURIComponent(i)}`;
  }
  async function I(i) {
    try {
      const { data: p } = await Y.get(A(i)), v = B(p?.upload) ? p.upload : B(p) ? p : {};
      if (v.uuid !== i || typeof v.status != "string") throw new Error(Fe);
      return v;
    } catch (p) {
      if (p?.response?.status === 404) return;
      throw p;
    }
  }
  function se(i, p, v, _ = !1) {
    if (!$(i)) return;
    k.delete(i), C.get(i)?.(), F(i, { status: "processing", error: void 0, needsFileSelection: !1 });
    const S = `upload:${p}`, D = [];
    let ae, te = _;
    function z() {
      C.delete(i), ae?.();
      for (const G of D) clearTimeout(G);
    }
    function be(G, ie = !1) {
      if (C.get(i) !== z || !$(i)) return;
      const Ue = String(G.status);
      Vn.includes(Ue) && (te = !1), Ve.includes(Ue) && (!te || ie) ? (z(), Q(i, String(G.error || G.error_details || "File processing failed"))) : Ue === "completed" && (z(), de(i));
    }
    async function Ie(G = !1) {
      try {
        const ie = await I(p);
        ie && be(ie, G);
      } catch {
      }
    }
    if (C.set(i, z), v && be(v), !C.has(i)) return;
    const Re = He("@message", (G) => {
      if (pe(G) !== S) return;
      const ie = ee(G);
      ie.uuid === p && (_ && ie.status !== "completed" ? Ie() : be(ie));
    });
    typeof Re == "function" && (ae = Re), v || Ie();
    for (const G of [1500, 5e3, 15e3]) D.push(setTimeout(() => {
      Ie(G === 15e3);
    }, G));
  }
  function Te(i) {
    const p = i.meta || {};
    String(p.status || "") === "error" && (o.value = String(p.last_error || "Embedding failed"));
  }
  let oe = null, fe = 0;
  function Ae(i) {
    const p = ++fe;
    if (oe && (oe(), oe = null), !i) return;
    const v = wt(i, Te);
    if (p !== fe) {
      v && v();
      return;
    }
    oe = v;
  }
  ye(() => e(), (i) => {
    Ae(i);
  }, { immediate: !0 }), Ee(() => {
    R(), fe++, oe && oe();
  });
  async function x(i, p, v, _ = !1) {
    try {
      const S = await I(p);
      if (S) {
        se(i, p, S);
        return;
      }
    } catch {
    }
    Q(i, v, _);
  }
  async function h(i, p, v, _) {
    F(i, { status: "uploading", error: void 0 });
    try {
      const S = new FormData();
      S.append("file", v), S.append("upload_token", _);
      const { data: D } = await Y.post("/api/v1/uploads", S, {
        headers: { "Content-Type": "multipart/form-data" }
      });
      D?.success && D.uuid === p ? se(i, p) : await x(i, p, j(D, Fe));
    } catch (S) {
      const D = S?.response?.data, ae = S?.response?.status, te = ae === 400, z = j(D, S?.message || "Upload failed");
      te && k.delete(i), await x(
        i,
        p,
        te ? `${z}. Select this file again to start a new upload.` : z,
        te
      ), ae === 401 && le.handleError("auth-expired", S);
    }
  }
  async function b(i, p) {
    const v = k.get(i);
    if (v)
      try {
        const { data: _ } = await Y.post(`/api/v1/knowledge/${encodeURIComponent(p)}/upload-token`);
        if (!$(i)) return;
        if (!_?.success || typeof _.upload_token != "string" || !_.upload_token || typeof _.upload_id != "string" || !_.upload_id) {
          Q(i, j(_, "Could not get an upload token and file ID"));
          return;
        }
        v.token = _.upload_token, F(i, { uuid: _.upload_id }), await h(i, _.upload_id, v.file, _.upload_token);
      } catch (_) {
        Q(i, j(_?.response?.data, _?.message || "Could not get an upload token")), _?.response?.status === 401 && le.handleError("auth-expired", _);
      }
  }
  async function me(i) {
    const p = $(i);
    if (!p?.targetKb || !K(p)) return;
    const v = p.uuid;
    if (!v) {
      F(i, { status: "uploading", error: void 0 }), await b(i, p.targetKb);
      return;
    }
    F(i, { status: "retrying", error: void 0 });
    try {
      const _ = await I(v);
      if (!$(i)) return;
      if (_)
        if (!Ve.includes(String(_.status)))
          se(i, v, _);
        else {
          k.delete(i);
          const { data: S } = await Y.post(`${A(v)}/retry`);
          S?.success && S.upload_id === v ? se(i, v, void 0, !0) : await x(i, v, S?.error || "Could not retry file processing");
        }
      else {
        const S = k.get(i);
        S?.token ? await h(i, v, S.file, S.token) : Q(i, "Upload not found. Select this file again to start a new upload.", !0);
      }
    } catch (_) {
      await x(i, v, _?.response?.data?.error || Fe), _?.response?.status === 401 && le.handleError("auth-expired", _);
    }
  }
  function Ne(i) {
    const p = e();
    if (p) {
      w();
      for (const v of Array.from(i)) {
        if (!jn(v)) {
          o.value = zn;
          continue;
        }
        const _ = y("f");
        k.set(_, { file: v }), t.value = [...t.value, { key: _, name: v.name, targetKb: p, status: "uploading" }], b(_, p);
      }
    }
  }
  function tt(i) {
    Ne([i]);
  }
  async function nt(i = 100, p = 0) {
    const { data: v } = await Y.get(`/api/v1/uploads/list?limit=${i}&offset=${p}`), S = (Array.isArray(v?.uploads) ? v.uploads : []).map((D) => ({
      uuid: String(D.uuid),
      filename: String(D.filename || D.meta && D.meta.filename || D.uuid),
      mime_type: D.mime_type,
      size: D.size,
      status: D.status,
      created_at: D.created_at
    }));
    return { uploads: S, total: Number(v?.meta?.total ?? S.length) };
  }
  async function st(i, p) {
    const v = e();
    if (!(!v || !i.length)) {
      w(), a.value = !0;
      try {
        const { data: _ } = await Y.post(`/api/v1/knowledge/${v}/ingest-upload`, {
          upload_ids: i.map((z) => z.uuid),
          ...p ? { reingest: !0 } : {}
        }, p ? { headers: { "Idempotency-Key": p } } : void 0);
        if (p && _?.reingest !== !0) {
          o.value = "Re-ingest requires an updated Knowledge service";
          return;
        }
        const S = Array.isArray(_?.results) ? _.results : [], D = (z) => i.find((be) => be.uuid === z)?.name || z;
        let ae = !1;
        for (const z of S)
          z?.success && (ae = !0, H(D(String(z.upload_id)), String(z.upload_id)));
        const te = p ? S.find((z) => z?.success === !1) : void 0;
        (te || !ae) && (o.value = te?.error || _?.error || "Could not ingest the selected uploads");
      } catch (_) {
        o.value = _?.response?.data?.error || _?.message || "Ingest error", le.handleError(_?.response?.status === 401 ? "auth-expired" : "other", _);
      } finally {
        a.value = !1;
      }
    }
  }
  async function ot(i, p, v) {
    const _ = e();
    if (!(!i.trim() || !_)) {
      w(), a.value = !0;
      try {
        const S = p.trim() ? { title: p.trim() } : void 0, { data: D } = await Y.post(`/api/v1/knowledge/${_}/ingest`, { content: i, content_type: v, metadata: S });
        D?.success ? H(p.trim() || "Pasted text") : o.value = D?.error || "Ingestion failed";
      } catch (S) {
        o.value = S?.response?.data?.error || S?.message || "Ingestion error", le.handleError(S?.response?.status === 401 ? "auth-expired" : "other", S);
      } finally {
        a.value = !1;
      }
    }
  }
  async function at(i, p) {
    const v = e(), _ = i.trim();
    if (!_ || !v) return !1;
    w(), a.value = !0;
    try {
      const { data: S } = await Y.post(`/api/v1/kb10/${v}/documents`, {
        title: _,
        content: p,
        content_type: "text/markdown"
      });
      return S?.success ? (n(!0), W(), !0) : (o.value = S?.error || "Could not create document", !1);
    } catch (S) {
      return o.value = S?.response?.data?.error || S?.message || "Could not create document", le.handleError(S?.response?.status === 401 ? "auth-expired" : "other", S), !1;
    } finally {
      a.value = !1;
    }
  }
  return {
    items: t,
    busy: T,
    okMsg: V(() => s.value),
    errMsg: V(() => o.value),
    reset: w,
    clearItems: R,
    clearDone: N,
    uploadFile: tt,
    uploadFiles: Ne,
    canRetry: K,
    retryFile: me,
    listMyUploads: nt,
    ingestExistingUploads: st,
    ingestText: ot,
    createDocument: at
  };
}
const Wn = { class: "ap" }, Gn = {
  class: "ap-modes",
  role: "tablist"
}, Hn = ["aria-selected", "onClick"], Xn = {
  key: 0,
  class: "ap-msg err"
}, Jn = {
  key: 1,
  class: "ap-pane"
}, Qn = ["accept"], Yn = {
  key: 2,
  class: "ap-pane"
}, Zn = { class: "ap-form" }, es = { class: "ap-field" }, ts = { class: "ap-field" }, ns = { class: "ap-label-row" }, ss = {
  key: 0,
  class: "ap-count"
}, os = { class: "ap-actions" }, as = { class: "ap-hint" }, is = ["disabled"], ls = {
  key: 3,
  class: "ap-pane"
}, rs = { class: "ap-uploads-bar" }, cs = ["disabled"], us = ["disabled"], ds = {
  key: 0,
  class: "ap-uploads-state"
}, ps = {
  key: 1,
  class: "ap-uploads-state err"
}, fs = {
  key: 2,
  class: "ap-uploads-state"
}, ms = {
  key: 3,
  class: "ap-uploads"
}, hs = ["aria-pressed", "onClick"], vs = { class: "ap-upload-main" }, bs = { class: "ap-upload-name" }, _s = { class: "ap-upload-meta" }, gs = {
  key: 0,
  class: "mono"
}, ys = { key: 1 }, ks = {
  key: 4,
  class: "ap-pane"
}, ws = { class: "ap-form" }, $s = { class: "ap-grid2" }, xs = { class: "ap-field" }, Cs = ["placeholder"], Ss = { class: "ap-field" }, Es = { class: "ap-field" }, Ms = { class: "ap-label-row" }, Ts = {
  key: 0,
  class: "ap-count"
}, As = ["placeholder"], Is = { class: "ap-actions" }, Us = { class: "ap-hint" }, Ls = ["disabled"], Os = {
  key: 5,
  class: "ap-items"
}, Fs = { class: "ap-items-h" }, Ns = { class: "ap-items-list" }, Rs = ["title"], Ds = { class: "ap-item-status" }, Ps = ["aria-label", "onClick"], go = /* @__PURE__ */ X({
  __name: "AddPanel",
  props: {
    kbId: {},
    noun: {}
  },
  emits: ["changed"],
  setup(e, { emit: n }) {
    const t = e, a = n, s = Kn(() => t.kbId, (x) => a("changed", x)), o = O("file"), f = [
      { id: "file", label: "Upload files", icon: "tabler:cloud-upload" },
      { id: "doc", label: "New document", icon: "tabler:file-plus" },
      { id: "text", label: "Paste text", icon: "tabler:text-plus" },
      { id: "uploads", label: "My uploads", icon: "tabler:folder" }
    ], y = V(() => t.noun || "content");
    function k(x) {
      s.reset(), o.value = x, x === "uploads" && ce();
    }
    const C = O(null), c = O(!1);
    function g() {
      C.value?.click();
    }
    function d(x) {
      const h = x.target.files;
      h?.length && s.uploadFiles(h), C.value && (C.value.value = "");
    }
    function T(x) {
      x.preventDefault(), c.value = !1;
      const h = x.dataTransfer?.files;
      h?.length && s.uploadFiles(h);
    }
    const w = O([]), R = O(!1), N = O(""), F = O(""), $ = O({}), K = O(), W = V(() => {
      const x = F.value.trim().toLowerCase();
      return x ? w.value.filter((h) => h.filename.toLowerCase().includes(x)) : w.value;
    }), J = V(() => Object.values($.value).filter(Boolean).length);
    async function ce() {
      R.value = !0, N.value = "";
      try {
        const { uploads: x } = await s.listMyUploads(200, 0);
        w.value = x;
      } catch (x) {
        N.value = x?.message || "Could not load your uploads";
      } finally {
        R.value = !1;
      }
    }
    function Z(x) {
      $.value = { ...$.value, [x]: !$.value[x] };
    }
    async function Q(x = !1) {
      const h = w.value.filter((b) => $.value[b.uuid]).map((b) => ({ uuid: b.uuid, name: b.filename }));
      if (h.length) {
        if (x) {
          const b = JSON.stringify([t.kbId, ...h.map(({ uuid: me }) => me)]);
          K.value?.selection !== b && (K.value = { selection: b, key: crypto.randomUUID() }), await s.ingestExistingUploads(h, K.value.key);
        } else
          await s.ingestExistingUploads(h);
        s.errMsg.value || ($.value = {}, K.value = void 0);
      }
    }
    function de(x) {
      return !x || x <= 0 ? "" : x < 1024 ? `${x} B` : x < 1024 * 1024 ? `${(x / 1024).toFixed(0)} KB` : `${(x / 1024 / 1024).toFixed(1)} MB`;
    }
    const H = O(""), B = O("");
    async function pe() {
      const x = H.value.trim();
      if (!x || s.busy.value) return;
      await s.createDocument(x, Dn(B.value)) && (H.value = "", B.value = "");
    }
    const ee = O(""), j = O(""), A = O("text/plain"), I = V(() => j.value.length);
    async function se() {
      j.value.trim() && (await s.ingestText(j.value, ee.value, A.value), s.errMsg.value || (j.value = "", ee.value = ""));
    }
    const Te = {
      uploading: "Uploading…",
      processing: "Processing…",
      retrying: "Retrying…",
      done: "Added",
      error: "Failed"
    };
    function oe(x) {
      return x === "done" ? "tabler:circle-check" : x === "error" ? "tabler:alert-circle" : "tabler:loader-2";
    }
    const fe = V(() => [
      ...s.items.value.filter((x) => x.status === "error"),
      ...s.items.value.filter((x) => x.status !== "error")
    ]), Ae = V(() => s.items.value.some((x) => x.status === "done"));
    return Ge(() => {
      o.value === "uploads" && ce();
    }), ye(() => t.kbId, () => {
      s.clearItems(), s.reset();
    }), (x, h) => (u(), m("div", Wn, [
      r("div", Gn, [
        (u(), m(re, null, ue(f, (b) => r("button", {
          key: b.id,
          class: q(["ap-mode", { on: o.value === b.id }]),
          role: "tab",
          "aria-selected": o.value === b.id,
          onClick: (me) => k(b.id)
        }, [
          M(l(U), {
            icon: b.icon,
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          r("span", null, E(b.label), 1)
        ], 10, Hn)), 64))
      ]),
      l(s).errMsg.value ? (u(), m("div", Xn, [
        M(l(U), { icon: "tabler:alert-circle" }),
        P(E(l(s).errMsg.value), 1)
      ])) : L("", !0),
      o.value === "file" ? (u(), m("section", Jn, [
        r("input", {
          ref_key: "fileInput",
          ref: C,
          type: "file",
          class: "ap-file",
          multiple: "",
          accept: l(Bn),
          onChange: d
        }, null, 40, Qn),
        r("button", {
          type: "button",
          class: q(["ap-drop", { over: c.value }]),
          onClick: g,
          onDragover: h[0] || (h[0] = Me((b) => c.value = !0, ["prevent"])),
          onDragleave: h[1] || (h[1] = (b) => c.value = !1),
          onDrop: T
        }, [
          M(l(U), {
            icon: "tabler:cloud-upload",
            class: "ap-drop-ico",
            "aria-hidden": "true"
          }),
          h[11] || (h[11] = r("span", { class: "ap-drop-t" }, "Drop files or click to browse", -1)),
          h[12] || (h[12] = r("span", { class: "ap-drop-s" }, "Upload several at once — PDF, Word, Excel, PowerPoint, and plain text.", -1))
        ], 34)
      ])) : o.value === "doc" ? (u(), m("section", Yn, [
        r("div", Zn, [
          r("div", es, [
            h[13] || (h[13] = r("label", {
              class: "ap-label",
              for: "ap-doc-title"
            }, "Title", -1)),
            he(r("input", {
              id: "ap-doc-title",
              "onUpdate:modelValue": h[2] || (h[2] = (b) => H.value = b),
              class: "ap-input",
              type: "text",
              placeholder: "Give this document a title",
              autocomplete: "off",
              maxlength: "240"
            }, null, 512), [
              [_e, H.value]
            ])
          ]),
          r("div", ts, [
            r("div", ns, [
              h[14] || (h[14] = r("label", {
                class: "ap-label",
                for: "ap-doc-body"
              }, "Markdown content", -1)),
              B.value.length ? (u(), m("span", ss, E(B.value.length.toLocaleString()) + " chars", 1)) : L("", !0)
            ]),
            he(r("textarea", {
              id: "ap-doc-body",
              "onUpdate:modelValue": h[3] || (h[3] = (b) => B.value = b),
              class: "ap-textarea",
              rows: "12",
              placeholder: `# Heading

Write your document in Markdown…`
            }, null, 512), [
              [_e, B.value]
            ])
          ]),
          r("div", os, [
            r("span", as, [
              M(l(U), {
                icon: "tabler:history",
                "aria-hidden": "true"
              }),
              h[15] || (h[15] = P(" Versioned automatically and indexed incrementally.", -1))
            ]),
            r("button", {
              class: "ap-submit",
              disabled: !H.value.trim() || l(s).busy.value,
              onClick: pe
            }, [
              M(l(U), {
                icon: l(s).busy.value ? "tabler:loader-2" : "tabler:file-plus",
                class: q(l(s).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              P(" " + E(l(s).busy.value ? "Creating…" : "Create document"), 1)
            ], 8, is)
          ])
        ])
      ])) : o.value === "uploads" ? (u(), m("section", ls, [
        r("div", rs, [
          he(r("input", {
            "onUpdate:modelValue": h[4] || (h[4] = (b) => F.value = b),
            class: "ap-input",
            type: "text",
            placeholder: "Filter your uploads…",
            autocomplete: "off"
          }, null, 512), [
            [_e, F.value]
          ]),
          r("button", {
            class: "ap-submit",
            disabled: !J.value || l(s).busy.value,
            onClick: h[5] || (h[5] = (b) => Q())
          }, [
            M(l(U), {
              icon: l(s).busy.value ? "tabler:loader-2" : "tabler:plus",
              class: q(l(s).busy.value && "spin"),
              "aria-hidden": "true"
            }, null, 8, ["icon", "class"]),
            P(" " + E(J.value ? `Add ${J.value} selected` : "Add selected"), 1)
          ], 8, cs),
          r("button", {
            class: "ap-submit",
            disabled: !J.value || l(s).busy.value,
            onClick: h[6] || (h[6] = (b) => Q(!0))
          }, [
            M(l(U), {
              icon: "tabler:refresh",
              "aria-hidden": "true"
            }),
            h[16] || (h[16] = P(" Re-ingest selected ", -1))
          ], 8, us)
        ]),
        R.value ? (u(), m("div", ds, [
          M(l(U), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          h[17] || (h[17] = P(" Loading your uploads…", -1))
        ])) : N.value ? (u(), m("div", ps, [
          M(l(U), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          P(" " + E(N.value), 1)
        ])) : W.value.length ? (u(), m("ul", ms, [
          (u(!0), m(re, null, ue(W.value, (b) => (u(), m("li", {
            key: b.uuid
          }, [
            r("button", {
              type: "button",
              class: q(["ap-upload", { on: $.value[b.uuid] }]),
              "aria-pressed": !!$.value[b.uuid],
              onClick: (me) => Z(b.uuid)
            }, [
              M(l(U), {
                class: "ap-upload-check",
                icon: $.value[b.uuid] ? "tabler:square-check" : "tabler:square",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              M(l(U), {
                class: "ap-upload-ico",
                icon: "tabler:file-text",
                "aria-hidden": "true"
              }),
              r("span", vs, [
                r("span", bs, E(b.filename), 1),
                r("span", _s, [
                  b.mime_type ? (u(), m("span", gs, E(b.mime_type), 1)) : L("", !0),
                  de(b.size) ? (u(), m("span", ys, E(de(b.size)), 1)) : L("", !0)
                ])
              ])
            ], 10, hs)
          ]))), 128))
        ])) : (u(), m("div", fs, [
          M(l(U), {
            icon: "tabler:folder-off",
            "aria-hidden": "true"
          }),
          h[18] || (h[18] = P(" No uploads found.", -1))
        ]))
      ])) : (u(), m("section", ks, [
        r("div", ws, [
          r("div", $s, [
            r("div", xs, [
              h[19] || (h[19] = r("label", {
                class: "ap-label",
                for: "ap-title"
              }, [
                P("Title "),
                r("span", { class: "ap-opt" }, "optional")
              ], -1)),
              he(r("input", {
                id: "ap-title",
                "onUpdate:modelValue": h[7] || (h[7] = (b) => ee.value = b),
                class: "ap-input",
                type: "text",
                placeholder: `Give this ${y.value} a title`,
                autocomplete: "off"
              }, null, 8, Cs), [
                [_e, ee.value]
              ])
            ]),
            r("div", Ss, [
              h[21] || (h[21] = r("label", {
                class: "ap-label",
                for: "ap-format"
              }, "Format", -1)),
              he(r("select", {
                id: "ap-format",
                "onUpdate:modelValue": h[8] || (h[8] = (b) => A.value = b),
                class: "ap-input"
              }, [...h[20] || (h[20] = [
                r("option", { value: "text/plain" }, "Plain text", -1),
                r("option", { value: "text/markdown" }, "Markdown", -1),
                r("option", { value: "text/html" }, "HTML", -1)
              ])], 512), [
                [rt, A.value]
              ])
            ])
          ]),
          r("div", Es, [
            r("div", Ms, [
              h[22] || (h[22] = r("label", {
                class: "ap-label",
                for: "ap-content"
              }, "Content", -1)),
              I.value ? (u(), m("span", Ts, E(I.value.toLocaleString()) + " chars", 1)) : L("", !0)
            ]),
            he(r("textarea", {
              id: "ap-content",
              "onUpdate:modelValue": h[9] || (h[9] = (b) => j.value = b),
              class: "ap-textarea",
              rows: "12",
              placeholder: `Paste or write the ${y.value} to add to this knowledge base…`
            }, null, 8, As), [
              [_e, j.value]
            ])
          ]),
          r("div", Is, [
            r("span", Us, [
              M(l(U), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              h[23] || (h[23] = P(" Content is chunked and embedded automatically.", -1))
            ]),
            r("button", {
              class: "ap-submit",
              disabled: !j.value.trim() || l(s).busy.value,
              onClick: se
            }, [
              M(l(U), {
                icon: l(s).busy.value ? "tabler:loader-2" : "tabler:upload",
                class: q(l(s).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              P(" " + E(l(s).busy.value ? "Adding…" : "Add to knowledge base"), 1)
            ], 8, Ls)
          ])
        ])
      ])),
      fe.value.length ? (u(), m("div", Os, [
        r("div", Fs, [
          h[24] || (h[24] = r("span", null, "Progress", -1)),
          Ae.value && !l(s).busy.value ? (u(), m("button", {
            key: 0,
            type: "button",
            class: "ap-items-clear",
            onClick: h[10] || (h[10] = (b) => l(s).clearDone())
          }, "Clear done")) : L("", !0)
        ]),
        r("ul", Ns, [
          (u(!0), m(re, null, ue(fe.value, (b) => (u(), m("li", {
            key: b.key,
            class: q(["ap-item", b.status])
          }, [
            M(l(U), {
              class: q(["ap-item-ic", !["done", "error"].includes(b.status) && "spin"]),
              icon: oe(b.status),
              "aria-hidden": "true"
            }, null, 8, ["class", "icon"]),
            r("span", {
              class: "ap-item-name",
              title: b.name
            }, E(b.name), 9, Rs),
            r("span", Ds, E(b.error || Te[b.status]), 1),
            l(s).canRetry(b) ? (u(), m("button", {
              key: 0,
              type: "button",
              class: "ap-items-clear ap-item-retry",
              "aria-label": `Retry ${b.name}`,
              onClick: (me) => l(s).retryFile(b.key)
            }, "Retry", 8, Ps)) : L("", !0)
          ], 2))), 128))
        ])
      ])) : L("", !0)
    ]));
  }
});
export {
  oo as A,
  Zs as B,
  Xs as C,
  Js as D,
  Ws as E,
  ht as F,
  Qs as G,
  Ys as H,
  Le as I,
  ut as J,
  to as K,
  Hs as L,
  ve as N,
  Ce as _,
  Dn as a,
  Nn as b,
  Vs as c,
  _o as d,
  ao as e,
  lo as f,
  ho as g,
  co as h,
  Ks as i,
  vo as j,
  mo as k,
  uo as l,
  ro as m,
  js as n,
  fo as o,
  bo as p,
  qe as q,
  po as r,
  wt as s,
  go as t,
  io as u,
  bt as v,
  no as w,
  so as x,
  Gs as y,
  eo as z
};
