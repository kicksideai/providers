import { ref as N, watch as we, computed as V, defineComponent as X, openBlock as c, createElementBlock as p, createElementVNode as r, renderSlot as pe, createTextVNode as P, toDisplayString as x, createCommentVNode as A, normalizeClass as j, createVNode as S, unref as l, withKeys as lt, onBeforeUnmount as $e, createBlock as xe, Transition as Ge, withCtx as Me, withModifiers as ce, isRef as Pe, Fragment as se, renderList as de, onMounted as He, normalizeStyle as rt, withDirectives as be, vModelText as _e, vModelSelect as ct } from "vue";
import { on as Xe, api as Y, host as ne } from "@wippy-fe/proxy";
import { Icon as L } from "@iconify/vue";
import { _ as Be } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
function Je(e, n = "") {
  const t = e || {};
  return t.label || t.title || t.source_ref?.title || t.filename || t.original_filename || t.source_url || n;
}
function Yo(e) {
  const n = e.metadata;
  if (n?.status === "failed") {
    const t = oe(n.source_title) || oe(n.filename) || oe(n.original_filename) || oe(n.source_url);
    if (t) return t;
  }
  return Je(e.metadata, e.id);
}
function Ce(e) {
  return Je(e.metadata, "");
}
function ze(e) {
  return e && typeof e == "object" && !Array.isArray(e) ? e : {};
}
function oe(e) {
  return typeof e == "string" ? e.trim() : "";
}
function Zo(e) {
  const n = ze(e.metadata), t = { ...ze(n.source_ref) };
  return delete t.thread_id, delete t.thread_event_id, delete t.thread_event_seq, delete t.external_version, {
    external_id: e.external_id || n.external_id || t.external_id || e.id,
    upload_id: oe(t.upload_id) || oe(n.upload_id) || void 0,
    source_url: oe(t.source_url) || oe(t.url) || oe(n.source_url) || void 0,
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
const ut = /engine .*not installed|no .*engine|unavailable/i;
function es(e) {
  return ut.test(e || "");
}
const ts = "This knowledge base's engine is not installed; its contents are unavailable.", ye = {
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
function ns(e) {
  if (e.node_type === "document") return ye.document;
  if (e.is_root) return ye.root;
  const n = (e.concept_type || "").toLowerCase();
  return ye[n] || ye.topic;
}
const dt = {
  subtopic_of: "subtopic",
  categorized_as: "in"
}, Se = [262, 199, 24, 142, 348, 280, 48, 173, 217, 320, 96, 15];
function pt(e) {
  return e < Se.length ? Se[e] : Math.round((Se[0] + (e - Se.length + 1) * 137.508) % 360);
}
function Ee(e, n, t) {
  return `hsl(${e} ${n}% ${t}%)`;
}
const je = 34, qe = 88, ft = 78, mt = 38;
function os(e, n) {
  const t = new Map(e.map((_) => [_.id, _])), s = /* @__PURE__ */ new Map();
  for (const _ of n)
    _.edge_type !== "subtopic_of" && _.edge_type !== "categorized_as" || t.has(_.from_node_id) && t.has(_.to_node_id) && s.set(_.from_node_id, _.to_node_id);
  const o = (_) => !!t.get(_)?.is_root;
  function a(_) {
    const I = /* @__PURE__ */ new Set();
    let O = _, R = 0;
    for (; !I.has(O); ) {
      I.add(O);
      const D = s.get(O);
      if (D === void 0 || o(D)) return { branch: O, depth: R };
      O = D, R++;
    }
    return { branch: O, depth: R };
  }
  const u = /* @__PURE__ */ new Map(), b = /* @__PURE__ */ new Map();
  for (const _ of e) {
    if (_.is_root) continue;
    const I = a(_.id);
    u.set(_.id, I), b.set(I.branch, Math.max(b.get(I.branch) ?? 0, I.depth));
  }
  const m = [...new Set([...u.values()].map((_) => _.branch))].sort((_, I) => (t.get(_)?.label || "").localeCompare(t.get(I)?.label || "")), $ = /* @__PURE__ */ new Map();
  m.forEach((_, I) => $.set(_, pt(I)));
  const v = (_, I, O) => _ + (I - _) * O, E = /* @__PURE__ */ new Map();
  for (const _ of e) {
    if (_.is_root) {
      E.set(_.id, { ...ye.root });
      continue;
    }
    const I = u.get(_.id);
    if (!I) {
      E.set(_.id, { ...ye.topic });
      continue;
    }
    const O = $.get(I.branch) ?? 220, R = Math.min(Math.max(b.get(I.branch) ?? 0, 1), 4), D = Math.min(1, I.depth / R);
    if (_.node_type === "document") {
      const U = Math.min(84, v(je, qe, D) + 6);
      E.set(_.id, { fill: Ee(O, 32, U), stroke: Ee(O, 32, Math.max(50, U - 14)) });
    } else {
      const U = v(je, qe, D), k = v(ft, mt, D);
      E.set(_.id, { fill: Ee(O, k, U), stroke: Ee(O, k, Math.max(28, U - 17)) });
    }
  }
  return E;
}
const vt = /* @__PURE__ */ new Set(["subtopic_of", "categorized_as"]);
function ss(e, n) {
  const t = /* @__PURE__ */ new Map();
  for (const v of e) t.set(v.id, v);
  const s = /* @__PURE__ */ new Map(), o = /* @__PURE__ */ new Set();
  for (const v of n) {
    if (!vt.has(v.edge_type || "") || !t.has(v.from_node_id) || !t.has(v.to_node_id)) continue;
    const E = s.get(v.to_node_id) || [];
    E.push(v.from_node_id), s.set(v.to_node_id, E), o.add(v.from_node_id);
  }
  const a = (v, E) => (t.get(v)?.label || "").localeCompare(t.get(E)?.label || "");
  function u(v, E, _) {
    const I = t.get(v);
    if (!I || _.has(v)) return null;
    _.add(v);
    const O = (s.get(v) || []).slice().sort(a), R = [];
    for (const D of O) {
      const U = u(D, E + 1, _);
      U && R.push(U);
    }
    return { concept: I, children: R, depth: E };
  }
  const b = e.filter((v) => v.is_root || !o.has(v.id)).map((v) => v.id).sort(a), m = /* @__PURE__ */ new Set(), $ = [];
  for (const v of b) {
    const E = u(v, 0, m);
    E && $.push(E);
  }
  for (const v of e)
    if (!m.has(v.id)) {
      const E = u(v.id, 0, m);
      E && $.push(E);
    }
  return $;
}
function as(e) {
  const n = /* @__PURE__ */ new Map(), t = /* @__PURE__ */ new Map(), s = (o, a) => {
    n.set(o.concept.id, o), a && t.set(o.concept.id, a);
    for (const u of o.children) s(u, o.concept.id);
  };
  for (const o of e) s(o, null);
  return { byId: n, parentOf: t };
}
function is(e) {
  return e ? e.children.map((t) => ({
    concept: t.concept,
    isFolder: t.children.length > 0,
    childCount: t.children.length
  })).sort((t, s) => t.isFolder !== s.isFolder ? t.isFolder ? -1 : 1 : (t.concept.label || t.concept.id).localeCompare(s.concept.label || s.concept.id)) : [];
}
function ht(e, n, t) {
  const s = [], o = /* @__PURE__ */ new Set();
  let a = e;
  for (; a && !o.has(a); ) {
    o.add(a);
    const u = n.get(a);
    if (!u) break;
    s.unshift(u.concept), a = t.get(a);
  }
  return s;
}
function ls(e, n, t) {
  const s = e.trim().toLowerCase();
  if (!s) return [];
  const o = [];
  for (const a of n.values()) {
    if (!(a.concept.label || a.concept.id).toLowerCase().includes(s)) continue;
    const b = ht(a.concept.id, n, t);
    o.push({ concept: a.concept, isFolder: a.children.length > 0, path: b.slice(0, -1) });
  }
  return o.sort((a, u) => a.isFolder !== u.isFolder ? a.isFolder ? -1 : 1 : (a.concept.label || a.concept.id).localeCompare(u.concept.label || u.concept.id)).slice(0, 200);
}
function rs(e) {
  return e.node_type === "document" ? "tabler:file-text" : e.is_root ? "tabler:hierarchy-2" : "tabler:point-filled";
}
const bt = {
  technology: "tabler:cpu",
  person: "tabler:user",
  organization: "tabler:building",
  location: "tabler:map-pin",
  event: "tabler:calendar-event",
  process: "tabler:route",
  product: "tabler:package",
  topic: "tabler:bookmark"
};
function cs(e) {
  return e.node_type === "document" ? "tabler:file-text" : e.is_root ? "tabler:hierarchy-2" : bt[(e.concept_type || "").toLowerCase()] || "tabler:folder";
}
function yt(e, n) {
  if (!e) return [];
  if (e.node_type === "document") return [e.id];
  const t = [], s = /* @__PURE__ */ new Set();
  for (const o of n)
    o.edge_type === "categorized_as" && o.to_node_id === e.id && !s.has(o.from_node_id) && (s.add(o.from_node_id), t.push(o.from_node_id));
  return t;
}
function us(e, n) {
  const t = [], s = /* @__PURE__ */ new Set();
  for (const o of n)
    o.edge_type === "categorized_as" && o.from_node_id === e && !s.has(o.to_node_id) && (s.add(o.to_node_id), t.push({ id: o.to_node_id, label: o.to_label || "" }));
  return t;
}
function ds(e, n, t) {
  if (!e) return [];
  const s = [], o = /* @__PURE__ */ new Set();
  for (const a of n) {
    if (a.edge_type !== "subtopic_of" || a.to_node_id !== e.id || o.has(a.from_node_id)) continue;
    const u = t.get(a.from_node_id);
    u && (o.add(a.from_node_id), s.push(u));
  }
  return s.sort((a, u) => (a.label || "").localeCompare(u.label || ""));
}
function ps(e, n, t) {
  if (!e) return [];
  const s = [], o = /* @__PURE__ */ new Set(), a = new Set(yt(e, n));
  for (const u of n) {
    if (u.edge_type === "subtopic_of" || u.edge_type === "categorized_as") continue;
    let b = "";
    if (u.from_node_id === e.id) b = u.to_node_id;
    else if (u.to_node_id === e.id) b = u.from_node_id;
    else continue;
    if (!b || o.has(b) || a.has(b)) continue;
    const m = t.get(b);
    m && (o.add(b), s.push({ concept: m, label: dt[u.edge_type || ""] || u.edge_type || "related" }));
  }
  return s;
}
function fs(e, n) {
  let t = 0;
  for (const s of n)
    s.edge_type === "subtopic_of" && s.to_node_id === e && t++;
  return t;
}
const gt = ["image/", "audio/", "video/"], _t = /* @__PURE__ */ new Set([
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
function ms(e) {
  const n = (e || "").toLowerCase();
  return gt.some((t) => n.startsWith(t)) || _t.has(n);
}
function vs(e) {
  const n = e || {}, t = n.source_ref && typeof n.source_ref == "object" ? n.source_ref : {}, s = t.upload_id || n.upload_id;
  if (typeof s == "string" && s.trim()) return s.trim();
  const o = typeof t.external_id == "string" && t.external_id || typeof n.external_id == "string" && n.external_id || "";
  return o.startsWith("upload:") ? o.slice(7) : "";
}
function hs(e) {
  const n = e.metadata || {}, s = String(n.original_mime_type || n.source_mime || "").toLowerCase() || (e.content_type || "").toLowerCase();
  return n.source_url ? "tabler:world" : s === "application/pdf" ? "tabler:file-type-pdf" : s.includes("wordprocessingml") || s === "application/msword" ? "tabler:file-type-docx" : s.includes("spreadsheet") || s.includes("excel") ? "tabler:file-type-xls" : s === "text/csv" ? "tabler:table" : s === "application/json" ? "tabler:json" : s.includes("presentation") || s.includes("powerpoint") ? "tabler:presentation" : s === "text/html" ? "tabler:file-code" : s.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function bs(e) {
  if (!e) return "";
  const n = new Date(e), t = n.getTime();
  if (Number.isNaN(t)) return "";
  const s = Date.now() - t, o = Math.round(s / 1e3);
  if (o < 45) return "just now";
  const a = Math.round(o / 60);
  if (a < 60) return `${a}m ago`;
  const u = Math.round(a / 60);
  if (u < 24) return `${u}h ago`;
  const b = Math.round(u / 24);
  return b < 7 ? `${b}d ago` : n.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function ke(e) {
  return !!e && typeof e == "object" && !Array.isArray(e);
}
function kt(e, n) {
  return e;
}
function wt(e, n, t) {
  if (n !== void 0 && !n) return null;
  const s = ke(e) ? e : {}, o = [
    s,
    ke(s.data) ? s.data : null,
    ke(s.payload) ? s.payload : null,
    ke(s.detail) ? s.detail : null
  ].filter(Boolean);
  for (const a of o) {
    if (a.event !== "component.meta.changed" && a.event !== "component.deleting" && a.event !== "component.deleted") continue;
    const u = String(a.component_id || ""), b = String(s.topic || a.topic || "");
    if (n === void 0) {
      if (!u && (!b.startsWith("component.") || b === "component.")) continue;
    } else if (u && u !== n || !u && b !== `component.${n}`) continue;
    const m = u || n || b.slice(10);
    return a.event === "component.deleting" && typeof a.deletion_job_id == "string" && a.deletion_job_id ? { event: a.event, component_id: m, deletion_job_id: a.deletion_job_id } : a.event !== "component.meta.changed" ? { event: a.event, component_id: m } : {
      event: "component.meta.changed",
      component_id: m,
      meta: kt(ke(a.meta) ? a.meta : {}),
      deleted: Array.isArray(a.deleted) ? a.deleted.map(String) : []
    };
  }
  return null;
}
function $t(e, n, t) {
  if (!e) return null;
  const s = Xe(`component.${e}`, (o) => {
    const a = wt(o, e);
    a && (a.event === "component.meta.changed" ? n(a) : t?.(a));
  });
  return typeof s == "function" ? s : null;
}
function ys(e) {
  if (typeof e != "object" || !e) return "";
  const { count: n, truncated: t, status: s } = e, o = s === "invalid" ? "Indexing stopped" : s === "paused" ? "Indexing paused" : s === "active" ? "Indexing" : "", a = o === "Indexing" ? "" : o;
  if (typeof n != "number" || !Number.isSafeInteger(n) || n < 0) return a;
  if (n === 0) return t === !0 ? o ? `${o} — waiting count unknown` : "Waiting count unknown" : a;
  const u = n > 100 || t === !0, b = `${Math.min(n, 100)}${u ? "+" : ""}`;
  return `${o ? `${o} — ` : ""}${b} ${n === 1 && !u ? "change" : "changes"} waiting`;
}
const xt = 2;
function gs(e) {
  const n = N(null), t = N("");
  let s = 0;
  async function o() {
    const u = e(), b = ++s;
    if (n.value = null, t.value = "", !!u)
      try {
        const { data: m } = await Y.get(`/api/v1/knowledge/${encodeURIComponent(u)}`);
        if (b !== s) return;
        if (!m?.success || typeof m.access_level != "number") {
          t.value = m?.error || "Could not read your access to this knowledge base";
          return;
        }
        n.value = m.access_level;
      } catch (m) {
        if (b !== s) return;
        t.value = m?.response?.data?.error || m?.message || "Could not read your access to this knowledge base", ne.handleError(m?.response?.status === 401 ? "auth-expired" : "other", m);
      }
  }
  we(e, () => {
    o();
  }, { immediate: !0 });
  const a = V(() => n.value !== null && (n.value & xt) !== 0);
  return { accessLevel: n, canWrite: a, error: t };
}
const Ct = { class: "kx-shell" }, St = { class: "kx-rail" }, Et = { class: "kx-main" }, _s = /* @__PURE__ */ X({
  __name: "KbShell",
  setup(e) {
    return (n, t) => (c(), p("div", Ct, [
      r("aside", St, [
        pe(n.$slots, "rail")
      ]),
      r("main", Et, [
        pe(n.$slots, "default")
      ])
    ]));
  }
}), Mt = { class: "kx-railhead" }, Tt = { class: "kx-railhead-title" }, At = { key: 0 }, Lt = { class: "kx-railhead-acts" }, ks = /* @__PURE__ */ X({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(e) {
    return (n, t) => (c(), p("div", Mt, [
      r("span", Tt, [
        P(x(e.title), 1),
        e.count !== void 0 ? (c(), p("b", At, x(e.count), 1)) : A("", !0)
      ]),
      r("div", Lt, [
        pe(n.$slots, "actions")
      ])
    ]));
  }
}), It = ["aria-label", "title", "disabled"], Te = /* @__PURE__ */ X({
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
    return (s, o) => (c(), p("button", {
      class: j(["kx-iconbtn", [
        e.variant === "bordered" && "bordered",
        e.variant === "danger" && "danger",
        e.size === "sm" && "sm",
        e.size === "lg" && "lg",
        e.active && "on"
      ]]),
      "aria-label": e.label,
      title: e.label,
      disabled: e.disabled,
      onClick: o[0] || (o[0] = (a) => t("click"))
    }, [
      S(l(L), {
        icon: e.icon,
        class: j(e.spin && "spin"),
        "aria-hidden": "true"
      }, null, 8, ["icon", "class"])
    ], 10, It));
  }
}), Nt = { class: "kx-search" }, Ut = ["value", "placeholder"], Ve = /* @__PURE__ */ X({
  __name: "SearchField",
  props: {
    modelValue: {},
    placeholder: {}
  },
  emits: ["update:modelValue", "enter", "clear"],
  setup(e, { emit: n }) {
    const t = n;
    return (s, o) => (c(), p("div", Nt, [
      S(l(L), {
        class: "kx-search-ico",
        icon: "tabler:search",
        "aria-hidden": "true"
      }),
      r("input", {
        class: "kx-search-input",
        type: "text",
        value: e.modelValue,
        placeholder: e.placeholder || "Search…",
        onInput: o[0] || (o[0] = (a) => t("update:modelValue", a.target.value)),
        onKeyup: o[1] || (o[1] = lt((a) => t("enter"), ["enter"]))
      }, null, 40, Ut),
      e.modelValue ? (c(), p("button", {
        key: 0,
        class: "kx-search-clear",
        "aria-label": "Clear",
        onClick: o[2] || (o[2] = (a) => {
          t("update:modelValue", ""), t("clear");
        })
      }, [
        S(l(L), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])) : A("", !0)
    ]));
  }
}), ws = /* @__PURE__ */ X({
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
    return (s, o) => (c(), p("div", {
      class: j(["kx-notice", e.tone])
    }, [
      S(l(L), {
        icon: l(t),
        "aria-hidden": "true"
      }, null, 8, ["icon"]),
      r("span", null, [
        pe(s.$slots, "default")
      ])
    ], 2));
  }
}), Ot = ["aria-label"], Dt = { class: "kx-drawer-h" }, Rt = { class: "kx-drawer-title" }, Ft = { class: "kx-drawer-b" }, $s = /* @__PURE__ */ X({
  __name: "KbDrawer",
  props: {
    open: { type: Boolean },
    title: {},
    icon: {}
  },
  emits: ["close"],
  setup(e, { emit: n }) {
    const t = e, s = n;
    function o(a) {
      a.key === "Escape" && s("close");
    }
    return we(() => t.open, (a) => {
      a ? window.addEventListener("keydown", o) : window.removeEventListener("keydown", o);
    }), $e(() => window.removeEventListener("keydown", o)), (a, u) => (c(), xe(Ge, { name: "kx-drawer" }, {
      default: Me(() => [
        e.open ? (c(), p("div", {
          key: 0,
          class: "kx-drawer-mask",
          onClick: u[1] || (u[1] = ce((b) => s("close"), ["self"]))
        }, [
          r("aside", {
            class: "kx-drawer",
            role: "dialog",
            "aria-label": e.title
          }, [
            r("div", Dt, [
              r("span", Rt, [
                S(l(L), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                P(x(e.title), 1)
              ]),
              S(Te, {
                icon: "tabler:x",
                label: "Close",
                onClick: u[0] || (u[0] = (b) => s("close"))
              })
            ]),
            r("div", Ft, [
              pe(a.$slots, "default")
            ])
          ], 8, Ot)
        ])) : A("", !0)
      ]),
      _: 3
    }));
  }
}), Pt = ["aria-label"], Bt = { class: "kx-modal-h" }, zt = { class: "kx-modal-h-ico" }, jt = { class: "kx-modal-h-text" }, qt = { class: "kx-modal-h-title" }, Vt = {
  key: 0,
  class: "kx-modal-h-sub"
}, Wt = { class: "kx-modal-body" }, Kt = { class: "kx-modal-foot" }, xs = /* @__PURE__ */ X({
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
    function o(a) {
      a.key === "Escape" && !t.busy && s("cancel");
    }
    return we(() => t.open, (a) => {
      a ? window.addEventListener("keydown", o) : window.removeEventListener("keydown", o);
    }), $e(() => window.removeEventListener("keydown", o)), (a, u) => (c(), xe(Ge, { name: "kx-modal" }, {
      default: Me(() => [
        e.open ? (c(), p("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: u[3] || (u[3] = ce((b) => !e.busy && s("cancel"), ["self"]))
        }, [
          r("div", {
            class: j(["kx-modal", { danger: e.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": e.title
          }, [
            r("div", Bt, [
              r("span", zt, [
                S(l(L), {
                  icon: e.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              r("span", jt, [
                r("span", qt, x(e.title), 1),
                e.subtitle ? (c(), p("span", Vt, x(e.subtitle), 1)) : A("", !0)
              ]),
              S(Te, {
                icon: "tabler:x",
                label: "Close",
                disabled: e.busy,
                onClick: u[0] || (u[0] = (b) => s("cancel"))
              }, null, 8, ["disabled"])
            ]),
            r("div", Wt, [
              pe(a.$slots, "default")
            ]),
            r("div", Kt, [
              S(Be, {
                variant: "ghost",
                disabled: e.busy,
                onClick: u[1] || (u[1] = (b) => s("cancel"))
              }, {
                default: Me(() => [
                  P(x(e.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              S(Be, {
                variant: e.danger ? "danger" : "primary",
                loading: e.busy,
                disabled: e.busy,
                onClick: u[2] || (u[2] = (b) => s("confirm"))
              }, {
                default: Me(() => [
                  P(x(e.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, Pt)
        ])) : A("", !0)
      ]),
      _: 3
    }));
  }
});
function Gt(e) {
  const n = N(""), t = N([]), s = N(""), o = N(""), a = N(""), u = N(null), b = N(!1), m = N(""), $ = N(!1);
  let v = null;
  function E() {
    v && (clearTimeout(v), v = null), n.value = "", t.value = [], s.value = "", o.value = "", a.value = "", u.value = null, $.value = !1, m.value = "";
  }
  async function _(R = 20) {
    const D = e(), U = n.value.trim();
    if (!U || !D) {
      t.value = [], $.value = !1;
      return;
    }
    b.value = !0, m.value = "", u.value = null, o.value = "", a.value = "", $.value = !0;
    try {
      const { data: k } = await Y.get(`/api/v1/kb10/${D}/search?q=${encodeURIComponent(U)}&limit=${R}`);
      if (k?.success) {
        t.value = k.results || [], s.value = "", u.value = k.retrieval?.analysis?.status === "unavailable" ? k.retrieval.analysis : null;
        const W = k.retrieval?.rerank;
        W?.status === "degraded" && (a.value = W.reason === "length" ? "Reranking reached the model output limit. Showing retrieval order." : "Reranking could not complete. Showing retrieval order.");
      } else m.value = k?.error || "search failed";
    } catch (k) {
      m.value = k?.response?.data?.error || k?.message || "search error", ne.handleError(k?.response?.status === 401 ? "auth-expired" : "other", k);
    } finally {
      b.value = !1;
    }
  }
  async function I(R = 8) {
    const D = e(), U = n.value.trim();
    if (!U || !D) {
      t.value = [], s.value = "", $.value = !1;
      return;
    }
    b.value = !0, m.value = "", u.value = null, s.value = "", o.value = "", a.value = "", $.value = !0;
    try {
      const { data: k } = await Y.post(`/api/v1/knowledge/${D}/ask`, { query: U, limit: R });
      k?.success ? (t.value = k.results || [], k.mode === "query" ? o.value = k.answer : s.value = String(k.answer || "")) : m.value = k?.error || "ask failed";
    } catch (k) {
      const W = k?.response?.data;
      m.value = W?.error || k?.message || "ask error", ne.handleError(k?.response?.status === 401 ? "auth-expired" : "other", k);
    } finally {
      b.value = !1;
    }
  }
  function O(R = 300) {
    if (v && clearTimeout(v), !n.value.trim()) {
      t.value = [], $.value = !1;
      return;
    }
    v = setTimeout(() => _(), R);
  }
  return $e(() => {
    v && clearTimeout(v);
  }), { query: n, results: t, answer: s, queryNotice: o, rerankNotice: a, analysisUnavailable: u, loading: b, error: m, performed: $, run: _, ask: I, runDebounced: O, clear: E };
}
function Oe(e) {
  return e == null ? "" : `${Math.round(e * 100)}%`;
}
const Ht = {
  key: 0,
  class: "kc-search-pop"
}, Xt = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, Jt = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, Qt = {
  key: 2,
  class: "kc-search-state err"
}, Yt = {
  key: 3,
  class: "kc-search-hits"
}, Zt = ["onMousedown"], en = { class: "kc-search-hit-h" }, tn = {
  key: 0,
  class: "kc-search-r-doc"
}, nn = { class: "kc-search-hit-kind" }, on = {
  key: 1,
  class: "kc-search-hit-score"
}, sn = { class: "kc-search-hit-body" }, an = {
  key: 4,
  class: "kc-search-state"
}, ln = {
  key: 5,
  class: "kc-search-state"
}, rn = {
  key: 1,
  class: "kc-search-panel"
}, cn = { class: "kc-search-bar" }, un = {
  key: 0,
  class: "kc-search-modes"
}, dn = { class: "kc-search-field" }, pn = {
  key: 0,
  class: "kc-search-state",
  role: "status"
}, fn = {
  key: 1,
  class: "kc-search-state",
  role: "status"
}, mn = {
  key: 2,
  class: "kc-search-state",
  role: "status"
}, vn = {
  key: 3,
  class: "kc-search-err"
}, hn = {
  key: 4,
  class: "kc-search-skel"
}, bn = {
  key: 0,
  class: "kc-ans"
}, yn = { class: "kc-ans-h" }, gn = { class: "kc-ans-body" }, _n = {
  key: 0,
  class: "kc-ans-sim"
}, kn = { class: "kc-search-results" }, wn = {
  key: 0,
  class: "kc-search-results-h"
}, $n = ["onClick"], xn = { class: "kc-search-r-h" }, Cn = {
  key: 0,
  class: "kc-search-r-doc"
}, Sn = { class: "kc-search-hit-kind" }, En = {
  key: 1,
  class: "kc-search-r-llm"
}, Mn = {
  key: 2,
  class: "kc-search-hit-score"
}, Tn = { class: "kc-search-r-body" }, An = {
  key: 0,
  class: "kc-search-r-open"
}, Ln = {
  key: 6,
  class: "kc-search-zero"
}, In = {
  key: 7,
  class: "kc-search-zero"
}, Nn = { class: "kc-search-zero-t" }, Cs = /* @__PURE__ */ X({
  __name: "KbSearch",
  props: {
    kbId: {},
    layout: { default: "panel" },
    ask: { type: Boolean },
    placeholder: {}
  },
  emits: ["open", "close"],
  setup(e, { emit: n }) {
    const t = e, s = n, { query: o, results: a, answer: u, queryNotice: b, rerankNotice: m, analysisUnavailable: $, loading: v, error: E, performed: _, run: I, ask: O, runDebounced: R, clear: D } = Gt(() => t.kbId), U = N("search"), k = N(!1), W = N(""), K = V(() => t.layout === "panel" && t.ask && U.value === "ask"), J = V(() => K.value && !b.value), ue = V(() => v.value ? "tabler:hourglass" : K.value ? "tabler:sparkles" : "tabler:arrow-right"), Z = V(() => a.value[0]), Q = V(() => J.value ? a.value.slice(1) : a.value), fe = V(() => t.layout === "rail" && k.value && o.value.trim() !== "" && (v.value || _.value || !!E.value));
    function H() {
      o.value.trim() && (W.value = o.value.trim(), K.value ? O(8) : I(20));
    }
    function B() {
      t.layout === "rail" && R(300);
    }
    function me(q) {
      U.value = q, _.value && o.value.trim() && H();
    }
    function ee(q) {
      s("open", q), t.layout === "rail" && (D(), k.value = !1);
    }
    return (q, M) => e.layout === "rail" ? (c(), p("div", {
      key: 0,
      class: "kc-search-rail",
      onFocusin: M[2] || (M[2] = (T) => k.value = !0),
      onFocusout: M[3] || (M[3] = (T) => k.value = !1)
    }, [
      S(Ve, {
        modelValue: l(o),
        "onUpdate:modelValue": [
          M[0] || (M[0] = (T) => Pe(o) ? o.value = T : null),
          B
        ],
        placeholder: e.placeholder || "Search…",
        onEnter: M[1] || (M[1] = (T) => l(I)(20)),
        onClear: l(D)
      }, null, 8, ["modelValue", "placeholder", "onClear"]),
      fe.value ? (c(), p("div", Ht, [
        l($) ? (c(), p("p", Xt, "Showing direct matches. No model is assigned to " + x(l($).model) + ".", 1)) : A("", !0),
        l(m) ? (c(), p("p", Jt, x(l(m)), 1)) : A("", !0),
        l(E) ? (c(), p("div", Qt, [
          S(l(L), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          r("span", null, x(l(E)), 1)
        ])) : l(a).length ? (c(), p("div", Yt, [
          (c(!0), p(se, null, de(l(a), (T) => (c(), p("button", {
            key: T.id,
            class: "kc-search-hit",
            onMousedown: ce((ae) => ee(T), ["prevent"])
          }, [
            r("span", en, [
              l(Ce)(T) ? (c(), p("span", tn, [
                S(l(L), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(x(l(Ce)(T)), 1)
              ])) : A("", !0),
              r("span", nn, x(T.node_type || "result"), 1),
              T.similarity != null ? (c(), p("span", on, x(l(Oe)(T.similarity)), 1)) : A("", !0)
            ]),
            r("span", sn, x(l(Ue)(T.content, 160)), 1)
          ], 40, Zt))), 128))
        ])) : l(_) && !l(v) ? (c(), p("div", an, [
          S(l(L), {
            icon: "tabler:search-off",
            "aria-hidden": "true"
          }),
          M[9] || (M[9] = r("span", null, "No passages matched.", -1))
        ])) : l(v) ? (c(), p("div", ln, [
          S(l(L), {
            icon: "tabler:hourglass",
            class: "kc-search-busy-ico",
            "aria-hidden": "true"
          }),
          M[10] || (M[10] = r("span", null, "Searching…", -1))
        ])) : A("", !0)
      ])) : A("", !0)
    ], 32)) : (c(), p("div", rn, [
      r("div", cn, [
        e.ask ? (c(), p("div", un, [
          r("button", {
            class: j(["kc-search-mode", { on: U.value === "search" }]),
            onClick: M[4] || (M[4] = (T) => me("search"))
          }, [
            S(l(L), {
              icon: "tabler:search",
              "aria-hidden": "true"
            }),
            M[11] || (M[11] = P(" Search ", -1))
          ], 2),
          r("button", {
            class: j(["kc-search-mode", { on: U.value === "ask" }]),
            onClick: M[5] || (M[5] = (T) => me("ask"))
          }, [
            S(l(L), {
              icon: "tabler:message-question",
              "aria-hidden": "true"
            }),
            M[12] || (M[12] = P(" Ask ", -1))
          ], 2)
        ])) : A("", !0),
        r("div", dn, [
          S(Ve, {
            modelValue: l(o),
            "onUpdate:modelValue": M[6] || (M[6] = (T) => Pe(o) ? o.value = T : null),
            placeholder: K.value ? "Ask this knowledge base a question…" : "Search every indexed passage…",
            onEnter: H
          }, null, 8, ["modelValue", "placeholder"])
        ]),
        S(Te, {
          icon: ue.value,
          label: K.value ? "Ask" : "Search",
          variant: "bordered",
          active: l(v),
          disabled: !l(o).trim() || l(v),
          onClick: H
        }, null, 8, ["icon", "label", "active", "disabled"]),
        S(Te, {
          icon: "tabler:x",
          label: "Close search",
          onClick: M[7] || (M[7] = (T) => s("close"))
        })
      ]),
      l($) ? (c(), p("p", pn, "Showing direct matches. No model is assigned to " + x(l($).model) + ".", 1)) : A("", !0),
      l(m) ? (c(), p("p", fn, x(l(m)), 1)) : A("", !0),
      l(b) ? (c(), p("p", mn, x(l(b)), 1)) : A("", !0),
      l(E) ? (c(), p("div", vn, [
        S(l(L), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        r("span", null, x(l(E)), 1)
      ])) : l(v) ? (c(), p("div", hn, [
        (c(), p(se, null, de(3, (T) => r("div", {
          key: T,
          class: "kc-search-skel-row"
        })), 64))
      ])) : l(a).length ? (c(), p(se, { key: 5 }, [
        J.value ? (c(), p("div", bn, [
          r("div", yn, [
            S(l(L), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            P(" " + x(l(u) ? "Answer" : "Best match") + ' for "' + x(W.value) + '"', 1)
          ]),
          r("p", gn, x(l(u) || l(Ue)(Z.value?.content, 700)), 1),
          Z.value?.parent_id ? (c(), p("button", {
            key: 0,
            class: "kc-ans-src",
            onClick: M[8] || (M[8] = (T) => ee(Z.value))
          }, [
            S(l(L), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            M[13] || (M[13] = P(" Open source document ", -1)),
            Z.value?.similarity != null ? (c(), p("span", _n, x(l(Oe)(Z.value?.similarity)), 1)) : A("", !0)
          ])) : A("", !0)
        ])) : A("", !0),
        r("div", kn, [
          J.value && Q.value.length ? (c(), p("div", wn, "Sources")) : A("", !0),
          (c(!0), p(se, null, de(Q.value, (T) => (c(), p("button", {
            key: T.id,
            class: j(["kc-search-result", { link: !!T.parent_id }]),
            onClick: (ae) => ee(T)
          }, [
            r("div", xn, [
              l(Ce)(T) ? (c(), p("span", Cn, [
                S(l(L), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                P(x(l(Ce)(T)), 1)
              ])) : A("", !0),
              r("span", Sn, x(T.node_type || "passage"), 1),
              T.llm_score != null ? (c(), p("span", En, "Relevance " + x(Math.round(T.llm_score)), 1)) : A("", !0),
              T.similarity != null ? (c(), p("span", Mn, x(l(Oe)(T.similarity)), 1)) : A("", !0)
            ]),
            r("p", Tn, x(l(Ue)(T.content, 360)), 1),
            T.parent_id ? (c(), p("span", An, [
              S(l(L), {
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              }),
              M[14] || (M[14] = P(" Open document", -1))
            ])) : A("", !0)
          ], 10, $n))), 128))
        ])
      ], 64)) : l(_) ? (c(), p("div", Ln, [
        S(l(L), {
          icon: "tabler:search-off",
          "aria-hidden": "true"
        }),
        M[15] || (M[15] = r("div", { class: "kc-search-zero-t" }, "No matches", -1)),
        M[16] || (M[16] = r("div", { class: "kc-search-zero-s" }, "Try different terms or rephrase your question.", -1))
      ])) : (c(), p("div", In, [
        S(l(L), {
          icon: K.value ? "tabler:message-question" : "tabler:search",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        r("div", Nn, x(K.value ? "Ask your knowledge base" : "Search your knowledge base"), 1)
      ]))
    ]));
  }
}), Un = {
  key: 0,
  class: "kp-pill-dot",
  "aria-hidden": "true"
}, Ss = /* @__PURE__ */ X({
  __name: "StatusPill",
  props: {
    severity: { default: "secondary" },
    icon: {},
    dot: { type: Boolean }
  },
  setup(e) {
    return (n, t) => (c(), p("span", {
      class: j(["kp-pill", `kp-pill-${e.severity}`])
    }, [
      e.dot ? (c(), p("span", Un)) : e.icon ? (c(), xe(l(L), {
        key: 1,
        icon: e.icon,
        "aria-hidden": "true"
      }, null, 8, ["icon"])) : A("", !0),
      pe(n.$slots, "default")
    ], 2));
  }
}), On = {
  key: 0,
  class: "kb-menu-title"
}, Dn = {
  key: 0,
  class: "kb-menu-sep",
  role: "separator"
}, Rn = ["disabled", "onClick"], Es = /* @__PURE__ */ X({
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
    const t = e, s = n, o = V(() => {
      const m = t.items.filter((I) => !I.divider).length, $ = t.items.filter((I) => I.divider).length, v = (t.title ? 30 : 0) + 10 + m * 34 + $ * 9, E = Math.max(8, Math.min(t.x, window.innerWidth - 224 - 8)), _ = Math.max(8, Math.min(t.y, window.innerHeight - v - 8));
      return { left: `${E}px`, top: `${_}px`, width: "224px" };
    });
    function a(b) {
      b.key === "Escape" && s("close");
    }
    He(() => window.addEventListener("keydown", a)), $e(() => window.removeEventListener("keydown", a));
    function u(b) {
      b.disabled || b.divider || (s("pick", b.id), s("close"));
    }
    return (b, m) => e.open ? (c(), p("div", {
      key: 0,
      class: "kb-menu-backdrop",
      onMousedown: m[2] || (m[2] = ($) => s("close")),
      onContextmenu: m[3] || (m[3] = ce(($) => s("close"), ["prevent"])),
      onWheel: m[4] || (m[4] = ce(($) => s("close"), ["prevent"]))
    }, [
      r("div", {
        class: "kb-menu",
        style: rt(o.value),
        role: "menu",
        onMousedown: m[0] || (m[0] = ce(() => {
        }, ["stop"])),
        onContextmenu: m[1] || (m[1] = ce(() => {
        }, ["prevent", "stop"]))
      }, [
        e.title ? (c(), p("div", On, x(e.title), 1)) : A("", !0),
        (c(!0), p(se, null, de(e.items, ($, v) => (c(), p(se, {
          key: $.id + ":" + v
        }, [
          $.divider ? (c(), p("div", Dn)) : (c(), p("button", {
            key: 1,
            class: j(["kb-menu-item", { danger: $.danger, disabled: $.disabled }]),
            disabled: $.disabled,
            role: "menuitem",
            onClick: (E) => u($)
          }, [
            $.icon ? (c(), xe(l(L), {
              key: 0,
              icon: $.icon,
              class: "kb-menu-ic",
              "aria-hidden": "true"
            }, null, 8, ["icon"])) : A("", !0),
            r("span", null, x($.label), 1)
          ], 10, Rn))
        ], 64))), 128))
      ], 36)
    ], 32)) : A("", !0);
  }
}), Fn = { class: "kx-empty kx-empty-spacious" }, Pn = { class: "kx-empty-title" }, Bn = {
  key: 0,
  class: "kx-empty-sub"
}, Ms = /* @__PURE__ */ X({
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
    return (s, o) => (c(), p("div", Fn, [
      r("div", {
        class: j(["kx-empty-ico", e.tone === "muted" ? "muted" : "primary"])
      }, [
        S(l(L), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ], 2),
      r("div", Pn, x(e.title), 1),
      e.hint ? (c(), p("div", Bn, x(e.hint), 1)) : A("", !0),
      e.cta ? (c(), p("button", {
        key: 1,
        class: "kx-btn kx-btn-primary kx-empty-cta",
        onClick: o[0] || (o[0] = (a) => t("cta"))
      }, [
        e.ctaIcon ? (c(), xe(l(L), {
          key: 0,
          icon: e.ctaIcon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : A("", !0),
        P(" " + x(e.cta), 1)
      ])) : A("", !0)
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
]), zn = [
  ...Array.from(Qe),
  ...Array.from(Ye)
].map((e) => `.${e}`), jn = [
  ...zn,
  "text/*",
  ...Array.from(et),
  ...Array.from(Ze)
].join(","), qn = "This file type is not supported for knowledge ingestion. Use text, Markdown, CSV, JSON, HTML, PDF, or Office documents.";
function Vn(e) {
  const n = String(e || "").toLowerCase().split("/").pop() || "", t = n.lastIndexOf(".");
  return t >= 0 ? n.slice(t + 1) : "";
}
function Wn(e) {
  const n = String(e.type || "").toLowerCase();
  if (n.startsWith("text/") || Ze.has(n) || et.has(n)) return !0;
  const t = Vn(e.name);
  return Qe.has(t) || Ye.has(t);
}
const We = ["uploading", "processing", "retrying"], Ke = ["error", "failed", "enqueue_failed"], Kn = ["pending", "uploaded", "queued", "processing"], De = "Upload could not be confirmed. Retry this file to continue.";
function Gn(e, n) {
  const t = N([]), s = N(!1), o = N(""), a = N("");
  let u = 0;
  const b = (i) => `${i}${++u}`, m = /* @__PURE__ */ new Map(), $ = /* @__PURE__ */ new Map(), v = [];
  let E, _ = !1;
  const I = V(() => s.value || t.value.some((i) => We.includes(i.status)));
  function O() {
    o.value = "", a.value = "";
  }
  function R() {
    m.clear();
    for (const i of $.values()) i();
    E !== void 0 && clearTimeout(E), E = void 0, _ = !1;
    for (const i of v.splice(0)) clearTimeout(i);
    t.value = [];
  }
  function D() {
    t.value = t.value.filter((i) => i.status !== "done");
  }
  function U(i, d) {
    t.value = t.value.map((h) => h.key === i ? { ...h, ...d } : h);
  }
  function k(i) {
    return t.value.find((d) => d.key === i && d.targetKb === e());
  }
  function W(i) {
    return i.status === "error" && i.targetKb === e() && !i.needsFileSelection && (!!i.uuid || m.has(i.key));
  }
  function K() {
    for (const i of v.splice(0)) clearTimeout(i);
    for (const i of [2500, 8e3, 2e4]) v.push(setTimeout(() => n(!1), i));
  }
  function J() {
    const i = t.value.filter((d) => d.status === "done").length;
    o.value = i > 1 ? `Added ${i} items to the library.` : "Added to the library.";
  }
  function ue() {
    return t.value.some((i) => i.targetKb && We.includes(i.status));
  }
  function Z() {
    !_ || ue() || (_ = !1, E !== void 0 && clearTimeout(E), E = void 0, n(!1), K());
  }
  function Q(i, d, h = !1) {
    k(i) && (U(i, { status: "error", error: d, needsFileSelection: h }), Z());
  }
  function fe(i) {
    const d = t.value.find((h) => h.key === i);
    !d || d.status === "done" || (U(i, { status: "done", error: void 0 }), J(), _ = !0, ue() && E === void 0 && (E = setTimeout(() => {
      E = void 0, n(!1);
    }, 2500)), Z());
  }
  function H(i, d) {
    t.value = [...t.value, { key: b("q"), name: i, uuid: d, status: "done" }], J(), n(!0), K();
  }
  function B(i) {
    return !!i && typeof i == "object" && !Array.isArray(i);
  }
  function me(i) {
    const d = B(i) ? i : {};
    return String(d.topic || "");
  }
  function ee(i) {
    const d = B(i) ? i : {}, h = [
      d,
      B(d.data) ? d.data : null,
      B(d.payload) ? d.payload : null,
      B(d.detail) ? d.detail : null
    ].filter(Boolean);
    for (const g of h)
      if (typeof g.uuid == "string" && typeof g.status == "string") return g;
    return {};
  }
  function q(i, d) {
    if (!B(i)) return d;
    const h = i.details;
    return (B(h) ? [h.details, h.message, h.error, i.error] : [h, i.error]).find((C) => typeof C == "string" && !!C.trim()) || d;
  }
  function M(i) {
    return `/api/v1/uploads/${encodeURIComponent(i)}`;
  }
  async function T(i) {
    try {
      const { data: d } = await Y.get(M(i)), h = B(d?.upload) ? d.upload : B(d) ? d : {};
      if (h.uuid !== i || typeof h.status != "string") throw new Error(De);
      return h;
    } catch (d) {
      if (d?.response?.status === 404) return;
      throw d;
    }
  }
  function ae(i, d, h, g = !1) {
    if (!k(i)) return;
    m.delete(i), $.get(i)?.(), U(i, { status: "processing", error: void 0, needsFileSelection: !1 });
    const C = `upload:${d}`, F = [];
    let le, te = g;
    function z() {
      $.delete(i), le?.();
      for (const G of F) clearTimeout(G);
    }
    function ge(G, re = !1) {
      if ($.get(i) !== z || !k(i)) return;
      const Ne = String(G.status);
      Kn.includes(Ne) && (te = !1), Ke.includes(Ne) && (!te || re) ? (z(), Q(i, String(G.error || G.error_details || "File processing failed"))) : Ne === "completed" && (z(), fe(i));
    }
    async function Ie(G = !1) {
      try {
        const re = await T(d);
        re && ge(re, G);
      } catch {
      }
    }
    if ($.set(i, z), h && ge(h), !$.has(i)) return;
    const Fe = Xe("@message", (G) => {
      if (me(G) !== C) return;
      const re = ee(G);
      re.uuid === d && (g && re.status !== "completed" ? Ie() : ge(re));
    });
    typeof Fe == "function" && (le = Fe), h || Ie();
    for (const G of [1500, 5e3, 15e3]) F.push(setTimeout(() => {
      Ie(G === 15e3);
    }, G));
  }
  function Ae(i) {
    const d = i.meta || {};
    String(d.status || "") === "error" && (a.value = String(d.last_error || "Embedding failed"));
  }
  let ie = null, ve = 0;
  function Le(i) {
    const d = ++ve;
    if (ie && (ie(), ie = null), !i) return;
    const h = $t(i, Ae);
    if (d !== ve) {
      h && h();
      return;
    }
    ie = h;
  }
  we(() => e(), (i) => {
    Le(i);
  }, { immediate: !0 }), $e(() => {
    R(), ve++, ie && ie();
  });
  async function w(i, d, h, g = !1) {
    try {
      const C = await T(d);
      if (C) {
        ae(i, d, C);
        return;
      }
    } catch {
    }
    Q(i, h, g);
  }
  async function f(i, d, h, g) {
    U(i, { status: "uploading", error: void 0 });
    try {
      const C = new FormData();
      C.append("file", h), C.append("upload_token", g);
      const { data: F } = await Y.post("/api/v1/uploads", C, {
        headers: { "Content-Type": "multipart/form-data" }
      });
      F?.success && F.uuid === d ? ae(i, d) : await w(i, d, q(F, De));
    } catch (C) {
      const F = C?.response?.data, le = C?.response?.status, te = le === 400, z = q(F, C?.message || "Upload failed");
      te && m.delete(i), await w(
        i,
        d,
        te ? `${z}. Select this file again to start a new upload.` : z,
        te
      ), le === 401 && ne.handleError("auth-expired", C);
    }
  }
  async function y(i, d) {
    const h = m.get(i);
    if (h)
      try {
        const { data: g } = await Y.post(`/api/v1/knowledge/${encodeURIComponent(d)}/upload-token`);
        if (!k(i)) return;
        if (!g?.success || typeof g.upload_token != "string" || !g.upload_token || typeof g.upload_id != "string" || !g.upload_id) {
          Q(i, q(g, "Could not get an upload token and file ID"));
          return;
        }
        h.token = g.upload_token, U(i, { uuid: g.upload_id }), await f(i, g.upload_id, h.file, g.upload_token);
      } catch (g) {
        Q(i, q(g?.response?.data, g?.message || "Could not get an upload token")), g?.response?.status === 401 && ne.handleError("auth-expired", g);
      }
  }
  async function he(i) {
    const d = k(i);
    if (!d?.targetKb || !W(d)) return;
    const h = d.uuid;
    if (!h) {
      U(i, { status: "uploading", error: void 0 }), await y(i, d.targetKb);
      return;
    }
    U(i, { status: "retrying", error: void 0 });
    try {
      const g = await T(h);
      if (!k(i)) return;
      if (g)
        if (!Ke.includes(String(g.status)))
          ae(i, h, g);
        else {
          m.delete(i);
          const { data: C } = await Y.post(`${M(h)}/retry`);
          C?.success && C.upload_id === h ? ae(i, h, void 0, !0) : await w(i, h, C?.error || "Could not retry file processing");
        }
      else {
        const C = m.get(i);
        C?.token ? await f(i, h, C.file, C.token) : Q(i, "Upload not found. Select this file again to start a new upload.", !0);
      }
    } catch (g) {
      await w(i, h, g?.response?.data?.error || De), g?.response?.status === 401 && ne.handleError("auth-expired", g);
    }
  }
  function Re(i) {
    const d = e();
    if (d) {
      O();
      for (const h of Array.from(i)) {
        if (!Wn(h)) {
          a.value = qn;
          continue;
        }
        const g = b("f");
        m.set(g, { file: h }), t.value = [...t.value, { key: g, name: h.name, targetKb: d, status: "uploading" }], y(g, d);
      }
    }
  }
  function nt(i) {
    Re([i]);
  }
  async function ot(i = 100, d = 0) {
    const { data: h } = await Y.get(`/api/v1/uploads/list?limit=${i}&offset=${d}`), C = (Array.isArray(h?.uploads) ? h.uploads : []).map((F) => ({
      uuid: String(F.uuid),
      filename: String(F.filename || F.meta && F.meta.filename || F.uuid),
      mime_type: F.mime_type,
      size: F.size,
      status: F.status,
      created_at: F.created_at
    }));
    return { uploads: C, total: Number(h?.meta?.total ?? C.length) };
  }
  async function st(i, d) {
    const h = e();
    if (!(!h || !i.length)) {
      O(), s.value = !0;
      try {
        const { data: g } = await Y.post(`/api/v1/knowledge/${h}/ingest-upload`, {
          upload_ids: i.map((z) => z.uuid),
          ...d ? { reingest: !0 } : {}
        }, d ? { headers: { "Idempotency-Key": d } } : void 0);
        if (d && g?.reingest !== !0) {
          a.value = "Re-ingest requires an updated Knowledge service";
          return;
        }
        const C = Array.isArray(g?.results) ? g.results : [], F = (z) => i.find((ge) => ge.uuid === z)?.name || z;
        let le = !1;
        for (const z of C)
          z?.success && (le = !0, H(F(String(z.upload_id)), String(z.upload_id)));
        const te = d ? C.find((z) => z?.success === !1) : void 0;
        (te || !le) && (a.value = te?.error || g?.error || "Could not ingest the selected uploads");
      } catch (g) {
        a.value = g?.response?.data?.error || g?.message || "Ingest error", ne.handleError(g?.response?.status === 401 ? "auth-expired" : "other", g);
      } finally {
        s.value = !1;
      }
    }
  }
  async function at(i, d, h) {
    const g = e();
    if (!(!i.trim() || !g)) {
      O(), s.value = !0;
      try {
        const C = d.trim() ? { title: d.trim() } : void 0, { data: F } = await Y.post(`/api/v1/knowledge/${g}/ingest`, { content: i, content_type: h, metadata: C });
        F?.success ? H(d.trim() || "Pasted text") : a.value = F?.error || "Ingestion failed";
      } catch (C) {
        a.value = C?.response?.data?.error || C?.message || "Ingestion error", ne.handleError(C?.response?.status === 401 ? "auth-expired" : "other", C);
      } finally {
        s.value = !1;
      }
    }
  }
  async function it(i, d) {
    const h = e(), g = i.trim();
    if (!g || !h) return !1;
    O(), s.value = !0;
    try {
      const { data: C } = await Y.post(`/api/v1/kb10/${h}/documents`, {
        title: g,
        content: d,
        content_type: "text/markdown"
      });
      return C?.success ? (n(!0), K(), !0) : (a.value = C?.error || "Could not create document", !1);
    } catch (C) {
      return a.value = C?.response?.data?.error || C?.message || "Could not create document", ne.handleError(C?.response?.status === 401 ? "auth-expired" : "other", C), !1;
    } finally {
      s.value = !1;
    }
  }
  return {
    items: t,
    busy: I,
    okMsg: V(() => o.value),
    errMsg: V(() => a.value),
    reset: O,
    clearItems: R,
    clearDone: D,
    uploadFile: nt,
    uploadFiles: Re,
    canRetry: W,
    retryFile: he,
    listMyUploads: ot,
    ingestExistingUploads: st,
    ingestText: at,
    createDocument: it
  };
}
const Hn = /* @__PURE__ */ new Set(["http:", "https:", "mailto:"]), Xn = /^data:image\/(png|jpeg|jpg|gif|webp);base64,[a-z0-9+/=\s]+$/i;
function tt(e) {
  let n = "";
  for (let t = 0; t < e.length; t++) {
    const s = e.charCodeAt(t);
    s >= 32 && s !== 127 && (n += e[t]);
  }
  return n.trim();
}
function Jn(e) {
  const n = tt(e);
  if (!n) return !1;
  if (n.startsWith("#") || n.startsWith("/") && !n.startsWith("//")) return !0;
  const t = n.match(/^([a-z][a-z0-9+.-]*:)/i);
  return t ? Hn.has(t[1].toLowerCase()) : !n.startsWith("//");
}
function Qn(e) {
  const n = tt(e);
  if (!n) return !1;
  if (n.startsWith("/") && !n.startsWith("//")) return !0;
  if (n.toLowerCase().startsWith("data:")) return Xn.test(n);
  const t = n.match(/^([a-z][a-z0-9+.-]*:)/i);
  if (!t) return !n.startsWith("//");
  const s = t[1].toLowerCase();
  return s === "http:" || s === "https:";
}
function Yn(e) {
  if (!e) return "";
  let n = e.replace(/\r\n/g, `
`).replace(/\r/g, `
`);
  return n = n.replace(/<\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*>[\s\S]*?<\s*\/\s*\1\s*>/gi, ""), n = n.replace(/<\s*\/?\s*(script|iframe|object|embed|style|svg|math|form|base|meta|link)\b[^>]*\/?>/gi, ""), n = n.replace(/(<[a-z][^>]*?)\s+on[a-z]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, "$1"), n = n.replace(/!\[([^\]]*)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (t, s, o, a) => Qn(o) ? a ? `![${s}](${o} "${a}")` : `![${s}](${o})` : s ? `[blocked image: ${s}]` : ""), n = n.replace(/(^|[^!])\[([^\]]+)\]\(([^)\s]+)(?:\s+"([^"]*)")?\)/g, (t, s, o, a, u) => Jn(a) ? u ? `${s}[${o}](${a} "${u}")` : `${s}[${o}](${a})` : `${s}${o}`), n;
}
const Zn = { class: "ap" }, eo = {
  class: "ap-modes",
  role: "tablist"
}, to = ["aria-selected", "onClick"], no = {
  key: 0,
  class: "ap-msg err"
}, oo = {
  key: 1,
  class: "ap-pane"
}, so = ["accept"], ao = {
  key: 2,
  class: "ap-pane"
}, io = { class: "ap-form" }, lo = { class: "ap-field" }, ro = { class: "ap-field" }, co = { class: "ap-label-row" }, uo = {
  key: 0,
  class: "ap-count"
}, po = { class: "ap-actions" }, fo = { class: "ap-hint" }, mo = ["disabled"], vo = {
  key: 3,
  class: "ap-pane"
}, ho = { class: "ap-uploads-bar" }, bo = ["disabled"], yo = ["disabled"], go = {
  key: 0,
  class: "ap-uploads-state"
}, _o = {
  key: 1,
  class: "ap-uploads-state err"
}, ko = {
  key: 2,
  class: "ap-uploads-state"
}, wo = {
  key: 3,
  class: "ap-uploads"
}, $o = ["aria-pressed", "onClick"], xo = { class: "ap-upload-main" }, Co = { class: "ap-upload-name" }, So = { class: "ap-upload-meta" }, Eo = {
  key: 0,
  class: "mono"
}, Mo = { key: 1 }, To = {
  key: 4,
  class: "ap-pane"
}, Ao = { class: "ap-form" }, Lo = { class: "ap-grid2" }, Io = { class: "ap-field" }, No = ["placeholder"], Uo = { class: "ap-field" }, Oo = { class: "ap-field" }, Do = { class: "ap-label-row" }, Ro = {
  key: 0,
  class: "ap-count"
}, Fo = ["placeholder"], Po = { class: "ap-actions" }, Bo = { class: "ap-hint" }, zo = ["disabled"], jo = {
  key: 5,
  class: "ap-items"
}, qo = { class: "ap-items-h" }, Vo = { class: "ap-items-list" }, Wo = ["title"], Ko = { class: "ap-item-status" }, Go = ["aria-label", "onClick"], Ts = /* @__PURE__ */ X({
  __name: "AddPanel",
  props: {
    kbId: {},
    noun: {}
  },
  emits: ["changed"],
  setup(e, { emit: n }) {
    const t = e, s = n, o = Gn(() => t.kbId, (w) => s("changed", w)), a = N("file"), u = [
      { id: "file", label: "Upload files", icon: "tabler:cloud-upload" },
      { id: "doc", label: "New document", icon: "tabler:file-plus" },
      { id: "text", label: "Paste text", icon: "tabler:text-plus" },
      { id: "uploads", label: "My uploads", icon: "tabler:folder" }
    ], b = V(() => t.noun || "content");
    function m(w) {
      o.reset(), a.value = w, w === "uploads" && ue();
    }
    const $ = N(null), v = N(!1);
    function E() {
      $.value?.click();
    }
    function _(w) {
      const f = w.target.files;
      f?.length && o.uploadFiles(f), $.value && ($.value.value = "");
    }
    function I(w) {
      w.preventDefault(), v.value = !1;
      const f = w.dataTransfer?.files;
      f?.length && o.uploadFiles(f);
    }
    const O = N([]), R = N(!1), D = N(""), U = N(""), k = N({}), W = N(), K = V(() => {
      const w = U.value.trim().toLowerCase();
      return w ? O.value.filter((f) => f.filename.toLowerCase().includes(w)) : O.value;
    }), J = V(() => Object.values(k.value).filter(Boolean).length);
    async function ue() {
      R.value = !0, D.value = "";
      try {
        const { uploads: w } = await o.listMyUploads(200, 0);
        O.value = w;
      } catch (w) {
        D.value = w?.message || "Could not load your uploads";
      } finally {
        R.value = !1;
      }
    }
    function Z(w) {
      k.value = { ...k.value, [w]: !k.value[w] };
    }
    async function Q(w = !1) {
      const f = O.value.filter((y) => k.value[y.uuid]).map((y) => ({ uuid: y.uuid, name: y.filename }));
      if (f.length) {
        if (w) {
          const y = JSON.stringify([t.kbId, ...f.map(({ uuid: he }) => he)]);
          W.value?.selection !== y && (W.value = { selection: y, key: crypto.randomUUID() }), await o.ingestExistingUploads(f, W.value.key);
        } else
          await o.ingestExistingUploads(f);
        o.errMsg.value || (k.value = {}, W.value = void 0);
      }
    }
    function fe(w) {
      return !w || w <= 0 ? "" : w < 1024 ? `${w} B` : w < 1024 * 1024 ? `${(w / 1024).toFixed(0)} KB` : `${(w / 1024 / 1024).toFixed(1)} MB`;
    }
    const H = N(""), B = N("");
    async function me() {
      const w = H.value.trim();
      if (!w || o.busy.value) return;
      await o.createDocument(w, Yn(B.value)) && (H.value = "", B.value = "");
    }
    const ee = N(""), q = N(""), M = N("text/plain"), T = V(() => q.value.length);
    async function ae() {
      q.value.trim() && (await o.ingestText(q.value, ee.value, M.value), o.errMsg.value || (q.value = "", ee.value = ""));
    }
    const Ae = {
      uploading: "Uploading…",
      processing: "Processing…",
      retrying: "Retrying…",
      done: "Added",
      error: "Failed"
    };
    function ie(w) {
      return w === "done" ? "tabler:circle-check" : w === "error" ? "tabler:alert-circle" : "tabler:loader-2";
    }
    const ve = V(() => [
      ...o.items.value.filter((w) => w.status === "error"),
      ...o.items.value.filter((w) => w.status !== "error")
    ]), Le = V(() => o.items.value.some((w) => w.status === "done"));
    return He(() => {
      a.value === "uploads" && ue();
    }), we(() => t.kbId, () => {
      o.clearItems(), o.reset();
    }), (w, f) => (c(), p("div", Zn, [
      r("div", eo, [
        (c(), p(se, null, de(u, (y) => r("button", {
          key: y.id,
          class: j(["ap-mode", { on: a.value === y.id }]),
          role: "tab",
          "aria-selected": a.value === y.id,
          onClick: (he) => m(y.id)
        }, [
          S(l(L), {
            icon: y.icon,
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          r("span", null, x(y.label), 1)
        ], 10, to)), 64))
      ]),
      l(o).errMsg.value ? (c(), p("div", no, [
        S(l(L), { icon: "tabler:alert-circle" }),
        P(x(l(o).errMsg.value), 1)
      ])) : A("", !0),
      a.value === "file" ? (c(), p("section", oo, [
        r("input", {
          ref_key: "fileInput",
          ref: $,
          type: "file",
          class: "ap-file",
          multiple: "",
          accept: l(jn),
          onChange: _
        }, null, 40, so),
        r("button", {
          type: "button",
          class: j(["ap-drop", { over: v.value }]),
          onClick: E,
          onDragover: f[0] || (f[0] = ce((y) => v.value = !0, ["prevent"])),
          onDragleave: f[1] || (f[1] = (y) => v.value = !1),
          onDrop: I
        }, [
          S(l(L), {
            icon: "tabler:cloud-upload",
            class: "ap-drop-ico",
            "aria-hidden": "true"
          }),
          f[11] || (f[11] = r("span", { class: "ap-drop-t" }, "Drop files or click to browse", -1)),
          f[12] || (f[12] = r("span", { class: "ap-drop-s" }, "Upload several at once — PDF, Word, Excel, PowerPoint, and plain text.", -1))
        ], 34)
      ])) : a.value === "doc" ? (c(), p("section", ao, [
        r("div", io, [
          r("div", lo, [
            f[13] || (f[13] = r("label", {
              class: "ap-label",
              for: "ap-doc-title"
            }, "Title", -1)),
            be(r("input", {
              id: "ap-doc-title",
              "onUpdate:modelValue": f[2] || (f[2] = (y) => H.value = y),
              class: "ap-input",
              type: "text",
              placeholder: "Give this document a title",
              autocomplete: "off",
              maxlength: "240"
            }, null, 512), [
              [_e, H.value]
            ])
          ]),
          r("div", ro, [
            r("div", co, [
              f[14] || (f[14] = r("label", {
                class: "ap-label",
                for: "ap-doc-body"
              }, "Markdown content", -1)),
              B.value.length ? (c(), p("span", uo, x(B.value.length.toLocaleString()) + " chars", 1)) : A("", !0)
            ]),
            be(r("textarea", {
              id: "ap-doc-body",
              "onUpdate:modelValue": f[3] || (f[3] = (y) => B.value = y),
              class: "ap-textarea",
              rows: "12",
              placeholder: `# Heading

Write your document in Markdown…`
            }, null, 512), [
              [_e, B.value]
            ])
          ]),
          r("div", po, [
            r("span", fo, [
              S(l(L), {
                icon: "tabler:history",
                "aria-hidden": "true"
              }),
              f[15] || (f[15] = P(" Versioned automatically and indexed incrementally.", -1))
            ]),
            r("button", {
              class: "ap-submit",
              disabled: !H.value.trim() || l(o).busy.value,
              onClick: me
            }, [
              S(l(L), {
                icon: l(o).busy.value ? "tabler:loader-2" : "tabler:file-plus",
                class: j(l(o).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              P(" " + x(l(o).busy.value ? "Creating…" : "Create document"), 1)
            ], 8, mo)
          ])
        ])
      ])) : a.value === "uploads" ? (c(), p("section", vo, [
        r("div", ho, [
          be(r("input", {
            "onUpdate:modelValue": f[4] || (f[4] = (y) => U.value = y),
            class: "ap-input",
            type: "text",
            placeholder: "Filter your uploads…",
            autocomplete: "off"
          }, null, 512), [
            [_e, U.value]
          ]),
          r("button", {
            class: "ap-submit",
            disabled: !J.value || l(o).busy.value,
            onClick: f[5] || (f[5] = (y) => Q())
          }, [
            S(l(L), {
              icon: l(o).busy.value ? "tabler:loader-2" : "tabler:plus",
              class: j(l(o).busy.value && "spin"),
              "aria-hidden": "true"
            }, null, 8, ["icon", "class"]),
            P(" " + x(J.value ? `Add ${J.value} selected` : "Add selected"), 1)
          ], 8, bo),
          r("button", {
            class: "ap-submit",
            disabled: !J.value || l(o).busy.value,
            onClick: f[6] || (f[6] = (y) => Q(!0))
          }, [
            S(l(L), {
              icon: "tabler:refresh",
              "aria-hidden": "true"
            }),
            f[16] || (f[16] = P(" Re-ingest selected ", -1))
          ], 8, yo)
        ]),
        R.value ? (c(), p("div", go, [
          S(l(L), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          f[17] || (f[17] = P(" Loading your uploads…", -1))
        ])) : D.value ? (c(), p("div", _o, [
          S(l(L), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          P(" " + x(D.value), 1)
        ])) : K.value.length ? (c(), p("ul", wo, [
          (c(!0), p(se, null, de(K.value, (y) => (c(), p("li", {
            key: y.uuid
          }, [
            r("button", {
              type: "button",
              class: j(["ap-upload", { on: k.value[y.uuid] }]),
              "aria-pressed": !!k.value[y.uuid],
              onClick: (he) => Z(y.uuid)
            }, [
              S(l(L), {
                class: "ap-upload-check",
                icon: k.value[y.uuid] ? "tabler:square-check" : "tabler:square",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              S(l(L), {
                class: "ap-upload-ico",
                icon: "tabler:file-text",
                "aria-hidden": "true"
              }),
              r("span", xo, [
                r("span", Co, x(y.filename), 1),
                r("span", So, [
                  y.mime_type ? (c(), p("span", Eo, x(y.mime_type), 1)) : A("", !0),
                  fe(y.size) ? (c(), p("span", Mo, x(fe(y.size)), 1)) : A("", !0)
                ])
              ])
            ], 10, $o)
          ]))), 128))
        ])) : (c(), p("div", ko, [
          S(l(L), {
            icon: "tabler:folder-off",
            "aria-hidden": "true"
          }),
          f[18] || (f[18] = P(" No uploads found.", -1))
        ]))
      ])) : (c(), p("section", To, [
        r("div", Ao, [
          r("div", Lo, [
            r("div", Io, [
              f[19] || (f[19] = r("label", {
                class: "ap-label",
                for: "ap-title"
              }, [
                P("Title "),
                r("span", { class: "ap-opt" }, "optional")
              ], -1)),
              be(r("input", {
                id: "ap-title",
                "onUpdate:modelValue": f[7] || (f[7] = (y) => ee.value = y),
                class: "ap-input",
                type: "text",
                placeholder: `Give this ${b.value} a title`,
                autocomplete: "off"
              }, null, 8, No), [
                [_e, ee.value]
              ])
            ]),
            r("div", Uo, [
              f[21] || (f[21] = r("label", {
                class: "ap-label",
                for: "ap-format"
              }, "Format", -1)),
              be(r("select", {
                id: "ap-format",
                "onUpdate:modelValue": f[8] || (f[8] = (y) => M.value = y),
                class: "ap-input"
              }, [...f[20] || (f[20] = [
                r("option", { value: "text/plain" }, "Plain text", -1),
                r("option", { value: "text/markdown" }, "Markdown", -1),
                r("option", { value: "text/html" }, "HTML", -1)
              ])], 512), [
                [ct, M.value]
              ])
            ])
          ]),
          r("div", Oo, [
            r("div", Do, [
              f[22] || (f[22] = r("label", {
                class: "ap-label",
                for: "ap-content"
              }, "Content", -1)),
              T.value ? (c(), p("span", Ro, x(T.value.toLocaleString()) + " chars", 1)) : A("", !0)
            ]),
            be(r("textarea", {
              id: "ap-content",
              "onUpdate:modelValue": f[9] || (f[9] = (y) => q.value = y),
              class: "ap-textarea",
              rows: "12",
              placeholder: `Paste or write the ${b.value} to add to this knowledge base…`
            }, null, 8, Fo), [
              [_e, q.value]
            ])
          ]),
          r("div", Po, [
            r("span", Bo, [
              S(l(L), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              f[23] || (f[23] = P(" Content is chunked and embedded automatically.", -1))
            ]),
            r("button", {
              class: "ap-submit",
              disabled: !q.value.trim() || l(o).busy.value,
              onClick: ae
            }, [
              S(l(L), {
                icon: l(o).busy.value ? "tabler:loader-2" : "tabler:upload",
                class: j(l(o).busy.value && "spin"),
                "aria-hidden": "true"
              }, null, 8, ["icon", "class"]),
              P(" " + x(l(o).busy.value ? "Adding…" : "Add to knowledge base"), 1)
            ], 8, zo)
          ])
        ])
      ])),
      ve.value.length ? (c(), p("div", jo, [
        r("div", qo, [
          f[24] || (f[24] = r("span", null, "Progress", -1)),
          Le.value && !l(o).busy.value ? (c(), p("button", {
            key: 0,
            type: "button",
            class: "ap-items-clear",
            onClick: f[10] || (f[10] = (y) => l(o).clearDone())
          }, "Clear done")) : A("", !0)
        ]),
        r("ul", Vo, [
          (c(!0), p(se, null, de(ve.value, (y) => (c(), p("li", {
            key: y.key,
            class: j(["ap-item", y.status])
          }, [
            S(l(L), {
              class: j(["ap-item-ic", !["done", "error"].includes(y.status) && "spin"]),
              icon: ie(y.status),
              "aria-hidden": "true"
            }, null, 8, ["class", "icon"]),
            r("span", {
              class: "ap-item-name",
              title: y.name
            }, x(y.name), 9, Wo),
            r("span", Ko, x(y.error || Ae[y.status]), 1),
            l(o).canRetry(y) ? (c(), p("button", {
              key: 0,
              type: "button",
              class: "ap-items-clear ap-item-retry",
              "aria-label": `Retry ${y.name}`,
              onClick: (he) => l(o).retryFile(y.key)
            }, "Retry", 8, Go)) : A("", !0)
          ], 2))), 128))
        ])
      ])) : A("", !0)
    ]));
  }
});
export {
  ss as A,
  as as B,
  ht as C,
  is as D,
  ts as E,
  ls as F,
  Ue as G,
  dt as H,
  us as I,
  ms as J,
  vs as K,
  os as L,
  ye as N,
  ws as _,
  _s as a,
  Cs as b,
  Zo as c,
  Te as d,
  Ve as e,
  ys as f,
  hs as g,
  Ss as h,
  es as i,
  Ms as j,
  ks as k,
  Es as l,
  $s as m,
  Yo as n,
  Ts as o,
  xs as p,
  yt as q,
  bs as r,
  $t as s,
  ds as t,
  gs as u,
  ps as v,
  ns as w,
  cs as x,
  fs as y,
  rs as z
};
