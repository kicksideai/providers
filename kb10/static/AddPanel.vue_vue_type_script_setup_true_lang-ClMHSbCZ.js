import { ref as L, watch as Ce, computed as j, defineComponent as oe, openBlock as u, createElementBlock as d, createElementVNode as l, renderSlot as xe, normalizeClass as V, createVNode as T, unref as r, withKeys as ot, createCommentVNode as U, onBeforeUnmount as Se, createBlock as Oe, Transition as at, withCtx as it, withModifiers as ue, createTextVNode as P, toDisplayString as M, isRef as Fe, Fragment as se, renderList as de, onMounted as We, normalizeStyle as rt, withDirectives as he, vModelText as ge, vModelSelect as lt } from "vue";
import { on as Ke, api as Q, host as te } from "@wippy-fe/proxy";
import { Icon as A } from "@iconify/vue";
function Ge(e, n = "") {
  const t = e || {};
  return t.label || t.title || t.source_ref?.title || t.filename || t.original_filename || t.source_url || n;
}
function Rs(e) {
  const n = e.metadata;
  if (n?.status === "failed") {
    const t = ne(n.source_title) || ne(n.filename) || ne(n.original_filename) || ne(n.source_url);
    if (t) return t;
  }
  return Ge(e.metadata, e.id);
}
function ke(e) {
  return Ge(e.metadata, "");
}
function Pe(e) {
  return e && typeof e == "object" && !Array.isArray(e) ? e : {};
}
function ne(e) {
  return typeof e == "string" ? e.trim() : "";
}
function Ds(e) {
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
function Ie(e, n) {
  return e ? e.length > n ? e.slice(0, n).trimEnd() + "…" : e : "";
}
const ct = /engine .*not installed|no .*engine|unavailable/i;
function Fs(e) {
  return ct.test(e || "");
}
const Ps = "This knowledge base's engine is not installed; its contents are unavailable.", be = {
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
function zs(e) {
  if (e.node_type === "document") return be.document;
  if (e.is_root) return be.root;
  const n = (e.concept_type || "").toLowerCase();
  return be[n] || be.topic;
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
const ze = 34, Be = 88, pt = 78, ft = 38;
function Bs(e, n) {
  const t = new Map(e.map((g) => [g.id, g])), i = /* @__PURE__ */ new Map();
  for (const g of n)
    g.edge_type !== "subtopic_of" && g.edge_type !== "categorized_as" || t.has(g.from_node_id) && t.has(g.to_node_id) && i.set(g.from_node_id, g.to_node_id);
  const s = (g) => !!t.get(g)?.is_root;
  function a(g) {
    const I = /* @__PURE__ */ new Set();
    let O = g, D = 0;
    for (; !I.has(O); ) {
      I.add(O);
      const R = i.get(O);
      if (R === void 0 || s(R)) return { branch: O, depth: D };
      O = R, D++;
    }
    return { branch: O, depth: D };
  }
  const f = /* @__PURE__ */ new Map(), y = /* @__PURE__ */ new Map();
  for (const g of e) {
    if (g.is_root) continue;
    const I = a(g.id);
    f.set(g.id, I), y.set(I.branch, Math.max(y.get(I.branch) ?? 0, I.depth));
  }
  const m = [...new Set([...f.values()].map((g) => g.branch))].sort((g, I) => (t.get(g)?.label || "").localeCompare(t.get(I)?.label || "")), $ = /* @__PURE__ */ new Map();
  m.forEach((g, I) => $.set(g, dt(I)));
  const v = (g, I, O) => g + (I - g) * O, C = /* @__PURE__ */ new Map();
  for (const g of e) {
    if (g.is_root) {
      C.set(g.id, { ...be.root });
      continue;
    }
    const I = f.get(g.id);
    if (!I) {
      C.set(g.id, { ...be.topic });
      continue;
    }
    const O = $.get(I.branch) ?? 220, D = Math.min(Math.max(y.get(I.branch) ?? 0, 1), 4), R = Math.min(1, I.depth / D);
    if (g.node_type === "document") {
      const N = Math.min(84, v(ze, Be, R) + 6);
      C.set(g.id, { fill: $e(O, 32, N), stroke: $e(O, 32, Math.max(50, N - 14)) });
    } else {
      const N = v(ze, Be, R), k = v(pt, ft, R);
      C.set(g.id, { fill: $e(O, k, N), stroke: $e(O, k, Math.max(28, N - 17)) });
    }
  }
  return C;
}
const mt = /* @__PURE__ */ new Set(["subtopic_of", "categorized_as"]);
function qs(e, n) {
  const t = /* @__PURE__ */ new Map();
  for (const v of e) t.set(v.id, v);
  const i = /* @__PURE__ */ new Map(), s = /* @__PURE__ */ new Set();
  for (const v of n) {
    if (!mt.has(v.edge_type || "") || !t.has(v.from_node_id) || !t.has(v.to_node_id)) continue;
    const C = i.get(v.to_node_id) || [];
    C.push(v.from_node_id), i.set(v.to_node_id, C), s.add(v.from_node_id);
  }
  const a = (v, C) => (t.get(v)?.label || "").localeCompare(t.get(C)?.label || "");
  function f(v, C, g) {
    const I = t.get(v);
    if (!I || g.has(v)) return null;
    g.add(v);
    const O = (i.get(v) || []).slice().sort(a), D = [];
    for (const R of O) {
      const N = f(R, C + 1, g);
      N && D.push(N);
    }
    return { concept: I, children: D, depth: C };
  }
  const y = e.filter((v) => v.is_root || !s.has(v.id)).map((v) => v.id).sort(a), m = /* @__PURE__ */ new Set(), $ = [];
  for (const v of y) {
    const C = f(v, 0, m);
    C && $.push(C);
  }
  for (const v of e)
    if (!m.has(v.id)) {
      const C = f(v.id, 0, m);
      C && $.push(C);
    }
  return $;
}
function js(e) {
  const n = /* @__PURE__ */ new Map(), t = /* @__PURE__ */ new Map(), i = (s, a) => {
    n.set(s.concept.id, s), a && t.set(s.concept.id, a);
    for (const f of s.children) i(f, s.concept.id);
  };
  for (const s of e) i(s, null);
  return { byId: n, parentOf: t };
}
function Vs(e) {
  return e ? e.children.map((t) => ({
    concept: t.concept,
    isFolder: t.children.length > 0,
    childCount: t.children.length
  })).sort((t, i) => t.isFolder !== i.isFolder ? t.isFolder ? -1 : 1 : (t.concept.label || t.concept.id).localeCompare(i.concept.label || i.concept.id)) : [];
}
function vt(e, n, t) {
  const i = [], s = /* @__PURE__ */ new Set();
  let a = e;
  for (; a && !s.has(a); ) {
    s.add(a);
    const f = n.get(a);
    if (!f) break;
    i.unshift(f.concept), a = t.get(a);
  }
  return i;
}
function Ws(e, n, t) {
  const i = e.trim().toLowerCase();
  if (!i) return [];
  const s = [];
  for (const a of n.values()) {
    if (!(a.concept.label || a.concept.id).toLowerCase().includes(i)) continue;
    const y = vt(a.concept.id, n, t);
    s.push({ concept: a.concept, isFolder: a.children.length > 0, path: y.slice(0, -1) });
  }
  return s.sort((a, f) => a.isFolder !== f.isFolder ? a.isFolder ? -1 : 1 : (a.concept.label || a.concept.id).localeCompare(f.concept.label || f.concept.id)).slice(0, 200);
}
function Ks(e) {
  return e.node_type === "document" ? "tabler:file-text" : e.is_root ? "tabler:hierarchy-2" : "tabler:point-filled";
}
const ht = {
  technology: "tabler:cpu",
  person: "tabler:user",
  organization: "tabler:building",
  location: "tabler:map-pin",
  event: "tabler:calendar-event",
  process: "tabler:route",
  product: "tabler:package",
  topic: "tabler:bookmark"
};
function Gs(e) {
  return e.node_type === "document" ? "tabler:file-text" : e.is_root ? "tabler:hierarchy-2" : ht[(e.concept_type || "").toLowerCase()] || "tabler:folder";
}
function bt(e, n) {
  if (!e) return [];
  if (e.node_type === "document") return [e.id];
  const t = [], i = /* @__PURE__ */ new Set();
  for (const s of n)
    s.edge_type === "categorized_as" && s.to_node_id === e.id && !i.has(s.from_node_id) && (i.add(s.from_node_id), t.push(s.from_node_id));
  return t;
}
function Hs(e, n) {
  const t = [], i = /* @__PURE__ */ new Set();
  for (const s of n)
    s.edge_type === "categorized_as" && s.from_node_id === e && !i.has(s.to_node_id) && (i.add(s.to_node_id), t.push({ id: s.to_node_id, label: s.to_label || "" }));
  return t;
}
function Xs(e, n, t) {
  if (!e) return [];
  const i = [], s = /* @__PURE__ */ new Set();
  for (const a of n) {
    if (a.edge_type !== "subtopic_of" || a.to_node_id !== e.id || s.has(a.from_node_id)) continue;
    const f = t.get(a.from_node_id);
    f && (s.add(a.from_node_id), i.push(f));
  }
  return i.sort((a, f) => (a.label || "").localeCompare(f.label || ""));
}
function Js(e, n, t) {
  if (!e) return [];
  const i = [], s = /* @__PURE__ */ new Set(), a = new Set(bt(e, n));
  for (const f of n) {
    if (f.edge_type === "subtopic_of" || f.edge_type === "categorized_as") continue;
    let y = "";
    if (f.from_node_id === e.id) y = f.to_node_id;
    else if (f.to_node_id === e.id) y = f.from_node_id;
    else continue;
    if (!y || s.has(y) || a.has(y)) continue;
    const m = t.get(y);
    m && (s.add(y), i.push({ concept: m, label: ut[f.edge_type || ""] || f.edge_type || "related" }));
  }
  return i;
}
function Qs(e, n) {
  let t = 0;
  for (const i of n)
    i.edge_type === "subtopic_of" && i.to_node_id === e && t++;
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
function Ys(e) {
  const n = (e || "").toLowerCase();
  return _t.some((t) => n.startsWith(t)) || gt.has(n);
}
function Zs(e) {
  const n = e || {}, t = n.source_ref && typeof n.source_ref == "object" ? n.source_ref : {}, i = t.upload_id || n.upload_id;
  if (typeof i == "string" && i.trim()) return i.trim();
  const s = typeof t.external_id == "string" && t.external_id || typeof n.external_id == "string" && n.external_id || "";
  return s.startsWith("upload:") ? s.slice(7) : "";
}
function ye(e) {
  return !!e && typeof e == "object" && !Array.isArray(e);
}
function yt(e, n) {
  return e;
}
function kt(e, n, t) {
  if (n !== void 0 && !n) return null;
  const i = ye(e) ? e : {}, s = [
    i,
    ye(i.data) ? i.data : null,
    ye(i.payload) ? i.payload : null,
    ye(i.detail) ? i.detail : null
  ].filter(Boolean);
  for (const a of s) {
    if (a.event !== "component.meta.changed" && a.event !== "component.deleting" && a.event !== "component.deleted") continue;
    const f = String(a.component_id || ""), y = String(i.topic || a.topic || "");
    if (n === void 0) {
      if (!f && (!y.startsWith("component.") || y === "component.")) continue;
    } else if (f && f !== n || !f && y !== `component.${n}`) continue;
    const m = f || n || y.slice(10);
    return a.event === "component.deleting" && typeof a.deletion_job_id == "string" && a.deletion_job_id ? { event: a.event, component_id: m, deletion_job_id: a.deletion_job_id } : a.event !== "component.meta.changed" ? { event: a.event, component_id: m } : {
      event: "component.meta.changed",
      component_id: m,
      meta: yt(ye(a.meta) ? a.meta : {}),
      deleted: Array.isArray(a.deleted) ? a.deleted.map(String) : []
    };
  }
  return null;
}
function wt(e, n, t) {
  if (!e) return null;
  const i = Ke(`component.${e}`, (s) => {
    const a = kt(s, e);
    a && (a.event === "component.meta.changed" ? n(a) : t?.(a));
  });
  return typeof i == "function" ? i : null;
}
function eo(e) {
  if (typeof e != "object" || !e) return "";
  const { count: n, truncated: t, status: i } = e, s = i === "invalid" ? "Indexing stopped" : i === "paused" ? "Indexing paused" : i === "active" ? "Indexing" : "", a = s === "Indexing" ? "" : s;
  if (typeof n != "number" || !Number.isSafeInteger(n) || n < 0) return a;
  if (n === 0) return t === !0 ? s ? `${s} — waiting count unknown` : "Waiting count unknown" : a;
  const f = n > 100 || t === !0, y = `${Math.min(n, 100)}${f ? "+" : ""}`;
  return `${s ? `${s} — ` : ""}${y} ${n === 1 && !f ? "change" : "changes"} waiting`;
}
const $t = 2;
function to(e) {
  const n = L(null), t = L("");
  let i = 0;
  async function s() {
    const f = e(), y = ++i;
    if (n.value = null, t.value = "", !!f)
      try {
        const { data: m } = await Q.get(`/api/v1/knowledge/${encodeURIComponent(f)}`);
        if (y !== i) return;
        if (!m?.success || typeof m.access_level != "number") {
          t.value = m?.error || "Could not read your access to this knowledge base";
          return;
        }
        n.value = m.access_level;
      } catch (m) {
        if (y !== i) return;
        t.value = m?.response?.data?.error || m?.message || "Could not read your access to this knowledge base", te.handleError(m?.response?.status === 401 ? "auth-expired" : "other", m);
      }
  }
  Ce(e, () => {
    s();
  }, { immediate: !0 });
  const a = j(() => n.value !== null && (n.value & $t) !== 0);
  return { accessLevel: n, canWrite: a, error: t };
}
const xt = { class: "kx-shell" }, Ct = { class: "kx-rail" }, St = { class: "kx-main" }, no = /* @__PURE__ */ oe({
  __name: "KbShell",
  setup(e) {
    return (n, t) => (u(), d("div", xt, [
      l("aside", Ct, [
        xe(n.$slots, "rail")
      ]),
      l("main", St, [
        xe(n.$slots, "default")
      ])
    ]));
  }
}), Et = ["aria-label", "title", "disabled"], Ne = /* @__PURE__ */ oe({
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
    return (i, s) => (u(), d("button", {
      class: V(["kx-iconbtn", [
        e.variant === "bordered" && "bordered",
        e.variant === "danger" && "danger",
        e.size === "sm" && "sm",
        e.size === "lg" && "lg",
        e.active && "on"
      ]]),
      "aria-label": e.label,
      title: e.label,
      disabled: e.disabled,
      onClick: s[0] || (s[0] = (a) => t("click"))
    }, [
      T(r(A), {
        icon: e.icon,
        class: V(e.spin && "spin"),
        "aria-hidden": "true"
      }, null, 8, ["icon", "class"])
    ], 10, Et));
  }
}), Mt = { class: "kx-search" }, Tt = ["value", "placeholder"], qe = /* @__PURE__ */ oe({
  __name: "SearchField",
  props: {
    modelValue: {},
    placeholder: {}
  },
  emits: ["update:modelValue", "enter", "clear"],
  setup(e, { emit: n }) {
    const t = n;
    return (i, s) => (u(), d("div", Mt, [
      T(r(A), {
        class: "kx-search-ico",
        icon: "tabler:search",
        "aria-hidden": "true"
      }),
      l("input", {
        class: "kx-search-input",
        type: "text",
        value: e.modelValue,
        placeholder: e.placeholder || "Search…",
        onInput: s[0] || (s[0] = (a) => t("update:modelValue", a.target.value)),
        onKeyup: s[1] || (s[1] = ot((a) => t("enter"), ["enter"]))
      }, null, 40, Tt),
      e.modelValue ? (u(), d("button", {
        key: 0,
        class: "kx-search-clear",
        "aria-label": "Clear",
        onClick: s[2] || (s[2] = (a) => {
          t("update:modelValue", ""), t("clear");
        })
      }, [
        T(r(A), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])) : U("", !0)
    ]));
  }
}), so = /* @__PURE__ */ oe({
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
    return (i, s) => (u(), d("div", {
      class: V(["kx-notice", e.tone])
    }, [
      T(r(A), {
        icon: r(t),
        "aria-hidden": "true"
      }, null, 8, ["icon"]),
      l("span", null, [
        xe(i.$slots, "default")
      ])
    ], 2));
  }
}), At = ["aria-label"], It = { class: "kx-drawer-h" }, Ut = { class: "kx-drawer-title" }, Lt = { class: "kx-drawer-b" }, oo = /* @__PURE__ */ oe({
  __name: "KbDrawer",
  props: {
    open: { type: Boolean },
    title: {},
    icon: {}
  },
  emits: ["close"],
  setup(e, { emit: n }) {
    const t = e, i = n;
    function s(a) {
      a.key === "Escape" && i("close");
    }
    return Ce(() => t.open, (a) => {
      a ? window.addEventListener("keydown", s) : window.removeEventListener("keydown", s);
    }), Se(() => window.removeEventListener("keydown", s)), (a, f) => (u(), Oe(at, { name: "kx-drawer" }, {
      default: it(() => [
        e.open ? (u(), d("div", {
          key: 0,
          class: "kx-drawer-mask",
          onClick: f[1] || (f[1] = ue((y) => i("close"), ["self"]))
        }, [
          l("aside", {
            class: "kx-drawer",
            role: "dialog",
            "aria-label": e.title
          }, [
            l("div", It, [
              l("span", Ut, [
                T(r(A), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                P(M(e.title), 1)
              ]),
              T(Ne, {
                icon: "tabler:x",
                label: "Close",
                onClick: f[0] || (f[0] = (y) => i("close"))
              })
            ]),
            l("div", Lt, [
              xe(a.$slots, "default")
            ])
          ], 8, At)
        ])) : U("", !0)
      ]),
      _: 3
    }));
  }
});
function Nt(e) {
  const n = L(""), t = L([]), i = L(""), s = L(""), a = L(""), f = L(null), y = L(!1), m = L(""), $ = L(!1);
  let v = null;
  function C() {
    v && (clearTimeout(v), v = null), n.value = "", t.value = [], i.value = "", s.value = "", a.value = "", f.value = null, $.value = !1, m.value = "";
  }
  async function g(D = 20) {
    const R = e(), N = n.value.trim();
    if (!N || !R) {
      t.value = [], $.value = !1;
      return;
    }
    y.value = !0, m.value = "", f.value = null, s.value = "", a.value = "", $.value = !0;
    try {
      const { data: k } = await Q.get(`/api/v1/kb10/${R}/search?q=${encodeURIComponent(N)}&limit=${D}`);
      if (k?.success) {
        t.value = k.results || [], i.value = "", f.value = k.retrieval?.analysis?.status === "unavailable" ? k.retrieval.analysis : null;
        const W = k.retrieval?.rerank;
        W?.status === "degraded" && (a.value = W.reason === "length" ? "Reranking reached the model output limit. Showing retrieval order." : "Reranking could not complete. Showing retrieval order.");
      } else m.value = k?.error || "search failed";
    } catch (k) {
      m.value = k?.response?.data?.error || k?.message || "search error", te.handleError(k?.response?.status === 401 ? "auth-expired" : "other", k);
    } finally {
      y.value = !1;
    }
  }
  async function I(D = 8) {
    const R = e(), N = n.value.trim();
    if (!N || !R) {
      t.value = [], i.value = "", $.value = !1;
      return;
    }
    y.value = !0, m.value = "", f.value = null, i.value = "", s.value = "", a.value = "", $.value = !0;
    try {
      const { data: k } = await Q.post(`/api/v1/knowledge/${R}/ask`, { query: N, limit: D });
      k?.success ? (t.value = k.results || [], k.mode === "query" ? s.value = k.answer : i.value = String(k.answer || "")) : m.value = k?.error || "ask failed";
    } catch (k) {
      const W = k?.response?.data;
      m.value = W?.error || k?.message || "ask error", te.handleError(k?.response?.status === 401 ? "auth-expired" : "other", k);
    } finally {
      y.value = !1;
    }
  }
  function O(D = 300) {
    if (v && clearTimeout(v), !n.value.trim()) {
      t.value = [], $.value = !1;
      return;
    }
    v = setTimeout(() => g(), D);
  }
  return Se(() => {
    v && clearTimeout(v);
  }), { query: n, results: t, answer: i, queryNotice: s, rerankNotice: a, analysisUnavailable: f, loading: y, error: m, performed: $, run: g, ask: I, runDebounced: O, clear: C };
}
function Ue(e) {
  return e == null ? "" : `${Math.round(e * 100)}%`;
}
const Ot = {
  key: 0,
  class: "kc-search-pop"
}, Rt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Dt = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, Ft = {
  key: 2,
  class: "kc-search-state err"
}, Pt = {
  key: 3,
  class: "kc-search-hits"
}, zt = ["onMousedown"], Bt = { class: "kc-search-hit-h" }, qt = {
  key: 0,
  class: "kc-search-r-doc"
}, jt = { class: "kc-search-hit-kind" }, Vt = {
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
}, en = {
  key: 2,
  class: "kc-search-state",
  role: "status"
}, tn = {
  key: 3,
  class: "kc-search-err"
}, nn = {
  key: 4,
  class: "kc-search-skel"
}, sn = {
  key: 0,
  class: "kc-ans"
}, on = { class: "kc-ans-h" }, an = { class: "kc-ans-body" }, rn = {
  key: 0,
  class: "kc-ans-sim"
}, ln = { class: "kc-search-results" }, cn = {
  key: 0,
  class: "kc-search-results-h"
}, un = ["onClick"], dn = { class: "kc-search-r-h" }, pn = {
  key: 0,
  class: "kc-search-r-doc"
}, fn = { class: "kc-search-hit-kind" }, mn = {
  key: 1,
  class: "kc-search-r-llm"
}, vn = {
  key: 2,
  class: "kc-search-hit-score"
}, hn = { class: "kc-search-r-body" }, bn = {
  key: 0,
  class: "kc-search-r-open"
}, _n = {
  key: 6,
  class: "kc-search-zero"
}, gn = {
  key: 7,
  class: "kc-search-zero"
}, yn = { class: "kc-search-zero-t" }, ao = /* @__PURE__ */ oe({
  __name: "KbSearch",
  props: {
    kbId: {},
    layout: { default: "panel" },
    ask: { type: Boolean },
    placeholder: {}
  },
  emits: ["open", "close"],
  setup(e, { emit: n }) {
    const t = e, i = n, { query: s, results: a, answer: f, queryNotice: y, rerankNotice: m, analysisUnavailable: $, loading: v, error: C, performed: g, run: I, ask: O, runDebounced: D, clear: R } = Nt(() => t.kbId), N = L("search"), k = L(!1), W = L(""), K = j(() => t.layout === "panel" && t.ask && N.value === "ask"), X = j(() => K.value && !y.value), ce = j(() => v.value ? "tabler:hourglass" : K.value ? "tabler:sparkles" : "tabler:arrow-right"), Y = j(() => a.value[0]), J = j(() => X.value ? a.value.slice(1) : a.value), pe = j(() => t.layout === "rail" && k.value && s.value.trim() !== "" && (v.value || g.value || !!C.value));
    function H() {
      s.value.trim() && (W.value = s.value.trim(), K.value ? O(8) : I(20));
    }
    function z() {
      t.layout === "rail" && D(300);
    }
    function fe(q) {
      N.value = q, g.value && s.value.trim() && H();
    }
    function Z(q) {
      i("open", q), t.layout === "rail" && (R(), k.value = !1);
    }
    return (q, S) => e.layout === "rail" ? (u(), d("div", {
      key: 0,
      class: "kc-search-rail",
      onFocusin: S[2] || (S[2] = (E) => k.value = !0),
      onFocusout: S[3] || (S[3] = (E) => k.value = !1)
    }, [
      T(qe, {
        modelValue: r(s),
        "onUpdate:modelValue": [
          S[0] || (S[0] = (E) => Fe(s) ? s.value = E : null),
          z
        ],
        placeholder: e.placeholder || "Search…",
        onEnter: S[1] || (S[1] = (E) => r(I)(20)),
        onClear: r(R)
      }, null, 8, ["modelValue", "placeholder", "onClear"]),
      pe.value ? (u(), d("div", Ot, [
        r($) ? (u(), d("p", Rt, "Showing direct matches. No model is assigned to " + M(r($).model) + ".", 1)) : U("", !0),
        r(m) ? (u(), d("p", Dt, M(r(m)), 1)) : U("", !0),
        r(C) ? (u(), d("div", Ft, [
          T(r(A), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          l("span", null, M(r(C)), 1)
        ])) : r(a).length ? (u(), d("div", Pt, [
          (u(!0), d(se, null, de(r(a), (E) => (u(), d("button", {
            key: E.id,
            class: "kc-search-hit",
            onMousedown: ue((ae) => Z(E), ["prevent"])
          }, [
            l("span", Bt, [
              r(ke)(E) ? (u(), d("span", qt, [
                T(r(A), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(M(r(ke)(E)), 1)
              ])) : U("", !0),
              l("span", jt, M(E.node_type || "result"), 1),
              E.similarity != null ? (u(), d("span", Vt, M(r(Ue)(E.similarity)), 1)) : U("", !0)
            ]),
            l("span", Wt, M(r(Ie)(E.content, 160)), 1)
          ], 40, zt))), 128))
        ])) : r(g) && !r(v) ? (u(), d("div", Kt, [
          T(r(A), {
            icon: "tabler:search-off",
            "aria-hidden": "true"
          }),
          S[9] || (S[9] = l("span", null, "No passages matched.", -1))
        ])) : r(v) ? (u(), d("div", Gt, [
          T(r(A), {
            icon: "tabler:hourglass",
            class: "kc-search-busy-ico",
            "aria-hidden": "true"
          }),
          S[10] || (S[10] = l("span", null, "Searching…", -1))
        ])) : U("", !0)
      ])) : U("", !0)
    ], 32)) : (u(), d("div", Ht, [
      l("div", Xt, [
        e.ask ? (u(), d("div", Jt, [
          l("button", {
            class: V(["kc-search-mode", { on: N.value === "search" }]),
            onClick: S[4] || (S[4] = (E) => fe("search"))
          }, [
            T(r(A), {
              icon: "tabler:search",
              "aria-hidden": "true"
            }),
            S[11] || (S[11] = P(" Search ", -1))
          ], 2),
          l("button", {
            class: V(["kc-search-mode", { on: N.value === "ask" }]),
            onClick: S[5] || (S[5] = (E) => fe("ask"))
          }, [
            T(r(A), {
              icon: "tabler:message-question",
              "aria-hidden": "true"
            }),
            S[12] || (S[12] = P(" Ask ", -1))
          ], 2)
        ])) : U("", !0),
        l("div", Qt, [
          T(qe, {
            modelValue: r(s),
            "onUpdate:modelValue": S[6] || (S[6] = (E) => Fe(s) ? s.value = E : null),
            placeholder: K.value ? "Ask this knowledge base a question…" : "Search every indexed passage…",
            onEnter: H
          }, null, 8, ["modelValue", "placeholder"])
        ]),
        T(Ne, {
          icon: ce.value,
          label: K.value ? "Ask" : "Search",
          variant: "bordered",
          active: r(v),
          disabled: !r(s).trim() || r(v),
          onClick: H
        }, null, 8, ["icon", "label", "active", "disabled"]),
        T(Ne, {
          icon: "tabler:x",
          label: "Close search",
          onClick: S[7] || (S[7] = (E) => i("close"))
        })
      ]),
      r($) ? (u(), d("p", Yt, "Showing direct matches. No model is assigned to " + M(r($).model) + ".", 1)) : U("", !0),
      r(m) ? (u(), d("p", Zt, M(r(m)), 1)) : U("", !0),
      r(y) ? (u(), d("p", en, M(r(y)), 1)) : U("", !0),
      r(C) ? (u(), d("div", tn, [
        T(r(A), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        l("span", null, M(r(C)), 1)
      ])) : r(v) ? (u(), d("div", nn, [
        (u(), d(se, null, de(3, (E) => l("div", {
          key: E,
          class: "kc-search-skel-row"
        })), 64))
      ])) : r(a).length ? (u(), d(se, { key: 5 }, [
        X.value ? (u(), d("div", sn, [
          l("div", on, [
            T(r(A), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            P(" " + M(r(f) ? "Answer" : "Best match") + ' for "' + M(W.value) + '"', 1)
          ]),
          l("p", an, M(r(f) || r(Ie)(Y.value?.content, 700)), 1),
          Y.value?.parent_id ? (u(), d("button", {
            key: 0,
            class: "kc-ans-src",
            onClick: S[8] || (S[8] = (E) => Z(Y.value))
          }, [
            T(r(A), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            S[13] || (S[13] = P(" Open source document ", -1)),
            Y.value?.similarity != null ? (u(), d("span", rn, M(r(Ue)(Y.value?.similarity)), 1)) : U("", !0)
          ])) : U("", !0)
        ])) : U("", !0),
        l("div", ln, [
          X.value && J.value.length ? (u(), d("div", cn, "Sources")) : U("", !0),
          (u(!0), d(se, null, de(J.value, (E) => (u(), d("button", {
            key: E.id,
            class: V(["kc-search-result", { link: !!E.parent_id }]),
            onClick: (ae) => Z(E)
          }, [
            l("div", dn, [
              r(ke)(E) ? (u(), d("span", pn, [
                T(r(A), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(M(r(ke)(E)), 1)
              ])) : U("", !0),
              l("span", fn, M(E.node_type || "passage"), 1),
              E.llm_score != null ? (u(), d("span", mn, "Relevance " + M(Math.round(E.llm_score)), 1)) : U("", !0),
              E.similarity != null ? (u(), d("span", vn, M(r(Ue)(E.similarity)), 1)) : U("", !0)
            ]),
            l("p", hn, M(r(Ie)(E.content, 360)), 1),
            E.parent_id ? (u(), d("span", bn, [
              T(r(A), {
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              }),
              S[14] || (S[14] = P(" Open document", -1))
            ])) : U("", !0)
          ], 10, un))), 128))
        ])
      ], 64)) : r(g) ? (u(), d("div", _n, [
        T(r(A), {
          icon: "tabler:search-off",
          "aria-hidden": "true"
        }),
        S[15] || (S[15] = l("div", { class: "kc-search-zero-t" }, "No matches", -1)),
        S[16] || (S[16] = l("div", { class: "kc-search-zero-s" }, "Try different terms or rephrase your question.", -1))
      ])) : (u(), d("div", gn, [
        T(r(A), {
          icon: K.value ? "tabler:message-question" : "tabler:search",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        l("div", yn, M(K.value ? "Ask your knowledge base" : "Search your knowledge base"), 1)
      ]))
    ]));
  }
}), kn = {
  key: 0,
  class: "kb-menu-title"
}, wn = {
  key: 0,
  class: "kb-menu-sep",
  role: "separator"
}, $n = ["disabled", "onClick"], io = /* @__PURE__ */ oe({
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
    const t = e, i = n, s = j(() => {
      const m = t.items.filter((I) => !I.divider).length, $ = t.items.filter((I) => I.divider).length, v = (t.title ? 30 : 0) + 10 + m * 34 + $ * 9, C = Math.max(8, Math.min(t.x, window.innerWidth - 224 - 8)), g = Math.max(8, Math.min(t.y, window.innerHeight - v - 8));
      return { left: `${C}px`, top: `${g}px`, width: "224px" };
    });
    function a(y) {
      y.key === "Escape" && i("close");
    }
    We(() => window.addEventListener("keydown", a)), Se(() => window.removeEventListener("keydown", a));
    function f(y) {
      y.disabled || y.divider || (i("pick", y.id), i("close"));
    }
    return (y, m) => e.open ? (u(), d("div", {
      key: 0,
      class: "kb-menu-backdrop",
      onMousedown: m[2] || (m[2] = ($) => i("close")),
      onContextmenu: m[3] || (m[3] = ue(($) => i("close"), ["prevent"])),
      onWheel: m[4] || (m[4] = ue(($) => i("close"), ["prevent"]))
    }, [
      l("div", {
        class: "kb-menu",
        style: rt(s.value),
        role: "menu",
        onMousedown: m[0] || (m[0] = ue(() => {
        }, ["stop"])),
        onContextmenu: m[1] || (m[1] = ue(() => {
        }, ["prevent", "stop"]))
      }, [
        e.title ? (u(), d("div", kn, M(e.title), 1)) : U("", !0),
        (u(!0), d(se, null, de(e.items, ($, v) => (u(), d(se, {
          key: $.id + ":" + v
        }, [
          $.divider ? (u(), d("div", wn)) : (u(), d("button", {
            key: 1,
            class: V(["kb-menu-item", { danger: $.danger, disabled: $.disabled }]),
            disabled: $.disabled,
            role: "menuitem",
            onClick: (C) => f($)
          }, [
            $.icon ? (u(), Oe(r(A), {
              key: 0,
              icon: $.icon,
              class: "kb-menu-ic",
              "aria-hidden": "true"
            }, null, 8, ["icon"])) : U("", !0),
            l("span", null, M($.label), 1)
          ], 10, $n))
        ], 64))), 128))
      ], 36)
    ], 32)) : U("", !0);
  }
}), xn = { class: "kx-empty kx-empty-spacious" }, Cn = { class: "kx-empty-title" }, Sn = {
  key: 0,
  class: "kx-empty-sub"
}, ro = /* @__PURE__ */ oe({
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
    return (i, s) => (u(), d("div", xn, [
      l("div", {
        class: V(["kx-empty-ico", e.tone === "muted" ? "muted" : "primary"])
      }, [
        T(r(A), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ], 2),
      l("div", Cn, M(e.title), 1),
      e.hint ? (u(), d("div", Sn, M(e.hint), 1)) : U("", !0),
      e.cta ? (u(), d("button", {
        key: 1,
        class: "kx-btn kx-btn-primary kx-empty-cta",
        onClick: s[0] || (s[0] = (a) => t("cta"))
      }, [
        e.ctaIcon ? (u(), Oe(r(A), {
          key: 0,
          icon: e.ctaIcon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : U("", !0),
        P(" " + M(e.cta), 1)
      ])) : U("", !0)
    ]));
  }
}), He = /* @__PURE__ */ new Set([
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
]), Xe = /* @__PURE__ */ new Set([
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
]), Je = /* @__PURE__ */ new Set([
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
]), Qe = /* @__PURE__ */ new Set([
  "application/json",
  "application/javascript",
  "application/xml"
]), En = [
  ...Array.from(He),
  ...Array.from(Xe)
].map((e) => `.${e}`), Mn = [
  ...En,
  "text/*",
  ...Array.from(Qe),
  ...Array.from(Je)
].join(","), Tn = "This file type is not supported for knowledge ingestion. Use text, Markdown, CSV, JSON, HTML, PDF, or Office documents.";
function An(e) {
  const n = String(e || "").toLowerCase().split("/").pop() || "", t = n.lastIndexOf(".");
  return t >= 0 ? n.slice(t + 1) : "";
}
function In(e) {
  const n = String(e.type || "").toLowerCase();
  if (n.startsWith("text/") || Je.has(n) || Qe.has(n)) return !0;
  const t = An(e.name);
  return He.has(t) || Xe.has(t);
}
const je = ["uploading", "processing", "retrying"], Ve = ["error", "failed", "enqueue_failed"], Un = ["pending", "uploaded", "queued", "processing"], Le = "Upload could not be confirmed. Retry this file to continue.";
function Ln(e, n) {
  const t = L([]), i = L(!1), s = L(""), a = L("");
  let f = 0;
  const y = (o) => `${o}${++f}`, m = /* @__PURE__ */ new Map(), $ = /* @__PURE__ */ new Map(), v = [];
  let C, g = !1;
  const I = j(() => i.value || t.value.some((o) => je.includes(o.status)));
  function O() {
    s.value = "", a.value = "";
  }
  function D() {
    m.clear();
    for (const o of $.values()) o();
    C !== void 0 && clearTimeout(C), C = void 0, g = !1;
    for (const o of v.splice(0)) clearTimeout(o);
    t.value = [];
  }
  function R() {
    t.value = t.value.filter((o) => o.status !== "done");
  }
  function N(o, c) {
    t.value = t.value.map((h) => h.key === o ? { ...h, ...c } : h);
  }
  function k(o) {
    return t.value.find((c) => c.key === o && c.targetKb === e());
  }
  function W(o) {
    return o.status === "error" && o.targetKb === e() && !o.needsFileSelection && (!!o.uuid || m.has(o.key));
  }
  function K() {
    for (const o of v.splice(0)) clearTimeout(o);
    for (const o of [2500, 8e3, 2e4]) v.push(setTimeout(() => n(!1), o));
  }
  function X() {
    const o = t.value.filter((c) => c.status === "done").length;
    s.value = o > 1 ? `Added ${o} items to the library.` : "Added to the library.";
  }
  function ce() {
    return t.value.some((o) => o.targetKb && je.includes(o.status));
  }
  function Y() {
    !g || ce() || (g = !1, C !== void 0 && clearTimeout(C), C = void 0, n(!1), K());
  }
  function J(o, c, h = !1) {
    k(o) && (N(o, { status: "error", error: c, needsFileSelection: h }), Y());
  }
  function pe(o) {
    const c = t.value.find((h) => h.key === o);
    !c || c.status === "done" || (N(o, { status: "done", error: void 0 }), X(), g = !0, ce() && C === void 0 && (C = setTimeout(() => {
      C = void 0, n(!1);
    }, 2500)), Y());
  }
  function H(o, c) {
    t.value = [...t.value, { key: y("q"), name: o, uuid: c, status: "done" }], X(), n(!0), K();
  }
  function z(o) {
    return !!o && typeof o == "object" && !Array.isArray(o);
  }
  function fe(o) {
    const c = z(o) ? o : {};
    return String(c.topic || "");
  }
  function Z(o) {
    const c = z(o) ? o : {}, h = [
      c,
      z(c.data) ? c.data : null,
      z(c.payload) ? c.payload : null,
      z(c.detail) ? c.detail : null
    ].filter(Boolean);
    for (const _ of h)
      if (typeof _.uuid == "string" && typeof _.status == "string") return _;
    return {};
  }
  function q(o, c) {
    if (!z(o)) return c;
    const h = o.details;
    return (z(h) ? [h.details, h.message, h.error, o.error] : [h, o.error]).find((x) => typeof x == "string" && !!x.trim()) || c;
  }
  function S(o) {
    return `/api/v1/uploads/${encodeURIComponent(o)}`;
  }
  async function E(o) {
    try {
      const { data: c } = await Q.get(S(o)), h = z(c?.upload) ? c.upload : z(c) ? c : {};
      if (h.uuid !== o || typeof h.status != "string") throw new Error(Le);
      return h;
    } catch (c) {
      if (c?.response?.status === 404) return;
      throw c;
    }
  }
  function ae(o, c, h, _ = !1) {
    if (!k(o)) return;
    m.delete(o), $.get(o)?.(), N(o, { status: "processing", error: void 0, needsFileSelection: !1 });
    const x = `upload:${c}`, F = [];
    let re, ee = _;
    function B() {
      $.delete(o), re?.();
      for (const G of F) clearTimeout(G);
    }
    function _e(G, le = !1) {
      if ($.get(o) !== B || !k(o)) return;
      const Ae = String(G.status);
      Un.includes(Ae) && (ee = !1), Ve.includes(Ae) && (!ee || le) ? (B(), J(o, String(G.error || G.error_details || "File processing failed"))) : Ae === "completed" && (B(), pe(o));
    }
    async function Te(G = !1) {
      try {
        const le = await E(c);
        le && _e(le, G);
      } catch {
      }
    }
    if ($.set(o, B), h && _e(h), !$.has(o)) return;
    const De = Ke("@message", (G) => {
      if (fe(G) !== x) return;
      const le = Z(G);
      le.uuid === c && (_ && le.status !== "completed" ? Te() : _e(le));
    });
    typeof De == "function" && (re = De), h || Te();
    for (const G of [1500, 5e3, 15e3]) F.push(setTimeout(() => {
      Te(G === 15e3);
    }, G));
  }
  function Ee(o) {
    const c = o.meta || {};
    String(c.status || "") === "error" && (a.value = String(c.last_error || "Embedding failed"));
  }
  let ie = null, me = 0;
  function Me(o) {
    const c = ++me;
    if (ie && (ie(), ie = null), !o) return;
    const h = wt(o, Ee);
    if (c !== me) {
      h && h();
      return;
    }
    ie = h;
  }
  Ce(() => e(), (o) => {
    Me(o);
  }, { immediate: !0 }), Se(() => {
    D(), me++, ie && ie();
  });
  async function w(o, c, h, _ = !1) {
    try {
      const x = await E(c);
      if (x) {
        ae(o, c, x);
        return;
      }
    } catch {
    }
    J(o, h, _);
  }
  async function p(o, c, h, _) {
    N(o, { status: "uploading", error: void 0 });
    try {
      const x = new FormData();
      x.append("file", h), x.append("upload_token", _);
      const { data: F } = await Q.post("/api/v1/uploads", x, {
        headers: { "Content-Type": "multipart/form-data" }
      });
      F?.success && F.uuid === c ? ae(o, c) : await w(o, c, q(F, Le));
    } catch (x) {
      const F = x?.response?.data, re = x?.response?.status, ee = re === 400, B = q(F, x?.message || "Upload failed");
      ee && m.delete(o), await w(
        o,
        c,
        ee ? `${B}. Select this file again to start a new upload.` : B,
        ee
      ), re === 401 && te.handleError("auth-expired", x);
    }
  }
  async function b(o, c) {
    const h = m.get(o);
    if (h)
      try {
        const { data: _ } = await Q.post(`/api/v1/knowledge/${encodeURIComponent(c)}/upload-token`);
        if (!k(o)) return;
        if (!_?.success || typeof _.upload_token != "string" || !_.upload_token || typeof _.upload_id != "string" || !_.upload_id) {
          J(o, q(_, "Could not get an upload token and file ID"));
          return;
        }
        h.token = _.upload_token, N(o, { uuid: _.upload_id }), await p(o, _.upload_id, h.file, _.upload_token);
      } catch (_) {
        J(o, q(_?.response?.data, _?.message || "Could not get an upload token")), _?.response?.status === 401 && te.handleError("auth-expired", _);
      }
  }
  async function ve(o) {
    const c = k(o);
    if (!c?.targetKb || !W(c)) return;
    const h = c.uuid;
    if (!h) {
      N(o, { status: "uploading", error: void 0 }), await b(o, c.targetKb);
      return;
    }
    N(o, { status: "retrying", error: void 0 });
    try {
      const _ = await E(h);
      if (!k(o)) return;
      if (_)
        if (!Ve.includes(String(_.status)))
          ae(o, h, _);
        else {
          m.delete(o);
          const { data: x } = await Q.post(`${S(h)}/retry`);
          x?.success && x.upload_id === h ? ae(o, h, void 0, !0) : await w(o, h, x?.error || "Could not retry file processing");
        }
      else {
        const x = m.get(o);
        x?.token ? await p(o, h, x.file, x.token) : J(o, "Upload not found. Select this file again to start a new upload.", !0);
      }
    } catch (_) {
      await w(o, h, _?.response?.data?.error || Le), _?.response?.status === 401 && te.handleError("auth-expired", _);
    }
  }
  function Re(o) {
    const c = e();
    if (c) {
      O();
      for (const h of Array.from(o)) {
        if (!In(h)) {
          a.value = Tn;
          continue;
        }
        const _ = y("f");
        m.set(_, { file: h }), t.value = [...t.value, { key: _, name: h.name, targetKb: c, status: "uploading" }], b(_, c);
      }
    }
  }
  function Ze(o) {
    Re([o]);
  }
  async function et(o = 100, c = 0) {
    const { data: h } = await Q.get(`/api/v1/uploads/list?limit=${o}&offset=${c}`), x = (Array.isArray(h?.uploads) ? h.uploads : []).map((F) => ({
      uuid: String(F.uuid),
      filename: String(F.filename || F.meta && F.meta.filename || F.uuid),
      mime_type: F.mime_type,
      size: F.size,
      status: F.status,
      created_at: F.created_at
    }));
    return { uploads: x, total: Number(h?.meta?.total ?? x.length) };
  }
  async function tt(o, c) {
    const h = e();
    if (!(!h || !o.length)) {
      O(), i.value = !0;
      try {
        const { data: _ } = await Q.post(`/api/v1/knowledge/${h}/ingest-upload`, {
          upload_ids: o.map((B) => B.uuid),
          ...c ? { reingest: !0 } : {}
        }, c ? { headers: { "Idempotency-Key": c } } : void 0);
        if (c && _?.reingest !== !0) {
          a.value = "Re-ingest requires an updated Knowledge service";
          return;
        }
        const x = Array.isArray(_?.results) ? _.results : [], F = (B) => o.find((_e) => _e.uuid === B)?.name || B;
        let re = !1;
        for (const B of x)
          B?.success && (re = !0, H(F(String(B.upload_id)), String(B.upload_id)));
        const ee = c ? x.find((B) => B?.success === !1) : void 0;
        (ee || !re) && (a.value = ee?.error || _?.error || "Could not ingest the selected uploads");
      } catch (_) {
        a.value = _?.response?.data?.error || _?.message || "Ingest error", te.handleError(_?.response?.status === 401 ? "auth-expired" : "other", _);
      } finally {
        i.value = !1;
      }
    }
  }
  async function nt(o, c, h) {
    const _ = e();
    if (!(!o.trim() || !_)) {
      O(), i.value = !0;
      try {
        const x = c.trim() ? { title: c.trim() } : void 0, { data: F } = await Q.post(`/api/v1/knowledge/${_}/ingest`, { content: o, content_type: h, metadata: x });
        F?.success ? H(c.trim() || "Pasted text") : a.value = F?.error || "Ingestion failed";
      } catch (x) {
        a.value = x?.response?.data?.error || x?.message || "Ingestion error", te.handleError(x?.response?.status === 401 ? "auth-expired" : "other", x);
      } finally {
        i.value = !1;
      }
    }
  }
  async function st(o, c) {
    const h = e(), _ = o.trim();
    if (!_ || !h) return !1;
    O(), i.value = !0;
    try {
      const { data: x } = await Q.post(`/api/v1/kb10/${h}/documents`, {
        title: _,
        content: c,
        content_type: "text/markdown"
      });
      return x?.success ? (n(!0), K(), !0) : (a.value = x?.error || "Could not create document", !1);
    } catch (x) {
      return a.value = x?.response?.data?.error || x?.message || "Could not create document", te.handleError(x?.response?.status === 401 ? "auth-expired" : "other", x), !1;
    } finally {
      i.value = !1;
    }
  }
  return {
    items: t,
    busy: I,
    okMsg: j(() => s.value),
    errMsg: j(() => a.value),
    reset: O,
    clearItems: D,
    clearDone: R,
    uploadFile: Ze,
    uploadFiles: Re,
    canRetry: W,
    retryFile: ve,
    listMyUploads: et,
    ingestExistingUploads: tt,
    ingestText: nt,
    createDocument: st
  };
}
const Nn = /* @__PURE__ */ new Set(["http:", "https:", "mailto:"]), On = /^data:image\/(png|jpeg|jpg|gif|webp);base64,[a-z0-9+/=\s]+$/i;
function Ye(e) {
  let n = "";
  for (let t = 0; t < e.length; t++) {
    const i = e.charCodeAt(t);
    i >= 32 && i !== 127 && (n += e[t]);
  }
  return n.trim();
}
function Rn(e) {
  const n = Ye(e);
  if (!n) return !1;
  if (n.startsWith("#") || n.startsWith("/") && !n.startsWith("//")) return !0;
  const t = n.match(/^([a-z][a-z0-9+.-]*:)/i);
  return t ? Nn.has(t[1].toLowerCase()) : !n.startsWith("//");
}
function Dn(e) {
  const n = Ye(e);
  if (!n) return !1;
  if (n.startsWith("/") && !n.startsWith("//")) return !0;
  if (n.toLowerCase().startsWith("data:")) return On.test(n);
  const t = n.match(/^([a-z][a-z0-9+.-]*:)/i);
  if (!t) return !n.startsWith("//");
  const i = t[1].toLowerCase();
  return i === "http:" || i === "https:";
}
function Fn(e) {
  if (!e) return "";
  let n = e.replace(/\r\n/g, `
`).replace(/\r/g, `
`);
  return n = n.replace(/<\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*>[\s\S]*?<\s*\/\s*\1\s*>/gi, ""), n = n.replace(/<\s*\/?\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*\/?>/gi, ""), n = n.replace(/(<[a-z][^>]*?)\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, "$1"), n = n.replace(/!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (t, i, s, a) => Dn(s) ? a ? `![${i}](${s} "${a}")` : `![${i}](${s})` : i ? `[blocked image: ${i}]` : ""), n = n.replace(/(^|[^!])\[([^\]]+)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (t, i, s, a, f) => Rn(a) ? f ? `${i}[${s}](${a} "${f}")` : `${i}[${s}](${a})` : `${i}${s}`), n;
}
const Pn = { class: "ap" }, zn = {
  class: "ap-modes",
  role: "tablist"
}, Bn = ["aria-selected", "onClick"], qn = {
  key: 0,
  class: "ap-msg err"
}, jn = {
  key: 1,
  class: "ap-pane"
}, Vn = ["accept"], Wn = {
  key: 2,
  class: "ap-pane"
}, Kn = { class: "ap-form" }, Gn = { class: "ap-field" }, Hn = { class: "ap-field" }, Xn = { class: "ap-label-row" }, Jn = {
  key: 0,
  class: "ap-count"
}, Qn = { class: "ap-actions" }, Yn = { class: "ap-hint" }, Zn = ["disabled"], es = {
  key: 3,
  class: "ap-pane"
}, ts = { class: "ap-uploads-bar" }, ns = ["disabled"], ss = ["disabled"], os = {
  key: 0,
  class: "ap-uploads-state"
}, as = {
  key: 1,
  class: "ap-uploads-state err"
}, is = {
  key: 2,
  class: "ap-uploads-state"
}, rs = {
  key: 3,
  class: "ap-uploads"
}, ls = ["aria-pressed", "onClick"], cs = { class: "ap-upload-main" }, us = { class: "ap-upload-name" }, ds = { class: "ap-upload-meta" }, ps = {
  key: 0,
  class: "mono"
}, fs = { key: 1 }, ms = {
  key: 4,
  class: "ap-pane"
}, vs = { class: "ap-form" }, hs = { class: "ap-grid2" }, bs = { class: "ap-field" }, _s = ["placeholder"], gs = { class: "ap-field" }, ys = { class: "ap-field" }, ks = { class: "ap-label-row" }, ws = {
  key: 0,
  class: "ap-count"
}, $s = ["placeholder"], xs = { class: "ap-actions" }, Cs = { class: "ap-hint" }, Ss = ["disabled"], Es = {
  key: 5,
  class: "ap-items"
}, Ms = { class: "ap-items-h" }, Ts = { class: "ap-items-list" }, As = ["title"], Is = { class: "ap-item-status" }, Us = ["aria-label", "onClick"], lo = /* @__PURE__ */ oe({
  __name: "AddPanel",
  props: {
    kbId: {},
    noun: {}
  },
  emits: ["changed"],
  setup(e, { emit: n }) {
    const t = e, i = n, s = Ln(() => t.kbId, (w) => i("changed", w)), a = L("file"), f = [
      { id: "file", label: "Upload files", icon: "tabler:cloud-upload" },
      { id: "doc", label: "New document", icon: "tabler:file-plus" },
      { id: "text", label: "Paste text", icon: "tabler:text-plus" },
      { id: "uploads", label: "My uploads", icon: "tabler:folder" }
    ], y = j(() => t.noun || "content");
    function m(w) {
      s.reset(), a.value = w, w === "uploads" && ce();
    }
    const $ = L(null), v = L(!1);
    function C() {
      $.value?.click();
    }
    function g(w) {
      const p = w.target.files;
      p?.length && s.uploadFiles(p), $.value && ($.value.value = "");
    }
    function I(w) {
      w.preventDefault(), v.value = !1;
      const p = w.dataTransfer?.files;
      p?.length && s.uploadFiles(p);
    }
    const O = L([]), D = L(!1), R = L(""), N = L(""), k = L({}), W = L(), K = j(() => {
      const w = N.value.trim().toLowerCase();
      return w ? O.value.filter((p) => p.filename.toLowerCase().includes(w)) : O.value;
    }), X = j(() => Object.values(k.value).filter(Boolean).length);
    async function ce() {
      D.value = !0, R.value = "";
      try {
        const { uploads: w } = await s.listMyUploads(200, 0);
        O.value = w;
      } catch (w) {
        R.value = w?.message || "Could not load your uploads";
      } finally {
        D.value = !1;
      }
    }
    function Y(w) {
      k.value = { ...k.value, [w]: !k.value[w] };
    }
    async function J(w = !1) {
      const p = O.value.filter((b) => k.value[b.uuid]).map((b) => ({ uuid: b.uuid, name: b.filename }));
      if (p.length) {
        if (w) {
          const b = JSON.stringify([t.kbId, ...p.map(({ uuid: ve }) => ve)]);
          W.value?.selection !== b && (W.value = { selection: b, key: crypto.randomUUID() }), await s.ingestExistingUploads(p, W.value.key);
        } else
          await s.ingestExistingUploads(p);
        s.errMsg.value || (k.value = {}, W.value = void 0);
      }
    }
    function pe(w) {
      return !w || w <= 0 ? "" : w < 1024 ? `${w} B` : w < 1024 * 1024 ? `${(w / 1024).toFixed(0)} KB` : `${(w / 1024 / 1024).toFixed(1)} MB`;
    }
    const H = L(""), z = L("");
    async function fe() {
      const w = H.value.trim();
      if (!w || s.busy.value) return;
      await s.createDocument(w, Fn(z.value)) && (H.value = "", z.value = "");
    }
    const Z = L(""), q = L(""), S = L("text/plain"), E = j(() => q.value.length);
    async function ae() {
      q.value.trim() && (await s.ingestText(q.value, Z.value, S.value), s.errMsg.value || (q.value = "", Z.value = ""));
    }
    const Ee = {
      uploading: "Uploading…",
      processing: "Processing…",
      retrying: "Retrying…",
      done: "Added",
      error: "Failed"
    };
    function ie(w) {
      return w === "done" ? "tabler:circle-check" : w === "error" ? "tabler:alert-circle" : "tabler:loader-2";
    }
    const me = j(() => [
      ...s.items.value.filter((w) => w.status === "error"),
      ...s.items.value.filter((w) => w.status !== "error")
    ]), Me = j(() => s.items.value.some((w) => w.status === "done"));
    return We(() => {
      a.value === "uploads" && ce();
    }), Ce(() => t.kbId, () => {
      s.clearItems(), s.reset();
    }), (w, p) => (u(), d("div", Pn, [
      l("div", zn, [
        (u(), d(se, null, de(f, (b) => l("button", {
          key: b.id,
          class: V(["ap-mode", { on: a.value === b.id }]),
          role: "tab",
          "aria-selected": a.value === b.id,
          onClick: (ve) => m(b.id)
        }, [
          T(r(A), {
            icon: b.icon,
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          l("span", null, M(b.label), 1)
        ], 10, Bn)), 64))
      ]),
      r(s).errMsg.value ? (u(), d("div", qn, [
        T(r(A), { icon: "tabler:alert-circle" }),
        P(M(r(s).errMsg.value), 1)
      ])) : U("", !0),
      a.value === "file" ? (u(), d("section", jn, [
        l("input", {
          ref_key: "fileInput",
          ref: $,
          type: "file",
          class: "ap-file",
          multiple: "",
          accept: r(Mn),
          onChange: g
        }, null, 40, Vn),
        l("button", {
          type: "button",
          class: V(["ap-drop", { over: v.value }]),
          onClick: C,
          onDragover: p[0] || (p[0] = ue((b) => v.value = !0, ["prevent"])),
          onDragleave: p[1] || (p[1] = (b) => v.value = !1),
          onDrop: I
        }, [
          T(r(A), {
            icon: "tabler:cloud-upload",
            class: "ap-drop-ico",
            "aria-hidden": "true"
          }),
          p[11] || (p[11] = l("span", { class: "ap-drop-t" }, "Drop files or click to browse", -1)),
          p[12] || (p[12] = l("span", { class: "ap-drop-s" }, "Upload several at once — PDF, Word, Excel, PowerPoint, and plain text.", -1))
        ], 34)
      ])) : a.value === "doc" ? (u(), d("section", Wn, [
        l("div", Kn, [
          l("div", Gn, [
            p[13] || (p[13] = l("label", {
              class: "ap-label",
              for: "ap-doc-title"
            }, "Title", -1)),
            he(l("input", {
              id: "ap-doc-title",
              "onUpdate:modelValue": p[2] || (p[2] = (b) => H.value = b),
              class: "ap-input",
              type: "text",
              placeholder: "Give this document a title",
              autocomplete: "off",
              maxlength: "240"
            }, null, 512), [
              [ge, H.value]
            ])
          ]),
          l("div", Hn, [
            l("div", Xn, [
              p[14] || (p[14] = l("label", {
                class: "ap-label",
                for: "ap-doc-body"
              }, "Markdown content", -1)),
              z.value.length ? (u(), d("span", Jn, M(z.value.length.toLocaleString()) + " chars", 1)) : U("", !0)
            ]),
            he(l("textarea", {
              id: "ap-doc-body",
              "onUpdate:modelValue": p[3] || (p[3] = (b) => z.value = b),
              class: "ap-textarea",
              rows: "12",
              placeholder: `# Heading

Write your document in Markdown…`
            }, null, 512), [
              [ge, z.value]
            ])
          ]),
          l("div", Qn, [
            l("span", Yn, [
              T(r(A), {
                icon: "tabler:history",
                "aria-hidden": "true"
              }),
              p[15] || (p[15] = P(" Versioned automatically and indexed incrementally.", -1))
            ]),
            l("button", {
              class: "ap-submit",
              disabled: !H.value.trim() || r(s).busy.value,
              onClick: fe
            }, [
              T(r(A), {
                icon: r(s).busy.value ? "tabler:loader-2" : "tabler:file-plus",
                class: V(r(s).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              P(" " + M(r(s).busy.value ? "Creating…" : "Create document"), 1)
            ], 8, Zn)
          ])
        ])
      ])) : a.value === "uploads" ? (u(), d("section", es, [
        l("div", ts, [
          he(l("input", {
            "onUpdate:modelValue": p[4] || (p[4] = (b) => N.value = b),
            class: "ap-input",
            type: "text",
            placeholder: "Filter your uploads…",
            autocomplete: "off"
          }, null, 512), [
            [ge, N.value]
          ]),
          l("button", {
            class: "ap-submit",
            disabled: !X.value || r(s).busy.value,
            onClick: p[5] || (p[5] = (b) => J())
          }, [
            T(r(A), {
              icon: r(s).busy.value ? "tabler:loader-2" : "tabler:plus",
              class: V(r(s).busy.value && "spin"),
              "aria-hidden": "true"
            }, null, 8, ["icon", "class"]),
            P(" " + M(X.value ? `Add ${X.value} selected` : "Add selected"), 1)
          ], 8, ns),
          l("button", {
            class: "ap-submit",
            disabled: !X.value || r(s).busy.value,
            onClick: p[6] || (p[6] = (b) => J(!0))
          }, [
            T(r(A), {
              icon: "tabler:refresh",
              "aria-hidden": "true"
            }),
            p[16] || (p[16] = P(" Re-ingest selected ", -1))
          ], 8, ss)
        ]),
        D.value ? (u(), d("div", os, [
          T(r(A), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          p[17] || (p[17] = P(" Loading your uploads…", -1))
        ])) : R.value ? (u(), d("div", as, [
          T(r(A), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          P(" " + M(R.value), 1)
        ])) : K.value.length ? (u(), d("ul", rs, [
          (u(!0), d(se, null, de(K.value, (b) => (u(), d("li", {
            key: b.uuid
          }, [
            l("button", {
              type: "button",
              class: V(["ap-upload", { on: k.value[b.uuid] }]),
              "aria-pressed": !!k.value[b.uuid],
              onClick: (ve) => Y(b.uuid)
            }, [
              T(r(A), {
                class: "ap-upload-check",
                icon: k.value[b.uuid] ? "tabler:square-check" : "tabler:square",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              T(r(A), {
                class: "ap-upload-ico",
                icon: "tabler:file-text",
                "aria-hidden": "true"
              }),
              l("span", cs, [
                l("span", us, M(b.filename), 1),
                l("span", ds, [
                  b.mime_type ? (u(), d("span", ps, M(b.mime_type), 1)) : U("", !0),
                  pe(b.size) ? (u(), d("span", fs, M(pe(b.size)), 1)) : U("", !0)
                ])
              ])
            ], 10, ls)
          ]))), 128))
        ])) : (u(), d("div", is, [
          T(r(A), {
            icon: "tabler:folder-off",
            "aria-hidden": "true"
          }),
          p[18] || (p[18] = P(" No uploads found.", -1))
        ]))
      ])) : (u(), d("section", ms, [
        l("div", vs, [
          l("div", hs, [
            l("div", bs, [
              p[19] || (p[19] = l("label", {
                class: "ap-label",
                for: "ap-title"
              }, [
                P("Title "),
                l("span", { class: "ap-opt" }, "optional")
              ], -1)),
              he(l("input", {
                id: "ap-title",
                "onUpdate:modelValue": p[7] || (p[7] = (b) => Z.value = b),
                class: "ap-input",
                type: "text",
                placeholder: `Give this ${y.value} a title`,
                autocomplete: "off"
              }, null, 8, _s), [
                [ge, Z.value]
              ])
            ]),
            l("div", gs, [
              p[21] || (p[21] = l("label", {
                class: "ap-label",
                for: "ap-format"
              }, "Format", -1)),
              he(l("select", {
                id: "ap-format",
                "onUpdate:modelValue": p[8] || (p[8] = (b) => S.value = b),
                class: "ap-input"
              }, [...p[20] || (p[20] = [
                l("option", { value: "text/plain" }, "Plain text", -1),
                l("option", { value: "text/markdown" }, "Markdown", -1),
                l("option", { value: "text/html" }, "HTML", -1)
              ])], 512), [
                [lt, S.value]
              ])
            ])
          ]),
          l("div", ys, [
            l("div", ks, [
              p[22] || (p[22] = l("label", {
                class: "ap-label",
                for: "ap-content"
              }, "Content", -1)),
              E.value ? (u(), d("span", ws, M(E.value.toLocaleString()) + " chars", 1)) : U("", !0)
            ]),
            he(l("textarea", {
              id: "ap-content",
              "onUpdate:modelValue": p[9] || (p[9] = (b) => q.value = b),
              class: "ap-textarea",
              rows: "12",
              placeholder: `Paste or write the ${y.value} to add to this knowledge base…`
            }, null, 8, $s), [
              [ge, q.value]
            ])
          ]),
          l("div", xs, [
            l("span", Cs, [
              T(r(A), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              p[23] || (p[23] = P(" Content is chunked and embedded automatically.", -1))
            ]),
            l("button", {
              class: "ap-submit",
              disabled: !q.value.trim() || r(s).busy.value,
              onClick: ae
            }, [
              T(r(A), {
                icon: r(s).busy.value ? "tabler:loader-2" : "tabler:upload",
                class: V(r(s).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              P(" " + M(r(s).busy.value ? "Adding…" : "Add to knowledge base"), 1)
            ], 8, Ss)
          ])
        ])
      ])),
      me.value.length ? (u(), d("div", Es, [
        l("div", Ms, [
          p[24] || (p[24] = l("span", null, "Progress", -1)),
          Me.value && !r(s).busy.value ? (u(), d("button", {
            key: 0,
            type: "button",
            class: "ap-items-clear",
            onClick: p[10] || (p[10] = (b) => r(s).clearDone())
          }, "Clear done")) : U("", !0)
        ]),
        l("ul", Ts, [
          (u(!0), d(se, null, de(me.value, (b) => (u(), d("li", {
            key: b.key,
            class: V(["ap-item", b.status])
          }, [
            T(r(A), {
              class: V(["ap-item-ic", !["done", "error"].includes(b.status) && "spin"]),
              icon: ie(b.status),
              "aria-hidden": "true"
            }, null, 8, ["class", "icon"]),
            l("span", {
              class: "ap-item-name",
              title: b.name
            }, M(b.name), 9, As),
            l("span", Is, M(b.error || Ee[b.status]), 1),
            r(s).canRetry(b) ? (u(), d("button", {
              key: 0,
              type: "button",
              class: "ap-items-clear ap-item-retry",
              "aria-label": `Retry ${b.name}`,
              onClick: (ve) => r(s).retryFile(b.key)
            }, "Retry", 8, Us)) : U("", !0)
          ], 2))), 128))
        ])
      ])) : U("", !0)
    ]));
  }
});
export {
  Vs as A,
  Ws as B,
  Ie as C,
  ut as D,
  Ps as E,
  Hs as F,
  Bs as G,
  be as N,
  Ne as _,
  so as a,
  no as b,
  Ds as c,
  ao as d,
  qe as e,
  eo as f,
  ro as g,
  io as h,
  Fs as i,
  oo as j,
  lo as k,
  bt as l,
  Xs as m,
  Rs as n,
  zs as o,
  Gs as p,
  Qs as q,
  Js as r,
  wt as s,
  Zs as t,
  to as u,
  Ys as v,
  Ks as w,
  qs as x,
  js as y,
  vt as z
};
