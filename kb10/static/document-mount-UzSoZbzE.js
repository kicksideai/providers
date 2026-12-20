import { ref as y, computed as C, onBeforeUnmount as he, watch as Z, defineComponent as ye, openBlock as n, createElementBlock as c, createElementVNode as v, createTextVNode as N, toDisplayString as b, createCommentVNode as h, renderSlot as Te, createBlock as L, Transition as Me, withCtx as j, withModifiers as Oe, normalizeClass as de, createVNode as x, unref as e, nextTick as xe, Fragment as J, renderList as pe, onMounted as Pe } from "vue";
import { Icon as V } from "@iconify/vue";
import { api as te, host as ke, loadByTagName as Be } from "@wippy-fe/proxy";
import { u as qe, a as Ue } from "./wc-runtime-CuuaQDIp.js";
import { E as we, i as $e, f as Ve, s as je, c as ze, _ as ie, u as We, a as Xe, n as re, b as Ke, d as Ee, e as Ae, g as Fe, h as ve, j as He, k as Ge, l as Je, m as Qe, o as Ye, p as Ze } from "./AddPanel.vue_vue_type_script_setup_true_lang-C_ZQnq2U.js";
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
function et(l) {
  const t = l.content_type || "";
  if (Ne[t]) return Ne[t];
  const f = l.metadata || {}, r = String(f.filename || f.source_url || f.title || ""), w = r.lastIndexOf(".");
  if (w > 0 && w < r.length - 1) {
    const g = r.slice(w + 1).split(/[?#]/)[0];
    if (g.length <= 5) return g.toUpperCase();
  }
  return f.source_url ? "URL" : t.startsWith("image/") ? "IMG" : "DOC";
}
function Ie(l) {
  const t = l.content_type || "";
  return (l.metadata || {}).source_url ? "tabler:world" : t === "application/pdf" ? "tabler:file-type-pdf" : t === "text/markdown" ? "tabler:markdown" : t === "text/csv" || t.includes("spreadsheet") || t.includes("excel") ? "tabler:table" : t === "application/json" ? "tabler:json" : t.includes("word") || t.includes("document") ? "tabler:file-text" : t.includes("presentation") || t.includes("powerpoint") ? "tabler:presentation" : t === "text/html" ? "tabler:file-code" : t.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function Se(l) {
  if (!l) return "";
  const t = new Date(l), f = t.getTime();
  if (Number.isNaN(f)) return "";
  const r = Date.now() - f, w = Math.round(r / 1e3);
  if (w < 45) return "just now";
  const g = Math.round(w / 60);
  if (g < 60) return `${g}m ago`;
  const k = Math.round(g / 60);
  if (k < 24) return `${k}h ago`;
  const m = Math.round(k / 24);
  return m < 7 ? `${m}d ago` : t.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function tt(l) {
  if (!l) return "";
  const t = new Date(l);
  return Number.isNaN(t.getTime()) ? "" : t.toLocaleString(void 0, {
    year: "numeric",
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit"
  });
}
function nt(l) {
  const t = l.metadata || {}, f = t.contextual_prefix_chunks, r = t.contextual_prefix_total_chunks;
  return !Number.isInteger(f) || !Number.isInteger(r) || f < 0 || r < 0 || f > r ? null : { prefixed: f, total: r };
}
const at = 400;
function lt(l, t = {}) {
  const f = y(!1), r = y(""), w = y(""), g = y(!1), k = y([]), m = y(0), T = y(50), B = y(0), q = C(() => Math.max(1, Math.ceil(B.value / T.value))), M = C(() => m.value > 0), G = C(() => m.value < q.value - 1), E = y({}), K = 2e4, R = /* @__PURE__ */ new Map(), Q = /* @__PURE__ */ new Map();
  function ne(d) {
    const o = { ...E.value };
    delete o[d], E.value = o;
    const a = R.get(d);
    a && (clearTimeout(a), R.delete(d)), Q.delete(d);
  }
  const z = k;
  function Y(d) {
    return z.value.find((o) => o.id === d);
  }
  let A = 0;
  async function O() {
    const d = l();
    if (!d) return;
    const o = ++A;
    f.value = !0, r.value = "";
    try {
      const a = m.value * T.value, s = t.includeIndexing ? "&include_indexing=true" : "", _ = t.scope?.(), X = _ ? `scope=${_}` : "node_type=document", { data: I } = await te.get(`/api/v1/kb10/${d}/browse?${X}&limit=${T.value}&offset=${a}${s}`);
      if (o !== A || l() !== d) return;
      if (!I?.success) {
        r.value = I?.error && $e(I.error) ? we : I?.error || "Could not load contents";
        return;
      }
      return k.value = I.nodes || [], B.value = Number(I.total) || 0, w.value = Ve(I.pending_source), g.value = I.pending_source?.retrying === !0, !0;
    } catch (a) {
      if (o !== A) return;
      const s = a?.response?.data?.error || a?.message || "could not load contents";
      r.value = $e(s) ? we : s, ke.handleError(a?.response?.status === 401 ? "auth-expired" : "other", a);
    } finally {
      o === A && (f.value = !1);
    }
  }
  function F(d) {
    const o = Math.max(0, Math.min(d, q.value - 1));
    o !== m.value && (m.value = o, le(), O());
  }
  function ue() {
    G.value && F(m.value + 1);
  }
  function ce() {
    M.value && F(m.value - 1);
  }
  async function ae(d) {
    const o = l();
    if (!o || E.value[d.id]) return !1;
    const a = ze(d);
    Q.set(d.id, { kbId: o, scope: t.scope?.() }), E.value = { ...E.value, [d.id]: !0 };
    let s = !1;
    try {
      const { data: _ } = await te.delete(`/api/v1/knowledge/${o}/content`, { data: a });
      _?.success ? (s = !0, r.value = "Delete queued. The row clears once indexing catches up.") : r.value = _?.error || "could not queue delete";
    } catch (_) {
      r.value = _?.response?.data?.error || _?.message || "could not queue delete", ke.handleError(_?.response?.status === 401 ? "auth-expired" : "other", _);
    } finally {
      if (!s)
        ne(d.id);
      else {
        const _ = d.id;
        R.set(_, setTimeout(() => {
          E.value[_] && (ne(_), r.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, K));
      }
    }
    return s;
  }
  function U() {
    const d = Object.keys(E.value);
    if (d.length === 0) return;
    const o = new Set(k.value.map((s) => s.id)), a = d.filter((s) => {
      const _ = Q.get(s);
      return _?.kbId === l() && _.scope === t.scope?.() && !o.has(s);
    });
    if (a.length) {
      for (const s of a) ne(s);
      Object.keys(E.value).length || (r.value = ""), t.onChanged?.();
    }
  }
  let P, H = !1, W = !1;
  function le() {
    P !== void 0 && clearTimeout(P), P = void 0, W = !1;
  }
  function ee() {
    if (l()) {
      if (H) {
        W = !0;
        return;
      }
      P === void 0 && (P = setTimeout(async () => {
        P = void 0, H = !0;
        try {
          await O() && U();
        } finally {
          H = !1;
          const d = W;
          W = !1, d && ee();
        }
      }, at));
    }
  }
  let $ = null, S = 0;
  function oe(d) {
    const o = ++S;
    if ($ && ($(), $ = null), !d) return;
    const a = je(d, () => {
      o === S && ee();
    });
    if (o !== S) {
      a && a();
      return;
    }
    $ = a;
  }
  return he(() => {
    S++, le(), A++, $ && $(), R.forEach((d) => clearTimeout(d)), R.clear();
  }), Z([l, () => t.scope?.()], ([d], [o]) => {
    le(), m.value = 0, B.value = 0, k.value = [], w.value = "", g.value = !1, O(), d !== o && oe(d);
  }, { immediate: !0 }), {
    loading: f,
    notice: r,
    indexingNotice: w,
    indexingRetrying: g,
    nodes: k,
    documents: z,
    deleting: E,
    load: O,
    reload: O,
    remove: ae,
    findDoc: Y,
    page: m,
    pageSize: T,
    total: B,
    pageCount: q,
    hasPrev: M,
    hasNext: G,
    next: ue,
    prev: ce,
    goToPage: F,
    scheduleRefresh: ee
  };
}
const ot = 2;
function st(l) {
  const t = y(null), f = y("");
  let r = 0;
  async function w() {
    const k = l(), m = ++r;
    if (t.value = null, f.value = "", !!k)
      try {
        const { data: T } = await te.get(`/api/v1/knowledge/${encodeURIComponent(k)}`);
        if (m !== r) return;
        if (!T?.success || typeof T.access_level != "number") {
          f.value = T?.error || "Could not read your access to this knowledge base";
          return;
        }
        t.value = T.access_level;
      } catch (T) {
        if (m !== r) return;
        f.value = T?.response?.data?.error || T?.message || "Could not read your access to this knowledge base", ke.handleError(T?.response?.status === 401 ? "auth-expired" : "other", T);
      }
  }
  Z(l, () => {
    w();
  }, { immediate: !0 });
  const g = C(() => t.value !== null && (t.value & ot) !== 0);
  return { accessLevel: t, canWrite: g, error: f };
}
const it = { class: "kx-railhead" }, rt = { class: "kx-railhead-title" }, ut = { key: 0 }, dt = { class: "kx-railhead-acts" }, ct = /* @__PURE__ */ ye({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(l) {
    return (t, f) => (n(), c("div", it, [
      v("span", rt, [
        N(b(l.title), 1),
        l.count !== void 0 ? (n(), c("b", ut, b(l.count), 1)) : h("", !0)
      ]),
      v("div", dt, [
        Te(t.$slots, "actions")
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
  setup(l, { emit: t }) {
    const f = l, r = t;
    function w(g) {
      g.key === "Escape" && !f.busy && r("cancel");
    }
    return Z(() => f.open, (g) => {
      g ? window.addEventListener("keydown", w) : window.removeEventListener("keydown", w);
    }), he(() => window.removeEventListener("keydown", w)), (g, k) => (n(), L(Me, { name: "kx-modal" }, {
      default: j(() => [
        l.open ? (n(), c("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: k[3] || (k[3] = Oe((m) => !l.busy && r("cancel"), ["self"]))
        }, [
          v("div", {
            class: de(["kx-modal", { danger: l.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": l.title
          }, [
            v("div", ft, [
              v("span", mt, [
                x(e(V), {
                  icon: l.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              v("span", pt, [
                v("span", kt, b(l.title), 1),
                l.subtitle ? (n(), c("span", ht, b(l.subtitle), 1)) : h("", !0)
              ]),
              x(ie, {
                icon: "tabler:x",
                label: "Close",
                disabled: l.busy,
                onClick: k[0] || (k[0] = (m) => r("cancel"))
              }, null, 8, ["disabled"])
            ]),
            v("div", yt, [
              Te(g.$slots, "default")
            ]),
            v("div", bt, [
              x(Ce, {
                variant: "ghost",
                disabled: l.busy,
                onClick: k[1] || (k[1] = (m) => r("cancel"))
              }, {
                default: j(() => [
                  N(b(l.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              x(Ce, {
                variant: l.danger ? "danger" : "primary",
                loading: l.busy,
                disabled: l.busy,
                onClick: k[2] || (k[2] = (m) => r("confirm"))
              }, {
                default: j(() => [
                  N(b(l.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, vt)
        ])) : h("", !0)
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
}, Xt = ["aria-expanded", "onClick"], Kt = { class: "dr-chunk-n" }, At = { class: "dr-chunk-label" }, Ft = {
  key: 0,
  class: "dr-chunk-cx"
}, Ht = 720, Gt = /* @__PURE__ */ ye({
  __name: "DocReader",
  props: {
    kbId: {},
    node: {}
  },
  setup(l) {
    const t = l, f = y(!1), r = y(""), w = y(""), g = y(""), k = y([]), m = y(0), T = y(""), B = y("read"), q = y(!1), M = y({});
    function G(o) {
      return String((o.metadata || {}).contextual_prefix || "");
    }
    const E = C(() => t.node.metadata || {}), K = C(() => E.value.status === "failed"), R = C(() => typeof E.value.error == "string" ? E.value.error.trim() : ""), Q = C(() => E.value.source_url), ne = C(() => g.value || t.node.content_type || "text/markdown"), z = C(() => String(E.value.original_mime_type || E.value.source_mime || "")), Y = C(() => We(E.value) ? Xe(z.value || t.node.content_type || "") : !1), A = C(() => `/api/v1/kb10/${t.kbId}/nodes/${t.node.id}/source`), O = C(() => String(E.value.filename || E.value.original_filename || "")), F = C(() => w.value ? w.value : k.value.map((o) => o.content).filter(Boolean).join(`

`)), ue = C(() => {
      const o = F.value.trim();
      return o ? o.split(/\s+/).length : 0;
    });
    function ce() {
      Y.value && (q.value = !q.value);
    }
    const ae = y(null), U = y(!1), P = y(!1);
    function H() {
      const o = ae.value;
      if (!o) {
        P.value = !1;
        return;
      }
      P.value = o.scrollHeight - Ht > 24;
    }
    let W = null;
    function le() {
      W?.disconnect();
      const o = ae.value;
      o && (W = new ResizeObserver(() => H()), W.observe(o), xe(H));
    }
    const ee = C(() => P.value && !U.value);
    let $ = 0;
    async function S() {
      if (!t.kbId || !t.node?.id) return;
      const o = ++$;
      f.value = !0, r.value = "", w.value = "", g.value = "", k.value = [], m.value = 0, T.value = "", B.value = "read", M.value = {}, U.value = !1, P.value = !1;
      try {
        const [{ data: a }, { data: s }, { data: _ }] = await Promise.all([
          te.get(`/api/v1/kb10/${t.kbId}/browse?node_id=${t.node.id}`),
          te.get(`/api/v1/kb10/${t.kbId}/browse?parent_id=${t.node.id}&node_type=chunk&include_content=true&limit=200`),
          te.get(`/api/v1/kb10/${t.kbId}/browse?parent_id=${t.node.id}&node_type=summary&include_content=true&limit=1`)
        ]);
        if (o !== $) return;
        if (a?.success && a.node && (w.value = String(a.node.content || ""), g.value = String(a.node.content_type || "")), s?.success) {
          if (!Number.isInteger(s.total) || s.total < 0) throw new Error("Invalid chunk total");
          m.value = s.total;
          const X = s.nodes;
          if (k.value = X.filter((I) => I.node_type === "chunk").sort((I, fe) => Number((I.metadata || {}).index ?? (I.metadata || {}).chunk_index ?? 0) - Number((fe.metadata || {}).index ?? (fe.metadata || {}).chunk_index ?? 0)), !_?.success) throw new Error(_?.error || "could not load summary");
          T.value = _.nodes[0]?.content || "", w.value || (w.value = T.value || t.node.content || "");
        }
        !a?.success && !s?.success && (r.value = a?.error || s?.error || "could not load document");
      } catch (a) {
        if (o !== $) return;
        r.value = a?.response?.data?.error || a?.message || "could not load document", ke.handleError(a?.response?.status === 401 ? "auth-expired" : "other", a);
      } finally {
        o === $ && (f.value = !1);
      }
    }
    const oe = C(() => [
      { id: "read", label: "Read", icon: "tabler:book-2" },
      { id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: m.value || void 0 }
    ]);
    function d(o) {
      M.value = { ...M.value, [o.id]: !M.value[o.id] };
    }
    return Z([F, B, f], () => {
      B.value === "read" && !f.value && xe(le);
    }), Z(Y, (o) => {
      o || (q.value = !1);
    }), Z(() => t.node?.id, () => S(), { immediate: !0 }), he(() => {
      W?.disconnect();
    }), (o, a) => (n(), c("div", _t, [
      v("header", xt, [
        v("span", wt, [
          x(e(V), {
            icon: e(Ie)(l.node),
            "aria-hidden": "true"
          }, null, 8, ["icon"])
        ]),
        v("div", $t, [
          v("div", Ct, [
            v("h2", Nt, b(e(re)(l.node)), 1),
            Y.value ? (n(), L(e(Ke), {
              key: 0,
              class: de(["dr-orig-btn", { on: q.value }]),
              label: q.value ? "Hide original" : "View original",
              onOpen: ce
            }, null, 8, ["class", "label"])) : h("", !0)
          ]),
          v("div", Tt, [
            m.value ? (n(), c("span", Et, [
              x(e(V), { icon: "tabler:layout-grid" }),
              N(b(m.value.toLocaleString()) + " chunks", 1)
            ])) : h("", !0),
            ue.value ? (n(), c("span", It, [
              x(e(V), { icon: "tabler:align-left" }),
              N(b(ue.value.toLocaleString()) + " words", 1)
            ])) : h("", !0),
            l.node.created_at ? (n(), c("span", {
              key: 2,
              class: "dr-fact",
              title: e(tt)(l.node.created_at)
            }, [
              x(e(V), { icon: "tabler:clock" }),
              N(b(e(Se)(l.node.created_at)), 1)
            ], 8, St)) : h("", !0),
            Q.value ? (n(), c("a", {
              key: 3,
              class: "dr-fact link",
              href: Q.value,
              target: "_blank",
              rel: "noopener"
            }, [
              x(e(V), { icon: "tabler:external-link" }),
              a[3] || (a[3] = N("Source", -1))
            ], 8, Dt)) : h("", !0)
          ])
        ])
      ]),
      K.value ? (n(), c("div", Rt, [
        x(e(V), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        v("span", null, [
          a[4] || (a[4] = N("Indexing failed", -1)),
          R.value ? (n(), c("span", Lt, ": " + b(R.value), 1)) : h("", !0)
        ])
      ])) : h("", !0),
      x(e(Ee), {
        tabs: oe.value,
        active: B.value,
        onSelect: a[0] || (a[0] = (s) => B.value = s)
      }, null, 8, ["tabs", "active"]),
      f.value ? (n(), c("div", Mt, [
        (n(), c(J, null, pe(6, (s) => v("div", {
          key: s,
          class: "dr-skel-line"
        })), 64))
      ])) : r.value ? (n(), c("div", Ot, [
        x(e(V), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        N(" " + b(r.value), 1)
      ])) : (n(), c(J, { key: 3 }, [
        B.value === "read" ? (n(), c("div", Pt, [
          v("div", Bt, [
            T.value ? (n(), L(e(Ae), {
              key: 0,
              text: T.value
            }, null, 8, ["text"])) : h("", !0),
            F.value ? (n(), c("div", {
              key: 1,
              class: de(["dr-clamp", { clamped: ee.value }])
            }, [
              v("div", {
                ref_key: "bodyRef",
                ref: ae,
                class: "dr-clamp-inner"
              }, [
                v("wc-resource-view", {
                  class: "dr-rv",
                  "content-type": ne.value,
                  source: F.value,
                  filename: O.value
                }, null, 8, qt)
              ], 512),
              ee.value ? (n(), c("div", Ut)) : h("", !0)
            ], 2)) : h("", !0),
            P.value ? (n(), c("button", {
              key: 2,
              type: "button",
              class: "dr-more",
              "aria-expanded": U.value,
              onClick: a[1] || (a[1] = (s) => U.value = !U.value)
            }, [
              x(e(V), {
                icon: U.value ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              N(" " + b(U.value ? "Show less" : "Show more"), 1)
            ], 8, Vt)) : h("", !0),
            !F.value && !K.value ? (n(), c("div", jt, [
              x(e(V), {
                icon: "tabler:file-off",
                "aria-hidden": "true"
              }),
              a[5] || (a[5] = N(" No readable content was indexed for this document.", -1))
            ])) : h("", !0)
          ])
        ])) : (n(), c("div", zt, [
          k.value.length ? h("", !0) : (n(), c("div", Wt, [
            x(e(V), {
              icon: "tabler:layout-grid",
              "aria-hidden": "true"
            }),
            a[6] || (a[6] = N(" This document has no chunks.", -1))
          ])),
          (n(!0), c(J, null, pe(k.value, (s, _) => (n(), c("div", {
            key: s.id,
            class: de(["dr-chunk", { open: M.value[s.id] }])
          }, [
            v("button", {
              type: "button",
              class: "dr-chunk-h",
              "aria-expanded": !!M.value[s.id],
              onClick: (X) => d(s)
            }, [
              v("span", Kt, b(_ + 1), 1),
              v("span", At, "Chunk " + b(_ + 1), 1),
              x(e(V), {
                class: "dr-chunk-chev",
                icon: M.value[s.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, Xt),
            G(s) ? (n(), c("p", Ft, [
              x(e(V), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              v("span", null, b(G(s)), 1)
            ])) : h("", !0),
            v("p", {
              class: de(["dr-chunk-body", { clamp: !M.value[s.id] }])
            }, b(s.content), 3)
          ], 2))), 128))
        ]))
      ], 64)),
      x(e(Fe), {
        contained: "",
        open: q.value && Y.value,
        title: O.value || "Original",
        "content-type": z.value || l.node.content_type || "",
        "source-url": A.value,
        filename: O.value,
        onClose: a[2] || (a[2] = (s) => q.value = !1)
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
  setup(l) {
    const t = qe(), f = Ue(), r = C(() => t.value.config?.kb_id || ""), w = C(() => t.value.config?.route || "");
    let g = "", k = !1;
    const m = y("documents"), T = [
      { id: "documents", label: "Documents" },
      { id: "failures", label: "Indexing failures" }
    ], B = C(() => m.value === "documents" ? "Documents" : "Indexing failures"), {
      loading: q,
      notice: M,
      indexingNotice: G,
      indexingRetrying: E,
      documents: K,
      deleting: R,
      scheduleRefresh: Q,
      remove: ne,
      findDoc: z,
      page: Y,
      pageSize: A,
      total: O,
      hasPrev: F,
      hasNext: ue,
      next: ce,
      prev: ae
    } = lt(() => r.value, { includeIndexing: !0, scope: () => m.value }), { canWrite: U, error: P } = st(() => r.value), H = y(""), W = C(() => {
      const p = H.value.trim().toLowerCase();
      return p ? K.value.filter((u) => re(u).toLowerCase().includes(p)) : K.value;
    }), le = C(() => O.value === 0 ? 0 : Y.value * A.value + 1), ee = C(() => Math.min((Y.value + 1) * A.value, O.value)), $ = y(""), S = y(null), oe = C(() => R.value[$.value] ? null : z($.value) || (S.value?.id === $.value ? S.value : null));
    let d = 0;
    const o = y(!1), a = y(!1), s = y(null), _ = C(() => !!s.value && !!R.value[s.value.id]), X = y(""), I = y({});
    async function fe(p) {
      const u = r.value, i = p.retry_source_event_id;
      if (!(!u || !i || I.value[i])) {
        I.value[i] = !0, X.value = "";
        try {
          const { data: D } = await te.post(`/api/v1/knowledge/${encodeURIComponent(u)}/retry-source`, {
            node_id: p.id,
            failed_event_id: i
          });
          if (u !== r.value) return;
          if (!D?.success) throw new Error(D?.error || "Could not retry indexing");
          X.value = "Indexing retry requested.", Q();
        } catch (D) {
          if (u !== r.value) return;
          X.value = D?.response?.data?.error || D?.message || "Could not retry indexing";
        } finally {
          u === r.value && delete I.value[i];
        }
      }
    }
    function me(p) {
      if (R.value[p.id]) return;
      const u = $.value !== p.id;
      $.value = p.id, u && !k && (g = p.id, f("navigate", p.id));
    }
    function De(p) {
      const u = z(p);
      u && (me(u), a.value = !1);
    }
    function be(p) {
      return nt(p);
    }
    function ge(p) {
      p !== m.value && (d++, a.value = !1, X.value = "", $.value = "", S.value = null, H.value = "", m.value = p === "failures" ? "failures" : "documents");
    }
    function Re(p) {
      s.value = p;
    }
    async function Le() {
      const p = s.value;
      if (!p) return;
      await ne(p) && ($.value === p.id && ($.value = ""), S.value?.id === p.id && (S.value = null), g === p.id && (d++, g = "", f("navigate", "")), s.value = null);
    }
    function _e(p) {
      p.key === "Escape" && a.value && (a.value = !1);
    }
    return Pe(() => {
      window.addEventListener("keydown", _e), Be("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), he(() => {
      d++, window.removeEventListener("keydown", _e);
    }), Z(K, (p) => {
      if (S.value && z(S.value.id) && (S.value = null), oe.value) return;
      const u = p.filter((se) => !R.value[se.id]), D = u.find((se) => se.id === g) || u[0];
      if (D) {
        k = !0;
        try {
          me(D);
        } finally {
          k = !1;
        }
      } else z($.value) || ($.value = "");
    }), Z(r, () => {
      $.value = "", X.value = "", I.value = {};
    }), Z([r, w], async ([p, u]) => {
      g = u;
      const i = ++d;
      if (S.value?.id !== u && (S.value = null), !p || !u || u === $.value) return;
      let D = z(u);
      if (!D)
        try {
          const { data: se } = await te.get(`/api/v1/kb10/${p}/browse?node_id=${encodeURIComponent(u)}`);
          if (i !== d || se?.node?.node_type !== "document" || se.node.parent_id) return;
          D = se.node;
        } catch {
          return;
        }
      ge(D.metadata?.status === "failed" ? "failures" : "documents"), S.value = z(D.id) ? null : D, k = !0;
      try {
        me(D);
      } finally {
        k = !1;
      }
    }, { immediate: !0 }), (p, u) => (n(), c("div", Jt, [
      e(P) ? (n(), L(e(ve), {
        key: 0,
        class: "kd-notice"
      }, {
        default: j(() => [
          N(b(e(P)), 1)
        ]),
        _: 1
      })) : h("", !0),
      e(M) ? (n(), L(e(ve), {
        key: 1,
        class: "kd-notice"
      }, {
        default: j(() => [
          N(b(e(M)), 1)
        ]),
        _: 1
      })) : h("", !0),
      e(G) ? (n(), L(e(ve), {
        key: 2,
        class: "kd-notice",
        role: "status"
      }, {
        default: j(() => [
          N(b(e(G)), 1)
        ]),
        _: 1
      })) : h("", !0),
      e(G) && e(E) ? (n(), L(e(ve), {
        key: 3,
        class: "kd-notice",
        role: "status"
      }, {
        default: j(() => [...u[8] || (u[8] = [
          N("Work is delayed and will retry automatically.", -1)
        ])]),
        _: 1
      })) : h("", !0),
      X.value ? (n(), L(e(ve), {
        key: 4,
        class: "kd-notice",
        role: "status"
      }, {
        default: j(() => [
          N(b(X.value), 1)
        ]),
        _: 1
      })) : h("", !0),
      x(e(He), null, {
        rail: j(() => [
          x(e(ct), {
            title: B.value,
            count: e(O)
          }, {
            actions: j(() => [
              m.value === "documents" ? (n(), L(e(ie), {
                key: 0,
                icon: "tabler:search",
                label: "Search",
                active: a.value,
                onClick: u[0] || (u[0] = (i) => a.value = !a.value)
              }, null, 8, ["active"])) : h("", !0),
              e(U) ? (n(), L(e(ie), {
                key: 1,
                icon: "tabler:plus",
                label: "Add document",
                active: o.value,
                onClick: u[1] || (u[1] = (i) => o.value = !0)
              }, null, 8, ["active"])) : h("", !0)
            ]),
            _: 1
          }, 8, ["title", "count"]),
          x(e(Ee), {
            tabs: T,
            active: m.value,
            onSelect: ge
          }, null, 8, ["active"]),
          v("div", Qt, [
            x(e(Qe), {
              modelValue: H.value,
              "onUpdate:modelValue": u[2] || (u[2] = (i) => H.value = i),
              placeholder: m.value === "failures" ? "Filter indexing failures…" : "Filter documents…"
            }, null, 8, ["modelValue", "placeholder"])
          ]),
          v("nav", {
            class: "kd-list",
            "aria-label": B.value
          }, [
            e(q) && !e(K).length ? (n(), c("div", Zt, [
              (n(), c(J, null, pe(6, (i) => v("div", {
                key: i,
                class: "kd-skel-row"
              })), 64))
            ])) : h("", !0),
            (n(!0), c(J, null, pe(W.value, (i) => (n(), c("div", {
              key: i.id,
              class: de(["kd-row", { on: $.value === i.id }])
            }, [
              v("button", {
                class: "kd-row-select",
                type: "button",
                disabled: !!e(R)[i.id],
                onClick: (D) => me(i)
              }, [
                v("span", tn, [
                  x(e(V), {
                    icon: e(Ie)(i),
                    "aria-hidden": "true"
                  }, null, 8, ["icon"])
                ]),
                v("span", nn, [
                  v("span", an, b(e(re)(i)), 1),
                  typeof i.metadata?.relative_path == "string" && i.metadata.relative_path ? (n(), c("span", {
                    key: 0,
                    class: "kd-row-sub",
                    title: i.metadata.relative_path
                  }, b(i.metadata.relative_path), 9, ln)) : h("", !0),
                  v("span", on, [
                    N(b(e(et)(i)), 1),
                    i.created_at ? (n(), c(J, { key: 0 }, [
                      N(" · " + b(e(Se)(i.created_at)), 1)
                    ], 64)) : h("", !0)
                  ]),
                  be(i) ? (n(), c("span", sn, b(be(i).prefixed) + "/" + b(be(i).total) + " contextual ", 1)) : (n(), c("span", rn, "Context unknown"))
                ])
              ], 8, en),
              i.retry_source_event_id ? (n(), L(e(ie), {
                key: 0,
                icon: "tabler:refresh",
                label: `Retry indexing ${e(re)(i)}`,
                size: "sm",
                spin: !!I.value[i.retry_source_event_id],
                disabled: !!I.value[i.retry_source_event_id] || !!e(R)[i.id],
                onClick: (D) => fe(i)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : h("", !0),
              e(U) ? (n(), L(e(ie), {
                key: 1,
                class: "kd-row-del",
                icon: "tabler:trash",
                label: `Delete ${e(re)(i)}`,
                variant: "danger",
                size: "sm",
                spin: !!e(R)[i.id],
                disabled: !!e(R)[i.id],
                onClick: (D) => Re(i)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : h("", !0)
            ], 2))), 128)),
            !e(q) && !e(M) && !W.value.length ? (n(), c("div", un, [
              m.value === "failures" ? (n(), c(J, { key: 0 }, [
                N(b(e(K).length ? "No indexing failures match." : "No indexing failures."), 1)
              ], 64)) : e(K).length ? (n(), c(J, { key: 1 }, [
                N("No documents match.")
              ], 64)) : e(G) ? (n(), c(J, { key: 2 }, [
                N("Documents appear here after indexing.")
              ], 64)) : (n(), c(J, { key: 3 }, [
                N("No documents yet.")
              ], 64))
            ])) : h("", !0)
          ], 8, Yt),
          e(O) > e(A) ? (n(), c("div", dn, [
            x(e(ie), {
              icon: "tabler:chevron-left",
              label: "Previous page",
              size: "sm",
              disabled: !e(F),
              onClick: e(ae)
            }, null, 8, ["disabled", "onClick"]),
            v("span", cn, b(le.value) + "–" + b(ee.value) + " of " + b(e(O)), 1),
            x(e(ie), {
              icon: "tabler:chevron-right",
              label: "Next page",
              size: "sm",
              disabled: !e(ue),
              onClick: e(ce)
            }, null, 8, ["disabled", "onClick"])
          ])) : h("", !0)
        ]),
        default: j(() => [
          v("div", vn, [
            a.value ? (n(), L(e(Ge), {
              key: 0,
              "kb-id": r.value,
              layout: "panel",
              ask: "",
              onOpen: u[3] || (u[3] = (i) => i.parent_id && De(i.parent_id)),
              onClose: u[4] || (u[4] = (i) => a.value = !1)
            }, null, 8, ["kb-id"])) : oe.value ? (n(), L(Gt, {
              key: 1,
              "kb-id": r.value,
              node: oe.value
            }, null, 8, ["kb-id", "node"])) : (n(), L(Je, {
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
      e(U) ? (n(), L(e(Ye), {
        key: 5,
        open: o.value,
        title: "Add to library",
        icon: "tabler:plus",
        onClose: u[6] || (u[6] = (i) => o.value = !1)
      }, {
        default: j(() => [
          x(Ze, {
            "kb-id": r.value,
            noun: "document",
            onChanged: u[5] || (u[5] = (i) => {
              i && (o.value = !1), e(Q)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"])) : h("", !0),
      e(U) ? (n(), L(e(gt), {
        key: 6,
        open: !!s.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: s.value ? e(re)(s.value) : "",
        "confirm-label": "Delete",
        busy: _.value,
        onCancel: u[7] || (u[7] = (i) => s.value = null),
        onConfirm: Le
      }, {
        default: j(() => [
          u[9] || (u[9] = N(" Remove ", -1)),
          v("strong", null, b(s.value ? e(re)(s.value) : ""), 1),
          u[10] || (u[10] = N(" from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : h("", !0)
    ]));
  }
}), gn = {
  rootComponent: fn
};
export {
  gn as mountConfig
};
