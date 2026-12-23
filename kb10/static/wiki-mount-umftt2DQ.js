import { defineComponent as _e, openBlock as n, createElementBlock as i, Fragment as oe, renderList as he, normalizeClass as we, createBlock as re, unref as v, createCommentVNode as O, createTextVNode as se, toDisplayString as N, createElementVNode as s, createVNode as w, ref as R, computed as S, defineAsyncComponent as Lt, watch as pe, onMounted as bt, normalizeStyle as Re, withModifiers as Be, withDirectives as Ae, vModelText as je, vModelSelect as rt, withCtx as ye, onBeforeUnmount as it, onUnmounted as Nt, nextTick as lt, createStaticVNode as Bt, Transition as Ye, vModelCheckbox as Ut } from "vue";
import { loadByTagName as st, api as Oe, host as Ve } from "@wippy-fe/proxy";
import { u as At, a as Pt } from "./wc-runtime-CuuaQDIp.js";
import { l as zt, m as Vt, r as Wt, o as Le, p as at, q as nt, t as yt, v as kt, _ as Fe, w as ut, x as xt, y as Ht, z as Xt, A as Kt, B as Yt, u as Gt, b as wt, d as _t, g as $t, j as Ge, k as Ct, h as It, C as jt, D as dt, F as Zt, N as vt, G as Qt, a as ot, f as Jt, E as ft, i as pt, s as qt } from "./AddPanel.vue_vue_type_script_setup_true_lang-ClMHSbCZ.js";
import { Icon as V } from "@iconify/vue";
import { _ as Mt } from "./OriginalOverlay.vue_vue_type_script_setup_true_lang-C0jVyyp-.js";
import { _ as Ze } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const en = {
  class: "tb",
  role: "tablist"
}, tn = ["aria-selected", "onClick"], nn = {
  key: 1,
  class: "kx-count"
}, on = /* @__PURE__ */ _e({
  __name: "KbTabs",
  props: {
    tabs: {},
    active: {}
  },
  emits: ["select"],
  setup(l, { emit: r }) {
    const e = r;
    return (t, d) => (n(), i("div", en, [
      (n(!0), i(oe, null, he(l.tabs, (a) => (n(), i("button", {
        key: a.id,
        class: we(["tb-tab", { on: l.active === a.id }]),
        role: "tab",
        "aria-selected": l.active === a.id,
        onClick: (C) => e("select", a.id)
      }, [
        a.icon ? (n(), re(v(V), {
          key: 0,
          icon: a.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : O("", !0),
        se(" " + N(a.label) + " ", 1),
        a.count !== void 0 ? (n(), i("span", nn, N(a.count), 1)) : O("", !0)
      ], 10, tn))), 128))
    ]));
  }
}), ln = { class: "kx-count" }, sn = /* @__PURE__ */ _e({
  __name: "CountPill",
  props: {
    value: {}
  },
  setup(l) {
    return (r, e) => (n(), i("span", ln, N(l.value), 1));
  }
}), an = { class: "kx-loading kx-loading-centered" }, cn = { class: "kx-loading-inner" }, rn = { key: 0 }, un = /* @__PURE__ */ _e({
  __name: "KbLoading",
  props: {
    icon: { default: "tabler:loader-2" },
    label: {}
  },
  setup(l) {
    return (r, e) => (n(), i("div", an, [
      s("div", cn, [
        w(v(V), {
          icon: l.icon,
          class: "spin",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        l.label ? (n(), i("span", rn, N(l.label), 1)) : O("", !0)
      ])
    ]));
  }
}), St = /* @__PURE__ */ _e({
  __name: "ViewOriginalButton",
  props: {
    label: {}
  },
  emits: ["open"],
  setup(l, { emit: r }) {
    const e = r;
    return (t, d) => (n(), i("button", {
      type: "button",
      class: "kx-btn kx-btn-ghost sm",
      onClick: d[0] || (d[0] = (a) => e("open"))
    }, [
      w(v(V), {
        icon: "tabler:file-search",
        "aria-hidden": "true"
      }),
      s("span", null, N(l.label || "View original"), 1)
    ]));
  }
}), dn = { class: "kc-docsum" }, vn = { class: "kc-docsum-h" }, fn = /* @__PURE__ */ _e({
  __name: "KbSummary",
  props: {
    text: {},
    label: { default: "Summary" },
    icon: { default: "tabler:file-description" },
    collapsible: { type: Boolean }
  },
  setup(l) {
    const r = l, e = R(!1), t = S(() => r.collapsible === !0 && r.text.length > 320);
    return (d, a) => (n(), i("section", dn, [
      s("div", vn, [
        w(v(V), {
          icon: l.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        se(" " + N(l.label), 1)
      ]),
      s("p", {
        class: we(["kc-docsum-b", { clamp: t.value && !e.value }])
      }, N(l.text), 3),
      t.value ? (n(), i("button", {
        key: 0,
        class: "kc-docsum-more",
        type: "button",
        onClick: a[0] || (a[0] = (C) => e.value = !e.value)
      }, N(e.value ? "Show less" : "Show more"), 1)) : O("", !0)
    ]));
  }
}), pn = {
  key: 0,
  class: "wr"
}, gn = {
  key: 0,
  class: "wr-head"
}, mn = {
  key: 0,
  class: "wr-title-row"
}, hn = { class: "wr-title" }, bn = {
  key: 1,
  class: "wr-lede"
}, yn = {
  key: 1,
  class: "wr-state"
}, kn = {
  key: 2,
  class: "wr-state err"
}, xn = {
  key: 1,
  class: "wr-doc"
}, wn = {
  key: 0,
  class: "wr-doc-head"
}, _n = { class: "wr-doc-sep" }, $n = ["aria-expanded", "onClick"], Cn = {
  key: 2,
  class: "wr-prov"
}, In = { class: "wr-prov-k" }, Mn = ["href"], Sn = ["title"], Rn = {
  key: 3,
  class: "wr-doc-rule"
}, On = {
  key: 2,
  class: "wr-chunks"
}, Tn = {
  key: 0,
  class: "wr-doc-sep"
}, Dn = ["aria-expanded", "onClick"], En = { class: "wr-chunk-n" }, Fn = { class: "wr-chunk-label" }, Ln = {
  key: 0,
  class: "wr-chunk-cx"
}, Nn = {
  key: 3,
  class: "wr-grid"
}, Bn = ["onClick"], Un = { class: "wr-card-top" }, An = { class: "wr-card-ic" }, Pn = { class: "wr-card-name" }, zn = {
  key: 0,
  class: "wr-card-desc"
}, Vn = { class: "wr-card-meta" }, Wn = { key: 0 }, Hn = { key: 1 }, Xn = { key: 2 }, Kn = {
  key: 4,
  class: "wr-state muted"
}, Yn = {
  key: 5,
  class: "wr-foot"
}, Gn = {
  key: 0,
  class: "wr-foot-group"
}, jn = { class: "wr-foot-links" }, Zn = ["onClick"], Qn = {
  key: 1,
  class: "wr-foot-group"
}, Jn = { class: "wr-foot-links" }, qn = ["onClick"], eo = { class: "wr-foot-kind" }, to = /* @__PURE__ */ _e({
  __name: "WikiReader",
  props: {
    kbId: {},
    concept: {},
    edges: {},
    conceptsById: {},
    canWrite: { type: Boolean, default: !1 }
  },
  emits: ["navigate", "updated"],
  setup(l, { emit: r }) {
    const e = Lt(() => import("./TiptapDocWorkspace-B-8VxeaH.js")), t = l, d = r;
    function a(y) {
      return `/api/v1/kb10/${t.kbId}/nodes/${encodeURIComponent(y)}/source`;
    }
    const C = R(!1), x = R(""), _ = R([]), E = R([]), U = R({}), T = R("rendered"), A = R(null), W = S(() => E.value.reduce((y, D) => y + D.chunks.length, 0));
    S(() => {
      const y = /* @__PURE__ */ new Map();
      for (const D of E.value) D.summary && y.set(D.id, D.summary);
      return y;
    });
    const G = S(() => W.value > 0 || E.value.some((y) => y.summary));
    function J(y) {
      U.value = { ...U.value, [y]: !U.value[y] };
    }
    const F = R({}), K = S(() => _.value.length > 1);
    function m(y) {
      return !K.value || !!F.value[y];
    }
    function u(y) {
      F.value = { ...F.value, [y]: !F.value[y] };
    }
    pe(_, () => {
      F.value = {};
    });
    const b = S(() => zt(t.concept, t.edges)), I = S(() => Vt(t.concept, t.edges, t.conceptsById)), X = S(() => Wt(t.concept, t.edges, t.conceptsById)), Q = S(() => _.value.length > 0), de = S(() => {
      const y = [], D = /* @__PURE__ */ new Set();
      for (const g of I.value)
        D.has(g.id) || (D.add(g.id), y.push({ id: g.id, label: g.label || g.id }));
      for (const g of X.value)
        D.has(g.concept.id) || (D.add(g.concept.id), y.push({ id: g.concept.id, label: g.concept.label || g.concept.id }));
      return y;
    });
    function ae(y) {
      return {
        id: y.id,
        node_type: "document",
        content: y.content,
        content_type: y.contentType,
        metadata: y.metadata
      };
    }
    function ce(y) {
      const D = t.conceptsById.get(y);
      D && d("navigate", D);
    }
    const L = S(() => {
      const y = [{ id: "rendered", label: "Rendered", icon: "tabler:article" }];
      return G.value && y.push({ id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: W.value || void 0 }), y;
    });
    function M(y) {
      return y.metadata?.original_mime_type || y.metadata?.source_mime || "";
    }
    function Y(y) {
      const D = M(y);
      return yt(y.metadata) && kt(D) ? { contentType: D, sourceUrl: a(y.id) } : D === "application/pdf" ? { contentType: "application/pdf", sourceUrl: a(y.id) } : null;
    }
    function ne(y) {
      if (A.value?.id === y.id) {
        A.value = null;
        return;
      }
      const D = Y(y);
      D && (A.value = { id: y.id, contentType: D.contentType, sourceUrl: D.sourceUrl, title: y.title });
    }
    const ve = S(() => _.value.find((y) => Y(y)) || null), Ce = S(() => !!ve.value), Ie = S(() => !!ve.value && A.value?.id === ve.value.id);
    function Se(y, D) {
      const g = y.metadata || {}, H = g.filename || g.original_filename, q = g.source_url, le = g.page ?? g.page_number, xe = le != null && le !== "", De = typeof g.relative_path == "string" && g.relative_path.trim() ? g.relative_path : "", ge = [];
      if (De && ge.push({ key: "path", label: "Path", value: De }), !D || !H && !q && !xe) return ge;
      const Ee = g.original_mime_type || g.source_mime;
      return H && ge.push({ key: "filename", label: "File", value: String(H) }), Ee && ge.push({ key: "mime", label: "Type", value: String(Ee) }), q && ge.push({ key: "source", label: "Source", value: String(q), href: String(q) }), xe && ge.push({ key: "page", label: "Page", value: String(le) }), ge;
    }
    async function P(y) {
      const { data: D } = await Oe.get(`/api/v1/kb10/${t.kbId}/browse?node_id=${encodeURIComponent(y)}`);
      if (!D?.success || !D.node) return null;
      const g = D.node, H = g.content || "";
      if (!H.trim()) return null;
      const q = g.metadata || {}, le = q.title || q.filename || q.source_url || t.conceptsById.get(y)?.label || "Document";
      return { id: y, title: le, content: H, contentType: g.content_type || "text/markdown", metadata: q };
    }
    bt(() => {
      st("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    });
    async function h(y, D) {
      try {
        const { data: g } = await Oe.get(`/api/v1/kb10/${t.kbId}/browse?parent_id=${encodeURIComponent(y)}&include_content=true&limit=200`);
        if (!g?.success) return null;
        const H = g.nodes || [], q = H.filter((xe) => xe.node_type === "chunk").sort((xe, De) => Number((xe.metadata || {}).index ?? (xe.metadata || {}).chunk_index ?? 0) - Number((De.metadata || {}).index ?? (De.metadata || {}).chunk_index ?? 0)).map((xe) => ({ id: xe.id, content: String(xe.content || ""), prefix: String((xe.metadata || {}).contextual_prefix || "") })), le = String((H.find((xe) => xe.node_type === "summary") || {}).content || "");
        return !q.length && !le ? null : { id: y, title: D, summary: le, chunks: q };
      } catch {
        return null;
      }
    }
    let B = 0;
    async function z() {
      const y = t.concept, D = ++B;
      if (_.value = [], E.value = [], U.value = {}, x.value = "", T.value = "rendered", !y || !t.kbId) return;
      const g = b.value;
      if (g.length) {
        C.value = !0;
        try {
          const H = await Promise.all(g.map((le) => P(le).catch(() => null)));
          if (D !== B) return;
          _.value = H.filter((le) => le != null), !_.value.length && g.length && (x.value = "The source for this page could not be loaded.");
          const q = await Promise.all(_.value.map((le) => h(le.id, le.title)));
          if (D !== B) return;
          E.value = q.filter((le) => le != null);
        } catch (H) {
          if (D !== B) return;
          x.value = H?.response?.data?.error || H?.message || "could not load this page";
        } finally {
          D === B && (C.value = !1);
        }
      }
    }
    return pe([() => t.concept?.id, () => t.kbId], ([y, D], [g, H]) => {
      g !== void 0 && y === g && D === H || z();
    }, { immediate: !0 }), pe(() => t.concept?.id, () => {
      A.value = null;
    }), (y, D) => l.concept ? (n(), i("article", pn, [
      (!l.concept.is_root || l.concept.description) && !(_.value.length === 1 && T.value === "rendered") ? (n(), i("header", gn, [
        l.concept.is_root ? O("", !0) : (n(), i("div", mn, [
          s("h1", hn, N(l.concept.label || l.concept.id), 1),
          ve.value ? (n(), re(v(St), {
            key: 0,
            class: we(["wr-orig-btn", { on: Ie.value }]),
            label: Ie.value ? "Hide original" : "View original",
            onOpen: D[0] || (D[0] = (g) => ne(ve.value))
          }, null, 8, ["class", "label"])) : O("", !0)
        ])),
        l.concept.description ? (n(), i("p", bn, N(l.concept.description), 1)) : O("", !0)
      ])) : O("", !0),
      C.value ? (n(), i("div", yn, [
        w(v(V), {
          icon: "tabler:loader-2",
          class: "spin big",
          "aria-hidden": "true"
        }),
        D[4] || (D[4] = s("span", null, "Loading page…", -1))
      ])) : x.value ? (n(), i("div", kn, [
        w(v(V), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        s("span", null, N(x.value), 1)
      ])) : (n(), i(oe, { key: 3 }, [
        Q.value && (Ce.value || G.value) ? (n(), re(v(on), {
          key: 0,
          tabs: L.value,
          active: T.value,
          onSelect: D[1] || (D[1] = (g) => T.value = g)
        }, null, 8, ["tabs", "active"])) : O("", !0),
        Q.value && T.value === "rendered" ? (n(), i("div", xn, [
          (n(!0), i(oe, null, he(_.value, (g, H) => (n(), i("section", {
            key: g.id,
            class: "wr-doc-page"
          }, [
            _.value.length > 1 ? (n(), i("div", wn, [
              s("span", _n, N(g.title), 1),
              s("button", {
                type: "button",
                class: "wr-doc-toggle",
                "aria-expanded": m(g.id),
                onClick: (q) => u(g.id)
              }, [
                w(v(V), {
                  icon: m(g.id) ? "tabler:chevron-up" : "tabler:chevron-down",
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                se(" " + N(m(g.id) ? "Collapse" : "Read"), 1)
              ], 8, $n)
            ])) : O("", !0),
            m(g.id) ? (n(), re(v(e), {
              key: 1,
              "kb-id": l.kbId,
              node: ae(g),
              "can-write": l.canWrite,
              "show-back": !1,
              topics: _.value.length === 1 ? de.value : [],
              onSelectTopic: ce,
              onUpdated: D[2] || (D[2] = (q) => d("updated"))
            }, null, 8, ["kb-id", "node", "can-write", "topics"])) : O("", !0),
            Se(g, m(g.id)).length ? (n(), i("div", Cn, [
              (n(!0), i(oe, null, he(Se(g, m(g.id)), (q) => (n(), i("div", {
                key: q.key,
                class: "wr-prov-row"
              }, [
                s("span", In, N(q.label), 1),
                q.href ? (n(), i("a", {
                  key: 0,
                  class: "wr-prov-v",
                  href: q.href,
                  target: "_blank",
                  rel: "noopener noreferrer"
                }, N(q.value), 9, Mn)) : (n(), i("span", {
                  key: 1,
                  class: "wr-prov-v",
                  title: q.key === "path" ? q.value : void 0
                }, N(q.value), 9, Sn))
              ]))), 128))
            ])) : O("", !0),
            H < _.value.length - 1 ? (n(), i("hr", Rn)) : O("", !0)
          ]))), 128))
        ])) : Q.value && T.value === "chunks" ? (n(), i("div", On, [
          (n(!0), i(oe, null, he(E.value, (g) => (n(), i("section", {
            key: g.id,
            class: "wr-chunks-doc"
          }, [
            E.value.length > 1 ? (n(), i("div", Tn, N(g.title), 1)) : O("", !0),
            (n(!0), i(oe, null, he(g.chunks, (H, q) => (n(), i("div", {
              key: H.id,
              class: we(["wr-chunk", { open: U.value[H.id] }])
            }, [
              s("button", {
                type: "button",
                class: "wr-chunk-h",
                "aria-expanded": !!U.value[H.id],
                onClick: (le) => J(H.id)
              }, [
                s("span", En, N(q + 1), 1),
                s("span", Fn, "Chunk " + N(q + 1), 1),
                w(v(V), {
                  class: "wr-chunk-chev",
                  icon: U.value[H.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ], 8, Dn),
              H.prefix ? (n(), i("p", Ln, [
                w(v(V), {
                  icon: "tabler:sparkles",
                  "aria-hidden": "true"
                }),
                s("span", null, N(H.prefix), 1)
              ])) : O("", !0),
              s("p", {
                class: we(["wr-chunk-body", { clamp: !U.value[H.id] }])
              }, N(H.content), 3)
            ], 2))), 128))
          ]))), 128))
        ])) : I.value.length ? (n(), i("div", Nn, [
          (n(!0), i(oe, null, he(I.value, (g) => (n(), i("button", {
            key: g.id,
            class: "wr-card",
            style: Re({ "--c": v(Le)(g).fill }),
            onClick: (H) => d("navigate", g)
          }, [
            s("span", Un, [
              s("span", An, [
                w(v(V), {
                  icon: v(at)(g),
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              w(v(V), {
                class: "wr-card-go",
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              })
            ]),
            s("span", Pn, N(g.label || g.id), 1),
            g.description ? (n(), i("span", zn, N(g.description), 1)) : O("", !0),
            s("span", Vn, [
              g.document_count ? (n(), i("span", Wn, N(g.document_count) + " " + N(g.document_count === 1 ? "page" : "pages"), 1)) : O("", !0),
              v(nt)(g.id, l.edges) ? (n(), i("span", Hn, N(v(nt)(g.id, l.edges)) + " subtopics", 1)) : O("", !0),
              !g.document_count && !v(nt)(g.id, l.edges) ? (n(), i("span", Xn, "empty")) : O("", !0)
            ])
          ], 12, Bn))), 128))
        ])) : (n(), i("div", Kn, [
          w(v(V), {
            icon: "tabler:notebook-off",
            "aria-hidden": "true"
          }),
          D[5] || (D[5] = s("span", null, "This page has no content yet.", -1))
        ])),
        (X.value.length || Q.value && I.value.length) && !(Q.value && _.value.length === 1) ? (n(), i("footer", Yn, [
          Q.value && I.value.length ? (n(), i("div", Gn, [
            D[6] || (D[6] = s("span", { class: "wr-foot-h" }, "Sub-pages", -1)),
            s("div", jn, [
              (n(!0), i(oe, null, he(I.value, (g) => (n(), i("button", {
                key: g.id,
                class: "wr-foot-link",
                onClick: (H) => d("navigate", g)
              }, [
                s("span", {
                  class: "wr-foot-dot",
                  style: Re({ background: v(Le)(g).fill })
                }, null, 4),
                se(N(g.label || g.id), 1)
              ], 8, Zn))), 128))
            ])
          ])) : O("", !0),
          X.value.length ? (n(), i("div", Qn, [
            D[7] || (D[7] = s("span", { class: "wr-foot-h" }, "Related", -1)),
            s("div", Jn, [
              (n(!0), i(oe, null, he(X.value, (g) => (n(), i("button", {
                key: g.concept.id,
                class: "wr-foot-link",
                onClick: (H) => d("navigate", g.concept)
              }, [
                s("span", {
                  class: "wr-foot-dot",
                  style: Re({ background: v(Le)(g.concept).fill })
                }, null, 4),
                se(N(g.concept.label || g.concept.id) + " ", 1),
                s("span", eo, N(g.label), 1)
              ], 8, qn))), 128))
            ])
          ])) : O("", !0)
        ])) : O("", !0)
      ], 64)),
      w(v(Mt), {
        contained: "",
        open: !!A.value,
        title: A.value?.title || l.concept?.label || "",
        "content-type": A.value?.contentType || "",
        "source-url": A.value?.sourceUrl || "",
        onClose: D[3] || (D[3] = (g) => A.value = null)
      }, null, 8, ["open", "title", "content-type", "source-url"])
    ])) : O("", !0);
  }
}), no = { class: "wk-tax-h" }, oo = ["value"], lo = {
  key: 2,
  class: "wk-tax-del"
}, so = { class: "wk-tax-counts" }, ao = ["value"], io = {
  key: 3,
  class: "wk-tax-err"
}, co = { class: "wk-tax-foot" }, Rt = /* @__PURE__ */ _e({
  __name: "TaxonomyForm",
  props: {
    kbId: {},
    mode: {},
    target: {},
    concepts: {},
    edges: {}
  },
  emits: ["saved", "close"],
  setup(l, { emit: r }) {
    const e = l, t = r, d = R(""), a = R(""), C = R(""), x = R(""), _ = R(!1), E = R(""), U = S(() => {
      const u = /* @__PURE__ */ new Map();
      for (const b of e.concepts) u.set(b.id, b);
      return u;
    }), T = S(() => {
      const u = /* @__PURE__ */ new Map();
      for (const b of e.edges)
        (b.edge_type === "subtopic_of" || b.edge_type === "categorized_as") && U.value.has(b.from_node_id) && U.value.has(b.to_node_id) && u.set(b.from_node_id, b.to_node_id);
      return u;
    }), A = S(() => ({ add: "Add child concept", rename: "Rename", move: "Move to", delete: "Delete" })[e.mode] || ""), W = S(() => e.concepts.filter((u) => u.node_type !== "document"));
    function G(u, b) {
      let I = u;
      const X = /* @__PURE__ */ new Set();
      for (; I && !X.has(I); ) {
        if (I === b) return !0;
        X.add(I), I = T.value.get(I);
      }
      return !1;
    }
    const J = S(() => {
      const u = e.target;
      return u ? W.value.filter((b) => b.id !== u.id && !G(b.id, u.id)) : W.value;
    }), F = S(() => {
      const u = e.target;
      if (!u) return { childCount: 0, documentCount: 0, empty: !0 };
      let b = 0, I = 0;
      for (const X of e.edges)
        X.to_node_id === u.id && (X.edge_type === "subtopic_of" && (b += 1), X.edge_type === "categorized_as" && (I += 1));
      return { childCount: b, documentCount: I, empty: b === 0 && I === 0 };
    }), K = S(() => {
      const u = e.target;
      return _.value ? !1 : e.mode === "add" ? d.value.trim() !== "" : !u || u.is_root && (e.mode === "move" || e.mode === "delete") ? !1 : e.mode === "rename" ? d.value.trim() !== "" : e.mode === "move" ? C.value !== "" && C.value !== u.id : e.mode === "delete" ? F.value.empty || x.value !== "" : !1;
    });
    pe(() => [e.mode, e.target], () => {
      const u = e.target;
      d.value = e.mode === "rename" && u?.label || "", a.value = e.mode === "rename" && u?.description || "", C.value = u && T.value.get(u.id) || "", x.value = "", E.value = "";
    }, { immediate: !0 });
    async function m() {
      const u = e.target, b = e.kbId;
      if (!(!b || !K.value)) {
        _.value = !0, E.value = "";
        try {
          let I = u?.id || "";
          if (e.mode === "add") {
            const { data: X } = await Oe.post(`/api/v1/kb10/${b}/concepts`, {
              label: d.value.trim(),
              description: a.value.trim(),
              parent_id: u?.id
            });
            if (!X?.success) throw new Error(X?.error || "create failed");
            I = X.node_id || I;
          } else if (e.mode === "rename" && u) {
            const { data: X } = await Oe.patch(`/api/v1/kb10/${b}/concepts/${encodeURIComponent(u.id)}`, {
              label: d.value.trim(),
              description: a.value.trim()
            });
            if (!X?.success) throw new Error(X?.error || "update failed");
            I = u.id;
          } else if (e.mode === "move" && u) {
            const { data: X } = await Oe.put(`/api/v1/kb10/${b}/concepts/${encodeURIComponent(u.id)}/parent`, {
              parent_id: C.value
            });
            if (!X?.success) throw new Error(X?.error || "move failed");
            I = u.id;
          } else if (e.mode === "delete" && u) {
            const X = x.value ? { reassign_to_concept_id: x.value } : {}, { data: Q } = await Oe.delete(`/api/v1/kb10/${b}/concepts/${encodeURIComponent(u.id)}`, { data: X });
            if (!Q?.success) throw new Error(Q?.error || "delete failed");
            I = x.value || T.value.get(u.id) || "";
          }
          t("saved", I);
        } catch (I) {
          E.value = I?.response?.data?.error || I?.message || "taxonomy update failed", Ve.handleError(I?.response?.status === 401 ? "auth-expired" : "other", I);
        } finally {
          _.value = !1;
        }
      }
    }
    return (u, b) => (n(), i("form", {
      class: "wk-tax",
      onSubmit: Be(m, ["prevent"])
    }, [
      s("div", no, [
        s("span", null, N(A.value), 1),
        w(v(Fe), {
          icon: "tabler:x",
          label: "Close",
          size: "sm",
          onClick: b[0] || (b[0] = (I) => t("close"))
        })
      ]),
      l.mode === "add" || l.mode === "rename" ? (n(), i(oe, { key: 0 }, [
        Ae(s("input", {
          "onUpdate:modelValue": b[1] || (b[1] = (I) => d.value = I),
          class: "wk-tax-input",
          placeholder: "Label",
          maxlength: "120",
          autocomplete: "off"
        }, null, 512), [
          [je, d.value]
        ]),
        Ae(s("textarea", {
          "onUpdate:modelValue": b[2] || (b[2] = (I) => a.value = I),
          class: "wk-tax-textarea",
          rows: "2",
          placeholder: "Description (optional)"
        }, null, 512), [
          [je, a.value]
        ])
      ], 64)) : O("", !0),
      l.mode === "move" ? Ae((n(), i("select", {
        key: 1,
        "onUpdate:modelValue": b[3] || (b[3] = (I) => C.value = I),
        class: "wk-tax-input"
      }, [
        b[6] || (b[6] = s("option", {
          value: "",
          disabled: ""
        }, "Select a parent", -1)),
        (n(!0), i(oe, null, he(J.value, (I) => (n(), i("option", {
          key: I.id,
          value: I.id
        }, N(I.label || I.id), 9, oo))), 128))
      ], 512)), [
        [rt, C.value]
      ]) : O("", !0),
      l.mode === "delete" ? (n(), i("div", lo, [
        s("div", so, [
          s("span", null, [
            w(v(V), {
              icon: "tabler:list-tree",
              "aria-hidden": "true"
            }),
            se(N(F.value.childCount) + " subtopics", 1)
          ]),
          s("span", null, [
            w(v(V), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            se(N(F.value.documentCount) + " pages", 1)
          ])
        ]),
        F.value.empty ? O("", !0) : Ae((n(), i("select", {
          key: 0,
          "onUpdate:modelValue": b[4] || (b[4] = (I) => x.value = I),
          class: "wk-tax-input"
        }, [
          b[7] || (b[7] = s("option", {
            value: "",
            disabled: ""
          }, "Reassign contents to…", -1)),
          (n(!0), i(oe, null, he(J.value, (I) => (n(), i("option", {
            key: I.id,
            value: I.id
          }, N(I.label || I.id), 9, ao))), 128))
        ], 512)), [
          [rt, x.value]
        ])
      ])) : O("", !0),
      E.value ? (n(), i("div", io, [
        w(v(V), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        s("span", null, N(E.value), 1)
      ])) : O("", !0),
      s("div", co, [
        w(v(Ze), {
          variant: "ghost",
          small: "",
          disabled: _.value,
          onClick: b[5] || (b[5] = (I) => t("close"))
        }, {
          default: ye(() => [...b[8] || (b[8] = [
            se("Cancel", -1)
          ])]),
          _: 1
        }, 8, ["disabled"]),
        w(v(Ze), {
          type: "submit",
          small: "",
          variant: l.mode === "delete" ? "danger" : "primary",
          loading: _.value,
          disabled: !K.value
        }, {
          default: ye(() => [
            se(N(l.mode === "delete" ? "Delete" : "Save"), 1)
          ]),
          _: 1
        }, 8, ["variant", "loading", "disabled"])
      ])
    ], 32));
  }
}), ro = { class: "wn" }, uo = {
  key: 0,
  class: "wn-folder"
}, vo = ["title"], fo = {
  key: 1,
  class: "wn-list",
  role: "listbox",
  "aria-label": "Search results"
}, po = ["tabindex", "onFocus", "onKeydown", "aria-selected", "onClick", "onContextmenu"], go = { class: "wn-item-text" }, mo = { class: "wn-label" }, ho = {
  key: 0,
  class: "wn-path"
}, bo = {
  key: 0,
  class: "wn-path-sep"
}, yo = ["onClick"], ko = {
  key: 0,
  class: "wn-empty"
}, xo = {
  key: 2,
  class: "wn-list",
  role: "listbox",
  "aria-label": "Folder contents"
}, wo = ["tabindex", "onFocus", "onKeydown", "aria-selected", "onClick", "onContextmenu"], _o = { class: "wn-label" }, $o = {
  key: 0,
  class: "wn-count"
}, Co = ["onClick"], Io = {
  key: 0,
  class: "wn-empty"
}, Mo = /* @__PURE__ */ _e({
  __name: "WikiNav",
  props: {
    crumbs: {},
    entries: {},
    selectedId: {},
    query: {},
    results: {}
  },
  emits: ["open", "enter", "up", "context"],
  setup(l, { emit: r }) {
    const e = l, t = r;
    function d(F, K) {
      const m = F.currentTarget.getBoundingClientRect();
      t("context", { concept: K, x: m.right, y: m.bottom });
    }
    function a(F, K) {
      t("context", { concept: K, x: F.clientX, y: F.clientY });
    }
    const C = S(() => e.query.trim().length > 0), x = S(() => e.crumbs.length > 1), _ = S(() => e.crumbs[e.crumbs.length - 1] || null);
    function E(F) {
      return F.label || (F.node_type === "document" ? "Untitled page" : F.id);
    }
    function U(F) {
      F.isFolder ? t("enter", F.concept) : t("open", F.concept);
    }
    function T(F) {
      F.isFolder ? t("enter", F.concept) : t("open", F.concept);
    }
    const A = R(""), W = S(() => C.value ? e.results : e.entries);
    function G(F) {
      const K = W.value;
      return (K.find((u) => u.concept.id === A.value) || K.find((u) => u.concept.id === e.selectedId) || K[0])?.concept.id === F ? 0 : -1;
    }
    function J(F, K) {
      if (F.target !== F.currentTarget) return;
      if (F.key === "Enter" || F.key === " ") {
        F.preventDefault(), K.isFolder ? t("enter", K.concept) : t("open", K.concept);
        return;
      }
      const m = F.currentTarget, u = Array.from(m.parentElement.querySelectorAll('[role="option"]')), b = u.indexOf(m);
      let I;
      switch (F.key) {
        case "ArrowDown":
          I = Math.min(b + 1, u.length - 1);
          break;
        case "ArrowUp":
          I = Math.max(b - 1, 0);
          break;
        case "Home":
          I = 0;
          break;
        case "End":
          I = u.length - 1;
          break;
        default:
          return;
      }
      F.preventDefault(), u[I]?.focus();
    }
    return (F, K) => (n(), i("div", ro, [
      !C.value && _.value ? (n(), i("div", uo, [
        x.value ? (n(), i("button", {
          key: 0,
          class: "wn-up",
          "aria-label": "Up one level",
          onClick: K[0] || (K[0] = (m) => t("up"))
        }, [
          w(v(V), {
            icon: "tabler:corner-left-up",
            "aria-hidden": "true"
          })
        ])) : O("", !0),
        s("span", {
          class: "wn-folder-name",
          title: E(_.value)
        }, N(E(_.value)), 9, vo)
      ])) : O("", !0),
      C.value ? (n(), i("ul", fo, [
        (n(!0), i(oe, null, he(l.results, (m) => (n(), i("li", {
          key: m.concept.id,
          class: we(["wn-item", { active: m.concept.id === l.selectedId, folder: m.isFolder }]),
          role: "option",
          tabindex: G(m.concept.id),
          onFocus: (u) => A.value = m.concept.id,
          onKeydown: (u) => J(u, m),
          "aria-selected": m.concept.id === l.selectedId,
          onClick: (u) => T(m),
          onContextmenu: Be((u) => a(u, m.concept), ["prevent"])
        }, [
          s("span", {
            class: "wn-ico",
            style: Re({ color: v(Le)(m.concept).fill })
          }, [
            w(v(V), {
              icon: m.isFolder ? v(at)(m.concept) : v(ut)(m.concept),
              "aria-hidden": "true"
            }, null, 8, ["icon"])
          ], 4),
          s("span", go, [
            s("span", mo, N(E(m.concept)), 1),
            m.path.length ? (n(), i("span", ho, [
              (n(!0), i(oe, null, he(m.path, (u, b) => (n(), i(oe, {
                key: u.id
              }, [
                b ? (n(), i("span", bo, "/")) : O("", !0),
                se(N(u.label || u.id), 1)
              ], 64))), 128))
            ])) : O("", !0)
          ]),
          s("button", {
            class: "wn-kebab",
            "aria-label": "Concept actions",
            onClick: Be((u) => d(u, m.concept), ["stop"])
          }, [
            w(v(V), {
              icon: "tabler:dots-vertical",
              "aria-hidden": "true"
            })
          ], 8, yo),
          m.isFolder ? (n(), re(v(V), {
            key: 0,
            class: "wn-go",
            icon: "tabler:chevron-right",
            "aria-hidden": "true"
          })) : O("", !0)
        ], 42, po))), 128)),
        l.results.length ? O("", !0) : (n(), i("li", ko, "No matches."))
      ])) : (n(), i("ul", xo, [
        (n(!0), i(oe, null, he(l.entries, (m) => (n(), i("li", {
          key: m.concept.id,
          class: we(["wn-item", { active: m.concept.id === l.selectedId, folder: m.isFolder }]),
          role: "option",
          tabindex: G(m.concept.id),
          onFocus: (u) => A.value = m.concept.id,
          onKeydown: (u) => J(u, m),
          "aria-selected": m.concept.id === l.selectedId,
          onClick: (u) => U(m),
          onContextmenu: Be((u) => a(u, m.concept), ["prevent"])
        }, [
          s("span", {
            class: "wn-ico",
            style: Re({ color: v(Le)(m.concept).fill })
          }, [
            w(v(V), {
              icon: m.isFolder ? v(at)(m.concept) : v(ut)(m.concept),
              "aria-hidden": "true"
            }, null, 8, ["icon"])
          ], 4),
          s("span", _o, N(E(m.concept)), 1),
          m.isFolder ? (n(), i("span", $o, N(m.childCount), 1)) : O("", !0),
          s("button", {
            class: "wn-kebab",
            "aria-label": "Concept actions",
            onClick: Be((u) => d(u, m.concept), ["stop"])
          }, [
            w(v(V), {
              icon: "tabler:dots-vertical",
              "aria-hidden": "true"
            })
          ], 8, Co),
          m.isFolder ? (n(), re(v(V), {
            key: 1,
            class: "wn-go",
            icon: "tabler:chevron-right",
            "aria-hidden": "true"
          })) : O("", !0)
        ], 42, wo))), 128)),
        l.entries.length ? O("", !0) : (n(), i("li", Io, "This level is empty."))
      ]))
    ]));
  }
}), So = { class: "cn" }, Ro = { class: "wn-filter" }, Oo = {
  class: "kx-rail-body",
  "aria-label": "Contents"
}, Ot = /* @__PURE__ */ _e({
  __name: "ConceptNavRail",
  props: {
    concepts: {},
    edges: {},
    selectedId: {}
  },
  emits: ["select", "context"],
  setup(l, { emit: r }) {
    const e = l, t = r, d = S(() => xt(e.concepts, e.edges)), a = S(() => Ht(d.value)), C = R(""), x = R(""), _ = S(() => a.value.byId.get(C.value)), E = S(() => C.value ? Xt(C.value, a.value.byId, a.value.parentOf) : []), U = S(() => Kt(_.value)), T = S(() => Yt(x.value, a.value.byId, a.value.parentOf));
    function A(m) {
      const u = a.value.byId.get(m);
      if (u && u.children.length) return m;
      const b = a.value.parentOf.get(m);
      return b || d.value[0]?.concept.id || m;
    }
    function W() {
      return d.value[0]?.concept.id || "";
    }
    function G(m) {
      const u = m ? A(m) : C.value || W();
      u && u !== C.value && (C.value = u);
    }
    function J(m) {
      C.value = m.id, x.value = "", t("select", m.id);
    }
    function F(m) {
      t("select", m.id);
    }
    function K() {
      const m = a.value.parentOf.get(C.value);
      m && (C.value = m, t("select", m));
    }
    return pe(() => e.selectedId, (m) => G(m), { immediate: !0 }), pe([() => a.value, C], () => {
      if (C.value && a.value.byId.has(C.value)) return;
      const m = e.selectedId ? A(e.selectedId) : W();
      m && (C.value = m);
    }, { immediate: !0 }), (m, u) => (n(), i("div", So, [
      s("div", Ro, [
        w(v(V), {
          class: "wn-filter-ic",
          icon: "tabler:filter-search",
          "aria-hidden": "true"
        }),
        Ae(s("input", {
          "onUpdate:modelValue": u[0] || (u[0] = (b) => x.value = b),
          class: "wn-filter-input",
          type: "text",
          placeholder: "Filter topics & pages…",
          "aria-label": "Filter the contents"
        }, null, 512), [
          [je, x.value]
        ]),
        x.value ? (n(), i("button", {
          key: 0,
          class: "wn-filter-x",
          "aria-label": "Clear filter",
          onClick: u[1] || (u[1] = (b) => x.value = "")
        }, [
          w(v(V), {
            icon: "tabler:x",
            "aria-hidden": "true"
          })
        ])) : O("", !0)
      ]),
      s("nav", Oo, [
        w(Mo, {
          crumbs: E.value,
          entries: U.value,
          "selected-id": l.selectedId,
          query: x.value,
          results: T.value,
          onOpen: F,
          onEnter: J,
          onUp: K,
          onContext: u[2] || (u[2] = (b) => t("context", b))
        }, null, 8, ["crumbs", "entries", "selected-id", "query", "results"])
      ])
    ]));
  }
}), Tt = "kb10:wiki:navWidth", To = 220, Do = 560;
function Dt(l) {
  return Math.max(To, Math.min(Do, l));
}
function Eo() {
  const l = Number(localStorage.getItem(Tt));
  return Number.isFinite(l) && l > 0 ? Dt(l) : 300;
}
function Et() {
  const l = R(Eo()), r = R(null), e = R(!1);
  function t(C) {
    const x = r.value;
    if (!x) return;
    const _ = x.getBoundingClientRect();
    l.value = Dt(C.clientX - _.left);
  }
  function d() {
    e.value = !1, window.removeEventListener("pointermove", t), window.removeEventListener("pointerup", d), localStorage.setItem(Tt, String(Math.round(l.value)));
  }
  function a(C) {
    C.preventDefault(), e.value = !0, window.addEventListener("pointermove", t), window.addEventListener("pointerup", d);
  }
  return it(d), { navWidth: l, railRef: r, navDragging: e, onStart: a };
}
const Fo = { class: "kb-railtop" }, Lo = { class: "kb-railtop-acts" }, No = {
  key: 0,
  class: "kx-main-scroll"
}, Bo = {
  key: 1,
  class: "kx-main-scroll wk-doc-inner"
}, Uo = {
  key: 0,
  class: "wk-pagebar"
}, Ao = {
  class: "wk-crumbs",
  "aria-label": "Wiki path"
}, Po = ["onClick"], zo = {
  key: 0,
  class: "wk-tools"
}, Vo = /* @__PURE__ */ _e({
  __name: "WikiView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    loading: { type: Boolean }
  },
  emits: ["select", "changed", "reload"],
  setup(l, { emit: r }) {
    const e = l, t = r, { navWidth: d, railRef: a, navDragging: C, onStart: x } = Et(), { canWrite: _ } = Gt(() => e.kbId), E = S(() => {
      const L = /* @__PURE__ */ new Map();
      for (const M of e.concepts) L.set(M.id, M);
      return L;
    }), U = S(() => e.selectedId && E.value.get(e.selectedId) || null), T = S(() => !!U.value && U.value.node_type !== "document"), A = S(() => {
      const L = /* @__PURE__ */ new Map();
      for (const M of e.edges)
        (M.edge_type === "subtopic_of" || M.edge_type === "categorized_as") && E.value.has(M.from_node_id) && E.value.has(M.to_node_id) && L.set(M.from_node_id, M.to_node_id);
      return L;
    }), W = S(() => {
      const L = [];
      let M = e.selectedId;
      const Y = /* @__PURE__ */ new Set();
      for (; M && !Y.has(M); ) {
        Y.add(M);
        const ne = E.value.get(M);
        if (!ne) break;
        L.unshift(ne), M = A.value.get(M);
      }
      return L.slice(0, -1).filter((ne) => !ne.is_root);
    }), G = R({
      open: !1,
      x: 0,
      y: 0,
      concept: null
    }), J = S(() => {
      const L = G.value.concept;
      return L ? L.node_type === "document" ? [{ id: "open", label: "Open", icon: "tabler:arrow-right" }] : [
        { id: "open", label: "Open", icon: "tabler:arrow-right" },
        { id: "sep", divider: !0 },
        { id: "add", label: "Add child", icon: "tabler:plus" },
        { id: "rename", label: "Rename", icon: "tabler:pencil" },
        { id: "move", label: "Move to…", icon: "tabler:arrow-up-right", disabled: !!L.is_root },
        { id: "delete", label: "Delete", icon: "tabler:trash", danger: !0, disabled: !!L.is_root }
      ] : [];
    });
    function F(L) {
      G.value = { open: !0, x: L.x, y: L.y, concept: L.concept };
    }
    const K = R(null);
    function m() {
      if (!U.value) return;
      const M = K.value?.$el?.getBoundingClientRect();
      G.value = { open: !0, x: M ? M.right : 0, y: M ? M.bottom : 0, concept: U.value };
    }
    const u = R(""), b = R(null);
    function I(L) {
      const M = G.value.concept;
      if (M) {
        if (L === "open") {
          t("select", M.id);
          return;
        }
        b.value = M, u.value = L;
      }
    }
    function X(L) {
      u.value = "", L && t("select", L), t("changed");
    }
    const Q = R(!1);
    function de(L) {
      const M = E.value.get(L.id) || (L.parent_id ? E.value.get(L.parent_id) : null);
      M && t("select", M.id), Q.value = !1;
    }
    const ae = R("");
    function ce(L) {
      L && (ae.value = ""), t("changed");
    }
    return (L, M) => (n(), i("div", {
      ref_key: "railRef",
      ref: a,
      class: we(["wk", { "wk-dragging": v(C) }]),
      style: Re({ "--kx-rail-width": v(d) + "px" })
    }, [
      l.concepts.length ? (n(), re(v(wt), { key: 0 }, {
        rail: ye(() => [
          s("div", Fo, [
            s("div", Lo, [
              w(v(Fe), {
                icon: "tabler:search",
                label: "Search",
                active: Q.value,
                onClick: M[0] || (M[0] = (Y) => Q.value = !Q.value)
              }, null, 8, ["active"]),
              w(v(Fe), {
                icon: "tabler:plus",
                label: "Add page",
                onClick: M[1] || (M[1] = (Y) => ae.value = "add")
              }),
              w(v(Fe), {
                icon: "tabler:refresh",
                label: "Refresh",
                disabled: l.loading,
                spin: l.loading,
                onClick: M[2] || (M[2] = (Y) => t("reload"))
              }, null, 8, ["disabled", "spin"])
            ])
          ]),
          w(Ot, {
            concepts: l.concepts,
            edges: l.edges,
            "selected-id": l.selectedId,
            onSelect: M[3] || (M[3] = (Y) => t("select", Y)),
            onContext: F
          }, null, 8, ["concepts", "edges", "selected-id"]),
          s("div", {
            class: "wn-resizer",
            role: "separator",
            "aria-orientation": "vertical",
            "aria-label": "Resize navigation",
            onPointerdown: M[4] || (M[4] = //@ts-ignore
            (...Y) => v(x) && v(x)(...Y))
          }, [...M[12] || (M[12] = [
            s("span", { class: "wn-resizer-grip" }, null, -1)
          ])], 32)
        ]),
        default: ye(() => [
          Q.value ? (n(), i("div", No, [
            w(v(_t), {
              "kb-id": l.kbId,
              layout: "panel",
              ask: "",
              placeholder: "Search this wiki…",
              onOpen: de,
              onClose: M[5] || (M[5] = (Y) => Q.value = !1)
            }, null, 8, ["kb-id"])
          ])) : (n(), i("div", Bo, [
            W.value.length ? (n(), i("div", Uo, [
              s("nav", Ao, [
                (n(!0), i(oe, null, he(W.value, (Y, ne) => (n(), i(oe, {
                  key: Y.id
                }, [
                  ne ? (n(), re(v(V), {
                    key: 0,
                    class: "wk-crumb-sep",
                    icon: "tabler:chevron-right",
                    "aria-hidden": "true"
                  })) : O("", !0),
                  s("button", {
                    class: "wk-crumb",
                    onClick: (ve) => t("select", Y.id)
                  }, N(Y.label || Y.id), 9, Po)
                ], 64))), 128))
              ]),
              T.value ? (n(), i("div", zo, [
                w(v(Fe), {
                  ref_key: "structBtnRef",
                  ref: K,
                  icon: "tabler:dots",
                  label: "Edit structure",
                  size: "sm",
                  active: !!u.value,
                  onClick: m
                }, null, 8, ["active"])
              ])) : O("", !0)
            ])) : O("", !0),
            u.value ? (n(), re(Rt, {
              key: 1,
              "kb-id": l.kbId,
              mode: u.value,
              target: b.value,
              concepts: l.concepts,
              edges: l.edges,
              onSaved: X,
              onClose: M[6] || (M[6] = (Y) => u.value = "")
            }, null, 8, ["kb-id", "mode", "target", "concepts", "edges"])) : O("", !0),
            w(to, {
              "kb-id": l.kbId,
              concept: U.value,
              edges: l.edges,
              "concepts-by-id": E.value,
              "can-write": v(_),
              onNavigate: M[7] || (M[7] = (Y) => t("select", Y.id)),
              onUpdated: M[8] || (M[8] = (Y) => t("changed"))
            }, null, 8, ["kb-id", "concept", "edges", "concepts-by-id", "can-write"])
          ]))
        ]),
        _: 1
      })) : (n(), re($t, {
        key: 1,
        icon: "tabler:book-2",
        title: "This wiki is empty",
        hint: "Add pages to grow it — concepts, their subtopics, and the links between them appear here as a navigable documentation tree.",
        cta: "Add the first page",
        "cta-icon": "tabler:plus",
        onCta: M[9] || (M[9] = (Y) => ae.value = "add")
      })),
      w(v(Ge), {
        open: ae.value === "add",
        title: "Add a page",
        icon: "tabler:plus",
        onClose: M[10] || (M[10] = (Y) => ae.value = "")
      }, {
        default: ye(() => [
          w(Ct, {
            "kb-id": l.kbId,
            noun: "page",
            onChanged: ce
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      w(It, {
        open: G.value.open,
        x: G.value.x,
        y: G.value.y,
        items: J.value,
        onPick: I,
        onClose: M[11] || (M[11] = (Y) => G.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"])
    ], 6));
  }
}), Wo = 0.81, gt = 144;
class Ho {
  nodes;
  links;
  width;
  height;
  alpha = 1;
  alphaMin = 1e-3;
  // Cool over ~360 ticks; the full cool runs so the layout reaches a relaxed state.
  alphaDecay = 1 - Math.pow(1e-3, 1 / 360);
  alphaTarget = 0;
  velocityDecay = 0.6;
  charge;
  // Gentle gravity: just enough to keep the graph cohesive. Higher values crush
  // nodes into a dense blob and fight the repulsion that gives the graph room.
  centerStrength = 0.015;
  // Hard cap on per-tick displacement. Without it, a node deep in a dense cluster
  // can absorb a large repulsion impulse and teleport off-screen on a single tick
  // (the "jumping behind the screen" during a drag) — clamping keeps motion bounded
  // and the layout legible while still letting nodes ease into place.
  maxVelocity = 35;
  constructor(r, e, t, d, a) {
    this.nodes = r, this.links = e, this.width = t, this.height = d, this.charge = a;
  }
  // One integration step. Returns true while still cooling.
  tick() {
    this.alpha += (this.alphaTarget - this.alpha) * this.alphaDecay;
    const r = this.alpha;
    return this.applyCharge(r), this.applyLinks(r), this.applyCenter(r), this.applyCollide(), this.integrate(), this.alpha >= this.alphaMin || this.alphaTarget > 0;
  }
  // ── Barnes-Hut many-body repulsion (O(n log n)) ──────────────────────────
  applyCharge(r) {
    const e = this.nodes, t = e.length;
    if (t < 2) return;
    let d = 1 / 0, a = 1 / 0, C = -1 / 0, x = -1 / 0;
    for (let T = 0; T < t; T++) {
      const A = e[T];
      A.x < d && (d = A.x), A.x > C && (C = A.x), A.y < a && (a = A.y), A.y > x && (x = A.y);
    }
    const _ = Math.max(C - d, x - a, 1) + 1, E = { x0: d, y0: a, x1: d + _, y1: a + _, mass: 0, cx: 0, cy: 0, node: null, kids: null };
    for (let T = 0; T < t; T++) this.insert(E, e[T]);
    this.computeMass(E);
    const U = this.charge * r;
    for (let T = 0; T < t; T++) this.repel(e[T], E, U);
  }
  // Insert p into the subtree rooted at q, subdividing leaves as needed.
  insert(r, e) {
    for (; r.kids; ) r = this.kid(r, e);
    if (r.node === null) {
      r.node = e;
      return;
    }
    if (r.node === e) return;
    r.node.x === e.x && r.node.y === e.y && (e.x += (Math.random() - 0.5) * 0.5, e.y += (Math.random() - 0.5) * 0.5);
    const t = r.node;
    r.node = null, r.kids = [null, null, null, null], this.insert(this.kid(r, t), t), this.insert(this.kid(r, e), e);
  }
  // Return the child quad of q containing point p, creating it on demand.
  kid(r, e) {
    const t = (r.x0 + r.x1) / 2, d = (r.y0 + r.y1) / 2, a = e.x >= t, C = e.y >= d, x = (C ? 2 : 0) + (a ? 1 : 0);
    let _ = r.kids[x];
    return _ || (_ = {
      x0: a ? t : r.x0,
      x1: a ? r.x1 : t,
      y0: C ? d : r.y0,
      y1: C ? r.y1 : d,
      mass: 0,
      cx: 0,
      cy: 0,
      node: null,
      kids: null
    }, r.kids[x] = _), _;
  }
  computeMass(r) {
    if (!r.kids) {
      r.node && (r.mass = 1, r.cx = r.node.x, r.cy = r.node.y);
      return;
    }
    let e = 0, t = 0, d = 0;
    for (const a of r.kids)
      a && (this.computeMass(a), a.mass !== 0 && (e += a.mass, t += a.cx * a.mass, d += a.cy * a.mass));
    r.mass = e, e > 0 && (r.cx = t / e, r.cy = d / e);
  }
  repel(r, e, t) {
    if (e.mass === 0 || e.node === r) return;
    let d = e.cx - r.x, a = e.cy - r.y, C = d * d + a * a;
    C === 0 && (d = (Math.random() - 0.5) * 0.01, a = (Math.random() - 0.5) * 0.01, C = d * d + a * a);
    const x = e.x1 - e.x0;
    if (!e.kids || x * x / C < Wo) {
      const _ = C < gt ? gt : C, E = Math.sqrt(C), U = t * e.mass / _;
      r.vx -= d / E * U, r.vy -= a / E * U;
      return;
    }
    for (const _ of e.kids) _ && this.repel(r, _, t);
  }
  applyLinks(r) {
    for (const e of this.links) {
      const t = this.nodes[e.source], d = this.nodes[e.target];
      if (!t || !d) continue;
      const a = d.x - t.x, C = d.y - t.y, x = Math.sqrt(a * a + C * C) || 1e-6, _ = (x - e.distance) / x * r * e.strength, E = a * _, U = C * _;
      t.vx += E * 0.5, t.vy += U * 0.5, d.vx -= E * 0.5, d.vy -= U * 0.5;
    }
  }
  applyCenter(r) {
    const e = this.width / 2, t = this.height / 2;
    for (const d of this.nodes)
      d.vx += (e - d.x) * this.centerStrength * r, d.vy += (t - d.y) * this.centerStrength * r;
  }
  // ── Collision via uniform spatial grid (O(n) average) ────────────────────
  applyCollide() {
    const r = this.nodes, e = r.length;
    if (e < 2) return;
    let t = 0;
    for (let x = 0; x < e; x++) r[x].radius > t && (t = r[x].radius);
    const d = t * 2 + 52, a = /* @__PURE__ */ new Map(), C = (x, _) => x * 73856093 ^ _ * 19349663;
    for (let x = 0; x < e; x++) {
      const _ = Math.floor(r[x].x / d), E = Math.floor(r[x].y / d), U = C(_, E), T = a.get(U);
      T ? T.push(x) : a.set(U, [x]);
    }
    for (let x = 0; x < e; x++) {
      const _ = r[x], E = Math.floor(_.x / d), U = Math.floor(_.y / d);
      for (let T = -1; T <= 1; T++) for (let A = -1; A <= 1; A++) {
        const W = a.get(C(E + T, U + A));
        if (W)
          for (const G of W) {
            if (G <= x) continue;
            const J = r[G], F = J.x - _.x, K = J.y - _.y, m = _.radius + J.radius + 44, u = F * F + K * K;
            if (u < m * m && u > 0) {
              const b = Math.sqrt(u), I = (m - b) / b * 0.5, X = F * I, Q = K * I;
              _.x -= X, _.y -= Q, J.x += X, J.y += Q;
            }
          }
      }
    }
  }
  integrate() {
    const r = this.width / 2, e = this.height / 2, t = Math.max(this.width, this.height) * 2 + 1500, d = this.maxVelocity * (1 + this.alpha * 8);
    for (const a of this.nodes)
      a.fx != null ? (a.x = a.fx, a.vx = 0) : (a.vx *= this.velocityDecay, a.vx > d ? a.vx = d : a.vx < -d && (a.vx = -d), a.x += a.vx), a.fy != null ? (a.y = a.fy, a.vy = 0) : (a.vy *= this.velocityDecay, a.vy > d ? a.vy = d : a.vy < -d && (a.vy = -d), a.y += a.vy), Number.isFinite(a.x) || (a.x = r, a.vx = 0), Number.isFinite(a.y) || (a.y = e, a.vy = 0), a.x = Math.max(r - t, Math.min(r + t, a.x)), a.y = Math.max(e - t, Math.min(e + t, a.y));
  }
  // A final, spring-free separation pass: run the collision grid repeatedly to push
  // apart any residual node overlap the cooled simulation left behind. Independent of
  // alpha and with nothing pulling nodes back together, so even a dense seed/cluster
  // ends up cleanly spaced. Cheap (O(n) per iteration).
  resolveOverlaps(r = 60) {
    for (let e = 0; e < r; e++) this.applyCollide();
  }
  // Re-energize the layout to a one-off alpha that then cools to alphaTarget.
  reheat(r = 0.3) {
    this.alpha < r && (this.alpha = r), this.alphaTarget = 0;
  }
  // Hold the layout gently "warm" at a low alpha — used during a drag so only a
  // light, continuous relaxation follows the cursor instead of a full reheat that
  // shakes the whole graph. Pair with settle() on release to cool back down.
  warm(r = 0.1) {
    this.alphaTarget = r, this.alpha < r && (this.alpha = r);
  }
  // Stop holding warm and let the layout cool to rest.
  settle() {
    this.alphaTarget = 0;
  }
}
const Xo = ["transform"], Ko = { class: "gx-links" }, Yo = ["d"], Go = { class: "gx-nodes" }, jo = ["transform", "onMousedown", "onMouseenter", "onContextmenu", "onDblclick"], Zo = ["r"], Qo = ["fill", "stroke"], Jo = ["r", "fill", "stroke", "stroke-width"], qo = ["cx", "cy"], el = ["x", "y"], tl = ["y"], nl = /* @__PURE__ */ _e({
  __name: "GraphCanvas",
  props: {
    concepts: {},
    edges: {},
    selectedId: {},
    highlightIds: {},
    visibleIds: {},
    colors: {}
  },
  emits: ["select", "scale", "node-context", "node-dblclick"],
  setup(l, { expose: r, emit: e }) {
    const t = l;
    function d(p) {
      return !t.visibleIds || t.visibleIds.has(p);
    }
    function a(p) {
      return t.colors?.get(p.id) || Le(p);
    }
    const C = e, x = R(null), _ = R(null), E = R(0), U = R(0), T = R(1), A = R(!1);
    pe(T, (p) => C("scale", p));
    const W = R([]), G = R([]);
    let J = null, F = null, K = 0, m = "";
    const u = /* @__PURE__ */ new Map(), b = R(null), I = S(() => t.concepts.length > 220), X = S(() => {
      if (t.highlightIds.size) return new Set(t.highlightIds);
      if (b.value) {
        const p = /* @__PURE__ */ new Set([b.value]);
        for (const $ of G.value)
          $.from === b.value && p.add($.to), $.to === b.value && p.add($.from);
        return p;
      }
      return null;
    });
    function Q(p) {
      if (p.node_type === "document") return 8;
      if (p.is_root) return 22;
      const $ = (p.edge_count || 0) + (p.document_count || 0);
      return Math.max(11, Math.min(24, 11 + $ * 2));
    }
    function de() {
      const p = _.value?.getBoundingClientRect();
      return { w: p?.width || 900, h: p?.height || 640 };
    }
    function ae() {
      return t.concepts.map((p) => p.id).join("|");
    }
    function ce(p, $) {
      const k = t.concepts, j = new Map(k.map((f) => [f.id, f])), te = /* @__PURE__ */ new Map(), Z = /* @__PURE__ */ new Set();
      for (const f of t.edges) {
        if (f.edge_type !== "subtopic_of" && f.edge_type !== "categorized_as" || !j.has(f.from_node_id) || !j.has(f.to_node_id)) continue;
        const ee = te.get(f.to_node_id) || [];
        ee.push(f.from_node_id), te.set(f.to_node_id, ee), Z.add(f.from_node_id);
      }
      const ke = k.filter((f) => f.is_root || !Z.has(f.id)).map((f) => f.id), me = /* @__PURE__ */ new Map(), $e = /* @__PURE__ */ new Set(), ue = (f) => {
        const ee = me.get(f);
        if (ee !== void 0) return ee;
        if ($e.has(f)) return 1;
        $e.add(f);
        const ie = te.get(f) || [];
        let be = ie.length ? 0 : 1;
        for (const Ue of ie) be += ue(Ue);
        return be = Math.max(1, be), me.set(f, be), be;
      };
      for (const f of ke) ue(f);
      const fe = 150, Me = /* @__PURE__ */ new Map(), Te = /* @__PURE__ */ new Set(), Pe = /* @__PURE__ */ new Set();
      let ze = 0;
      const c = (f, ee, ie, be) => {
        if (Pe.has(f)) return;
        Pe.add(f), Te.add(f);
        const Ue = (ie + be) / 2, We = ee * fe, ct = ze++ * 2.399963;
        Me.set(f, { x: p + We * Math.cos(Ue) + Math.cos(ct) * 4, y: $ + We * Math.sin(Ue) + Math.sin(ct) * 4 });
        const et = te.get(f) || [];
        if (!et.length) return;
        const Ft = et.reduce((Xe, Ke) => Xe + ue(Ke), 0) || 1;
        let tt = ie;
        for (const Xe of et) {
          const Ke = (be - ie) * (ue(Xe) / Ft);
          c(Xe, ee + 1, tt, tt + Ke), tt += Ke;
        }
      };
      if (ke.length === 1)
        c(ke[0], 0, -Math.PI / 2, Math.PI * 1.5);
      else {
        const f = ke.reduce((ie, be) => ie + ue(be), 0) || 1;
        let ee = -Math.PI / 2;
        for (const ie of ke) {
          const be = Math.PI * 2 * (ue(ie) / f);
          c(ie, 1, ee, ee + be), ee += be;
        }
      }
      const o = k.filter((f) => !Te.has(f.id));
      if (o.length) {
        let f = fe;
        for (const ee of Me.values()) {
          const ie = Math.hypot(ee.x - p, ee.y - $);
          ie > f && (f = ie);
        }
        o.forEach((ee, ie) => {
          const be = ie / o.length * Math.PI * 2;
          Me.set(ee.id, { x: p + (f + fe) * Math.cos(be), y: $ + (f + fe) * Math.sin(be) });
        });
      }
      return Me;
    }
    function L() {
      const { w: p, h: $ } = de(), k = p / 2, j = $ / 2, te = t.concepts, Z = te.length, ke = ce(k, j);
      if (Z < 3) return ke;
      const me = /* @__PURE__ */ new Map();
      te.forEach((c, o) => me.set(c.id, o));
      const $e = te.map((c) => {
        const o = ke.get(c.id) || { x: k, y: j };
        return { id: c.id, x: o.x, y: o.y, vx: 0, vy: 0, fx: null, fy: null, radius: Q(c) };
      }), ue = Z > 250 ? 150 : 120, fe = Z > 250 ? -1100 : -700, Me = t.edges.filter((c) => me.has(c.from_node_id) && me.has(c.to_node_id)).map((c) => ({
        source: me.get(c.from_node_id),
        target: me.get(c.to_node_id),
        distance: c.edge_type === "subtopic_of" ? ue * 0.8 : ue,
        strength: c.edge_type === "subtopic_of" ? 0.7 : 0.3
      })), Te = new Ho($e, Me, p, $, fe), Pe = Z > 600 ? 70 : Z > 250 ? 110 : 150;
      for (let c = 0; c < Pe; c++) Te.tick();
      Te.resolveOverlaps(Z > 600 ? 50 : 80);
      const ze = /* @__PURE__ */ new Map();
      for (const c of $e) ze.set(c.id, { x: c.x, y: c.y });
      return ze;
    }
    function M(p) {
      const { w: $, h: k } = de();
      if (($ < 2 || k < 2) && K < 60) {
        K++, requestAnimationFrame(() => M(p));
        return;
      }
      K = 0;
      const j = L();
      u.clear();
      for (const [te, Z] of j) u.set(te, Z);
      ve(), p && (Ce(), requestAnimationFrame(() => Ce())), A.value = !0;
    }
    function Y() {
      m = ae(), M(!0);
    }
    function ne() {
      if (!t.concepts.length) {
        W.value = [], G.value = [], A.value = !1, m = "", u.clear();
        return;
      }
      const p = ae();
      if (p === m) {
        ve();
        return;
      }
      const $ = !m;
      m = p, lt(() => M($));
    }
    function ve() {
      W.value = t.concepts.filter((p) => d(p.id)).map((p) => {
        const $ = u.get(p.id) || { x: 0, y: 0 };
        return { id: p.id, x: $.x, y: $.y, radius: Q(p), concept: p, isDoc: p.node_type === "document" };
      }), G.value = t.edges.filter((p) => u.has(p.from_node_id) && u.has(p.to_node_id) && d(p.from_node_id) && d(p.to_node_id)).map((p) => {
        const $ = u.get(p.from_node_id), k = u.get(p.to_node_id), j = ($.x + k.x) / 2, te = ($.y + k.y) / 2, Z = k.x - $.x, ke = k.y - $.y, me = Math.hypot(Z, ke) || 1, $e = Math.min(28, me * 0.12), ue = j - ke / me * $e, fe = te + Z / me * $e;
        return {
          id: p.id,
          path: `M${$.x},${$.y} Q${ue},${fe} ${k.x},${k.y}`,
          edge_type: p.edge_type || "",
          from: p.from_node_id,
          to: p.to_node_id
        };
      });
    }
    function Ce() {
      if (!u.size) return;
      const { w: p, h: $ } = de();
      let k = 1 / 0, j = 1 / 0, te = -1 / 0, Z = -1 / 0;
      for (const fe of t.concepts) {
        if (!d(fe.id)) continue;
        const Me = u.get(fe.id);
        if (!Me) continue;
        const Te = Q(fe);
        k = Math.min(k, Me.x - Te), j = Math.min(j, Me.y - Te), te = Math.max(te, Me.x + Te), Z = Math.max(Z, Me.y + Te);
      }
      if (!Number.isFinite(k)) return;
      const ke = Math.max(64, Math.min(p, $) * 0.12);
      k -= ke, j -= ke, te += ke, Z += ke;
      const me = Math.max(te - k, 1), $e = Math.max(Z - j, 1), ue = Math.max(0.25, Math.min(p / me, $ / $e, 1.25));
      T.value = ue, E.value = (p - me * ue) / 2 - k * ue, U.value = ($ - $e * ue) / 2 - j * ue;
    }
    function Ie(p) {
      const $ = u.get(p);
      if (!$) return;
      const { w: k, h: j } = de(), te = Math.max(T.value, 1.1);
      T.value = te, E.value = k / 2 - $.x * te, U.value = j / 2 - $.y * te;
    }
    let Se = !1, P = !1, h = { x: 0, y: 0, tx: 0, ty: 0 };
    function B(p) {
      p.preventDefault();
      const $ = x.value.getBoundingClientRect(), k = p.clientX - $.left, j = p.clientY - $.top, te = p.deltaY < 0 ? 1.12 : 1 / 1.12, Z = Math.max(0.1, Math.min(6, T.value * te));
      E.value = k - (k - E.value) * (Z / T.value), U.value = j - (j - U.value) * (Z / T.value), T.value = Z;
    }
    function z(p) {
      p.button === 0 && (Se = !0, P = !1, h = { x: p.clientX, y: p.clientY, tx: E.value, ty: U.value }, window.addEventListener("mousemove", y), window.addEventListener("mouseup", D));
    }
    function y(p) {
      Se && (Math.abs(p.clientX - h.x) + Math.abs(p.clientY - h.y) > 3 && (P = !0), E.value = h.tx + (p.clientX - h.x), U.value = h.ty + (p.clientY - h.y));
    }
    function D() {
      Se && !P && C("select", null), Se = !1, window.removeEventListener("mousemove", y), window.removeEventListener("mouseup", D);
    }
    let g = null, H = !1, q = 0, le = 0;
    function xe(p, $) {
      p.button === 0 && (p.stopPropagation(), u.has($) && (g = $, H = !1, q = p.clientX, le = p.clientY, window.addEventListener("mousemove", De), window.addEventListener("mouseup", Ee)));
    }
    function De(p) {
      if (!g || !x.value) return;
      if (!H) {
        const te = p.clientX - q, Z = p.clientY - le;
        if (te * te + Z * Z < 9) return;
        H = !0;
      }
      const $ = x.value.getBoundingClientRect(), k = (p.clientX - $.left - E.value) / T.value, j = (p.clientY - $.top - U.value) / T.value;
      Number.isFinite(k) && Number.isFinite(j) && (u.set(g, { x: k, y: j }), ve());
    }
    let ge = 0;
    function Ee() {
      const p = g, $ = H;
      if (g = null, window.removeEventListener("mousemove", De), window.removeEventListener("mouseup", Ee), $ || !p) return;
      const k = Date.now();
      if (k - ge < 350) {
        ge = 0;
        return;
      }
      ge = k, C("select", t.selectedId === p ? null : p);
    }
    function Qe(p) {
      const { w: $, h: k } = de(), j = Math.max(0.1, Math.min(6, T.value * p));
      E.value = $ / 2 - ($ / 2 - E.value) * (j / T.value), U.value = k / 2 - (k / 2 - U.value) * (j / T.value), T.value = j;
    }
    function Je(p) {
      return !!X.value && !X.value.has(p);
    }
    function Ne(p) {
      const $ = ["gx-link"];
      p.edge_type === "subtopic_of" ? $.push("subtopic") : $.push("categorized");
      const k = X.value;
      return k && (k.has(p.from) && k.has(p.to) ? $.push("lit") : $.push("faded")), $;
    }
    function qe(p) {
      return !I.value || p.concept.is_root || p.id === t.selectedId || p.id === b.value;
    }
    return pe(
      () => [t.concepts, t.edges],
      () => ne(),
      { immediate: !0, deep: !1 }
    ), pe(() => t.visibleIds, () => {
      m && ve();
    }), pe(_, (p) => {
      p && !J && (J = new ResizeObserver(() => {
        t.concepts.length && (F && clearTimeout(F), F = setTimeout(() => {
          m && Ce();
        }, 120));
      }), J.observe(p)), p && t.concepts.length && !m && ne();
    }), Nt(() => {
      J?.disconnect(), F && clearTimeout(F), D(), window.removeEventListener("mousemove", De), window.removeEventListener("mouseup", Ee);
    }), r({ fit: Ce, focus: Ie, zoomBy: Qe, relayout: Y }), (p, $) => (n(), i("div", {
      ref_key: "containerRef",
      ref: _,
      class: "gx-canvas"
    }, [
      (n(), i("svg", {
        ref_key: "svgRef",
        ref: x,
        class: "gx-svg",
        onWheel: B,
        onMousedown: z,
        onContextmenu: $[1] || ($[1] = Be(() => {
        }, ["prevent"]))
      }, [
        $[2] || ($[2] = s("defs", null, [
          s("pattern", {
            id: "gx-grid",
            width: "26",
            height: "26",
            patternUnits: "userSpaceOnUse"
          }, [
            s("circle", {
              cx: "1",
              cy: "1",
              r: "1",
              class: "gx-grid-dot"
            })
          ])
        ], -1)),
        $[3] || ($[3] = s("rect", {
          class: "gx-grid-bg",
          x: "-50%",
          y: "-50%",
          width: "200%",
          height: "200%",
          fill: "url(#gx-grid)"
        }, null, -1)),
        s("g", {
          transform: `translate(${E.value},${U.value}) scale(${T.value})`,
          style: Re({ opacity: A.value ? 1 : 0, transition: "opacity .35s ease" })
        }, [
          s("g", Ko, [
            (n(!0), i(oe, null, he(G.value, (k) => (n(), i("path", {
              key: k.id,
              d: k.path,
              class: we(Ne(k))
            }, null, 10, Yo))), 128))
          ]),
          s("g", Go, [
            (n(!0), i(oe, null, he(W.value, (k) => (n(), i("g", {
              key: k.id,
              transform: `translate(${k.x},${k.y})`,
              class: we(["gx-node", { dim: Je(k.id), sel: k.id === l.selectedId, hov: k.id === b.value }]),
              onMousedown: (j) => xe(j, k.id),
              onMouseenter: (j) => b.value = k.id,
              onMouseleave: $[0] || ($[0] = (j) => b.value = null),
              onContextmenu: Be((j) => C("node-context", { id: k.id, x: j.clientX, y: j.clientY }), ["prevent", "stop"]),
              onDblclick: Be((j) => C("node-dblclick", k.id), ["stop"])
            }, [
              k.id === l.selectedId ? (n(), i("circle", {
                key: 0,
                r: k.radius + 7,
                class: "gx-halo",
                style: Re({ stroke: a(k.concept).fill })
              }, null, 12, Zo)) : O("", !0),
              k.isDoc ? (n(), i("rect", {
                key: 1,
                x: -8,
                y: -6,
                width: "16",
                height: "12",
                rx: "3",
                fill: a(k.concept).fill,
                stroke: a(k.concept).stroke,
                "stroke-width": "1.5",
                class: "gx-shape"
              }, null, 8, Qo)) : (n(), i("circle", {
                key: 2,
                r: k.radius,
                fill: a(k.concept).fill,
                stroke: a(k.concept).stroke,
                "stroke-width": k.concept.is_root ? 3 : 2,
                class: "gx-shape"
              }, null, 8, Jo)),
              !k.isDoc && (k.concept.document_count || 0) > 0 ? (n(), i(oe, { key: 3 }, [
                s("circle", {
                  cx: k.radius * 0.72,
                  cy: -k.radius * 0.72,
                  r: "7.5",
                  class: "gx-badge-bg"
                }, null, 8, qo),
                s("text", {
                  x: k.radius * 0.72,
                  y: -k.radius * 0.72,
                  "text-anchor": "middle",
                  "dominant-baseline": "central",
                  class: "gx-badge-txt"
                }, N(k.concept.document_count), 9, el)
              ], 64)) : O("", !0),
              qe(k) ? (n(), i("text", {
                key: 4,
                y: k.isDoc ? 20 : k.radius + 15,
                "text-anchor": "middle",
                class: we(["gx-label", { root: k.concept.is_root }])
              }, N(v(jt)(k.concept.label, k.isDoc ? 26 : 24)), 11, tl)) : O("", !0)
            ], 42, jo))), 128))
          ])
        ], 12, Xo)
      ], 544))
    ], 512));
  }
}), ol = { class: "gx-ins-id" }, ll = { class: "gx-ins-name" }, sl = { class: "gx-ins-body" }, al = { class: "gx-ins-stats" }, il = {
  key: 0,
  class: "gx-stat"
}, cl = {
  key: 1,
  class: "gx-stat"
}, rl = {
  key: 1,
  class: "gx-rel-group"
}, ul = { class: "gx-rel-title" }, dl = { class: "kc-refs" }, vl = ["onClick"], fl = { class: "kc-ref-label" }, pl = {
  key: 0,
  class: "gx-rel-group"
}, gl = { class: "gx-rel-title" }, ml = ["onClick"], hl = { class: "gx-rel-kind" }, bl = { class: "gx-rel-label" }, yl = {
  key: 1,
  class: "gx-rel-group"
}, kl = { class: "gx-rel-title" }, xl = ["onClick"], wl = { class: "gx-rel-kind" }, _l = { class: "gx-rel-label" }, $l = {
  key: 3,
  class: "gx-ins-loading"
}, Cl = {
  key: 4,
  class: "gx-ins-content"
}, Il = {
  key: 0,
  class: "gx-ins-doc-t"
}, Ml = ["content-type", "source"], Sl = {
  key: 0,
  class: "gx-ins-clamp-fade",
  "aria-hidden": "true"
}, Rl = ["aria-expanded"], Ol = {
  key: 5,
  class: "gx-ins-empty"
}, mt = "kb10:inspect:width", Tl = 320, Dl = 860, El = 560, Fl = /* @__PURE__ */ _e({
  __name: "GraphInspector",
  props: {
    kbId: {},
    concept: {},
    edges: {},
    labelOf: { type: Function },
    colorOf: { type: Function },
    originalOpen: { type: Boolean }
  },
  emits: ["select", "close", "original-available", "toggle-original"],
  setup(l, { emit: r }) {
    const e = l, t = r, d = S(() => e.colorOf?.(e.concept.id) || Le(e.concept).fill);
    function a(h) {
      return e.colorOf?.(h) || Le({}).fill;
    }
    const C = S(() => e.concept.node_type === "document"), x = S(() => e.edges.filter((h) => h.from_node_id === e.concept.id).map((h) => ({ id: h.id, kind: dt[h.edge_type || ""] || h.edge_type || "related", otherId: h.to_node_id, label: h.to_label || e.labelOf(h.to_node_id) }))), _ = S(() => e.edges.filter((h) => h.to_node_id === e.concept.id).map((h) => ({ id: h.id, kind: dt[h.edge_type || ""] || h.edge_type || "related", otherId: h.from_node_id, label: h.from_label || e.labelOf(h.from_node_id) }))), E = S(() => x.value.length + _.value.length), U = S(() => C.value ? Zt(e.concept.id, e.edges).map((h) => ({ id: h.id, label: h.label || e.labelOf(h.id) })) : []), T = S(() => {
      if (C.value) return [e.concept.id];
      const h = [];
      for (const B of e.edges)
        B.edge_type === "categorized_as" && B.to_node_id === e.concept.id && h.push(B.from_node_id);
      return h;
    }), A = R(!1), W = R([]), G = R(""), J = S(() => W.value.find((h) => kt(h.origMime)) || null), F = S(() => G.value ? { text: G.value, label: "Summary", icon: "tabler:file-description" } : e.concept.description ? { text: e.concept.description, label: "Description", icon: "tabler:align-left" } : null);
    async function K(h) {
      try {
        const { data: B } = await Oe.get(`/api/v1/kb10/${e.kbId}/browse?node_id=${encodeURIComponent(h)}`);
        if (!B?.success || !B.node) return null;
        const z = B.node, y = String(z.content || "");
        if (!y.trim()) return null;
        const D = z.metadata || {}, g = String(D.original_mime_type || D.source_mime || ""), H = !!yt(D);
        return {
          id: h,
          title: D.title || D.filename || D.original_filename || e.labelOf(h),
          content: y,
          contentType: z.content_type || "text/markdown",
          origMime: H ? g : "",
          sourceUrl: `/api/v1/kb10/${e.kbId}/nodes/${encodeURIComponent(h)}/source`
        };
      } catch {
        return null;
      }
    }
    async function m(h) {
      try {
        const { data: B } = await Oe.get(`/api/v1/kb10/${e.kbId}/browse?parent_id=${encodeURIComponent(h)}&include_content=true&limit=200`);
        if (!B?.success) return "";
        const z = B.nodes?.find((y) => y.node_type === "summary");
        return String(z?.content || "");
      } catch {
        return "";
      }
    }
    let u = 0;
    async function b() {
      const h = ++u;
      W.value = [], G.value = "", ne.value = !1, ve.value = !1;
      const B = T.value;
      if (B.length) {
        A.value = !0;
        try {
          const z = await Promise.all(B.map(K));
          if (h !== u) return;
          if (W.value = z.filter((y) => y != null), C.value) {
            const y = await m(e.concept.id);
            if (h !== u) return;
            G.value = y;
          }
        } finally {
          h === u && (A.value = !1);
        }
      }
    }
    pe(J, (h) => {
      t("original-available", h ? { contentType: h.origMime, sourceUrl: h.sourceUrl, title: h.title } : null);
    }, { immediate: !0 });
    function I(h) {
      return Math.max(Tl, Math.min(Dl, h));
    }
    function X() {
      const h = Number(localStorage.getItem(mt));
      return Number.isFinite(h) && h > 0 ? I(h) : 430;
    }
    const Q = R(X()), de = R(null), ae = R(!1);
    function ce(h) {
      const B = de.value;
      if (!B) return;
      const z = B.getBoundingClientRect();
      Q.value = I(z.right - h.clientX);
    }
    function L() {
      ae.value = !1, window.removeEventListener("pointermove", ce), window.removeEventListener("pointerup", L), localStorage.setItem(mt, String(Math.round(Q.value)));
    }
    function M(h) {
      h.preventDefault(), ae.value = !0, window.addEventListener("pointermove", ce), window.addEventListener("pointerup", L);
    }
    const Y = R(null), ne = R(!1), ve = R(!1);
    function Ce() {
      const h = Y.value;
      if (!h) {
        ve.value = !1;
        return;
      }
      ve.value = h.scrollHeight - El > 24;
    }
    let Ie = null;
    function Se() {
      Ie?.disconnect();
      const h = Y.value;
      h && (Ie = new ResizeObserver(() => Ce()), Ie.observe(h), lt(Ce));
    }
    const P = S(() => ve.value && !ne.value);
    return pe([W, A], () => {
      A.value || lt(Se);
    }), pe(() => e.concept.id, b, { immediate: !0 }), it(() => {
      Ie?.disconnect(), L();
    }), (h, B) => (n(), i("aside", {
      ref_key: "asideRef",
      ref: de,
      class: we(["gx-inspect", { dragging: ae.value }]),
      style: Re({ width: Q.value + "px" })
    }, [
      s("div", {
        class: "gx-ins-resizer",
        role: "separator",
        "aria-orientation": "vertical",
        "aria-label": "Resize inspector",
        onPointerdown: M
      }, [...B[3] || (B[3] = [
        s("span", { class: "gx-ins-resizer-grip" }, null, -1)
      ])], 32),
      s("header", {
        class: "gx-ins-h",
        style: Re({ "--accent": d.value })
      }, [
        B[4] || (B[4] = s("span", { class: "gx-ins-dot" }, null, -1)),
        s("div", ol, [
          s("h3", ll, N(l.concept.label), 1),
          J.value ? (n(), re(v(St), {
            key: 0,
            class: we(["gx-ins-orig-btn", { on: l.originalOpen }]),
            label: l.originalOpen ? "Hide original" : "View original",
            onOpen: B[0] || (B[0] = (z) => t("toggle-original"))
          }, null, 8, ["class", "label"])) : O("", !0)
        ]),
        s("button", {
          class: "gx-ins-x",
          "aria-label": "Close",
          onClick: B[1] || (B[1] = (z) => t("close"))
        }, [
          w(v(V), { icon: "tabler:x" })
        ])
      ], 4),
      s("div", sl, [
        s("div", al, [
          l.concept.document_count ? (n(), i("div", il, [
            w(v(V), { icon: "tabler:files" }),
            s("span", null, N(l.concept.document_count) + " linked", 1)
          ])) : O("", !0),
          E.value ? (n(), i("div", cl, [
            w(v(V), { icon: "tabler:arrows-split-2" }),
            B[5] || (B[5] = s("span", null, "relations", -1)),
            w(v(sn), { value: E.value }, null, 8, ["value"])
          ])) : O("", !0)
        ]),
        F.value ? (n(), re(v(fn), {
          key: l.concept.id,
          icon: F.value.icon,
          label: F.value.label,
          text: F.value.text,
          collapsible: ""
        }, null, 8, ["icon", "label", "text"])) : O("", !0),
        U.value.length ? (n(), i("section", rl, [
          s("div", ul, [
            w(v(V), { icon: "tabler:link" }),
            B[6] || (B[6] = se("Filed under", -1))
          ]),
          s("div", dl, [
            (n(!0), i(oe, null, he(U.value, (z) => (n(), i("button", {
              key: z.id,
              class: "kc-ref",
              onClick: (y) => t("select", z.id)
            }, [
              s("span", {
                class: "kc-ref-dot",
                style: Re({ background: a(z.id) })
              }, null, 4),
              s("span", fl, N(z.label), 1),
              w(v(V), {
                class: "kc-ref-go",
                icon: "tabler:arrow-up-right"
              })
            ], 8, vl))), 128))
          ])
        ])) : O("", !0),
        C.value ? O("", !0) : (n(), i(oe, { key: 2 }, [
          x.value.length ? (n(), i("section", pl, [
            s("div", gl, [
              w(v(V), { icon: "tabler:arrow-up-right" }),
              B[7] || (B[7] = se("Relates to", -1))
            ]),
            (n(!0), i(oe, null, he(x.value, (z) => (n(), i("button", {
              key: z.id,
              class: "gx-rel-item",
              onClick: (y) => t("select", z.otherId)
            }, [
              s("span", hl, N(z.kind), 1),
              s("span", bl, N(z.label), 1),
              w(v(V), {
                class: "gx-rel-go",
                icon: "tabler:chevron-right"
              })
            ], 8, ml))), 128))
          ])) : O("", !0),
          _.value.length ? (n(), i("section", yl, [
            s("div", kl, [
              w(v(V), { icon: "tabler:arrow-down-left" }),
              B[8] || (B[8] = se("Referenced by", -1))
            ]),
            (n(!0), i(oe, null, he(_.value, (z) => (n(), i("button", {
              key: z.id,
              class: "gx-rel-item",
              onClick: (y) => t("select", z.otherId)
            }, [
              s("span", wl, N(z.kind), 1),
              s("span", _l, N(z.label), 1),
              w(v(V), {
                class: "gx-rel-go",
                icon: "tabler:chevron-right"
              })
            ], 8, xl))), 128))
          ])) : O("", !0)
        ], 64)),
        A.value ? (n(), i("div", $l, [
          w(v(V), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          B[9] || (B[9] = s("span", null, "Loading content…", -1))
        ])) : W.value.length ? (n(), i("section", Cl, [
          s("div", {
            class: we(["gx-ins-clamp", { clamped: P.value }])
          }, [
            s("div", {
              ref_key: "contentRef",
              ref: Y,
              class: "gx-ins-clamp-inner"
            }, [
              (n(!0), i(oe, null, he(W.value, (z) => (n(), i("div", {
                key: z.id,
                class: "gx-ins-doc"
              }, [
                W.value.length > 1 ? (n(), i("div", Il, N(z.title), 1)) : O("", !0),
                s("wc-resource-view", {
                  class: "gx-ins-rv",
                  "content-type": z.contentType,
                  source: z.content
                }, null, 8, Ml)
              ]))), 128))
            ], 512),
            P.value ? (n(), i("div", Sl)) : O("", !0)
          ], 2),
          ve.value ? (n(), i("button", {
            key: 0,
            type: "button",
            class: "gx-ins-more",
            "aria-expanded": ne.value,
            onClick: B[2] || (B[2] = (z) => ne.value = !ne.value)
          }, [
            w(v(V), {
              icon: ne.value ? "tabler:chevron-up" : "tabler:chevron-down",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            se(" " + N(ne.value ? "Show less" : "Show more"), 1)
          ], 8, Rl)) : O("", !0)
        ])) : O("", !0),
        !A.value && !F.value && !W.value.length && !U.value.length && !x.value.length && !_.value.length ? (n(), i("div", Ol, [
          w(v(V), { icon: "tabler:circle-dashed" }),
          B[10] || (B[10] = s("span", null, "An isolated concept with no extracted relations or content yet.", -1))
        ])) : O("", !0)
      ])
    ], 6));
  }
}), Ll = ["aria-label", "aria-expanded", "title"], Nl = { key: 0 }, Bl = {
  key: 0,
  class: "gx-legend-body"
}, Ul = { class: "gx-legend-row" }, Al = { class: "gx-legend-row" }, Pl = /* @__PURE__ */ _e({
  __name: "GraphLegend",
  setup(l) {
    const r = R(!1);
    return (e, t) => (n(), i("div", {
      class: we(["gx-legend", { collapsed: !r.value }])
    }, [
      s("button", {
        type: "button",
        class: "gx-legend-toggle",
        "aria-label": r.value ? "Hide legend" : "Show legend",
        "aria-expanded": r.value,
        title: r.value ? "Hide legend" : "Show legend",
        onClick: t[0] || (t[0] = (d) => r.value = !r.value)
      }, [
        w(v(V), {
          icon: r.value ? "tabler:chevron-down" : "tabler:list-details"
        }, null, 8, ["icon"]),
        r.value ? O("", !0) : (n(), i("span", Nl, "Legend"))
      ], 8, Ll),
      r.value ? (n(), i("div", Bl, [
        t[3] || (t[3] = s("div", { class: "gx-legend-row" }, [
          s("span", { class: "gx-legend-mark gx-legend-cluster" }),
          se(" Color = topic cluster ")
        ], -1)),
        s("div", Ul, [
          s("span", {
            class: "gx-legend-mark",
            style: Re({ background: v(vt).root.fill })
          }, null, 4),
          t[1] || (t[1] = se(" Root concept ", -1))
        ]),
        s("div", Al, [
          s("span", {
            class: "gx-legend-mark doc",
            style: Re({ background: v(vt).document.fill })
          }, null, 4),
          t[2] || (t[2] = se(" Source document ", -1))
        ]),
        t[4] || (t[4] = Bt('<div class="gx-legend-sep"></div><div class="gx-legend-row"><span class="gx-legend-line subtopic"></span>subtopic</div><div class="gx-legend-row"><span class="gx-legend-line categorized"></span>categorized</div>', 3))
      ])) : O("", !0)
    ], 2));
  }
}), zl = { class: "gx-controls" }, Vl = { class: "gx-ctrl-read" }, Wl = /* @__PURE__ */ _e({
  __name: "GraphControls",
  props: {
    scale: {}
  },
  emits: ["zoom-in", "zoom-out", "fit"],
  setup(l, { emit: r }) {
    const e = r;
    return (t, d) => (n(), i("div", zl, [
      s("button", {
        class: "gx-ctrl",
        type: "button",
        title: "Zoom in",
        "aria-label": "Zoom in",
        onClick: d[0] || (d[0] = (a) => e("zoom-in"))
      }, [
        w(v(V), { icon: "tabler:plus" })
      ]),
      s("div", Vl, N(Math.round(l.scale * 100)) + "%", 1),
      s("button", {
        class: "gx-ctrl",
        type: "button",
        title: "Zoom out",
        "aria-label": "Zoom out",
        onClick: d[1] || (d[1] = (a) => e("zoom-out"))
      }, [
        w(v(V), { icon: "tabler:minus" })
      ]),
      s("button", {
        class: "gx-ctrl fit",
        type: "button",
        title: "Fit to view",
        "aria-label": "Fit to view",
        onClick: d[2] || (d[2] = (a) => e("fit"))
      }, [
        w(v(V), { icon: "tabler:focus-centered" })
      ])
    ]));
  }
}), Hl = { class: "gx-display" }, Xl = ["title"], Kl = ["max", "value"], Yl = { class: "gx-display-lvl" }, Gl = { class: "gx-display-lvl-max" }, jl = ["aria-checked", "title"], Zl = /* @__PURE__ */ _e({
  __name: "GraphDisplayControls",
  props: {
    level: {},
    maxLevel: {},
    conceptsOnly: { type: Boolean },
    hiddenCount: {},
    focused: { type: Boolean }
  },
  emits: ["update:level", "toggle-concepts", "reset"],
  setup(l, { emit: r }) {
    const e = r;
    return (t, d) => (n(), i("div", Hl, [
      l.maxLevel > 1 ? (n(), i("div", {
        key: 0,
        class: "gx-display-slider",
        title: `Showing ${l.level} of ${l.maxLevel} levels`
      }, [
        w(v(V), {
          class: "gx-display-ic",
          icon: "tabler:stack-2",
          "aria-hidden": "true"
        }),
        s("input", {
          class: "gx-range",
          type: "range",
          min: "1",
          max: l.maxLevel,
          value: l.level,
          "aria-label": "Graph depth",
          onInput: d[0] || (d[0] = (a) => e("update:level", Number(a.target.value)))
        }, null, 40, Kl),
        s("span", Yl, [
          se(N(l.level), 1),
          s("span", Gl, "/" + N(l.maxLevel), 1)
        ]),
        d[3] || (d[3] = s("span", {
          class: "gx-display-div",
          "aria-hidden": "true"
        }, null, -1))
      ], 8, Xl)) : O("", !0),
      s("button", {
        class: "gx-display-row",
        role: "switch",
        "aria-checked": l.conceptsOnly,
        title: l.conceptsOnly ? "Show document nodes" : "Hide document nodes — concepts only",
        onClick: d[1] || (d[1] = (a) => e("toggle-concepts"))
      }, [
        w(v(V), {
          icon: l.conceptsOnly ? "tabler:files-off" : "tabler:files",
          class: "gx-display-ic",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        d[5] || (d[5] = s("span", { class: "gx-display-label" }, "Concepts only", -1)),
        s("span", {
          class: we(["gx-display-sw", { on: l.conceptsOnly }])
        }, [...d[4] || (d[4] = [
          s("span", { class: "gx-display-knob" }, null, -1)
        ])], 2)
      ], 8, jl),
      l.hiddenCount || l.focused || l.level < l.maxLevel ? (n(), i(oe, { key: 1 }, [
        d[7] || (d[7] = s("span", {
          class: "gx-display-div",
          "aria-hidden": "true"
        }, null, -1)),
        s("button", {
          class: "gx-display-reset",
          title: "Show every node and clear branch isolation",
          onClick: d[2] || (d[2] = (a) => e("reset"))
        }, [
          w(v(V), {
            icon: "tabler:arrow-back-up",
            "aria-hidden": "true"
          }),
          d[6] || (d[6] = s("span", null, "Reset", -1))
        ])
      ], 64)) : O("", !0)
    ]));
  }
});
function He(l) {
  return l !== null && typeof l == "object" && !Array.isArray(l);
}
function ht(l) {
  const r = He(l) ? l : { message: String(l) }, e = r.response, t = He(e) && e.status === 401 ? "auth-expired" : "other";
  Ve.handleError(t, r);
}
const Ql = { class: "kb-railtop" }, Jl = { class: "kb-railtop-acts" }, ql = {
  key: 0,
  class: "kx-main-scroll"
}, es = {
  key: 1,
  class: "gx-canvas-wrap"
}, ts = { class: "gx-botleft" }, ns = {
  key: 0,
  class: "gx-focusbar"
}, os = ["title"], ls = { class: "gx-focusbar-name" }, ss = {
  key: 0,
  class: "gx-sparse"
}, as = { class: "gx-treat" }, is = { class: "gx-treat-check" }, cs = { class: "ap-field" }, rs = ["value"], us = { class: "ap-field" }, ds = { class: "gx-treat-actions" }, vs = /* @__PURE__ */ _e({
  __name: "GraphView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    loading: { type: Boolean }
  },
  emits: ["select", "changed", "reload"],
  setup(l, { emit: r }) {
    const e = l, t = r, { navWidth: d, railRef: a, navDragging: C, onStart: x } = Et(), _ = R(null), E = R(1), U = /* @__PURE__ */ new Set(), T = S(() => {
      const c = /* @__PURE__ */ new Map();
      for (const o of e.concepts) c.set(o.id, o);
      return c;
    }), A = S(() => e.selectedId && T.value.get(e.selectedId) || null), W = S(() => {
      const c = /* @__PURE__ */ new Map();
      for (const o of e.concepts) c.set(o.id, o.label || o.id.slice(0, 8));
      return c;
    });
    function G(c) {
      return W.value.get(c) || c.slice(0, 8);
    }
    const J = S(() => Qt(e.concepts, e.edges));
    function F(c) {
      return J.value.get(c)?.fill || Le({}).fill;
    }
    const K = S(() => {
      const c = /* @__PURE__ */ new Map();
      for (const o of e.edges)
        (o.edge_type === "subtopic_of" || o.edge_type === "categorized_as") && T.value.has(o.from_node_id) && T.value.has(o.to_node_id) && c.set(o.from_node_id, o.to_node_id);
      return c;
    }), m = S(() => {
      const c = /* @__PURE__ */ new Map();
      for (const o of e.edges) {
        if (o.from_node_id === o.to_node_id) continue;
        const f = c.get(o.to_node_id) || [];
        f.push(o.from_node_id), c.set(o.to_node_id, f);
      }
      return c;
    });
    function u(c) {
      const o = /* @__PURE__ */ new Set([c]), f = [c];
      for (; f.length; ) {
        const ee = f.pop();
        for (const ie of m.value.get(ee) || [])
          o.has(ie) || (o.add(ie), f.push(ie));
      }
      return o;
    }
    const b = S(() => {
      const c = /* @__PURE__ */ new Map(), o = K.value, f = (ee, ie) => {
        const be = c.get(ee);
        if (be !== void 0) return be;
        const Ue = o.get(ee);
        if (Ue === void 0 || ie.has(ee))
          return c.set(ee, 0), 0;
        ie.add(ee);
        const We = f(Ue, ie) + 1;
        return c.set(ee, We), We;
      };
      for (const ee of e.concepts) f(ee.id, /* @__PURE__ */ new Set());
      return c;
    }), I = S(() => L.value ? b.value.get(L.value) ?? 0 : 0);
    function X(c) {
      return (b.value.get(c) ?? 0) - I.value;
    }
    const Q = S(() => {
      let c = 1;
      const o = Ie.value;
      for (const f of e.concepts) {
        if (o && !o.has(f.id)) continue;
        const ee = X(f.id);
        ee > c && (c = ee);
      }
      return c;
    }), de = R(99), ae = S(() => Math.min(de.value, Q.value)), ce = R(/* @__PURE__ */ new Set()), L = R(null), M = R(!1);
    function Y(c) {
      de.value = c;
    }
    function ne(c) {
      const o = new Set(ce.value);
      o.add(c), ce.value = o, e.selectedId && o.has(e.selectedId) && t("select", "");
    }
    function ve(c) {
      const o = new Set(ce.value);
      for (const f of u(c)) o.add(f);
      ce.value = o, e.selectedId && o.has(e.selectedId) && t("select", "");
    }
    const Ce = S(() => L.value && e.concepts.find((c) => c.id === L.value) || null), Ie = S(() => L.value ? u(L.value) : null);
    function Se(c) {
      L.value = L.value === c ? null : c, L.value && t("select", c);
    }
    function P(c) {
      L.value = c, t("select", c);
    }
    function h() {
      if (!L.value) return;
      const c = K.value.get(L.value);
      c && T.value.has(c) && !T.value.get(c)?.is_root ? (L.value = c, t("select", c)) : L.value = null;
    }
    const B = S(() => {
      if (!L.value) return "";
      const c = K.value.get(L.value), o = c ? T.value.get(c) : null;
      return o && !o.is_root ? o.label || "parent" : "all";
    });
    function z() {
      L.value = null;
    }
    function y() {
      ce.value = /* @__PURE__ */ new Set(), L.value = null, de.value = 99, M.value = !1;
    }
    pe(L, () => {
      de.value = 99;
    });
    const D = S(() => {
      const c = Ie.value;
      if (!c && !M.value && !ce.value.size && ae.value >= Q.value) return null;
      const o = /* @__PURE__ */ new Set();
      for (const f of e.concepts)
        c && !c.has(f.id) || X(f.id) > ae.value || M.value && f.node_type === "document" || ce.value.has(f.id) || o.add(f.id);
      return o;
    });
    function g(c) {
      t("select", c), _.value?.focus(c);
    }
    const H = R({
      open: !1,
      x: 0,
      y: 0,
      concept: null
    }), q = S(() => {
      const c = H.value.concept;
      if (!c) return [];
      const o = [
        { id: "open", label: "Open", icon: "tabler:arrow-right" },
        { id: "isolate", label: L.value === c.id ? "Clear isolation" : "Isolate branch", icon: "tabler:focus-2" },
        { id: "hide", label: "Hide node", icon: "tabler:eye-off" },
        { id: "hide-branch", label: "Hide branch", icon: "tabler:binary-tree" }
      ];
      return c.node_type !== "document" && o.push(
        { id: "sep", divider: !0 },
        { id: "add", label: "Add child", icon: "tabler:plus" },
        { id: "rename", label: "Rename", icon: "tabler:pencil" },
        { id: "move", label: "Move to…", icon: "tabler:arrow-up-right", disabled: !!c.is_root },
        { id: "delete", label: "Delete", icon: "tabler:trash", danger: !0, disabled: !!c.is_root }
      ), o;
    });
    function le(c, o, f) {
      H.value = { open: !0, x: o, y: f, concept: c };
    }
    function xe(c) {
      const o = T.value.get(c.id);
      o && le(o, c.x, c.y);
    }
    function De(c) {
      const o = H.value.concept;
      if (o)
        switch (c) {
          case "open":
            g(o.id);
            break;
          case "isolate":
            Se(o.id);
            break;
          case "hide":
            ne(o.id);
            break;
          case "hide-branch":
            ve(o.id);
            break;
          default:
            Ee.value = o, ge.value = c;
            break;
        }
    }
    const ge = R(""), Ee = R(null), Qe = S(() => ({ add: "Add child concept", rename: "Rename concept", move: "Move concept", delete: "Delete concept" })[ge.value] || "");
    function Je(c) {
      ge.value = "", c && t("select", c), t("changed");
    }
    const Ne = R(!1);
    function qe(c) {
      Ne.value = !1;
      const o = c.parent_id || c.id;
      o && e.concepts.some((f) => f.id === o) && g(o);
    }
    const p = S(() => e.selectedId ? e.edges.filter((c) => c.from_node_id === e.selectedId || c.to_node_id === e.selectedId) : []), $ = R(null), k = R(null);
    pe(() => e.selectedId, () => {
      $.value = null, k.value = null;
    });
    function j() {
      if ($.value) {
        $.value = null;
        return;
      }
      k.value && ($.value = k.value);
    }
    const te = S(() => e.concepts.length > 0 && e.concepts.length < 2), Z = R(null);
    function ke() {
      t("changed");
    }
    const me = R(!1), $e = R("class:fast"), ue = R(""), fe = R(!1);
    async function Me() {
      if (e.kbId)
        try {
          const { data: c } = await Oe.get(`/api/v1/knowledge/${e.kbId}`);
          if (!He(c)) return;
          const o = He(c.knowledge_base) && c.knowledge_base.config || c.config, f = He(o) ? o : {};
          me.value = f.treatment_enabled === !0, typeof f.treatment_model == "string" && f.treatment_model && ($e.value = f.treatment_model), typeof f.treatment_prompt == "string" && (ue.value = f.treatment_prompt);
        } catch {
        }
    }
    async function Te() {
      if (!(!e.kbId || fe.value)) {
        fe.value = !0;
        try {
          await Oe.put(`/api/v1/knowledge/${e.kbId}`, { config: {
            treatment_enabled: me.value,
            treatment_model: $e.value,
            treatment_prompt: ue.value
          } });
          try {
            Ve?.toast?.("Merge settings saved");
          } catch {
          }
        } catch (c) {
          try {
            ht(c);
          } catch {
          }
        } finally {
          fe.value = !1;
        }
      }
    }
    async function Pe() {
      if (!(!e.kbId || fe.value)) {
        fe.value = !0;
        try {
          await Oe.post(`/api/v1/knowledge/${e.kbId}/treatment`, {});
          try {
            Ve?.toast?.("Merge started — duplicate concepts will be merged.");
          } catch {
          }
        } catch (c) {
          try {
            ht(c);
          } catch {
          }
        } finally {
          fe.value = !1;
        }
      }
    }
    function ze(c) {
      const o = c && (c.detail ?? (c.target && c.target.value));
      typeof o == "string" && o && ($e.value = o);
    }
    return bt(() => {
      st("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      }), st("wc-model-picker", { timeoutMs: 1e4 }).catch(() => {
      }), Me();
    }), pe(() => e.kbId, () => {
      ce.value = /* @__PURE__ */ new Set(), L.value = null, de.value = 99, M.value = !1, Me();
    }), (c, o) => (n(), i("div", {
      ref_key: "railRef",
      ref: a,
      class: we(["gx", { "wk-dragging": v(C) }]),
      style: Re({ "--kx-rail-width": v(d) + "px" })
    }, [
      l.concepts.length ? (n(), re(v(wt), { key: 0 }, {
        rail: ye(() => [
          s("div", Ql, [
            s("div", Jl, [
              w(v(Fe), {
                icon: "tabler:search",
                label: "Search",
                active: Ne.value,
                onClick: o[0] || (o[0] = (f) => Ne.value = !Ne.value)
              }, null, 8, ["active"]),
              w(v(Fe), {
                icon: "tabler:plus",
                label: "Add content",
                active: Z.value === "add",
                onClick: o[1] || (o[1] = (f) => Z.value = "add")
              }, null, 8, ["active"]),
              w(v(Fe), {
                icon: "tabler:wand",
                label: "Merge duplicate concepts",
                active: Z.value === "treatment",
                onClick: o[2] || (o[2] = (f) => Z.value = "treatment")
              }, null, 8, ["active"]),
              w(v(Fe), {
                icon: "tabler:refresh",
                label: "Refresh",
                disabled: l.loading,
                spin: l.loading,
                onClick: o[3] || (o[3] = (f) => t("reload"))
              }, null, 8, ["disabled", "spin"])
            ])
          ]),
          w(Ot, {
            concepts: l.concepts,
            edges: l.edges,
            "selected-id": l.selectedId,
            onSelect: g,
            onContext: o[4] || (o[4] = (f) => le(f.concept, f.x, f.y))
          }, null, 8, ["concepts", "edges", "selected-id"]),
          s("div", {
            class: "wn-resizer",
            role: "separator",
            "aria-orientation": "vertical",
            "aria-label": "Resize navigation",
            onPointerdown: o[5] || (o[5] = //@ts-ignore
            (...f) => v(x) && v(x)(...f))
          }, [...o[26] || (o[26] = [
            s("span", { class: "wn-resizer-grip" }, null, -1)
          ])], 32)
        ]),
        default: ye(() => [
          Ne.value ? (n(), i("div", ql, [
            w(v(_t), {
              "kb-id": l.kbId,
              layout: "panel",
              ask: "",
              onOpen: qe,
              onClose: o[6] || (o[6] = (f) => Ne.value = !1)
            }, null, 8, ["kb-id"])
          ])) : (n(), i("div", es, [
            w(nl, {
              ref_key: "canvasRef",
              ref: _,
              concepts: l.concepts,
              edges: l.edges,
              "visible-ids": D.value,
              colors: J.value,
              "selected-id": l.selectedId || null,
              "highlight-ids": v(U),
              onSelect: o[7] || (o[7] = (f) => t("select", f || "")),
              onScale: o[8] || (o[8] = (f) => E.value = f),
              onNodeContext: xe,
              onNodeDblclick: P
            }, null, 8, ["concepts", "edges", "visible-ids", "colors", "selected-id", "highlight-ids"]),
            s("div", ts, [
              w(Pl),
              w(Zl, {
                level: ae.value,
                "max-level": Q.value,
                "concepts-only": M.value,
                "hidden-count": ce.value.size,
                focused: !!L.value,
                "onUpdate:level": Y,
                onToggleConcepts: o[9] || (o[9] = (f) => M.value = !M.value),
                onReset: y
              }, null, 8, ["level", "max-level", "concepts-only", "hidden-count", "focused"])
            ]),
            w(Wl, {
              scale: E.value,
              onZoomIn: o[10] || (o[10] = (f) => _.value?.zoomBy(1.25)),
              onZoomOut: o[11] || (o[11] = (f) => _.value?.zoomBy(0.8)),
              onFit: o[12] || (o[12] = (f) => _.value?.fit())
            }, null, 8, ["scale"]),
            w(Ye, { name: "gx-ins-fade" }, {
              default: ye(() => [
                Ce.value ? (n(), i("div", ns, [
                  s("button", {
                    class: "gx-focusbar-up",
                    title: `Back to ${B.value}`,
                    onClick: h
                  }, [
                    w(v(V), {
                      icon: "tabler:arrow-up",
                      "aria-hidden": "true"
                    })
                  ], 8, os),
                  w(v(V), {
                    class: "gx-focusbar-ic",
                    icon: "tabler:focus-2",
                    "aria-hidden": "true"
                  }),
                  s("span", ls, N(Ce.value.label || "concept"), 1),
                  s("button", {
                    class: "gx-focusbar-x",
                    title: "Show the whole graph",
                    onClick: z
                  }, [
                    w(v(V), {
                      icon: "tabler:x",
                      "aria-hidden": "true"
                    })
                  ])
                ])) : O("", !0)
              ]),
              _: 1
            }),
            w(Ye, { name: "gx-ins-fade" }, {
              default: ye(() => [
                A.value ? (n(), re(Fl, {
                  key: 0,
                  "kb-id": l.kbId,
                  concept: A.value,
                  edges: p.value,
                  "label-of": G,
                  "color-of": F,
                  "original-open": !!$.value,
                  onSelect: o[13] || (o[13] = (f) => g(f)),
                  onClose: o[14] || (o[14] = (f) => t("select", "")),
                  onOriginalAvailable: o[15] || (o[15] = (f) => k.value = f),
                  onToggleOriginal: j
                }, null, 8, ["kb-id", "concept", "edges", "original-open"])) : O("", !0)
              ]),
              _: 1
            }),
            w(Ye, { name: "gx-ins-fade" }, {
              default: ye(() => [
                te.value ? (n(), i("div", ss, [
                  w(v(V), {
                    icon: "tabler:plant-2",
                    "aria-hidden": "true"
                  }),
                  o[28] || (o[28] = s("span", null, "Add more content to grow the graph.", -1)),
                  s("button", {
                    class: "gx-sparse-cta",
                    onClick: o[16] || (o[16] = (f) => Z.value = "add")
                  }, [
                    w(v(V), {
                      icon: "tabler:plus",
                      "aria-hidden": "true"
                    }),
                    o[27] || (o[27] = se(" Add content ", -1))
                  ])
                ])) : O("", !0)
              ]),
              _: 1
            })
          ]))
        ]),
        _: 1
      })) : (n(), re($t, {
        key: 1,
        icon: "tabler:topology-star-3",
        title: "No concepts yet",
        hint: "Add documents to start building the concept graph — relationships are extracted automatically.",
        cta: "Add content",
        "cta-icon": "tabler:plus",
        onCta: o[17] || (o[17] = (f) => Z.value = "add")
      })),
      w(v(Ge), {
        open: Z.value === "add",
        title: "Add content",
        icon: "tabler:plus",
        onClose: o[18] || (o[18] = (f) => Z.value = null)
      }, {
        default: ye(() => [
          w(Ct, {
            "kb-id": l.kbId,
            noun: "document",
            onChanged: ke
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      w(v(Ge), {
        open: Z.value === "treatment",
        title: "Merge duplicate concepts",
        icon: "tabler:wand",
        onClose: o[21] || (o[21] = (f) => Z.value = null)
      }, {
        default: ye(() => [
          s("div", as, [
            s("label", is, [
              Ae(s("input", {
                type: "checkbox",
                "onUpdate:modelValue": o[19] || (o[19] = (f) => me.value = f)
              }, null, 512), [
                [Ut, me.value]
              ]),
              o[29] || (o[29] = s("span", null, "Automatically merge duplicate concepts after adding content", -1))
            ]),
            s("div", cs, [
              o[30] || (o[30] = s("span", { class: "ap-label" }, "Model", -1)),
              s("wc-model-picker", {
                value: $e.value,
                capability: "generate",
                onSelect: ze
              }, null, 40, rs)
            ]),
            s("div", us, [
              o[31] || (o[31] = s("span", { class: "ap-label" }, [
                se("Prompt "),
                s("span", { class: "ap-opt" }, "optional")
              ], -1)),
              Ae(s("textarea", {
                "onUpdate:modelValue": o[20] || (o[20] = (f) => ue.value = f),
                rows: "3",
                class: "ap-textarea",
                placeholder: "Extra rules for merging duplicate concepts…"
              }, null, 512), [
                [je, ue.value]
              ])
            ]),
            s("div", ds, [
              w(v(Ze), {
                variant: "soft",
                disabled: fe.value,
                onClick: Te
              }, {
                default: ye(() => [...o[32] || (o[32] = [
                  se("Save", -1)
                ])]),
                _: 1
              }, 8, ["disabled"]),
              w(v(Ze), {
                variant: "primary",
                disabled: fe.value,
                onClick: Pe
              }, {
                default: ye(() => [...o[33] || (o[33] = [
                  se("Run now", -1)
                ])]),
                _: 1
              }, 8, ["disabled"])
            ]),
            o[34] || (o[34] = s("p", { class: "gx-treat-hint" }, "Merges concepts with the same or very similar meanings. Run it here, or enable automatic merging after adding content.", -1))
          ])
        ]),
        _: 1
      }, 8, ["open"]),
      w(v(Ge), {
        open: !!ge.value,
        title: Qe.value,
        icon: "tabler:sitemap",
        onClose: o[23] || (o[23] = (f) => ge.value = "")
      }, {
        default: ye(() => [
          ge.value ? (n(), re(Rt, {
            key: 0,
            "kb-id": l.kbId,
            mode: ge.value,
            target: Ee.value,
            concepts: l.concepts,
            edges: l.edges,
            onSaved: Je,
            onClose: o[22] || (o[22] = (f) => ge.value = "")
          }, null, 8, ["kb-id", "mode", "target", "concepts", "edges"])) : O("", !0)
        ]),
        _: 1
      }, 8, ["open", "title"]),
      w(v(Mt), {
        contained: "",
        open: !!$.value,
        title: $.value?.title || A.value?.label || "",
        "content-type": $.value?.contentType || "",
        "source-url": $.value?.sourceUrl || "",
        onClose: o[24] || (o[24] = (f) => $.value = null)
      }, null, 8, ["open", "title", "content-type", "source-url"]),
      w(It, {
        open: H.value.open,
        x: H.value.x,
        y: H.value.y,
        items: q.value,
        onPick: De,
        onClose: o[25] || (o[25] = (f) => H.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"])
    ], 6));
  }
}), fs = { class: "kb-page" }, ps = ["disabled"], gs = "kb10:wiki:view", ms = /* @__PURE__ */ _e({
  __name: "KbWiki",
  setup(l) {
    const r = At(), e = Pt(), t = S(() => r.value.config?.kb_id || ""), d = S(() => r.value.config?.route || "");
    let a = !1;
    function C() {
      const P = r.value.config?.view;
      return P === "graph" || P === "wiki" ? P : localStorage.getItem(gs) === "graph" ? "graph" : "wiki";
    }
    const x = R(C());
    pe(() => r.value.config?.view, (P) => {
      (P === "graph" || P === "wiki") && P !== x.value && (x.value = P);
    });
    const _ = R(!1), E = R(""), U = R(""), T = R([]), A = R([]), W = R(""), G = R(null), J = R(!1), F = S(() => {
      const P = G.value;
      return P ? P.error ? `Graph enrichment failed: ${P.error}` : P.agent_missing ? P.agent_error || "The configured enrichment agent is unavailable; documents fall back to default placement." : "" : "";
    }), K = S(() => !!G.value?.error);
    async function m() {
      if (!(!t.value || J.value)) {
        J.value = !0;
        try {
          await Oe.post(`/api/v1/kb10/${t.value}/enrichment`), G.value = null;
        } catch (P) {
          Ve.handleError(P?.response?.status === 401 ? "auth-expired" : "other", P);
        } finally {
          J.value = !1;
        }
      }
    }
    const u = S(() => {
      const P = /* @__PURE__ */ new Map();
      for (const h of T.value) P.set(h.id, h);
      return P;
    }), b = S(() => xt(T.value, A.value)[0]?.concept.id || "");
    let I = 0, X = !1;
    async function Q(P = !1) {
      const h = t.value;
      if (!h || X) return;
      const B = ++I;
      P || (_.value = !0), E.value = "";
      try {
        const { data: z } = await Oe.get(`/api/v1/kb10/${h}/graph?include_indexing=true`);
        if (B !== I || t.value !== h) return;
        if (z?.success) {
          T.value = z.nodes || [], A.value = z.edges || [], U.value = Jt(z.pending_source);
          const y = z.enrichment || {};
          G.value = y.error || y.agent_missing ? y : null, W.value && !u.value.has(W.value) && (W.value = ""), W.value || (d.value && u.value.has(d.value) ? de(d.value) : x.value === "wiki" && b.value && (a = !0, W.value = b.value, a = !1));
        } else
          E.value = z?.error && pt(z.error) ? ft : z?.error || "";
      } catch (z) {
        if (B !== I) return;
        const y = z?.response?.data?.error || z?.message || "could not load the knowledge base";
        E.value = pt(y) ? ft : y, Ve.handleError(z?.response?.status === 401 ? "auth-expired" : "other", z);
      } finally {
        B === I && !P && (_.value = !1);
      }
    }
    function de(P) {
      if ((P || "") !== (W.value || "")) {
        if (!P) {
          W.value = "";
          return;
        }
        u.value.has(P) && (a = !0, W.value = P, a = !1);
      }
    }
    pe(W, (P) => {
      a || e("navigate", P || "");
    }), pe(d, (P) => de(P));
    let ae = null;
    function ce() {
      ae && (clearTimeout(ae), ae = null);
    }
    function L() {
      X || !t.value || (ce(), ae = setTimeout(() => {
        ae = null, Q(!0);
      }, 400));
    }
    function M() {
      X = !0, I++, ce(), _.value = !1;
    }
    let Y = null, ne = 0;
    function ve(P) {
      const h = ++ne;
      if (X = !1, Y && (Y(), Y = null), !P) return;
      const B = qt(
        P,
        () => {
          h === ne && L();
        },
        () => {
          h === ne && M();
        }
      );
      if (h !== ne) {
        B && B();
        return;
      }
      Y = B;
    }
    it(() => {
      ne++, ce(), Y && Y();
    }), pe(x, (P) => {
      P === "wiki" && !W.value && b.value && (a = !0, W.value = b.value, a = !1);
    }), pe(t, (P) => {
      ce(), W.value = "", U.value = "", ve(P), Q();
    }, { immediate: !0 });
    function Ce(P) {
      P !== W.value && (W.value = P);
    }
    function Ie() {
      t.value && e("kb-changed", { kb_id: t.value }), Q(!0);
    }
    function Se() {
      Q();
    }
    return (P, h) => (n(), i("div", fs, [
      E.value ? (n(), re(v(ot), {
        key: 0,
        tone: "info"
      }, {
        default: ye(() => [
          se(N(E.value), 1)
        ]),
        _: 1
      })) : O("", !0),
      U.value ? (n(), re(v(ot), {
        key: 1,
        role: "status"
      }, {
        default: ye(() => [
          se(N(U.value), 1)
        ]),
        _: 1
      })) : O("", !0),
      F.value ? (n(), re(v(ot), {
        key: 2,
        tone: "warn"
      }, {
        default: ye(() => [
          se(N(F.value) + " ", 1),
          K.value ? (n(), i("button", {
            key: 0,
            type: "button",
            class: "kx-notice-action",
            disabled: J.value,
            onClick: m
          }, N(J.value ? "Retrying…" : "Retry"), 9, ps)) : O("", !0)
        ]),
        _: 1
      })) : O("", !0),
      _.value && !T.value.length ? (n(), re(v(un), {
        key: 3,
        icon: x.value === "graph" ? "tabler:topology-star-3" : void 0,
        label: x.value === "graph" ? "Building the concept graph…" : void 0
      }, null, 8, ["icon", "label"])) : (n(), re(Ye, {
        key: 4,
        name: "kb-fade",
        mode: "out-in"
      }, {
        default: ye(() => [
          x.value === "wiki" ? (n(), re(Vo, {
            key: "wiki",
            class: "kb-view",
            "kb-id": t.value,
            concepts: T.value,
            edges: A.value,
            "selected-id": W.value,
            loading: _.value,
            onSelect: Ce,
            onChanged: Ie,
            onReload: Se
          }, null, 8, ["kb-id", "concepts", "edges", "selected-id", "loading"])) : (n(), re(vs, {
            key: "graph",
            class: "kb-view",
            "kb-id": t.value,
            concepts: T.value,
            edges: A.value,
            "selected-id": W.value,
            loading: _.value,
            onSelect: Ce,
            onChanged: Ie,
            onReload: Se
          }, null, 8, ["kb-id", "concepts", "edges", "selected-id", "loading"]))
        ]),
        _: 1
      }))
    ]));
  }
}), $s = {
  rootComponent: ms
};
export {
  $s as mountConfig
};
