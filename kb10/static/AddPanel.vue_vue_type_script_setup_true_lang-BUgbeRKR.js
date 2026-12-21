import { defineComponent as W, openBlock as c, createElementBlock as d, createElementVNode as r, renderSlot as ke, normalizeClass as z, createVNode as S, unref as i, withKeys as st, createCommentVNode as O, Fragment as re, renderList as de, createBlock as $e, createTextVNode as P, toDisplayString as w, watch as he, onBeforeUnmount as xe, Transition as je, withCtx as Ke, withModifiers as Se, ref as U, computed as V, isRef as Re, nextTick as at, onMounted as Ge, withDirectives as _e, vModelText as Me, vModelSelect as it } from "vue";
import { Icon as A } from "@iconify/vue";
import { on as We, api as Z, host as ue } from "@wippy-fe/proxy";
function He(e, o = "") {
  const t = e || {};
  return t.label || t.title || t.source_ref?.title || t.filename || t.original_filename || t.source_url || o;
}
function To(e) {
  const o = e.metadata;
  if (o?.status === "failed") {
    const t = oe(o.source_title) || oe(o.filename) || oe(o.original_filename) || oe(o.source_url);
    if (t) return t;
  }
  return He(e.metadata, e.id);
}
function be(e) {
  return He(e.metadata, "");
}
function De(e) {
  return e && typeof e == "object" && !Array.isArray(e) ? e : {};
}
function oe(e) {
  return typeof e == "string" ? e.trim() : "";
}
function Mo(e) {
  const o = De(e.metadata), t = { ...De(o.source_ref) };
  return delete t.thread_id, delete t.thread_event_id, delete t.thread_event_seq, delete t.external_version, {
    external_id: e.external_id || o.external_id || t.external_id || e.id,
    upload_id: oe(t.upload_id) || oe(o.upload_id) || void 0,
    source_url: oe(t.source_url) || oe(t.url) || oe(o.source_url) || void 0,
    metadata: {
      title: o.title || o.filename || o.source_url,
      node_id: e.id
    },
    source_ref: Object.keys(t).length ? t : void 0
  };
}
function Ae(e, o) {
  return e ? e.length > o ? e.slice(0, o).trimEnd() + "…" : e : "";
}
const lt = /engine .*not installed|no .*engine|unavailable/i;
function Ao(e) {
  return lt.test(e || "");
}
const Io = "This knowledge base's engine is not installed; its contents are unavailable.", fe = {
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
function Oo(e) {
  if (e.node_type === "document") return fe.document;
  if (e.is_root) return fe.root;
  const o = (e.concept_type || "").toLowerCase();
  return fe[o] || fe.topic;
}
const rt = {
  subtopic_of: "subtopic",
  categorized_as: "in"
}, ge = [262, 199, 24, 142, 348, 280, 48, 173, 217, 320, 96, 15];
function ct(e) {
  return e < ge.length ? ge[e] : Math.round((ge[0] + (e - ge.length + 1) * 137.508) % 360);
}
function ye(e, o, t) {
  return `hsl(${e} ${o}% ${t}%)`;
}
const Pe = 34, Be = 88, ut = 78, dt = 38;
function Uo(e, o) {
  const t = new Map(e.map((p) => [p.id, p])), l = /* @__PURE__ */ new Map();
  for (const p of o)
    p.edge_type !== "subtopic_of" && p.edge_type !== "categorized_as" || t.has(p.from_node_id) && t.has(p.to_node_id) && l.set(p.from_node_id, p.to_node_id);
  const n = (p) => !!t.get(p)?.is_root;
  function a(p) {
    const I = /* @__PURE__ */ new Set();
    let F = p, R = 0;
    for (; !I.has(F); ) {
      I.add(F);
      const N = l.get(F);
      if (N === void 0 || n(N)) return { branch: F, depth: R };
      F = N, R++;
    }
    return { branch: F, depth: R };
  }
  const f = /* @__PURE__ */ new Map(), k = /* @__PURE__ */ new Map();
  for (const p of e) {
    if (p.is_root) continue;
    const I = a(p.id);
    f.set(p.id, I), k.set(I.branch, Math.max(k.get(I.branch) ?? 0, I.depth));
  }
  const $ = [...new Set([...f.values()].map((p) => p.branch))].sort((p, I) => (t.get(p)?.label || "").localeCompare(t.get(I)?.label || "")), T = /* @__PURE__ */ new Map();
  $.forEach((p, I) => T.set(p, ct(I)));
  const m = (p, I, F) => p + (I - p) * F, x = /* @__PURE__ */ new Map();
  for (const p of e) {
    if (p.is_root) {
      x.set(p.id, { ...fe.root });
      continue;
    }
    const I = f.get(p.id);
    if (!I) {
      x.set(p.id, { ...fe.topic });
      continue;
    }
    const F = T.get(I.branch) ?? 220, R = Math.min(Math.max(k.get(I.branch) ?? 0, 1), 4), N = Math.min(1, I.depth / R);
    if (p.node_type === "document") {
      const L = Math.min(84, m(Pe, Be, N) + 6);
      x.set(p.id, { fill: ye(F, 32, L), stroke: ye(F, 32, Math.max(50, L - 14)) });
    } else {
      const L = m(Pe, Be, N), g = m(ut, dt, N);
      x.set(p.id, { fill: ye(F, g, L), stroke: ye(F, g, Math.max(28, L - 17)) });
    }
  }
  return x;
}
const pt = /* @__PURE__ */ new Set(["subtopic_of", "categorized_as"]);
function Fo(e, o) {
  const t = /* @__PURE__ */ new Map();
  for (const m of e) t.set(m.id, m);
  const l = /* @__PURE__ */ new Map(), n = /* @__PURE__ */ new Set();
  for (const m of o) {
    if (!pt.has(m.edge_type || "") || !t.has(m.from_node_id) || !t.has(m.to_node_id)) continue;
    const x = l.get(m.to_node_id) || [];
    x.push(m.from_node_id), l.set(m.to_node_id, x), n.add(m.from_node_id);
  }
  const a = (m, x) => (t.get(m)?.label || "").localeCompare(t.get(x)?.label || "");
  function f(m, x, p) {
    const I = t.get(m);
    if (!I || p.has(m)) return null;
    p.add(m);
    const F = (l.get(m) || []).slice().sort(a), R = [];
    for (const N of F) {
      const L = f(N, x + 1, p);
      L && R.push(L);
    }
    return { concept: I, children: R, depth: x };
  }
  const k = e.filter((m) => m.is_root || !n.has(m.id)).map((m) => m.id).sort(a), $ = /* @__PURE__ */ new Set(), T = [];
  for (const m of k) {
    const x = f(m, 0, $);
    x && T.push(x);
  }
  for (const m of e)
    if (!$.has(m.id)) {
      const x = f(m.id, 0, $);
      x && T.push(x);
    }
  return T;
}
function Lo(e) {
  const o = /* @__PURE__ */ new Map(), t = /* @__PURE__ */ new Map(), l = (n, a) => {
    o.set(n.concept.id, n), a && t.set(n.concept.id, a);
    for (const f of n.children) l(f, n.concept.id);
  };
  for (const n of e) l(n, null);
  return { byId: o, parentOf: t };
}
function No(e) {
  return e ? e.children.map((t) => ({
    concept: t.concept,
    isFolder: t.children.length > 0,
    childCount: t.children.length
  })).sort((t, l) => t.isFolder !== l.isFolder ? t.isFolder ? -1 : 1 : (t.concept.label || t.concept.id).localeCompare(l.concept.label || l.concept.id)) : [];
}
function ft(e, o, t) {
  const l = [], n = /* @__PURE__ */ new Set();
  let a = e;
  for (; a && !n.has(a); ) {
    n.add(a);
    const f = o.get(a);
    if (!f) break;
    l.unshift(f.concept), a = t.get(a);
  }
  return l;
}
function Ro(e, o, t) {
  const l = e.trim().toLowerCase();
  if (!l) return [];
  const n = [];
  for (const a of o.values()) {
    if (!(a.concept.label || a.concept.id).toLowerCase().includes(l)) continue;
    const k = ft(a.concept.id, o, t);
    n.push({ concept: a.concept, isFolder: a.children.length > 0, path: k.slice(0, -1) });
  }
  return n.sort((a, f) => a.isFolder !== f.isFolder ? a.isFolder ? -1 : 1 : (a.concept.label || a.concept.id).localeCompare(f.concept.label || f.concept.id)).slice(0, 200);
}
function Do(e) {
  return e.node_type === "document" ? "tabler:file-text" : e.is_root ? "tabler:hierarchy-2" : "tabler:point-filled";
}
const mt = {
  technology: "tabler:cpu",
  person: "tabler:user",
  organization: "tabler:building",
  location: "tabler:map-pin",
  event: "tabler:calendar-event",
  process: "tabler:route",
  product: "tabler:package",
  topic: "tabler:bookmark"
};
function Po(e) {
  return e.node_type === "document" ? "tabler:file-text" : e.is_root ? "tabler:hierarchy-2" : mt[(e.concept_type || "").toLowerCase()] || "tabler:folder";
}
function vt(e, o) {
  if (!e) return [];
  if (e.node_type === "document") return [e.id];
  const t = [], l = /* @__PURE__ */ new Set();
  for (const n of o)
    n.edge_type === "categorized_as" && n.to_node_id === e.id && !l.has(n.from_node_id) && (l.add(n.from_node_id), t.push(n.from_node_id));
  return t;
}
function Bo(e, o) {
  const t = [], l = /* @__PURE__ */ new Set();
  for (const n of o)
    n.edge_type === "categorized_as" && n.from_node_id === e && !l.has(n.to_node_id) && (l.add(n.to_node_id), t.push({ id: n.to_node_id, label: n.to_label || "" }));
  return t;
}
function qo(e, o, t) {
  if (!e) return [];
  const l = [], n = /* @__PURE__ */ new Set();
  for (const a of o) {
    if (a.edge_type !== "subtopic_of" || a.to_node_id !== e.id || n.has(a.from_node_id)) continue;
    const f = t.get(a.from_node_id);
    f && (n.add(a.from_node_id), l.push(f));
  }
  return l.sort((a, f) => (a.label || "").localeCompare(f.label || ""));
}
function zo(e, o, t) {
  if (!e) return [];
  const l = [], n = /* @__PURE__ */ new Set(), a = new Set(vt(e, o));
  for (const f of o) {
    if (f.edge_type === "subtopic_of" || f.edge_type === "categorized_as") continue;
    let k = "";
    if (f.from_node_id === e.id) k = f.to_node_id;
    else if (f.to_node_id === e.id) k = f.from_node_id;
    else continue;
    if (!k || n.has(k) || a.has(k)) continue;
    const $ = t.get(k);
    $ && (n.add(k), l.push({ concept: $, label: rt[f.edge_type || ""] || f.edge_type || "related" }));
  }
  return l;
}
function Vo(e, o) {
  let t = 0;
  for (const l of o)
    l.edge_type === "subtopic_of" && l.to_node_id === e && t++;
  return t;
}
const ht = ["image/", "audio/", "video/"], _t = /* @__PURE__ */ new Set([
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
function jo(e) {
  const o = (e || "").toLowerCase();
  return ht.some((t) => o.startsWith(t)) || _t.has(o);
}
function Ko(e) {
  const o = e || {}, t = o.source_ref && typeof o.source_ref == "object" ? o.source_ref : {}, l = t.upload_id || o.upload_id;
  if (typeof l == "string" && l.trim()) return l.trim();
  const n = typeof t.external_id == "string" && t.external_id || typeof o.external_id == "string" && o.external_id || "";
  return n.startsWith("upload:") ? n.slice(7) : "";
}
function ve(e) {
  return !!e && typeof e == "object" && !Array.isArray(e);
}
function bt(e, o) {
  return e;
}
function gt(e, o, t) {
  if (o !== void 0 && !o) return null;
  const l = ve(e) ? e : {}, n = [
    l,
    ve(l.data) ? l.data : null,
    ve(l.payload) ? l.payload : null,
    ve(l.detail) ? l.detail : null
  ].filter(Boolean);
  for (const a of n) {
    if (a.event !== "component.meta.changed" && a.event !== "component.deleting" && a.event !== "component.deleted") continue;
    const f = String(a.component_id || ""), k = String(l.topic || a.topic || "");
    if (o === void 0) {
      if (!f && (!k.startsWith("component.") || k === "component.")) continue;
    } else if (f && f !== o || !f && k !== `component.${o}`) continue;
    const $ = f || o || k.slice(10);
    return a.event === "component.deleting" && typeof a.deletion_job_id == "string" && a.deletion_job_id ? { event: a.event, component_id: $, deletion_job_id: a.deletion_job_id } : a.event !== "component.meta.changed" ? { event: a.event, component_id: $ } : {
      event: "component.meta.changed",
      component_id: $,
      meta: bt(ve(a.meta) ? a.meta : {}),
      deleted: Array.isArray(a.deleted) ? a.deleted.map(String) : []
    };
  }
  return null;
}
function yt(e, o, t) {
  if (!e) return null;
  const l = We(`component.${e}`, (n) => {
    const a = gt(n, e);
    a && (a.event === "component.meta.changed" ? o(a) : t?.(a));
  });
  return typeof l == "function" ? l : null;
}
function Go(e) {
  if (typeof e != "object" || !e) return "";
  const { count: o, truncated: t, status: l } = e, n = l === "invalid" ? "Indexing stopped" : l === "paused" ? "Indexing paused" : l === "active" ? "Indexing" : "", a = n === "Indexing" ? "" : n;
  if (typeof o != "number" || !Number.isSafeInteger(o) || o < 0) return a;
  if (o === 0) return t === !0 ? n ? `${n} — waiting count unknown` : "Waiting count unknown" : a;
  const f = o > 100 || t === !0, k = `${Math.min(o, 100)}${f ? "+" : ""}`;
  return `${n ? `${n} — ` : ""}${k} ${o === 1 && !f ? "change" : "changes"} waiting`;
}
const kt = { class: "kx-shell" }, wt = { class: "kx-rail" }, $t = { class: "kx-main" }, Wo = /* @__PURE__ */ W({
  __name: "KbShell",
  setup(e) {
    return (o, t) => (c(), d("div", kt, [
      r("aside", wt, [
        ke(o.$slots, "rail")
      ]),
      r("main", $t, [
        ke(o.$slots, "default")
      ])
    ]));
  }
}), xt = ["aria-label", "title", "disabled"], we = /* @__PURE__ */ W({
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
  setup(e, { emit: o }) {
    const t = o;
    return (l, n) => (c(), d("button", {
      class: z(["kx-iconbtn", [
        e.variant === "bordered" && "bordered",
        e.variant === "danger" && "danger",
        e.size === "sm" && "sm",
        e.size === "lg" && "lg",
        e.active && "on"
      ]]),
      "aria-label": e.label,
      title: e.label,
      disabled: e.disabled,
      onClick: n[0] || (n[0] = (a) => t("click"))
    }, [
      S(i(A), {
        icon: e.icon,
        class: z(e.spin && "spin"),
        "aria-hidden": "true"
      }, null, 8, ["icon", "class"])
    ], 10, xt));
  }
}), St = { class: "kx-search" }, Ct = ["value", "placeholder"], qe = /* @__PURE__ */ W({
  __name: "SearchField",
  props: {
    modelValue: {},
    placeholder: {}
  },
  emits: ["update:modelValue", "enter", "clear"],
  setup(e, { emit: o }) {
    const t = o;
    return (l, n) => (c(), d("div", St, [
      S(i(A), {
        class: "kx-search-ico",
        icon: "tabler:search",
        "aria-hidden": "true"
      }),
      r("input", {
        class: "kx-search-input",
        type: "text",
        value: e.modelValue,
        placeholder: e.placeholder || "Search…",
        onInput: n[0] || (n[0] = (a) => t("update:modelValue", a.target.value)),
        onKeyup: n[1] || (n[1] = st((a) => t("enter"), ["enter"]))
      }, null, 40, Ct),
      e.modelValue ? (c(), d("button", {
        key: 0,
        class: "kx-search-clear",
        "aria-label": "Clear",
        onClick: n[2] || (n[2] = (a) => {
          t("update:modelValue", ""), t("clear");
        })
      }, [
        S(i(A), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])) : O("", !0)
    ]));
  }
}), Et = {
  class: "tb",
  role: "tablist"
}, Tt = ["aria-selected", "onClick"], Mt = {
  key: 1,
  class: "kx-count"
}, Ho = /* @__PURE__ */ W({
  __name: "KbTabs",
  props: {
    tabs: {},
    active: {}
  },
  emits: ["select"],
  setup(e, { emit: o }) {
    const t = o;
    return (l, n) => (c(), d("div", Et, [
      (c(!0), d(re, null, de(e.tabs, (a) => (c(), d("button", {
        key: a.id,
        class: z(["tb-tab", { on: e.active === a.id }]),
        role: "tab",
        "aria-selected": e.active === a.id,
        onClick: (f) => t("select", a.id)
      }, [
        a.icon ? (c(), $e(i(A), {
          key: 0,
          icon: a.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : O("", !0),
        P(" " + w(a.label) + " ", 1),
        a.count !== void 0 ? (c(), d("span", Mt, w(a.count), 1)) : O("", !0)
      ], 10, Tt))), 128))
    ]));
  }
}), Xo = /* @__PURE__ */ W({
  __name: "KbNotice",
  props: {
    tone: { default: "info" },
    icon: {}
  },
  setup(e) {
    const o = e, t = o.icon || {
      info: "tabler:info-circle",
      warn: "tabler:alert-triangle",
      error: "tabler:alert-circle",
      help: "tabler:bulb"
    }[o.tone];
    return (l, n) => (c(), d("div", {
      class: z(["kx-notice", e.tone])
    }, [
      S(i(A), {
        icon: i(t),
        "aria-hidden": "true"
      }, null, 8, ["icon"]),
      r("span", null, [
        ke(l.$slots, "default")
      ])
    ], 2));
  }
}), At = ["aria-label"], It = { class: "kx-drawer-h" }, Ot = { class: "kx-drawer-title" }, Ut = { class: "kx-drawer-b" }, Jo = /* @__PURE__ */ W({
  __name: "KbDrawer",
  props: {
    open: { type: Boolean },
    title: {},
    icon: {}
  },
  emits: ["close"],
  setup(e, { emit: o }) {
    const t = e, l = o;
    function n(a) {
      a.key === "Escape" && l("close");
    }
    return he(() => t.open, (a) => {
      a ? window.addEventListener("keydown", n) : window.removeEventListener("keydown", n);
    }), xe(() => window.removeEventListener("keydown", n)), (a, f) => (c(), $e(je, { name: "kx-drawer" }, {
      default: Ke(() => [
        e.open ? (c(), d("div", {
          key: 0,
          class: "kx-drawer-mask",
          onClick: f[1] || (f[1] = Se((k) => l("close"), ["self"]))
        }, [
          r("aside", {
            class: "kx-drawer",
            role: "dialog",
            "aria-label": e.title
          }, [
            r("div", It, [
              r("span", Ot, [
                S(i(A), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                P(w(e.title), 1)
              ]),
              S(we, {
                icon: "tabler:x",
                label: "Close",
                onClick: f[0] || (f[0] = (k) => l("close"))
              })
            ]),
            r("div", Ut, [
              ke(a.$slots, "default")
            ])
          ], 8, At)
        ])) : O("", !0)
      ]),
      _: 3
    }));
  }
});
function Ft(e) {
  const o = U(""), t = U([]), l = U(""), n = U(""), a = U(""), f = U(null), k = U(!1), $ = U(""), T = U(!1);
  let m = null;
  function x() {
    m && (clearTimeout(m), m = null), o.value = "", t.value = [], l.value = "", n.value = "", a.value = "", f.value = null, T.value = !1, $.value = "";
  }
  async function p(R = 20) {
    const N = e(), L = o.value.trim();
    if (!L || !N) {
      t.value = [], T.value = !1;
      return;
    }
    k.value = !0, $.value = "", f.value = null, n.value = "", a.value = "", T.value = !0;
    try {
      const { data: g } = await Z.get(`/api/v1/kb10/${N}/search?q=${encodeURIComponent(L)}&limit=${R}`);
      if (g?.success) {
        t.value = g.results || [], l.value = "", f.value = g.retrieval?.analysis?.status === "unavailable" ? g.retrieval.analysis : null;
        const j = g.retrieval?.rerank;
        j?.status === "degraded" && (a.value = j.reason === "length" ? "Reranking reached the model output limit. Showing retrieval order." : "Reranking could not complete. Showing retrieval order.");
      } else $.value = g?.error || "search failed";
    } catch (g) {
      $.value = g?.response?.data?.error || g?.message || "search error", ue.handleError(g?.response?.status === 401 ? "auth-expired" : "other", g);
    } finally {
      k.value = !1;
    }
  }
  async function I(R = 8) {
    const N = e(), L = o.value.trim();
    if (!L || !N) {
      t.value = [], l.value = "", T.value = !1;
      return;
    }
    k.value = !0, $.value = "", f.value = null, l.value = "", n.value = "", a.value = "", T.value = !0;
    try {
      const { data: g } = await Z.post(`/api/v1/knowledge/${N}/ask`, { query: L, limit: R });
      g?.success ? (t.value = g.results || [], g.mode === "query" ? n.value = g.answer : l.value = String(g.answer || "")) : $.value = g?.error || "ask failed";
    } catch (g) {
      const j = g?.response?.data;
      $.value = j?.error || g?.message || "ask error", ue.handleError(g?.response?.status === 401 ? "auth-expired" : "other", g);
    } finally {
      k.value = !1;
    }
  }
  function F(R = 300) {
    if (m && clearTimeout(m), !o.value.trim()) {
      t.value = [], T.value = !1;
      return;
    }
    m = setTimeout(() => p(), R);
  }
  return xe(() => {
    m && clearTimeout(m);
  }), { query: o, results: t, answer: l, queryNotice: n, rerankNotice: a, analysisUnavailable: f, loading: k, error: $, performed: T, run: p, ask: I, runDebounced: F, clear: x };
}
function Ie(e) {
  return e == null ? "" : `${Math.round(e * 100)}%`;
}
const Lt = {
  key: 0,
  class: "kc-search-pop"
}, Nt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Rt = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, Dt = {
  key: 2,
  class: "kc-search-state err"
}, Pt = {
  key: 3,
  class: "kc-search-hits"
}, Bt = ["onMousedown"], qt = { class: "kc-search-hit-h" }, zt = {
  key: 0,
  class: "kc-search-r-doc"
}, Vt = { class: "kc-search-hit-kind" }, jt = {
  key: 1,
  class: "kc-search-hit-score"
}, Kt = { class: "kc-search-hit-body" }, Gt = {
  key: 4,
  class: "kc-search-state"
}, Wt = {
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
}, on = {
  key: 0,
  class: "kc-ans"
}, sn = { class: "kc-ans-h" }, an = { class: "kc-ans-body" }, ln = {
  key: 0,
  class: "kc-ans-sim"
}, rn = { class: "kc-search-results" }, cn = {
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
}, hn = { class: "kc-search-r-body" }, _n = {
  key: 0,
  class: "kc-search-r-open"
}, bn = {
  key: 6,
  class: "kc-search-zero"
}, gn = {
  key: 7,
  class: "kc-search-zero"
}, yn = { class: "kc-search-zero-t" }, Qo = /* @__PURE__ */ W({
  __name: "KbSearch",
  props: {
    kbId: {},
    layout: { default: "panel" },
    ask: { type: Boolean },
    placeholder: {}
  },
  emits: ["open", "close"],
  setup(e, { emit: o }) {
    const t = e, l = o, { query: n, results: a, answer: f, queryNotice: k, rerankNotice: $, analysisUnavailable: T, loading: m, error: x, performed: p, run: I, ask: F, runDebounced: R, clear: N } = Ft(() => t.kbId), L = U("search"), g = U(!1), j = U(""), K = V(() => t.layout === "panel" && t.ask && L.value === "ask"), H = V(() => K.value && !k.value), ce = V(() => m.value ? "tabler:hourglass" : K.value ? "tabler:sparkles" : "tabler:arrow-right"), Y = V(() => a.value[0]), X = V(() => H.value ? a.value.slice(1) : a.value), pe = V(() => t.layout === "rail" && g.value && n.value.trim() !== "" && (m.value || p.value || !!x.value));
    function J() {
      n.value.trim() && (j.value = n.value.trim(), K.value ? F(8) : I(20));
    }
    function B() {
      t.layout === "rail" && R(300);
    }
    function se(Q) {
      L.value = Q, p.value && n.value.trim() && J();
    }
    function ae(Q) {
      l("open", Q), t.layout === "rail" && (N(), g.value = !1);
    }
    return (Q, E) => e.layout === "rail" ? (c(), d("div", {
      key: 0,
      class: "kc-search-rail",
      onFocusin: E[2] || (E[2] = (C) => g.value = !0),
      onFocusout: E[3] || (E[3] = (C) => g.value = !1)
    }, [
      S(qe, {
        modelValue: i(n),
        "onUpdate:modelValue": [
          E[0] || (E[0] = (C) => Re(n) ? n.value = C : null),
          B
        ],
        placeholder: e.placeholder || "Search…",
        onEnter: E[1] || (E[1] = (C) => i(I)(20)),
        onClear: i(N)
      }, null, 8, ["modelValue", "placeholder", "onClear"]),
      pe.value ? (c(), d("div", Lt, [
        i(T) ? (c(), d("p", Nt, "Showing direct matches. No model is assigned to " + w(i(T).model) + ".", 1)) : O("", !0),
        i($) ? (c(), d("p", Rt, w(i($)), 1)) : O("", !0),
        i(x) ? (c(), d("div", Dt, [
          S(i(A), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          r("span", null, w(i(x)), 1)
        ])) : i(a).length ? (c(), d("div", Pt, [
          (c(!0), d(re, null, de(i(a), (C) => (c(), d("button", {
            key: C.id,
            class: "kc-search-hit",
            onMousedown: Se((ee) => ae(C), ["prevent"])
          }, [
            r("span", qt, [
              i(be)(C) ? (c(), d("span", zt, [
                S(i(A), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(w(i(be)(C)), 1)
              ])) : O("", !0),
              r("span", Vt, w(C.node_type || "result"), 1),
              C.similarity != null ? (c(), d("span", jt, w(i(Ie)(C.similarity)), 1)) : O("", !0)
            ]),
            r("span", Kt, w(i(Ae)(C.content, 160)), 1)
          ], 40, Bt))), 128))
        ])) : i(p) && !i(m) ? (c(), d("div", Gt, [
          S(i(A), {
            icon: "tabler:search-off",
            "aria-hidden": "true"
          }),
          E[9] || (E[9] = r("span", null, "No passages matched.", -1))
        ])) : i(m) ? (c(), d("div", Wt, [
          S(i(A), {
            icon: "tabler:hourglass",
            class: "kc-search-busy-ico",
            "aria-hidden": "true"
          }),
          E[10] || (E[10] = r("span", null, "Searching…", -1))
        ])) : O("", !0)
      ])) : O("", !0)
    ], 32)) : (c(), d("div", Ht, [
      r("div", Xt, [
        e.ask ? (c(), d("div", Jt, [
          r("button", {
            class: z(["kc-search-mode", { on: L.value === "search" }]),
            onClick: E[4] || (E[4] = (C) => se("search"))
          }, [
            S(i(A), {
              icon: "tabler:search",
              "aria-hidden": "true"
            }),
            E[11] || (E[11] = P(" Search ", -1))
          ], 2),
          r("button", {
            class: z(["kc-search-mode", { on: L.value === "ask" }]),
            onClick: E[5] || (E[5] = (C) => se("ask"))
          }, [
            S(i(A), {
              icon: "tabler:message-question",
              "aria-hidden": "true"
            }),
            E[12] || (E[12] = P(" Ask ", -1))
          ], 2)
        ])) : O("", !0),
        r("div", Qt, [
          S(qe, {
            modelValue: i(n),
            "onUpdate:modelValue": E[6] || (E[6] = (C) => Re(n) ? n.value = C : null),
            placeholder: K.value ? "Ask this knowledge base a question…" : "Search every indexed passage…",
            onEnter: J
          }, null, 8, ["modelValue", "placeholder"])
        ]),
        S(we, {
          icon: ce.value,
          label: K.value ? "Ask" : "Search",
          variant: "bordered",
          active: i(m),
          disabled: !i(n).trim() || i(m),
          onClick: J
        }, null, 8, ["icon", "label", "active", "disabled"]),
        S(we, {
          icon: "tabler:x",
          label: "Close search",
          onClick: E[7] || (E[7] = (C) => l("close"))
        })
      ]),
      i(T) ? (c(), d("p", Yt, "Showing direct matches. No model is assigned to " + w(i(T).model) + ".", 1)) : O("", !0),
      i($) ? (c(), d("p", Zt, w(i($)), 1)) : O("", !0),
      i(k) ? (c(), d("p", en, w(i(k)), 1)) : O("", !0),
      i(x) ? (c(), d("div", tn, [
        S(i(A), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        r("span", null, w(i(x)), 1)
      ])) : i(m) ? (c(), d("div", nn, [
        (c(), d(re, null, de(3, (C) => r("div", {
          key: C,
          class: "kc-search-skel-row"
        })), 64))
      ])) : i(a).length ? (c(), d(re, { key: 5 }, [
        H.value ? (c(), d("div", on, [
          r("div", sn, [
            S(i(A), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            P(" " + w(i(f) ? "Answer" : "Best match") + ' for "' + w(j.value) + '"', 1)
          ]),
          r("p", an, w(i(f) || i(Ae)(Y.value?.content, 700)), 1),
          Y.value?.parent_id ? (c(), d("button", {
            key: 0,
            class: "kc-ans-src",
            onClick: E[8] || (E[8] = (C) => ae(Y.value))
          }, [
            S(i(A), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            E[13] || (E[13] = P(" Open source document ", -1)),
            Y.value?.similarity != null ? (c(), d("span", ln, w(i(Ie)(Y.value?.similarity)), 1)) : O("", !0)
          ])) : O("", !0)
        ])) : O("", !0),
        r("div", rn, [
          H.value && X.value.length ? (c(), d("div", cn, "Sources")) : O("", !0),
          (c(!0), d(re, null, de(X.value, (C) => (c(), d("button", {
            key: C.id,
            class: z(["kc-search-result", { link: !!C.parent_id }]),
            onClick: (ee) => ae(C)
          }, [
            r("div", dn, [
              i(be)(C) ? (c(), d("span", pn, [
                S(i(A), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(w(i(be)(C)), 1)
              ])) : O("", !0),
              r("span", fn, w(C.node_type || "passage"), 1),
              C.llm_score != null ? (c(), d("span", mn, "Relevance " + w(Math.round(C.llm_score)), 1)) : O("", !0),
              C.similarity != null ? (c(), d("span", vn, w(i(Ie)(C.similarity)), 1)) : O("", !0)
            ]),
            r("p", hn, w(i(Ae)(C.content, 360)), 1),
            C.parent_id ? (c(), d("span", _n, [
              S(i(A), {
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              }),
              E[14] || (E[14] = P(" Open document", -1))
            ])) : O("", !0)
          ], 10, un))), 128))
        ])
      ], 64)) : i(p) ? (c(), d("div", bn, [
        S(i(A), {
          icon: "tabler:search-off",
          "aria-hidden": "true"
        }),
        E[15] || (E[15] = r("div", { class: "kc-search-zero-t" }, "No matches", -1)),
        E[16] || (E[16] = r("div", { class: "kc-search-zero-s" }, "Try different terms or rephrase your question.", -1))
      ])) : (c(), d("div", gn, [
        S(i(A), {
          icon: K.value ? "tabler:message-question" : "tabler:search",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        r("div", yn, w(K.value ? "Ask your knowledge base" : "Search your knowledge base"), 1)
      ]))
    ]));
  }
}), kn = ["aria-label"], wn = { class: "kc-orig-h" }, $n = { class: "kc-orig-title" }, xn = { class: "kc-orig-title-t" }, Sn = { class: "kc-orig-b" }, Cn = ["content-type", "source-url", "filename"], Yo = /* @__PURE__ */ W({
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
  setup(e, { emit: o }) {
    const t = e, l = o, n = U(null);
    function a() {
      if (t.contained) return;
      const p = n.value;
      p && p.requestFullscreen && !document.fullscreenElement && p.requestFullscreen().catch(() => {
      });
    }
    function f() {
      document.fullscreenElement && document.exitFullscreen().catch(() => {
      });
    }
    function k(p) {
      p.key === "Escape" && l("close");
    }
    function $() {
      t.open && !document.fullscreenElement && l("close");
    }
    he(() => t.open, (p) => {
      p ? (window.addEventListener("keydown", k), at(a)) : (window.removeEventListener("keydown", k), f());
    });
    const T = U(""), m = U("");
    async function x() {
      if (T.value = "", m.value = "", !(!t.open || !t.sourceUrl))
        try {
          const { data: p } = await Z.get(t.sourceUrl);
          p?.success && typeof p.url == "string" && (T.value = p.url, m.value = typeof p.content_type == "string" ? p.content_type : "");
        } catch {
        }
    }
    return he(() => [t.open, t.sourceUrl], x, { immediate: !0 }), Ge(() => {
      t.contained || document.addEventListener("fullscreenchange", $);
    }), xe(() => {
      document.removeEventListener("fullscreenchange", $), window.removeEventListener("keydown", k), f();
    }), (p, I) => (c(), $e(je, { name: "kc-orig" }, {
      default: Ke(() => [
        e.open ? (c(), d("div", {
          key: 0,
          ref_key: "maskRef",
          ref: n,
          class: z(["kc-orig-mask", { "kc-orig-contained": e.contained }]),
          onClick: I[1] || (I[1] = Se((F) => l("close"), ["self"]))
        }, [
          r("section", {
            class: "kc-orig",
            role: "dialog",
            "aria-label": e.title
          }, [
            r("header", wn, [
              r("span", $n, [
                S(i(A), {
                  icon: "tabler:file-search",
                  "aria-hidden": "true"
                }),
                r("span", xn, w(e.title), 1)
              ]),
              S(we, {
                icon: "tabler:x",
                label: "Close",
                onClick: I[0] || (I[0] = (F) => l("close"))
              })
            ]),
            r("div", Sn, [
              T.value ? (c(), d("wc-resource-view", {
                key: T.value,
                class: "kc-orig-rv",
                "content-type": m.value || e.contentType,
                "source-url": T.value,
                filename: e.filename
              }, null, 8, Cn)) : O("", !0)
            ])
          ], 8, kn)
        ], 2)) : O("", !0)
      ]),
      _: 1
    }));
  }
}), Zo = /* @__PURE__ */ W({
  __name: "ViewOriginalButton",
  props: {
    label: {}
  },
  emits: ["open"],
  setup(e, { emit: o }) {
    const t = o;
    return (l, n) => (c(), d("button", {
      type: "button",
      class: "kx-btn kx-btn-ghost sm",
      onClick: n[0] || (n[0] = (a) => t("open"))
    }, [
      S(i(A), {
        icon: "tabler:file-search",
        "aria-hidden": "true"
      }),
      r("span", null, w(e.label || "View original"), 1)
    ]));
  }
}), En = { class: "kc-docsum" }, Tn = { class: "kc-docsum-h" }, es = /* @__PURE__ */ W({
  __name: "KbSummary",
  props: {
    text: {},
    label: { default: "Summary" },
    icon: { default: "tabler:file-description" },
    collapsible: { type: Boolean }
  },
  setup(e) {
    const o = e, t = U(!1), l = V(() => o.collapsible === !0 && o.text.length > 320);
    return (n, a) => (c(), d("section", En, [
      r("div", Tn, [
        S(i(A), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        P(" " + w(e.label), 1)
      ]),
      r("p", {
        class: z(["kc-docsum-b", { clamp: l.value && !t.value }])
      }, w(e.text), 3),
      l.value ? (c(), d("button", {
        key: 0,
        class: "kc-docsum-more",
        type: "button",
        onClick: a[0] || (a[0] = (f) => t.value = !t.value)
      }, w(t.value ? "Show less" : "Show more"), 1)) : O("", !0)
    ]));
  }
}), Mn = { class: "kx-empty kx-empty-spacious" }, An = { class: "kx-empty-title" }, In = {
  key: 0,
  class: "kx-empty-sub"
}, ts = /* @__PURE__ */ W({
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
  setup(e, { emit: o }) {
    const t = o;
    return (l, n) => (c(), d("div", Mn, [
      r("div", {
        class: z(["kx-empty-ico", e.tone === "muted" ? "muted" : "primary"])
      }, [
        S(i(A), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ], 2),
      r("div", An, w(e.title), 1),
      e.hint ? (c(), d("div", In, w(e.hint), 1)) : O("", !0),
      e.cta ? (c(), d("button", {
        key: 1,
        class: "kx-btn kx-btn-primary kx-empty-cta",
        onClick: n[0] || (n[0] = (a) => t("cta"))
      }, [
        e.ctaIcon ? (c(), $e(i(A), {
          key: 0,
          icon: e.ctaIcon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : O("", !0),
        P(" " + w(e.cta), 1)
      ])) : O("", !0)
    ]));
  }
}), Xe = /* @__PURE__ */ new Set([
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
]), Je = /* @__PURE__ */ new Set([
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
]), Ye = /* @__PURE__ */ new Set([
  "application/json",
  "application/javascript",
  "application/xml"
]), On = [
  ...Array.from(Xe),
  ...Array.from(Je)
].map((e) => `.${e}`), Un = [
  ...On,
  "text/*",
  ...Array.from(Ye),
  ...Array.from(Qe)
].join(","), Fn = "This file type is not supported for knowledge ingestion. Use text, Markdown, CSV, JSON, HTML, PDF, or Office documents.";
function Ln(e) {
  const o = String(e || "").toLowerCase().split("/").pop() || "", t = o.lastIndexOf(".");
  return t >= 0 ? o.slice(t + 1) : "";
}
function Nn(e) {
  const o = String(e.type || "").toLowerCase();
  if (o.startsWith("text/") || Qe.has(o) || Ye.has(o)) return !0;
  const t = Ln(e.name);
  return Xe.has(t) || Je.has(t);
}
const ze = ["uploading", "processing", "retrying"], Ve = ["error", "failed", "enqueue_failed"], Rn = ["pending", "uploaded", "queued", "processing"], Oe = "Upload could not be confirmed. Retry this file to continue.";
function Dn(e, o) {
  const t = U([]), l = U(!1), n = U(""), a = U("");
  let f = 0;
  const k = (s) => `${s}${++f}`, $ = /* @__PURE__ */ new Map(), T = /* @__PURE__ */ new Map(), m = [];
  let x, p = !1;
  const I = V(() => l.value || t.value.some((s) => ze.includes(s.status)));
  function F() {
    n.value = "", a.value = "";
  }
  function R() {
    $.clear();
    for (const s of T.values()) s();
    x !== void 0 && clearTimeout(x), x = void 0, p = !1;
    for (const s of m.splice(0)) clearTimeout(s);
    t.value = [];
  }
  function N() {
    t.value = t.value.filter((s) => s.status !== "done");
  }
  function L(s, u) {
    t.value = t.value.map((v) => v.key === s ? { ...v, ...u } : v);
  }
  function g(s) {
    return t.value.find((u) => u.key === s && u.targetKb === e());
  }
  function j(s) {
    return s.status === "error" && s.targetKb === e() && !s.needsFileSelection && (!!s.uuid || $.has(s.key));
  }
  function K() {
    for (const s of m.splice(0)) clearTimeout(s);
    for (const s of [2500, 8e3, 2e4]) m.push(setTimeout(() => o(!1), s));
  }
  function H() {
    const s = t.value.filter((u) => u.status === "done").length;
    n.value = s > 1 ? `Added ${s} items to the library.` : "Added to the library.";
  }
  function ce() {
    return t.value.some((s) => s.targetKb && ze.includes(s.status));
  }
  function Y() {
    !p || ce() || (p = !1, x !== void 0 && clearTimeout(x), x = void 0, o(!1), K());
  }
  function X(s, u, v = !1) {
    g(s) && (L(s, { status: "error", error: u, needsFileSelection: v }), Y());
  }
  function pe(s) {
    const u = t.value.find((v) => v.key === s);
    !u || u.status === "done" || (L(s, { status: "done", error: void 0 }), H(), p = !0, ce() && x === void 0 && (x = setTimeout(() => {
      x = void 0, o(!1);
    }, 2500)), Y());
  }
  function J(s, u) {
    t.value = [...t.value, { key: k("q"), name: s, uuid: u, status: "done" }], H(), o(!0), K();
  }
  function B(s) {
    return !!s && typeof s == "object" && !Array.isArray(s);
  }
  function se(s) {
    const u = B(s) ? s : {};
    return String(u.topic || "");
  }
  function ae(s) {
    const u = B(s) ? s : {}, v = [
      u,
      B(u.data) ? u.data : null,
      B(u.payload) ? u.payload : null,
      B(u.detail) ? u.detail : null
    ].filter(Boolean);
    for (const _ of v)
      if (typeof _.uuid == "string" && typeof _.status == "string") return _;
    return {};
  }
  function Q(s, u) {
    if (!B(s)) return u;
    const v = s.details;
    return (B(v) ? [v.details, v.message, v.error, s.error] : [v, s.error]).find((M) => typeof M == "string" && !!M.trim()) || u;
  }
  function E(s) {
    return `/api/v1/uploads/${encodeURIComponent(s)}`;
  }
  async function C(s) {
    try {
      const { data: u } = await Z.get(E(s)), v = B(u?.upload) ? u.upload : B(u) ? u : {};
      if (v.uuid !== s || typeof v.status != "string") throw new Error(Oe);
      return v;
    } catch (u) {
      if (u?.response?.status === 404) return;
      throw u;
    }
  }
  function ee(s, u, v, _ = !1) {
    if (!g(s)) return;
    $.delete(s), T.get(s)?.(), L(s, { status: "processing", error: void 0, needsFileSelection: !1 });
    const M = `upload:${u}`, D = [];
    let ie, ne = _;
    function q() {
      T.delete(s), ie?.();
      for (const G of D) clearTimeout(G);
    }
    function me(G, le = !1) {
      if (T.get(s) !== q || !g(s)) return;
      const Te = String(G.status);
      Rn.includes(Te) && (ne = !1), Ve.includes(Te) && (!ne || le) ? (q(), X(s, String(G.error || G.error_details || "File processing failed"))) : Te === "completed" && (q(), pe(s));
    }
    async function Ee(G = !1) {
      try {
        const le = await C(u);
        le && me(le, G);
      } catch {
      }
    }
    if (T.set(s, q), v && me(v), !T.has(s)) return;
    const Ne = We("@message", (G) => {
      if (se(G) !== M) return;
      const le = ae(G);
      le.uuid === u && (_ && le.status !== "completed" ? Ee() : me(le));
    });
    typeof Ne == "function" && (ie = Ne), v || Ee();
    for (const G of [1500, 5e3, 15e3]) D.push(setTimeout(() => {
      Ee(G === 15e3);
    }, G));
  }
  function Ce(s) {
    const u = s.meta || {};
    String(u.status || "") === "error" && (a.value = String(u.last_error || "Embedding failed"));
  }
  let y = null, h = 0;
  function b(s) {
    const u = ++h;
    if (y && (y(), y = null), !s) return;
    const v = yt(s, Ce);
    if (u !== h) {
      v && v();
      return;
    }
    y = v;
  }
  he(() => e(), (s) => {
    b(s);
  }, { immediate: !0 }), xe(() => {
    R(), h++, y && y();
  });
  async function te(s, u, v, _ = !1) {
    try {
      const M = await C(u);
      if (M) {
        ee(s, u, M);
        return;
      }
    } catch {
    }
    X(s, v, _);
  }
  async function Ue(s, u, v, _) {
    L(s, { status: "uploading", error: void 0 });
    try {
      const M = new FormData();
      M.append("file", v), M.append("upload_token", _);
      const { data: D } = await Z.post("/api/v1/uploads", M, {
        headers: { "Content-Type": "multipart/form-data" }
      });
      D?.success && D.uuid === u ? ee(s, u) : await te(s, u, Q(D, Oe));
    } catch (M) {
      const D = M?.response?.data, ie = M?.response?.status, ne = ie === 400, q = Q(D, M?.message || "Upload failed");
      ne && $.delete(s), await te(
        s,
        u,
        ne ? `${q}. Select this file again to start a new upload.` : q,
        ne
      ), ie === 401 && ue.handleError("auth-expired", M);
    }
  }
  async function Fe(s, u) {
    const v = $.get(s);
    if (v)
      try {
        const { data: _ } = await Z.post(`/api/v1/knowledge/${encodeURIComponent(u)}/upload-token`);
        if (!g(s)) return;
        if (!_?.success || typeof _.upload_token != "string" || !_.upload_token || typeof _.upload_id != "string" || !_.upload_id) {
          X(s, Q(_, "Could not get an upload token and file ID"));
          return;
        }
        v.token = _.upload_token, L(s, { uuid: _.upload_id }), await Ue(s, _.upload_id, v.file, _.upload_token);
      } catch (_) {
        X(s, Q(_?.response?.data, _?.message || "Could not get an upload token")), _?.response?.status === 401 && ue.handleError("auth-expired", _);
      }
  }
  async function Ze(s) {
    const u = g(s);
    if (!u?.targetKb || !j(u)) return;
    const v = u.uuid;
    if (!v) {
      L(s, { status: "uploading", error: void 0 }), await Fe(s, u.targetKb);
      return;
    }
    L(s, { status: "retrying", error: void 0 });
    try {
      const _ = await C(v);
      if (!g(s)) return;
      if (_)
        if (!Ve.includes(String(_.status)))
          ee(s, v, _);
        else {
          $.delete(s);
          const { data: M } = await Z.post(`${E(v)}/retry`);
          M?.success && M.upload_id === v ? ee(s, v, void 0, !0) : await te(s, v, M?.error || "Could not retry file processing");
        }
      else {
        const M = $.get(s);
        M?.token ? await Ue(s, v, M.file, M.token) : X(s, "Upload not found. Select this file again to start a new upload.", !0);
      }
    } catch (_) {
      await te(s, v, _?.response?.data?.error || Oe), _?.response?.status === 401 && ue.handleError("auth-expired", _);
    }
  }
  function Le(s) {
    const u = e();
    if (u) {
      F();
      for (const v of Array.from(s)) {
        if (!Nn(v)) {
          a.value = Fn;
          continue;
        }
        const _ = k("f");
        $.set(_, { file: v }), t.value = [...t.value, { key: _, name: v.name, targetKb: u, status: "uploading" }], Fe(_, u);
      }
    }
  }
  function et(s) {
    Le([s]);
  }
  async function tt(s = 100, u = 0) {
    const { data: v } = await Z.get(`/api/v1/uploads/list?limit=${s}&offset=${u}`), M = (Array.isArray(v?.uploads) ? v.uploads : []).map((D) => ({
      uuid: String(D.uuid),
      filename: String(D.filename || D.meta && D.meta.filename || D.uuid),
      mime_type: D.mime_type,
      size: D.size,
      status: D.status,
      created_at: D.created_at
    }));
    return { uploads: M, total: Number(v?.meta?.total ?? M.length) };
  }
  async function nt(s, u) {
    const v = e();
    if (!(!v || !s.length)) {
      F(), l.value = !0;
      try {
        const { data: _ } = await Z.post(`/api/v1/knowledge/${v}/ingest-upload`, {
          upload_ids: s.map((q) => q.uuid),
          ...u ? { reingest: !0 } : {}
        }, u ? { headers: { "Idempotency-Key": u } } : void 0);
        if (u && _?.reingest !== !0) {
          a.value = "Re-ingest requires an updated Knowledge service";
          return;
        }
        const M = Array.isArray(_?.results) ? _.results : [], D = (q) => s.find((me) => me.uuid === q)?.name || q;
        let ie = !1;
        for (const q of M)
          q?.success && (ie = !0, J(D(String(q.upload_id)), String(q.upload_id)));
        const ne = u ? M.find((q) => q?.success === !1) : void 0;
        (ne || !ie) && (a.value = ne?.error || _?.error || "Could not ingest the selected uploads");
      } catch (_) {
        a.value = _?.response?.data?.error || _?.message || "Ingest error", ue.handleError(_?.response?.status === 401 ? "auth-expired" : "other", _);
      } finally {
        l.value = !1;
      }
    }
  }
  async function ot(s, u, v) {
    const _ = e();
    if (!(!s.trim() || !_)) {
      F(), l.value = !0;
      try {
        const M = u.trim() ? { title: u.trim() } : void 0, { data: D } = await Z.post(`/api/v1/knowledge/${_}/ingest`, { content: s, content_type: v, metadata: M });
        D?.success ? J(u.trim() || "Pasted text") : a.value = D?.error || "Ingestion failed";
      } catch (M) {
        a.value = M?.response?.data?.error || M?.message || "Ingestion error", ue.handleError(M?.response?.status === 401 ? "auth-expired" : "other", M);
      } finally {
        l.value = !1;
      }
    }
  }
  return {
    items: t,
    busy: I,
    okMsg: V(() => n.value),
    errMsg: V(() => a.value),
    reset: F,
    clearItems: R,
    clearDone: N,
    uploadFile: et,
    uploadFiles: Le,
    canRetry: j,
    retryFile: Ze,
    listMyUploads: tt,
    ingestExistingUploads: nt,
    ingestText: ot
  };
}
const Pn = { class: "ap" }, Bn = {
  class: "ap-modes",
  role: "tablist"
}, qn = ["aria-selected", "onClick"], zn = {
  key: 0,
  class: "ap-msg err"
}, Vn = {
  key: 1,
  class: "ap-pane"
}, jn = ["accept"], Kn = {
  key: 2,
  class: "ap-pane"
}, Gn = { class: "ap-uploads-bar" }, Wn = ["disabled"], Hn = ["disabled"], Xn = {
  key: 0,
  class: "ap-uploads-state"
}, Jn = {
  key: 1,
  class: "ap-uploads-state err"
}, Qn = {
  key: 2,
  class: "ap-uploads-state"
}, Yn = {
  key: 3,
  class: "ap-uploads"
}, Zn = ["aria-pressed", "onClick"], eo = { class: "ap-upload-main" }, to = { class: "ap-upload-name" }, no = { class: "ap-upload-meta" }, oo = {
  key: 0,
  class: "mono"
}, so = { key: 1 }, ao = {
  key: 3,
  class: "ap-pane"
}, io = { class: "ap-form" }, lo = { class: "ap-grid2" }, ro = { class: "ap-field" }, co = ["placeholder"], uo = { class: "ap-field" }, po = { class: "ap-field" }, fo = { class: "ap-label-row" }, mo = {
  key: 0,
  class: "ap-count"
}, vo = ["placeholder"], ho = { class: "ap-actions" }, _o = { class: "ap-hint" }, bo = ["disabled"], go = {
  key: 4,
  class: "ap-items"
}, yo = { class: "ap-items-h" }, ko = { class: "ap-items-list" }, wo = ["title"], $o = { class: "ap-item-status" }, xo = ["aria-label", "onClick"], ns = /* @__PURE__ */ W({
  __name: "AddPanel",
  props: {
    kbId: {},
    noun: {}
  },
  emits: ["changed"],
  setup(e, { emit: o }) {
    const t = e, l = o, n = Dn(() => t.kbId, (y) => l("changed", y)), a = U("file"), f = [
      { id: "file", label: "Upload files", icon: "tabler:cloud-upload" },
      { id: "text", label: "Paste text", icon: "tabler:text-plus" },
      { id: "uploads", label: "My uploads", icon: "tabler:folder" }
    ], k = V(() => t.noun || "content");
    function $(y) {
      n.reset(), a.value = y, y === "uploads" && ce();
    }
    const T = U(null), m = U(!1);
    function x() {
      T.value?.click();
    }
    function p(y) {
      const h = y.target.files;
      h?.length && n.uploadFiles(h), T.value && (T.value.value = "");
    }
    function I(y) {
      y.preventDefault(), m.value = !1;
      const h = y.dataTransfer?.files;
      h?.length && n.uploadFiles(h);
    }
    const F = U([]), R = U(!1), N = U(""), L = U(""), g = U({}), j = U(), K = V(() => {
      const y = L.value.trim().toLowerCase();
      return y ? F.value.filter((h) => h.filename.toLowerCase().includes(y)) : F.value;
    }), H = V(() => Object.values(g.value).filter(Boolean).length);
    async function ce() {
      R.value = !0, N.value = "";
      try {
        const { uploads: y } = await n.listMyUploads(200, 0);
        F.value = y;
      } catch (y) {
        N.value = y?.message || "Could not load your uploads";
      } finally {
        R.value = !1;
      }
    }
    function Y(y) {
      g.value = { ...g.value, [y]: !g.value[y] };
    }
    async function X(y = !1) {
      const h = F.value.filter((b) => g.value[b.uuid]).map((b) => ({ uuid: b.uuid, name: b.filename }));
      if (h.length) {
        if (y) {
          const b = JSON.stringify([t.kbId, ...h.map(({ uuid: te }) => te)]);
          j.value?.selection !== b && (j.value = { selection: b, key: crypto.randomUUID() }), await n.ingestExistingUploads(h, j.value.key);
        } else
          await n.ingestExistingUploads(h);
        n.errMsg.value || (g.value = {}, j.value = void 0);
      }
    }
    function pe(y) {
      return !y || y <= 0 ? "" : y < 1024 ? `${y} B` : y < 1024 * 1024 ? `${(y / 1024).toFixed(0)} KB` : `${(y / 1024 / 1024).toFixed(1)} MB`;
    }
    const J = U(""), B = U(""), se = U("text/plain"), ae = V(() => B.value.length);
    async function Q() {
      B.value.trim() && (await n.ingestText(B.value, J.value, se.value), n.errMsg.value || (B.value = "", J.value = ""));
    }
    const E = {
      uploading: "Uploading…",
      processing: "Processing…",
      retrying: "Retrying…",
      done: "Added",
      error: "Failed"
    };
    function C(y) {
      return y === "done" ? "tabler:circle-check" : y === "error" ? "tabler:alert-circle" : "tabler:loader-2";
    }
    const ee = V(() => [
      ...n.items.value.filter((y) => y.status === "error"),
      ...n.items.value.filter((y) => y.status !== "error")
    ]), Ce = V(() => n.items.value.some((y) => y.status === "done"));
    return Ge(() => {
      a.value === "uploads" && ce();
    }), he(() => t.kbId, () => {
      n.clearItems(), n.reset();
    }), (y, h) => (c(), d("div", Pn, [
      r("div", Bn, [
        (c(), d(re, null, de(f, (b) => r("button", {
          key: b.id,
          class: z(["ap-mode", { on: a.value === b.id }]),
          role: "tab",
          "aria-selected": a.value === b.id,
          onClick: (te) => $(b.id)
        }, [
          S(i(A), {
            icon: b.icon,
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          r("span", null, w(b.label), 1)
        ], 10, qn)), 64))
      ]),
      i(n).errMsg.value ? (c(), d("div", zn, [
        S(i(A), { icon: "tabler:alert-circle" }),
        P(w(i(n).errMsg.value), 1)
      ])) : O("", !0),
      a.value === "file" ? (c(), d("section", Vn, [
        r("input", {
          ref_key: "fileInput",
          ref: T,
          type: "file",
          class: "ap-file",
          multiple: "",
          accept: i(Un),
          onChange: p
        }, null, 40, jn),
        r("button", {
          type: "button",
          class: z(["ap-drop", { over: m.value }]),
          onClick: x,
          onDragover: h[0] || (h[0] = Se((b) => m.value = !0, ["prevent"])),
          onDragleave: h[1] || (h[1] = (b) => m.value = !1),
          onDrop: I
        }, [
          S(i(A), {
            icon: "tabler:cloud-upload",
            class: "ap-drop-ico",
            "aria-hidden": "true"
          }),
          h[9] || (h[9] = r("span", { class: "ap-drop-t" }, "Drop files or click to browse", -1)),
          h[10] || (h[10] = r("span", { class: "ap-drop-s" }, "Upload several at once — PDF, Word, Excel, PowerPoint, and plain text.", -1))
        ], 34)
      ])) : a.value === "uploads" ? (c(), d("section", Kn, [
        r("div", Gn, [
          _e(r("input", {
            "onUpdate:modelValue": h[2] || (h[2] = (b) => L.value = b),
            class: "ap-input",
            type: "text",
            placeholder: "Filter your uploads…",
            autocomplete: "off"
          }, null, 512), [
            [Me, L.value]
          ]),
          r("button", {
            class: "ap-submit",
            disabled: !H.value || i(n).busy.value,
            onClick: h[3] || (h[3] = (b) => X())
          }, [
            S(i(A), {
              icon: i(n).busy.value ? "tabler:loader-2" : "tabler:plus",
              class: z(i(n).busy.value && "spin"),
              "aria-hidden": "true"
            }, null, 8, ["icon", "class"]),
            P(" " + w(H.value ? `Add ${H.value} selected` : "Add selected"), 1)
          ], 8, Wn),
          r("button", {
            class: "ap-submit",
            disabled: !H.value || i(n).busy.value,
            onClick: h[4] || (h[4] = (b) => X(!0))
          }, [
            S(i(A), {
              icon: "tabler:refresh",
              "aria-hidden": "true"
            }),
            h[11] || (h[11] = P(" Re-ingest selected ", -1))
          ], 8, Hn)
        ]),
        R.value ? (c(), d("div", Xn, [
          S(i(A), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          h[12] || (h[12] = P(" Loading your uploads…", -1))
        ])) : N.value ? (c(), d("div", Jn, [
          S(i(A), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          P(" " + w(N.value), 1)
        ])) : K.value.length ? (c(), d("ul", Yn, [
          (c(!0), d(re, null, de(K.value, (b) => (c(), d("li", {
            key: b.uuid
          }, [
            r("button", {
              type: "button",
              class: z(["ap-upload", { on: g.value[b.uuid] }]),
              "aria-pressed": !!g.value[b.uuid],
              onClick: (te) => Y(b.uuid)
            }, [
              S(i(A), {
                class: "ap-upload-check",
                icon: g.value[b.uuid] ? "tabler:square-check" : "tabler:square",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              S(i(A), {
                class: "ap-upload-ico",
                icon: "tabler:file-text",
                "aria-hidden": "true"
              }),
              r("span", eo, [
                r("span", to, w(b.filename), 1),
                r("span", no, [
                  b.mime_type ? (c(), d("span", oo, w(b.mime_type), 1)) : O("", !0),
                  pe(b.size) ? (c(), d("span", so, w(pe(b.size)), 1)) : O("", !0)
                ])
              ])
            ], 10, Zn)
          ]))), 128))
        ])) : (c(), d("div", Qn, [
          S(i(A), {
            icon: "tabler:folder-off",
            "aria-hidden": "true"
          }),
          h[13] || (h[13] = P(" No uploads found.", -1))
        ]))
      ])) : (c(), d("section", ao, [
        r("div", io, [
          r("div", lo, [
            r("div", ro, [
              h[14] || (h[14] = r("label", {
                class: "ap-label",
                for: "ap-title"
              }, [
                P("Title "),
                r("span", { class: "ap-opt" }, "optional")
              ], -1)),
              _e(r("input", {
                id: "ap-title",
                "onUpdate:modelValue": h[5] || (h[5] = (b) => J.value = b),
                class: "ap-input",
                type: "text",
                placeholder: `Give this ${k.value} a title`,
                autocomplete: "off"
              }, null, 8, co), [
                [Me, J.value]
              ])
            ]),
            r("div", uo, [
              h[16] || (h[16] = r("label", {
                class: "ap-label",
                for: "ap-format"
              }, "Format", -1)),
              _e(r("select", {
                id: "ap-format",
                "onUpdate:modelValue": h[6] || (h[6] = (b) => se.value = b),
                class: "ap-input"
              }, [...h[15] || (h[15] = [
                r("option", { value: "text/plain" }, "Plain text", -1),
                r("option", { value: "text/markdown" }, "Markdown", -1),
                r("option", { value: "text/html" }, "HTML", -1)
              ])], 512), [
                [it, se.value]
              ])
            ])
          ]),
          r("div", po, [
            r("div", fo, [
              h[17] || (h[17] = r("label", {
                class: "ap-label",
                for: "ap-content"
              }, "Content", -1)),
              ae.value ? (c(), d("span", mo, w(ae.value.toLocaleString()) + " chars", 1)) : O("", !0)
            ]),
            _e(r("textarea", {
              id: "ap-content",
              "onUpdate:modelValue": h[7] || (h[7] = (b) => B.value = b),
              class: "ap-textarea",
              rows: "12",
              placeholder: `Paste or write the ${k.value} to add to this knowledge base…`
            }, null, 8, vo), [
              [Me, B.value]
            ])
          ]),
          r("div", ho, [
            r("span", _o, [
              S(i(A), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              h[18] || (h[18] = P(" Content is chunked and embedded automatically.", -1))
            ]),
            r("button", {
              class: "ap-submit",
              disabled: !B.value.trim() || i(n).busy.value,
              onClick: Q
            }, [
              S(i(A), {
                icon: i(n).busy.value ? "tabler:loader-2" : "tabler:upload",
                class: z(i(n).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              P(" " + w(i(n).busy.value ? "Adding…" : "Add to knowledge base"), 1)
            ], 8, bo)
          ])
        ])
      ])),
      ee.value.length ? (c(), d("div", go, [
        r("div", yo, [
          h[19] || (h[19] = r("span", null, "Progress", -1)),
          Ce.value && !i(n).busy.value ? (c(), d("button", {
            key: 0,
            type: "button",
            class: "ap-items-clear",
            onClick: h[8] || (h[8] = (b) => i(n).clearDone())
          }, "Clear done")) : O("", !0)
        ]),
        r("ul", ko, [
          (c(!0), d(re, null, de(ee.value, (b) => (c(), d("li", {
            key: b.key,
            class: z(["ap-item", b.status])
          }, [
            S(i(A), {
              class: z(["ap-item-ic", !["done", "error"].includes(b.status) && "spin"]),
              icon: C(b.status),
              "aria-hidden": "true"
            }, null, 8, ["class", "icon"]),
            r("span", {
              class: "ap-item-name",
              title: b.name
            }, w(b.name), 9, wo),
            r("span", $o, w(b.error || E[b.status]), 1),
            i(n).canRetry(b) ? (c(), d("button", {
              key: 0,
              type: "button",
              class: "ap-items-clear ap-item-retry",
              "aria-label": `Retry ${b.name}`,
              onClick: (te) => i(n).retryFile(b.key)
            }, "Retry", 8, xo)) : O("", !0)
          ], 2))), 128))
        ])
      ])) : O("", !0)
    ]));
  }
});
export {
  Lo as A,
  ft as B,
  No as C,
  Ro as D,
  Io as E,
  Ae as F,
  rt as G,
  Bo as H,
  Uo as I,
  fe as N,
  we as _,
  jo as a,
  Zo as b,
  Mo as c,
  Ho as d,
  es as e,
  Go as f,
  Yo as g,
  Xo as h,
  Ao as i,
  Wo as j,
  Qo as k,
  ts as l,
  qe as m,
  To as n,
  Jo as o,
  ns as p,
  vt as q,
  qo as r,
  yt as s,
  zo as t,
  Ko as u,
  Oo as v,
  Po as w,
  Vo as x,
  Do as y,
  Fo as z
};
