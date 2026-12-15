import { defineComponent as Ce, openBlock as t, createElementBlock as s, toDisplayString as F, createElementVNode as l, createVNode as $, unref as m, createCommentVNode as R, ref as E, computed as O, watch as de, onMounted as ct, createBlock as se, normalizeClass as we, Fragment as ne, renderList as fe, createTextVNode as ae, normalizeStyle as $e, withModifiers as Oe, withDirectives as Ne, vModelText as je, vModelSelect as ut, withCtx as he, onBeforeUnmount as Qe, onUnmounted as Nt, nextTick as st, createStaticVNode as Ut, Transition as Ke, vModelCheckbox as Bt } from "vue";
import { loadByTagName as at, api as Me, host as Pe } from "@wippy-fe/proxy";
import { u as zt, a as At } from "./wc-runtime-CuuaQDIp.js";
import { q as Pt, r as Vt, t as Wt, b as bt, d as Ht, e as kt, v as De, w as it, x as ot, g as xt, u as wt, a as _t, _ as Ee, y as dt, z as $t, A as Xt, B as Yt, C as Kt, D as Gt, j as Ct, k as It, l as Mt, o as Ge, p as St, F as jt, G as vt, H as Zt, N as ft, I as Qt, h as lt, f as Jt, E as pt, i as gt, s as qt } from "./AddPanel.vue_vue_type_script_setup_true_lang-C_ZQnq2U.js";
import { Icon as A } from "@iconify/vue";
import { _ as Ze } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const en = { class: "kx-count" }, tn = /* @__PURE__ */ Ce({
  __name: "CountPill",
  props: {
    value: {}
  },
  setup(a) {
    return (u, e) => (t(), s("span", en, F(a.value), 1));
  }
}), nn = { class: "kx-loading kx-loading-centered" }, on = { class: "kx-loading-inner" }, ln = { key: 0 }, sn = /* @__PURE__ */ Ce({
  __name: "KbLoading",
  props: {
    icon: { default: "tabler:loader-2" },
    label: {}
  },
  setup(a) {
    return (u, e) => (t(), s("div", nn, [
      l("div", on, [
        $(m(A), {
          icon: a.icon,
          class: "spin",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        a.label ? (t(), s("span", ln, F(a.label), 1)) : R("", !0)
      ])
    ]));
  }
}), an = {
  key: 0,
  class: "wr"
}, cn = {
  key: 0,
  class: "wr-head"
}, rn = {
  key: 0,
  class: "wr-title-row"
}, un = { class: "wr-title" }, dn = {
  key: 1,
  class: "wr-lede"
}, vn = {
  key: 1,
  class: "wr-state"
}, fn = {
  key: 2,
  class: "wr-state err"
}, pn = {
  key: 1,
  class: "wr-doc"
}, gn = {
  key: 0,
  class: "wr-doc-head"
}, mn = { class: "wr-doc-sep" }, hn = ["aria-expanded", "onClick"], yn = ["source"], bn = {
  key: 3,
  class: "wr-prov"
}, kn = { class: "wr-prov-k" }, xn = ["href"], wn = ["title"], _n = {
  key: 4,
  class: "wr-doc-rule"
}, $n = {
  key: 2,
  class: "wr-chunks"
}, Cn = {
  key: 0,
  class: "wr-doc-sep"
}, In = ["aria-expanded", "onClick"], Mn = { class: "wr-chunk-n" }, Sn = { class: "wr-chunk-label" }, Rn = {
  key: 0,
  class: "wr-chunk-cx"
}, On = {
  key: 3,
  class: "wr-grid"
}, Tn = ["onClick"], En = { class: "wr-card-top" }, Dn = { class: "wr-card-ic" }, Ln = { class: "wr-card-name" }, Fn = {
  key: 0,
  class: "wr-card-desc"
}, Nn = { class: "wr-card-meta" }, Un = { key: 0 }, Bn = { key: 1 }, zn = { key: 2 }, An = {
  key: 4,
  class: "wr-state muted"
}, Pn = {
  key: 5,
  class: "wr-foot"
}, Vn = {
  key: 0,
  class: "wr-foot-group"
}, Wn = { class: "wr-foot-links" }, Hn = ["onClick"], Xn = {
  key: 1,
  class: "wr-foot-group"
}, Yn = { class: "wr-foot-links" }, Kn = ["onClick"], Gn = { class: "wr-foot-kind" }, jn = /* @__PURE__ */ Ce({
  __name: "WikiReader",
  props: {
    kbId: {},
    concept: {},
    edges: {},
    conceptsById: {}
  },
  emits: ["navigate"],
  setup(a, { emit: u }) {
    const e = a, o = u;
    function v(c) {
      return `/api/v1/kb10/${e.kbId}/nodes/${encodeURIComponent(c)}/source`;
    }
    const r = E(!1), I = E(""), y = E([]), b = E([]), C = E({}), B = E("rendered"), M = E(null), z = O(() => b.value.reduce((c, x) => c + x.chunks.length, 0)), L = O(() => {
      const c = /* @__PURE__ */ new Map();
      for (const x of b.value) x.summary && c.set(x.id, x.summary);
      return c;
    }), Z = O(() => z.value > 0 || b.value.some((c) => c.summary));
    function G(c) {
      C.value = { ...C.value, [c]: !C.value[c] };
    }
    const D = E({}), X = O(() => y.value.length > 1);
    function h(c) {
      return !X.value || !!D.value[c];
    }
    function d(c) {
      D.value = { ...D.value, [c]: !D.value[c] };
    }
    de(y, () => {
      D.value = {};
    });
    const _ = O(() => Pt(e.concept, e.edges)), T = O(() => Vt(e.concept, e.edges, e.conceptsById)), P = O(() => Wt(e.concept, e.edges, e.conceptsById)), q = O(() => y.value.length > 0), J = O(() => {
      const c = [{ id: "rendered", label: "Rendered", icon: "tabler:article" }];
      return Z.value && c.push({ id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: z.value || void 0 }), c;
    });
    function ke(c) {
      return c.metadata?.original_mime_type || c.metadata?.source_mime || "";
    }
    function N(c) {
      const x = ke(c);
      return wt(c.metadata) && _t(x) ? { contentType: x, sourceUrl: v(c.id) } : x === "application/pdf" ? { contentType: "application/pdf", sourceUrl: v(c.id) } : null;
    }
    function k(c) {
      if (M.value?.id === c.id) {
        M.value = null;
        return;
      }
      const x = N(c);
      x && (M.value = { id: c.id, contentType: x.contentType, sourceUrl: x.sourceUrl, title: c.title });
    }
    const W = O(() => y.value.find((c) => N(c)) || null), pe = O(() => !!W.value), ge = O(() => !!W.value && M.value?.id === W.value.id);
    function ye(c, x) {
      const f = c.metadata || {}, V = f.filename || f.original_filename, H = f.source_url, j = f.page ?? f.page_number, ee = j != null && j !== "", Te = typeof f.relative_path == "string" && f.relative_path.trim() ? f.relative_path : "", Ie = [];
      if (Te && Ie.push({ key: "path", label: "Path", value: Te }), !x || !V && !H && !ee) return Ie;
      const Ue = f.original_mime_type || f.source_mime;
      return V && Ie.push({ key: "filename", label: "File", value: String(V) }), Ue && Ie.push({ key: "mime", label: "Type", value: String(Ue) }), H && Ie.push({ key: "source", label: "Source", value: String(H), href: String(H) }), ee && Ie.push({ key: "page", label: "Page", value: String(j) }), Ie;
    }
    async function U(c) {
      const { data: x } = await Me.get(`/api/v1/kb10/${e.kbId}/browse?node_id=${encodeURIComponent(c)}`);
      if (!x?.success || !x.node) return null;
      const f = x.node, V = f.content || "";
      if (!V.trim()) return null;
      const H = f.metadata || {}, j = H.title || H.filename || H.source_url || e.conceptsById.get(c)?.label || "Document";
      return { id: c, title: j, content: V, contentType: f.content_type || "text/markdown", metadata: H };
    }
    ct(() => {
      at("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    });
    async function re(c, x) {
      try {
        const { data: f } = await Me.get(`/api/v1/kb10/${e.kbId}/browse?parent_id=${encodeURIComponent(c)}&include_content=true&limit=200`);
        if (!f?.success) return null;
        const V = f.nodes || [], H = V.filter((ee) => ee.node_type === "chunk").sort((ee, Te) => Number((ee.metadata || {}).index ?? (ee.metadata || {}).chunk_index ?? 0) - Number((Te.metadata || {}).index ?? (Te.metadata || {}).chunk_index ?? 0)).map((ee) => ({ id: ee.id, content: String(ee.content || ""), prefix: String((ee.metadata || {}).contextual_prefix || "") })), j = String((V.find((ee) => ee.node_type === "summary") || {}).content || "");
        return !H.length && !j ? null : { id: c, title: x, summary: j, chunks: H };
      } catch {
        return null;
      }
    }
    let ie = 0;
    async function oe() {
      const c = e.concept, x = ++ie;
      if (y.value = [], b.value = [], C.value = {}, I.value = "", B.value = "rendered", !c || !e.kbId) return;
      const f = _.value;
      if (f.length) {
        r.value = !0;
        try {
          const V = await Promise.all(f.map((j) => U(j).catch(() => null)));
          if (x !== ie) return;
          y.value = V.filter((j) => j != null), !y.value.length && f.length && (I.value = "The source for this page could not be loaded.");
          const H = await Promise.all(y.value.map((j) => re(j.id, j.title)));
          if (x !== ie) return;
          b.value = H.filter((j) => j != null);
        } catch (V) {
          if (x !== ie) return;
          I.value = V?.response?.data?.error || V?.message || "could not load this page";
        } finally {
          x === ie && (r.value = !1);
        }
      }
    }
    return de(() => [e.concept?.id, e.kbId], () => oe(), { immediate: !0 }), de(() => e.concept?.id, () => {
      M.value = null;
    }), (c, x) => a.concept ? (t(), s("article", an, [
      !a.concept.is_root || a.concept.description ? (t(), s("header", cn, [
        a.concept.is_root ? R("", !0) : (t(), s("div", rn, [
          l("h1", un, F(a.concept.label || a.concept.id), 1),
          W.value ? (t(), se(m(bt), {
            key: 0,
            class: we(["wr-orig-btn", { on: ge.value }]),
            label: ge.value ? "Hide original" : "View original",
            onOpen: x[0] || (x[0] = (f) => k(W.value))
          }, null, 8, ["class", "label"])) : R("", !0)
        ])),
        a.concept.description ? (t(), s("p", dn, F(a.concept.description), 1)) : R("", !0)
      ])) : R("", !0),
      r.value ? (t(), s("div", vn, [
        $(m(A), {
          icon: "tabler:loader-2",
          class: "spin big",
          "aria-hidden": "true"
        }),
        x[3] || (x[3] = l("span", null, "Loading page…", -1))
      ])) : I.value ? (t(), s("div", fn, [
        $(m(A), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        l("span", null, F(I.value), 1)
      ])) : (t(), s(ne, { key: 3 }, [
        q.value && (pe.value || Z.value) ? (t(), se(m(Ht), {
          key: 0,
          tabs: J.value,
          active: B.value,
          onSelect: x[1] || (x[1] = (f) => B.value = f)
        }, null, 8, ["tabs", "active"])) : R("", !0),
        q.value && B.value === "rendered" ? (t(), s("div", pn, [
          (t(!0), s(ne, null, fe(y.value, (f, V) => (t(), s("section", {
            key: f.id,
            class: "wr-doc-page"
          }, [
            y.value.length > 1 ? (t(), s("div", gn, [
              l("span", mn, F(f.title), 1),
              l("button", {
                type: "button",
                class: "wr-doc-toggle",
                "aria-expanded": h(f.id),
                onClick: (H) => d(f.id)
              }, [
                $(m(A), {
                  icon: h(f.id) ? "tabler:chevron-up" : "tabler:chevron-down",
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                ae(" " + F(h(f.id) ? "Collapse" : "Read"), 1)
              ], 8, hn)
            ])) : R("", !0),
            L.value.get(f.id) ? (t(), se(m(kt), {
              key: 1,
              text: L.value.get(f.id)
            }, null, 8, ["text"])) : R("", !0),
            h(f.id) ? (t(), s("wc-resource-view", {
              key: 2,
              class: "wr-rv",
              "content-type": "text/markdown",
              source: f.content
            }, null, 8, yn)) : R("", !0),
            ye(f, h(f.id)).length ? (t(), s("div", bn, [
              (t(!0), s(ne, null, fe(ye(f, h(f.id)), (H) => (t(), s("div", {
                key: H.key,
                class: "wr-prov-row"
              }, [
                l("span", kn, F(H.label), 1),
                H.href ? (t(), s("a", {
                  key: 0,
                  class: "wr-prov-v",
                  href: H.href,
                  target: "_blank",
                  rel: "noopener noreferrer"
                }, F(H.value), 9, xn)) : (t(), s("span", {
                  key: 1,
                  class: "wr-prov-v",
                  title: H.key === "path" ? H.value : void 0
                }, F(H.value), 9, wn))
              ]))), 128))
            ])) : R("", !0),
            V < y.value.length - 1 ? (t(), s("hr", _n)) : R("", !0)
          ]))), 128))
        ])) : q.value && B.value === "chunks" ? (t(), s("div", $n, [
          (t(!0), s(ne, null, fe(b.value, (f) => (t(), s("section", {
            key: f.id,
            class: "wr-chunks-doc"
          }, [
            b.value.length > 1 ? (t(), s("div", Cn, F(f.title), 1)) : R("", !0),
            (t(!0), s(ne, null, fe(f.chunks, (V, H) => (t(), s("div", {
              key: V.id,
              class: we(["wr-chunk", { open: C.value[V.id] }])
            }, [
              l("button", {
                type: "button",
                class: "wr-chunk-h",
                "aria-expanded": !!C.value[V.id],
                onClick: (j) => G(V.id)
              }, [
                l("span", Mn, F(H + 1), 1),
                l("span", Sn, "Chunk " + F(H + 1), 1),
                $(m(A), {
                  class: "wr-chunk-chev",
                  icon: C.value[V.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ], 8, In),
              V.prefix ? (t(), s("p", Rn, [
                $(m(A), {
                  icon: "tabler:sparkles",
                  "aria-hidden": "true"
                }),
                l("span", null, F(V.prefix), 1)
              ])) : R("", !0),
              l("p", {
                class: we(["wr-chunk-body", { clamp: !C.value[V.id] }])
              }, F(V.content), 3)
            ], 2))), 128))
          ]))), 128))
        ])) : T.value.length ? (t(), s("div", On, [
          (t(!0), s(ne, null, fe(T.value, (f) => (t(), s("button", {
            key: f.id,
            class: "wr-card",
            style: $e({ "--c": m(De)(f).fill }),
            onClick: (V) => o("navigate", f)
          }, [
            l("span", En, [
              l("span", Dn, [
                $(m(A), {
                  icon: m(it)(f),
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              $(m(A), {
                class: "wr-card-go",
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              })
            ]),
            l("span", Ln, F(f.label || f.id), 1),
            f.description ? (t(), s("span", Fn, F(f.description), 1)) : R("", !0),
            l("span", Nn, [
              f.document_count ? (t(), s("span", Un, F(f.document_count) + " " + F(f.document_count === 1 ? "page" : "pages"), 1)) : R("", !0),
              m(ot)(f.id, a.edges) ? (t(), s("span", Bn, F(m(ot)(f.id, a.edges)) + " subtopics", 1)) : R("", !0),
              !f.document_count && !m(ot)(f.id, a.edges) ? (t(), s("span", zn, "empty")) : R("", !0)
            ])
          ], 12, Tn))), 128))
        ])) : (t(), s("div", An, [
          $(m(A), {
            icon: "tabler:notebook-off",
            "aria-hidden": "true"
          }),
          x[4] || (x[4] = l("span", null, "This page has no content yet.", -1))
        ])),
        P.value.length || q.value && T.value.length ? (t(), s("footer", Pn, [
          q.value && T.value.length ? (t(), s("div", Vn, [
            x[5] || (x[5] = l("span", { class: "wr-foot-h" }, "Sub-pages", -1)),
            l("div", Wn, [
              (t(!0), s(ne, null, fe(T.value, (f) => (t(), s("button", {
                key: f.id,
                class: "wr-foot-link",
                onClick: (V) => o("navigate", f)
              }, [
                l("span", {
                  class: "wr-foot-dot",
                  style: $e({ background: m(De)(f).fill })
                }, null, 4),
                ae(F(f.label || f.id), 1)
              ], 8, Hn))), 128))
            ])
          ])) : R("", !0),
          P.value.length ? (t(), s("div", Xn, [
            x[6] || (x[6] = l("span", { class: "wr-foot-h" }, "Related", -1)),
            l("div", Yn, [
              (t(!0), s(ne, null, fe(P.value, (f) => (t(), s("button", {
                key: f.concept.id,
                class: "wr-foot-link",
                onClick: (V) => o("navigate", f.concept)
              }, [
                l("span", {
                  class: "wr-foot-dot",
                  style: $e({ background: m(De)(f.concept).fill })
                }, null, 4),
                ae(F(f.concept.label || f.concept.id) + " ", 1),
                l("span", Gn, F(f.label), 1)
              ], 8, Kn))), 128))
            ])
          ])) : R("", !0)
        ])) : R("", !0)
      ], 64)),
      $(m(xt), {
        contained: "",
        open: !!M.value,
        title: M.value?.title || a.concept?.label || "",
        "content-type": M.value?.contentType || "",
        "source-url": M.value?.sourceUrl || "",
        onClose: x[2] || (x[2] = (f) => M.value = null)
      }, null, 8, ["open", "title", "content-type", "source-url"])
    ])) : R("", !0);
  }
}), Zn = { class: "wk-tax-h" }, Qn = ["value"], Jn = {
  key: 2,
  class: "wk-tax-del"
}, qn = { class: "wk-tax-counts" }, eo = ["value"], to = {
  key: 3,
  class: "wk-tax-err"
}, no = { class: "wk-tax-foot" }, Rt = /* @__PURE__ */ Ce({
  __name: "TaxonomyForm",
  props: {
    kbId: {},
    mode: {},
    target: {},
    concepts: {},
    edges: {}
  },
  emits: ["saved", "close"],
  setup(a, { emit: u }) {
    const e = a, o = u, v = E(""), r = E(""), I = E(""), y = E(""), b = E(!1), C = E(""), B = O(() => {
      const d = /* @__PURE__ */ new Map();
      for (const _ of e.concepts) d.set(_.id, _);
      return d;
    }), M = O(() => {
      const d = /* @__PURE__ */ new Map();
      for (const _ of e.edges)
        (_.edge_type === "subtopic_of" || _.edge_type === "categorized_as") && B.value.has(_.from_node_id) && B.value.has(_.to_node_id) && d.set(_.from_node_id, _.to_node_id);
      return d;
    }), z = O(() => ({ add: "Add child concept", rename: "Rename", move: "Move to", delete: "Delete" })[e.mode] || ""), L = O(() => e.concepts.filter((d) => d.node_type !== "document"));
    function Z(d, _) {
      let T = d;
      const P = /* @__PURE__ */ new Set();
      for (; T && !P.has(T); ) {
        if (T === _) return !0;
        P.add(T), T = M.value.get(T);
      }
      return !1;
    }
    const G = O(() => {
      const d = e.target;
      return d ? L.value.filter((_) => _.id !== d.id && !Z(_.id, d.id)) : L.value;
    }), D = O(() => {
      const d = e.target;
      if (!d) return { childCount: 0, documentCount: 0, empty: !0 };
      let _ = 0, T = 0;
      for (const P of e.edges)
        P.to_node_id === d.id && (P.edge_type === "subtopic_of" && (_ += 1), P.edge_type === "categorized_as" && (T += 1));
      return { childCount: _, documentCount: T, empty: _ === 0 && T === 0 };
    }), X = O(() => {
      const d = e.target;
      return b.value ? !1 : e.mode === "add" ? v.value.trim() !== "" : !d || d.is_root && (e.mode === "move" || e.mode === "delete") ? !1 : e.mode === "rename" ? v.value.trim() !== "" : e.mode === "move" ? I.value !== "" && I.value !== d.id : e.mode === "delete" ? D.value.empty || y.value !== "" : !1;
    });
    de(() => [e.mode, e.target], () => {
      const d = e.target;
      v.value = e.mode === "rename" && d?.label || "", r.value = e.mode === "rename" && d?.description || "", I.value = d && M.value.get(d.id) || "", y.value = "", C.value = "";
    }, { immediate: !0 });
    async function h() {
      const d = e.target, _ = e.kbId;
      if (!(!_ || !X.value)) {
        b.value = !0, C.value = "";
        try {
          let T = d?.id || "";
          if (e.mode === "add") {
            const { data: P } = await Me.post(`/api/v1/kb10/${_}/concepts`, {
              label: v.value.trim(),
              description: r.value.trim(),
              parent_id: d?.id
            });
            if (!P?.success) throw new Error(P?.error || "create failed");
            T = P.node_id || T;
          } else if (e.mode === "rename" && d) {
            const { data: P } = await Me.patch(`/api/v1/kb10/${_}/concepts/${encodeURIComponent(d.id)}`, {
              label: v.value.trim(),
              description: r.value.trim()
            });
            if (!P?.success) throw new Error(P?.error || "update failed");
            T = d.id;
          } else if (e.mode === "move" && d) {
            const { data: P } = await Me.put(`/api/v1/kb10/${_}/concepts/${encodeURIComponent(d.id)}/parent`, {
              parent_id: I.value
            });
            if (!P?.success) throw new Error(P?.error || "move failed");
            T = d.id;
          } else if (e.mode === "delete" && d) {
            const P = y.value ? { reassign_to_concept_id: y.value } : {}, { data: q } = await Me.delete(`/api/v1/kb10/${_}/concepts/${encodeURIComponent(d.id)}`, { data: P });
            if (!q?.success) throw new Error(q?.error || "delete failed");
            T = y.value || M.value.get(d.id) || "";
          }
          o("saved", T);
        } catch (T) {
          C.value = T?.response?.data?.error || T?.message || "taxonomy update failed", Pe.handleError(T?.response?.status === 401 ? "auth-expired" : "other", T);
        } finally {
          b.value = !1;
        }
      }
    }
    return (d, _) => (t(), s("form", {
      class: "wk-tax",
      onSubmit: Oe(h, ["prevent"])
    }, [
      l("div", Zn, [
        l("span", null, F(z.value), 1),
        $(m(Ee), {
          icon: "tabler:x",
          label: "Close",
          size: "sm",
          onClick: _[0] || (_[0] = (T) => o("close"))
        })
      ]),
      a.mode === "add" || a.mode === "rename" ? (t(), s(ne, { key: 0 }, [
        Ne(l("input", {
          "onUpdate:modelValue": _[1] || (_[1] = (T) => v.value = T),
          class: "wk-tax-input",
          placeholder: "Label",
          maxlength: "120",
          autocomplete: "off"
        }, null, 512), [
          [je, v.value]
        ]),
        Ne(l("textarea", {
          "onUpdate:modelValue": _[2] || (_[2] = (T) => r.value = T),
          class: "wk-tax-textarea",
          rows: "2",
          placeholder: "Description (optional)"
        }, null, 512), [
          [je, r.value]
        ])
      ], 64)) : R("", !0),
      a.mode === "move" ? Ne((t(), s("select", {
        key: 1,
        "onUpdate:modelValue": _[3] || (_[3] = (T) => I.value = T),
        class: "wk-tax-input"
      }, [
        _[6] || (_[6] = l("option", {
          value: "",
          disabled: ""
        }, "Select a parent", -1)),
        (t(!0), s(ne, null, fe(G.value, (T) => (t(), s("option", {
          key: T.id,
          value: T.id
        }, F(T.label || T.id), 9, Qn))), 128))
      ], 512)), [
        [ut, I.value]
      ]) : R("", !0),
      a.mode === "delete" ? (t(), s("div", Jn, [
        l("div", qn, [
          l("span", null, [
            $(m(A), {
              icon: "tabler:list-tree",
              "aria-hidden": "true"
            }),
            ae(F(D.value.childCount) + " subtopics", 1)
          ]),
          l("span", null, [
            $(m(A), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            ae(F(D.value.documentCount) + " pages", 1)
          ])
        ]),
        D.value.empty ? R("", !0) : Ne((t(), s("select", {
          key: 0,
          "onUpdate:modelValue": _[4] || (_[4] = (T) => y.value = T),
          class: "wk-tax-input"
        }, [
          _[7] || (_[7] = l("option", {
            value: "",
            disabled: ""
          }, "Reassign contents to…", -1)),
          (t(!0), s(ne, null, fe(G.value, (T) => (t(), s("option", {
            key: T.id,
            value: T.id
          }, F(T.label || T.id), 9, eo))), 128))
        ], 512)), [
          [ut, y.value]
        ])
      ])) : R("", !0),
      C.value ? (t(), s("div", to, [
        $(m(A), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        l("span", null, F(C.value), 1)
      ])) : R("", !0),
      l("div", no, [
        $(m(Ze), {
          variant: "ghost",
          small: "",
          disabled: b.value,
          onClick: _[5] || (_[5] = (T) => o("close"))
        }, {
          default: he(() => [..._[8] || (_[8] = [
            ae("Cancel", -1)
          ])]),
          _: 1
        }, 8, ["disabled"]),
        $(m(Ze), {
          type: "submit",
          small: "",
          variant: a.mode === "delete" ? "danger" : "primary",
          loading: b.value,
          disabled: !X.value
        }, {
          default: he(() => [
            ae(F(a.mode === "delete" ? "Delete" : "Save"), 1)
          ]),
          _: 1
        }, 8, ["variant", "loading", "disabled"])
      ])
    ], 32));
  }
}), oo = { class: "wn" }, lo = {
  key: 0,
  class: "wn-folder"
}, so = ["title"], ao = {
  key: 1,
  class: "wn-list",
  role: "listbox",
  "aria-label": "Search results"
}, io = ["tabindex", "onFocus", "onKeydown", "aria-selected", "onClick", "onContextmenu"], co = { class: "wn-item-text" }, ro = { class: "wn-label" }, uo = {
  key: 0,
  class: "wn-path"
}, vo = {
  key: 0,
  class: "wn-path-sep"
}, fo = ["onClick"], po = {
  key: 0,
  class: "wn-empty"
}, go = {
  key: 2,
  class: "wn-list",
  role: "listbox",
  "aria-label": "Folder contents"
}, mo = ["tabindex", "onFocus", "onKeydown", "aria-selected", "onClick", "onContextmenu"], ho = { class: "wn-label" }, yo = {
  key: 0,
  class: "wn-count"
}, bo = ["onClick"], ko = {
  key: 0,
  class: "wn-empty"
}, xo = /* @__PURE__ */ Ce({
  __name: "WikiNav",
  props: {
    crumbs: {},
    entries: {},
    selectedId: {},
    query: {},
    results: {}
  },
  emits: ["open", "enter", "up", "context"],
  setup(a, { emit: u }) {
    const e = a, o = u;
    function v(D, X) {
      const h = D.currentTarget.getBoundingClientRect();
      o("context", { concept: X, x: h.right, y: h.bottom });
    }
    function r(D, X) {
      o("context", { concept: X, x: D.clientX, y: D.clientY });
    }
    const I = O(() => e.query.trim().length > 0), y = O(() => e.crumbs.length > 1), b = O(() => e.crumbs[e.crumbs.length - 1] || null);
    function C(D) {
      return D.label || (D.node_type === "document" ? "Untitled page" : D.id);
    }
    function B(D) {
      D.isFolder ? o("enter", D.concept) : o("open", D.concept);
    }
    function M(D) {
      D.isFolder ? o("enter", D.concept) : o("open", D.concept);
    }
    const z = E(""), L = O(() => I.value ? e.results : e.entries);
    function Z(D) {
      const X = L.value;
      return (X.find((d) => d.concept.id === z.value) || X.find((d) => d.concept.id === e.selectedId) || X[0])?.concept.id === D ? 0 : -1;
    }
    function G(D, X) {
      if (D.target !== D.currentTarget) return;
      if (D.key === "Enter" || D.key === " ") {
        D.preventDefault(), X.isFolder ? o("enter", X.concept) : o("open", X.concept);
        return;
      }
      const h = D.currentTarget, d = Array.from(h.parentElement.querySelectorAll('[role="option"]')), _ = d.indexOf(h);
      let T;
      switch (D.key) {
        case "ArrowDown":
          T = Math.min(_ + 1, d.length - 1);
          break;
        case "ArrowUp":
          T = Math.max(_ - 1, 0);
          break;
        case "Home":
          T = 0;
          break;
        case "End":
          T = d.length - 1;
          break;
        default:
          return;
      }
      D.preventDefault(), d[T]?.focus();
    }
    return (D, X) => (t(), s("div", oo, [
      !I.value && b.value ? (t(), s("div", lo, [
        y.value ? (t(), s("button", {
          key: 0,
          class: "wn-up",
          "aria-label": "Up one level",
          onClick: X[0] || (X[0] = (h) => o("up"))
        }, [
          $(m(A), {
            icon: "tabler:corner-left-up",
            "aria-hidden": "true"
          })
        ])) : R("", !0),
        l("span", {
          class: "wn-folder-name",
          title: C(b.value)
        }, F(C(b.value)), 9, so)
      ])) : R("", !0),
      I.value ? (t(), s("ul", ao, [
        (t(!0), s(ne, null, fe(a.results, (h) => (t(), s("li", {
          key: h.concept.id,
          class: we(["wn-item", { active: h.concept.id === a.selectedId, folder: h.isFolder }]),
          role: "option",
          tabindex: Z(h.concept.id),
          onFocus: (d) => z.value = h.concept.id,
          onKeydown: (d) => G(d, h),
          "aria-selected": h.concept.id === a.selectedId,
          onClick: (d) => M(h),
          onContextmenu: Oe((d) => r(d, h.concept), ["prevent"])
        }, [
          l("span", {
            class: "wn-ico",
            style: $e({ color: m(De)(h.concept).fill })
          }, [
            $(m(A), {
              icon: h.isFolder ? m(it)(h.concept) : m(dt)(h.concept),
              "aria-hidden": "true"
            }, null, 8, ["icon"])
          ], 4),
          l("span", co, [
            l("span", ro, F(C(h.concept)), 1),
            h.path.length ? (t(), s("span", uo, [
              (t(!0), s(ne, null, fe(h.path, (d, _) => (t(), s(ne, {
                key: d.id
              }, [
                _ ? (t(), s("span", vo, "/")) : R("", !0),
                ae(F(d.label || d.id), 1)
              ], 64))), 128))
            ])) : R("", !0)
          ]),
          l("button", {
            class: "wn-kebab",
            "aria-label": "Concept actions",
            onClick: Oe((d) => v(d, h.concept), ["stop"])
          }, [
            $(m(A), {
              icon: "tabler:dots-vertical",
              "aria-hidden": "true"
            })
          ], 8, fo),
          h.isFolder ? (t(), se(m(A), {
            key: 0,
            class: "wn-go",
            icon: "tabler:chevron-right",
            "aria-hidden": "true"
          })) : R("", !0)
        ], 42, io))), 128)),
        a.results.length ? R("", !0) : (t(), s("li", po, "No matches."))
      ])) : (t(), s("ul", go, [
        (t(!0), s(ne, null, fe(a.entries, (h) => (t(), s("li", {
          key: h.concept.id,
          class: we(["wn-item", { active: h.concept.id === a.selectedId, folder: h.isFolder }]),
          role: "option",
          tabindex: Z(h.concept.id),
          onFocus: (d) => z.value = h.concept.id,
          onKeydown: (d) => G(d, h),
          "aria-selected": h.concept.id === a.selectedId,
          onClick: (d) => B(h),
          onContextmenu: Oe((d) => r(d, h.concept), ["prevent"])
        }, [
          l("span", {
            class: "wn-ico",
            style: $e({ color: m(De)(h.concept).fill })
          }, [
            $(m(A), {
              icon: h.isFolder ? m(it)(h.concept) : m(dt)(h.concept),
              "aria-hidden": "true"
            }, null, 8, ["icon"])
          ], 4),
          l("span", ho, F(C(h.concept)), 1),
          h.isFolder ? (t(), s("span", yo, F(h.childCount), 1)) : R("", !0),
          l("button", {
            class: "wn-kebab",
            "aria-label": "Concept actions",
            onClick: Oe((d) => v(d, h.concept), ["stop"])
          }, [
            $(m(A), {
              icon: "tabler:dots-vertical",
              "aria-hidden": "true"
            })
          ], 8, bo),
          h.isFolder ? (t(), se(m(A), {
            key: 1,
            class: "wn-go",
            icon: "tabler:chevron-right",
            "aria-hidden": "true"
          })) : R("", !0)
        ], 42, mo))), 128)),
        a.entries.length ? R("", !0) : (t(), s("li", ko, "This level is empty."))
      ]))
    ]));
  }
}), wo = { class: "cn" }, _o = { class: "wn-filter" }, $o = {
  class: "kx-rail-body",
  "aria-label": "Contents"
}, Ot = /* @__PURE__ */ Ce({
  __name: "ConceptNavRail",
  props: {
    concepts: {},
    edges: {},
    selectedId: {}
  },
  emits: ["select", "context"],
  setup(a, { emit: u }) {
    const e = a, o = u, v = O(() => $t(e.concepts, e.edges)), r = O(() => Xt(v.value)), I = E(""), y = E(""), b = O(() => r.value.byId.get(I.value)), C = O(() => I.value ? Yt(I.value, r.value.byId, r.value.parentOf) : []), B = O(() => Kt(b.value)), M = O(() => Gt(y.value, r.value.byId, r.value.parentOf));
    function z(h) {
      const d = r.value.byId.get(h);
      if (d && d.children.length) return h;
      const _ = r.value.parentOf.get(h);
      return _ || v.value[0]?.concept.id || h;
    }
    function L() {
      return v.value[0]?.concept.id || "";
    }
    function Z(h) {
      const d = h ? z(h) : I.value || L();
      d && d !== I.value && (I.value = d);
    }
    function G(h) {
      I.value = h.id, y.value = "", o("select", h.id);
    }
    function D(h) {
      o("select", h.id);
    }
    function X() {
      const h = r.value.parentOf.get(I.value);
      h && (I.value = h, o("select", h));
    }
    return de(() => e.selectedId, (h) => Z(h), { immediate: !0 }), de([() => r.value, I], () => {
      if (I.value && r.value.byId.has(I.value)) return;
      const h = e.selectedId ? z(e.selectedId) : L();
      h && (I.value = h);
    }, { immediate: !0 }), (h, d) => (t(), s("div", wo, [
      l("div", _o, [
        $(m(A), {
          class: "wn-filter-ic",
          icon: "tabler:filter-search",
          "aria-hidden": "true"
        }),
        Ne(l("input", {
          "onUpdate:modelValue": d[0] || (d[0] = (_) => y.value = _),
          class: "wn-filter-input",
          type: "text",
          placeholder: "Filter topics & pages…",
          "aria-label": "Filter the contents"
        }, null, 512), [
          [je, y.value]
        ]),
        y.value ? (t(), s("button", {
          key: 0,
          class: "wn-filter-x",
          "aria-label": "Clear filter",
          onClick: d[1] || (d[1] = (_) => y.value = "")
        }, [
          $(m(A), {
            icon: "tabler:x",
            "aria-hidden": "true"
          })
        ])) : R("", !0)
      ]),
      l("nav", $o, [
        $(xo, {
          crumbs: C.value,
          entries: B.value,
          "selected-id": a.selectedId,
          query: y.value,
          results: M.value,
          onOpen: D,
          onEnter: G,
          onUp: X,
          onContext: d[2] || (d[2] = (_) => o("context", _))
        }, null, 8, ["crumbs", "entries", "selected-id", "query", "results"])
      ])
    ]));
  }
}), Co = {
  key: 0,
  class: "kb-menu-title"
}, Io = {
  key: 0,
  class: "kb-menu-sep",
  role: "separator"
}, Mo = ["disabled", "onClick"], Tt = /* @__PURE__ */ Ce({
  __name: "NodeMenu",
  props: {
    open: { type: Boolean },
    x: {},
    y: {},
    title: {},
    items: {}
  },
  emits: ["pick", "close"],
  setup(a, { emit: u }) {
    const e = a, o = u, v = O(() => {
      const b = e.items.filter((L) => !L.divider).length, C = e.items.filter((L) => L.divider).length, B = (e.title ? 30 : 0) + 10 + b * 34 + C * 9, M = Math.max(8, Math.min(e.x, window.innerWidth - 224 - 8)), z = Math.max(8, Math.min(e.y, window.innerHeight - B - 8));
      return { left: `${M}px`, top: `${z}px`, width: "224px" };
    });
    function r(y) {
      y.key === "Escape" && o("close");
    }
    ct(() => window.addEventListener("keydown", r)), Qe(() => window.removeEventListener("keydown", r));
    function I(y) {
      y.disabled || y.divider || (o("pick", y.id), o("close"));
    }
    return (y, b) => a.open ? (t(), s("div", {
      key: 0,
      class: "kb-menu-backdrop",
      onMousedown: b[2] || (b[2] = (C) => o("close")),
      onContextmenu: b[3] || (b[3] = Oe((C) => o("close"), ["prevent"])),
      onWheel: b[4] || (b[4] = Oe((C) => o("close"), ["prevent"]))
    }, [
      l("div", {
        class: "kb-menu",
        style: $e(v.value),
        role: "menu",
        onMousedown: b[0] || (b[0] = Oe(() => {
        }, ["stop"])),
        onContextmenu: b[1] || (b[1] = Oe(() => {
        }, ["prevent", "stop"]))
      }, [
        a.title ? (t(), s("div", Co, F(a.title), 1)) : R("", !0),
        (t(!0), s(ne, null, fe(a.items, (C, B) => (t(), s(ne, {
          key: C.id + ":" + B
        }, [
          C.divider ? (t(), s("div", Io)) : (t(), s("button", {
            key: 1,
            class: we(["kb-menu-item", { danger: C.danger, disabled: C.disabled }]),
            disabled: C.disabled,
            role: "menuitem",
            onClick: (M) => I(C)
          }, [
            C.icon ? (t(), se(m(A), {
              key: 0,
              icon: C.icon,
              class: "kb-menu-ic",
              "aria-hidden": "true"
            }, null, 8, ["icon"])) : R("", !0),
            l("span", null, F(C.label), 1)
          ], 10, Mo))
        ], 64))), 128))
      ], 36)
    ], 32)) : R("", !0);
  }
}), Et = "kb10:wiki:navWidth", So = 220, Ro = 560;
function Dt(a) {
  return Math.max(So, Math.min(Ro, a));
}
function Oo() {
  const a = Number(localStorage.getItem(Et));
  return Number.isFinite(a) && a > 0 ? Dt(a) : 300;
}
function Lt() {
  const a = E(Oo()), u = E(null), e = E(!1);
  function o(I) {
    const y = u.value;
    if (!y) return;
    const b = y.getBoundingClientRect();
    a.value = Dt(I.clientX - b.left);
  }
  function v() {
    e.value = !1, window.removeEventListener("pointermove", o), window.removeEventListener("pointerup", v), localStorage.setItem(Et, String(Math.round(a.value)));
  }
  function r(I) {
    I.preventDefault(), e.value = !0, window.addEventListener("pointermove", o), window.addEventListener("pointerup", v);
  }
  return Qe(v), { navWidth: a, railRef: u, navDragging: e, onStart: r };
}
const To = { class: "kb-railtop" }, Eo = { class: "kb-railtop-acts" }, Do = {
  key: 0,
  class: "kx-main-scroll"
}, Lo = {
  key: 1,
  class: "kx-main-scroll wk-doc-inner"
}, Fo = {
  key: 0,
  class: "wk-pagebar"
}, No = {
  key: 0,
  class: "wk-crumbs",
  "aria-label": "Wiki path"
}, Uo = ["onClick"], Bo = {
  key: 1,
  class: "wk-tools"
}, zo = /* @__PURE__ */ Ce({
  __name: "WikiView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    loading: { type: Boolean }
  },
  emits: ["select", "changed", "reload"],
  setup(a, { emit: u }) {
    const e = a, o = u, { navWidth: v, railRef: r, navDragging: I, onStart: y } = Lt(), b = O(() => {
      const N = /* @__PURE__ */ new Map();
      for (const k of e.concepts) N.set(k.id, k);
      return N;
    }), C = O(() => e.selectedId && b.value.get(e.selectedId) || null), B = O(() => !!C.value && C.value.node_type !== "document"), M = O(() => {
      const N = /* @__PURE__ */ new Map();
      for (const k of e.edges)
        (k.edge_type === "subtopic_of" || k.edge_type === "categorized_as") && b.value.has(k.from_node_id) && b.value.has(k.to_node_id) && N.set(k.from_node_id, k.to_node_id);
      return N;
    }), z = O(() => {
      const N = [];
      let k = e.selectedId;
      const W = /* @__PURE__ */ new Set();
      for (; k && !W.has(k); ) {
        W.add(k);
        const pe = b.value.get(k);
        if (!pe) break;
        N.unshift(pe), k = M.value.get(k);
      }
      return N.slice(0, -1).filter((pe) => !pe.is_root);
    }), L = E({
      open: !1,
      x: 0,
      y: 0,
      concept: null
    }), Z = O(() => {
      const N = L.value.concept;
      return N ? N.node_type === "document" ? [{ id: "open", label: "Open", icon: "tabler:arrow-right" }] : [
        { id: "open", label: "Open", icon: "tabler:arrow-right" },
        { id: "sep", divider: !0 },
        { id: "add", label: "Add child", icon: "tabler:plus" },
        { id: "rename", label: "Rename", icon: "tabler:pencil" },
        { id: "move", label: "Move to…", icon: "tabler:arrow-up-right", disabled: !!N.is_root },
        { id: "delete", label: "Delete", icon: "tabler:trash", danger: !0, disabled: !!N.is_root }
      ] : [];
    });
    function G(N) {
      L.value = { open: !0, x: N.x, y: N.y, concept: N.concept };
    }
    const D = E(null);
    function X() {
      if (!C.value) return;
      const k = D.value?.$el?.getBoundingClientRect();
      L.value = { open: !0, x: k ? k.right : 0, y: k ? k.bottom : 0, concept: C.value };
    }
    const h = E(""), d = E(null);
    function _(N) {
      const k = L.value.concept;
      if (k) {
        if (N === "open") {
          o("select", k.id);
          return;
        }
        d.value = k, h.value = N;
      }
    }
    function T(N) {
      h.value = "", N && o("select", N), o("changed");
    }
    const P = E(!1);
    function q(N) {
      const k = b.value.get(N.id) || (N.parent_id ? b.value.get(N.parent_id) : null);
      k && o("select", k.id), P.value = !1;
    }
    const J = E("");
    function ke(N) {
      N && (J.value = ""), o("changed");
    }
    return (N, k) => (t(), s("div", {
      ref_key: "railRef",
      ref: r,
      class: we(["wk", { "wk-dragging": m(I) }]),
      style: $e({ "--kx-rail-width": m(v) + "px" })
    }, [
      a.concepts.length ? (t(), se(m(Ct), { key: 0 }, {
        rail: he(() => [
          l("div", To, [
            l("div", Eo, [
              $(m(Ee), {
                icon: "tabler:search",
                label: "Search",
                active: P.value,
                onClick: k[0] || (k[0] = (W) => P.value = !P.value)
              }, null, 8, ["active"]),
              $(m(Ee), {
                icon: "tabler:plus",
                label: "Add page",
                onClick: k[1] || (k[1] = (W) => J.value = "add")
              }),
              $(m(Ee), {
                icon: "tabler:refresh",
                label: "Refresh",
                disabled: a.loading,
                spin: a.loading,
                onClick: k[2] || (k[2] = (W) => o("reload"))
              }, null, 8, ["disabled", "spin"])
            ])
          ]),
          $(Ot, {
            concepts: a.concepts,
            edges: a.edges,
            "selected-id": a.selectedId,
            onSelect: k[3] || (k[3] = (W) => o("select", W)),
            onContext: G
          }, null, 8, ["concepts", "edges", "selected-id"]),
          l("div", {
            class: "wn-resizer",
            role: "separator",
            "aria-orientation": "vertical",
            "aria-label": "Resize navigation",
            onPointerdown: k[4] || (k[4] = //@ts-ignore
            (...W) => m(y) && m(y)(...W))
          }, [...k[11] || (k[11] = [
            l("span", { class: "wn-resizer-grip" }, null, -1)
          ])], 32)
        ]),
        default: he(() => [
          P.value ? (t(), s("div", Do, [
            $(m(It), {
              "kb-id": a.kbId,
              layout: "panel",
              ask: "",
              placeholder: "Search this wiki…",
              onOpen: q,
              onClose: k[5] || (k[5] = (W) => P.value = !1)
            }, null, 8, ["kb-id"])
          ])) : (t(), s("div", Lo, [
            z.value.length || B.value ? (t(), s("div", Fo, [
              z.value.length ? (t(), s("nav", No, [
                (t(!0), s(ne, null, fe(z.value, (W, pe) => (t(), s(ne, {
                  key: W.id
                }, [
                  pe ? (t(), se(m(A), {
                    key: 0,
                    class: "wk-crumb-sep",
                    icon: "tabler:chevron-right",
                    "aria-hidden": "true"
                  })) : R("", !0),
                  l("button", {
                    class: "wk-crumb",
                    onClick: (ge) => o("select", W.id)
                  }, F(W.label || W.id), 9, Uo)
                ], 64))), 128))
              ])) : R("", !0),
              B.value ? (t(), s("div", Bo, [
                $(m(Ee), {
                  ref_key: "structBtnRef",
                  ref: D,
                  icon: "tabler:dots",
                  label: "Edit structure",
                  size: "sm",
                  active: !!h.value,
                  onClick: X
                }, null, 8, ["active"])
              ])) : R("", !0)
            ])) : R("", !0),
            h.value ? (t(), se(Rt, {
              key: 1,
              "kb-id": a.kbId,
              mode: h.value,
              target: d.value,
              concepts: a.concepts,
              edges: a.edges,
              onSaved: T,
              onClose: k[6] || (k[6] = (W) => h.value = "")
            }, null, 8, ["kb-id", "mode", "target", "concepts", "edges"])) : R("", !0),
            $(jn, {
              "kb-id": a.kbId,
              concept: C.value,
              edges: a.edges,
              "concepts-by-id": b.value,
              onNavigate: k[7] || (k[7] = (W) => o("select", W.id))
            }, null, 8, ["kb-id", "concept", "edges", "concepts-by-id"])
          ]))
        ]),
        _: 1
      })) : (t(), se(Mt, {
        key: 1,
        icon: "tabler:book-2",
        title: "This wiki is empty",
        hint: "Add pages to grow it — concepts, their subtopics, and the links between them appear here as a navigable documentation tree.",
        cta: "Add the first page",
        "cta-icon": "tabler:plus",
        onCta: k[8] || (k[8] = (W) => J.value = "add")
      })),
      $(m(Ge), {
        open: J.value === "add",
        title: "Add a page",
        icon: "tabler:plus",
        onClose: k[9] || (k[9] = (W) => J.value = "")
      }, {
        default: he(() => [
          $(St, {
            "kb-id": a.kbId,
            noun: "page",
            onChanged: ke
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      $(Tt, {
        open: L.value.open,
        x: L.value.x,
        y: L.value.y,
        items: Z.value,
        onPick: _,
        onClose: k[10] || (k[10] = (W) => L.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"])
    ], 6));
  }
}), Ao = 0.81, mt = 144;
class Po {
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
  constructor(u, e, o, v, r) {
    this.nodes = u, this.links = e, this.width = o, this.height = v, this.charge = r;
  }
  // One integration step. Returns true while still cooling.
  tick() {
    this.alpha += (this.alphaTarget - this.alpha) * this.alphaDecay;
    const u = this.alpha;
    return this.applyCharge(u), this.applyLinks(u), this.applyCenter(u), this.applyCollide(), this.integrate(), this.alpha >= this.alphaMin || this.alphaTarget > 0;
  }
  // ── Barnes-Hut many-body repulsion (O(n log n)) ──────────────────────────
  applyCharge(u) {
    const e = this.nodes, o = e.length;
    if (o < 2) return;
    let v = 1 / 0, r = 1 / 0, I = -1 / 0, y = -1 / 0;
    for (let M = 0; M < o; M++) {
      const z = e[M];
      z.x < v && (v = z.x), z.x > I && (I = z.x), z.y < r && (r = z.y), z.y > y && (y = z.y);
    }
    const b = Math.max(I - v, y - r, 1) + 1, C = { x0: v, y0: r, x1: v + b, y1: r + b, mass: 0, cx: 0, cy: 0, node: null, kids: null };
    for (let M = 0; M < o; M++) this.insert(C, e[M]);
    this.computeMass(C);
    const B = this.charge * u;
    for (let M = 0; M < o; M++) this.repel(e[M], C, B);
  }
  // Insert p into the subtree rooted at q, subdividing leaves as needed.
  insert(u, e) {
    for (; u.kids; ) u = this.kid(u, e);
    if (u.node === null) {
      u.node = e;
      return;
    }
    if (u.node === e) return;
    u.node.x === e.x && u.node.y === e.y && (e.x += (Math.random() - 0.5) * 0.5, e.y += (Math.random() - 0.5) * 0.5);
    const o = u.node;
    u.node = null, u.kids = [null, null, null, null], this.insert(this.kid(u, o), o), this.insert(this.kid(u, e), e);
  }
  // Return the child quad of q containing point p, creating it on demand.
  kid(u, e) {
    const o = (u.x0 + u.x1) / 2, v = (u.y0 + u.y1) / 2, r = e.x >= o, I = e.y >= v, y = (I ? 2 : 0) + (r ? 1 : 0);
    let b = u.kids[y];
    return b || (b = {
      x0: r ? o : u.x0,
      x1: r ? u.x1 : o,
      y0: I ? v : u.y0,
      y1: I ? u.y1 : v,
      mass: 0,
      cx: 0,
      cy: 0,
      node: null,
      kids: null
    }, u.kids[y] = b), b;
  }
  computeMass(u) {
    if (!u.kids) {
      u.node && (u.mass = 1, u.cx = u.node.x, u.cy = u.node.y);
      return;
    }
    let e = 0, o = 0, v = 0;
    for (const r of u.kids)
      r && (this.computeMass(r), r.mass !== 0 && (e += r.mass, o += r.cx * r.mass, v += r.cy * r.mass));
    u.mass = e, e > 0 && (u.cx = o / e, u.cy = v / e);
  }
  repel(u, e, o) {
    if (e.mass === 0 || e.node === u) return;
    let v = e.cx - u.x, r = e.cy - u.y, I = v * v + r * r;
    I === 0 && (v = (Math.random() - 0.5) * 0.01, r = (Math.random() - 0.5) * 0.01, I = v * v + r * r);
    const y = e.x1 - e.x0;
    if (!e.kids || y * y / I < Ao) {
      const b = I < mt ? mt : I, C = Math.sqrt(I), B = o * e.mass / b;
      u.vx -= v / C * B, u.vy -= r / C * B;
      return;
    }
    for (const b of e.kids) b && this.repel(u, b, o);
  }
  applyLinks(u) {
    for (const e of this.links) {
      const o = this.nodes[e.source], v = this.nodes[e.target];
      if (!o || !v) continue;
      const r = v.x - o.x, I = v.y - o.y, y = Math.sqrt(r * r + I * I) || 1e-6, b = (y - e.distance) / y * u * e.strength, C = r * b, B = I * b;
      o.vx += C * 0.5, o.vy += B * 0.5, v.vx -= C * 0.5, v.vy -= B * 0.5;
    }
  }
  applyCenter(u) {
    const e = this.width / 2, o = this.height / 2;
    for (const v of this.nodes)
      v.vx += (e - v.x) * this.centerStrength * u, v.vy += (o - v.y) * this.centerStrength * u;
  }
  // ── Collision via uniform spatial grid (O(n) average) ────────────────────
  applyCollide() {
    const u = this.nodes, e = u.length;
    if (e < 2) return;
    let o = 0;
    for (let y = 0; y < e; y++) u[y].radius > o && (o = u[y].radius);
    const v = o * 2 + 52, r = /* @__PURE__ */ new Map(), I = (y, b) => y * 73856093 ^ b * 19349663;
    for (let y = 0; y < e; y++) {
      const b = Math.floor(u[y].x / v), C = Math.floor(u[y].y / v), B = I(b, C), M = r.get(B);
      M ? M.push(y) : r.set(B, [y]);
    }
    for (let y = 0; y < e; y++) {
      const b = u[y], C = Math.floor(b.x / v), B = Math.floor(b.y / v);
      for (let M = -1; M <= 1; M++) for (let z = -1; z <= 1; z++) {
        const L = r.get(I(C + M, B + z));
        if (L)
          for (const Z of L) {
            if (Z <= y) continue;
            const G = u[Z], D = G.x - b.x, X = G.y - b.y, h = b.radius + G.radius + 44, d = D * D + X * X;
            if (d < h * h && d > 0) {
              const _ = Math.sqrt(d), T = (h - _) / _ * 0.5, P = D * T, q = X * T;
              b.x -= P, b.y -= q, G.x += P, G.y += q;
            }
          }
      }
    }
  }
  integrate() {
    const u = this.width / 2, e = this.height / 2, o = Math.max(this.width, this.height) * 2 + 1500, v = this.maxVelocity * (1 + this.alpha * 8);
    for (const r of this.nodes)
      r.fx != null ? (r.x = r.fx, r.vx = 0) : (r.vx *= this.velocityDecay, r.vx > v ? r.vx = v : r.vx < -v && (r.vx = -v), r.x += r.vx), r.fy != null ? (r.y = r.fy, r.vy = 0) : (r.vy *= this.velocityDecay, r.vy > v ? r.vy = v : r.vy < -v && (r.vy = -v), r.y += r.vy), Number.isFinite(r.x) || (r.x = u, r.vx = 0), Number.isFinite(r.y) || (r.y = e, r.vy = 0), r.x = Math.max(u - o, Math.min(u + o, r.x)), r.y = Math.max(e - o, Math.min(e + o, r.y));
  }
  // A final, spring-free separation pass: run the collision grid repeatedly to push
  // apart any residual node overlap the cooled simulation left behind. Independent of
  // alpha and with nothing pulling nodes back together, so even a dense seed/cluster
  // ends up cleanly spaced. Cheap (O(n) per iteration).
  resolveOverlaps(u = 60) {
    for (let e = 0; e < u; e++) this.applyCollide();
  }
  // Re-energize the layout to a one-off alpha that then cools to alphaTarget.
  reheat(u = 0.3) {
    this.alpha < u && (this.alpha = u), this.alphaTarget = 0;
  }
  // Hold the layout gently "warm" at a low alpha — used during a drag so only a
  // light, continuous relaxation follows the cursor instead of a full reheat that
  // shakes the whole graph. Pair with settle() on release to cool back down.
  warm(u = 0.1) {
    this.alphaTarget = u, this.alpha < u && (this.alpha = u);
  }
  // Stop holding warm and let the layout cool to rest.
  settle() {
    this.alphaTarget = 0;
  }
}
const Vo = ["transform"], Wo = { class: "gx-links" }, Ho = ["d"], Xo = { class: "gx-nodes" }, Yo = ["transform", "onMousedown", "onMouseenter", "onContextmenu", "onDblclick"], Ko = ["r"], Go = ["fill", "stroke"], jo = ["r", "fill", "stroke", "stroke-width"], Zo = ["cx", "cy"], Qo = ["x", "y"], Jo = ["y"], qo = /* @__PURE__ */ Ce({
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
  setup(a, { expose: u, emit: e }) {
    const o = a;
    function v(g) {
      return !o.visibleIds || o.visibleIds.has(g);
    }
    function r(g) {
      return o.colors?.get(g.id) || De(g);
    }
    const I = e, y = E(null), b = E(null), C = E(0), B = E(0), M = E(1), z = E(!1);
    de(M, (g) => I("scale", g));
    const L = E([]), Z = E([]);
    let G = null, D = null, X = 0, h = "";
    const d = /* @__PURE__ */ new Map(), _ = E(null), T = O(() => o.concepts.length > 220), P = O(() => {
      if (o.highlightIds.size) return new Set(o.highlightIds);
      if (_.value) {
        const g = /* @__PURE__ */ new Set([_.value]);
        for (const S of Z.value)
          S.from === _.value && g.add(S.to), S.to === _.value && g.add(S.from);
        return g;
      }
      return null;
    });
    function q(g) {
      if (g.node_type === "document") return 8;
      if (g.is_root) return 22;
      const S = (g.edge_count || 0) + (g.document_count || 0);
      return Math.max(11, Math.min(24, 11 + S * 2));
    }
    function J() {
      const g = b.value?.getBoundingClientRect();
      return { w: g?.width || 900, h: g?.height || 640 };
    }
    function ke() {
      return o.concepts.map((g) => g.id).join("|");
    }
    function N(g, S) {
      const w = o.concepts, Y = new Map(w.map((p) => [p.id, p])), te = /* @__PURE__ */ new Map(), K = /* @__PURE__ */ new Set();
      for (const p of o.edges) {
        if (p.edge_type !== "subtopic_of" && p.edge_type !== "categorized_as" || !Y.has(p.from_node_id) || !Y.has(p.to_node_id)) continue;
        const Q = te.get(p.to_node_id) || [];
        Q.push(p.from_node_id), te.set(p.to_node_id, Q), K.add(p.from_node_id);
      }
      const be = w.filter((p) => p.is_root || !K.has(p.id)).map((p) => p.id), ve = /* @__PURE__ */ new Map(), xe = /* @__PURE__ */ new Set(), ce = (p) => {
        const Q = ve.get(p);
        if (Q !== void 0) return Q;
        if (xe.has(p)) return 1;
        xe.add(p);
        const le = te.get(p) || [];
        let me = le.length ? 0 : 1;
        for (const Fe of le) me += ce(Fe);
        return me = Math.max(1, me), ve.set(p, me), me;
      };
      for (const p of be) ce(p);
      const ue = 150, _e = /* @__PURE__ */ new Map(), Re = /* @__PURE__ */ new Set(), ze = /* @__PURE__ */ new Set();
      let Ae = 0;
      const i = (p, Q, le, me) => {
        if (ze.has(p)) return;
        ze.add(p), Re.add(p);
        const Fe = (le + me) / 2, We = Q * ue, rt = Ae++ * 2.399963;
        _e.set(p, { x: g + We * Math.cos(Fe) + Math.cos(rt) * 4, y: S + We * Math.sin(Fe) + Math.sin(rt) * 4 });
        const tt = te.get(p) || [];
        if (!tt.length) return;
        const Ft = tt.reduce((Xe, Ye) => Xe + ce(Ye), 0) || 1;
        let nt = le;
        for (const Xe of tt) {
          const Ye = (me - le) * (ce(Xe) / Ft);
          i(Xe, Q + 1, nt, nt + Ye), nt += Ye;
        }
      };
      if (be.length === 1)
        i(be[0], 0, -Math.PI / 2, Math.PI * 1.5);
      else {
        const p = be.reduce((le, me) => le + ce(me), 0) || 1;
        let Q = -Math.PI / 2;
        for (const le of be) {
          const me = Math.PI * 2 * (ce(le) / p);
          i(le, 1, Q, Q + me), Q += me;
        }
      }
      const n = w.filter((p) => !Re.has(p.id));
      if (n.length) {
        let p = ue;
        for (const Q of _e.values()) {
          const le = Math.hypot(Q.x - g, Q.y - S);
          le > p && (p = le);
        }
        n.forEach((Q, le) => {
          const me = le / n.length * Math.PI * 2;
          _e.set(Q.id, { x: g + (p + ue) * Math.cos(me), y: S + (p + ue) * Math.sin(me) });
        });
      }
      return _e;
    }
    function k() {
      const { w: g, h: S } = J(), w = g / 2, Y = S / 2, te = o.concepts, K = te.length, be = N(w, Y);
      if (K < 3) return be;
      const ve = /* @__PURE__ */ new Map();
      te.forEach((i, n) => ve.set(i.id, n));
      const xe = te.map((i) => {
        const n = be.get(i.id) || { x: w, y: Y };
        return { id: i.id, x: n.x, y: n.y, vx: 0, vy: 0, fx: null, fy: null, radius: q(i) };
      }), ce = K > 250 ? 150 : 120, ue = K > 250 ? -1100 : -700, _e = o.edges.filter((i) => ve.has(i.from_node_id) && ve.has(i.to_node_id)).map((i) => ({
        source: ve.get(i.from_node_id),
        target: ve.get(i.to_node_id),
        distance: i.edge_type === "subtopic_of" ? ce * 0.8 : ce,
        strength: i.edge_type === "subtopic_of" ? 0.7 : 0.3
      })), Re = new Po(xe, _e, g, S, ue), ze = K > 600 ? 70 : K > 250 ? 110 : 150;
      for (let i = 0; i < ze; i++) Re.tick();
      Re.resolveOverlaps(K > 600 ? 50 : 80);
      const Ae = /* @__PURE__ */ new Map();
      for (const i of xe) Ae.set(i.id, { x: i.x, y: i.y });
      return Ae;
    }
    function W(g) {
      const { w: S, h: w } = J();
      if ((S < 2 || w < 2) && X < 60) {
        X++, requestAnimationFrame(() => W(g));
        return;
      }
      X = 0;
      const Y = k();
      d.clear();
      for (const [te, K] of Y) d.set(te, K);
      ye(), g && (U(), requestAnimationFrame(() => U())), z.value = !0;
    }
    function pe() {
      h = ke(), W(!0);
    }
    function ge() {
      if (!o.concepts.length) {
        L.value = [], Z.value = [], z.value = !1, h = "", d.clear();
        return;
      }
      const g = ke();
      if (g === h) {
        ye();
        return;
      }
      const S = !h;
      h = g, st(() => W(S));
    }
    function ye() {
      L.value = o.concepts.filter((g) => v(g.id)).map((g) => {
        const S = d.get(g.id) || { x: 0, y: 0 };
        return { id: g.id, x: S.x, y: S.y, radius: q(g), concept: g, isDoc: g.node_type === "document" };
      }), Z.value = o.edges.filter((g) => d.has(g.from_node_id) && d.has(g.to_node_id) && v(g.from_node_id) && v(g.to_node_id)).map((g) => {
        const S = d.get(g.from_node_id), w = d.get(g.to_node_id), Y = (S.x + w.x) / 2, te = (S.y + w.y) / 2, K = w.x - S.x, be = w.y - S.y, ve = Math.hypot(K, be) || 1, xe = Math.min(28, ve * 0.12), ce = Y - be / ve * xe, ue = te + K / ve * xe;
        return {
          id: g.id,
          path: `M${S.x},${S.y} Q${ce},${ue} ${w.x},${w.y}`,
          edge_type: g.edge_type || "",
          from: g.from_node_id,
          to: g.to_node_id
        };
      });
    }
    function U() {
      if (!d.size) return;
      const { w: g, h: S } = J();
      let w = 1 / 0, Y = 1 / 0, te = -1 / 0, K = -1 / 0;
      for (const ue of o.concepts) {
        if (!v(ue.id)) continue;
        const _e = d.get(ue.id);
        if (!_e) continue;
        const Re = q(ue);
        w = Math.min(w, _e.x - Re), Y = Math.min(Y, _e.y - Re), te = Math.max(te, _e.x + Re), K = Math.max(K, _e.y + Re);
      }
      if (!Number.isFinite(w)) return;
      const be = Math.max(64, Math.min(g, S) * 0.12);
      w -= be, Y -= be, te += be, K += be;
      const ve = Math.max(te - w, 1), xe = Math.max(K - Y, 1), ce = Math.max(0.25, Math.min(g / ve, S / xe, 1.25));
      M.value = ce, C.value = (g - ve * ce) / 2 - w * ce, B.value = (S - xe * ce) / 2 - Y * ce;
    }
    function re(g) {
      const S = d.get(g);
      if (!S) return;
      const { w, h: Y } = J(), te = Math.max(M.value, 1.1);
      M.value = te, C.value = w / 2 - S.x * te, B.value = Y / 2 - S.y * te;
    }
    let ie = !1, oe = !1, c = { x: 0, y: 0, tx: 0, ty: 0 };
    function x(g) {
      g.preventDefault();
      const S = y.value.getBoundingClientRect(), w = g.clientX - S.left, Y = g.clientY - S.top, te = g.deltaY < 0 ? 1.12 : 1 / 1.12, K = Math.max(0.1, Math.min(6, M.value * te));
      C.value = w - (w - C.value) * (K / M.value), B.value = Y - (Y - B.value) * (K / M.value), M.value = K;
    }
    function f(g) {
      g.button === 0 && (ie = !0, oe = !1, c = { x: g.clientX, y: g.clientY, tx: C.value, ty: B.value }, window.addEventListener("mousemove", V), window.addEventListener("mouseup", H));
    }
    function V(g) {
      ie && (Math.abs(g.clientX - c.x) + Math.abs(g.clientY - c.y) > 3 && (oe = !0), C.value = c.tx + (g.clientX - c.x), B.value = c.ty + (g.clientY - c.y));
    }
    function H() {
      ie && !oe && I("select", null), ie = !1, window.removeEventListener("mousemove", V), window.removeEventListener("mouseup", H);
    }
    let j = null, ee = !1, Te = 0, Ie = 0;
    function Ue(g, S) {
      g.button === 0 && (g.stopPropagation(), d.has(S) && (j = S, ee = !1, Te = g.clientX, Ie = g.clientY, window.addEventListener("mousemove", Ve), window.addEventListener("mouseup", Be)));
    }
    function Ve(g) {
      if (!j || !y.value) return;
      if (!ee) {
        const te = g.clientX - Te, K = g.clientY - Ie;
        if (te * te + K * K < 9) return;
        ee = !0;
      }
      const S = y.value.getBoundingClientRect(), w = (g.clientX - S.left - C.value) / M.value, Y = (g.clientY - S.top - B.value) / M.value;
      Number.isFinite(w) && Number.isFinite(Y) && (d.set(j, { x: w, y: Y }), ye());
    }
    let Se = 0;
    function Be() {
      const g = j, S = ee;
      if (j = null, window.removeEventListener("mousemove", Ve), window.removeEventListener("mouseup", Be), S || !g) return;
      const w = Date.now();
      if (w - Se < 350) {
        Se = 0;
        return;
      }
      Se = w, I("select", o.selectedId === g ? null : g);
    }
    function Je(g) {
      const { w: S, h: w } = J(), Y = Math.max(0.1, Math.min(6, M.value * g));
      C.value = S / 2 - (S / 2 - C.value) * (Y / M.value), B.value = w / 2 - (w / 2 - B.value) * (Y / M.value), M.value = Y;
    }
    function qe(g) {
      return !!P.value && !P.value.has(g);
    }
    function Le(g) {
      const S = ["gx-link"];
      g.edge_type === "subtopic_of" ? S.push("subtopic") : S.push("categorized");
      const w = P.value;
      return w && (w.has(g.from) && w.has(g.to) ? S.push("lit") : S.push("faded")), S;
    }
    function et(g) {
      return !T.value || g.concept.is_root || g.id === o.selectedId || g.id === _.value;
    }
    return de(
      () => [o.concepts, o.edges],
      () => ge(),
      { immediate: !0, deep: !1 }
    ), de(() => o.visibleIds, () => {
      h && ye();
    }), de(b, (g) => {
      g && !G && (G = new ResizeObserver(() => {
        o.concepts.length && (D && clearTimeout(D), D = setTimeout(() => {
          h && U();
        }, 120));
      }), G.observe(g)), g && o.concepts.length && !h && ge();
    }), Nt(() => {
      G?.disconnect(), D && clearTimeout(D), H(), window.removeEventListener("mousemove", Ve), window.removeEventListener("mouseup", Be);
    }), u({ fit: U, focus: re, zoomBy: Je, relayout: pe }), (g, S) => (t(), s("div", {
      ref_key: "containerRef",
      ref: b,
      class: "gx-canvas"
    }, [
      (t(), s("svg", {
        ref_key: "svgRef",
        ref: y,
        class: "gx-svg",
        onWheel: x,
        onMousedown: f,
        onContextmenu: S[1] || (S[1] = Oe(() => {
        }, ["prevent"]))
      }, [
        S[2] || (S[2] = l("defs", null, [
          l("pattern", {
            id: "gx-grid",
            width: "26",
            height: "26",
            patternUnits: "userSpaceOnUse"
          }, [
            l("circle", {
              cx: "1",
              cy: "1",
              r: "1",
              class: "gx-grid-dot"
            })
          ])
        ], -1)),
        S[3] || (S[3] = l("rect", {
          class: "gx-grid-bg",
          x: "-50%",
          y: "-50%",
          width: "200%",
          height: "200%",
          fill: "url(#gx-grid)"
        }, null, -1)),
        l("g", {
          transform: `translate(${C.value},${B.value}) scale(${M.value})`,
          style: $e({ opacity: z.value ? 1 : 0, transition: "opacity .35s ease" })
        }, [
          l("g", Wo, [
            (t(!0), s(ne, null, fe(Z.value, (w) => (t(), s("path", {
              key: w.id,
              d: w.path,
              class: we(Le(w))
            }, null, 10, Ho))), 128))
          ]),
          l("g", Xo, [
            (t(!0), s(ne, null, fe(L.value, (w) => (t(), s("g", {
              key: w.id,
              transform: `translate(${w.x},${w.y})`,
              class: we(["gx-node", { dim: qe(w.id), sel: w.id === a.selectedId, hov: w.id === _.value }]),
              onMousedown: (Y) => Ue(Y, w.id),
              onMouseenter: (Y) => _.value = w.id,
              onMouseleave: S[0] || (S[0] = (Y) => _.value = null),
              onContextmenu: Oe((Y) => I("node-context", { id: w.id, x: Y.clientX, y: Y.clientY }), ["prevent", "stop"]),
              onDblclick: Oe((Y) => I("node-dblclick", w.id), ["stop"])
            }, [
              w.id === a.selectedId ? (t(), s("circle", {
                key: 0,
                r: w.radius + 7,
                class: "gx-halo",
                style: $e({ stroke: r(w.concept).fill })
              }, null, 12, Ko)) : R("", !0),
              w.isDoc ? (t(), s("rect", {
                key: 1,
                x: -8,
                y: -6,
                width: "16",
                height: "12",
                rx: "3",
                fill: r(w.concept).fill,
                stroke: r(w.concept).stroke,
                "stroke-width": "1.5",
                class: "gx-shape"
              }, null, 8, Go)) : (t(), s("circle", {
                key: 2,
                r: w.radius,
                fill: r(w.concept).fill,
                stroke: r(w.concept).stroke,
                "stroke-width": w.concept.is_root ? 3 : 2,
                class: "gx-shape"
              }, null, 8, jo)),
              !w.isDoc && (w.concept.document_count || 0) > 0 ? (t(), s(ne, { key: 3 }, [
                l("circle", {
                  cx: w.radius * 0.72,
                  cy: -w.radius * 0.72,
                  r: "7.5",
                  class: "gx-badge-bg"
                }, null, 8, Zo),
                l("text", {
                  x: w.radius * 0.72,
                  y: -w.radius * 0.72,
                  "text-anchor": "middle",
                  "dominant-baseline": "central",
                  class: "gx-badge-txt"
                }, F(w.concept.document_count), 9, Qo)
              ], 64)) : R("", !0),
              et(w) ? (t(), s("text", {
                key: 4,
                y: w.isDoc ? 20 : w.radius + 15,
                "text-anchor": "middle",
                class: we(["gx-label", { root: w.concept.is_root }])
              }, F(m(jt)(w.concept.label, w.isDoc ? 26 : 24)), 11, Jo)) : R("", !0)
            ], 42, Yo))), 128))
          ])
        ], 12, Vo)
      ], 544))
    ], 512));
  }
}), el = { class: "gx-ins-id" }, tl = { class: "gx-ins-name" }, nl = { class: "gx-ins-body" }, ol = { class: "gx-ins-stats" }, ll = {
  key: 0,
  class: "gx-stat"
}, sl = {
  key: 1,
  class: "gx-stat"
}, al = {
  key: 1,
  class: "gx-rel-group"
}, il = { class: "gx-rel-title" }, cl = { class: "kc-refs" }, rl = ["onClick"], ul = { class: "kc-ref-label" }, dl = {
  key: 0,
  class: "gx-rel-group"
}, vl = { class: "gx-rel-title" }, fl = ["onClick"], pl = { class: "gx-rel-kind" }, gl = { class: "gx-rel-label" }, ml = {
  key: 1,
  class: "gx-rel-group"
}, hl = { class: "gx-rel-title" }, yl = ["onClick"], bl = { class: "gx-rel-kind" }, kl = { class: "gx-rel-label" }, xl = {
  key: 3,
  class: "gx-ins-loading"
}, wl = {
  key: 4,
  class: "gx-ins-content"
}, _l = {
  key: 0,
  class: "gx-ins-doc-t"
}, $l = ["content-type", "source"], Cl = {
  key: 0,
  class: "gx-ins-clamp-fade",
  "aria-hidden": "true"
}, Il = ["aria-expanded"], Ml = {
  key: 5,
  class: "gx-ins-empty"
}, ht = "kb10:inspect:width", Sl = 320, Rl = 860, Ol = 560, Tl = /* @__PURE__ */ Ce({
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
  setup(a, { emit: u }) {
    const e = a, o = u, v = O(() => e.colorOf?.(e.concept.id) || De(e.concept).fill);
    function r(c) {
      return e.colorOf?.(c) || De({}).fill;
    }
    const I = O(() => e.concept.node_type === "document"), y = O(() => e.edges.filter((c) => c.from_node_id === e.concept.id).map((c) => ({ id: c.id, kind: vt[c.edge_type || ""] || c.edge_type || "related", otherId: c.to_node_id, label: c.to_label || e.labelOf(c.to_node_id) }))), b = O(() => e.edges.filter((c) => c.to_node_id === e.concept.id).map((c) => ({ id: c.id, kind: vt[c.edge_type || ""] || c.edge_type || "related", otherId: c.from_node_id, label: c.from_label || e.labelOf(c.from_node_id) }))), C = O(() => y.value.length + b.value.length), B = O(() => I.value ? Zt(e.concept.id, e.edges).map((c) => ({ id: c.id, label: c.label || e.labelOf(c.id) })) : []), M = O(() => {
      if (I.value) return [e.concept.id];
      const c = [];
      for (const x of e.edges)
        x.edge_type === "categorized_as" && x.to_node_id === e.concept.id && c.push(x.from_node_id);
      return c;
    }), z = E(!1), L = E([]), Z = E(""), G = O(() => L.value.find((c) => _t(c.origMime)) || null), D = O(() => Z.value ? { text: Z.value, label: "Summary", icon: "tabler:file-description" } : e.concept.description ? { text: e.concept.description, label: "Description", icon: "tabler:align-left" } : null);
    async function X(c) {
      try {
        const { data: x } = await Me.get(`/api/v1/kb10/${e.kbId}/browse?node_id=${encodeURIComponent(c)}`);
        if (!x?.success || !x.node) return null;
        const f = x.node, V = String(f.content || "");
        if (!V.trim()) return null;
        const H = f.metadata || {}, j = String(H.original_mime_type || H.source_mime || ""), ee = !!wt(H);
        return {
          id: c,
          title: H.title || H.filename || H.original_filename || e.labelOf(c),
          content: V,
          contentType: f.content_type || "text/markdown",
          origMime: ee ? j : "",
          sourceUrl: `/api/v1/kb10/${e.kbId}/nodes/${encodeURIComponent(c)}/source`
        };
      } catch {
        return null;
      }
    }
    async function h(c) {
      try {
        const { data: x } = await Me.get(`/api/v1/kb10/${e.kbId}/browse?parent_id=${encodeURIComponent(c)}&include_content=true&limit=200`);
        if (!x?.success) return "";
        const f = x.nodes?.find((V) => V.node_type === "summary");
        return String(f?.content || "");
      } catch {
        return "";
      }
    }
    let d = 0;
    async function _() {
      const c = ++d;
      L.value = [], Z.value = "", ge.value = !1, ye.value = !1;
      const x = M.value;
      if (x.length) {
        z.value = !0;
        try {
          const f = await Promise.all(x.map(X));
          if (c !== d) return;
          if (L.value = f.filter((V) => V != null), I.value) {
            const V = await h(e.concept.id);
            if (c !== d) return;
            Z.value = V;
          }
        } finally {
          c === d && (z.value = !1);
        }
      }
    }
    de(G, (c) => {
      o("original-available", c ? { contentType: c.origMime, sourceUrl: c.sourceUrl, title: c.title } : null);
    }, { immediate: !0 });
    function T(c) {
      return Math.max(Sl, Math.min(Rl, c));
    }
    function P() {
      const c = Number(localStorage.getItem(ht));
      return Number.isFinite(c) && c > 0 ? T(c) : 430;
    }
    const q = E(P()), J = E(null), ke = E(!1);
    function N(c) {
      const x = J.value;
      if (!x) return;
      const f = x.getBoundingClientRect();
      q.value = T(f.right - c.clientX);
    }
    function k() {
      ke.value = !1, window.removeEventListener("pointermove", N), window.removeEventListener("pointerup", k), localStorage.setItem(ht, String(Math.round(q.value)));
    }
    function W(c) {
      c.preventDefault(), ke.value = !0, window.addEventListener("pointermove", N), window.addEventListener("pointerup", k);
    }
    const pe = E(null), ge = E(!1), ye = E(!1);
    function U() {
      const c = pe.value;
      if (!c) {
        ye.value = !1;
        return;
      }
      ye.value = c.scrollHeight - Ol > 24;
    }
    let re = null;
    function ie() {
      re?.disconnect();
      const c = pe.value;
      c && (re = new ResizeObserver(() => U()), re.observe(c), st(U));
    }
    const oe = O(() => ye.value && !ge.value);
    return de([L, z], () => {
      z.value || st(ie);
    }), de(() => e.concept.id, _, { immediate: !0 }), Qe(() => {
      re?.disconnect(), k();
    }), (c, x) => (t(), s("aside", {
      ref_key: "asideRef",
      ref: J,
      class: we(["gx-inspect", { dragging: ke.value }]),
      style: $e({ width: q.value + "px" })
    }, [
      l("div", {
        class: "gx-ins-resizer",
        role: "separator",
        "aria-orientation": "vertical",
        "aria-label": "Resize inspector",
        onPointerdown: W
      }, [...x[3] || (x[3] = [
        l("span", { class: "gx-ins-resizer-grip" }, null, -1)
      ])], 32),
      l("header", {
        class: "gx-ins-h",
        style: $e({ "--accent": v.value })
      }, [
        x[4] || (x[4] = l("span", { class: "gx-ins-dot" }, null, -1)),
        l("div", el, [
          l("h3", tl, F(a.concept.label), 1),
          G.value ? (t(), se(m(bt), {
            key: 0,
            class: we(["gx-ins-orig-btn", { on: a.originalOpen }]),
            label: a.originalOpen ? "Hide original" : "View original",
            onOpen: x[0] || (x[0] = (f) => o("toggle-original"))
          }, null, 8, ["class", "label"])) : R("", !0)
        ]),
        l("button", {
          class: "gx-ins-x",
          "aria-label": "Close",
          onClick: x[1] || (x[1] = (f) => o("close"))
        }, [
          $(m(A), { icon: "tabler:x" })
        ])
      ], 4),
      l("div", nl, [
        l("div", ol, [
          a.concept.document_count ? (t(), s("div", ll, [
            $(m(A), { icon: "tabler:files" }),
            l("span", null, F(a.concept.document_count) + " linked", 1)
          ])) : R("", !0),
          C.value ? (t(), s("div", sl, [
            $(m(A), { icon: "tabler:arrows-split-2" }),
            x[5] || (x[5] = l("span", null, "relations", -1)),
            $(m(tn), { value: C.value }, null, 8, ["value"])
          ])) : R("", !0)
        ]),
        D.value ? (t(), se(m(kt), {
          key: a.concept.id,
          icon: D.value.icon,
          label: D.value.label,
          text: D.value.text,
          collapsible: ""
        }, null, 8, ["icon", "label", "text"])) : R("", !0),
        B.value.length ? (t(), s("section", al, [
          l("div", il, [
            $(m(A), { icon: "tabler:link" }),
            x[6] || (x[6] = ae("Filed under", -1))
          ]),
          l("div", cl, [
            (t(!0), s(ne, null, fe(B.value, (f) => (t(), s("button", {
              key: f.id,
              class: "kc-ref",
              onClick: (V) => o("select", f.id)
            }, [
              l("span", {
                class: "kc-ref-dot",
                style: $e({ background: r(f.id) })
              }, null, 4),
              l("span", ul, F(f.label), 1),
              $(m(A), {
                class: "kc-ref-go",
                icon: "tabler:arrow-up-right"
              })
            ], 8, rl))), 128))
          ])
        ])) : R("", !0),
        I.value ? R("", !0) : (t(), s(ne, { key: 2 }, [
          y.value.length ? (t(), s("section", dl, [
            l("div", vl, [
              $(m(A), { icon: "tabler:arrow-up-right" }),
              x[7] || (x[7] = ae("Relates to", -1))
            ]),
            (t(!0), s(ne, null, fe(y.value, (f) => (t(), s("button", {
              key: f.id,
              class: "gx-rel-item",
              onClick: (V) => o("select", f.otherId)
            }, [
              l("span", pl, F(f.kind), 1),
              l("span", gl, F(f.label), 1),
              $(m(A), {
                class: "gx-rel-go",
                icon: "tabler:chevron-right"
              })
            ], 8, fl))), 128))
          ])) : R("", !0),
          b.value.length ? (t(), s("section", ml, [
            l("div", hl, [
              $(m(A), { icon: "tabler:arrow-down-left" }),
              x[8] || (x[8] = ae("Referenced by", -1))
            ]),
            (t(!0), s(ne, null, fe(b.value, (f) => (t(), s("button", {
              key: f.id,
              class: "gx-rel-item",
              onClick: (V) => o("select", f.otherId)
            }, [
              l("span", bl, F(f.kind), 1),
              l("span", kl, F(f.label), 1),
              $(m(A), {
                class: "gx-rel-go",
                icon: "tabler:chevron-right"
              })
            ], 8, yl))), 128))
          ])) : R("", !0)
        ], 64)),
        z.value ? (t(), s("div", xl, [
          $(m(A), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          x[9] || (x[9] = l("span", null, "Loading content…", -1))
        ])) : L.value.length ? (t(), s("section", wl, [
          l("div", {
            class: we(["gx-ins-clamp", { clamped: oe.value }])
          }, [
            l("div", {
              ref_key: "contentRef",
              ref: pe,
              class: "gx-ins-clamp-inner"
            }, [
              (t(!0), s(ne, null, fe(L.value, (f) => (t(), s("div", {
                key: f.id,
                class: "gx-ins-doc"
              }, [
                L.value.length > 1 ? (t(), s("div", _l, F(f.title), 1)) : R("", !0),
                l("wc-resource-view", {
                  class: "gx-ins-rv",
                  "content-type": f.contentType,
                  source: f.content
                }, null, 8, $l)
              ]))), 128))
            ], 512),
            oe.value ? (t(), s("div", Cl)) : R("", !0)
          ], 2),
          ye.value ? (t(), s("button", {
            key: 0,
            type: "button",
            class: "gx-ins-more",
            "aria-expanded": ge.value,
            onClick: x[2] || (x[2] = (f) => ge.value = !ge.value)
          }, [
            $(m(A), {
              icon: ge.value ? "tabler:chevron-up" : "tabler:chevron-down",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            ae(" " + F(ge.value ? "Show less" : "Show more"), 1)
          ], 8, Il)) : R("", !0)
        ])) : R("", !0),
        !z.value && !D.value && !L.value.length && !B.value.length && !y.value.length && !b.value.length ? (t(), s("div", Ml, [
          $(m(A), { icon: "tabler:circle-dashed" }),
          x[10] || (x[10] = l("span", null, "An isolated concept with no extracted relations or content yet.", -1))
        ])) : R("", !0)
      ])
    ], 6));
  }
}), El = ["aria-label", "aria-expanded", "title"], Dl = { key: 0 }, Ll = {
  key: 0,
  class: "gx-legend-body"
}, Fl = { class: "gx-legend-row" }, Nl = { class: "gx-legend-row" }, Ul = /* @__PURE__ */ Ce({
  __name: "GraphLegend",
  setup(a) {
    const u = E(!1);
    return (e, o) => (t(), s("div", {
      class: we(["gx-legend", { collapsed: !u.value }])
    }, [
      l("button", {
        type: "button",
        class: "gx-legend-toggle",
        "aria-label": u.value ? "Hide legend" : "Show legend",
        "aria-expanded": u.value,
        title: u.value ? "Hide legend" : "Show legend",
        onClick: o[0] || (o[0] = (v) => u.value = !u.value)
      }, [
        $(m(A), {
          icon: u.value ? "tabler:chevron-down" : "tabler:list-details"
        }, null, 8, ["icon"]),
        u.value ? R("", !0) : (t(), s("span", Dl, "Legend"))
      ], 8, El),
      u.value ? (t(), s("div", Ll, [
        o[3] || (o[3] = l("div", { class: "gx-legend-row" }, [
          l("span", { class: "gx-legend-mark gx-legend-cluster" }),
          ae(" Color = topic cluster ")
        ], -1)),
        l("div", Fl, [
          l("span", {
            class: "gx-legend-mark",
            style: $e({ background: m(ft).root.fill })
          }, null, 4),
          o[1] || (o[1] = ae(" Root concept ", -1))
        ]),
        l("div", Nl, [
          l("span", {
            class: "gx-legend-mark doc",
            style: $e({ background: m(ft).document.fill })
          }, null, 4),
          o[2] || (o[2] = ae(" Source document ", -1))
        ]),
        o[4] || (o[4] = Ut('<div class="gx-legend-sep"></div><div class="gx-legend-row"><span class="gx-legend-line subtopic"></span>subtopic</div><div class="gx-legend-row"><span class="gx-legend-line categorized"></span>categorized</div>', 3))
      ])) : R("", !0)
    ], 2));
  }
}), Bl = { class: "gx-controls" }, zl = { class: "gx-ctrl-read" }, Al = /* @__PURE__ */ Ce({
  __name: "GraphControls",
  props: {
    scale: {}
  },
  emits: ["zoom-in", "zoom-out", "fit"],
  setup(a, { emit: u }) {
    const e = u;
    return (o, v) => (t(), s("div", Bl, [
      l("button", {
        class: "gx-ctrl",
        type: "button",
        title: "Zoom in",
        "aria-label": "Zoom in",
        onClick: v[0] || (v[0] = (r) => e("zoom-in"))
      }, [
        $(m(A), { icon: "tabler:plus" })
      ]),
      l("div", zl, F(Math.round(a.scale * 100)) + "%", 1),
      l("button", {
        class: "gx-ctrl",
        type: "button",
        title: "Zoom out",
        "aria-label": "Zoom out",
        onClick: v[1] || (v[1] = (r) => e("zoom-out"))
      }, [
        $(m(A), { icon: "tabler:minus" })
      ]),
      l("button", {
        class: "gx-ctrl fit",
        type: "button",
        title: "Fit to view",
        "aria-label": "Fit to view",
        onClick: v[2] || (v[2] = (r) => e("fit"))
      }, [
        $(m(A), { icon: "tabler:focus-centered" })
      ])
    ]));
  }
}), Pl = { class: "gx-display" }, Vl = ["title"], Wl = ["max", "value"], Hl = { class: "gx-display-lvl" }, Xl = { class: "gx-display-lvl-max" }, Yl = ["aria-checked", "title"], Kl = /* @__PURE__ */ Ce({
  __name: "GraphDisplayControls",
  props: {
    level: {},
    maxLevel: {},
    conceptsOnly: { type: Boolean },
    hiddenCount: {},
    focused: { type: Boolean }
  },
  emits: ["update:level", "toggle-concepts", "reset"],
  setup(a, { emit: u }) {
    const e = u;
    return (o, v) => (t(), s("div", Pl, [
      a.maxLevel > 1 ? (t(), s("div", {
        key: 0,
        class: "gx-display-slider",
        title: `Showing ${a.level} of ${a.maxLevel} levels`
      }, [
        $(m(A), {
          class: "gx-display-ic",
          icon: "tabler:stack-2",
          "aria-hidden": "true"
        }),
        l("input", {
          class: "gx-range",
          type: "range",
          min: "1",
          max: a.maxLevel,
          value: a.level,
          "aria-label": "Graph depth",
          onInput: v[0] || (v[0] = (r) => e("update:level", Number(r.target.value)))
        }, null, 40, Wl),
        l("span", Hl, [
          ae(F(a.level), 1),
          l("span", Xl, "/" + F(a.maxLevel), 1)
        ]),
        v[3] || (v[3] = l("span", {
          class: "gx-display-div",
          "aria-hidden": "true"
        }, null, -1))
      ], 8, Vl)) : R("", !0),
      l("button", {
        class: "gx-display-row",
        role: "switch",
        "aria-checked": a.conceptsOnly,
        title: a.conceptsOnly ? "Show document nodes" : "Hide document nodes — concepts only",
        onClick: v[1] || (v[1] = (r) => e("toggle-concepts"))
      }, [
        $(m(A), {
          icon: a.conceptsOnly ? "tabler:files-off" : "tabler:files",
          class: "gx-display-ic",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        v[5] || (v[5] = l("span", { class: "gx-display-label" }, "Concepts only", -1)),
        l("span", {
          class: we(["gx-display-sw", { on: a.conceptsOnly }])
        }, [...v[4] || (v[4] = [
          l("span", { class: "gx-display-knob" }, null, -1)
        ])], 2)
      ], 8, Yl),
      a.hiddenCount || a.focused || a.level < a.maxLevel ? (t(), s(ne, { key: 1 }, [
        v[7] || (v[7] = l("span", {
          class: "gx-display-div",
          "aria-hidden": "true"
        }, null, -1)),
        l("button", {
          class: "gx-display-reset",
          title: "Show every node and clear branch isolation",
          onClick: v[2] || (v[2] = (r) => e("reset"))
        }, [
          $(m(A), {
            icon: "tabler:arrow-back-up",
            "aria-hidden": "true"
          }),
          v[6] || (v[6] = l("span", null, "Reset", -1))
        ])
      ], 64)) : R("", !0)
    ]));
  }
});
function He(a) {
  return a !== null && typeof a == "object" && !Array.isArray(a);
}
function yt(a) {
  const u = He(a) ? a : { message: String(a) }, e = u.response, o = He(e) && e.status === 401 ? "auth-expired" : "other";
  Pe.handleError(o, u);
}
const Gl = { class: "kb-railtop" }, jl = { class: "kb-railtop-acts" }, Zl = {
  key: 0,
  class: "kx-main-scroll"
}, Ql = {
  key: 1,
  class: "gx-canvas-wrap"
}, Jl = { class: "gx-botleft" }, ql = {
  key: 0,
  class: "gx-focusbar"
}, es = ["title"], ts = { class: "gx-focusbar-name" }, ns = {
  key: 0,
  class: "gx-sparse"
}, os = { class: "gx-treat" }, ls = { class: "gx-treat-check" }, ss = { class: "ap-field" }, as = ["value"], is = { class: "ap-field" }, cs = { class: "gx-treat-actions" }, rs = /* @__PURE__ */ Ce({
  __name: "GraphView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    loading: { type: Boolean }
  },
  emits: ["select", "changed", "reload"],
  setup(a, { emit: u }) {
    const e = a, o = u, { navWidth: v, railRef: r, navDragging: I, onStart: y } = Lt(), b = E(null), C = E(1), B = /* @__PURE__ */ new Set(), M = O(() => {
      const i = /* @__PURE__ */ new Map();
      for (const n of e.concepts) i.set(n.id, n);
      return i;
    }), z = O(() => e.selectedId && M.value.get(e.selectedId) || null), L = O(() => {
      const i = /* @__PURE__ */ new Map();
      for (const n of e.concepts) i.set(n.id, n.label || n.id.slice(0, 8));
      return i;
    });
    function Z(i) {
      return L.value.get(i) || i.slice(0, 8);
    }
    const G = O(() => Qt(e.concepts, e.edges));
    function D(i) {
      return G.value.get(i)?.fill || De({}).fill;
    }
    const X = O(() => {
      const i = /* @__PURE__ */ new Map();
      for (const n of e.edges)
        (n.edge_type === "subtopic_of" || n.edge_type === "categorized_as") && M.value.has(n.from_node_id) && M.value.has(n.to_node_id) && i.set(n.from_node_id, n.to_node_id);
      return i;
    }), h = O(() => {
      const i = /* @__PURE__ */ new Map();
      for (const n of e.edges) {
        if (n.from_node_id === n.to_node_id) continue;
        const p = i.get(n.to_node_id) || [];
        p.push(n.from_node_id), i.set(n.to_node_id, p);
      }
      return i;
    });
    function d(i) {
      const n = /* @__PURE__ */ new Set([i]), p = [i];
      for (; p.length; ) {
        const Q = p.pop();
        for (const le of h.value.get(Q) || [])
          n.has(le) || (n.add(le), p.push(le));
      }
      return n;
    }
    const _ = O(() => {
      const i = /* @__PURE__ */ new Map(), n = X.value, p = (Q, le) => {
        const me = i.get(Q);
        if (me !== void 0) return me;
        const Fe = n.get(Q);
        if (Fe === void 0 || le.has(Q))
          return i.set(Q, 0), 0;
        le.add(Q);
        const We = p(Fe, le) + 1;
        return i.set(Q, We), We;
      };
      for (const Q of e.concepts) p(Q.id, /* @__PURE__ */ new Set());
      return i;
    }), T = O(() => k.value ? _.value.get(k.value) ?? 0 : 0);
    function P(i) {
      return (_.value.get(i) ?? 0) - T.value;
    }
    const q = O(() => {
      let i = 1;
      const n = re.value;
      for (const p of e.concepts) {
        if (n && !n.has(p.id)) continue;
        const Q = P(p.id);
        Q > i && (i = Q);
      }
      return i;
    }), J = E(99), ke = O(() => Math.min(J.value, q.value)), N = E(/* @__PURE__ */ new Set()), k = E(null), W = E(!1);
    function pe(i) {
      J.value = i;
    }
    function ge(i) {
      const n = new Set(N.value);
      n.add(i), N.value = n, e.selectedId && n.has(e.selectedId) && o("select", "");
    }
    function ye(i) {
      const n = new Set(N.value);
      for (const p of d(i)) n.add(p);
      N.value = n, e.selectedId && n.has(e.selectedId) && o("select", "");
    }
    const U = O(() => k.value && e.concepts.find((i) => i.id === k.value) || null), re = O(() => k.value ? d(k.value) : null);
    function ie(i) {
      k.value = k.value === i ? null : i, k.value && o("select", i);
    }
    function oe(i) {
      k.value = i, o("select", i);
    }
    function c() {
      if (!k.value) return;
      const i = X.value.get(k.value);
      i && M.value.has(i) && !M.value.get(i)?.is_root ? (k.value = i, o("select", i)) : k.value = null;
    }
    const x = O(() => {
      if (!k.value) return "";
      const i = X.value.get(k.value), n = i ? M.value.get(i) : null;
      return n && !n.is_root ? n.label || "parent" : "all";
    });
    function f() {
      k.value = null;
    }
    function V() {
      N.value = /* @__PURE__ */ new Set(), k.value = null, J.value = 99, W.value = !1;
    }
    de(k, () => {
      J.value = 99;
    });
    const H = O(() => {
      const i = re.value;
      if (!i && !W.value && !N.value.size && ke.value >= q.value) return null;
      const n = /* @__PURE__ */ new Set();
      for (const p of e.concepts)
        i && !i.has(p.id) || P(p.id) > ke.value || W.value && p.node_type === "document" || N.value.has(p.id) || n.add(p.id);
      return n;
    });
    function j(i) {
      o("select", i), b.value?.focus(i);
    }
    const ee = E({
      open: !1,
      x: 0,
      y: 0,
      concept: null
    }), Te = O(() => {
      const i = ee.value.concept;
      if (!i) return [];
      const n = [
        { id: "open", label: "Open", icon: "tabler:arrow-right" },
        { id: "isolate", label: k.value === i.id ? "Clear isolation" : "Isolate branch", icon: "tabler:focus-2" },
        { id: "hide", label: "Hide node", icon: "tabler:eye-off" },
        { id: "hide-branch", label: "Hide branch", icon: "tabler:binary-tree" }
      ];
      return i.node_type !== "document" && n.push(
        { id: "sep", divider: !0 },
        { id: "add", label: "Add child", icon: "tabler:plus" },
        { id: "rename", label: "Rename", icon: "tabler:pencil" },
        { id: "move", label: "Move to…", icon: "tabler:arrow-up-right", disabled: !!i.is_root },
        { id: "delete", label: "Delete", icon: "tabler:trash", danger: !0, disabled: !!i.is_root }
      ), n;
    });
    function Ie(i, n, p) {
      ee.value = { open: !0, x: n, y: p, concept: i };
    }
    function Ue(i) {
      const n = M.value.get(i.id);
      n && Ie(n, i.x, i.y);
    }
    function Ve(i) {
      const n = ee.value.concept;
      if (n)
        switch (i) {
          case "open":
            j(n.id);
            break;
          case "isolate":
            ie(n.id);
            break;
          case "hide":
            ge(n.id);
            break;
          case "hide-branch":
            ye(n.id);
            break;
          default:
            Be.value = n, Se.value = i;
            break;
        }
    }
    const Se = E(""), Be = E(null), Je = O(() => ({ add: "Add child concept", rename: "Rename concept", move: "Move concept", delete: "Delete concept" })[Se.value] || "");
    function qe(i) {
      Se.value = "", i && o("select", i), o("changed");
    }
    const Le = E(!1);
    function et(i) {
      Le.value = !1;
      const n = i.parent_id || i.id;
      n && e.concepts.some((p) => p.id === n) && j(n);
    }
    const g = O(() => e.selectedId ? e.edges.filter((i) => i.from_node_id === e.selectedId || i.to_node_id === e.selectedId) : []), S = E(null), w = E(null);
    de(() => e.selectedId, () => {
      S.value = null, w.value = null;
    });
    function Y() {
      if (S.value) {
        S.value = null;
        return;
      }
      w.value && (S.value = w.value);
    }
    const te = O(() => e.concepts.length > 0 && e.concepts.length < 2), K = E(null);
    function be() {
      o("changed");
    }
    const ve = E(!1), xe = E("class:fast"), ce = E(""), ue = E(!1);
    async function _e() {
      if (e.kbId)
        try {
          const { data: i } = await Me.get(`/api/v1/knowledge/${e.kbId}`);
          if (!He(i)) return;
          const n = He(i.knowledge_base) && i.knowledge_base.config || i.config, p = He(n) ? n : {};
          ve.value = p.treatment_enabled === !0, typeof p.treatment_model == "string" && p.treatment_model && (xe.value = p.treatment_model), typeof p.treatment_prompt == "string" && (ce.value = p.treatment_prompt);
        } catch {
        }
    }
    async function Re() {
      if (!(!e.kbId || ue.value)) {
        ue.value = !0;
        try {
          await Me.put(`/api/v1/knowledge/${e.kbId}`, { config: {
            treatment_enabled: ve.value,
            treatment_model: xe.value,
            treatment_prompt: ce.value
          } });
          try {
            Pe?.toast?.("Merge settings saved");
          } catch {
          }
        } catch (i) {
          try {
            yt(i);
          } catch {
          }
        } finally {
          ue.value = !1;
        }
      }
    }
    async function ze() {
      if (!(!e.kbId || ue.value)) {
        ue.value = !0;
        try {
          await Me.post(`/api/v1/knowledge/${e.kbId}/treatment`, {});
          try {
            Pe?.toast?.("Merge started — duplicate concepts will be merged.");
          } catch {
          }
        } catch (i) {
          try {
            yt(i);
          } catch {
          }
        } finally {
          ue.value = !1;
        }
      }
    }
    function Ae(i) {
      const n = i && (i.detail ?? (i.target && i.target.value));
      typeof n == "string" && n && (xe.value = n);
    }
    return ct(() => {
      at("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      }), at("wc-model-picker", { timeoutMs: 1e4 }).catch(() => {
      }), _e();
    }), de(() => e.kbId, () => {
      N.value = /* @__PURE__ */ new Set(), k.value = null, J.value = 99, W.value = !1, _e();
    }), (i, n) => (t(), s("div", {
      ref_key: "railRef",
      ref: r,
      class: we(["gx", { "wk-dragging": m(I) }]),
      style: $e({ "--kx-rail-width": m(v) + "px" })
    }, [
      a.concepts.length ? (t(), se(m(Ct), { key: 0 }, {
        rail: he(() => [
          l("div", Gl, [
            l("div", jl, [
              $(m(Ee), {
                icon: "tabler:search",
                label: "Search",
                active: Le.value,
                onClick: n[0] || (n[0] = (p) => Le.value = !Le.value)
              }, null, 8, ["active"]),
              $(m(Ee), {
                icon: "tabler:plus",
                label: "Add content",
                active: K.value === "add",
                onClick: n[1] || (n[1] = (p) => K.value = "add")
              }, null, 8, ["active"]),
              $(m(Ee), {
                icon: "tabler:wand",
                label: "Merge duplicate concepts",
                active: K.value === "treatment",
                onClick: n[2] || (n[2] = (p) => K.value = "treatment")
              }, null, 8, ["active"]),
              $(m(Ee), {
                icon: "tabler:refresh",
                label: "Refresh",
                disabled: a.loading,
                spin: a.loading,
                onClick: n[3] || (n[3] = (p) => o("reload"))
              }, null, 8, ["disabled", "spin"])
            ])
          ]),
          $(Ot, {
            concepts: a.concepts,
            edges: a.edges,
            "selected-id": a.selectedId,
            onSelect: j,
            onContext: n[4] || (n[4] = (p) => Ie(p.concept, p.x, p.y))
          }, null, 8, ["concepts", "edges", "selected-id"]),
          l("div", {
            class: "wn-resizer",
            role: "separator",
            "aria-orientation": "vertical",
            "aria-label": "Resize navigation",
            onPointerdown: n[5] || (n[5] = //@ts-ignore
            (...p) => m(y) && m(y)(...p))
          }, [...n[26] || (n[26] = [
            l("span", { class: "wn-resizer-grip" }, null, -1)
          ])], 32)
        ]),
        default: he(() => [
          Le.value ? (t(), s("div", Zl, [
            $(m(It), {
              "kb-id": a.kbId,
              layout: "panel",
              ask: "",
              onOpen: et,
              onClose: n[6] || (n[6] = (p) => Le.value = !1)
            }, null, 8, ["kb-id"])
          ])) : (t(), s("div", Ql, [
            $(qo, {
              ref_key: "canvasRef",
              ref: b,
              concepts: a.concepts,
              edges: a.edges,
              "visible-ids": H.value,
              colors: G.value,
              "selected-id": a.selectedId || null,
              "highlight-ids": m(B),
              onSelect: n[7] || (n[7] = (p) => o("select", p || "")),
              onScale: n[8] || (n[8] = (p) => C.value = p),
              onNodeContext: Ue,
              onNodeDblclick: oe
            }, null, 8, ["concepts", "edges", "visible-ids", "colors", "selected-id", "highlight-ids"]),
            l("div", Jl, [
              $(Ul),
              $(Kl, {
                level: ke.value,
                "max-level": q.value,
                "concepts-only": W.value,
                "hidden-count": N.value.size,
                focused: !!k.value,
                "onUpdate:level": pe,
                onToggleConcepts: n[9] || (n[9] = (p) => W.value = !W.value),
                onReset: V
              }, null, 8, ["level", "max-level", "concepts-only", "hidden-count", "focused"])
            ]),
            $(Al, {
              scale: C.value,
              onZoomIn: n[10] || (n[10] = (p) => b.value?.zoomBy(1.25)),
              onZoomOut: n[11] || (n[11] = (p) => b.value?.zoomBy(0.8)),
              onFit: n[12] || (n[12] = (p) => b.value?.fit())
            }, null, 8, ["scale"]),
            $(Ke, { name: "gx-ins-fade" }, {
              default: he(() => [
                U.value ? (t(), s("div", ql, [
                  l("button", {
                    class: "gx-focusbar-up",
                    title: `Back to ${x.value}`,
                    onClick: c
                  }, [
                    $(m(A), {
                      icon: "tabler:arrow-up",
                      "aria-hidden": "true"
                    })
                  ], 8, es),
                  $(m(A), {
                    class: "gx-focusbar-ic",
                    icon: "tabler:focus-2",
                    "aria-hidden": "true"
                  }),
                  l("span", ts, F(U.value.label || "concept"), 1),
                  l("button", {
                    class: "gx-focusbar-x",
                    title: "Show the whole graph",
                    onClick: f
                  }, [
                    $(m(A), {
                      icon: "tabler:x",
                      "aria-hidden": "true"
                    })
                  ])
                ])) : R("", !0)
              ]),
              _: 1
            }),
            $(Ke, { name: "gx-ins-fade" }, {
              default: he(() => [
                z.value ? (t(), se(Tl, {
                  key: 0,
                  "kb-id": a.kbId,
                  concept: z.value,
                  edges: g.value,
                  "label-of": Z,
                  "color-of": D,
                  "original-open": !!S.value,
                  onSelect: n[13] || (n[13] = (p) => j(p)),
                  onClose: n[14] || (n[14] = (p) => o("select", "")),
                  onOriginalAvailable: n[15] || (n[15] = (p) => w.value = p),
                  onToggleOriginal: Y
                }, null, 8, ["kb-id", "concept", "edges", "original-open"])) : R("", !0)
              ]),
              _: 1
            }),
            $(Ke, { name: "gx-ins-fade" }, {
              default: he(() => [
                te.value ? (t(), s("div", ns, [
                  $(m(A), {
                    icon: "tabler:plant-2",
                    "aria-hidden": "true"
                  }),
                  n[28] || (n[28] = l("span", null, "Add more content to grow the graph.", -1)),
                  l("button", {
                    class: "gx-sparse-cta",
                    onClick: n[16] || (n[16] = (p) => K.value = "add")
                  }, [
                    $(m(A), {
                      icon: "tabler:plus",
                      "aria-hidden": "true"
                    }),
                    n[27] || (n[27] = ae(" Add content ", -1))
                  ])
                ])) : R("", !0)
              ]),
              _: 1
            })
          ]))
        ]),
        _: 1
      })) : (t(), se(Mt, {
        key: 1,
        icon: "tabler:topology-star-3",
        title: "No concepts yet",
        hint: "Add documents to start building the concept graph — relationships are extracted automatically.",
        cta: "Add content",
        "cta-icon": "tabler:plus",
        onCta: n[17] || (n[17] = (p) => K.value = "add")
      })),
      $(m(Ge), {
        open: K.value === "add",
        title: "Add content",
        icon: "tabler:plus",
        onClose: n[18] || (n[18] = (p) => K.value = null)
      }, {
        default: he(() => [
          $(St, {
            "kb-id": a.kbId,
            noun: "document",
            onChanged: be
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      $(m(Ge), {
        open: K.value === "treatment",
        title: "Merge duplicate concepts",
        icon: "tabler:wand",
        onClose: n[21] || (n[21] = (p) => K.value = null)
      }, {
        default: he(() => [
          l("div", os, [
            l("label", ls, [
              Ne(l("input", {
                type: "checkbox",
                "onUpdate:modelValue": n[19] || (n[19] = (p) => ve.value = p)
              }, null, 512), [
                [Bt, ve.value]
              ]),
              n[29] || (n[29] = l("span", null, "Automatically merge duplicate concepts after adding content", -1))
            ]),
            l("div", ss, [
              n[30] || (n[30] = l("span", { class: "ap-label" }, "Model", -1)),
              l("wc-model-picker", {
                value: xe.value,
                capability: "generate",
                onSelect: Ae
              }, null, 40, as)
            ]),
            l("div", is, [
              n[31] || (n[31] = l("span", { class: "ap-label" }, [
                ae("Prompt "),
                l("span", { class: "ap-opt" }, "optional")
              ], -1)),
              Ne(l("textarea", {
                "onUpdate:modelValue": n[20] || (n[20] = (p) => ce.value = p),
                rows: "3",
                class: "ap-textarea",
                placeholder: "Extra rules for merging duplicate concepts…"
              }, null, 512), [
                [je, ce.value]
              ])
            ]),
            l("div", cs, [
              $(m(Ze), {
                variant: "soft",
                disabled: ue.value,
                onClick: Re
              }, {
                default: he(() => [...n[32] || (n[32] = [
                  ae("Save", -1)
                ])]),
                _: 1
              }, 8, ["disabled"]),
              $(m(Ze), {
                variant: "primary",
                disabled: ue.value,
                onClick: ze
              }, {
                default: he(() => [...n[33] || (n[33] = [
                  ae("Run now", -1)
                ])]),
                _: 1
              }, 8, ["disabled"])
            ]),
            n[34] || (n[34] = l("p", { class: "gx-treat-hint" }, "Merges concepts with the same or very similar meanings. Run it here, or enable automatic merging after adding content.", -1))
          ])
        ]),
        _: 1
      }, 8, ["open"]),
      $(m(Ge), {
        open: !!Se.value,
        title: Je.value,
        icon: "tabler:sitemap",
        onClose: n[23] || (n[23] = (p) => Se.value = "")
      }, {
        default: he(() => [
          Se.value ? (t(), se(Rt, {
            key: 0,
            "kb-id": a.kbId,
            mode: Se.value,
            target: Be.value,
            concepts: a.concepts,
            edges: a.edges,
            onSaved: qe,
            onClose: n[22] || (n[22] = (p) => Se.value = "")
          }, null, 8, ["kb-id", "mode", "target", "concepts", "edges"])) : R("", !0)
        ]),
        _: 1
      }, 8, ["open", "title"]),
      $(m(xt), {
        contained: "",
        open: !!S.value,
        title: S.value?.title || z.value?.label || "",
        "content-type": S.value?.contentType || "",
        "source-url": S.value?.sourceUrl || "",
        onClose: n[24] || (n[24] = (p) => S.value = null)
      }, null, 8, ["open", "title", "content-type", "source-url"]),
      $(Tt, {
        open: ee.value.open,
        x: ee.value.x,
        y: ee.value.y,
        items: Te.value,
        onPick: Ve,
        onClose: n[25] || (n[25] = (p) => ee.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"])
    ], 6));
  }
}), us = { class: "kb-page" }, ds = ["disabled"], vs = "kb10:wiki:view", fs = /* @__PURE__ */ Ce({
  __name: "KbWiki",
  setup(a) {
    const u = zt(), e = At(), o = O(() => u.value.config?.kb_id || ""), v = O(() => u.value.config?.route || "");
    let r = !1;
    function I() {
      const U = u.value.config?.view;
      return U === "graph" || U === "wiki" ? U : localStorage.getItem(vs) === "graph" ? "graph" : "wiki";
    }
    const y = E(I());
    de(() => u.value.config?.view, (U) => {
      (U === "graph" || U === "wiki") && U !== y.value && (y.value = U);
    });
    const b = E(!1), C = E(""), B = E(""), M = E([]), z = E([]), L = E(""), Z = E(null), G = E(!1), D = O(() => {
      const U = Z.value;
      return U ? U.error ? `Graph enrichment failed: ${U.error}` : U.agent_missing ? U.agent_error || "The configured enrichment agent is unavailable; documents fall back to default placement." : "" : "";
    }), X = O(() => !!Z.value?.error);
    async function h() {
      if (!(!o.value || G.value)) {
        G.value = !0;
        try {
          await Me.post(`/api/v1/kb10/${o.value}/enrichment`), Z.value = null;
        } catch (U) {
          Pe.handleError(U?.response?.status === 401 ? "auth-expired" : "other", U);
        } finally {
          G.value = !1;
        }
      }
    }
    const d = O(() => {
      const U = /* @__PURE__ */ new Map();
      for (const re of M.value) U.set(re.id, re);
      return U;
    }), _ = O(() => $t(M.value, z.value)[0]?.concept.id || "");
    let T = 0;
    async function P(U = !1) {
      const re = o.value;
      if (!re) return;
      const ie = ++T;
      U || (b.value = !0), C.value = "";
      try {
        const { data: oe } = await Me.get(`/api/v1/kb10/${re}/graph?include_indexing=true`);
        if (ie !== T || o.value !== re) return;
        if (oe?.success) {
          M.value = oe.nodes || [], z.value = oe.edges || [], B.value = Jt(oe.pending_source);
          const c = oe.enrichment || {};
          Z.value = c.error || c.agent_missing ? c : null, L.value && !d.value.has(L.value) && (L.value = ""), L.value || (v.value && d.value.has(v.value) ? q(v.value) : y.value === "wiki" && _.value && (r = !0, L.value = _.value, r = !1));
        } else
          C.value = oe?.error && gt(oe.error) ? pt : oe?.error || "";
      } catch (oe) {
        if (ie !== T) return;
        const c = oe?.response?.data?.error || oe?.message || "could not load the knowledge base";
        C.value = gt(c) ? pt : c, Pe.handleError(oe?.response?.status === 401 ? "auth-expired" : "other", oe);
      } finally {
        ie === T && !U && (b.value = !1);
      }
    }
    function q(U) {
      if ((U || "") !== (L.value || "")) {
        if (!U) {
          L.value = "";
          return;
        }
        d.value.has(U) && (r = !0, L.value = U, r = !1);
      }
    }
    de(L, (U) => {
      r || e("navigate", U || "");
    }), de(v, (U) => q(U));
    let J = null;
    function ke() {
      J && clearTimeout(J), J = setTimeout(() => {
        J = null, P(!0);
      }, 400);
    }
    let N = null, k = 0;
    function W(U) {
      const re = ++k;
      if (N && (N(), N = null), !U) return;
      const ie = qt(U, () => ke());
      if (re !== k) {
        ie && ie();
        return;
      }
      N = ie;
    }
    Qe(() => {
      k++, J && clearTimeout(J), N && N();
    }), de(y, (U) => {
      U === "wiki" && !L.value && _.value && (r = !0, L.value = _.value, r = !1);
    }), de(o, (U) => {
      L.value = "", B.value = "", P(), W(U);
    }, { immediate: !0 });
    function pe(U) {
      U !== L.value && (L.value = U);
    }
    function ge() {
      o.value && e("kb-changed", { kb_id: o.value }), P(!0);
    }
    function ye() {
      P();
    }
    return (U, re) => (t(), s("div", us, [
      C.value ? (t(), se(m(lt), {
        key: 0,
        tone: "info"
      }, {
        default: he(() => [
          ae(F(C.value), 1)
        ]),
        _: 1
      })) : R("", !0),
      B.value ? (t(), se(m(lt), {
        key: 1,
        role: "status"
      }, {
        default: he(() => [
          ae(F(B.value), 1)
        ]),
        _: 1
      })) : R("", !0),
      D.value ? (t(), se(m(lt), {
        key: 2,
        tone: "warn"
      }, {
        default: he(() => [
          ae(F(D.value) + " ", 1),
          X.value ? (t(), s("button", {
            key: 0,
            type: "button",
            class: "kx-notice-action",
            disabled: G.value,
            onClick: h
          }, F(G.value ? "Retrying…" : "Retry"), 9, ds)) : R("", !0)
        ]),
        _: 1
      })) : R("", !0),
      b.value && !M.value.length ? (t(), se(m(sn), {
        key: 3,
        icon: y.value === "graph" ? "tabler:topology-star-3" : void 0,
        label: y.value === "graph" ? "Building the concept graph…" : void 0
      }, null, 8, ["icon", "label"])) : (t(), se(Ke, {
        key: 4,
        name: "kb-fade",
        mode: "out-in"
      }, {
        default: he(() => [
          y.value === "wiki" ? (t(), se(zo, {
            key: "wiki",
            class: "kb-view",
            "kb-id": o.value,
            concepts: M.value,
            edges: z.value,
            "selected-id": L.value,
            loading: b.value,
            onSelect: pe,
            onChanged: ge,
            onReload: ye
          }, null, 8, ["kb-id", "concepts", "edges", "selected-id", "loading"])) : (t(), se(rs, {
            key: "graph",
            class: "kb-view",
            "kb-id": o.value,
            concepts: M.value,
            edges: z.value,
            "selected-id": L.value,
            loading: b.value,
            onSelect: pe,
            onChanged: ge,
            onReload: ye
          }, null, 8, ["kb-id", "concepts", "edges", "selected-id", "loading"]))
        ]),
        _: 1
      }))
    ]));
  }
}), ks = {
  rootComponent: fs
};
export {
  ks as mountConfig
};
