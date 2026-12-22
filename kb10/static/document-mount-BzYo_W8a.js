import { ref as k, computed as C, onBeforeUnmount as he, watch as ne, defineComponent as ye, openBlock as l, createElementBlock as u, createElementVNode as c, createTextVNode as N, toDisplayString as h, createCommentVNode as p, renderSlot as Te, createBlock as R, Transition as Me, withCtx as X, withModifiers as Oe, normalizeClass as ve, createVNode as w, unref as e, nextTick as xe, Fragment as Z, renderList as pe, onMounted as Pe } from "vue";
import { Icon as V } from "@iconify/vue";
import { api as oe, host as ke, loadByTagName as Be } from "@wippy-fe/proxy";
import { u as qe, a as Ue } from "./wc-runtime-CuuaQDIp.js";
import { s as Ve, E as we, i as $e, f as je, c as ze, _ as ue, u as We, a as Xe, n as de, b as Fe, d as Ee, e as Ke, g as Ae, h as me, j as He, k as Ge, l as Je, m as Qe, o as Ye, p as Ze } from "./AddPanel.vue_vue_type_script_setup_true_lang-BUgbeRKR.js";
import { _ as Ce } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const Ne = {
  "text/markdown": "MD",
  "text/plain": "TXT",
  "text/html": "HTML",
  "text/csv": "CSV",
  "application/json": "JSON",
  "application/pdf": "PDF",
  "application/msword": "DOC",
  "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "DOCX",
  "application/vnd.ms-excel": "XLS",
  "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": "XLSX",
  "application/vnd.ms-powerpoint": "PPT",
  "application/vnd.openxmlformats-officedocument.presentationml.presentation": "PPTX"
};
function et(o) {
  const n = o.content_type || "";
  if (Ne[n]) return Ne[n];
  const d = o.metadata || {}, i = String(d.filename || d.source_url || d.title || ""), $ = i.lastIndexOf(".");
  if ($ > 0 && $ < i.length - 1) {
    const g = i.slice($ + 1).split(/[?#]/)[0];
    if (g.length <= 5) return g.toUpperCase();
  }
  return d.source_url ? "URL" : n.startsWith("image/") ? "IMG" : "DOC";
}
function Ie(o) {
  const n = o.content_type || "";
  return (o.metadata || {}).source_url ? "tabler:world" : n === "application/pdf" ? "tabler:file-type-pdf" : n === "text/markdown" ? "tabler:markdown" : n === "text/csv" || n.includes("spreadsheet") || n.includes("excel") ? "tabler:table" : n === "application/json" ? "tabler:json" : n.includes("word") || n.includes("document") ? "tabler:file-text" : n.includes("presentation") || n.includes("powerpoint") ? "tabler:presentation" : n === "text/html" ? "tabler:file-code" : n.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function Se(o) {
  if (!o) return "";
  const n = new Date(o), d = n.getTime();
  if (Number.isNaN(d)) return "";
  const i = Date.now() - d, $ = Math.round(i / 1e3);
  if ($ < 45) return "just now";
  const g = Math.round($ / 60);
  if (g < 60) return `${g}m ago`;
  const m = Math.round(g / 60);
  if (m < 24) return `${m}h ago`;
  const v = Math.round(m / 24);
  return v < 7 ? `${v}d ago` : n.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function tt(o) {
  if (!o) return "";
  const n = new Date(o);
  return Number.isNaN(n.getTime()) ? "" : n.toLocaleString(void 0, {
    year: "numeric",
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit"
  });
}
function nt(o) {
  const n = o.metadata || {}, d = n.contextual_prefix_chunks, i = n.contextual_prefix_total_chunks;
  return !Number.isInteger(d) || !Number.isInteger(i) || d < 0 || i < 0 || d > i ? null : { prefixed: d, total: i };
}
const at = 400;
function lt(o, n = {}) {
  const d = k(!1), i = k(""), $ = k(""), g = k(!1), m = k([]), v = k(0), T = k(50), O = k(0), P = C(() => Math.max(1, Math.ceil(O.value / T.value))), L = C(() => v.value > 0), J = C(() => v.value < P.value - 1), E = k({}), H = 2e4, S = /* @__PURE__ */ new Map(), Q = /* @__PURE__ */ new Map();
  function se(t) {
    const a = { ...E.value };
    delete a[t], E.value = a;
    const _ = S.get(t);
    _ && (clearTimeout(_), S.delete(t)), Q.delete(t);
  }
  const F = m;
  function ee(t) {
    return F.value.find((a) => a.id === t);
  }
  let K = 0, B = !1;
  async function j() {
    const t = o();
    if (!t || B) return;
    const a = ++K;
    d.value = !0, i.value = "";
    try {
      const _ = v.value * T.value, x = n.includeIndexing ? "&include_indexing=true" : "", b = n.scope?.(), ce = b ? `scope=${b}` : "node_type=document", { data: W } = await oe.get(`/api/v1/kb10/${t}/browse?${ce}&limit=${T.value}&offset=${_}${x}`);
      if (a !== K || o() !== t) return;
      if (!W?.success) {
        i.value = W?.error && $e(W.error) ? we : W?.error || "Could not load contents";
        return;
      }
      return m.value = W.nodes || [], O.value = Number(W.total) || 0, $.value = je(W.pending_source), g.value = W.pending_source?.retrying === !0, !0;
    } catch (_) {
      if (a !== K) return;
      const x = _?.response?.data?.error || _?.message || "could not load contents";
      i.value = $e(x) ? we : x, ke.handleError(_?.response?.status === 401 ? "auth-expired" : "other", _);
    } finally {
      a === K && (d.value = !1);
    }
  }
  function ae(t) {
    const a = Math.max(0, Math.min(t, P.value - 1));
    a !== v.value && (v.value = a, te(), j());
  }
  function fe() {
    J.value && ae(v.value + 1);
  }
  function ie() {
    L.value && ae(v.value - 1);
  }
  async function q(t) {
    const a = o();
    if (!a || E.value[t.id]) return !1;
    const _ = ze(t);
    Q.set(t.id, { kbId: a, scope: n.scope?.() }), E.value = { ...E.value, [t.id]: !0 };
    let x = !1;
    try {
      const { data: b } = await oe.delete(`/api/v1/knowledge/${a}/content`, { data: _ });
      b?.success ? (x = !0, i.value = "Delete queued. The row clears once indexing catches up.") : i.value = b?.error || "could not queue delete";
    } catch (b) {
      i.value = b?.response?.data?.error || b?.message || "could not queue delete", ke.handleError(b?.response?.status === 401 ? "auth-expired" : "other", b);
    } finally {
      if (!x)
        se(t.id);
      else {
        const b = t.id;
        S.set(b, setTimeout(() => {
          E.value[b] && (se(b), i.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, H));
      }
    }
    return x;
  }
  function Y() {
    const t = Object.keys(E.value);
    if (t.length === 0) return;
    const a = new Set(m.value.map((x) => x.id)), _ = t.filter((x) => {
      const b = Q.get(x);
      return b?.kbId === o() && b.scope === n.scope?.() && !a.has(x);
    });
    if (_.length) {
      for (const x of _) se(x);
      Object.keys(E.value).length || (i.value = ""), n.onChanged?.();
    }
  }
  let U, G = !1, le = !1;
  function te() {
    U !== void 0 && clearTimeout(U), U = void 0, le = !1;
  }
  function I() {
    if (!(!o() || B)) {
      if (G) {
        le = !0;
        return;
      }
      U === void 0 && (U = setTimeout(async () => {
        U = void 0, G = !0;
        try {
          await j() && Y();
        } finally {
          G = !1;
          const t = le;
          le = !1, t && I();
        }
      }, at));
    }
  }
  function M() {
    B = !0, te(), K++, d.value = !1, S.forEach((t) => clearTimeout(t)), S.clear(), Q.clear(), E.value = {};
  }
  let A = null, z = 0;
  function y(t) {
    const a = ++z;
    if (B = !1, A && (A(), A = null), !t) return;
    const _ = Ve(
      t,
      () => {
        a === z && I();
      },
      () => {
        a === z && M();
      }
    );
    if (a !== z) {
      _ && _();
      return;
    }
    A = _;
  }
  return he(() => {
    z++, te(), K++, A && A(), S.forEach((t) => clearTimeout(t)), S.clear();
  }), ne([o, () => n.scope?.()], ([t], [a]) => {
    te(), v.value = 0, O.value = 0, m.value = [], $.value = "", g.value = !1, t !== a && y(t), j();
  }, { immediate: !0 }), {
    loading: d,
    notice: i,
    indexingNotice: $,
    indexingRetrying: g,
    nodes: m,
    documents: F,
    deleting: E,
    load: j,
    reload: j,
    remove: q,
    findDoc: ee,
    page: v,
    pageSize: T,
    total: O,
    pageCount: P,
    hasPrev: L,
    hasNext: J,
    next: fe,
    prev: ie,
    goToPage: ae,
    scheduleRefresh: I
  };
}
const ot = 2;
function st(o) {
  const n = k(null), d = k("");
  let i = 0;
  async function $() {
    const m = o(), v = ++i;
    if (n.value = null, d.value = "", !!m)
      try {
        const { data: T } = await oe.get(`/api/v1/knowledge/${encodeURIComponent(m)}`);
        if (v !== i) return;
        if (!T?.success || typeof T.access_level != "number") {
          d.value = T?.error || "Could not read your access to this knowledge base";
          return;
        }
        n.value = T.access_level;
      } catch (T) {
        if (v !== i) return;
        d.value = T?.response?.data?.error || T?.message || "Could not read your access to this knowledge base", ke.handleError(T?.response?.status === 401 ? "auth-expired" : "other", T);
      }
  }
  ne(o, () => {
    $();
  }, { immediate: !0 });
  const g = C(() => n.value !== null && (n.value & ot) !== 0);
  return { accessLevel: n, canWrite: g, error: d };
}
const it = { class: "kx-railhead" }, rt = { class: "kx-railhead-title" }, ut = { key: 0 }, dt = { class: "kx-railhead-acts" }, ct = /* @__PURE__ */ ye({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(o) {
    return (n, d) => (l(), u("div", it, [
      c("span", rt, [
        N(h(o.title), 1),
        o.count !== void 0 ? (l(), u("b", ut, h(o.count), 1)) : p("", !0)
      ]),
      c("div", dt, [
        Te(n.$slots, "actions")
      ])
    ]));
  }
}), vt = ["aria-label"], ft = { class: "kx-modal-h" }, mt = { class: "kx-modal-h-ico" }, pt = { class: "kx-modal-h-text" }, kt = { class: "kx-modal-h-title" }, ht = {
  key: 0,
  class: "kx-modal-h-sub"
}, yt = { class: "kx-modal-body" }, bt = { class: "kx-modal-foot" }, gt = /* @__PURE__ */ ye({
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
  setup(o, { emit: n }) {
    const d = o, i = n;
    function $(g) {
      g.key === "Escape" && !d.busy && i("cancel");
    }
    return ne(() => d.open, (g) => {
      g ? window.addEventListener("keydown", $) : window.removeEventListener("keydown", $);
    }), he(() => window.removeEventListener("keydown", $)), (g, m) => (l(), R(Me, { name: "kx-modal" }, {
      default: X(() => [
        o.open ? (l(), u("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: m[3] || (m[3] = Oe((v) => !o.busy && i("cancel"), ["self"]))
        }, [
          c("div", {
            class: ve(["kx-modal", { danger: o.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": o.title
          }, [
            c("div", ft, [
              c("span", mt, [
                w(e(V), {
                  icon: o.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              c("span", pt, [
                c("span", kt, h(o.title), 1),
                o.subtitle ? (l(), u("span", ht, h(o.subtitle), 1)) : p("", !0)
              ]),
              w(ue, {
                icon: "tabler:x",
                label: "Close",
                disabled: o.busy,
                onClick: m[0] || (m[0] = (v) => i("cancel"))
              }, null, 8, ["disabled"])
            ]),
            c("div", yt, [
              Te(g.$slots, "default")
            ]),
            c("div", bt, [
              w(Ce, {
                variant: "ghost",
                disabled: o.busy,
                onClick: m[1] || (m[1] = (v) => i("cancel"))
              }, {
                default: X(() => [
                  N(h(o.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              w(Ce, {
                variant: o.danger ? "danger" : "primary",
                loading: o.busy,
                disabled: o.busy,
                onClick: m[2] || (m[2] = (v) => i("confirm"))
              }, {
                default: X(() => [
                  N(h(o.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, vt)
        ])) : p("", !0)
      ]),
      _: 3
    }));
  }
}), _t = { class: "dr" }, xt = { class: "dr-head" }, wt = { class: "dr-badge" }, $t = { class: "dr-head-body" }, Ct = { class: "dr-head-top" }, Nt = { class: "dr-title" }, Tt = { class: "dr-facts" }, Et = {
  key: 0,
  class: "dr-fact"
}, It = {
  key: 1,
  class: "dr-fact"
}, St = ["title"], Dt = ["href"], Rt = {
  key: 0,
  class: "dr-state err",
  role: "status"
}, Lt = { key: 0 }, Mt = {
  key: 1,
  class: "dr-skel"
}, Ot = {
  key: 2,
  class: "dr-state err"
}, Pt = {
  key: 0,
  class: "dr-doc"
}, Bt = { class: "dr-doc-main" }, qt = ["content-type", "source", "filename"], Ut = {
  key: 0,
  class: "dr-clamp-fade",
  "aria-hidden": "true"
}, Vt = ["aria-expanded"], jt = {
  key: 3,
  class: "dr-state"
}, zt = {
  key: 1,
  class: "dr-chunks"
}, Wt = {
  key: 0,
  class: "dr-state"
}, Xt = ["aria-expanded", "onClick"], Ft = { class: "dr-chunk-n" }, Kt = { class: "dr-chunk-label" }, At = {
  key: 0,
  class: "dr-chunk-cx"
}, Ht = 720, Gt = /* @__PURE__ */ ye({
  __name: "DocReader",
  props: {
    kbId: {},
    node: {}
  },
  setup(o) {
    const n = o, d = k(!1), i = k(""), $ = k(""), g = k(""), m = k([]), v = k(0), T = k(""), O = k("read"), P = k(!1), L = k({});
    function J(y) {
      return String((y.metadata || {}).contextual_prefix || "");
    }
    const E = C(() => n.node.metadata || {}), H = C(() => E.value.status === "failed"), S = C(() => typeof E.value.error == "string" ? E.value.error.trim() : ""), Q = C(() => E.value.source_url), se = C(() => g.value || n.node.content_type || "text/markdown"), F = C(() => String(E.value.original_mime_type || E.value.source_mime || "")), ee = C(() => We(E.value) ? Xe(F.value || n.node.content_type || "") : !1), K = C(() => `/api/v1/kb10/${n.kbId}/nodes/${n.node.id}/source`), B = C(() => String(E.value.filename || E.value.original_filename || "")), j = C(() => $.value ? $.value : m.value.map((y) => y.content).filter(Boolean).join(`

`)), ae = C(() => {
      const y = j.value.trim();
      return y ? y.split(/\s+/).length : 0;
    });
    function fe() {
      ee.value && (P.value = !P.value);
    }
    const ie = k(null), q = k(!1), Y = k(!1);
    function U() {
      const y = ie.value;
      if (!y) {
        Y.value = !1;
        return;
      }
      Y.value = y.scrollHeight - Ht > 24;
    }
    let G = null;
    function le() {
      G?.disconnect();
      const y = ie.value;
      y && (G = new ResizeObserver(() => U()), G.observe(y), xe(U));
    }
    const te = C(() => Y.value && !q.value);
    let I = 0;
    async function M() {
      if (!n.kbId || !n.node?.id) return;
      const y = ++I;
      d.value = !0, i.value = "", $.value = "", g.value = "", m.value = [], v.value = 0, T.value = "", O.value = "read", L.value = {}, q.value = !1, Y.value = !1;
      try {
        const [{ data: t }, { data: a }, { data: _ }] = await Promise.all([
          oe.get(`/api/v1/kb10/${n.kbId}/browse?node_id=${n.node.id}`),
          oe.get(`/api/v1/kb10/${n.kbId}/browse?parent_id=${n.node.id}&node_type=chunk&include_content=true&limit=200`),
          oe.get(`/api/v1/kb10/${n.kbId}/browse?parent_id=${n.node.id}&node_type=summary&include_content=true&limit=1`)
        ]);
        if (y !== I) return;
        if (t?.success && t.node && ($.value = String(t.node.content || ""), g.value = String(t.node.content_type || "")), a?.success) {
          if (!Number.isInteger(a.total) || a.total < 0) throw new Error("Invalid chunk total");
          v.value = a.total;
          const x = a.nodes;
          if (m.value = x.filter((b) => b.node_type === "chunk").sort((b, ce) => Number((b.metadata || {}).index ?? (b.metadata || {}).chunk_index ?? 0) - Number((ce.metadata || {}).index ?? (ce.metadata || {}).chunk_index ?? 0)), !_?.success) throw new Error(_?.error || "could not load summary");
          T.value = _.nodes[0]?.content || "", $.value || ($.value = T.value || n.node.content || "");
        }
        !t?.success && !a?.success && (i.value = t?.error || a?.error || "could not load document");
      } catch (t) {
        if (y !== I) return;
        i.value = t?.response?.data?.error || t?.message || "could not load document", ke.handleError(t?.response?.status === 401 ? "auth-expired" : "other", t);
      } finally {
        y === I && (d.value = !1);
      }
    }
    const A = C(() => [
      { id: "read", label: "Read", icon: "tabler:book-2" },
      { id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: v.value || void 0 }
    ]);
    function z(y) {
      L.value = { ...L.value, [y.id]: !L.value[y.id] };
    }
    return ne([j, O, d], () => {
      O.value === "read" && !d.value && xe(le);
    }), ne(ee, (y) => {
      y || (P.value = !1);
    }), ne(() => n.node?.id, () => M(), { immediate: !0 }), he(() => {
      G?.disconnect();
    }), (y, t) => (l(), u("div", _t, [
      c("header", xt, [
        c("span", wt, [
          w(e(V), {
            icon: e(Ie)(o.node),
            "aria-hidden": "true"
          }, null, 8, ["icon"])
        ]),
        c("div", $t, [
          c("div", Ct, [
            c("h2", Nt, h(e(de)(o.node)), 1),
            ee.value ? (l(), R(e(Fe), {
              key: 0,
              class: ve(["dr-orig-btn", { on: P.value }]),
              label: P.value ? "Hide original" : "View original",
              onOpen: fe
            }, null, 8, ["class", "label"])) : p("", !0)
          ]),
          c("div", Tt, [
            v.value ? (l(), u("span", Et, [
              w(e(V), { icon: "tabler:layout-grid" }),
              N(h(v.value.toLocaleString()) + " chunks", 1)
            ])) : p("", !0),
            ae.value ? (l(), u("span", It, [
              w(e(V), { icon: "tabler:align-left" }),
              N(h(ae.value.toLocaleString()) + " words", 1)
            ])) : p("", !0),
            o.node.created_at ? (l(), u("span", {
              key: 2,
              class: "dr-fact",
              title: e(tt)(o.node.created_at)
            }, [
              w(e(V), { icon: "tabler:clock" }),
              N(h(e(Se)(o.node.created_at)), 1)
            ], 8, St)) : p("", !0),
            Q.value ? (l(), u("a", {
              key: 3,
              class: "dr-fact link",
              href: Q.value,
              target: "_blank",
              rel: "noopener"
            }, [
              w(e(V), { icon: "tabler:external-link" }),
              t[3] || (t[3] = N("Source", -1))
            ], 8, Dt)) : p("", !0)
          ])
        ])
      ]),
      H.value ? (l(), u("div", Rt, [
        w(e(V), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        c("span", null, [
          t[4] || (t[4] = N("Indexing failed", -1)),
          S.value ? (l(), u("span", Lt, ": " + h(S.value), 1)) : p("", !0)
        ])
      ])) : p("", !0),
      w(e(Ee), {
        tabs: A.value,
        active: O.value,
        onSelect: t[0] || (t[0] = (a) => O.value = a)
      }, null, 8, ["tabs", "active"]),
      d.value ? (l(), u("div", Mt, [
        (l(), u(Z, null, pe(6, (a) => c("div", {
          key: a,
          class: "dr-skel-line"
        })), 64))
      ])) : i.value ? (l(), u("div", Ot, [
        w(e(V), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        N(" " + h(i.value), 1)
      ])) : (l(), u(Z, { key: 3 }, [
        O.value === "read" ? (l(), u("div", Pt, [
          c("div", Bt, [
            T.value ? (l(), R(e(Ke), {
              key: 0,
              text: T.value
            }, null, 8, ["text"])) : p("", !0),
            j.value ? (l(), u("div", {
              key: 1,
              class: ve(["dr-clamp", { clamped: te.value }])
            }, [
              c("div", {
                ref_key: "bodyRef",
                ref: ie,
                class: "dr-clamp-inner"
              }, [
                c("wc-resource-view", {
                  class: "dr-rv",
                  "content-type": se.value,
                  source: j.value,
                  filename: B.value
                }, null, 8, qt)
              ], 512),
              te.value ? (l(), u("div", Ut)) : p("", !0)
            ], 2)) : p("", !0),
            Y.value ? (l(), u("button", {
              key: 2,
              type: "button",
              class: "dr-more",
              "aria-expanded": q.value,
              onClick: t[1] || (t[1] = (a) => q.value = !q.value)
            }, [
              w(e(V), {
                icon: q.value ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              N(" " + h(q.value ? "Show less" : "Show more"), 1)
            ], 8, Vt)) : p("", !0),
            !j.value && !H.value ? (l(), u("div", jt, [
              w(e(V), {
                icon: "tabler:file-off",
                "aria-hidden": "true"
              }),
              t[5] || (t[5] = N(" No readable content was indexed for this document.", -1))
            ])) : p("", !0)
          ])
        ])) : (l(), u("div", zt, [
          m.value.length ? p("", !0) : (l(), u("div", Wt, [
            w(e(V), {
              icon: "tabler:layout-grid",
              "aria-hidden": "true"
            }),
            t[6] || (t[6] = N(" This document has no chunks.", -1))
          ])),
          (l(!0), u(Z, null, pe(m.value, (a, _) => (l(), u("div", {
            key: a.id,
            class: ve(["dr-chunk", { open: L.value[a.id] }])
          }, [
            c("button", {
              type: "button",
              class: "dr-chunk-h",
              "aria-expanded": !!L.value[a.id],
              onClick: (x) => z(a)
            }, [
              c("span", Ft, h(_ + 1), 1),
              c("span", Kt, "Chunk " + h(_ + 1), 1),
              w(e(V), {
                class: "dr-chunk-chev",
                icon: L.value[a.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, Xt),
            J(a) ? (l(), u("p", At, [
              w(e(V), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              c("span", null, h(J(a)), 1)
            ])) : p("", !0),
            c("p", {
              class: ve(["dr-chunk-body", { clamp: !L.value[a.id] }])
            }, h(a.content), 3)
          ], 2))), 128))
        ]))
      ], 64)),
      w(e(Ae), {
        contained: "",
        open: P.value && ee.value,
        title: B.value || "Original",
        "content-type": F.value || o.node.content_type || "",
        "source-url": K.value,
        filename: B.value,
        onClose: t[2] || (t[2] = (a) => P.value = !1)
      }, null, 8, ["open", "title", "content-type", "source-url", "filename"])
    ]));
  }
}), Jt = { class: "kb-page kd" }, Qt = { class: "kd-filter" }, Yt = ["aria-label"], Zt = {
  key: 0,
  class: "kd-list-skel"
}, en = ["disabled", "onClick"], tn = { class: "kd-row-ic" }, nn = { class: "kd-row-main" }, an = { class: "kd-row-title" }, ln = ["title"], on = { class: "kd-row-sub" }, sn = {
  key: 1,
  class: "kd-row-sub kd-row-coverage"
}, rn = {
  key: 2,
  class: "kd-row-sub kd-row-coverage"
}, un = {
  key: 1,
  class: "kd-list-empty"
}, dn = {
  key: 0,
  class: "kd-pager"
}, cn = { class: "kd-pager-label" }, vn = { class: "kx-main-scroll kd-reader" }, fn = /* @__PURE__ */ ye({
  __name: "KbDocument",
  setup(o) {
    const n = qe(), d = Ue(), i = C(() => n.value.config?.kb_id || ""), $ = C(() => n.value.config?.route || "");
    let g = "", m = !1;
    const v = k("documents"), T = [
      { id: "documents", label: "Documents" },
      { id: "failures", label: "Indexing failures" }
    ], O = C(() => v.value === "documents" ? "Documents" : "Indexing failures"), {
      loading: P,
      notice: L,
      indexingNotice: J,
      indexingRetrying: E,
      documents: H,
      deleting: S,
      scheduleRefresh: Q,
      remove: se,
      findDoc: F,
      page: ee,
      pageSize: K,
      total: B,
      hasPrev: j,
      hasNext: ae,
      next: fe,
      prev: ie
    } = lt(() => i.value, { includeIndexing: !0, scope: () => v.value }), { canWrite: q, error: Y } = st(() => i.value), U = k(""), G = C(() => {
      const f = U.value.trim().toLowerCase();
      return f ? H.value.filter((r) => de(r).toLowerCase().includes(f)) : H.value;
    }), le = C(() => B.value === 0 ? 0 : ee.value * K.value + 1), te = C(() => Math.min((ee.value + 1) * K.value, B.value)), I = k(""), M = k(null), A = C(() => S.value[I.value] ? null : F(I.value) || (M.value?.id === I.value ? M.value : null));
    let z = 0;
    const y = k(!1), t = k(!1), a = k(null), _ = C(() => !!a.value && !!S.value[a.value.id]), x = k(""), b = k({});
    async function ce(f) {
      const r = i.value, s = f.retry_source_event_id;
      if (!(!r || !s || b.value[s])) {
        b.value[s] = !0, x.value = "";
        try {
          const { data: D } = await oe.post(`/api/v1/knowledge/${encodeURIComponent(r)}/retry-source`, {
            node_id: f.id,
            failed_event_id: s
          });
          if (r !== i.value) return;
          if (!D?.success) throw new Error(D?.error || "Could not retry indexing");
          x.value = "Indexing retry requested.", Q();
        } catch (D) {
          if (r !== i.value) return;
          x.value = D?.response?.data?.error || D?.message || "Could not retry indexing";
        } finally {
          r === i.value && delete b.value[s];
        }
      }
    }
    function W(f) {
      if (S.value[f.id]) return;
      const r = I.value !== f.id;
      I.value = f.id, r && !m && (g = f.id, d("navigate", f.id));
    }
    function De(f) {
      const r = F(f);
      r && (W(r), t.value = !1);
    }
    function be(f) {
      return nt(f);
    }
    function ge(f) {
      f !== v.value && (z++, t.value = !1, x.value = "", I.value = "", M.value = null, U.value = "", v.value = f === "failures" ? "failures" : "documents");
    }
    function Re(f) {
      a.value = f;
    }
    async function Le() {
      const f = a.value;
      if (!f) return;
      await se(f) && (I.value === f.id && (I.value = ""), M.value?.id === f.id && (M.value = null), g === f.id && (z++, g = "", d("navigate", "")), a.value = null);
    }
    function _e(f) {
      f.key === "Escape" && t.value && (t.value = !1);
    }
    return Pe(() => {
      window.addEventListener("keydown", _e), Be("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), he(() => {
      z++, window.removeEventListener("keydown", _e);
    }), ne(H, (f) => {
      if (M.value && F(M.value.id) && (M.value = null), A.value) return;
      const r = f.filter((re) => !S.value[re.id]), D = r.find((re) => re.id === g) || r[0];
      if (D) {
        m = !0;
        try {
          W(D);
        } finally {
          m = !1;
        }
      } else F(I.value) || (I.value = "");
    }), ne(i, () => {
      I.value = "", x.value = "", b.value = {};
    }), ne([i, $], async ([f, r]) => {
      g = r;
      const s = ++z;
      if (M.value?.id !== r && (M.value = null), !f || !r || r === I.value) return;
      let D = F(r);
      if (!D)
        try {
          const { data: re } = await oe.get(`/api/v1/kb10/${f}/browse?node_id=${encodeURIComponent(r)}`);
          if (s !== z || re?.node?.node_type !== "document" || re.node.parent_id) return;
          D = re.node;
        } catch {
          return;
        }
      ge(D.metadata?.status === "failed" ? "failures" : "documents"), M.value = F(D.id) ? null : D, m = !0;
      try {
        W(D);
      } finally {
        m = !1;
      }
    }, { immediate: !0 }), (f, r) => (l(), u("div", Jt, [
      e(Y) ? (l(), R(e(me), {
        key: 0,
        class: "kd-notice"
      }, {
        default: X(() => [
          N(h(e(Y)), 1)
        ]),
        _: 1
      })) : p("", !0),
      e(L) ? (l(), R(e(me), {
        key: 1,
        class: "kd-notice"
      }, {
        default: X(() => [
          N(h(e(L)), 1)
        ]),
        _: 1
      })) : p("", !0),
      e(J) ? (l(), R(e(me), {
        key: 2,
        class: "kd-notice",
        role: "status"
      }, {
        default: X(() => [
          N(h(e(J)), 1)
        ]),
        _: 1
      })) : p("", !0),
      e(J) && e(E) ? (l(), R(e(me), {
        key: 3,
        class: "kd-notice",
        role: "status"
      }, {
        default: X(() => [...r[8] || (r[8] = [
          N("Work is delayed and will retry automatically.", -1)
        ])]),
        _: 1
      })) : p("", !0),
      x.value ? (l(), R(e(me), {
        key: 4,
        class: "kd-notice",
        role: "status"
      }, {
        default: X(() => [
          N(h(x.value), 1)
        ]),
        _: 1
      })) : p("", !0),
      w(e(He), null, {
        rail: X(() => [
          w(e(ct), {
            title: O.value,
            count: e(B)
          }, {
            actions: X(() => [
              v.value === "documents" ? (l(), R(e(ue), {
                key: 0,
                icon: "tabler:search",
                label: "Search",
                active: t.value,
                onClick: r[0] || (r[0] = (s) => t.value = !t.value)
              }, null, 8, ["active"])) : p("", !0),
              e(q) ? (l(), R(e(ue), {
                key: 1,
                icon: "tabler:plus",
                label: "Add document",
                active: y.value,
                onClick: r[1] || (r[1] = (s) => y.value = !0)
              }, null, 8, ["active"])) : p("", !0)
            ]),
            _: 1
          }, 8, ["title", "count"]),
          w(e(Ee), {
            tabs: T,
            active: v.value,
            onSelect: ge
          }, null, 8, ["active"]),
          c("div", Qt, [
            w(e(Qe), {
              modelValue: U.value,
              "onUpdate:modelValue": r[2] || (r[2] = (s) => U.value = s),
              placeholder: v.value === "failures" ? "Filter indexing failures…" : "Filter documents…"
            }, null, 8, ["modelValue", "placeholder"])
          ]),
          c("nav", {
            class: "kd-list",
            "aria-label": O.value
          }, [
            e(P) && !e(H).length ? (l(), u("div", Zt, [
              (l(), u(Z, null, pe(6, (s) => c("div", {
                key: s,
                class: "kd-skel-row"
              })), 64))
            ])) : p("", !0),
            (l(!0), u(Z, null, pe(G.value, (s) => (l(), u("div", {
              key: s.id,
              class: ve(["kd-row", { on: I.value === s.id }])
            }, [
              c("button", {
                class: "kd-row-select",
                type: "button",
                disabled: !!e(S)[s.id],
                onClick: (D) => W(s)
              }, [
                c("span", tn, [
                  w(e(V), {
                    icon: e(Ie)(s),
                    "aria-hidden": "true"
                  }, null, 8, ["icon"])
                ]),
                c("span", nn, [
                  c("span", an, h(e(de)(s)), 1),
                  typeof s.metadata?.relative_path == "string" && s.metadata.relative_path ? (l(), u("span", {
                    key: 0,
                    class: "kd-row-sub",
                    title: s.metadata.relative_path
                  }, h(s.metadata.relative_path), 9, ln)) : p("", !0),
                  c("span", on, [
                    N(h(e(et)(s)), 1),
                    s.created_at ? (l(), u(Z, { key: 0 }, [
                      N(" · " + h(e(Se)(s.created_at)), 1)
                    ], 64)) : p("", !0)
                  ]),
                  be(s) ? (l(), u("span", sn, h(be(s).prefixed) + "/" + h(be(s).total) + " contextual ", 1)) : (l(), u("span", rn, "Context unknown"))
                ])
              ], 8, en),
              s.retry_source_event_id ? (l(), R(e(ue), {
                key: 0,
                icon: "tabler:refresh",
                label: `Retry indexing ${e(de)(s)}`,
                size: "sm",
                spin: !!b.value[s.retry_source_event_id],
                disabled: !!b.value[s.retry_source_event_id] || !!e(S)[s.id],
                onClick: (D) => ce(s)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : p("", !0),
              e(q) ? (l(), R(e(ue), {
                key: 1,
                class: "kd-row-del",
                icon: "tabler:trash",
                label: `Delete ${e(de)(s)}`,
                variant: "danger",
                size: "sm",
                spin: !!e(S)[s.id],
                disabled: !!e(S)[s.id],
                onClick: (D) => Re(s)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : p("", !0)
            ], 2))), 128)),
            !e(P) && !e(L) && !G.value.length ? (l(), u("div", un, [
              v.value === "failures" ? (l(), u(Z, { key: 0 }, [
                N(h(e(H).length ? "No indexing failures match." : "No indexing failures."), 1)
              ], 64)) : e(H).length ? (l(), u(Z, { key: 1 }, [
                N("No documents match.")
              ], 64)) : e(J) ? (l(), u(Z, { key: 2 }, [
                N("Documents appear here after indexing.")
              ], 64)) : (l(), u(Z, { key: 3 }, [
                N("No documents yet.")
              ], 64))
            ])) : p("", !0)
          ], 8, Yt),
          e(B) > e(K) ? (l(), u("div", dn, [
            w(e(ue), {
              icon: "tabler:chevron-left",
              label: "Previous page",
              size: "sm",
              disabled: !e(j),
              onClick: e(ie)
            }, null, 8, ["disabled", "onClick"]),
            c("span", cn, h(le.value) + "–" + h(te.value) + " of " + h(e(B)), 1),
            w(e(ue), {
              icon: "tabler:chevron-right",
              label: "Next page",
              size: "sm",
              disabled: !e(ae),
              onClick: e(fe)
            }, null, 8, ["disabled", "onClick"])
          ])) : p("", !0)
        ]),
        default: X(() => [
          c("div", vn, [
            t.value ? (l(), R(e(Ge), {
              key: 0,
              "kb-id": i.value,
              layout: "panel",
              ask: "",
              onOpen: r[3] || (r[3] = (s) => s.parent_id && De(s.parent_id)),
              onClose: r[4] || (r[4] = (s) => t.value = !1)
            }, null, 8, ["kb-id"])) : A.value ? (l(), R(Gt, {
              key: 1,
              "kb-id": i.value,
              node: A.value
            }, null, 8, ["kb-id", "node"])) : (l(), R(Je, {
              key: 2,
              class: "kd-empty",
              icon: "tabler:files",
              title: "Select a document",
              hint: "Pick a document from the list to read it here.",
              tone: "muted"
            }))
          ])
        ]),
        _: 1
      }),
      e(q) ? (l(), R(e(Ye), {
        key: 5,
        open: y.value,
        title: "Add to library",
        icon: "tabler:plus",
        onClose: r[6] || (r[6] = (s) => y.value = !1)
      }, {
        default: X(() => [
          w(Ze, {
            "kb-id": i.value,
            noun: "document",
            onChanged: r[5] || (r[5] = (s) => {
              s && (y.value = !1), e(Q)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"])) : p("", !0),
      e(q) ? (l(), R(e(gt), {
        key: 6,
        open: !!a.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: a.value ? e(de)(a.value) : "",
        "confirm-label": "Delete",
        busy: _.value,
        onCancel: r[7] || (r[7] = (s) => a.value = null),
        onConfirm: Le
      }, {
        default: X(() => [
          r[9] || (r[9] = N(" Remove ", -1)),
          c("strong", null, h(a.value ? e(de)(a.value) : ""), 1),
          r[10] || (r[10] = N(" from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : p("", !0)
    ]));
  }
}), gn = {
  rootComponent: fn
};
export {
  gn as mountConfig
};
