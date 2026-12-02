import { _ as ue, u as xe, a as ye, d as we, W as _e, c as $e } from "./styles-CpBFKx7r.js";
import { ref as g, computed as w, onBeforeUnmount as se, watch as H, defineComponent as de, openBlock as d, createElementBlock as p, createElementVNode as u, createTextVNode as S, toDisplayString as b, createCommentVNode as E, renderSlot as ge, createBlock as Y, Transition as Ce, withCtx as G, withModifiers as Ee, normalizeClass as ae, createVNode as m, unref as a, nextTick as pe, Fragment as J, renderList as le, onMounted as Se } from "vue";
import { Icon as z } from "@iconify/vue";
import { api as oe, host as ce, loadByTagName as De, define as Te } from "@wippy-fe/proxy";
import { c as Me, E as fe, i as ve, s as Ne, a as me, _ as te, u as Ie, b as Le, n as ne, d as ze, e as Oe, f as Pe, g as Be, h as Re, j as je, k as Ve, l as Ke, m as Ue, o as Xe, p as qe, q as Ae } from "./package-C_BpCnAM.js";
const he = {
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
function Fe(r) {
  const o = r.content_type || "";
  if (he[o]) return he[o];
  const v = r.metadata || {}, l = String(v.filename || v.source_url || v.title || ""), x = l.lastIndexOf(".");
  if (x > 0 && x < l.length - 1) {
    const f = l.slice(x + 1).split(/[?#]/)[0];
    if (f.length <= 5) return f.toUpperCase();
  }
  return v.source_url ? "URL" : o.startsWith("image/") ? "IMG" : "DOC";
}
function be(r) {
  const o = r.content_type || "";
  return (r.metadata || {}).source_url ? "tabler:world" : o === "application/pdf" ? "tabler:file-type-pdf" : o === "text/markdown" ? "tabler:markdown" : o === "text/csv" || o.includes("spreadsheet") || o.includes("excel") ? "tabler:table" : o === "application/json" ? "tabler:json" : o.includes("word") || o.includes("document") ? "tabler:file-text" : o.includes("presentation") || o.includes("powerpoint") ? "tabler:presentation" : o === "text/html" ? "tabler:file-code" : o.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function ke(r) {
  if (!r) return "";
  const o = new Date(r), v = o.getTime();
  if (Number.isNaN(v)) return "";
  const l = Date.now() - v, x = Math.round(l / 1e3);
  if (x < 45) return "just now";
  const f = Math.round(x / 60);
  if (f < 60) return `${f}m ago`;
  const k = Math.round(f / 60);
  if (k < 24) return `${k}h ago`;
  const _ = Math.round(k / 24);
  return _ < 7 ? `${_}d ago` : o.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function Ge(r) {
  if (!r) return "";
  const o = new Date(r);
  return Number.isNaN(o.getTime()) ? "" : o.toLocaleString(void 0, {
    year: "numeric",
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit"
  });
}
function He(r) {
  const o = r.metadata || {}, v = o.contextual_prefix_chunks, l = o.contextual_prefix_total_chunks;
  return !Number.isInteger(v) || !Number.isInteger(l) || v < 0 || l < 0 || v > l ? null : { prefixed: v, total: l };
}
function We(r, o = {}) {
  const v = g(!1), l = g(""), x = g([]), f = g(0), k = g(50), _ = g(0), T = w(() => Math.max(1, Math.ceil(_.value / k.value))), I = w(() => f.value > 0), O = w(() => f.value < T.value - 1), $ = g({}), D = g({}), P = 2e4, N = /* @__PURE__ */ new Map();
  function j(e) {
    const i = { ...$.value };
    delete i[e], $.value = i;
    const c = { ...D.value };
    delete c[e], D.value = c;
    const n = N.get(e);
    n && (clearTimeout(n), N.delete(e));
  }
  const Z = /* @__PURE__ */ new Set(["concept", "edge", "chunk", "summary"]);
  function K(e) {
    return Date.parse(e.updated_at || e.created_at || "") || 0;
  }
  function re(e) {
    const i = /* @__PURE__ */ new Map(), c = [];
    for (const n of e) {
      const t = Me(n);
      if (!t) {
        c.push(n);
        continue;
      }
      const s = i.get(t);
      if (s === void 0) {
        i.set(t, c.length), c.push(n);
        continue;
      }
      K(n) >= K(c[s]) && (c[s] = n);
    }
    return c;
  }
  const U = w(() => re(x.value.filter((e) => !Z.has(e.node_type || ""))));
  function B(e) {
    return U.value.find((i) => i.id === e);
  }
  let R = 0;
  async function X() {
    const e = r();
    if (!e) return;
    const i = ++R;
    v.value = !0, l.value = "";
    try {
      const c = f.value * k.value, { data: n } = await oe.get(`/api/v1/kb10/${e}/browse?limit=${k.value}&offset=${c}`);
      if (i !== R || r() !== e) return;
      if (!n?.success) {
        l.value = n?.error && ve(n.error) ? fe : n?.error || "";
        return;
      }
      x.value = n.nodes || [], _.value = Number(n.total) || 0;
    } catch (c) {
      if (i !== R) return;
      const n = c?.response?.data?.error || c?.message || "could not load contents";
      l.value = ve(n) ? fe : n, ce.handleError(c?.response?.status === 401 ? "auth-expired" : "other", c);
    } finally {
      i === R && (v.value = !1);
    }
  }
  function q(e) {
    const i = Math.max(0, Math.min(e, T.value - 1));
    i !== f.value && (f.value = i, X());
  }
  function y() {
    O.value && q(f.value + 1);
  }
  function V() {
    I.value && q(f.value - 1);
  }
  async function A(e) {
    const i = r();
    if (!i || $.value[e.id]) return !1;
    const c = me(e);
    if (!c)
      return l.value = "This document has no durable source identity and cannot be deleted here.", !1;
    $.value = { ...$.value, [e.id]: !0 }, D.value = { ...D.value, [e.id]: String(c.external_id || "") };
    let n = !1;
    try {
      const { data: t } = await oe.delete(`/api/v1/knowledge/${i}/content`, { data: c });
      t?.success ? (n = !0, l.value = "Delete queued. The row clears once indexing catches up.") : l.value = t?.error || "could not queue delete";
    } catch (t) {
      l.value = t?.response?.data?.error || t?.message || "could not queue delete", ce.handleError(t?.response?.status === 401 ? "auth-expired" : "other", t);
    } finally {
      if (!n)
        j(e.id);
      else {
        const t = e.id;
        N.set(t, setTimeout(() => {
          $.value[t] && (j(t), l.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, P));
      }
    }
    return n;
  }
  function W(e) {
    return String(me(e)?.external_id || "");
  }
  function F() {
    if (Object.keys(D.value).length === 0) return;
    const e = new Set(U.value.map(W).filter(Boolean)), i = { ...$.value }, c = { ...D.value };
    let n = !1;
    for (const [t, s] of Object.entries(D.value))
      if (s && !e.has(s)) {
        delete i[t], delete c[t];
        const ee = N.get(t);
        ee && (clearTimeout(ee), N.delete(t)), n = !0;
      }
    n && ($.value = i, D.value = c, Object.keys(i).length || (l.value = ""), o.onChanged?.());
  }
  let M = !1, C = !1;
  async function ie() {
    if (M) {
      C = !0;
      return;
    }
    M = !0;
    try {
      do
        C = !1, await X(), F();
      while (C);
    } finally {
      M = !1;
    }
  }
  let L = null, Q = 0;
  function h(e) {
    const i = ++Q;
    if (L && (L(), L = null), !e) return;
    const c = Ne(e, () => {
      ie();
    });
    if (i !== Q) {
      c && c();
      return;
    }
    L = c;
  }
  return se(() => {
    Q++, R++, L && L(), N.forEach((e) => clearTimeout(e)), N.clear();
  }), H(r, (e) => {
    f.value = 0, _.value = 0, X(), h(e);
  }, { immediate: !0 }), {
    loading: v,
    notice: l,
    nodes: x,
    documents: U,
    deleting: $,
    load: X,
    reload: X,
    remove: A,
    findDoc: B,
    page: f,
    pageSize: k,
    total: _,
    pageCount: T,
    hasPrev: I,
    hasNext: O,
    next: y,
    prev: V,
    goToPage: q
  };
}
const Je = { class: "kc-railhead" }, Qe = { class: "kc-railhead-title" }, Ye = { key: 0 }, Ze = { class: "kc-railhead-acts" }, et = /* @__PURE__ */ de({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(r) {
    return (o, v) => (d(), p("div", Je, [
      u("span", Qe, [
        S(b(r.title), 1),
        r.count !== void 0 ? (d(), p("b", Ye, b(r.count), 1)) : E("", !0)
      ]),
      u("div", Ze, [
        ge(o.$slots, "actions")
      ])
    ]));
  }
}), tt = ["aria-label"], nt = { class: "kc-modal-h" }, at = { class: "kc-modal-h-ico" }, ot = { class: "kc-modal-h-text" }, rt = { class: "kc-modal-h-title" }, it = {
  key: 0,
  class: "kc-modal-h-sub"
}, lt = { class: "kc-modal-body" }, st = { class: "kc-modal-foot" }, dt = /* @__PURE__ */ de({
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
  setup(r, { emit: o }) {
    const v = r, l = o;
    function x(f) {
      f.key === "Escape" && !v.busy && l("cancel");
    }
    return H(() => v.open, (f) => {
      f ? window.addEventListener("keydown", x) : window.removeEventListener("keydown", x);
    }), se(() => window.removeEventListener("keydown", x)), (f, k) => (d(), Y(Ce, { name: "kc-modal" }, {
      default: G(() => [
        r.open ? (d(), p("div", {
          key: 0,
          class: "kc-modal-mask",
          onClick: k[3] || (k[3] = Ee((_) => !r.busy && l("cancel"), ["self"]))
        }, [
          u("div", {
            class: ae(["kc-modal", { danger: r.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": r.title
          }, [
            u("div", nt, [
              u("span", at, [
                m(a(z), {
                  icon: r.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              u("span", ot, [
                u("span", rt, b(r.title), 1),
                r.subtitle ? (d(), p("span", it, b(r.subtitle), 1)) : E("", !0)
              ]),
              m(te, {
                icon: "tabler:x",
                label: "Close",
                disabled: r.busy,
                onClick: k[0] || (k[0] = (_) => l("cancel"))
              }, null, 8, ["disabled"])
            ]),
            u("div", lt, [
              ge(f.$slots, "default")
            ]),
            u("div", st, [
              m(ue, {
                variant: "ghost",
                disabled: r.busy,
                onClick: k[1] || (k[1] = (_) => l("cancel"))
              }, {
                default: G(() => [
                  S(b(r.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              m(ue, {
                variant: r.danger ? "danger" : "primary",
                loading: r.busy,
                disabled: r.busy,
                onClick: k[2] || (k[2] = (_) => l("confirm"))
              }, {
                default: G(() => [
                  S(b(r.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, tt)
        ])) : E("", !0)
      ]),
      _: 3
    }));
  }
}), ct = { class: "dr" }, ut = { class: "dr-head" }, pt = { class: "dr-badge" }, ft = { class: "dr-head-body" }, vt = { class: "dr-head-top" }, mt = { class: "dr-title" }, ht = { class: "dr-facts" }, gt = {
  key: 0,
  class: "dr-fact"
}, bt = {
  key: 1,
  class: "dr-fact"
}, kt = ["title"], xt = ["href"], yt = {
  key: 0,
  class: "dr-skel"
}, wt = {
  key: 1,
  class: "dr-state err"
}, _t = {
  key: 0,
  class: "dr-doc"
}, $t = { class: "dr-doc-main" }, Ct = ["content-type", "source", "filename"], Et = {
  key: 0,
  class: "dr-clamp-fade",
  "aria-hidden": "true"
}, St = ["aria-expanded"], Dt = {
  key: 3,
  class: "dr-state"
}, Tt = {
  key: 1,
  class: "dr-chunks"
}, Mt = {
  key: 0,
  class: "dr-state"
}, Nt = ["aria-expanded", "onClick"], It = { class: "dr-chunk-n" }, Lt = { class: "dr-chunk-label" }, zt = {
  key: 0,
  class: "dr-chunk-cx"
}, Ot = 720, Pt = /* @__PURE__ */ de({
  __name: "DocReader",
  props: {
    kbId: {},
    node: {}
  },
  setup(r) {
    const o = r, v = g(!1), l = g(""), x = g(""), f = g(""), k = g([]), _ = g(0), T = g(""), I = g("read"), O = g(!1), $ = g({});
    function D(h) {
      return String((h.metadata || {}).contextual_prefix || "");
    }
    const P = w(() => o.node.metadata || {}), N = w(() => P.value.source_url), j = w(() => f.value || o.node.content_type || "text/markdown"), Z = w(() => String(P.value.original_mime_type || P.value.source_mime || "")), K = w(() => Ie(P.value) ? Le(Z.value || o.node.content_type || "") : !1), re = w(() => `/api/v1/kb10/${o.kbId}/nodes/${o.node.id}/source`), U = w(() => String(P.value.filename || P.value.original_filename || "")), B = w(() => x.value ? x.value : k.value.map((h) => h.content).filter(Boolean).join(`

`)), R = w(() => {
      const h = B.value.trim();
      return h ? h.split(/\s+/).length : 0;
    });
    function X() {
      K.value && (O.value = !O.value);
    }
    const q = g(null), y = g(!1), V = g(!1);
    function A() {
      const h = q.value;
      if (!h) {
        V.value = !1;
        return;
      }
      V.value = h.scrollHeight - Ot > 24;
    }
    let W = null;
    function F() {
      W?.disconnect();
      const h = q.value;
      h && (W = new ResizeObserver(() => A()), W.observe(h), pe(A));
    }
    const M = w(() => V.value && !y.value);
    let C = 0;
    async function ie() {
      if (!o.kbId || !o.node?.id) return;
      const h = ++C;
      v.value = !0, l.value = "", x.value = "", f.value = "", k.value = [], _.value = 0, T.value = "", I.value = "read", $.value = {}, y.value = !1, V.value = !1;
      try {
        const [{ data: e }, { data: i }, { data: c }] = await Promise.all([
          oe.get(`/api/v1/kb10/${o.kbId}/browse?node_id=${o.node.id}`),
          oe.get(`/api/v1/kb10/${o.kbId}/browse?parent_id=${o.node.id}&node_type=chunk&include_content=true&limit=200`),
          oe.get(`/api/v1/kb10/${o.kbId}/browse?parent_id=${o.node.id}&node_type=summary&include_content=true&limit=1`)
        ]);
        if (h !== C) return;
        if (e?.success && e.node && (x.value = String(e.node.content || ""), f.value = String(e.node.content_type || "")), i?.success) {
          if (!Number.isInteger(i.total) || i.total < 0) throw new Error("Invalid chunk total");
          _.value = i.total;
          const n = i.nodes;
          if (k.value = n.filter((t) => t.node_type === "chunk").sort((t, s) => Number((t.metadata || {}).index ?? (t.metadata || {}).chunk_index ?? 0) - Number((s.metadata || {}).index ?? (s.metadata || {}).chunk_index ?? 0)), !c?.success) throw new Error(c?.error || "could not load summary");
          T.value = c.nodes[0]?.content || "", x.value || (x.value = T.value || o.node.content || "");
        }
        !e?.success && !i?.success && (l.value = e?.error || i?.error || "could not load document");
      } catch (e) {
        if (h !== C) return;
        l.value = e?.response?.data?.error || e?.message || "could not load document", ce.handleError(e?.response?.status === 401 ? "auth-expired" : "other", e);
      } finally {
        h === C && (v.value = !1);
      }
    }
    const L = w(() => [
      { id: "read", label: "Read", icon: "tabler:book-2" },
      { id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: _.value || void 0 }
    ]);
    function Q(h) {
      $.value = { ...$.value, [h.id]: !$.value[h.id] };
    }
    return H([B, I, v], () => {
      I.value === "read" && !v.value && pe(F);
    }), H(K, (h) => {
      h || (O.value = !1);
    }), H(() => o.node?.id, () => ie(), { immediate: !0 }), se(() => {
      W?.disconnect();
    }), (h, e) => (d(), p("div", ct, [
      u("header", ut, [
        u("span", pt, [
          m(a(z), {
            icon: a(be)(r.node),
            "aria-hidden": "true"
          }, null, 8, ["icon"])
        ]),
        u("div", ft, [
          u("div", vt, [
            u("h2", mt, b(a(ne)(r.node)), 1),
            K.value ? (d(), Y(a(ze), {
              key: 0,
              class: ae(["dr-orig-btn", { on: O.value }]),
              label: O.value ? "Hide original" : "View original",
              onOpen: X
            }, null, 8, ["class", "label"])) : E("", !0)
          ]),
          u("div", ht, [
            _.value ? (d(), p("span", gt, [
              m(a(z), { icon: "tabler:layout-grid" }),
              S(b(_.value.toLocaleString()) + " chunks", 1)
            ])) : E("", !0),
            R.value ? (d(), p("span", bt, [
              m(a(z), { icon: "tabler:align-left" }),
              S(b(R.value.toLocaleString()) + " words", 1)
            ])) : E("", !0),
            r.node.created_at ? (d(), p("span", {
              key: 2,
              class: "dr-fact",
              title: a(Ge)(r.node.created_at)
            }, [
              m(a(z), { icon: "tabler:clock" }),
              S(b(a(ke)(r.node.created_at)), 1)
            ], 8, kt)) : E("", !0),
            N.value ? (d(), p("a", {
              key: 3,
              class: "dr-fact link",
              href: N.value,
              target: "_blank",
              rel: "noopener"
            }, [
              m(a(z), { icon: "tabler:external-link" }),
              e[3] || (e[3] = S("Source", -1))
            ], 8, xt)) : E("", !0)
          ])
        ])
      ]),
      m(a(Oe), {
        tabs: L.value,
        active: I.value,
        onSelect: e[0] || (e[0] = (i) => I.value = i)
      }, null, 8, ["tabs", "active"]),
      v.value ? (d(), p("div", yt, [
        (d(), p(J, null, le(6, (i) => u("div", {
          key: i,
          class: "dr-skel-line"
        })), 64))
      ])) : l.value ? (d(), p("div", wt, [
        m(a(z), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        S(" " + b(l.value), 1)
      ])) : (d(), p(J, { key: 2 }, [
        I.value === "read" ? (d(), p("div", _t, [
          u("div", $t, [
            T.value ? (d(), Y(a(Pe), {
              key: 0,
              text: T.value
            }, null, 8, ["text"])) : E("", !0),
            B.value ? (d(), p("div", {
              key: 1,
              class: ae(["dr-clamp", { clamped: M.value }])
            }, [
              u("div", {
                ref_key: "bodyRef",
                ref: q,
                class: "dr-clamp-inner"
              }, [
                u("wc-resource-view", {
                  class: "dr-rv",
                  "content-type": j.value,
                  source: B.value,
                  filename: U.value
                }, null, 8, Ct)
              ], 512),
              M.value ? (d(), p("div", Et)) : E("", !0)
            ], 2)) : E("", !0),
            V.value ? (d(), p("button", {
              key: 2,
              type: "button",
              class: "dr-more",
              "aria-expanded": y.value,
              onClick: e[1] || (e[1] = (i) => y.value = !y.value)
            }, [
              m(a(z), {
                icon: y.value ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              S(" " + b(y.value ? "Show less" : "Show more"), 1)
            ], 8, St)) : E("", !0),
            B.value ? E("", !0) : (d(), p("div", Dt, [
              m(a(z), {
                icon: "tabler:file-off",
                "aria-hidden": "true"
              }),
              e[4] || (e[4] = S(" No readable content was indexed for this document.", -1))
            ]))
          ])
        ])) : (d(), p("div", Tt, [
          k.value.length ? E("", !0) : (d(), p("div", Mt, [
            m(a(z), {
              icon: "tabler:layout-grid",
              "aria-hidden": "true"
            }),
            e[5] || (e[5] = S(" This document has no chunks.", -1))
          ])),
          (d(!0), p(J, null, le(k.value, (i, c) => (d(), p("div", {
            key: i.id,
            class: ae(["dr-chunk", { open: $.value[i.id] }])
          }, [
            u("button", {
              type: "button",
              class: "dr-chunk-h",
              "aria-expanded": !!$.value[i.id],
              onClick: (n) => Q(i)
            }, [
              u("span", It, b(c + 1), 1),
              u("span", Lt, "Chunk " + b(c + 1), 1),
              m(a(z), {
                class: "dr-chunk-chev",
                icon: $.value[i.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, Nt),
            D(i) ? (d(), p("p", zt, [
              m(a(z), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              u("span", null, b(D(i)), 1)
            ])) : E("", !0),
            u("p", {
              class: ae(["dr-chunk-body", { clamp: !$.value[i.id] }])
            }, b(i.content), 3)
          ], 2))), 128))
        ]))
      ], 64)),
      m(a(Be), {
        contained: "",
        open: O.value && K.value,
        title: U.value || "Original",
        "content-type": Z.value || r.node.content_type || "",
        "source-url": re.value,
        filename: U.value,
        onClose: e[2] || (e[2] = (i) => O.value = !1)
      }, null, 8, ["open", "title", "content-type", "source-url", "filename"])
    ]));
  }
}), Bt = { class: "kb-page kd" }, Rt = { class: "kd-filter" }, jt = {
  class: "kd-list",
  "aria-label": "Documents"
}, Vt = {
  key: 0,
  class: "kd-list-skel"
}, Kt = ["onClick"], Ut = { class: "kd-row-ic" }, Xt = { class: "kd-row-main" }, qt = { class: "kd-row-title" }, At = { class: "kd-row-sub" }, Ft = {
  key: 1,
  class: "kd-list-empty"
}, Gt = {
  key: 0,
  class: "kd-pager"
}, Ht = { class: "kd-pager-label" }, Wt = { class: "kc-main-scroll kd-reader" }, Jt = /* @__PURE__ */ de({
  __name: "KbDocument",
  setup(r) {
    const o = xe(), v = ye(), l = w(() => o.value.config?.kb_id || ""), x = w(() => o.value.config?.route || "");
    let f = !1;
    const {
      loading: k,
      notice: _,
      documents: T,
      deleting: I,
      reload: O,
      remove: $,
      findDoc: D,
      page: P,
      pageSize: N,
      total: j,
      hasPrev: Z,
      hasNext: K,
      next: re,
      prev: U
    } = We(() => l.value), B = g(""), R = w(() => {
      const n = B.value.trim().toLowerCase();
      return n ? T.value.filter((t) => ne(t).toLowerCase().includes(n)) : T.value;
    }), X = w(() => j.value === 0 ? 0 : P.value * N.value + 1), q = w(() => Math.min((P.value + 1) * N.value, j.value)), y = g(""), V = w(() => D(y.value) || null), A = g(!1);
    async function W() {
      if (!l.value) {
        A.value = !1;
        return;
      }
      try {
        const { data: n } = await oe.get(`/api/v1/knowledge/${l.value}`), t = n?.config || {};
        A.value = we(t);
      } catch {
        A.value = !1;
      }
    }
    H(l, W, { immediate: !0 });
    const F = g(!1), M = g(!1), C = g(null), ie = w(() => !!C.value && !!I.value[C.value.id]);
    function L(n) {
      const t = y.value !== n.id;
      y.value = n.id, t && !f && v("navigate", n.id);
    }
    function Q(n) {
      const t = D(n);
      t && (L(t), M.value = !1);
    }
    function h(n) {
      return He(n);
    }
    function e(n) {
      C.value = n;
    }
    async function i() {
      const n = C.value;
      if (!n) return;
      await $(n) && (y.value === n.id && (y.value = ""), C.value = null);
    }
    function c(n) {
      n.key === "Escape" && M.value && (M.value = !1);
    }
    return Se(() => {
      window.addEventListener("keydown", c), De("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), se(() => window.removeEventListener("keydown", c)), H(T, (n) => {
      if (!n.length) {
        y.value && !D(y.value) && (y.value = "");
        return;
      }
      if (y.value && D(y.value)) return;
      const s = (x.value ? n.find((ee) => ee.id === x.value) : null) || n[0];
      if (s) {
        f = !0;
        try {
          L(s);
        } finally {
          f = !1;
        }
      }
    }), H(l, () => {
      y.value = "";
    }), H(x, (n) => {
      if (!n || n === y.value) return;
      const t = D(n);
      if (t) {
        f = !0;
        try {
          L(t);
        } finally {
          f = !1;
        }
      }
    }), (n, t) => (d(), p("div", Bt, [
      a(_) ? (d(), Y(a(Re), {
        key: 0,
        class: "kd-notice"
      }, {
        default: G(() => [
          S(b(a(_)), 1)
        ]),
        _: 1
      })) : E("", !0),
      m(a(je), null, {
        rail: G(() => [
          m(a(et), {
            title: "Documents",
            count: a(j)
          }, {
            actions: G(() => [
              m(a(te), {
                icon: "tabler:search",
                label: "Search",
                active: M.value,
                onClick: t[0] || (t[0] = (s) => M.value = !M.value)
              }, null, 8, ["active"]),
              m(a(te), {
                icon: "tabler:plus",
                label: "Add document",
                active: F.value,
                onClick: t[1] || (t[1] = (s) => F.value = !0)
              }, null, 8, ["active"])
            ]),
            _: 1
          }, 8, ["count"]),
          u("div", Rt, [
            m(a(Ue), {
              modelValue: B.value,
              "onUpdate:modelValue": t[2] || (t[2] = (s) => B.value = s),
              placeholder: "Filter documents…"
            }, null, 8, ["modelValue"])
          ]),
          u("nav", jt, [
            a(k) && !a(T).length ? (d(), p("div", Vt, [
              (d(), p(J, null, le(6, (s) => u("div", {
                key: s,
                class: "kd-skel-row"
              })), 64))
            ])) : E("", !0),
            (d(!0), p(J, null, le(R.value, (s) => (d(), p("button", {
              key: s.id,
              class: ae(["kd-row", { on: y.value === s.id }]),
              onClick: (ee) => L(s)
            }, [
              u("span", Ut, [
                m(a(z), {
                  icon: a(be)(s),
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              u("span", Xt, [
                u("span", qt, b(a(ne)(s)), 1),
                u("span", At, [
                  S(b(a(Fe)(s)), 1),
                  s.created_at ? (d(), p(J, { key: 0 }, [
                    S(" · " + b(a(ke)(s.created_at)), 1)
                  ], 64)) : E("", !0),
                  h(s) ? (d(), p(J, { key: 1 }, [
                    S(" · " + b(h(s).prefixed) + "/" + b(h(s).total) + " contextual", 1)
                  ], 64)) : (d(), p(J, { key: 2 }, [
                    S(" · Context unknown")
                  ], 64))
                ])
              ]),
              m(a(te), {
                class: "kd-row-del",
                icon: "tabler:trash",
                label: `Delete ${a(ne)(s)}`,
                variant: "danger",
                size: "sm",
                spin: !!a(I)[s.id],
                disabled: !!a(I)[s.id],
                onClick: (ee) => e(s)
              }, null, 8, ["label", "spin", "disabled", "onClick"])
            ], 10, Kt))), 128)),
            !a(k) && !R.value.length ? (d(), p("div", Ft, b(a(T).length ? "No documents match." : "No documents yet — add one with +."), 1)) : E("", !0)
          ]),
          a(j) > a(N) ? (d(), p("div", Gt, [
            m(a(te), {
              icon: "tabler:chevron-left",
              label: "Previous page",
              size: "sm",
              disabled: !a(Z),
              onClick: a(U)
            }, null, 8, ["disabled", "onClick"]),
            u("span", Ht, b(X.value) + "–" + b(q.value) + " of " + b(a(j)), 1),
            m(a(te), {
              icon: "tabler:chevron-right",
              label: "Next page",
              size: "sm",
              disabled: !a(K),
              onClick: a(re)
            }, null, 8, ["disabled", "onClick"])
          ])) : E("", !0)
        ]),
        default: G(() => [
          u("div", Wt, [
            M.value ? (d(), Y(a(Ve), {
              key: 0,
              "kb-id": l.value,
              layout: "panel",
              ask: A.value,
              onOpen: t[3] || (t[3] = (s) => s.parent_id && Q(s.parent_id)),
              onClose: t[4] || (t[4] = (s) => M.value = !1)
            }, null, 8, ["kb-id", "ask"])) : V.value ? (d(), Y(Pt, {
              key: 1,
              "kb-id": l.value,
              node: V.value
            }, null, 8, ["kb-id", "node"])) : (d(), Y(Ke, {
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
      m(a(Xe), {
        open: F.value,
        title: "Add to library",
        icon: "tabler:plus",
        onClose: t[6] || (t[6] = (s) => F.value = !1)
      }, {
        default: G(() => [
          m(qe, {
            "kb-id": l.value,
            noun: "document",
            onChanged: t[5] || (t[5] = (s) => {
              F.value = !1, a(O)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      m(a(dt), {
        open: !!C.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: C.value ? a(ne)(C.value) : "",
        "confirm-label": "Delete",
        busy: ie.value,
        onCancel: t[7] || (t[7] = (s) => C.value = null),
        onConfirm: i
      }, {
        default: G(() => [
          t[8] || (t[8] = S(" Remove ", -1)),
          u("strong", null, b(C.value ? a(ne)(C.value) : ""), 1),
          t[9] || (t[9] = S(" from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])
    ]));
  }
}), Qt = ".kx-doc{--doc-radius: 14px;gap:18px;padding:6px 20px 20px}.dr{display:flex;flex-direction:column;gap:18px}.dr-head{display:flex;align-items:flex-start;gap:16px}.dr-badge{width:52px;height:60px;flex-shrink:0;border-radius:11px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:5px;background:var(--kb-primary-soft);color:var(--kb-primary);border:1px solid color-mix(in srgb,var(--p-primary-color) 22%,transparent)}.dr-badge svg{width:24px;height:24px}.dr-badge .dr-badge-t{background:transparent;border-color:transparent;padding:0;color:inherit}.dr-head-body{flex:1;min-width:0;display:flex;flex-direction:column;gap:10px}.dr-head-top{display:flex;align-items:flex-start;gap:14px}.dr-title{margin:0;flex:1;min-width:0;font-size:21px;font-weight:700;line-height:1.25;color:var(--kb-text);letter-spacing:-.01em}.dr-orig-btn{flex:none}.dr-orig-btn.on{border-color:var(--kb-primary);color:var(--kb-primary);background:var(--kb-primary-soft)}.dr-facts{display:flex;align-items:center;gap:14px;flex-wrap:wrap}.dr-fact{display:inline-flex;align-items:center;gap:5px;font-size:12px;color:var(--kb-muted);text-decoration:none}button.dr-fact{appearance:none;background:none;border:0;margin:0;padding:0;font-family:inherit;line-height:inherit;cursor:pointer}.dr-fact svg{width:14px;height:14px}.dr-fact.link{color:var(--kb-primary);font-weight:600}.dr-fact.link:hover{text-decoration:underline}.dr-chip{font-family:JetBrains Mono,SF Mono,Menlo,monospace;font-size:9px;font-weight:600;padding:2px 6px;border-radius:6px;background:var(--kb-surface-2);color:var(--kb-muted);border:1px solid var(--kb-border)}.dr-paper{max-width:720px;background:var(--kb-surface);border:1px solid var(--kb-border);border-radius:var(--doc-radius);padding:28px 32px}.dr-prose{margin:0;font-size:14.5px;line-height:1.75;color:var(--kb-text);white-space:pre-wrap}.dr-state{display:flex;align-items:center;gap:8px;padding:28px 8px;color:var(--kb-faint);font-size:13px;font-style:italic}.dr-state svg{width:16px;height:16px}.dr-state.err{color:var(--kb-danger);font-style:normal}.dr-skel{display:flex;flex-direction:column;gap:12px;max-width:720px}.dr-skel-line{height:14px;border-radius:6px;background:var(--kb-surface-2);position:relative;overflow:hidden}.dr-skel-line:nth-child(2n){width:92%}.dr-skel-line:nth-child(3n){width:78%}.dr-chunks{display:flex;flex-direction:column;gap:10px;max-width:760px}.dr-cx-note{display:flex;align-items:flex-start;gap:8px;padding:9px 12px;border-radius:10px;font-size:12px;line-height:1.45;background:var(--kb-primary-soft);color:var(--kb-primary);border:1px solid color-mix(in srgb,var(--p-primary-color) 26%,transparent)}.dr-cx-note svg{width:15px;height:15px;flex:none;margin-top:1px}.dr-chunk-cx{display:flex;align-items:flex-start;gap:7px;margin:9px 0 0;padding:8px 10px;border-radius:8px;font-size:11.5px;line-height:1.5;font-style:italic;background:color-mix(in srgb,var(--p-primary-color) 6%,transparent);color:var(--kb-muted)}.dr-chunk-cx svg{width:13px;height:13px;flex:none;margin-top:2px;color:var(--kb-primary)}.dr-chunk{cursor:pointer;background:var(--kb-surface);border:1px solid var(--kb-border);border-radius:14px;padding:14px 16px;transition:border-color .14s,box-shadow .14s}.dr-chunk:hover{border-color:var(--kb-border-strong)}.dr-chunk.open{box-shadow:0 2px 10px color-mix(in srgb,var(--p-text-color) 7%,transparent)}.dr-chunk-h{width:100%;border:0;padding:0;background:transparent;color:inherit;font:inherit;text-align:left;cursor:pointer;display:flex;align-items:center;gap:10px}.dr-chunk-n{width:24px;height:24px;flex-shrink:0;border-radius:6px;display:grid;place-items:center;font-size:11px;font-weight:800;font-variant-numeric:tabular-nums;background:var(--kb-primary-soft);color:var(--kb-primary)}.dr-chunk-label{font-size:12px;font-weight:700;letter-spacing:.03em;text-transform:uppercase;color:var(--kb-muted)}.dr-chunk-chev{width:16px;height:16px;margin-left:auto;color:var(--kb-faint)}.dr-chunk-body{margin:10px 0 0;font-size:12.5px;line-height:1.65;color:var(--kb-muted);white-space:pre-wrap}.dr-chunk-body.clamp{display:-webkit-box;-webkit-line-clamp:3;-webkit-box-orient:vertical;overflow:hidden}:host{display:block;height:100%;min-height:0}.kd{height:100%;min-height:calc(100vh - 96px);display:flex;flex-direction:column;gap:0;padding:0}.kd-notice{margin:12px 16px 0}.kd-filter{padding:10px}.kd-list{flex:1;min-height:0;overflow-y:auto;padding:4px 8px 12px}.kd-row{position:relative;display:flex;align-items:center;gap:9px;width:100%;text-align:left;padding:7px 8px;border-radius:8px;cursor:pointer;border:none;background:transparent;font:inherit;transition:background .12s}.kd-row:hover{background:var(--kb-surface-2)}.kd-row.on{background:var(--wk-trail, color-mix(in srgb, var(--p-primary-color) 9%, transparent));box-shadow:inset 2px 0 0 var(--kb-primary)}.kd-row.on .kd-row-title{color:var(--kb-primary);font-weight:700}.kd-row-ic{width:28px;height:28px;flex:none;border-radius:8px;display:grid;place-items:center;background:color-mix(in srgb,var(--p-primary-color) 11%,transparent);color:var(--kb-primary)}.kd-row-ic svg{width:16px;height:16px}.kd-row-main{display:flex;flex-direction:column;gap:1px;min-width:0;flex:1}.kd-row-title{font-size:12.8px;font-weight:600;color:var(--kb-text);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.kd-row-sub{font-size:10.5px;color:var(--kb-faint);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.kd-row-del{flex:none;opacity:0;transition:opacity .12s}.kd-row:hover .kd-row-del,.kd-row-del:disabled{opacity:1}.kd-pager{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:8px 10px;border-top:1px solid var(--kb-border, var(--kb-surface-2))}.kd-pager-label{font-size:11.5px;color:var(--kb-faint);white-space:nowrap}.kd-list-empty{padding:24px 12px;text-align:center;font-size:12.5px;color:var(--kb-faint)}.kd-list-skel{display:flex;flex-direction:column;gap:6px;padding:6px}.kd-skel-row{height:42px;border-radius:8px;background:var(--kb-surface-2);animation:kd-pulse 1.3s ease-in-out infinite}@keyframes kd-pulse{0%,to{opacity:.5}50%{opacity:1}}.kd-reader{display:flex;flex-direction:column;min-height:0}.kd-empty{margin:auto 0}.dr{max-width:1100px}.dr-doc{margin-top:18px;display:flex;flex-direction:column;gap:14px}.dr-rv{display:block}.dr-clamp{position:relative}.dr-clamp.clamped{max-height:720px;overflow:hidden}.dr-clamp-fade{position:absolute;left:0;right:0;bottom:0;height:96px;pointer-events:none;background:linear-gradient(to bottom,transparent,var(--kb-bg) 92%)}.dr-more{align-self:flex-start;display:inline-flex;align-items:center;gap:6px;height:var(--kb-ctl-sm, 30px);padding:0 14px;border-radius:8px;cursor:pointer;font:inherit;font-size:12.5px;font-weight:600;background:var(--kb-surface-2);color:var(--kb-text);border:1px solid var(--kb-border);transition:border-color .14s,background .14s}.dr-more:hover{border-color:var(--kb-primary);color:var(--kb-primary)}.dr-more svg{width:15px;height:15px}.dr-doc-main{flex:1;min-width:0;display:flex;flex-direction:column;gap:14px}@media(max-width:760px){.dr-paper{padding:18px 16px}.dr-chunks,.dr-skel{max-width:100%}}", Yt = $e + Qt;
class Zt extends _e {
  static get wippyConfig() {
    return {
      propsSchema: Ae.wippy.props,
      hostCssKeys: ["themeConfigUrl"],
      inlineCss: Yt
    };
  }
  static get vueConfig() {
    return { rootComponent: Jt };
  }
}
Te(import.meta.url, Zt);
//# sourceMappingURL=document.js.map
