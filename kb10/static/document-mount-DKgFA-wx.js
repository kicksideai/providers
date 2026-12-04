import { ref as k, computed as $, onBeforeUnmount as pe, watch as te, defineComponent as ke, openBlock as a, createElementBlock as c, createElementVNode as v, createTextVNode as w, toDisplayString as g, createCommentVNode as _, renderSlot as Ne, createBlock as X, Transition as Re, withCtx as F, withModifiers as Le, normalizeClass as de, createVNode as b, unref as e, nextTick as _e, Fragment as K, renderList as me, onMounted as Me } from "vue";
import { Icon as U } from "@iconify/vue";
import { api as se, host as ye, loadByTagName as Oe } from "@wippy-fe/proxy";
import { u as Pe, a as Be } from "./wc-runtime-CuuaQDIp.js";
import { E as xe, i as we, f as qe, s as Ue, c as Ve, _ as oe, u as je, a as ze, n as ie, b as Xe, d as Te, e as Fe, g as Ke, h as fe, j as We, k as Ae, l as He, m as Ge, o as Je, p as Qe } from "./AddPanel.vue_vue_type_script_setup_true_lang-HKgspD4a.js";
import { _ as $e } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const Ce = {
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
function Ye(l) {
  const n = l.content_type || "";
  if (Ce[n]) return Ce[n];
  const h = l.metadata || {}, d = String(h.filename || h.source_url || h.title || ""), C = d.lastIndexOf(".");
  if (C > 0 && C < d.length - 1) {
    const x = d.slice(C + 1).split(/[?#]/)[0];
    if (x.length <= 5) return x.toUpperCase();
  }
  return h.source_url ? "URL" : n.startsWith("image/") ? "IMG" : "DOC";
}
function Ie(l) {
  const n = l.content_type || "";
  return (l.metadata || {}).source_url ? "tabler:world" : n === "application/pdf" ? "tabler:file-type-pdf" : n === "text/markdown" ? "tabler:markdown" : n === "text/csv" || n.includes("spreadsheet") || n.includes("excel") ? "tabler:table" : n === "application/json" ? "tabler:json" : n.includes("word") || n.includes("document") ? "tabler:file-text" : n.includes("presentation") || n.includes("powerpoint") ? "tabler:presentation" : n === "text/html" ? "tabler:file-code" : n.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function Se(l) {
  if (!l) return "";
  const n = new Date(l), h = n.getTime();
  if (Number.isNaN(h)) return "";
  const d = Date.now() - h, C = Math.round(d / 1e3);
  if (C < 45) return "just now";
  const x = Math.round(C / 60);
  if (x < 60) return `${x}m ago`;
  const y = Math.round(x / 60);
  if (y < 24) return `${y}h ago`;
  const m = Math.round(y / 24);
  return m < 7 ? `${m}d ago` : n.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function Ze(l) {
  if (!l) return "";
  const n = new Date(l);
  return Number.isNaN(n.getTime()) ? "" : n.toLocaleString(void 0, {
    year: "numeric",
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit"
  });
}
function et(l) {
  const n = l.metadata || {}, h = n.contextual_prefix_chunks, d = n.contextual_prefix_total_chunks;
  return !Number.isInteger(h) || !Number.isInteger(d) || h < 0 || d < 0 || h > d ? null : { prefixed: h, total: d };
}
const tt = 400;
function nt(l, n = {}) {
  const h = k(!1), d = k(""), C = k(""), x = k(!1), y = k([]), m = k(0), V = k(50), P = k(0), B = $(() => Math.max(1, Math.ceil(P.value / V.value))), R = $(() => m.value > 0), J = $(() => m.value < B.value - 1), N = k({}), W = 2e4, D = /* @__PURE__ */ new Map(), Q = /* @__PURE__ */ new Map();
  function ne(u) {
    const t = { ...N.value };
    delete t[u], N.value = t;
    const o = D.get(u);
    o && (clearTimeout(o), D.delete(u)), Q.delete(u);
  }
  const j = y;
  function Y(u) {
    return j.value.find((t) => t.id === u);
  }
  let A = 0;
  async function L() {
    const u = l();
    if (!u) return;
    const t = ++A;
    h.value = !0, d.value = "";
    try {
      const o = m.value * V.value, i = n.includeIndexing ? "&include_indexing=true" : "", p = n.scope?.(), ue = p ? `scope=${p}` : "node_type=document", { data: S } = await se.get(`/api/v1/kb10/${u}/browse?${ue}&limit=${V.value}&offset=${o}${i}`);
      if (t !== A || l() !== u) return;
      if (!S?.success) {
        d.value = S?.error && we(S.error) ? xe : S?.error || "Could not load contents";
        return;
      }
      return y.value = S.nodes || [], P.value = Number(S.total) || 0, C.value = qe(S.pending_source), x.value = S.pending_source?.retrying === !0, !0;
    } catch (o) {
      if (t !== A) return;
      const i = o?.response?.data?.error || o?.message || "could not load contents";
      d.value = we(i) ? xe : i, ye.handleError(o?.response?.status === 401 ? "auth-expired" : "other", o);
    } finally {
      t === A && (h.value = !1);
    }
  }
  function H(u) {
    const t = Math.max(0, Math.min(u, B.value - 1));
    t !== m.value && (m.value = t, T(), L());
  }
  function re() {
    J.value && H(m.value + 1);
  }
  function ce() {
    R.value && H(m.value - 1);
  }
  async function ae(u) {
    const t = l();
    if (!t || N.value[u.id]) return !1;
    const o = Ve(u);
    Q.set(u.id, { kbId: t, scope: n.scope?.() }), N.value = { ...N.value, [u.id]: !0 };
    let i = !1;
    try {
      const { data: p } = await se.delete(`/api/v1/knowledge/${t}/content`, { data: o });
      p?.success ? (i = !0, d.value = "Delete queued. The row clears once indexing catches up.") : d.value = p?.error || "could not queue delete";
    } catch (p) {
      d.value = p?.response?.data?.error || p?.message || "could not queue delete", ye.handleError(p?.response?.status === 401 ? "auth-expired" : "other", p);
    } finally {
      if (!i)
        ne(u.id);
      else {
        const p = u.id;
        D.set(p, setTimeout(() => {
          N.value[p] && (ne(p), d.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, W));
      }
    }
    return i;
  }
  function q() {
    const u = Object.keys(N.value);
    if (u.length === 0) return;
    const t = new Set(y.value.map((i) => i.id)), o = u.filter((i) => {
      const p = Q.get(i);
      return p?.kbId === l() && p.scope === n.scope?.() && !t.has(i);
    });
    if (o.length) {
      for (const i of o) ne(i);
      Object.keys(N.value).length || (d.value = ""), n.onChanged?.();
    }
  }
  let M, ee = !1, G = !1;
  function T() {
    M !== void 0 && clearTimeout(M), M = void 0, G = !1;
  }
  function I() {
    if (l()) {
      if (ee) {
        G = !0;
        return;
      }
      M === void 0 && (M = setTimeout(async () => {
        M = void 0, ee = !0;
        try {
          await L() && q();
        } finally {
          ee = !1;
          const u = G;
          G = !1, u && I();
        }
      }, tt));
    }
  }
  let O = null, z = 0;
  function Z(u) {
    const t = ++z;
    if (O && (O(), O = null), !u) return;
    const o = Ue(u, () => {
      t === z && I();
    });
    if (t !== z) {
      o && o();
      return;
    }
    O = o;
  }
  return pe(() => {
    z++, T(), A++, O && O(), D.forEach((u) => clearTimeout(u)), D.clear();
  }), te([l, () => n.scope?.()], ([u], [t]) => {
    T(), m.value = 0, P.value = 0, y.value = [], C.value = "", x.value = !1, L(), u !== t && Z(u);
  }, { immediate: !0 }), {
    loading: h,
    notice: d,
    indexingNotice: C,
    indexingRetrying: x,
    nodes: y,
    documents: j,
    deleting: N,
    load: L,
    reload: L,
    remove: ae,
    findDoc: Y,
    page: m,
    pageSize: V,
    total: P,
    pageCount: B,
    hasPrev: R,
    hasNext: J,
    next: re,
    prev: ce,
    goToPage: H,
    scheduleRefresh: I
  };
}
const at = { class: "kx-railhead" }, lt = { class: "kx-railhead-title" }, ot = { key: 0 }, it = { class: "kx-railhead-acts" }, st = /* @__PURE__ */ ke({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(l) {
    return (n, h) => (a(), c("div", at, [
      v("span", lt, [
        w(g(l.title), 1),
        l.count !== void 0 ? (a(), c("b", ot, g(l.count), 1)) : _("", !0)
      ]),
      v("div", it, [
        Ne(n.$slots, "actions")
      ])
    ]));
  }
}), rt = ["aria-label"], ut = { class: "kx-modal-h" }, dt = { class: "kx-modal-h-ico" }, ct = { class: "kx-modal-h-text" }, vt = { class: "kx-modal-h-title" }, ft = {
  key: 0,
  class: "kx-modal-h-sub"
}, mt = { class: "kx-modal-body" }, pt = { class: "kx-modal-foot" }, kt = /* @__PURE__ */ ke({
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
  setup(l, { emit: n }) {
    const h = l, d = n;
    function C(x) {
      x.key === "Escape" && !h.busy && d("cancel");
    }
    return te(() => h.open, (x) => {
      x ? window.addEventListener("keydown", C) : window.removeEventListener("keydown", C);
    }), pe(() => window.removeEventListener("keydown", C)), (x, y) => (a(), X(Re, { name: "kx-modal" }, {
      default: F(() => [
        l.open ? (a(), c("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: y[3] || (y[3] = Le((m) => !l.busy && d("cancel"), ["self"]))
        }, [
          v("div", {
            class: de(["kx-modal", { danger: l.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": l.title
          }, [
            v("div", ut, [
              v("span", dt, [
                b(e(U), {
                  icon: l.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              v("span", ct, [
                v("span", vt, g(l.title), 1),
                l.subtitle ? (a(), c("span", ft, g(l.subtitle), 1)) : _("", !0)
              ]),
              b(oe, {
                icon: "tabler:x",
                label: "Close",
                disabled: l.busy,
                onClick: y[0] || (y[0] = (m) => d("cancel"))
              }, null, 8, ["disabled"])
            ]),
            v("div", mt, [
              Ne(x.$slots, "default")
            ]),
            v("div", pt, [
              b($e, {
                variant: "ghost",
                disabled: l.busy,
                onClick: y[1] || (y[1] = (m) => d("cancel"))
              }, {
                default: F(() => [
                  w(g(l.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              b($e, {
                variant: l.danger ? "danger" : "primary",
                loading: l.busy,
                disabled: l.busy,
                onClick: y[2] || (y[2] = (m) => d("confirm"))
              }, {
                default: F(() => [
                  w(g(l.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, rt)
        ])) : _("", !0)
      ]),
      _: 3
    }));
  }
}), ht = { class: "dr" }, yt = { class: "dr-head" }, bt = { class: "dr-badge" }, gt = { class: "dr-head-body" }, _t = { class: "dr-head-top" }, xt = { class: "dr-title" }, wt = { class: "dr-facts" }, $t = {
  key: 0,
  class: "dr-fact"
}, Ct = {
  key: 1,
  class: "dr-fact"
}, Nt = ["title"], Tt = ["href"], It = {
  key: 0,
  class: "dr-state err",
  role: "status"
}, St = { key: 0 }, Et = {
  key: 1,
  class: "dr-skel"
}, Dt = {
  key: 2,
  class: "dr-state err"
}, Rt = {
  key: 0,
  class: "dr-doc"
}, Lt = { class: "dr-doc-main" }, Mt = ["content-type", "source", "filename"], Ot = {
  key: 0,
  class: "dr-clamp-fade",
  "aria-hidden": "true"
}, Pt = ["aria-expanded"], Bt = {
  key: 3,
  class: "dr-state"
}, qt = {
  key: 1,
  class: "dr-chunks"
}, Ut = {
  key: 0,
  class: "dr-state"
}, Vt = ["aria-expanded", "onClick"], jt = { class: "dr-chunk-n" }, zt = { class: "dr-chunk-label" }, Xt = {
  key: 0,
  class: "dr-chunk-cx"
}, Ft = 720, Kt = /* @__PURE__ */ ke({
  __name: "DocReader",
  props: {
    kbId: {},
    node: {}
  },
  setup(l) {
    const n = l, h = k(!1), d = k(""), C = k(""), x = k(""), y = k([]), m = k(0), V = k(""), P = k("read"), B = k(!1), R = k({});
    function J(t) {
      return String((t.metadata || {}).contextual_prefix || "");
    }
    const N = $(() => n.node.metadata || {}), W = $(() => N.value.status === "failed"), D = $(() => typeof N.value.error == "string" ? N.value.error.trim() : ""), Q = $(() => N.value.source_url), ne = $(() => x.value || n.node.content_type || "text/markdown"), j = $(() => String(N.value.original_mime_type || N.value.source_mime || "")), Y = $(() => je(N.value) ? ze(j.value || n.node.content_type || "") : !1), A = $(() => `/api/v1/kb10/${n.kbId}/nodes/${n.node.id}/source`), L = $(() => String(N.value.filename || N.value.original_filename || "")), H = $(() => C.value ? C.value : y.value.map((t) => t.content).filter(Boolean).join(`

`)), re = $(() => {
      const t = H.value.trim();
      return t ? t.split(/\s+/).length : 0;
    });
    function ce() {
      Y.value && (B.value = !B.value);
    }
    const ae = k(null), q = k(!1), M = k(!1);
    function ee() {
      const t = ae.value;
      if (!t) {
        M.value = !1;
        return;
      }
      M.value = t.scrollHeight - Ft > 24;
    }
    let G = null;
    function T() {
      G?.disconnect();
      const t = ae.value;
      t && (G = new ResizeObserver(() => ee()), G.observe(t), _e(ee));
    }
    const I = $(() => M.value && !q.value);
    let O = 0;
    async function z() {
      if (!n.kbId || !n.node?.id) return;
      const t = ++O;
      h.value = !0, d.value = "", C.value = "", x.value = "", y.value = [], m.value = 0, V.value = "", P.value = "read", R.value = {}, q.value = !1, M.value = !1;
      try {
        const [{ data: o }, { data: i }, { data: p }] = await Promise.all([
          se.get(`/api/v1/kb10/${n.kbId}/browse?node_id=${n.node.id}`),
          se.get(`/api/v1/kb10/${n.kbId}/browse?parent_id=${n.node.id}&node_type=chunk&include_content=true&limit=200`),
          se.get(`/api/v1/kb10/${n.kbId}/browse?parent_id=${n.node.id}&node_type=summary&include_content=true&limit=1`)
        ]);
        if (t !== O) return;
        if (o?.success && o.node && (C.value = String(o.node.content || ""), x.value = String(o.node.content_type || "")), i?.success) {
          if (!Number.isInteger(i.total) || i.total < 0) throw new Error("Invalid chunk total");
          m.value = i.total;
          const ue = i.nodes;
          if (y.value = ue.filter((S) => S.node_type === "chunk").sort((S, ve) => Number((S.metadata || {}).index ?? (S.metadata || {}).chunk_index ?? 0) - Number((ve.metadata || {}).index ?? (ve.metadata || {}).chunk_index ?? 0)), !p?.success) throw new Error(p?.error || "could not load summary");
          V.value = p.nodes[0]?.content || "", C.value || (C.value = V.value || n.node.content || "");
        }
        !o?.success && !i?.success && (d.value = o?.error || i?.error || "could not load document");
      } catch (o) {
        if (t !== O) return;
        d.value = o?.response?.data?.error || o?.message || "could not load document", ye.handleError(o?.response?.status === 401 ? "auth-expired" : "other", o);
      } finally {
        t === O && (h.value = !1);
      }
    }
    const Z = $(() => [
      { id: "read", label: "Read", icon: "tabler:book-2" },
      { id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: m.value || void 0 }
    ]);
    function u(t) {
      R.value = { ...R.value, [t.id]: !R.value[t.id] };
    }
    return te([H, P, h], () => {
      P.value === "read" && !h.value && _e(T);
    }), te(Y, (t) => {
      t || (B.value = !1);
    }), te(() => n.node?.id, () => z(), { immediate: !0 }), pe(() => {
      G?.disconnect();
    }), (t, o) => (a(), c("div", ht, [
      v("header", yt, [
        v("span", bt, [
          b(e(U), {
            icon: e(Ie)(l.node),
            "aria-hidden": "true"
          }, null, 8, ["icon"])
        ]),
        v("div", gt, [
          v("div", _t, [
            v("h2", xt, g(e(ie)(l.node)), 1),
            Y.value ? (a(), X(e(Xe), {
              key: 0,
              class: de(["dr-orig-btn", { on: B.value }]),
              label: B.value ? "Hide original" : "View original",
              onOpen: ce
            }, null, 8, ["class", "label"])) : _("", !0)
          ]),
          v("div", wt, [
            m.value ? (a(), c("span", $t, [
              b(e(U), { icon: "tabler:layout-grid" }),
              w(g(m.value.toLocaleString()) + " chunks", 1)
            ])) : _("", !0),
            re.value ? (a(), c("span", Ct, [
              b(e(U), { icon: "tabler:align-left" }),
              w(g(re.value.toLocaleString()) + " words", 1)
            ])) : _("", !0),
            l.node.created_at ? (a(), c("span", {
              key: 2,
              class: "dr-fact",
              title: e(Ze)(l.node.created_at)
            }, [
              b(e(U), { icon: "tabler:clock" }),
              w(g(e(Se)(l.node.created_at)), 1)
            ], 8, Nt)) : _("", !0),
            Q.value ? (a(), c("a", {
              key: 3,
              class: "dr-fact link",
              href: Q.value,
              target: "_blank",
              rel: "noopener"
            }, [
              b(e(U), { icon: "tabler:external-link" }),
              o[3] || (o[3] = w("Source", -1))
            ], 8, Tt)) : _("", !0)
          ])
        ])
      ]),
      W.value ? (a(), c("div", It, [
        b(e(U), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        v("span", null, [
          o[4] || (o[4] = w("Indexing failed", -1)),
          D.value ? (a(), c("span", St, ": " + g(D.value), 1)) : _("", !0)
        ])
      ])) : _("", !0),
      b(e(Te), {
        tabs: Z.value,
        active: P.value,
        onSelect: o[0] || (o[0] = (i) => P.value = i)
      }, null, 8, ["tabs", "active"]),
      h.value ? (a(), c("div", Et, [
        (a(), c(K, null, me(6, (i) => v("div", {
          key: i,
          class: "dr-skel-line"
        })), 64))
      ])) : d.value ? (a(), c("div", Dt, [
        b(e(U), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        w(" " + g(d.value), 1)
      ])) : (a(), c(K, { key: 3 }, [
        P.value === "read" ? (a(), c("div", Rt, [
          v("div", Lt, [
            V.value ? (a(), X(e(Fe), {
              key: 0,
              text: V.value
            }, null, 8, ["text"])) : _("", !0),
            H.value ? (a(), c("div", {
              key: 1,
              class: de(["dr-clamp", { clamped: I.value }])
            }, [
              v("div", {
                ref_key: "bodyRef",
                ref: ae,
                class: "dr-clamp-inner"
              }, [
                v("wc-resource-view", {
                  class: "dr-rv",
                  "content-type": ne.value,
                  source: H.value,
                  filename: L.value
                }, null, 8, Mt)
              ], 512),
              I.value ? (a(), c("div", Ot)) : _("", !0)
            ], 2)) : _("", !0),
            M.value ? (a(), c("button", {
              key: 2,
              type: "button",
              class: "dr-more",
              "aria-expanded": q.value,
              onClick: o[1] || (o[1] = (i) => q.value = !q.value)
            }, [
              b(e(U), {
                icon: q.value ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              w(" " + g(q.value ? "Show less" : "Show more"), 1)
            ], 8, Pt)) : _("", !0),
            !H.value && !W.value ? (a(), c("div", Bt, [
              b(e(U), {
                icon: "tabler:file-off",
                "aria-hidden": "true"
              }),
              o[5] || (o[5] = w(" No readable content was indexed for this document.", -1))
            ])) : _("", !0)
          ])
        ])) : (a(), c("div", qt, [
          y.value.length ? _("", !0) : (a(), c("div", Ut, [
            b(e(U), {
              icon: "tabler:layout-grid",
              "aria-hidden": "true"
            }),
            o[6] || (o[6] = w(" This document has no chunks.", -1))
          ])),
          (a(!0), c(K, null, me(y.value, (i, p) => (a(), c("div", {
            key: i.id,
            class: de(["dr-chunk", { open: R.value[i.id] }])
          }, [
            v("button", {
              type: "button",
              class: "dr-chunk-h",
              "aria-expanded": !!R.value[i.id],
              onClick: (ue) => u(i)
            }, [
              v("span", jt, g(p + 1), 1),
              v("span", zt, "Chunk " + g(p + 1), 1),
              b(e(U), {
                class: "dr-chunk-chev",
                icon: R.value[i.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, Vt),
            J(i) ? (a(), c("p", Xt, [
              b(e(U), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              v("span", null, g(J(i)), 1)
            ])) : _("", !0),
            v("p", {
              class: de(["dr-chunk-body", { clamp: !R.value[i.id] }])
            }, g(i.content), 3)
          ], 2))), 128))
        ]))
      ], 64)),
      b(e(Ke), {
        contained: "",
        open: B.value && Y.value,
        title: L.value || "Original",
        "content-type": j.value || l.node.content_type || "",
        "source-url": A.value,
        filename: L.value,
        onClose: o[2] || (o[2] = (i) => B.value = !1)
      }, null, 8, ["open", "title", "content-type", "source-url", "filename"])
    ]));
  }
}), Wt = { class: "kb-page kd" }, At = { class: "kd-filter" }, Ht = ["aria-label"], Gt = {
  key: 0,
  class: "kd-list-skel"
}, Jt = ["disabled", "onClick"], Qt = { class: "kd-row-ic" }, Yt = { class: "kd-row-main" }, Zt = { class: "kd-row-title" }, en = { class: "kd-row-sub" }, tn = {
  key: 1,
  class: "kd-list-empty"
}, nn = {
  key: 0,
  class: "kd-pager"
}, an = { class: "kd-pager-label" }, ln = { class: "kx-main-scroll kd-reader" }, on = /* @__PURE__ */ ke({
  __name: "KbDocument",
  setup(l) {
    const n = Pe(), h = Be(), d = $(() => n.value.config?.kb_id || ""), C = $(() => n.value.config?.route || "");
    let x = "", y = !1;
    const m = k("documents"), V = [
      { id: "documents", label: "Documents" },
      { id: "failures", label: "Indexing failures" }
    ], P = $(() => m.value === "documents" ? "Documents" : "Indexing failures"), {
      loading: B,
      notice: R,
      indexingNotice: J,
      indexingRetrying: N,
      documents: W,
      deleting: D,
      scheduleRefresh: Q,
      remove: ne,
      findDoc: j,
      page: Y,
      pageSize: A,
      total: L,
      hasPrev: H,
      hasNext: re,
      next: ce,
      prev: ae
    } = nt(() => d.value, { includeIndexing: !0, scope: () => m.value }), q = k(""), M = $(() => {
      const f = q.value.trim().toLowerCase();
      return f ? W.value.filter((s) => ie(s).toLowerCase().includes(f)) : W.value;
    }), ee = $(() => L.value === 0 ? 0 : Y.value * A.value + 1), G = $(() => Math.min((Y.value + 1) * A.value, L.value)), T = k(""), I = k(null), O = $(() => D.value[T.value] ? null : j(T.value) || (I.value?.id === T.value ? I.value : null));
    let z = 0;
    const Z = k(!1), u = k(!1), t = k(null), o = $(() => !!t.value && !!D.value[t.value.id]), i = k(""), p = k({});
    async function ue(f) {
      const s = d.value, r = f.retry_source_event_id;
      if (!(!s || !r || p.value[r])) {
        p.value[r] = !0, i.value = "";
        try {
          const { data: E } = await se.post(`/api/v1/knowledge/${encodeURIComponent(s)}/retry-source`, {
            node_id: f.id,
            failed_event_id: r
          });
          if (s !== d.value) return;
          if (!E?.success) throw new Error(E?.error || "Could not retry indexing");
          i.value = "Indexing retry requested.", Q();
        } catch (E) {
          if (s !== d.value) return;
          i.value = E?.response?.data?.error || E?.message || "Could not retry indexing";
        } finally {
          s === d.value && delete p.value[r];
        }
      }
    }
    function S(f) {
      if (D.value[f.id]) return;
      const s = T.value !== f.id;
      T.value = f.id, s && !y && (x = f.id, h("navigate", f.id));
    }
    function ve(f) {
      const s = j(f);
      s && (S(s), u.value = !1);
    }
    function he(f) {
      return et(f);
    }
    function be(f) {
      f !== m.value && (z++, u.value = !1, i.value = "", T.value = "", I.value = null, q.value = "", m.value = f === "failures" ? "failures" : "documents");
    }
    function Ee(f) {
      t.value = f;
    }
    async function De() {
      const f = t.value;
      if (!f) return;
      await ne(f) && (T.value === f.id && (T.value = ""), I.value?.id === f.id && (I.value = null), x === f.id && (z++, x = "", h("navigate", "")), t.value = null);
    }
    function ge(f) {
      f.key === "Escape" && u.value && (u.value = !1);
    }
    return Me(() => {
      window.addEventListener("keydown", ge), Oe("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), pe(() => {
      z++, window.removeEventListener("keydown", ge);
    }), te(W, (f) => {
      if (I.value && j(I.value.id) && (I.value = null), O.value) return;
      const s = f.filter((le) => !D.value[le.id]), E = s.find((le) => le.id === x) || s[0];
      if (E) {
        y = !0;
        try {
          S(E);
        } finally {
          y = !1;
        }
      } else j(T.value) || (T.value = "");
    }), te(d, () => {
      T.value = "", i.value = "", p.value = {};
    }), te([d, C], async ([f, s]) => {
      x = s;
      const r = ++z;
      if (I.value?.id !== s && (I.value = null), !f || !s || s === T.value) return;
      let E = j(s);
      if (!E)
        try {
          const { data: le } = await se.get(`/api/v1/kb10/${f}/browse?node_id=${encodeURIComponent(s)}`);
          if (r !== z || le?.node?.node_type !== "document" || le.node.parent_id) return;
          E = le.node;
        } catch {
          return;
        }
      be(E.metadata?.status === "failed" ? "failures" : "documents"), I.value = j(E.id) ? null : E, y = !0;
      try {
        S(E);
      } finally {
        y = !1;
      }
    }, { immediate: !0 }), (f, s) => (a(), c("div", Wt, [
      e(R) ? (a(), X(e(fe), {
        key: 0,
        class: "kd-notice"
      }, {
        default: F(() => [
          w(g(e(R)), 1)
        ]),
        _: 1
      })) : _("", !0),
      e(J) ? (a(), X(e(fe), {
        key: 1,
        class: "kd-notice",
        role: "status"
      }, {
        default: F(() => [
          w(g(e(J)), 1)
        ]),
        _: 1
      })) : _("", !0),
      e(J) && e(N) ? (a(), X(e(fe), {
        key: 2,
        class: "kd-notice",
        role: "status"
      }, {
        default: F(() => [...s[8] || (s[8] = [
          w("Work is delayed and will retry automatically.", -1)
        ])]),
        _: 1
      })) : _("", !0),
      i.value ? (a(), X(e(fe), {
        key: 3,
        class: "kd-notice",
        role: "status"
      }, {
        default: F(() => [
          w(g(i.value), 1)
        ]),
        _: 1
      })) : _("", !0),
      b(e(We), null, {
        rail: F(() => [
          b(e(st), {
            title: P.value,
            count: e(L)
          }, {
            actions: F(() => [
              m.value === "documents" ? (a(), X(e(oe), {
                key: 0,
                icon: "tabler:search",
                label: "Search",
                active: u.value,
                onClick: s[0] || (s[0] = (r) => u.value = !u.value)
              }, null, 8, ["active"])) : _("", !0),
              b(e(oe), {
                icon: "tabler:plus",
                label: "Add document",
                active: Z.value,
                onClick: s[1] || (s[1] = (r) => Z.value = !0)
              }, null, 8, ["active"])
            ]),
            _: 1
          }, 8, ["title", "count"]),
          b(e(Te), {
            tabs: V,
            active: m.value,
            onSelect: be
          }, null, 8, ["active"]),
          v("div", At, [
            b(e(Ge), {
              modelValue: q.value,
              "onUpdate:modelValue": s[2] || (s[2] = (r) => q.value = r),
              placeholder: m.value === "failures" ? "Filter indexing failures…" : "Filter documents…"
            }, null, 8, ["modelValue", "placeholder"])
          ]),
          v("nav", {
            class: "kd-list",
            "aria-label": P.value
          }, [
            e(B) && !e(W).length ? (a(), c("div", Gt, [
              (a(), c(K, null, me(6, (r) => v("div", {
                key: r,
                class: "kd-skel-row"
              })), 64))
            ])) : _("", !0),
            (a(!0), c(K, null, me(M.value, (r) => (a(), c("div", {
              key: r.id,
              class: de(["kd-row", { on: T.value === r.id }])
            }, [
              v("button", {
                class: "kd-row-select",
                type: "button",
                disabled: !!e(D)[r.id],
                onClick: (E) => S(r)
              }, [
                v("span", Qt, [
                  b(e(U), {
                    icon: e(Ie)(r),
                    "aria-hidden": "true"
                  }, null, 8, ["icon"])
                ]),
                v("span", Yt, [
                  v("span", Zt, g(e(ie)(r)), 1),
                  v("span", en, [
                    w(g(e(Ye)(r)), 1),
                    r.created_at ? (a(), c(K, { key: 0 }, [
                      w(" · " + g(e(Se)(r.created_at)), 1)
                    ], 64)) : _("", !0),
                    he(r) ? (a(), c(K, { key: 1 }, [
                      w(" · " + g(he(r).prefixed) + "/" + g(he(r).total) + " contextual ", 1)
                    ], 64)) : (a(), c(K, { key: 2 }, [
                      w(" · Context unknown")
                    ], 64))
                  ])
                ])
              ], 8, Jt),
              r.retry_source_event_id ? (a(), X(e(oe), {
                key: 0,
                icon: "tabler:refresh",
                label: `Retry indexing ${e(ie)(r)}`,
                size: "sm",
                spin: !!p.value[r.retry_source_event_id],
                disabled: !!p.value[r.retry_source_event_id] || !!e(D)[r.id],
                onClick: (E) => ue(r)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : _("", !0),
              b(e(oe), {
                class: "kd-row-del",
                icon: "tabler:trash",
                label: `Delete ${e(ie)(r)}`,
                variant: "danger",
                size: "sm",
                spin: !!e(D)[r.id],
                disabled: !!e(D)[r.id],
                onClick: (E) => Ee(r)
              }, null, 8, ["label", "spin", "disabled", "onClick"])
            ], 2))), 128)),
            !e(B) && !e(R) && !M.value.length ? (a(), c("div", tn, [
              m.value === "failures" ? (a(), c(K, { key: 0 }, [
                w(g(e(W).length ? "No indexing failures match." : "No indexing failures."), 1)
              ], 64)) : e(W).length ? (a(), c(K, { key: 1 }, [
                w("No documents match.")
              ], 64)) : e(J) ? (a(), c(K, { key: 2 }, [
                w("Documents appear here after indexing.")
              ], 64)) : (a(), c(K, { key: 3 }, [
                w("No documents yet.")
              ], 64))
            ])) : _("", !0)
          ], 8, Ht),
          e(L) > e(A) ? (a(), c("div", nn, [
            b(e(oe), {
              icon: "tabler:chevron-left",
              label: "Previous page",
              size: "sm",
              disabled: !e(H),
              onClick: e(ae)
            }, null, 8, ["disabled", "onClick"]),
            v("span", an, g(ee.value) + "–" + g(G.value) + " of " + g(e(L)), 1),
            b(e(oe), {
              icon: "tabler:chevron-right",
              label: "Next page",
              size: "sm",
              disabled: !e(re),
              onClick: e(ce)
            }, null, 8, ["disabled", "onClick"])
          ])) : _("", !0)
        ]),
        default: F(() => [
          v("div", ln, [
            u.value ? (a(), X(e(Ae), {
              key: 0,
              "kb-id": d.value,
              layout: "panel",
              ask: "",
              onOpen: s[3] || (s[3] = (r) => r.parent_id && ve(r.parent_id)),
              onClose: s[4] || (s[4] = (r) => u.value = !1)
            }, null, 8, ["kb-id"])) : O.value ? (a(), X(Kt, {
              key: 1,
              "kb-id": d.value,
              node: O.value
            }, null, 8, ["kb-id", "node"])) : (a(), X(He, {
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
      b(e(Je), {
        open: Z.value,
        title: "Add to library",
        icon: "tabler:plus",
        onClose: s[6] || (s[6] = (r) => Z.value = !1)
      }, {
        default: F(() => [
          b(Qe, {
            "kb-id": d.value,
            noun: "document",
            onChanged: s[5] || (s[5] = (r) => {
              r && (Z.value = !1), e(Q)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      b(e(kt), {
        open: !!t.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: t.value ? e(ie)(t.value) : "",
        "confirm-label": "Delete",
        busy: o.value,
        onCancel: s[7] || (s[7] = (r) => t.value = null),
        onConfirm: De
      }, {
        default: F(() => [
          s[9] || (s[9] = w(" Remove ", -1)),
          v("strong", null, g(t.value ? e(ie)(t.value) : ""), 1),
          s[10] || (s[10] = w(" from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])
    ]));
  }
}), fn = {
  rootComponent: on
};
export {
  fn as mountConfig
};
