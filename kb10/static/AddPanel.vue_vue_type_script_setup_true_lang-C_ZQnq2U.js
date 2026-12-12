import { defineComponent as W, openBlock as c, createElementBlock as d, createElementVNode as r, renderSlot as ke, normalizeClass as z, createVNode as $, unref as i, withKeys as st, createCommentVNode as O, Fragment as re, renderList as de, createBlock as $e, createTextVNode as P, toDisplayString as k, watch as he, onBeforeUnmount as xe, Transition as Ke, withCtx as je, withModifiers as Se, ref as U, computed as V, isRef as Re, nextTick as at, onMounted as Ge, withDirectives as be, vModelText as Me, vModelSelect as it } from "vue";
import { Icon as I } from "@iconify/vue";
import { on as We, api as Z, host as ue } from "@wippy-fe/proxy";
function He(e, s = "") {
  const t = e || {};
  return t.label || t.title || t.source_ref?.title || t.filename || t.original_filename || t.source_url || s;
}
function Eo(e) {
  const s = e.metadata;
  if (s?.status === "failed") {
    const t = oe(s.source_title) || oe(s.filename) || oe(s.original_filename) || oe(s.source_url);
    if (t) return t;
  }
  return He(e.metadata, e.id);
}
function _e(e) {
  return He(e.metadata, "");
}
function De(e) {
  return e && typeof e == "object" && !Array.isArray(e) ? e : {};
}
function oe(e) {
  return typeof e == "string" ? e.trim() : "";
}
function To(e) {
  const s = De(e.metadata), t = { ...De(s.source_ref) };
  return delete t.thread_id, delete t.thread_event_id, delete t.thread_event_seq, delete t.external_version, {
    external_id: e.external_id || s.external_id || t.external_id || e.id,
    upload_id: oe(t.upload_id) || oe(s.upload_id) || void 0,
    source_url: oe(t.source_url) || oe(t.url) || oe(s.source_url) || void 0,
    metadata: {
      title: s.title || s.filename || s.source_url,
      node_id: e.id
    },
    source_ref: Object.keys(t).length ? t : void 0
  };
}
function Ie(e, s) {
  return e ? e.length > s ? e.slice(0, s).trimEnd() + "…" : e : "";
}
const lt = /engine .*not installed|no .*engine|unavailable/i;
function Mo(e) {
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
function Ao(e) {
  if (e.node_type === "document") return fe.document;
  if (e.is_root) return fe.root;
  const s = (e.concept_type || "").toLowerCase();
  return fe[s] || fe.topic;
}
const rt = {
  subtopic_of: "subtopic",
  categorized_as: "in"
}, ye = [262, 199, 24, 142, 348, 280, 48, 173, 217, 320, 96, 15];
function ct(e) {
  return e < ye.length ? ye[e] : Math.round((ye[0] + (e - ye.length + 1) * 137.508) % 360);
}
function ge(e, s, t) {
  return `hsl(${e} ${s}% ${t}%)`;
}
const Pe = 34, Be = 88, ut = 78, dt = 38;
function Oo(e, s) {
  const t = new Map(e.map((p) => [p.id, p])), l = /* @__PURE__ */ new Map();
  for (const p of s)
    p.edge_type !== "subtopic_of" && p.edge_type !== "categorized_as" || t.has(p.from_node_id) && t.has(p.to_node_id) && l.set(p.from_node_id, p.to_node_id);
  const n = (p) => !!t.get(p)?.is_root;
  function a(p) {
    const A = /* @__PURE__ */ new Set();
    let F = p, R = 0;
    for (; !A.has(F); ) {
      A.add(F);
      const N = l.get(F);
      if (N === void 0 || n(N)) return { branch: F, depth: R };
      F = N, R++;
    }
    return { branch: F, depth: R };
  }
  const m = /* @__PURE__ */ new Map(), S = /* @__PURE__ */ new Map();
  for (const p of e) {
    if (p.is_root) continue;
    const A = a(p.id);
    m.set(p.id, A), S.set(A.branch, Math.max(S.get(A.branch) ?? 0, A.depth));
  }
  const E = [...new Set([...m.values()].map((p) => p.branch))].sort((p, A) => (t.get(p)?.label || "").localeCompare(t.get(A)?.label || "")), T = /* @__PURE__ */ new Map();
  E.forEach((p, A) => T.set(p, ct(A)));
  const f = (p, A, F) => p + (A - p) * F, w = /* @__PURE__ */ new Map();
  for (const p of e) {
    if (p.is_root) {
      w.set(p.id, { ...fe.root });
      continue;
    }
    const A = m.get(p.id);
    if (!A) {
      w.set(p.id, { ...fe.topic });
      continue;
    }
    const F = T.get(A.branch) ?? 220, R = Math.min(Math.max(S.get(A.branch) ?? 0, 1), 4), N = Math.min(1, A.depth / R);
    if (p.node_type === "document") {
      const L = Math.min(84, f(Pe, Be, N) + 6);
      w.set(p.id, { fill: ge(F, 32, L), stroke: ge(F, 32, Math.max(50, L - 14)) });
    } else {
      const L = f(Pe, Be, N), y = f(ut, dt, N);
      w.set(p.id, { fill: ge(F, y, L), stroke: ge(F, y, Math.max(28, L - 17)) });
    }
  }
  return w;
}
const pt = /* @__PURE__ */ new Set(["subtopic_of", "categorized_as"]);
function Uo(e, s) {
  const t = /* @__PURE__ */ new Map();
  for (const f of e) t.set(f.id, f);
  const l = /* @__PURE__ */ new Map(), n = /* @__PURE__ */ new Set();
  for (const f of s) {
    if (!pt.has(f.edge_type || "") || !t.has(f.from_node_id) || !t.has(f.to_node_id)) continue;
    const w = l.get(f.to_node_id) || [];
    w.push(f.from_node_id), l.set(f.to_node_id, w), n.add(f.from_node_id);
  }
  const a = (f, w) => (t.get(f)?.label || "").localeCompare(t.get(w)?.label || "");
  function m(f, w, p) {
    const A = t.get(f);
    if (!A || p.has(f)) return null;
    p.add(f);
    const F = (l.get(f) || []).slice().sort(a), R = [];
    for (const N of F) {
      const L = m(N, w + 1, p);
      L && R.push(L);
    }
    return { concept: A, children: R, depth: w };
  }
  const S = e.filter((f) => f.is_root || !n.has(f.id)).map((f) => f.id).sort(a), E = /* @__PURE__ */ new Set(), T = [];
  for (const f of S) {
    const w = m(f, 0, E);
    w && T.push(w);
  }
  for (const f of e)
    if (!E.has(f.id)) {
      const w = m(f.id, 0, E);
      w && T.push(w);
    }
  return T;
}
function Fo(e) {
  const s = /* @__PURE__ */ new Map(), t = /* @__PURE__ */ new Map(), l = (n, a) => {
    s.set(n.concept.id, n), a && t.set(n.concept.id, a);
    for (const m of n.children) l(m, n.concept.id);
  };
  for (const n of e) l(n, null);
  return { byId: s, parentOf: t };
}
function Lo(e) {
  return e ? e.children.map((t) => ({
    concept: t.concept,
    isFolder: t.children.length > 0,
    childCount: t.children.length
  })).sort((t, l) => t.isFolder !== l.isFolder ? t.isFolder ? -1 : 1 : (t.concept.label || t.concept.id).localeCompare(l.concept.label || l.concept.id)) : [];
}
function ft(e, s, t) {
  const l = [], n = /* @__PURE__ */ new Set();
  let a = e;
  for (; a && !n.has(a); ) {
    n.add(a);
    const m = s.get(a);
    if (!m) break;
    l.unshift(m.concept), a = t.get(a);
  }
  return l;
}
function No(e, s, t) {
  const l = e.trim().toLowerCase();
  if (!l) return [];
  const n = [];
  for (const a of s.values()) {
    if (!(a.concept.label || a.concept.id).toLowerCase().includes(l)) continue;
    const S = ft(a.concept.id, s, t);
    n.push({ concept: a.concept, isFolder: a.children.length > 0, path: S.slice(0, -1) });
  }
  return n.sort((a, m) => a.isFolder !== m.isFolder ? a.isFolder ? -1 : 1 : (a.concept.label || a.concept.id).localeCompare(m.concept.label || m.concept.id)).slice(0, 200);
}
function Ro(e) {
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
function Do(e) {
  return e.node_type === "document" ? "tabler:file-text" : e.is_root ? "tabler:hierarchy-2" : mt[(e.concept_type || "").toLowerCase()] || "tabler:folder";
}
function vt(e, s) {
  if (!e) return [];
  if (e.node_type === "document") return [e.id];
  const t = [], l = /* @__PURE__ */ new Set();
  for (const n of s)
    n.edge_type === "categorized_as" && n.to_node_id === e.id && !l.has(n.from_node_id) && (l.add(n.from_node_id), t.push(n.from_node_id));
  return t;
}
function Po(e, s) {
  const t = [], l = /* @__PURE__ */ new Set();
  for (const n of s)
    n.edge_type === "categorized_as" && n.from_node_id === e && !l.has(n.to_node_id) && (l.add(n.to_node_id), t.push({ id: n.to_node_id, label: n.to_label || "" }));
  return t;
}
function Bo(e, s, t) {
  if (!e) return [];
  const l = [], n = /* @__PURE__ */ new Set();
  for (const a of s) {
    if (a.edge_type !== "subtopic_of" || a.to_node_id !== e.id || n.has(a.from_node_id)) continue;
    const m = t.get(a.from_node_id);
    m && (n.add(a.from_node_id), l.push(m));
  }
  return l.sort((a, m) => (a.label || "").localeCompare(m.label || ""));
}
function qo(e, s, t) {
  if (!e) return [];
  const l = [], n = /* @__PURE__ */ new Set(), a = new Set(vt(e, s));
  for (const m of s) {
    if (m.edge_type === "subtopic_of" || m.edge_type === "categorized_as") continue;
    let S = "";
    if (m.from_node_id === e.id) S = m.to_node_id;
    else if (m.to_node_id === e.id) S = m.from_node_id;
    else continue;
    if (!S || n.has(S) || a.has(S)) continue;
    const E = t.get(S);
    E && (n.add(S), l.push({ concept: E, label: rt[m.edge_type || ""] || m.edge_type || "related" }));
  }
  return l;
}
function zo(e, s) {
  let t = 0;
  for (const l of s)
    l.edge_type === "subtopic_of" && l.to_node_id === e && t++;
  return t;
}
const ht = ["image/", "audio/", "video/"], bt = /* @__PURE__ */ new Set([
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
function Vo(e) {
  const s = (e || "").toLowerCase();
  return ht.some((t) => s.startsWith(t)) || bt.has(s);
}
function Ko(e) {
  const s = e || {}, t = s.source_ref && typeof s.source_ref == "object" ? s.source_ref : {}, l = t.upload_id || s.upload_id;
  if (typeof l == "string" && l.trim()) return l.trim();
  const n = typeof t.external_id == "string" && t.external_id || typeof s.external_id == "string" && s.external_id || "";
  return n.startsWith("upload:") ? n.slice(7) : "";
}
function ve(e) {
  return !!e && typeof e == "object" && !Array.isArray(e);
}
function _t(e, s) {
  if (!s) return null;
  const t = ve(e) ? e : {}, l = [
    t,
    ve(t.data) ? t.data : null,
    ve(t.payload) ? t.payload : null,
    ve(t.detail) ? t.detail : null
  ].filter(Boolean);
  for (const n of l) {
    if (n.event !== "component.meta.changed") continue;
    const a = String(n.component_id || ""), m = String(t.topic || n.topic || "");
    if (!(a && a !== s) && !(!a && m !== `component.${s}`))
      return {
        event: "component.meta.changed",
        component_id: a || s,
        meta: ve(n.meta) ? n.meta : {},
        deleted: Array.isArray(n.deleted) ? n.deleted.map(String) : []
      };
  }
  return null;
}
function yt(e, s) {
  if (!e) return null;
  const t = We(`component.${e}`, (l) => {
    const n = _t(l, e);
    n && s(n);
  });
  return typeof t == "function" ? t : null;
}
function jo(e) {
  if (typeof e != "object" || !e) return "";
  const { count: s, truncated: t, status: l } = e, n = l === "invalid" ? "Indexing stopped" : l === "paused" ? "Indexing paused" : l === "active" ? "Indexing" : "", a = n === "Indexing" ? "" : n;
  if (typeof s != "number" || !Number.isSafeInteger(s) || s < 0) return a;
  if (s === 0) return t === !0 ? n ? `${n} — waiting count unknown` : "Waiting count unknown" : a;
  const m = s > 100 || t === !0, S = `${Math.min(s, 100)}${m ? "+" : ""}`;
  return `${n ? `${n} — ` : ""}${S} ${s === 1 && !m ? "change" : "changes"} waiting`;
}
const gt = { class: "kx-shell" }, kt = { class: "kx-rail" }, wt = { class: "kx-main" }, Go = /* @__PURE__ */ W({
  __name: "KbShell",
  setup(e) {
    return (s, t) => (c(), d("div", gt, [
      r("aside", kt, [
        ke(s.$slots, "rail")
      ]),
      r("main", wt, [
        ke(s.$slots, "default")
      ])
    ]));
  }
}), $t = ["aria-label", "title", "disabled"], we = /* @__PURE__ */ W({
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
  setup(e, { emit: s }) {
    const t = s;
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
      $(i(I), {
        icon: e.icon,
        class: z(e.spin && "spin"),
        "aria-hidden": "true"
      }, null, 8, ["icon", "class"])
    ], 10, $t));
  }
}), xt = { class: "kx-search" }, St = ["value", "placeholder"], qe = /* @__PURE__ */ W({
  __name: "SearchField",
  props: {
    modelValue: {},
    placeholder: {}
  },
  emits: ["update:modelValue", "enter", "clear"],
  setup(e, { emit: s }) {
    const t = s;
    return (l, n) => (c(), d("div", xt, [
      $(i(I), {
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
      }, null, 40, St),
      e.modelValue ? (c(), d("button", {
        key: 0,
        class: "kx-search-clear",
        "aria-label": "Clear",
        onClick: n[2] || (n[2] = (a) => {
          t("update:modelValue", ""), t("clear");
        })
      }, [
        $(i(I), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])) : O("", !0)
    ]));
  }
}), Ct = {
  class: "tb",
  role: "tablist"
}, Et = ["aria-selected", "onClick"], Tt = {
  key: 1,
  class: "kx-count"
}, Wo = /* @__PURE__ */ W({
  __name: "KbTabs",
  props: {
    tabs: {},
    active: {}
  },
  emits: ["select"],
  setup(e, { emit: s }) {
    const t = s;
    return (l, n) => (c(), d("div", Ct, [
      (c(!0), d(re, null, de(e.tabs, (a) => (c(), d("button", {
        key: a.id,
        class: z(["tb-tab", { on: e.active === a.id }]),
        role: "tab",
        "aria-selected": e.active === a.id,
        onClick: (m) => t("select", a.id)
      }, [
        a.icon ? (c(), $e(i(I), {
          key: 0,
          icon: a.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : O("", !0),
        P(" " + k(a.label) + " ", 1),
        a.count !== void 0 ? (c(), d("span", Tt, k(a.count), 1)) : O("", !0)
      ], 10, Et))), 128))
    ]));
  }
}), Ho = /* @__PURE__ */ W({
  __name: "KbNotice",
  props: {
    tone: { default: "info" },
    icon: {}
  },
  setup(e) {
    const s = e, t = s.icon || {
      info: "tabler:info-circle",
      warn: "tabler:alert-triangle",
      error: "tabler:alert-circle",
      help: "tabler:bulb"
    }[s.tone];
    return (l, n) => (c(), d("div", {
      class: z(["kx-notice", e.tone])
    }, [
      $(i(I), {
        icon: i(t),
        "aria-hidden": "true"
      }, null, 8, ["icon"]),
      r("span", null, [
        ke(l.$slots, "default")
      ])
    ], 2));
  }
}), Mt = ["aria-label"], It = { class: "kx-drawer-h" }, At = { class: "kx-drawer-title" }, Ot = { class: "kx-drawer-b" }, Xo = /* @__PURE__ */ W({
  __name: "KbDrawer",
  props: {
    open: { type: Boolean },
    title: {},
    icon: {}
  },
  emits: ["close"],
  setup(e, { emit: s }) {
    const t = e, l = s;
    function n(a) {
      a.key === "Escape" && l("close");
    }
    return he(() => t.open, (a) => {
      a ? window.addEventListener("keydown", n) : window.removeEventListener("keydown", n);
    }), xe(() => window.removeEventListener("keydown", n)), (a, m) => (c(), $e(Ke, { name: "kx-drawer" }, {
      default: je(() => [
        e.open ? (c(), d("div", {
          key: 0,
          class: "kx-drawer-mask",
          onClick: m[1] || (m[1] = Se((S) => l("close"), ["self"]))
        }, [
          r("aside", {
            class: "kx-drawer",
            role: "dialog",
            "aria-label": e.title
          }, [
            r("div", It, [
              r("span", At, [
                $(i(I), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                P(k(e.title), 1)
              ]),
              $(we, {
                icon: "tabler:x",
                label: "Close",
                onClick: m[0] || (m[0] = (S) => l("close"))
              })
            ]),
            r("div", Ot, [
              ke(a.$slots, "default")
            ])
          ], 8, Mt)
        ])) : O("", !0)
      ]),
      _: 3
    }));
  }
});
function Ut(e) {
  const s = U(""), t = U([]), l = U(""), n = U(""), a = U(""), m = U(null), S = U(!1), E = U(""), T = U(!1);
  let f = null;
  function w() {
    f && (clearTimeout(f), f = null), s.value = "", t.value = [], l.value = "", n.value = "", a.value = "", m.value = null, T.value = !1, E.value = "";
  }
  async function p(R = 20) {
    const N = e(), L = s.value.trim();
    if (!L || !N) {
      t.value = [], T.value = !1;
      return;
    }
    S.value = !0, E.value = "", m.value = null, n.value = "", a.value = "", T.value = !0;
    try {
      const { data: y } = await Z.get(`/api/v1/kb10/${N}/search?q=${encodeURIComponent(L)}&limit=${R}`);
      if (y?.success) {
        t.value = y.results || [], l.value = "", m.value = y.retrieval?.analysis?.status === "unavailable" ? y.retrieval.analysis : null;
        const K = y.retrieval?.rerank;
        K?.status === "degraded" && (a.value = K.reason === "length" ? "Reranking reached the model output limit. Showing retrieval order." : "Reranking could not complete. Showing retrieval order.");
      } else E.value = y?.error || "search failed";
    } catch (y) {
      E.value = y?.response?.data?.error || y?.message || "search error", ue.handleError(y?.response?.status === 401 ? "auth-expired" : "other", y);
    } finally {
      S.value = !1;
    }
  }
  async function A(R = 8) {
    const N = e(), L = s.value.trim();
    if (!L || !N) {
      t.value = [], l.value = "", T.value = !1;
      return;
    }
    S.value = !0, E.value = "", m.value = null, l.value = "", n.value = "", a.value = "", T.value = !0;
    try {
      const { data: y } = await Z.post(`/api/v1/knowledge/${N}/ask`, { query: L, limit: R });
      y?.success ? (t.value = y.results || [], y.mode === "query" ? n.value = y.answer : l.value = String(y.answer || "")) : E.value = y?.error || "ask failed";
    } catch (y) {
      const K = y?.response?.data;
      E.value = K?.error || y?.message || "ask error", ue.handleError(y?.response?.status === 401 ? "auth-expired" : "other", y);
    } finally {
      S.value = !1;
    }
  }
  function F(R = 300) {
    if (f && clearTimeout(f), !s.value.trim()) {
      t.value = [], T.value = !1;
      return;
    }
    f = setTimeout(() => p(), R);
  }
  return xe(() => {
    f && clearTimeout(f);
  }), { query: s, results: t, answer: l, queryNotice: n, rerankNotice: a, analysisUnavailable: m, loading: S, error: E, performed: T, run: p, ask: A, runDebounced: F, clear: w };
}
function Ae(e) {
  return e == null ? "" : `${Math.round(e * 100)}%`;
}
const Ft = {
  key: 0,
  class: "kc-search-pop"
}, Lt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Nt = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, Rt = {
  key: 2,
  class: "kc-search-state err"
}, Dt = {
  key: 3,
  class: "kc-search-hits"
}, Pt = ["onMousedown"], Bt = { class: "kc-search-hit-h" }, qt = {
  key: 0,
  class: "kc-search-r-doc"
}, zt = { class: "kc-search-hit-kind" }, Vt = {
  key: 1,
  class: "kc-search-hit-score"
}, Kt = { class: "kc-search-hit-body" }, jt = {
  key: 4,
  class: "kc-search-state"
}, Gt = {
  key: 5,
  class: "kc-search-state"
}, Wt = {
  key: 1,
  class: "kc-search-panel"
}, Ht = { class: "kc-search-bar" }, Xt = {
  key: 0,
  class: "kc-search-modes"
}, Jt = { class: "kc-search-field" }, Qt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Yt = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, Zt = {
  key: 2,
  class: "kc-search-state",
  role: "status"
}, en = {
  key: 3,
  class: "kc-search-err"
}, tn = {
  key: 4,
  class: "kc-search-skel"
}, nn = {
  key: 0,
  class: "kc-ans"
}, on = { class: "kc-ans-h" }, sn = { class: "kc-ans-body" }, an = {
  key: 0,
  class: "kc-ans-sim"
}, ln = { class: "kc-search-results" }, rn = {
  key: 0,
  class: "kc-search-results-h"
}, cn = ["onClick"], un = { class: "kc-search-r-h" }, dn = {
  key: 0,
  class: "kc-search-r-doc"
}, pn = { class: "kc-search-hit-kind" }, fn = {
  key: 1,
  class: "kc-search-r-llm"
}, mn = {
  key: 2,
  class: "kc-search-hit-score"
}, vn = { class: "kc-search-r-body" }, hn = {
  key: 0,
  class: "kc-search-r-open"
}, bn = {
  key: 6,
  class: "kc-search-zero"
}, _n = {
  key: 7,
  class: "kc-search-zero"
}, yn = { class: "kc-search-zero-t" }, Jo = /* @__PURE__ */ W({
  __name: "KbSearch",
  props: {
    kbId: {},
    layout: { default: "panel" },
    ask: { type: Boolean },
    placeholder: {}
  },
  emits: ["open", "close"],
  setup(e, { emit: s }) {
    const t = e, l = s, { query: n, results: a, answer: m, queryNotice: S, rerankNotice: E, analysisUnavailable: T, loading: f, error: w, performed: p, run: A, ask: F, runDebounced: R, clear: N } = Ut(() => t.kbId), L = U("search"), y = U(!1), K = U(""), j = V(() => t.layout === "panel" && t.ask && L.value === "ask"), H = V(() => j.value && !S.value), ce = V(() => f.value ? "tabler:hourglass" : j.value ? "tabler:sparkles" : "tabler:arrow-right"), Y = V(() => a.value[0]), X = V(() => H.value ? a.value.slice(1) : a.value), pe = V(() => t.layout === "rail" && y.value && n.value.trim() !== "" && (f.value || p.value || !!w.value));
    function J() {
      n.value.trim() && (K.value = n.value.trim(), j.value ? F(8) : A(20));
    }
    function B() {
      t.layout === "rail" && R(300);
    }
    function se(Q) {
      L.value = Q, p.value && n.value.trim() && J();
    }
    function ae(Q) {
      l("open", Q), t.layout === "rail" && (N(), y.value = !1);
    }
    return (Q, C) => e.layout === "rail" ? (c(), d("div", {
      key: 0,
      class: "kc-search-rail",
      onFocusin: C[2] || (C[2] = (x) => y.value = !0),
      onFocusout: C[3] || (C[3] = (x) => y.value = !1)
    }, [
      $(qe, {
        modelValue: i(n),
        "onUpdate:modelValue": [
          C[0] || (C[0] = (x) => Re(n) ? n.value = x : null),
          B
        ],
        placeholder: e.placeholder || "Search…",
        onEnter: C[1] || (C[1] = (x) => i(A)(20)),
        onClear: i(N)
      }, null, 8, ["modelValue", "placeholder", "onClear"]),
      pe.value ? (c(), d("div", Ft, [
        i(T) ? (c(), d("p", Lt, "Showing direct matches. No model is assigned to " + k(i(T).model) + ".", 1)) : O("", !0),
        i(E) ? (c(), d("p", Nt, k(i(E)), 1)) : O("", !0),
        i(w) ? (c(), d("div", Rt, [
          $(i(I), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          r("span", null, k(i(w)), 1)
        ])) : i(a).length ? (c(), d("div", Dt, [
          (c(!0), d(re, null, de(i(a), (x) => (c(), d("button", {
            key: x.id,
            class: "kc-search-hit",
            onMousedown: Se((ee) => ae(x), ["prevent"])
          }, [
            r("span", Bt, [
              i(_e)(x) ? (c(), d("span", qt, [
                $(i(I), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(k(i(_e)(x)), 1)
              ])) : O("", !0),
              r("span", zt, k(x.node_type || "result"), 1),
              x.similarity != null ? (c(), d("span", Vt, k(i(Ae)(x.similarity)), 1)) : O("", !0)
            ]),
            r("span", Kt, k(i(Ie)(x.content, 160)), 1)
          ], 40, Pt))), 128))
        ])) : i(p) && !i(f) ? (c(), d("div", jt, [
          $(i(I), {
            icon: "tabler:search-off",
            "aria-hidden": "true"
          }),
          C[9] || (C[9] = r("span", null, "No passages matched.", -1))
        ])) : i(f) ? (c(), d("div", Gt, [
          $(i(I), {
            icon: "tabler:hourglass",
            class: "kc-search-busy-ico",
            "aria-hidden": "true"
          }),
          C[10] || (C[10] = r("span", null, "Searching…", -1))
        ])) : O("", !0)
      ])) : O("", !0)
    ], 32)) : (c(), d("div", Wt, [
      r("div", Ht, [
        e.ask ? (c(), d("div", Xt, [
          r("button", {
            class: z(["kc-search-mode", { on: L.value === "search" }]),
            onClick: C[4] || (C[4] = (x) => se("search"))
          }, [
            $(i(I), {
              icon: "tabler:search",
              "aria-hidden": "true"
            }),
            C[11] || (C[11] = P(" Search ", -1))
          ], 2),
          r("button", {
            class: z(["kc-search-mode", { on: L.value === "ask" }]),
            onClick: C[5] || (C[5] = (x) => se("ask"))
          }, [
            $(i(I), {
              icon: "tabler:message-question",
              "aria-hidden": "true"
            }),
            C[12] || (C[12] = P(" Ask ", -1))
          ], 2)
        ])) : O("", !0),
        r("div", Jt, [
          $(qe, {
            modelValue: i(n),
            "onUpdate:modelValue": C[6] || (C[6] = (x) => Re(n) ? n.value = x : null),
            placeholder: j.value ? "Ask this knowledge base a question…" : "Search every indexed passage…",
            onEnter: J
          }, null, 8, ["modelValue", "placeholder"])
        ]),
        $(we, {
          icon: ce.value,
          label: j.value ? "Ask" : "Search",
          variant: "bordered",
          active: i(f),
          disabled: !i(n).trim() || i(f),
          onClick: J
        }, null, 8, ["icon", "label", "active", "disabled"]),
        $(we, {
          icon: "tabler:x",
          label: "Close search",
          onClick: C[7] || (C[7] = (x) => l("close"))
        })
      ]),
      i(T) ? (c(), d("p", Qt, "Showing direct matches. No model is assigned to " + k(i(T).model) + ".", 1)) : O("", !0),
      i(E) ? (c(), d("p", Yt, k(i(E)), 1)) : O("", !0),
      i(S) ? (c(), d("p", Zt, k(i(S)), 1)) : O("", !0),
      i(w) ? (c(), d("div", en, [
        $(i(I), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        r("span", null, k(i(w)), 1)
      ])) : i(f) ? (c(), d("div", tn, [
        (c(), d(re, null, de(3, (x) => r("div", {
          key: x,
          class: "kc-search-skel-row"
        })), 64))
      ])) : i(a).length ? (c(), d(re, { key: 5 }, [
        H.value ? (c(), d("div", nn, [
          r("div", on, [
            $(i(I), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            P(" " + k(i(m) ? "Answer" : "Best match") + ' for "' + k(K.value) + '"', 1)
          ]),
          r("p", sn, k(i(m) || i(Ie)(Y.value?.content, 700)), 1),
          Y.value?.parent_id ? (c(), d("button", {
            key: 0,
            class: "kc-ans-src",
            onClick: C[8] || (C[8] = (x) => ae(Y.value))
          }, [
            $(i(I), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            C[13] || (C[13] = P(" Open source document ", -1)),
            Y.value?.similarity != null ? (c(), d("span", an, k(i(Ae)(Y.value?.similarity)), 1)) : O("", !0)
          ])) : O("", !0)
        ])) : O("", !0),
        r("div", ln, [
          H.value && X.value.length ? (c(), d("div", rn, "Sources")) : O("", !0),
          (c(!0), d(re, null, de(X.value, (x) => (c(), d("button", {
            key: x.id,
            class: z(["kc-search-result", { link: !!x.parent_id }]),
            onClick: (ee) => ae(x)
          }, [
            r("div", un, [
              i(_e)(x) ? (c(), d("span", dn, [
                $(i(I), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(k(i(_e)(x)), 1)
              ])) : O("", !0),
              r("span", pn, k(x.node_type || "passage"), 1),
              x.llm_score != null ? (c(), d("span", fn, "Relevance " + k(Math.round(x.llm_score)), 1)) : O("", !0),
              x.similarity != null ? (c(), d("span", mn, k(i(Ae)(x.similarity)), 1)) : O("", !0)
            ]),
            r("p", vn, k(i(Ie)(x.content, 360)), 1),
            x.parent_id ? (c(), d("span", hn, [
              $(i(I), {
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              }),
              C[14] || (C[14] = P(" Open document", -1))
            ])) : O("", !0)
          ], 10, cn))), 128))
        ])
      ], 64)) : i(p) ? (c(), d("div", bn, [
        $(i(I), {
          icon: "tabler:search-off",
          "aria-hidden": "true"
        }),
        C[15] || (C[15] = r("div", { class: "kc-search-zero-t" }, "No matches", -1)),
        C[16] || (C[16] = r("div", { class: "kc-search-zero-s" }, "Try different terms or rephrase your question.", -1))
      ])) : (c(), d("div", _n, [
        $(i(I), {
          icon: j.value ? "tabler:message-question" : "tabler:search",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        r("div", yn, k(j.value ? "Ask your knowledge base" : "Search your knowledge base"), 1)
      ]))
    ]));
  }
}), gn = ["aria-label"], kn = { class: "kc-orig-h" }, wn = { class: "kc-orig-title" }, $n = { class: "kc-orig-title-t" }, xn = { class: "kc-orig-b" }, Sn = ["content-type", "source-url", "filename"], Qo = /* @__PURE__ */ W({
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
  setup(e, { emit: s }) {
    const t = e, l = s, n = U(null);
    function a() {
      if (t.contained) return;
      const p = n.value;
      p && p.requestFullscreen && !document.fullscreenElement && p.requestFullscreen().catch(() => {
      });
    }
    function m() {
      document.fullscreenElement && document.exitFullscreen().catch(() => {
      });
    }
    function S(p) {
      p.key === "Escape" && l("close");
    }
    function E() {
      t.open && !document.fullscreenElement && l("close");
    }
    he(() => t.open, (p) => {
      p ? (window.addEventListener("keydown", S), at(a)) : (window.removeEventListener("keydown", S), m());
    });
    const T = U(""), f = U("");
    async function w() {
      if (T.value = "", f.value = "", !(!t.open || !t.sourceUrl))
        try {
          const { data: p } = await Z.get(t.sourceUrl);
          p?.success && typeof p.url == "string" && (T.value = p.url, f.value = typeof p.content_type == "string" ? p.content_type : "");
        } catch {
        }
    }
    return he(() => [t.open, t.sourceUrl], w, { immediate: !0 }), Ge(() => {
      t.contained || document.addEventListener("fullscreenchange", E);
    }), xe(() => {
      document.removeEventListener("fullscreenchange", E), window.removeEventListener("keydown", S), m();
    }), (p, A) => (c(), $e(Ke, { name: "kc-orig" }, {
      default: je(() => [
        e.open ? (c(), d("div", {
          key: 0,
          ref_key: "maskRef",
          ref: n,
          class: z(["kc-orig-mask", { "kc-orig-contained": e.contained }]),
          onClick: A[1] || (A[1] = Se((F) => l("close"), ["self"]))
        }, [
          r("section", {
            class: "kc-orig",
            role: "dialog",
            "aria-label": e.title
          }, [
            r("header", kn, [
              r("span", wn, [
                $(i(I), {
                  icon: "tabler:file-search",
                  "aria-hidden": "true"
                }),
                r("span", $n, k(e.title), 1)
              ]),
              $(we, {
                icon: "tabler:x",
                label: "Close",
                onClick: A[0] || (A[0] = (F) => l("close"))
              })
            ]),
            r("div", xn, [
              T.value ? (c(), d("wc-resource-view", {
                key: T.value,
                class: "kc-orig-rv",
                "content-type": f.value || e.contentType,
                "source-url": T.value,
                filename: e.filename
              }, null, 8, Sn)) : O("", !0)
            ])
          ], 8, gn)
        ], 2)) : O("", !0)
      ]),
      _: 1
    }));
  }
}), Yo = /* @__PURE__ */ W({
  __name: "ViewOriginalButton",
  props: {
    label: {}
  },
  emits: ["open"],
  setup(e, { emit: s }) {
    const t = s;
    return (l, n) => (c(), d("button", {
      type: "button",
      class: "kx-btn kx-btn-ghost sm",
      onClick: n[0] || (n[0] = (a) => t("open"))
    }, [
      $(i(I), {
        icon: "tabler:file-search",
        "aria-hidden": "true"
      }),
      r("span", null, k(e.label || "View original"), 1)
    ]));
  }
}), Cn = { class: "kc-docsum" }, En = { class: "kc-docsum-h" }, Zo = /* @__PURE__ */ W({
  __name: "KbSummary",
  props: {
    text: {},
    label: { default: "Summary" },
    icon: { default: "tabler:file-description" },
    collapsible: { type: Boolean }
  },
  setup(e) {
    const s = e, t = U(!1), l = V(() => s.collapsible === !0 && s.text.length > 320);
    return (n, a) => (c(), d("section", Cn, [
      r("div", En, [
        $(i(I), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        P(" " + k(e.label), 1)
      ]),
      r("p", {
        class: z(["kc-docsum-b", { clamp: l.value && !t.value }])
      }, k(e.text), 3),
      l.value ? (c(), d("button", {
        key: 0,
        class: "kc-docsum-more",
        type: "button",
        onClick: a[0] || (a[0] = (m) => t.value = !t.value)
      }, k(t.value ? "Show less" : "Show more"), 1)) : O("", !0)
    ]));
  }
}), Tn = { class: "kx-empty kx-empty-spacious" }, Mn = { class: "kx-empty-title" }, In = {
  key: 0,
  class: "kx-empty-sub"
}, es = /* @__PURE__ */ W({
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
  setup(e, { emit: s }) {
    const t = s;
    return (l, n) => (c(), d("div", Tn, [
      r("div", {
        class: z(["kx-empty-ico", e.tone === "muted" ? "muted" : "primary"])
      }, [
        $(i(I), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ], 2),
      r("div", Mn, k(e.title), 1),
      e.hint ? (c(), d("div", In, k(e.hint), 1)) : O("", !0),
      e.cta ? (c(), d("button", {
        key: 1,
        class: "kx-btn kx-btn-primary kx-empty-cta",
        onClick: n[0] || (n[0] = (a) => t("cta"))
      }, [
        e.ctaIcon ? (c(), $e(i(I), {
          key: 0,
          icon: e.ctaIcon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : O("", !0),
        P(" " + k(e.cta), 1)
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
]), An = [
  ...Array.from(Xe),
  ...Array.from(Je)
].map((e) => `.${e}`), On = [
  ...An,
  "text/*",
  ...Array.from(Ye),
  ...Array.from(Qe)
].join(","), Un = "This file type is not supported for knowledge ingestion. Use text, Markdown, CSV, JSON, HTML, PDF, or Office documents.";
function Fn(e) {
  const s = String(e || "").toLowerCase().split("/").pop() || "", t = s.lastIndexOf(".");
  return t >= 0 ? s.slice(t + 1) : "";
}
function Ln(e) {
  const s = String(e.type || "").toLowerCase();
  if (s.startsWith("text/") || Qe.has(s) || Ye.has(s)) return !0;
  const t = Fn(e.name);
  return Xe.has(t) || Je.has(t);
}
const ze = ["uploading", "processing", "retrying"], Ve = ["error", "failed", "enqueue_failed"], Nn = ["pending", "uploaded", "queued", "processing"], Oe = "Upload could not be confirmed. Retry this file to continue.";
function Rn(e, s) {
  const t = U([]), l = U(!1), n = U(""), a = U("");
  let m = 0;
  const S = (o) => `${o}${++m}`, E = /* @__PURE__ */ new Map(), T = /* @__PURE__ */ new Map(), f = [];
  let w, p = !1;
  const A = V(() => l.value || t.value.some((o) => ze.includes(o.status)));
  function F() {
    n.value = "", a.value = "";
  }
  function R() {
    E.clear();
    for (const o of T.values()) o();
    w !== void 0 && clearTimeout(w), w = void 0, p = !1;
    for (const o of f.splice(0)) clearTimeout(o);
    t.value = [];
  }
  function N() {
    t.value = t.value.filter((o) => o.status !== "done");
  }
  function L(o, u) {
    t.value = t.value.map((v) => v.key === o ? { ...v, ...u } : v);
  }
  function y(o) {
    return t.value.find((u) => u.key === o && u.targetKb === e());
  }
  function K(o) {
    return o.status === "error" && o.targetKb === e() && !o.needsFileSelection && (!!o.uuid || E.has(o.key));
  }
  function j() {
    for (const o of f.splice(0)) clearTimeout(o);
    for (const o of [2500, 8e3, 2e4]) f.push(setTimeout(() => s(!1), o));
  }
  function H() {
    const o = t.value.filter((u) => u.status === "done").length;
    n.value = o > 1 ? `Added ${o} items to the library.` : "Added to the library.";
  }
  function ce() {
    return t.value.some((o) => o.targetKb && ze.includes(o.status));
  }
  function Y() {
    !p || ce() || (p = !1, w !== void 0 && clearTimeout(w), w = void 0, s(!1), j());
  }
  function X(o, u, v = !1) {
    y(o) && (L(o, { status: "error", error: u, needsFileSelection: v }), Y());
  }
  function pe(o) {
    const u = t.value.find((v) => v.key === o);
    !u || u.status === "done" || (L(o, { status: "done", error: void 0 }), H(), p = !0, ce() && w === void 0 && (w = setTimeout(() => {
      w = void 0, s(!1);
    }, 2500)), Y());
  }
  function J(o, u) {
    t.value = [...t.value, { key: S("q"), name: o, uuid: u, status: "done" }], H(), s(!0), j();
  }
  function B(o) {
    return !!o && typeof o == "object" && !Array.isArray(o);
  }
  function se(o) {
    const u = B(o) ? o : {};
    return String(u.topic || "");
  }
  function ae(o) {
    const u = B(o) ? o : {}, v = [
      u,
      B(u.data) ? u.data : null,
      B(u.payload) ? u.payload : null,
      B(u.detail) ? u.detail : null
    ].filter(Boolean);
    for (const b of v)
      if (typeof b.uuid == "string" && typeof b.status == "string") return b;
    return {};
  }
  function Q(o, u) {
    if (!B(o)) return u;
    const v = o.details;
    return (B(v) ? [v.details, v.message, v.error, o.error] : [v, o.error]).find((M) => typeof M == "string" && !!M.trim()) || u;
  }
  function C(o) {
    return `/api/v1/uploads/${encodeURIComponent(o)}`;
  }
  async function x(o) {
    try {
      const { data: u } = await Z.get(C(o)), v = B(u?.upload) ? u.upload : B(u) ? u : {};
      if (v.uuid !== o || typeof v.status != "string") throw new Error(Oe);
      return v;
    } catch (u) {
      if (u?.response?.status === 404) return;
      throw u;
    }
  }
  function ee(o, u, v, b = !1) {
    if (!y(o)) return;
    E.delete(o), T.get(o)?.(), L(o, { status: "processing", error: void 0, needsFileSelection: !1 });
    const M = `upload:${u}`, D = [];
    let ie, ne = b;
    function q() {
      T.delete(o), ie?.();
      for (const G of D) clearTimeout(G);
    }
    function me(G, le = !1) {
      if (T.get(o) !== q || !y(o)) return;
      const Te = String(G.status);
      Nn.includes(Te) && (ne = !1), Ve.includes(Te) && (!ne || le) ? (q(), X(o, String(G.error || G.error_details || "File processing failed"))) : Te === "completed" && (q(), pe(o));
    }
    async function Ee(G = !1) {
      try {
        const le = await x(u);
        le && me(le, G);
      } catch {
      }
    }
    if (T.set(o, q), v && me(v), !T.has(o)) return;
    const Ne = We("@message", (G) => {
      if (se(G) !== M) return;
      const le = ae(G);
      le.uuid === u && (b && le.status !== "completed" ? Ee() : me(le));
    });
    typeof Ne == "function" && (ie = Ne), v || Ee();
    for (const G of [1500, 5e3, 15e3]) D.push(setTimeout(() => {
      Ee(G === 15e3);
    }, G));
  }
  function Ce(o) {
    const u = o.meta || {};
    String(u.status || "") === "error" && (a.value = String(u.last_error || "Embedding failed"));
  }
  let g = null, h = 0;
  function _(o) {
    const u = ++h;
    if (g && (g(), g = null), !o) return;
    const v = yt(o, Ce);
    if (u !== h) {
      v && v();
      return;
    }
    g = v;
  }
  he(() => e(), (o) => {
    _(o);
  }, { immediate: !0 }), xe(() => {
    R(), h++, g && g();
  });
  async function te(o, u, v, b = !1) {
    try {
      const M = await x(u);
      if (M) {
        ee(o, u, M);
        return;
      }
    } catch {
    }
    X(o, v, b);
  }
  async function Ue(o, u, v, b) {
    L(o, { status: "uploading", error: void 0 });
    try {
      const M = new FormData();
      M.append("file", v), M.append("upload_token", b);
      const { data: D } = await Z.post("/api/v1/uploads", M, {
        headers: { "Content-Type": "multipart/form-data" }
      });
      D?.success && D.uuid === u ? ee(o, u) : await te(o, u, Q(D, Oe));
    } catch (M) {
      const D = M?.response?.data, ie = M?.response?.status, ne = ie === 400, q = Q(D, M?.message || "Upload failed");
      ne && E.delete(o), await te(
        o,
        u,
        ne ? `${q}. Select this file again to start a new upload.` : q,
        ne
      ), ie === 401 && ue.handleError("auth-expired", M);
    }
  }
  async function Fe(o, u) {
    const v = E.get(o);
    if (v)
      try {
        const { data: b } = await Z.post(`/api/v1/knowledge/${encodeURIComponent(u)}/upload-token`);
        if (!y(o)) return;
        if (!b?.success || typeof b.upload_token != "string" || !b.upload_token || typeof b.upload_id != "string" || !b.upload_id) {
          X(o, Q(b, "Could not get an upload token and file ID"));
          return;
        }
        v.token = b.upload_token, L(o, { uuid: b.upload_id }), await Ue(o, b.upload_id, v.file, b.upload_token);
      } catch (b) {
        X(o, Q(b?.response?.data, b?.message || "Could not get an upload token")), b?.response?.status === 401 && ue.handleError("auth-expired", b);
      }
  }
  async function Ze(o) {
    const u = y(o);
    if (!u?.targetKb || !K(u)) return;
    const v = u.uuid;
    if (!v) {
      L(o, { status: "uploading", error: void 0 }), await Fe(o, u.targetKb);
      return;
    }
    L(o, { status: "retrying", error: void 0 });
    try {
      const b = await x(v);
      if (!y(o)) return;
      if (b)
        if (!Ve.includes(String(b.status)))
          ee(o, v, b);
        else {
          E.delete(o);
          const { data: M } = await Z.post(`${C(v)}/retry`);
          M?.success && M.upload_id === v ? ee(o, v, void 0, !0) : await te(o, v, M?.error || "Could not retry file processing");
        }
      else {
        const M = E.get(o);
        M?.token ? await Ue(o, v, M.file, M.token) : X(o, "Upload not found. Select this file again to start a new upload.", !0);
      }
    } catch (b) {
      await te(o, v, b?.response?.data?.error || Oe), b?.response?.status === 401 && ue.handleError("auth-expired", b);
    }
  }
  function Le(o) {
    const u = e();
    if (u) {
      F();
      for (const v of Array.from(o)) {
        if (!Ln(v)) {
          a.value = Un;
          continue;
        }
        const b = S("f");
        E.set(b, { file: v }), t.value = [...t.value, { key: b, name: v.name, targetKb: u, status: "uploading" }], Fe(b, u);
      }
    }
  }
  function et(o) {
    Le([o]);
  }
  async function tt(o = 100, u = 0) {
    const { data: v } = await Z.get(`/api/v1/uploads/list?limit=${o}&offset=${u}`), M = (Array.isArray(v?.uploads) ? v.uploads : []).map((D) => ({
      uuid: String(D.uuid),
      filename: String(D.filename || D.meta && D.meta.filename || D.uuid),
      mime_type: D.mime_type,
      size: D.size,
      status: D.status,
      created_at: D.created_at
    }));
    return { uploads: M, total: Number(v?.meta?.total ?? M.length) };
  }
  async function nt(o, u) {
    const v = e();
    if (!(!v || !o.length)) {
      F(), l.value = !0;
      try {
        const { data: b } = await Z.post(`/api/v1/knowledge/${v}/ingest-upload`, {
          upload_ids: o.map((q) => q.uuid),
          ...u ? { reingest: !0 } : {}
        }, u ? { headers: { "Idempotency-Key": u } } : void 0);
        if (u && b?.reingest !== !0) {
          a.value = "Re-ingest requires an updated Knowledge service";
          return;
        }
        const M = Array.isArray(b?.results) ? b.results : [], D = (q) => o.find((me) => me.uuid === q)?.name || q;
        let ie = !1;
        for (const q of M)
          q?.success && (ie = !0, J(D(String(q.upload_id)), String(q.upload_id)));
        const ne = u ? M.find((q) => q?.success === !1) : void 0;
        (ne || !ie) && (a.value = ne?.error || b?.error || "Could not ingest the selected uploads");
      } catch (b) {
        a.value = b?.response?.data?.error || b?.message || "Ingest error", ue.handleError(b?.response?.status === 401 ? "auth-expired" : "other", b);
      } finally {
        l.value = !1;
      }
    }
  }
  async function ot(o, u, v) {
    const b = e();
    if (!(!o.trim() || !b)) {
      F(), l.value = !0;
      try {
        const M = u.trim() ? { title: u.trim() } : void 0, { data: D } = await Z.post(`/api/v1/knowledge/${b}/ingest`, { content: o, content_type: v, metadata: M });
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
    busy: A,
    okMsg: V(() => n.value),
    errMsg: V(() => a.value),
    reset: F,
    clearItems: R,
    clearDone: N,
    uploadFile: et,
    uploadFiles: Le,
    canRetry: K,
    retryFile: Ze,
    listMyUploads: tt,
    ingestExistingUploads: nt,
    ingestText: ot
  };
}
const Dn = { class: "ap" }, Pn = {
  class: "ap-modes",
  role: "tablist"
}, Bn = ["aria-selected", "onClick"], qn = {
  key: 0,
  class: "ap-msg err"
}, zn = {
  key: 1,
  class: "ap-pane"
}, Vn = ["accept"], Kn = {
  key: 2,
  class: "ap-pane"
}, jn = { class: "ap-uploads-bar" }, Gn = ["disabled"], Wn = ["disabled"], Hn = {
  key: 0,
  class: "ap-uploads-state"
}, Xn = {
  key: 1,
  class: "ap-uploads-state err"
}, Jn = {
  key: 2,
  class: "ap-uploads-state"
}, Qn = {
  key: 3,
  class: "ap-uploads"
}, Yn = ["aria-pressed", "onClick"], Zn = { class: "ap-upload-main" }, eo = { class: "ap-upload-name" }, to = { class: "ap-upload-meta" }, no = {
  key: 0,
  class: "mono"
}, oo = { key: 1 }, so = {
  key: 3,
  class: "ap-pane"
}, ao = { class: "ap-form" }, io = { class: "ap-grid2" }, lo = { class: "ap-field" }, ro = ["placeholder"], co = { class: "ap-field" }, uo = { class: "ap-field" }, po = { class: "ap-label-row" }, fo = {
  key: 0,
  class: "ap-count"
}, mo = ["placeholder"], vo = { class: "ap-actions" }, ho = { class: "ap-hint" }, bo = ["disabled"], _o = {
  key: 4,
  class: "ap-items"
}, yo = { class: "ap-items-h" }, go = { class: "ap-items-list" }, ko = ["title"], wo = { class: "ap-item-status" }, $o = ["aria-label", "onClick"], ts = /* @__PURE__ */ W({
  __name: "AddPanel",
  props: {
    kbId: {},
    noun: {}
  },
  emits: ["changed"],
  setup(e, { emit: s }) {
    const t = e, l = s, n = Rn(() => t.kbId, (g) => l("changed", g)), a = U("file"), m = [
      { id: "file", label: "Upload files", icon: "tabler:cloud-upload" },
      { id: "text", label: "Paste text", icon: "tabler:text-plus" },
      { id: "uploads", label: "My uploads", icon: "tabler:folder" }
    ], S = V(() => t.noun || "content");
    function E(g) {
      n.reset(), a.value = g, g === "uploads" && ce();
    }
    const T = U(null), f = U(!1);
    function w() {
      T.value?.click();
    }
    function p(g) {
      const h = g.target.files;
      h?.length && n.uploadFiles(h), T.value && (T.value.value = "");
    }
    function A(g) {
      g.preventDefault(), f.value = !1;
      const h = g.dataTransfer?.files;
      h?.length && n.uploadFiles(h);
    }
    const F = U([]), R = U(!1), N = U(""), L = U(""), y = U({}), K = U(), j = V(() => {
      const g = L.value.trim().toLowerCase();
      return g ? F.value.filter((h) => h.filename.toLowerCase().includes(g)) : F.value;
    }), H = V(() => Object.values(y.value).filter(Boolean).length);
    async function ce() {
      R.value = !0, N.value = "";
      try {
        const { uploads: g } = await n.listMyUploads(200, 0);
        F.value = g;
      } catch (g) {
        N.value = g?.message || "Could not load your uploads";
      } finally {
        R.value = !1;
      }
    }
    function Y(g) {
      y.value = { ...y.value, [g]: !y.value[g] };
    }
    async function X(g = !1) {
      const h = F.value.filter((_) => y.value[_.uuid]).map((_) => ({ uuid: _.uuid, name: _.filename }));
      if (h.length) {
        if (g) {
          const _ = JSON.stringify([t.kbId, ...h.map(({ uuid: te }) => te)]);
          K.value?.selection !== _ && (K.value = { selection: _, key: crypto.randomUUID() }), await n.ingestExistingUploads(h, K.value.key);
        } else
          await n.ingestExistingUploads(h);
        n.errMsg.value || (y.value = {}, K.value = void 0);
      }
    }
    function pe(g) {
      return !g || g <= 0 ? "" : g < 1024 ? `${g} B` : g < 1024 * 1024 ? `${(g / 1024).toFixed(0)} KB` : `${(g / 1024 / 1024).toFixed(1)} MB`;
    }
    const J = U(""), B = U(""), se = U("text/plain"), ae = V(() => B.value.length);
    async function Q() {
      B.value.trim() && (await n.ingestText(B.value, J.value, se.value), n.errMsg.value || (B.value = "", J.value = ""));
    }
    const C = {
      uploading: "Uploading…",
      processing: "Processing…",
      retrying: "Retrying…",
      done: "Added",
      error: "Failed"
    };
    function x(g) {
      return g === "done" ? "tabler:circle-check" : g === "error" ? "tabler:alert-circle" : "tabler:loader-2";
    }
    const ee = V(() => [
      ...n.items.value.filter((g) => g.status === "error"),
      ...n.items.value.filter((g) => g.status !== "error")
    ]), Ce = V(() => n.items.value.some((g) => g.status === "done"));
    return Ge(() => {
      a.value === "uploads" && ce();
    }), he(() => t.kbId, () => {
      n.clearItems(), n.reset();
    }), (g, h) => (c(), d("div", Dn, [
      r("div", Pn, [
        (c(), d(re, null, de(m, (_) => r("button", {
          key: _.id,
          class: z(["ap-mode", { on: a.value === _.id }]),
          role: "tab",
          "aria-selected": a.value === _.id,
          onClick: (te) => E(_.id)
        }, [
          $(i(I), {
            icon: _.icon,
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          r("span", null, k(_.label), 1)
        ], 10, Bn)), 64))
      ]),
      i(n).errMsg.value ? (c(), d("div", qn, [
        $(i(I), { icon: "tabler:alert-circle" }),
        P(k(i(n).errMsg.value), 1)
      ])) : O("", !0),
      a.value === "file" ? (c(), d("section", zn, [
        r("input", {
          ref_key: "fileInput",
          ref: T,
          type: "file",
          class: "ap-file",
          multiple: "",
          accept: i(On),
          onChange: p
        }, null, 40, Vn),
        r("button", {
          type: "button",
          class: z(["ap-drop", { over: f.value }]),
          onClick: w,
          onDragover: h[0] || (h[0] = Se((_) => f.value = !0, ["prevent"])),
          onDragleave: h[1] || (h[1] = (_) => f.value = !1),
          onDrop: A
        }, [
          $(i(I), {
            icon: "tabler:cloud-upload",
            class: "ap-drop-ico",
            "aria-hidden": "true"
          }),
          h[9] || (h[9] = r("span", { class: "ap-drop-t" }, "Drop files or click to browse", -1)),
          h[10] || (h[10] = r("span", { class: "ap-drop-s" }, "Upload several at once — PDF, Word, Excel, PowerPoint, and plain text.", -1))
        ], 34)
      ])) : a.value === "uploads" ? (c(), d("section", Kn, [
        r("div", jn, [
          be(r("input", {
            "onUpdate:modelValue": h[2] || (h[2] = (_) => L.value = _),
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
            onClick: h[3] || (h[3] = (_) => X())
          }, [
            $(i(I), {
              icon: i(n).busy.value ? "tabler:loader-2" : "tabler:plus",
              class: z(i(n).busy.value && "spin"),
              "aria-hidden": "true"
            }, null, 8, ["icon", "class"]),
            P(" " + k(H.value ? `Add ${H.value} selected` : "Add selected"), 1)
          ], 8, Gn),
          r("button", {
            class: "ap-submit",
            disabled: !H.value || i(n).busy.value,
            onClick: h[4] || (h[4] = (_) => X(!0))
          }, [
            $(i(I), {
              icon: "tabler:refresh",
              "aria-hidden": "true"
            }),
            h[11] || (h[11] = P(" Re-ingest selected ", -1))
          ], 8, Wn)
        ]),
        R.value ? (c(), d("div", Hn, [
          $(i(I), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          h[12] || (h[12] = P(" Loading your uploads…", -1))
        ])) : N.value ? (c(), d("div", Xn, [
          $(i(I), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          P(" " + k(N.value), 1)
        ])) : j.value.length ? (c(), d("ul", Qn, [
          (c(!0), d(re, null, de(j.value, (_) => (c(), d("li", {
            key: _.uuid
          }, [
            r("button", {
              type: "button",
              class: z(["ap-upload", { on: y.value[_.uuid] }]),
              "aria-pressed": !!y.value[_.uuid],
              onClick: (te) => Y(_.uuid)
            }, [
              $(i(I), {
                class: "ap-upload-check",
                icon: y.value[_.uuid] ? "tabler:square-check" : "tabler:square",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              $(i(I), {
                class: "ap-upload-ico",
                icon: "tabler:file-text",
                "aria-hidden": "true"
              }),
              r("span", Zn, [
                r("span", eo, k(_.filename), 1),
                r("span", to, [
                  _.mime_type ? (c(), d("span", no, k(_.mime_type), 1)) : O("", !0),
                  pe(_.size) ? (c(), d("span", oo, k(pe(_.size)), 1)) : O("", !0)
                ])
              ])
            ], 10, Yn)
          ]))), 128))
        ])) : (c(), d("div", Jn, [
          $(i(I), {
            icon: "tabler:folder-off",
            "aria-hidden": "true"
          }),
          h[13] || (h[13] = P(" No uploads found.", -1))
        ]))
      ])) : (c(), d("section", so, [
        r("div", ao, [
          r("div", io, [
            r("div", lo, [
              h[14] || (h[14] = r("label", {
                class: "ap-label",
                for: "ap-title"
              }, [
                P("Title "),
                r("span", { class: "ap-opt" }, "optional")
              ], -1)),
              be(r("input", {
                id: "ap-title",
                "onUpdate:modelValue": h[5] || (h[5] = (_) => J.value = _),
                class: "ap-input",
                type: "text",
                placeholder: `Give this ${S.value} a title`,
                autocomplete: "off"
              }, null, 8, ro), [
                [Me, J.value]
              ])
            ]),
            r("div", co, [
              h[16] || (h[16] = r("label", {
                class: "ap-label",
                for: "ap-format"
              }, "Format", -1)),
              be(r("select", {
                id: "ap-format",
                "onUpdate:modelValue": h[6] || (h[6] = (_) => se.value = _),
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
          r("div", uo, [
            r("div", po, [
              h[17] || (h[17] = r("label", {
                class: "ap-label",
                for: "ap-content"
              }, "Content", -1)),
              ae.value ? (c(), d("span", fo, k(ae.value.toLocaleString()) + " chars", 1)) : O("", !0)
            ]),
            be(r("textarea", {
              id: "ap-content",
              "onUpdate:modelValue": h[7] || (h[7] = (_) => B.value = _),
              class: "ap-textarea",
              rows: "12",
              placeholder: `Paste or write the ${S.value} to add to this knowledge base…`
            }, null, 8, mo), [
              [Me, B.value]
            ])
          ]),
          r("div", vo, [
            r("span", ho, [
              $(i(I), {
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
              $(i(I), {
                icon: i(n).busy.value ? "tabler:loader-2" : "tabler:upload",
                class: z(i(n).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              P(" " + k(i(n).busy.value ? "Adding…" : "Add to knowledge base"), 1)
            ], 8, bo)
          ])
        ])
      ])),
      ee.value.length ? (c(), d("div", _o, [
        r("div", yo, [
          h[19] || (h[19] = r("span", null, "Progress", -1)),
          Ce.value && !i(n).busy.value ? (c(), d("button", {
            key: 0,
            type: "button",
            class: "ap-items-clear",
            onClick: h[8] || (h[8] = (_) => i(n).clearDone())
          }, "Clear done")) : O("", !0)
        ]),
        r("ul", go, [
          (c(!0), d(re, null, de(ee.value, (_) => (c(), d("li", {
            key: _.key,
            class: z(["ap-item", _.status])
          }, [
            $(i(I), {
              class: z(["ap-item-ic", !["done", "error"].includes(_.status) && "spin"]),
              icon: x(_.status),
              "aria-hidden": "true"
            }, null, 8, ["class", "icon"]),
            r("span", {
              class: "ap-item-name",
              title: _.name
            }, k(_.name), 9, ko),
            r("span", wo, k(_.error || C[_.status]), 1),
            i(n).canRetry(_) ? (c(), d("button", {
              key: 0,
              type: "button",
              class: "ap-items-clear ap-item-retry",
              "aria-label": `Retry ${_.name}`,
              onClick: (te) => i(n).retryFile(_.key)
            }, "Retry", 8, $o)) : O("", !0)
          ], 2))), 128))
        ])
      ])) : O("", !0)
    ]));
  }
});
export {
  Fo as A,
  ft as B,
  Lo as C,
  No as D,
  Io as E,
  Ie as F,
  rt as G,
  Po as H,
  Oo as I,
  fe as N,
  we as _,
  Vo as a,
  Yo as b,
  To as c,
  Wo as d,
  Zo as e,
  jo as f,
  Qo as g,
  Ho as h,
  Mo as i,
  Go as j,
  Jo as k,
  es as l,
  qe as m,
  Eo as n,
  Xo as o,
  ts as p,
  vt as q,
  Bo as r,
  yt as s,
  qo as t,
  Ko as u,
  Ao as v,
  Do as w,
  zo as x,
  Ro as y,
  Uo as z
};
