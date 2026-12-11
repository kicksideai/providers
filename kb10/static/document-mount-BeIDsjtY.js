import { ref as h, computed as w, onBeforeUnmount as pe, watch as te, defineComponent as ke, openBlock as a, createElementBlock as c, createElementVNode as v, createTextVNode as $, toDisplayString as k, createCommentVNode as _, renderSlot as Ne, createBlock as X, Transition as Re, withCtx as F, withModifiers as Le, normalizeClass as de, createVNode as g, unref as e, nextTick as _e, Fragment as J, renderList as me, onMounted as Me } from "vue";
import { Icon as U } from "@iconify/vue";
import { api as se, host as ye, loadByTagName as Oe } from "@wippy-fe/proxy";
import { u as Pe, a as Be } from "./wc-runtime-CuuaQDIp.js";
import { E as xe, i as we, f as qe, s as Ue, c as Ve, _ as oe, u as je, a as ze, n as ie, b as Xe, d as Te, e as Fe, g as Ke, h as fe, j as We, k as Ae, l as He, m as Ge, o as Je, p as Qe } from "./AddPanel.vue_vue_type_script_setup_true_lang-C_ZQnq2U.js";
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
  const y = l.metadata || {}, d = String(y.filename || y.source_url || y.title || ""), C = d.lastIndexOf(".");
  if (C > 0 && C < d.length - 1) {
    const x = d.slice(C + 1).split(/[?#]/)[0];
    if (x.length <= 5) return x.toUpperCase();
  }
  return y.source_url ? "URL" : n.startsWith("image/") ? "IMG" : "DOC";
}
function Ie(l) {
  const n = l.content_type || "";
  return (l.metadata || {}).source_url ? "tabler:world" : n === "application/pdf" ? "tabler:file-type-pdf" : n === "text/markdown" ? "tabler:markdown" : n === "text/csv" || n.includes("spreadsheet") || n.includes("excel") ? "tabler:table" : n === "application/json" ? "tabler:json" : n.includes("word") || n.includes("document") ? "tabler:file-text" : n.includes("presentation") || n.includes("powerpoint") ? "tabler:presentation" : n === "text/html" ? "tabler:file-code" : n.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function Se(l) {
  if (!l) return "";
  const n = new Date(l), y = n.getTime();
  if (Number.isNaN(y)) return "";
  const d = Date.now() - y, C = Math.round(d / 1e3);
  if (C < 45) return "just now";
  const x = Math.round(C / 60);
  if (x < 60) return `${x}m ago`;
  const b = Math.round(x / 60);
  if (b < 24) return `${b}h ago`;
  const m = Math.round(b / 24);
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
  const n = l.metadata || {}, y = n.contextual_prefix_chunks, d = n.contextual_prefix_total_chunks;
  return !Number.isInteger(y) || !Number.isInteger(d) || y < 0 || d < 0 || y > d ? null : { prefixed: y, total: d };
}
const tt = 400;
function nt(l, n = {}) {
  const y = h(!1), d = h(""), C = h(""), x = h(!1), b = h([]), m = h(0), V = h(50), P = h(0), B = w(() => Math.max(1, Math.ceil(P.value / V.value))), R = w(() => m.value > 0), G = w(() => m.value < B.value - 1), N = h({}), K = 2e4, D = /* @__PURE__ */ new Map(), Q = /* @__PURE__ */ new Map();
  function ne(u) {
    const t = { ...N.value };
    delete t[u], N.value = t;
    const i = D.get(u);
    i && (clearTimeout(i), D.delete(u)), Q.delete(u);
  }
  const j = b;
  function Y(u) {
    return j.value.find((t) => t.id === u);
  }
  let W = 0;
  async function L() {
    const u = l();
    if (!u) return;
    const t = ++W;
    y.value = !0, d.value = "";
    try {
      const i = m.value * V.value, s = n.includeIndexing ? "&include_indexing=true" : "", p = n.scope?.(), ue = p ? `scope=${p}` : "node_type=document", { data: S } = await se.get(`/api/v1/kb10/${u}/browse?${ue}&limit=${V.value}&offset=${i}${s}`);
      if (t !== W || l() !== u) return;
      if (!S?.success) {
        d.value = S?.error && we(S.error) ? xe : S?.error || "Could not load contents";
        return;
      }
      return b.value = S.nodes || [], P.value = Number(S.total) || 0, C.value = qe(S.pending_source), x.value = S.pending_source?.retrying === !0, !0;
    } catch (i) {
      if (t !== W) return;
      const s = i?.response?.data?.error || i?.message || "could not load contents";
      d.value = we(s) ? xe : s, ye.handleError(i?.response?.status === 401 ? "auth-expired" : "other", i);
    } finally {
      t === W && (y.value = !1);
    }
  }
  function A(u) {
    const t = Math.max(0, Math.min(u, B.value - 1));
    t !== m.value && (m.value = t, T(), L());
  }
  function re() {
    G.value && A(m.value + 1);
  }
  function ce() {
    R.value && A(m.value - 1);
  }
  async function ae(u) {
    const t = l();
    if (!t || N.value[u.id]) return !1;
    const i = Ve(u);
    Q.set(u.id, { kbId: t, scope: n.scope?.() }), N.value = { ...N.value, [u.id]: !0 };
    let s = !1;
    try {
      const { data: p } = await se.delete(`/api/v1/knowledge/${t}/content`, { data: i });
      p?.success ? (s = !0, d.value = "Delete queued. The row clears once indexing catches up.") : d.value = p?.error || "could not queue delete";
    } catch (p) {
      d.value = p?.response?.data?.error || p?.message || "could not queue delete", ye.handleError(p?.response?.status === 401 ? "auth-expired" : "other", p);
    } finally {
      if (!s)
        ne(u.id);
      else {
        const p = u.id;
        D.set(p, setTimeout(() => {
          N.value[p] && (ne(p), d.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, K));
      }
    }
    return s;
  }
  function q() {
    const u = Object.keys(N.value);
    if (u.length === 0) return;
    const t = new Set(b.value.map((s) => s.id)), i = u.filter((s) => {
      const p = Q.get(s);
      return p?.kbId === l() && p.scope === n.scope?.() && !t.has(s);
    });
    if (i.length) {
      for (const s of i) ne(s);
      Object.keys(N.value).length || (d.value = ""), n.onChanged?.();
    }
  }
  let M, ee = !1, H = !1;
  function T() {
    M !== void 0 && clearTimeout(M), M = void 0, H = !1;
  }
  function I() {
    if (l()) {
      if (ee) {
        H = !0;
        return;
      }
      M === void 0 && (M = setTimeout(async () => {
        M = void 0, ee = !0;
        try {
          await L() && q();
        } finally {
          ee = !1;
          const u = H;
          H = !1, u && I();
        }
      }, tt));
    }
  }
  let O = null, z = 0;
  function Z(u) {
    const t = ++z;
    if (O && (O(), O = null), !u) return;
    const i = Ue(u, () => {
      t === z && I();
    });
    if (t !== z) {
      i && i();
      return;
    }
    O = i;
  }
  return pe(() => {
    z++, T(), W++, O && O(), D.forEach((u) => clearTimeout(u)), D.clear();
  }), te([l, () => n.scope?.()], ([u], [t]) => {
    T(), m.value = 0, P.value = 0, b.value = [], C.value = "", x.value = !1, L(), u !== t && Z(u);
  }, { immediate: !0 }), {
    loading: y,
    notice: d,
    indexingNotice: C,
    indexingRetrying: x,
    nodes: b,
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
    hasNext: G,
    next: re,
    prev: ce,
    goToPage: A,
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
    return (n, y) => (a(), c("div", at, [
      v("span", lt, [
        $(k(l.title), 1),
        l.count !== void 0 ? (a(), c("b", ot, k(l.count), 1)) : _("", !0)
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
    const y = l, d = n;
    function C(x) {
      x.key === "Escape" && !y.busy && d("cancel");
    }
    return te(() => y.open, (x) => {
      x ? window.addEventListener("keydown", C) : window.removeEventListener("keydown", C);
    }), pe(() => window.removeEventListener("keydown", C)), (x, b) => (a(), X(Re, { name: "kx-modal" }, {
      default: F(() => [
        l.open ? (a(), c("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: b[3] || (b[3] = Le((m) => !l.busy && d("cancel"), ["self"]))
        }, [
          v("div", {
            class: de(["kx-modal", { danger: l.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": l.title
          }, [
            v("div", ut, [
              v("span", dt, [
                g(e(U), {
                  icon: l.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              v("span", ct, [
                v("span", vt, k(l.title), 1),
                l.subtitle ? (a(), c("span", ft, k(l.subtitle), 1)) : _("", !0)
              ]),
              g(oe, {
                icon: "tabler:x",
                label: "Close",
                disabled: l.busy,
                onClick: b[0] || (b[0] = (m) => d("cancel"))
              }, null, 8, ["disabled"])
            ]),
            v("div", mt, [
              Ne(x.$slots, "default")
            ]),
            v("div", pt, [
              g($e, {
                variant: "ghost",
                disabled: l.busy,
                onClick: b[1] || (b[1] = (m) => d("cancel"))
              }, {
                default: F(() => [
                  $(k(l.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              g($e, {
                variant: l.danger ? "danger" : "primary",
                loading: l.busy,
                disabled: l.busy,
                onClick: b[2] || (b[2] = (m) => d("confirm"))
              }, {
                default: F(() => [
                  $(k(l.confirmLabel), 1)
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
    const n = l, y = h(!1), d = h(""), C = h(""), x = h(""), b = h([]), m = h(0), V = h(""), P = h("read"), B = h(!1), R = h({});
    function G(t) {
      return String((t.metadata || {}).contextual_prefix || "");
    }
    const N = w(() => n.node.metadata || {}), K = w(() => N.value.status === "failed"), D = w(() => typeof N.value.error == "string" ? N.value.error.trim() : ""), Q = w(() => N.value.source_url), ne = w(() => x.value || n.node.content_type || "text/markdown"), j = w(() => String(N.value.original_mime_type || N.value.source_mime || "")), Y = w(() => je(N.value) ? ze(j.value || n.node.content_type || "") : !1), W = w(() => `/api/v1/kb10/${n.kbId}/nodes/${n.node.id}/source`), L = w(() => String(N.value.filename || N.value.original_filename || "")), A = w(() => C.value ? C.value : b.value.map((t) => t.content).filter(Boolean).join(`

`)), re = w(() => {
      const t = A.value.trim();
      return t ? t.split(/\s+/).length : 0;
    });
    function ce() {
      Y.value && (B.value = !B.value);
    }
    const ae = h(null), q = h(!1), M = h(!1);
    function ee() {
      const t = ae.value;
      if (!t) {
        M.value = !1;
        return;
      }
      M.value = t.scrollHeight - Ft > 24;
    }
    let H = null;
    function T() {
      H?.disconnect();
      const t = ae.value;
      t && (H = new ResizeObserver(() => ee()), H.observe(t), _e(ee));
    }
    const I = w(() => M.value && !q.value);
    let O = 0;
    async function z() {
      if (!n.kbId || !n.node?.id) return;
      const t = ++O;
      y.value = !0, d.value = "", C.value = "", x.value = "", b.value = [], m.value = 0, V.value = "", P.value = "read", R.value = {}, q.value = !1, M.value = !1;
      try {
        const [{ data: i }, { data: s }, { data: p }] = await Promise.all([
          se.get(`/api/v1/kb10/${n.kbId}/browse?node_id=${n.node.id}`),
          se.get(`/api/v1/kb10/${n.kbId}/browse?parent_id=${n.node.id}&node_type=chunk&include_content=true&limit=200`),
          se.get(`/api/v1/kb10/${n.kbId}/browse?parent_id=${n.node.id}&node_type=summary&include_content=true&limit=1`)
        ]);
        if (t !== O) return;
        if (i?.success && i.node && (C.value = String(i.node.content || ""), x.value = String(i.node.content_type || "")), s?.success) {
          if (!Number.isInteger(s.total) || s.total < 0) throw new Error("Invalid chunk total");
          m.value = s.total;
          const ue = s.nodes;
          if (b.value = ue.filter((S) => S.node_type === "chunk").sort((S, ve) => Number((S.metadata || {}).index ?? (S.metadata || {}).chunk_index ?? 0) - Number((ve.metadata || {}).index ?? (ve.metadata || {}).chunk_index ?? 0)), !p?.success) throw new Error(p?.error || "could not load summary");
          V.value = p.nodes[0]?.content || "", C.value || (C.value = V.value || n.node.content || "");
        }
        !i?.success && !s?.success && (d.value = i?.error || s?.error || "could not load document");
      } catch (i) {
        if (t !== O) return;
        d.value = i?.response?.data?.error || i?.message || "could not load document", ye.handleError(i?.response?.status === 401 ? "auth-expired" : "other", i);
      } finally {
        t === O && (y.value = !1);
      }
    }
    const Z = w(() => [
      { id: "read", label: "Read", icon: "tabler:book-2" },
      { id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: m.value || void 0 }
    ]);
    function u(t) {
      R.value = { ...R.value, [t.id]: !R.value[t.id] };
    }
    return te([A, P, y], () => {
      P.value === "read" && !y.value && _e(T);
    }), te(Y, (t) => {
      t || (B.value = !1);
    }), te(() => n.node?.id, () => z(), { immediate: !0 }), pe(() => {
      H?.disconnect();
    }), (t, i) => (a(), c("div", ht, [
      v("header", yt, [
        v("span", bt, [
          g(e(U), {
            icon: e(Ie)(l.node),
            "aria-hidden": "true"
          }, null, 8, ["icon"])
        ]),
        v("div", gt, [
          v("div", _t, [
            v("h2", xt, k(e(ie)(l.node)), 1),
            Y.value ? (a(), X(e(Xe), {
              key: 0,
              class: de(["dr-orig-btn", { on: B.value }]),
              label: B.value ? "Hide original" : "View original",
              onOpen: ce
            }, null, 8, ["class", "label"])) : _("", !0)
          ]),
          v("div", wt, [
            m.value ? (a(), c("span", $t, [
              g(e(U), { icon: "tabler:layout-grid" }),
              $(k(m.value.toLocaleString()) + " chunks", 1)
            ])) : _("", !0),
            re.value ? (a(), c("span", Ct, [
              g(e(U), { icon: "tabler:align-left" }),
              $(k(re.value.toLocaleString()) + " words", 1)
            ])) : _("", !0),
            l.node.created_at ? (a(), c("span", {
              key: 2,
              class: "dr-fact",
              title: e(Ze)(l.node.created_at)
            }, [
              g(e(U), { icon: "tabler:clock" }),
              $(k(e(Se)(l.node.created_at)), 1)
            ], 8, Nt)) : _("", !0),
            Q.value ? (a(), c("a", {
              key: 3,
              class: "dr-fact link",
              href: Q.value,
              target: "_blank",
              rel: "noopener"
            }, [
              g(e(U), { icon: "tabler:external-link" }),
              i[3] || (i[3] = $("Source", -1))
            ], 8, Tt)) : _("", !0)
          ])
        ])
      ]),
      K.value ? (a(), c("div", It, [
        g(e(U), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        v("span", null, [
          i[4] || (i[4] = $("Indexing failed", -1)),
          D.value ? (a(), c("span", St, ": " + k(D.value), 1)) : _("", !0)
        ])
      ])) : _("", !0),
      g(e(Te), {
        tabs: Z.value,
        active: P.value,
        onSelect: i[0] || (i[0] = (s) => P.value = s)
      }, null, 8, ["tabs", "active"]),
      y.value ? (a(), c("div", Et, [
        (a(), c(J, null, me(6, (s) => v("div", {
          key: s,
          class: "dr-skel-line"
        })), 64))
      ])) : d.value ? (a(), c("div", Dt, [
        g(e(U), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        $(" " + k(d.value), 1)
      ])) : (a(), c(J, { key: 3 }, [
        P.value === "read" ? (a(), c("div", Rt, [
          v("div", Lt, [
            V.value ? (a(), X(e(Fe), {
              key: 0,
              text: V.value
            }, null, 8, ["text"])) : _("", !0),
            A.value ? (a(), c("div", {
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
                  source: A.value,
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
              onClick: i[1] || (i[1] = (s) => q.value = !q.value)
            }, [
              g(e(U), {
                icon: q.value ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              $(" " + k(q.value ? "Show less" : "Show more"), 1)
            ], 8, Pt)) : _("", !0),
            !A.value && !K.value ? (a(), c("div", Bt, [
              g(e(U), {
                icon: "tabler:file-off",
                "aria-hidden": "true"
              }),
              i[5] || (i[5] = $(" No readable content was indexed for this document.", -1))
            ])) : _("", !0)
          ])
        ])) : (a(), c("div", qt, [
          b.value.length ? _("", !0) : (a(), c("div", Ut, [
            g(e(U), {
              icon: "tabler:layout-grid",
              "aria-hidden": "true"
            }),
            i[6] || (i[6] = $(" This document has no chunks.", -1))
          ])),
          (a(!0), c(J, null, me(b.value, (s, p) => (a(), c("div", {
            key: s.id,
            class: de(["dr-chunk", { open: R.value[s.id] }])
          }, [
            v("button", {
              type: "button",
              class: "dr-chunk-h",
              "aria-expanded": !!R.value[s.id],
              onClick: (ue) => u(s)
            }, [
              v("span", jt, k(p + 1), 1),
              v("span", zt, "Chunk " + k(p + 1), 1),
              g(e(U), {
                class: "dr-chunk-chev",
                icon: R.value[s.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, Vt),
            G(s) ? (a(), c("p", Xt, [
              g(e(U), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              v("span", null, k(G(s)), 1)
            ])) : _("", !0),
            v("p", {
              class: de(["dr-chunk-body", { clamp: !R.value[s.id] }])
            }, k(s.content), 3)
          ], 2))), 128))
        ]))
      ], 64)),
      g(e(Ke), {
        contained: "",
        open: B.value && Y.value,
        title: L.value || "Original",
        "content-type": j.value || l.node.content_type || "",
        "source-url": W.value,
        filename: L.value,
        onClose: i[2] || (i[2] = (s) => B.value = !1)
      }, null, 8, ["open", "title", "content-type", "source-url", "filename"])
    ]));
  }
}), Wt = { class: "kb-page kd" }, At = { class: "kd-filter" }, Ht = ["aria-label"], Gt = {
  key: 0,
  class: "kd-list-skel"
}, Jt = ["disabled", "onClick"], Qt = { class: "kd-row-ic" }, Yt = { class: "kd-row-main" }, Zt = { class: "kd-row-title" }, en = ["title"], tn = { class: "kd-row-sub" }, nn = {
  key: 1,
  class: "kd-row-sub kd-row-coverage"
}, an = {
  key: 2,
  class: "kd-row-sub kd-row-coverage"
}, ln = {
  key: 1,
  class: "kd-list-empty"
}, on = {
  key: 0,
  class: "kd-pager"
}, sn = { class: "kd-pager-label" }, rn = { class: "kx-main-scroll kd-reader" }, un = /* @__PURE__ */ ke({
  __name: "KbDocument",
  setup(l) {
    const n = Pe(), y = Be(), d = w(() => n.value.config?.kb_id || ""), C = w(() => n.value.config?.route || "");
    let x = "", b = !1;
    const m = h("documents"), V = [
      { id: "documents", label: "Documents" },
      { id: "failures", label: "Indexing failures" }
    ], P = w(() => m.value === "documents" ? "Documents" : "Indexing failures"), {
      loading: B,
      notice: R,
      indexingNotice: G,
      indexingRetrying: N,
      documents: K,
      deleting: D,
      scheduleRefresh: Q,
      remove: ne,
      findDoc: j,
      page: Y,
      pageSize: W,
      total: L,
      hasPrev: A,
      hasNext: re,
      next: ce,
      prev: ae
    } = nt(() => d.value, { includeIndexing: !0, scope: () => m.value }), q = h(""), M = w(() => {
      const f = q.value.trim().toLowerCase();
      return f ? K.value.filter((r) => ie(r).toLowerCase().includes(f)) : K.value;
    }), ee = w(() => L.value === 0 ? 0 : Y.value * W.value + 1), H = w(() => Math.min((Y.value + 1) * W.value, L.value)), T = h(""), I = h(null), O = w(() => D.value[T.value] ? null : j(T.value) || (I.value?.id === T.value ? I.value : null));
    let z = 0;
    const Z = h(!1), u = h(!1), t = h(null), i = w(() => !!t.value && !!D.value[t.value.id]), s = h(""), p = h({});
    async function ue(f) {
      const r = d.value, o = f.retry_source_event_id;
      if (!(!r || !o || p.value[o])) {
        p.value[o] = !0, s.value = "";
        try {
          const { data: E } = await se.post(`/api/v1/knowledge/${encodeURIComponent(r)}/retry-source`, {
            node_id: f.id,
            failed_event_id: o
          });
          if (r !== d.value) return;
          if (!E?.success) throw new Error(E?.error || "Could not retry indexing");
          s.value = "Indexing retry requested.", Q();
        } catch (E) {
          if (r !== d.value) return;
          s.value = E?.response?.data?.error || E?.message || "Could not retry indexing";
        } finally {
          r === d.value && delete p.value[o];
        }
      }
    }
    function S(f) {
      if (D.value[f.id]) return;
      const r = T.value !== f.id;
      T.value = f.id, r && !b && (x = f.id, y("navigate", f.id));
    }
    function ve(f) {
      const r = j(f);
      r && (S(r), u.value = !1);
    }
    function he(f) {
      return et(f);
    }
    function be(f) {
      f !== m.value && (z++, u.value = !1, s.value = "", T.value = "", I.value = null, q.value = "", m.value = f === "failures" ? "failures" : "documents");
    }
    function Ee(f) {
      t.value = f;
    }
    async function De() {
      const f = t.value;
      if (!f) return;
      await ne(f) && (T.value === f.id && (T.value = ""), I.value?.id === f.id && (I.value = null), x === f.id && (z++, x = "", y("navigate", "")), t.value = null);
    }
    function ge(f) {
      f.key === "Escape" && u.value && (u.value = !1);
    }
    return Me(() => {
      window.addEventListener("keydown", ge), Oe("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), pe(() => {
      z++, window.removeEventListener("keydown", ge);
    }), te(K, (f) => {
      if (I.value && j(I.value.id) && (I.value = null), O.value) return;
      const r = f.filter((le) => !D.value[le.id]), E = r.find((le) => le.id === x) || r[0];
      if (E) {
        b = !0;
        try {
          S(E);
        } finally {
          b = !1;
        }
      } else j(T.value) || (T.value = "");
    }), te(d, () => {
      T.value = "", s.value = "", p.value = {};
    }), te([d, C], async ([f, r]) => {
      x = r;
      const o = ++z;
      if (I.value?.id !== r && (I.value = null), !f || !r || r === T.value) return;
      let E = j(r);
      if (!E)
        try {
          const { data: le } = await se.get(`/api/v1/kb10/${f}/browse?node_id=${encodeURIComponent(r)}`);
          if (o !== z || le?.node?.node_type !== "document" || le.node.parent_id) return;
          E = le.node;
        } catch {
          return;
        }
      be(E.metadata?.status === "failed" ? "failures" : "documents"), I.value = j(E.id) ? null : E, b = !0;
      try {
        S(E);
      } finally {
        b = !1;
      }
    }, { immediate: !0 }), (f, r) => (a(), c("div", Wt, [
      e(R) ? (a(), X(e(fe), {
        key: 0,
        class: "kd-notice"
      }, {
        default: F(() => [
          $(k(e(R)), 1)
        ]),
        _: 1
      })) : _("", !0),
      e(G) ? (a(), X(e(fe), {
        key: 1,
        class: "kd-notice",
        role: "status"
      }, {
        default: F(() => [
          $(k(e(G)), 1)
        ]),
        _: 1
      })) : _("", !0),
      e(G) && e(N) ? (a(), X(e(fe), {
        key: 2,
        class: "kd-notice",
        role: "status"
      }, {
        default: F(() => [...r[8] || (r[8] = [
          $("Work is delayed and will retry automatically.", -1)
        ])]),
        _: 1
      })) : _("", !0),
      s.value ? (a(), X(e(fe), {
        key: 3,
        class: "kd-notice",
        role: "status"
      }, {
        default: F(() => [
          $(k(s.value), 1)
        ]),
        _: 1
      })) : _("", !0),
      g(e(We), null, {
        rail: F(() => [
          g(e(st), {
            title: P.value,
            count: e(L)
          }, {
            actions: F(() => [
              m.value === "documents" ? (a(), X(e(oe), {
                key: 0,
                icon: "tabler:search",
                label: "Search",
                active: u.value,
                onClick: r[0] || (r[0] = (o) => u.value = !u.value)
              }, null, 8, ["active"])) : _("", !0),
              g(e(oe), {
                icon: "tabler:plus",
                label: "Add document",
                active: Z.value,
                onClick: r[1] || (r[1] = (o) => Z.value = !0)
              }, null, 8, ["active"])
            ]),
            _: 1
          }, 8, ["title", "count"]),
          g(e(Te), {
            tabs: V,
            active: m.value,
            onSelect: be
          }, null, 8, ["active"]),
          v("div", At, [
            g(e(Ge), {
              modelValue: q.value,
              "onUpdate:modelValue": r[2] || (r[2] = (o) => q.value = o),
              placeholder: m.value === "failures" ? "Filter indexing failures…" : "Filter documents…"
            }, null, 8, ["modelValue", "placeholder"])
          ]),
          v("nav", {
            class: "kd-list",
            "aria-label": P.value
          }, [
            e(B) && !e(K).length ? (a(), c("div", Gt, [
              (a(), c(J, null, me(6, (o) => v("div", {
                key: o,
                class: "kd-skel-row"
              })), 64))
            ])) : _("", !0),
            (a(!0), c(J, null, me(M.value, (o) => (a(), c("div", {
              key: o.id,
              class: de(["kd-row", { on: T.value === o.id }])
            }, [
              v("button", {
                class: "kd-row-select",
                type: "button",
                disabled: !!e(D)[o.id],
                onClick: (E) => S(o)
              }, [
                v("span", Qt, [
                  g(e(U), {
                    icon: e(Ie)(o),
                    "aria-hidden": "true"
                  }, null, 8, ["icon"])
                ]),
                v("span", Yt, [
                  v("span", Zt, k(e(ie)(o)), 1),
                  typeof o.metadata?.relative_path == "string" && o.metadata.relative_path ? (a(), c("span", {
                    key: 0,
                    class: "kd-row-sub",
                    title: o.metadata.relative_path
                  }, k(o.metadata.relative_path), 9, en)) : _("", !0),
                  v("span", tn, [
                    $(k(e(Ye)(o)), 1),
                    o.created_at ? (a(), c(J, { key: 0 }, [
                      $(" · " + k(e(Se)(o.created_at)), 1)
                    ], 64)) : _("", !0)
                  ]),
                  he(o) ? (a(), c("span", nn, k(he(o).prefixed) + "/" + k(he(o).total) + " contextual ", 1)) : (a(), c("span", an, "Context unknown"))
                ])
              ], 8, Jt),
              o.retry_source_event_id ? (a(), X(e(oe), {
                key: 0,
                icon: "tabler:refresh",
                label: `Retry indexing ${e(ie)(o)}`,
                size: "sm",
                spin: !!p.value[o.retry_source_event_id],
                disabled: !!p.value[o.retry_source_event_id] || !!e(D)[o.id],
                onClick: (E) => ue(o)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : _("", !0),
              g(e(oe), {
                class: "kd-row-del",
                icon: "tabler:trash",
                label: `Delete ${e(ie)(o)}`,
                variant: "danger",
                size: "sm",
                spin: !!e(D)[o.id],
                disabled: !!e(D)[o.id],
                onClick: (E) => Ee(o)
              }, null, 8, ["label", "spin", "disabled", "onClick"])
            ], 2))), 128)),
            !e(B) && !e(R) && !M.value.length ? (a(), c("div", ln, [
              m.value === "failures" ? (a(), c(J, { key: 0 }, [
                $(k(e(K).length ? "No indexing failures match." : "No indexing failures."), 1)
              ], 64)) : e(K).length ? (a(), c(J, { key: 1 }, [
                $("No documents match.")
              ], 64)) : e(G) ? (a(), c(J, { key: 2 }, [
                $("Documents appear here after indexing.")
              ], 64)) : (a(), c(J, { key: 3 }, [
                $("No documents yet.")
              ], 64))
            ])) : _("", !0)
          ], 8, Ht),
          e(L) > e(W) ? (a(), c("div", on, [
            g(e(oe), {
              icon: "tabler:chevron-left",
              label: "Previous page",
              size: "sm",
              disabled: !e(A),
              onClick: e(ae)
            }, null, 8, ["disabled", "onClick"]),
            v("span", sn, k(ee.value) + "–" + k(H.value) + " of " + k(e(L)), 1),
            g(e(oe), {
              icon: "tabler:chevron-right",
              label: "Next page",
              size: "sm",
              disabled: !e(re),
              onClick: e(ce)
            }, null, 8, ["disabled", "onClick"])
          ])) : _("", !0)
        ]),
        default: F(() => [
          v("div", rn, [
            u.value ? (a(), X(e(Ae), {
              key: 0,
              "kb-id": d.value,
              layout: "panel",
              ask: "",
              onOpen: r[3] || (r[3] = (o) => o.parent_id && ve(o.parent_id)),
              onClose: r[4] || (r[4] = (o) => u.value = !1)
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
      g(e(Je), {
        open: Z.value,
        title: "Add to library",
        icon: "tabler:plus",
        onClose: r[6] || (r[6] = (o) => Z.value = !1)
      }, {
        default: F(() => [
          g(Qe, {
            "kb-id": d.value,
            noun: "document",
            onChanged: r[5] || (r[5] = (o) => {
              o && (Z.value = !1), e(Q)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      g(e(kt), {
        open: !!t.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: t.value ? e(ie)(t.value) : "",
        "confirm-label": "Delete",
        busy: i.value,
        onCancel: r[7] || (r[7] = (o) => t.value = null),
        onConfirm: De
      }, {
        default: F(() => [
          r[9] || (r[9] = $(" Remove ", -1)),
          v("strong", null, k(t.value ? e(ie)(t.value) : ""), 1),
          r[10] || (r[10] = $(" from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])
    ]));
  }
}), kn = {
  rootComponent: un
};
export {
  kn as mountConfig
};
