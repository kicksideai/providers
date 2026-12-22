import { defineComponent as $e, openBlock as t, createElementBlock as s, toDisplayString as F, createElementVNode as l, createVNode as $, unref as m, createCommentVNode as O, ref as E, computed as T, watch as ue, onMounted as ct, createBlock as se, normalizeClass as ke, Fragment as te, renderList as fe, createTextVNode as ae, normalizeStyle as _e, withModifiers as Oe, withDirectives as Ne, vModelText as je, vModelSelect as ut, withCtx as ge, onBeforeUnmount as Qe, onUnmounted as Nt, nextTick as st, createStaticVNode as Ut, Transition as Ke, vModelCheckbox as Bt } from "vue";
import { loadByTagName as at, api as Me, host as Pe } from "@wippy-fe/proxy";
import { u as zt, a as At } from "./wc-runtime-CuuaQDIp.js";
import { q as Pt, r as Vt, t as Wt, b as bt, d as Ht, e as kt, v as De, w as it, x as ot, g as xt, u as wt, a as _t, _ as Ee, y as dt, z as $t, A as Xt, B as Yt, C as Kt, D as Gt, j as Ct, k as It, l as Mt, o as Ge, p as St, F as jt, G as vt, H as Zt, N as ft, I as Qt, h as lt, f as Jt, E as pt, i as gt, s as qt } from "./AddPanel.vue_vue_type_script_setup_true_lang-BUgbeRKR.js";
import { Icon as P } from "@iconify/vue";
import { _ as Ze } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const en = { class: "kx-count" }, tn = /* @__PURE__ */ $e({
  __name: "CountPill",
  props: {
    value: {}
  },
  setup(i) {
    return (d, e) => (t(), s("span", en, F(i.value), 1));
  }
}), nn = { class: "kx-loading kx-loading-centered" }, on = { class: "kx-loading-inner" }, ln = { key: 0 }, sn = /* @__PURE__ */ $e({
  __name: "KbLoading",
  props: {
    icon: { default: "tabler:loader-2" },
    label: {}
  },
  setup(i) {
    return (d, e) => (t(), s("div", nn, [
      l("div", on, [
        $(m(P), {
          icon: i.icon,
          class: "spin",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        i.label ? (t(), s("span", ln, F(i.label), 1)) : O("", !0)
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
}, Yn = { class: "wr-foot-links" }, Kn = ["onClick"], Gn = { class: "wr-foot-kind" }, jn = /* @__PURE__ */ $e({
  __name: "WikiReader",
  props: {
    kbId: {},
    concept: {},
    edges: {},
    conceptsById: {}
  },
  emits: ["navigate"],
  setup(i, { emit: d }) {
    const e = i, o = d;
    function f(a) {
      return `/api/v1/kb10/${e.kbId}/nodes/${encodeURIComponent(a)}/source`;
    }
    const u = E(!1), I = E(""), y = E([]), k = E([]), C = E({}), N = E("rendered"), M = E(null), A = T(() => k.value.reduce((a, b) => a + b.chunks.length, 0)), L = T(() => {
      const a = /* @__PURE__ */ new Map();
      for (const b of k.value) b.summary && a.set(b.id, b.summary);
      return a;
    }), Z = T(() => A.value > 0 || k.value.some((a) => a.summary));
    function G(a) {
      C.value = { ...C.value, [a]: !C.value[a] };
    }
    const D = E({}), X = T(() => y.value.length > 1);
    function h(a) {
      return !X.value || !!D.value[a];
    }
    function v(a) {
      D.value = { ...D.value, [a]: !D.value[a] };
    }
    ue(y, () => {
      D.value = {};
    });
    const _ = T(() => Pt(e.concept, e.edges)), R = T(() => Vt(e.concept, e.edges, e.conceptsById)), V = T(() => Wt(e.concept, e.edges, e.conceptsById)), J = T(() => y.value.length > 0), ne = T(() => {
      const a = [{ id: "rendered", label: "Rendered", icon: "tabler:article" }];
      return Z.value && a.push({ id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: A.value || void 0 }), a;
    });
    function de(a) {
      return a.metadata?.original_mime_type || a.metadata?.source_mime || "";
    }
    function U(a) {
      const b = de(a);
      return wt(a.metadata) && _t(b) ? { contentType: b, sourceUrl: f(a.id) } : b === "application/pdf" ? { contentType: "application/pdf", sourceUrl: f(a.id) } : null;
    }
    function x(a) {
      if (M.value?.id === a.id) {
        M.value = null;
        return;
      }
      const b = U(a);
      b && (M.value = { id: a.id, contentType: b.contentType, sourceUrl: b.sourceUrl, title: a.title });
    }
    const W = T(() => y.value.find((a) => U(a)) || null), le = T(() => !!W.value), ie = T(() => !!W.value && M.value?.id === W.value.id);
    function he(a, b) {
      const r = a.metadata || {}, z = r.filename || r.original_filename, H = r.source_url, j = r.page ?? r.page_number, q = j != null && j !== "", Te = typeof r.relative_path == "string" && r.relative_path.trim() ? r.relative_path : "", Ie = [];
      if (Te && Ie.push({ key: "path", label: "Path", value: Te }), !b || !z && !H && !q) return Ie;
      const Ue = r.original_mime_type || r.source_mime;
      return z && Ie.push({ key: "filename", label: "File", value: String(z) }), Ue && Ie.push({ key: "mime", label: "Type", value: String(Ue) }), H && Ie.push({ key: "source", label: "Source", value: String(H), href: String(H) }), q && Ie.push({ key: "page", label: "Page", value: String(j) }), Ie;
    }
    async function xe(a) {
      const { data: b } = await Me.get(`/api/v1/kb10/${e.kbId}/browse?node_id=${encodeURIComponent(a)}`);
      if (!b?.success || !b.node) return null;
      const r = b.node, z = r.content || "";
      if (!z.trim()) return null;
      const H = r.metadata || {}, j = H.title || H.filename || H.source_url || e.conceptsById.get(a)?.label || "Document";
      return { id: a, title: j, content: z, contentType: r.content_type || "text/markdown", metadata: H };
    }
    ct(() => {
      at("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    });
    async function Ce(a, b) {
      try {
        const { data: r } = await Me.get(`/api/v1/kb10/${e.kbId}/browse?parent_id=${encodeURIComponent(a)}&include_content=true&limit=200`);
        if (!r?.success) return null;
        const z = r.nodes || [], H = z.filter((q) => q.node_type === "chunk").sort((q, Te) => Number((q.metadata || {}).index ?? (q.metadata || {}).chunk_index ?? 0) - Number((Te.metadata || {}).index ?? (Te.metadata || {}).chunk_index ?? 0)).map((q) => ({ id: q.id, content: String(q.content || ""), prefix: String((q.metadata || {}).contextual_prefix || "") })), j = String((z.find((q) => q.node_type === "summary") || {}).content || "");
        return !H.length && !j ? null : { id: a, title: b, summary: j, chunks: H };
      } catch {
        return null;
      }
    }
    let ye = 0;
    async function B() {
      const a = e.concept, b = ++ye;
      if (y.value = [], k.value = [], C.value = {}, I.value = "", N.value = "rendered", !a || !e.kbId) return;
      const r = _.value;
      if (r.length) {
        u.value = !0;
        try {
          const z = await Promise.all(r.map((j) => xe(j).catch(() => null)));
          if (b !== ye) return;
          y.value = z.filter((j) => j != null), !y.value.length && r.length && (I.value = "The source for this page could not be loaded.");
          const H = await Promise.all(y.value.map((j) => Ce(j.id, j.title)));
          if (b !== ye) return;
          k.value = H.filter((j) => j != null);
        } catch (z) {
          if (b !== ye) return;
          I.value = z?.response?.data?.error || z?.message || "could not load this page";
        } finally {
          b === ye && (u.value = !1);
        }
      }
    }
    return ue(() => [e.concept?.id, e.kbId], () => B(), { immediate: !0 }), ue(() => e.concept?.id, () => {
      M.value = null;
    }), (a, b) => i.concept ? (t(), s("article", an, [
      !i.concept.is_root || i.concept.description ? (t(), s("header", cn, [
        i.concept.is_root ? O("", !0) : (t(), s("div", rn, [
          l("h1", un, F(i.concept.label || i.concept.id), 1),
          W.value ? (t(), se(m(bt), {
            key: 0,
            class: ke(["wr-orig-btn", { on: ie.value }]),
            label: ie.value ? "Hide original" : "View original",
            onOpen: b[0] || (b[0] = (r) => x(W.value))
          }, null, 8, ["class", "label"])) : O("", !0)
        ])),
        i.concept.description ? (t(), s("p", dn, F(i.concept.description), 1)) : O("", !0)
      ])) : O("", !0),
      u.value ? (t(), s("div", vn, [
        $(m(P), {
          icon: "tabler:loader-2",
          class: "spin big",
          "aria-hidden": "true"
        }),
        b[3] || (b[3] = l("span", null, "Loading page…", -1))
      ])) : I.value ? (t(), s("div", fn, [
        $(m(P), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        l("span", null, F(I.value), 1)
      ])) : (t(), s(te, { key: 3 }, [
        J.value && (le.value || Z.value) ? (t(), se(m(Ht), {
          key: 0,
          tabs: ne.value,
          active: N.value,
          onSelect: b[1] || (b[1] = (r) => N.value = r)
        }, null, 8, ["tabs", "active"])) : O("", !0),
        J.value && N.value === "rendered" ? (t(), s("div", pn, [
          (t(!0), s(te, null, fe(y.value, (r, z) => (t(), s("section", {
            key: r.id,
            class: "wr-doc-page"
          }, [
            y.value.length > 1 ? (t(), s("div", gn, [
              l("span", mn, F(r.title), 1),
              l("button", {
                type: "button",
                class: "wr-doc-toggle",
                "aria-expanded": h(r.id),
                onClick: (H) => v(r.id)
              }, [
                $(m(P), {
                  icon: h(r.id) ? "tabler:chevron-up" : "tabler:chevron-down",
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                ae(" " + F(h(r.id) ? "Collapse" : "Read"), 1)
              ], 8, hn)
            ])) : O("", !0),
            L.value.get(r.id) ? (t(), se(m(kt), {
              key: 1,
              text: L.value.get(r.id)
            }, null, 8, ["text"])) : O("", !0),
            h(r.id) ? (t(), s("wc-resource-view", {
              key: 2,
              class: "wr-rv",
              "content-type": "text/markdown",
              source: r.content
            }, null, 8, yn)) : O("", !0),
            he(r, h(r.id)).length ? (t(), s("div", bn, [
              (t(!0), s(te, null, fe(he(r, h(r.id)), (H) => (t(), s("div", {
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
            ])) : O("", !0),
            z < y.value.length - 1 ? (t(), s("hr", _n)) : O("", !0)
          ]))), 128))
        ])) : J.value && N.value === "chunks" ? (t(), s("div", $n, [
          (t(!0), s(te, null, fe(k.value, (r) => (t(), s("section", {
            key: r.id,
            class: "wr-chunks-doc"
          }, [
            k.value.length > 1 ? (t(), s("div", Cn, F(r.title), 1)) : O("", !0),
            (t(!0), s(te, null, fe(r.chunks, (z, H) => (t(), s("div", {
              key: z.id,
              class: ke(["wr-chunk", { open: C.value[z.id] }])
            }, [
              l("button", {
                type: "button",
                class: "wr-chunk-h",
                "aria-expanded": !!C.value[z.id],
                onClick: (j) => G(z.id)
              }, [
                l("span", Mn, F(H + 1), 1),
                l("span", Sn, "Chunk " + F(H + 1), 1),
                $(m(P), {
                  class: "wr-chunk-chev",
                  icon: C.value[z.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ], 8, In),
              z.prefix ? (t(), s("p", Rn, [
                $(m(P), {
                  icon: "tabler:sparkles",
                  "aria-hidden": "true"
                }),
                l("span", null, F(z.prefix), 1)
              ])) : O("", !0),
              l("p", {
                class: ke(["wr-chunk-body", { clamp: !C.value[z.id] }])
              }, F(z.content), 3)
            ], 2))), 128))
          ]))), 128))
        ])) : R.value.length ? (t(), s("div", On, [
          (t(!0), s(te, null, fe(R.value, (r) => (t(), s("button", {
            key: r.id,
            class: "wr-card",
            style: _e({ "--c": m(De)(r).fill }),
            onClick: (z) => o("navigate", r)
          }, [
            l("span", En, [
              l("span", Dn, [
                $(m(P), {
                  icon: m(it)(r),
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              $(m(P), {
                class: "wr-card-go",
                icon: "tabler:arrow-up-right",
                "aria-hidden": "true"
              })
            ]),
            l("span", Ln, F(r.label || r.id), 1),
            r.description ? (t(), s("span", Fn, F(r.description), 1)) : O("", !0),
            l("span", Nn, [
              r.document_count ? (t(), s("span", Un, F(r.document_count) + " " + F(r.document_count === 1 ? "page" : "pages"), 1)) : O("", !0),
              m(ot)(r.id, i.edges) ? (t(), s("span", Bn, F(m(ot)(r.id, i.edges)) + " subtopics", 1)) : O("", !0),
              !r.document_count && !m(ot)(r.id, i.edges) ? (t(), s("span", zn, "empty")) : O("", !0)
            ])
          ], 12, Tn))), 128))
        ])) : (t(), s("div", An, [
          $(m(P), {
            icon: "tabler:notebook-off",
            "aria-hidden": "true"
          }),
          b[4] || (b[4] = l("span", null, "This page has no content yet.", -1))
        ])),
        V.value.length || J.value && R.value.length ? (t(), s("footer", Pn, [
          J.value && R.value.length ? (t(), s("div", Vn, [
            b[5] || (b[5] = l("span", { class: "wr-foot-h" }, "Sub-pages", -1)),
            l("div", Wn, [
              (t(!0), s(te, null, fe(R.value, (r) => (t(), s("button", {
                key: r.id,
                class: "wr-foot-link",
                onClick: (z) => o("navigate", r)
              }, [
                l("span", {
                  class: "wr-foot-dot",
                  style: _e({ background: m(De)(r).fill })
                }, null, 4),
                ae(F(r.label || r.id), 1)
              ], 8, Hn))), 128))
            ])
          ])) : O("", !0),
          V.value.length ? (t(), s("div", Xn, [
            b[6] || (b[6] = l("span", { class: "wr-foot-h" }, "Related", -1)),
            l("div", Yn, [
              (t(!0), s(te, null, fe(V.value, (r) => (t(), s("button", {
                key: r.concept.id,
                class: "wr-foot-link",
                onClick: (z) => o("navigate", r.concept)
              }, [
                l("span", {
                  class: "wr-foot-dot",
                  style: _e({ background: m(De)(r.concept).fill })
                }, null, 4),
                ae(F(r.concept.label || r.concept.id) + " ", 1),
                l("span", Gn, F(r.label), 1)
              ], 8, Kn))), 128))
            ])
          ])) : O("", !0)
        ])) : O("", !0)
      ], 64)),
      $(m(xt), {
        contained: "",
        open: !!M.value,
        title: M.value?.title || i.concept?.label || "",
        "content-type": M.value?.contentType || "",
        "source-url": M.value?.sourceUrl || "",
        onClose: b[2] || (b[2] = (r) => M.value = null)
      }, null, 8, ["open", "title", "content-type", "source-url"])
    ])) : O("", !0);
  }
}), Zn = { class: "wk-tax-h" }, Qn = ["value"], Jn = {
  key: 2,
  class: "wk-tax-del"
}, qn = { class: "wk-tax-counts" }, eo = ["value"], to = {
  key: 3,
  class: "wk-tax-err"
}, no = { class: "wk-tax-foot" }, Rt = /* @__PURE__ */ $e({
  __name: "TaxonomyForm",
  props: {
    kbId: {},
    mode: {},
    target: {},
    concepts: {},
    edges: {}
  },
  emits: ["saved", "close"],
  setup(i, { emit: d }) {
    const e = i, o = d, f = E(""), u = E(""), I = E(""), y = E(""), k = E(!1), C = E(""), N = T(() => {
      const v = /* @__PURE__ */ new Map();
      for (const _ of e.concepts) v.set(_.id, _);
      return v;
    }), M = T(() => {
      const v = /* @__PURE__ */ new Map();
      for (const _ of e.edges)
        (_.edge_type === "subtopic_of" || _.edge_type === "categorized_as") && N.value.has(_.from_node_id) && N.value.has(_.to_node_id) && v.set(_.from_node_id, _.to_node_id);
      return v;
    }), A = T(() => ({ add: "Add child concept", rename: "Rename", move: "Move to", delete: "Delete" })[e.mode] || ""), L = T(() => e.concepts.filter((v) => v.node_type !== "document"));
    function Z(v, _) {
      let R = v;
      const V = /* @__PURE__ */ new Set();
      for (; R && !V.has(R); ) {
        if (R === _) return !0;
        V.add(R), R = M.value.get(R);
      }
      return !1;
    }
    const G = T(() => {
      const v = e.target;
      return v ? L.value.filter((_) => _.id !== v.id && !Z(_.id, v.id)) : L.value;
    }), D = T(() => {
      const v = e.target;
      if (!v) return { childCount: 0, documentCount: 0, empty: !0 };
      let _ = 0, R = 0;
      for (const V of e.edges)
        V.to_node_id === v.id && (V.edge_type === "subtopic_of" && (_ += 1), V.edge_type === "categorized_as" && (R += 1));
      return { childCount: _, documentCount: R, empty: _ === 0 && R === 0 };
    }), X = T(() => {
      const v = e.target;
      return k.value ? !1 : e.mode === "add" ? f.value.trim() !== "" : !v || v.is_root && (e.mode === "move" || e.mode === "delete") ? !1 : e.mode === "rename" ? f.value.trim() !== "" : e.mode === "move" ? I.value !== "" && I.value !== v.id : e.mode === "delete" ? D.value.empty || y.value !== "" : !1;
    });
    ue(() => [e.mode, e.target], () => {
      const v = e.target;
      f.value = e.mode === "rename" && v?.label || "", u.value = e.mode === "rename" && v?.description || "", I.value = v && M.value.get(v.id) || "", y.value = "", C.value = "";
    }, { immediate: !0 });
    async function h() {
      const v = e.target, _ = e.kbId;
      if (!(!_ || !X.value)) {
        k.value = !0, C.value = "";
        try {
          let R = v?.id || "";
          if (e.mode === "add") {
            const { data: V } = await Me.post(`/api/v1/kb10/${_}/concepts`, {
              label: f.value.trim(),
              description: u.value.trim(),
              parent_id: v?.id
            });
            if (!V?.success) throw new Error(V?.error || "create failed");
            R = V.node_id || R;
          } else if (e.mode === "rename" && v) {
            const { data: V } = await Me.patch(`/api/v1/kb10/${_}/concepts/${encodeURIComponent(v.id)}`, {
              label: f.value.trim(),
              description: u.value.trim()
            });
            if (!V?.success) throw new Error(V?.error || "update failed");
            R = v.id;
          } else if (e.mode === "move" && v) {
            const { data: V } = await Me.put(`/api/v1/kb10/${_}/concepts/${encodeURIComponent(v.id)}/parent`, {
              parent_id: I.value
            });
            if (!V?.success) throw new Error(V?.error || "move failed");
            R = v.id;
          } else if (e.mode === "delete" && v) {
            const V = y.value ? { reassign_to_concept_id: y.value } : {}, { data: J } = await Me.delete(`/api/v1/kb10/${_}/concepts/${encodeURIComponent(v.id)}`, { data: V });
            if (!J?.success) throw new Error(J?.error || "delete failed");
            R = y.value || M.value.get(v.id) || "";
          }
          o("saved", R);
        } catch (R) {
          C.value = R?.response?.data?.error || R?.message || "taxonomy update failed", Pe.handleError(R?.response?.status === 401 ? "auth-expired" : "other", R);
        } finally {
          k.value = !1;
        }
      }
    }
    return (v, _) => (t(), s("form", {
      class: "wk-tax",
      onSubmit: Oe(h, ["prevent"])
    }, [
      l("div", Zn, [
        l("span", null, F(A.value), 1),
        $(m(Ee), {
          icon: "tabler:x",
          label: "Close",
          size: "sm",
          onClick: _[0] || (_[0] = (R) => o("close"))
        })
      ]),
      i.mode === "add" || i.mode === "rename" ? (t(), s(te, { key: 0 }, [
        Ne(l("input", {
          "onUpdate:modelValue": _[1] || (_[1] = (R) => f.value = R),
          class: "wk-tax-input",
          placeholder: "Label",
          maxlength: "120",
          autocomplete: "off"
        }, null, 512), [
          [je, f.value]
        ]),
        Ne(l("textarea", {
          "onUpdate:modelValue": _[2] || (_[2] = (R) => u.value = R),
          class: "wk-tax-textarea",
          rows: "2",
          placeholder: "Description (optional)"
        }, null, 512), [
          [je, u.value]
        ])
      ], 64)) : O("", !0),
      i.mode === "move" ? Ne((t(), s("select", {
        key: 1,
        "onUpdate:modelValue": _[3] || (_[3] = (R) => I.value = R),
        class: "wk-tax-input"
      }, [
        _[6] || (_[6] = l("option", {
          value: "",
          disabled: ""
        }, "Select a parent", -1)),
        (t(!0), s(te, null, fe(G.value, (R) => (t(), s("option", {
          key: R.id,
          value: R.id
        }, F(R.label || R.id), 9, Qn))), 128))
      ], 512)), [
        [ut, I.value]
      ]) : O("", !0),
      i.mode === "delete" ? (t(), s("div", Jn, [
        l("div", qn, [
          l("span", null, [
            $(m(P), {
              icon: "tabler:list-tree",
              "aria-hidden": "true"
            }),
            ae(F(D.value.childCount) + " subtopics", 1)
          ]),
          l("span", null, [
            $(m(P), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            ae(F(D.value.documentCount) + " pages", 1)
          ])
        ]),
        D.value.empty ? O("", !0) : Ne((t(), s("select", {
          key: 0,
          "onUpdate:modelValue": _[4] || (_[4] = (R) => y.value = R),
          class: "wk-tax-input"
        }, [
          _[7] || (_[7] = l("option", {
            value: "",
            disabled: ""
          }, "Reassign contents to…", -1)),
          (t(!0), s(te, null, fe(G.value, (R) => (t(), s("option", {
            key: R.id,
            value: R.id
          }, F(R.label || R.id), 9, eo))), 128))
        ], 512)), [
          [ut, y.value]
        ])
      ])) : O("", !0),
      C.value ? (t(), s("div", to, [
        $(m(P), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        l("span", null, F(C.value), 1)
      ])) : O("", !0),
      l("div", no, [
        $(m(Ze), {
          variant: "ghost",
          small: "",
          disabled: k.value,
          onClick: _[5] || (_[5] = (R) => o("close"))
        }, {
          default: ge(() => [..._[8] || (_[8] = [
            ae("Cancel", -1)
          ])]),
          _: 1
        }, 8, ["disabled"]),
        $(m(Ze), {
          type: "submit",
          small: "",
          variant: i.mode === "delete" ? "danger" : "primary",
          loading: k.value,
          disabled: !X.value
        }, {
          default: ge(() => [
            ae(F(i.mode === "delete" ? "Delete" : "Save"), 1)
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
}, xo = /* @__PURE__ */ $e({
  __name: "WikiNav",
  props: {
    crumbs: {},
    entries: {},
    selectedId: {},
    query: {},
    results: {}
  },
  emits: ["open", "enter", "up", "context"],
  setup(i, { emit: d }) {
    const e = i, o = d;
    function f(D, X) {
      const h = D.currentTarget.getBoundingClientRect();
      o("context", { concept: X, x: h.right, y: h.bottom });
    }
    function u(D, X) {
      o("context", { concept: X, x: D.clientX, y: D.clientY });
    }
    const I = T(() => e.query.trim().length > 0), y = T(() => e.crumbs.length > 1), k = T(() => e.crumbs[e.crumbs.length - 1] || null);
    function C(D) {
      return D.label || (D.node_type === "document" ? "Untitled page" : D.id);
    }
    function N(D) {
      D.isFolder ? o("enter", D.concept) : o("open", D.concept);
    }
    function M(D) {
      D.isFolder ? o("enter", D.concept) : o("open", D.concept);
    }
    const A = E(""), L = T(() => I.value ? e.results : e.entries);
    function Z(D) {
      const X = L.value;
      return (X.find((v) => v.concept.id === A.value) || X.find((v) => v.concept.id === e.selectedId) || X[0])?.concept.id === D ? 0 : -1;
    }
    function G(D, X) {
      if (D.target !== D.currentTarget) return;
      if (D.key === "Enter" || D.key === " ") {
        D.preventDefault(), X.isFolder ? o("enter", X.concept) : o("open", X.concept);
        return;
      }
      const h = D.currentTarget, v = Array.from(h.parentElement.querySelectorAll('[role="option"]')), _ = v.indexOf(h);
      let R;
      switch (D.key) {
        case "ArrowDown":
          R = Math.min(_ + 1, v.length - 1);
          break;
        case "ArrowUp":
          R = Math.max(_ - 1, 0);
          break;
        case "Home":
          R = 0;
          break;
        case "End":
          R = v.length - 1;
          break;
        default:
          return;
      }
      D.preventDefault(), v[R]?.focus();
    }
    return (D, X) => (t(), s("div", oo, [
      !I.value && k.value ? (t(), s("div", lo, [
        y.value ? (t(), s("button", {
          key: 0,
          class: "wn-up",
          "aria-label": "Up one level",
          onClick: X[0] || (X[0] = (h) => o("up"))
        }, [
          $(m(P), {
            icon: "tabler:corner-left-up",
            "aria-hidden": "true"
          })
        ])) : O("", !0),
        l("span", {
          class: "wn-folder-name",
          title: C(k.value)
        }, F(C(k.value)), 9, so)
      ])) : O("", !0),
      I.value ? (t(), s("ul", ao, [
        (t(!0), s(te, null, fe(i.results, (h) => (t(), s("li", {
          key: h.concept.id,
          class: ke(["wn-item", { active: h.concept.id === i.selectedId, folder: h.isFolder }]),
          role: "option",
          tabindex: Z(h.concept.id),
          onFocus: (v) => A.value = h.concept.id,
          onKeydown: (v) => G(v, h),
          "aria-selected": h.concept.id === i.selectedId,
          onClick: (v) => M(h),
          onContextmenu: Oe((v) => u(v, h.concept), ["prevent"])
        }, [
          l("span", {
            class: "wn-ico",
            style: _e({ color: m(De)(h.concept).fill })
          }, [
            $(m(P), {
              icon: h.isFolder ? m(it)(h.concept) : m(dt)(h.concept),
              "aria-hidden": "true"
            }, null, 8, ["icon"])
          ], 4),
          l("span", co, [
            l("span", ro, F(C(h.concept)), 1),
            h.path.length ? (t(), s("span", uo, [
              (t(!0), s(te, null, fe(h.path, (v, _) => (t(), s(te, {
                key: v.id
              }, [
                _ ? (t(), s("span", vo, "/")) : O("", !0),
                ae(F(v.label || v.id), 1)
              ], 64))), 128))
            ])) : O("", !0)
          ]),
          l("button", {
            class: "wn-kebab",
            "aria-label": "Concept actions",
            onClick: Oe((v) => f(v, h.concept), ["stop"])
          }, [
            $(m(P), {
              icon: "tabler:dots-vertical",
              "aria-hidden": "true"
            })
          ], 8, fo),
          h.isFolder ? (t(), se(m(P), {
            key: 0,
            class: "wn-go",
            icon: "tabler:chevron-right",
            "aria-hidden": "true"
          })) : O("", !0)
        ], 42, io))), 128)),
        i.results.length ? O("", !0) : (t(), s("li", po, "No matches."))
      ])) : (t(), s("ul", go, [
        (t(!0), s(te, null, fe(i.entries, (h) => (t(), s("li", {
          key: h.concept.id,
          class: ke(["wn-item", { active: h.concept.id === i.selectedId, folder: h.isFolder }]),
          role: "option",
          tabindex: Z(h.concept.id),
          onFocus: (v) => A.value = h.concept.id,
          onKeydown: (v) => G(v, h),
          "aria-selected": h.concept.id === i.selectedId,
          onClick: (v) => N(h),
          onContextmenu: Oe((v) => u(v, h.concept), ["prevent"])
        }, [
          l("span", {
            class: "wn-ico",
            style: _e({ color: m(De)(h.concept).fill })
          }, [
            $(m(P), {
              icon: h.isFolder ? m(it)(h.concept) : m(dt)(h.concept),
              "aria-hidden": "true"
            }, null, 8, ["icon"])
          ], 4),
          l("span", ho, F(C(h.concept)), 1),
          h.isFolder ? (t(), s("span", yo, F(h.childCount), 1)) : O("", !0),
          l("button", {
            class: "wn-kebab",
            "aria-label": "Concept actions",
            onClick: Oe((v) => f(v, h.concept), ["stop"])
          }, [
            $(m(P), {
              icon: "tabler:dots-vertical",
              "aria-hidden": "true"
            })
          ], 8, bo),
          h.isFolder ? (t(), se(m(P), {
            key: 1,
            class: "wn-go",
            icon: "tabler:chevron-right",
            "aria-hidden": "true"
          })) : O("", !0)
        ], 42, mo))), 128)),
        i.entries.length ? O("", !0) : (t(), s("li", ko, "This level is empty."))
      ]))
    ]));
  }
}), wo = { class: "cn" }, _o = { class: "wn-filter" }, $o = {
  class: "kx-rail-body",
  "aria-label": "Contents"
}, Ot = /* @__PURE__ */ $e({
  __name: "ConceptNavRail",
  props: {
    concepts: {},
    edges: {},
    selectedId: {}
  },
  emits: ["select", "context"],
  setup(i, { emit: d }) {
    const e = i, o = d, f = T(() => $t(e.concepts, e.edges)), u = T(() => Xt(f.value)), I = E(""), y = E(""), k = T(() => u.value.byId.get(I.value)), C = T(() => I.value ? Yt(I.value, u.value.byId, u.value.parentOf) : []), N = T(() => Kt(k.value)), M = T(() => Gt(y.value, u.value.byId, u.value.parentOf));
    function A(h) {
      const v = u.value.byId.get(h);
      if (v && v.children.length) return h;
      const _ = u.value.parentOf.get(h);
      return _ || f.value[0]?.concept.id || h;
    }
    function L() {
      return f.value[0]?.concept.id || "";
    }
    function Z(h) {
      const v = h ? A(h) : I.value || L();
      v && v !== I.value && (I.value = v);
    }
    function G(h) {
      I.value = h.id, y.value = "", o("select", h.id);
    }
    function D(h) {
      o("select", h.id);
    }
    function X() {
      const h = u.value.parentOf.get(I.value);
      h && (I.value = h, o("select", h));
    }
    return ue(() => e.selectedId, (h) => Z(h), { immediate: !0 }), ue([() => u.value, I], () => {
      if (I.value && u.value.byId.has(I.value)) return;
      const h = e.selectedId ? A(e.selectedId) : L();
      h && (I.value = h);
    }, { immediate: !0 }), (h, v) => (t(), s("div", wo, [
      l("div", _o, [
        $(m(P), {
          class: "wn-filter-ic",
          icon: "tabler:filter-search",
          "aria-hidden": "true"
        }),
        Ne(l("input", {
          "onUpdate:modelValue": v[0] || (v[0] = (_) => y.value = _),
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
          onClick: v[1] || (v[1] = (_) => y.value = "")
        }, [
          $(m(P), {
            icon: "tabler:x",
            "aria-hidden": "true"
          })
        ])) : O("", !0)
      ]),
      l("nav", $o, [
        $(xo, {
          crumbs: C.value,
          entries: N.value,
          "selected-id": i.selectedId,
          query: y.value,
          results: M.value,
          onOpen: D,
          onEnter: G,
          onUp: X,
          onContext: v[2] || (v[2] = (_) => o("context", _))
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
}, Mo = ["disabled", "onClick"], Tt = /* @__PURE__ */ $e({
  __name: "NodeMenu",
  props: {
    open: { type: Boolean },
    x: {},
    y: {},
    title: {},
    items: {}
  },
  emits: ["pick", "close"],
  setup(i, { emit: d }) {
    const e = i, o = d, f = T(() => {
      const k = e.items.filter((L) => !L.divider).length, C = e.items.filter((L) => L.divider).length, N = (e.title ? 30 : 0) + 10 + k * 34 + C * 9, M = Math.max(8, Math.min(e.x, window.innerWidth - 224 - 8)), A = Math.max(8, Math.min(e.y, window.innerHeight - N - 8));
      return { left: `${M}px`, top: `${A}px`, width: "224px" };
    });
    function u(y) {
      y.key === "Escape" && o("close");
    }
    ct(() => window.addEventListener("keydown", u)), Qe(() => window.removeEventListener("keydown", u));
    function I(y) {
      y.disabled || y.divider || (o("pick", y.id), o("close"));
    }
    return (y, k) => i.open ? (t(), s("div", {
      key: 0,
      class: "kb-menu-backdrop",
      onMousedown: k[2] || (k[2] = (C) => o("close")),
      onContextmenu: k[3] || (k[3] = Oe((C) => o("close"), ["prevent"])),
      onWheel: k[4] || (k[4] = Oe((C) => o("close"), ["prevent"]))
    }, [
      l("div", {
        class: "kb-menu",
        style: _e(f.value),
        role: "menu",
        onMousedown: k[0] || (k[0] = Oe(() => {
        }, ["stop"])),
        onContextmenu: k[1] || (k[1] = Oe(() => {
        }, ["prevent", "stop"]))
      }, [
        i.title ? (t(), s("div", Co, F(i.title), 1)) : O("", !0),
        (t(!0), s(te, null, fe(i.items, (C, N) => (t(), s(te, {
          key: C.id + ":" + N
        }, [
          C.divider ? (t(), s("div", Io)) : (t(), s("button", {
            key: 1,
            class: ke(["kb-menu-item", { danger: C.danger, disabled: C.disabled }]),
            disabled: C.disabled,
            role: "menuitem",
            onClick: (M) => I(C)
          }, [
            C.icon ? (t(), se(m(P), {
              key: 0,
              icon: C.icon,
              class: "kb-menu-ic",
              "aria-hidden": "true"
            }, null, 8, ["icon"])) : O("", !0),
            l("span", null, F(C.label), 1)
          ], 10, Mo))
        ], 64))), 128))
      ], 36)
    ], 32)) : O("", !0);
  }
}), Et = "kb10:wiki:navWidth", So = 220, Ro = 560;
function Dt(i) {
  return Math.max(So, Math.min(Ro, i));
}
function Oo() {
  const i = Number(localStorage.getItem(Et));
  return Number.isFinite(i) && i > 0 ? Dt(i) : 300;
}
function Lt() {
  const i = E(Oo()), d = E(null), e = E(!1);
  function o(I) {
    const y = d.value;
    if (!y) return;
    const k = y.getBoundingClientRect();
    i.value = Dt(I.clientX - k.left);
  }
  function f() {
    e.value = !1, window.removeEventListener("pointermove", o), window.removeEventListener("pointerup", f), localStorage.setItem(Et, String(Math.round(i.value)));
  }
  function u(I) {
    I.preventDefault(), e.value = !0, window.addEventListener("pointermove", o), window.addEventListener("pointerup", f);
  }
  return Qe(f), { navWidth: i, railRef: d, navDragging: e, onStart: u };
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
}, zo = /* @__PURE__ */ $e({
  __name: "WikiView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    loading: { type: Boolean }
  },
  emits: ["select", "changed", "reload"],
  setup(i, { emit: d }) {
    const e = i, o = d, { navWidth: f, railRef: u, navDragging: I, onStart: y } = Lt(), k = T(() => {
      const U = /* @__PURE__ */ new Map();
      for (const x of e.concepts) U.set(x.id, x);
      return U;
    }), C = T(() => e.selectedId && k.value.get(e.selectedId) || null), N = T(() => !!C.value && C.value.node_type !== "document"), M = T(() => {
      const U = /* @__PURE__ */ new Map();
      for (const x of e.edges)
        (x.edge_type === "subtopic_of" || x.edge_type === "categorized_as") && k.value.has(x.from_node_id) && k.value.has(x.to_node_id) && U.set(x.from_node_id, x.to_node_id);
      return U;
    }), A = T(() => {
      const U = [];
      let x = e.selectedId;
      const W = /* @__PURE__ */ new Set();
      for (; x && !W.has(x); ) {
        W.add(x);
        const le = k.value.get(x);
        if (!le) break;
        U.unshift(le), x = M.value.get(x);
      }
      return U.slice(0, -1).filter((le) => !le.is_root);
    }), L = E({
      open: !1,
      x: 0,
      y: 0,
      concept: null
    }), Z = T(() => {
      const U = L.value.concept;
      return U ? U.node_type === "document" ? [{ id: "open", label: "Open", icon: "tabler:arrow-right" }] : [
        { id: "open", label: "Open", icon: "tabler:arrow-right" },
        { id: "sep", divider: !0 },
        { id: "add", label: "Add child", icon: "tabler:plus" },
        { id: "rename", label: "Rename", icon: "tabler:pencil" },
        { id: "move", label: "Move to…", icon: "tabler:arrow-up-right", disabled: !!U.is_root },
        { id: "delete", label: "Delete", icon: "tabler:trash", danger: !0, disabled: !!U.is_root }
      ] : [];
    });
    function G(U) {
      L.value = { open: !0, x: U.x, y: U.y, concept: U.concept };
    }
    const D = E(null);
    function X() {
      if (!C.value) return;
      const x = D.value?.$el?.getBoundingClientRect();
      L.value = { open: !0, x: x ? x.right : 0, y: x ? x.bottom : 0, concept: C.value };
    }
    const h = E(""), v = E(null);
    function _(U) {
      const x = L.value.concept;
      if (x) {
        if (U === "open") {
          o("select", x.id);
          return;
        }
        v.value = x, h.value = U;
      }
    }
    function R(U) {
      h.value = "", U && o("select", U), o("changed");
    }
    const V = E(!1);
    function J(U) {
      const x = k.value.get(U.id) || (U.parent_id ? k.value.get(U.parent_id) : null);
      x && o("select", x.id), V.value = !1;
    }
    const ne = E("");
    function de(U) {
      U && (ne.value = ""), o("changed");
    }
    return (U, x) => (t(), s("div", {
      ref_key: "railRef",
      ref: u,
      class: ke(["wk", { "wk-dragging": m(I) }]),
      style: _e({ "--kx-rail-width": m(f) + "px" })
    }, [
      i.concepts.length ? (t(), se(m(Ct), { key: 0 }, {
        rail: ge(() => [
          l("div", To, [
            l("div", Eo, [
              $(m(Ee), {
                icon: "tabler:search",
                label: "Search",
                active: V.value,
                onClick: x[0] || (x[0] = (W) => V.value = !V.value)
              }, null, 8, ["active"]),
              $(m(Ee), {
                icon: "tabler:plus",
                label: "Add page",
                onClick: x[1] || (x[1] = (W) => ne.value = "add")
              }),
              $(m(Ee), {
                icon: "tabler:refresh",
                label: "Refresh",
                disabled: i.loading,
                spin: i.loading,
                onClick: x[2] || (x[2] = (W) => o("reload"))
              }, null, 8, ["disabled", "spin"])
            ])
          ]),
          $(Ot, {
            concepts: i.concepts,
            edges: i.edges,
            "selected-id": i.selectedId,
            onSelect: x[3] || (x[3] = (W) => o("select", W)),
            onContext: G
          }, null, 8, ["concepts", "edges", "selected-id"]),
          l("div", {
            class: "wn-resizer",
            role: "separator",
            "aria-orientation": "vertical",
            "aria-label": "Resize navigation",
            onPointerdown: x[4] || (x[4] = //@ts-ignore
            (...W) => m(y) && m(y)(...W))
          }, [...x[11] || (x[11] = [
            l("span", { class: "wn-resizer-grip" }, null, -1)
          ])], 32)
        ]),
        default: ge(() => [
          V.value ? (t(), s("div", Do, [
            $(m(It), {
              "kb-id": i.kbId,
              layout: "panel",
              ask: "",
              placeholder: "Search this wiki…",
              onOpen: J,
              onClose: x[5] || (x[5] = (W) => V.value = !1)
            }, null, 8, ["kb-id"])
          ])) : (t(), s("div", Lo, [
            A.value.length || N.value ? (t(), s("div", Fo, [
              A.value.length ? (t(), s("nav", No, [
                (t(!0), s(te, null, fe(A.value, (W, le) => (t(), s(te, {
                  key: W.id
                }, [
                  le ? (t(), se(m(P), {
                    key: 0,
                    class: "wk-crumb-sep",
                    icon: "tabler:chevron-right",
                    "aria-hidden": "true"
                  })) : O("", !0),
                  l("button", {
                    class: "wk-crumb",
                    onClick: (ie) => o("select", W.id)
                  }, F(W.label || W.id), 9, Uo)
                ], 64))), 128))
              ])) : O("", !0),
              N.value ? (t(), s("div", Bo, [
                $(m(Ee), {
                  ref_key: "structBtnRef",
                  ref: D,
                  icon: "tabler:dots",
                  label: "Edit structure",
                  size: "sm",
                  active: !!h.value,
                  onClick: X
                }, null, 8, ["active"])
              ])) : O("", !0)
            ])) : O("", !0),
            h.value ? (t(), se(Rt, {
              key: 1,
              "kb-id": i.kbId,
              mode: h.value,
              target: v.value,
              concepts: i.concepts,
              edges: i.edges,
              onSaved: R,
              onClose: x[6] || (x[6] = (W) => h.value = "")
            }, null, 8, ["kb-id", "mode", "target", "concepts", "edges"])) : O("", !0),
            $(jn, {
              "kb-id": i.kbId,
              concept: C.value,
              edges: i.edges,
              "concepts-by-id": k.value,
              onNavigate: x[7] || (x[7] = (W) => o("select", W.id))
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
        onCta: x[8] || (x[8] = (W) => ne.value = "add")
      })),
      $(m(Ge), {
        open: ne.value === "add",
        title: "Add a page",
        icon: "tabler:plus",
        onClose: x[9] || (x[9] = (W) => ne.value = "")
      }, {
        default: ge(() => [
          $(St, {
            "kb-id": i.kbId,
            noun: "page",
            onChanged: de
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
        onClose: x[10] || (x[10] = (W) => L.value.open = !1)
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
  constructor(d, e, o, f, u) {
    this.nodes = d, this.links = e, this.width = o, this.height = f, this.charge = u;
  }
  // One integration step. Returns true while still cooling.
  tick() {
    this.alpha += (this.alphaTarget - this.alpha) * this.alphaDecay;
    const d = this.alpha;
    return this.applyCharge(d), this.applyLinks(d), this.applyCenter(d), this.applyCollide(), this.integrate(), this.alpha >= this.alphaMin || this.alphaTarget > 0;
  }
  // ── Barnes-Hut many-body repulsion (O(n log n)) ──────────────────────────
  applyCharge(d) {
    const e = this.nodes, o = e.length;
    if (o < 2) return;
    let f = 1 / 0, u = 1 / 0, I = -1 / 0, y = -1 / 0;
    for (let M = 0; M < o; M++) {
      const A = e[M];
      A.x < f && (f = A.x), A.x > I && (I = A.x), A.y < u && (u = A.y), A.y > y && (y = A.y);
    }
    const k = Math.max(I - f, y - u, 1) + 1, C = { x0: f, y0: u, x1: f + k, y1: u + k, mass: 0, cx: 0, cy: 0, node: null, kids: null };
    for (let M = 0; M < o; M++) this.insert(C, e[M]);
    this.computeMass(C);
    const N = this.charge * d;
    for (let M = 0; M < o; M++) this.repel(e[M], C, N);
  }
  // Insert p into the subtree rooted at q, subdividing leaves as needed.
  insert(d, e) {
    for (; d.kids; ) d = this.kid(d, e);
    if (d.node === null) {
      d.node = e;
      return;
    }
    if (d.node === e) return;
    d.node.x === e.x && d.node.y === e.y && (e.x += (Math.random() - 0.5) * 0.5, e.y += (Math.random() - 0.5) * 0.5);
    const o = d.node;
    d.node = null, d.kids = [null, null, null, null], this.insert(this.kid(d, o), o), this.insert(this.kid(d, e), e);
  }
  // Return the child quad of q containing point p, creating it on demand.
  kid(d, e) {
    const o = (d.x0 + d.x1) / 2, f = (d.y0 + d.y1) / 2, u = e.x >= o, I = e.y >= f, y = (I ? 2 : 0) + (u ? 1 : 0);
    let k = d.kids[y];
    return k || (k = {
      x0: u ? o : d.x0,
      x1: u ? d.x1 : o,
      y0: I ? f : d.y0,
      y1: I ? d.y1 : f,
      mass: 0,
      cx: 0,
      cy: 0,
      node: null,
      kids: null
    }, d.kids[y] = k), k;
  }
  computeMass(d) {
    if (!d.kids) {
      d.node && (d.mass = 1, d.cx = d.node.x, d.cy = d.node.y);
      return;
    }
    let e = 0, o = 0, f = 0;
    for (const u of d.kids)
      u && (this.computeMass(u), u.mass !== 0 && (e += u.mass, o += u.cx * u.mass, f += u.cy * u.mass));
    d.mass = e, e > 0 && (d.cx = o / e, d.cy = f / e);
  }
  repel(d, e, o) {
    if (e.mass === 0 || e.node === d) return;
    let f = e.cx - d.x, u = e.cy - d.y, I = f * f + u * u;
    I === 0 && (f = (Math.random() - 0.5) * 0.01, u = (Math.random() - 0.5) * 0.01, I = f * f + u * u);
    const y = e.x1 - e.x0;
    if (!e.kids || y * y / I < Ao) {
      const k = I < mt ? mt : I, C = Math.sqrt(I), N = o * e.mass / k;
      d.vx -= f / C * N, d.vy -= u / C * N;
      return;
    }
    for (const k of e.kids) k && this.repel(d, k, o);
  }
  applyLinks(d) {
    for (const e of this.links) {
      const o = this.nodes[e.source], f = this.nodes[e.target];
      if (!o || !f) continue;
      const u = f.x - o.x, I = f.y - o.y, y = Math.sqrt(u * u + I * I) || 1e-6, k = (y - e.distance) / y * d * e.strength, C = u * k, N = I * k;
      o.vx += C * 0.5, o.vy += N * 0.5, f.vx -= C * 0.5, f.vy -= N * 0.5;
    }
  }
  applyCenter(d) {
    const e = this.width / 2, o = this.height / 2;
    for (const f of this.nodes)
      f.vx += (e - f.x) * this.centerStrength * d, f.vy += (o - f.y) * this.centerStrength * d;
  }
  // ── Collision via uniform spatial grid (O(n) average) ────────────────────
  applyCollide() {
    const d = this.nodes, e = d.length;
    if (e < 2) return;
    let o = 0;
    for (let y = 0; y < e; y++) d[y].radius > o && (o = d[y].radius);
    const f = o * 2 + 52, u = /* @__PURE__ */ new Map(), I = (y, k) => y * 73856093 ^ k * 19349663;
    for (let y = 0; y < e; y++) {
      const k = Math.floor(d[y].x / f), C = Math.floor(d[y].y / f), N = I(k, C), M = u.get(N);
      M ? M.push(y) : u.set(N, [y]);
    }
    for (let y = 0; y < e; y++) {
      const k = d[y], C = Math.floor(k.x / f), N = Math.floor(k.y / f);
      for (let M = -1; M <= 1; M++) for (let A = -1; A <= 1; A++) {
        const L = u.get(I(C + M, N + A));
        if (L)
          for (const Z of L) {
            if (Z <= y) continue;
            const G = d[Z], D = G.x - k.x, X = G.y - k.y, h = k.radius + G.radius + 44, v = D * D + X * X;
            if (v < h * h && v > 0) {
              const _ = Math.sqrt(v), R = (h - _) / _ * 0.5, V = D * R, J = X * R;
              k.x -= V, k.y -= J, G.x += V, G.y += J;
            }
          }
      }
    }
  }
  integrate() {
    const d = this.width / 2, e = this.height / 2, o = Math.max(this.width, this.height) * 2 + 1500, f = this.maxVelocity * (1 + this.alpha * 8);
    for (const u of this.nodes)
      u.fx != null ? (u.x = u.fx, u.vx = 0) : (u.vx *= this.velocityDecay, u.vx > f ? u.vx = f : u.vx < -f && (u.vx = -f), u.x += u.vx), u.fy != null ? (u.y = u.fy, u.vy = 0) : (u.vy *= this.velocityDecay, u.vy > f ? u.vy = f : u.vy < -f && (u.vy = -f), u.y += u.vy), Number.isFinite(u.x) || (u.x = d, u.vx = 0), Number.isFinite(u.y) || (u.y = e, u.vy = 0), u.x = Math.max(d - o, Math.min(d + o, u.x)), u.y = Math.max(e - o, Math.min(e + o, u.y));
  }
  // A final, spring-free separation pass: run the collision grid repeatedly to push
  // apart any residual node overlap the cooled simulation left behind. Independent of
  // alpha and with nothing pulling nodes back together, so even a dense seed/cluster
  // ends up cleanly spaced. Cheap (O(n) per iteration).
  resolveOverlaps(d = 60) {
    for (let e = 0; e < d; e++) this.applyCollide();
  }
  // Re-energize the layout to a one-off alpha that then cools to alphaTarget.
  reheat(d = 0.3) {
    this.alpha < d && (this.alpha = d), this.alphaTarget = 0;
  }
  // Hold the layout gently "warm" at a low alpha — used during a drag so only a
  // light, continuous relaxation follows the cursor instead of a full reheat that
  // shakes the whole graph. Pair with settle() on release to cool back down.
  warm(d = 0.1) {
    this.alphaTarget = d, this.alpha < d && (this.alpha = d);
  }
  // Stop holding warm and let the layout cool to rest.
  settle() {
    this.alphaTarget = 0;
  }
}
const Vo = ["transform"], Wo = { class: "gx-links" }, Ho = ["d"], Xo = { class: "gx-nodes" }, Yo = ["transform", "onMousedown", "onMouseenter", "onContextmenu", "onDblclick"], Ko = ["r"], Go = ["fill", "stroke"], jo = ["r", "fill", "stroke", "stroke-width"], Zo = ["cx", "cy"], Qo = ["x", "y"], Jo = ["y"], qo = /* @__PURE__ */ $e({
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
  setup(i, { expose: d, emit: e }) {
    const o = i;
    function f(g) {
      return !o.visibleIds || o.visibleIds.has(g);
    }
    function u(g) {
      return o.colors?.get(g.id) || De(g);
    }
    const I = e, y = E(null), k = E(null), C = E(0), N = E(0), M = E(1), A = E(!1);
    ue(M, (g) => I("scale", g));
    const L = E([]), Z = E([]);
    let G = null, D = null, X = 0, h = "";
    const v = /* @__PURE__ */ new Map(), _ = E(null), R = T(() => o.concepts.length > 220), V = T(() => {
      if (o.highlightIds.size) return new Set(o.highlightIds);
      if (_.value) {
        const g = /* @__PURE__ */ new Set([_.value]);
        for (const S of Z.value)
          S.from === _.value && g.add(S.to), S.to === _.value && g.add(S.from);
        return g;
      }
      return null;
    });
    function J(g) {
      if (g.node_type === "document") return 8;
      if (g.is_root) return 22;
      const S = (g.edge_count || 0) + (g.document_count || 0);
      return Math.max(11, Math.min(24, 11 + S * 2));
    }
    function ne() {
      const g = k.value?.getBoundingClientRect();
      return { w: g?.width || 900, h: g?.height || 640 };
    }
    function de() {
      return o.concepts.map((g) => g.id).join("|");
    }
    function U(g, S) {
      const w = o.concepts, Y = new Map(w.map((p) => [p.id, p])), ee = /* @__PURE__ */ new Map(), K = /* @__PURE__ */ new Set();
      for (const p of o.edges) {
        if (p.edge_type !== "subtopic_of" && p.edge_type !== "categorized_as" || !Y.has(p.from_node_id) || !Y.has(p.to_node_id)) continue;
        const Q = ee.get(p.to_node_id) || [];
        Q.push(p.from_node_id), ee.set(p.to_node_id, Q), K.add(p.from_node_id);
      }
      const me = w.filter((p) => p.is_root || !K.has(p.id)).map((p) => p.id), ve = /* @__PURE__ */ new Map(), be = /* @__PURE__ */ new Set(), ce = (p) => {
        const Q = ve.get(p);
        if (Q !== void 0) return Q;
        if (be.has(p)) return 1;
        be.add(p);
        const oe = ee.get(p) || [];
        let pe = oe.length ? 0 : 1;
        for (const Fe of oe) pe += ce(Fe);
        return pe = Math.max(1, pe), ve.set(p, pe), pe;
      };
      for (const p of me) ce(p);
      const re = 150, we = /* @__PURE__ */ new Map(), Re = /* @__PURE__ */ new Set(), ze = /* @__PURE__ */ new Set();
      let Ae = 0;
      const c = (p, Q, oe, pe) => {
        if (ze.has(p)) return;
        ze.add(p), Re.add(p);
        const Fe = (oe + pe) / 2, We = Q * re, rt = Ae++ * 2.399963;
        we.set(p, { x: g + We * Math.cos(Fe) + Math.cos(rt) * 4, y: S + We * Math.sin(Fe) + Math.sin(rt) * 4 });
        const tt = ee.get(p) || [];
        if (!tt.length) return;
        const Ft = tt.reduce((Xe, Ye) => Xe + ce(Ye), 0) || 1;
        let nt = oe;
        for (const Xe of tt) {
          const Ye = (pe - oe) * (ce(Xe) / Ft);
          c(Xe, Q + 1, nt, nt + Ye), nt += Ye;
        }
      };
      if (me.length === 1)
        c(me[0], 0, -Math.PI / 2, Math.PI * 1.5);
      else {
        const p = me.reduce((oe, pe) => oe + ce(pe), 0) || 1;
        let Q = -Math.PI / 2;
        for (const oe of me) {
          const pe = Math.PI * 2 * (ce(oe) / p);
          c(oe, 1, Q, Q + pe), Q += pe;
        }
      }
      const n = w.filter((p) => !Re.has(p.id));
      if (n.length) {
        let p = re;
        for (const Q of we.values()) {
          const oe = Math.hypot(Q.x - g, Q.y - S);
          oe > p && (p = oe);
        }
        n.forEach((Q, oe) => {
          const pe = oe / n.length * Math.PI * 2;
          we.set(Q.id, { x: g + (p + re) * Math.cos(pe), y: S + (p + re) * Math.sin(pe) });
        });
      }
      return we;
    }
    function x() {
      const { w: g, h: S } = ne(), w = g / 2, Y = S / 2, ee = o.concepts, K = ee.length, me = U(w, Y);
      if (K < 3) return me;
      const ve = /* @__PURE__ */ new Map();
      ee.forEach((c, n) => ve.set(c.id, n));
      const be = ee.map((c) => {
        const n = me.get(c.id) || { x: w, y: Y };
        return { id: c.id, x: n.x, y: n.y, vx: 0, vy: 0, fx: null, fy: null, radius: J(c) };
      }), ce = K > 250 ? 150 : 120, re = K > 250 ? -1100 : -700, we = o.edges.filter((c) => ve.has(c.from_node_id) && ve.has(c.to_node_id)).map((c) => ({
        source: ve.get(c.from_node_id),
        target: ve.get(c.to_node_id),
        distance: c.edge_type === "subtopic_of" ? ce * 0.8 : ce,
        strength: c.edge_type === "subtopic_of" ? 0.7 : 0.3
      })), Re = new Po(be, we, g, S, re), ze = K > 600 ? 70 : K > 250 ? 110 : 150;
      for (let c = 0; c < ze; c++) Re.tick();
      Re.resolveOverlaps(K > 600 ? 50 : 80);
      const Ae = /* @__PURE__ */ new Map();
      for (const c of be) Ae.set(c.id, { x: c.x, y: c.y });
      return Ae;
    }
    function W(g) {
      const { w: S, h: w } = ne();
      if ((S < 2 || w < 2) && X < 60) {
        X++, requestAnimationFrame(() => W(g));
        return;
      }
      X = 0;
      const Y = x();
      v.clear();
      for (const [ee, K] of Y) v.set(ee, K);
      he(), g && (xe(), requestAnimationFrame(() => xe())), A.value = !0;
    }
    function le() {
      h = de(), W(!0);
    }
    function ie() {
      if (!o.concepts.length) {
        L.value = [], Z.value = [], A.value = !1, h = "", v.clear();
        return;
      }
      const g = de();
      if (g === h) {
        he();
        return;
      }
      const S = !h;
      h = g, st(() => W(S));
    }
    function he() {
      L.value = o.concepts.filter((g) => f(g.id)).map((g) => {
        const S = v.get(g.id) || { x: 0, y: 0 };
        return { id: g.id, x: S.x, y: S.y, radius: J(g), concept: g, isDoc: g.node_type === "document" };
      }), Z.value = o.edges.filter((g) => v.has(g.from_node_id) && v.has(g.to_node_id) && f(g.from_node_id) && f(g.to_node_id)).map((g) => {
        const S = v.get(g.from_node_id), w = v.get(g.to_node_id), Y = (S.x + w.x) / 2, ee = (S.y + w.y) / 2, K = w.x - S.x, me = w.y - S.y, ve = Math.hypot(K, me) || 1, be = Math.min(28, ve * 0.12), ce = Y - me / ve * be, re = ee + K / ve * be;
        return {
          id: g.id,
          path: `M${S.x},${S.y} Q${ce},${re} ${w.x},${w.y}`,
          edge_type: g.edge_type || "",
          from: g.from_node_id,
          to: g.to_node_id
        };
      });
    }
    function xe() {
      if (!v.size) return;
      const { w: g, h: S } = ne();
      let w = 1 / 0, Y = 1 / 0, ee = -1 / 0, K = -1 / 0;
      for (const re of o.concepts) {
        if (!f(re.id)) continue;
        const we = v.get(re.id);
        if (!we) continue;
        const Re = J(re);
        w = Math.min(w, we.x - Re), Y = Math.min(Y, we.y - Re), ee = Math.max(ee, we.x + Re), K = Math.max(K, we.y + Re);
      }
      if (!Number.isFinite(w)) return;
      const me = Math.max(64, Math.min(g, S) * 0.12);
      w -= me, Y -= me, ee += me, K += me;
      const ve = Math.max(ee - w, 1), be = Math.max(K - Y, 1), ce = Math.max(0.25, Math.min(g / ve, S / be, 1.25));
      M.value = ce, C.value = (g - ve * ce) / 2 - w * ce, N.value = (S - be * ce) / 2 - Y * ce;
    }
    function Ce(g) {
      const S = v.get(g);
      if (!S) return;
      const { w, h: Y } = ne(), ee = Math.max(M.value, 1.1);
      M.value = ee, C.value = w / 2 - S.x * ee, N.value = Y / 2 - S.y * ee;
    }
    let ye = !1, B = !1, a = { x: 0, y: 0, tx: 0, ty: 0 };
    function b(g) {
      g.preventDefault();
      const S = y.value.getBoundingClientRect(), w = g.clientX - S.left, Y = g.clientY - S.top, ee = g.deltaY < 0 ? 1.12 : 1 / 1.12, K = Math.max(0.1, Math.min(6, M.value * ee));
      C.value = w - (w - C.value) * (K / M.value), N.value = Y - (Y - N.value) * (K / M.value), M.value = K;
    }
    function r(g) {
      g.button === 0 && (ye = !0, B = !1, a = { x: g.clientX, y: g.clientY, tx: C.value, ty: N.value }, window.addEventListener("mousemove", z), window.addEventListener("mouseup", H));
    }
    function z(g) {
      ye && (Math.abs(g.clientX - a.x) + Math.abs(g.clientY - a.y) > 3 && (B = !0), C.value = a.tx + (g.clientX - a.x), N.value = a.ty + (g.clientY - a.y));
    }
    function H() {
      ye && !B && I("select", null), ye = !1, window.removeEventListener("mousemove", z), window.removeEventListener("mouseup", H);
    }
    let j = null, q = !1, Te = 0, Ie = 0;
    function Ue(g, S) {
      g.button === 0 && (g.stopPropagation(), v.has(S) && (j = S, q = !1, Te = g.clientX, Ie = g.clientY, window.addEventListener("mousemove", Ve), window.addEventListener("mouseup", Be)));
    }
    function Ve(g) {
      if (!j || !y.value) return;
      if (!q) {
        const ee = g.clientX - Te, K = g.clientY - Ie;
        if (ee * ee + K * K < 9) return;
        q = !0;
      }
      const S = y.value.getBoundingClientRect(), w = (g.clientX - S.left - C.value) / M.value, Y = (g.clientY - S.top - N.value) / M.value;
      Number.isFinite(w) && Number.isFinite(Y) && (v.set(j, { x: w, y: Y }), he());
    }
    let Se = 0;
    function Be() {
      const g = j, S = q;
      if (j = null, window.removeEventListener("mousemove", Ve), window.removeEventListener("mouseup", Be), S || !g) return;
      const w = Date.now();
      if (w - Se < 350) {
        Se = 0;
        return;
      }
      Se = w, I("select", o.selectedId === g ? null : g);
    }
    function Je(g) {
      const { w: S, h: w } = ne(), Y = Math.max(0.1, Math.min(6, M.value * g));
      C.value = S / 2 - (S / 2 - C.value) * (Y / M.value), N.value = w / 2 - (w / 2 - N.value) * (Y / M.value), M.value = Y;
    }
    function qe(g) {
      return !!V.value && !V.value.has(g);
    }
    function Le(g) {
      const S = ["gx-link"];
      g.edge_type === "subtopic_of" ? S.push("subtopic") : S.push("categorized");
      const w = V.value;
      return w && (w.has(g.from) && w.has(g.to) ? S.push("lit") : S.push("faded")), S;
    }
    function et(g) {
      return !R.value || g.concept.is_root || g.id === o.selectedId || g.id === _.value;
    }
    return ue(
      () => [o.concepts, o.edges],
      () => ie(),
      { immediate: !0, deep: !1 }
    ), ue(() => o.visibleIds, () => {
      h && he();
    }), ue(k, (g) => {
      g && !G && (G = new ResizeObserver(() => {
        o.concepts.length && (D && clearTimeout(D), D = setTimeout(() => {
          h && xe();
        }, 120));
      }), G.observe(g)), g && o.concepts.length && !h && ie();
    }), Nt(() => {
      G?.disconnect(), D && clearTimeout(D), H(), window.removeEventListener("mousemove", Ve), window.removeEventListener("mouseup", Be);
    }), d({ fit: xe, focus: Ce, zoomBy: Je, relayout: le }), (g, S) => (t(), s("div", {
      ref_key: "containerRef",
      ref: k,
      class: "gx-canvas"
    }, [
      (t(), s("svg", {
        ref_key: "svgRef",
        ref: y,
        class: "gx-svg",
        onWheel: b,
        onMousedown: r,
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
          transform: `translate(${C.value},${N.value}) scale(${M.value})`,
          style: _e({ opacity: A.value ? 1 : 0, transition: "opacity .35s ease" })
        }, [
          l("g", Wo, [
            (t(!0), s(te, null, fe(Z.value, (w) => (t(), s("path", {
              key: w.id,
              d: w.path,
              class: ke(Le(w))
            }, null, 10, Ho))), 128))
          ]),
          l("g", Xo, [
            (t(!0), s(te, null, fe(L.value, (w) => (t(), s("g", {
              key: w.id,
              transform: `translate(${w.x},${w.y})`,
              class: ke(["gx-node", { dim: qe(w.id), sel: w.id === i.selectedId, hov: w.id === _.value }]),
              onMousedown: (Y) => Ue(Y, w.id),
              onMouseenter: (Y) => _.value = w.id,
              onMouseleave: S[0] || (S[0] = (Y) => _.value = null),
              onContextmenu: Oe((Y) => I("node-context", { id: w.id, x: Y.clientX, y: Y.clientY }), ["prevent", "stop"]),
              onDblclick: Oe((Y) => I("node-dblclick", w.id), ["stop"])
            }, [
              w.id === i.selectedId ? (t(), s("circle", {
                key: 0,
                r: w.radius + 7,
                class: "gx-halo",
                style: _e({ stroke: u(w.concept).fill })
              }, null, 12, Ko)) : O("", !0),
              w.isDoc ? (t(), s("rect", {
                key: 1,
                x: -8,
                y: -6,
                width: "16",
                height: "12",
                rx: "3",
                fill: u(w.concept).fill,
                stroke: u(w.concept).stroke,
                "stroke-width": "1.5",
                class: "gx-shape"
              }, null, 8, Go)) : (t(), s("circle", {
                key: 2,
                r: w.radius,
                fill: u(w.concept).fill,
                stroke: u(w.concept).stroke,
                "stroke-width": w.concept.is_root ? 3 : 2,
                class: "gx-shape"
              }, null, 8, jo)),
              !w.isDoc && (w.concept.document_count || 0) > 0 ? (t(), s(te, { key: 3 }, [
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
              ], 64)) : O("", !0),
              et(w) ? (t(), s("text", {
                key: 4,
                y: w.isDoc ? 20 : w.radius + 15,
                "text-anchor": "middle",
                class: ke(["gx-label", { root: w.concept.is_root }])
              }, F(m(jt)(w.concept.label, w.isDoc ? 26 : 24)), 11, Jo)) : O("", !0)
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
}, ht = "kb10:inspect:width", Sl = 320, Rl = 860, Ol = 560, Tl = /* @__PURE__ */ $e({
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
  setup(i, { emit: d }) {
    const e = i, o = d, f = T(() => e.colorOf?.(e.concept.id) || De(e.concept).fill);
    function u(a) {
      return e.colorOf?.(a) || De({}).fill;
    }
    const I = T(() => e.concept.node_type === "document"), y = T(() => e.edges.filter((a) => a.from_node_id === e.concept.id).map((a) => ({ id: a.id, kind: vt[a.edge_type || ""] || a.edge_type || "related", otherId: a.to_node_id, label: a.to_label || e.labelOf(a.to_node_id) }))), k = T(() => e.edges.filter((a) => a.to_node_id === e.concept.id).map((a) => ({ id: a.id, kind: vt[a.edge_type || ""] || a.edge_type || "related", otherId: a.from_node_id, label: a.from_label || e.labelOf(a.from_node_id) }))), C = T(() => y.value.length + k.value.length), N = T(() => I.value ? Zt(e.concept.id, e.edges).map((a) => ({ id: a.id, label: a.label || e.labelOf(a.id) })) : []), M = T(() => {
      if (I.value) return [e.concept.id];
      const a = [];
      for (const b of e.edges)
        b.edge_type === "categorized_as" && b.to_node_id === e.concept.id && a.push(b.from_node_id);
      return a;
    }), A = E(!1), L = E([]), Z = E(""), G = T(() => L.value.find((a) => _t(a.origMime)) || null), D = T(() => Z.value ? { text: Z.value, label: "Summary", icon: "tabler:file-description" } : e.concept.description ? { text: e.concept.description, label: "Description", icon: "tabler:align-left" } : null);
    async function X(a) {
      try {
        const { data: b } = await Me.get(`/api/v1/kb10/${e.kbId}/browse?node_id=${encodeURIComponent(a)}`);
        if (!b?.success || !b.node) return null;
        const r = b.node, z = String(r.content || "");
        if (!z.trim()) return null;
        const H = r.metadata || {}, j = String(H.original_mime_type || H.source_mime || ""), q = !!wt(H);
        return {
          id: a,
          title: H.title || H.filename || H.original_filename || e.labelOf(a),
          content: z,
          contentType: r.content_type || "text/markdown",
          origMime: q ? j : "",
          sourceUrl: `/api/v1/kb10/${e.kbId}/nodes/${encodeURIComponent(a)}/source`
        };
      } catch {
        return null;
      }
    }
    async function h(a) {
      try {
        const { data: b } = await Me.get(`/api/v1/kb10/${e.kbId}/browse?parent_id=${encodeURIComponent(a)}&include_content=true&limit=200`);
        if (!b?.success) return "";
        const r = b.nodes?.find((z) => z.node_type === "summary");
        return String(r?.content || "");
      } catch {
        return "";
      }
    }
    let v = 0;
    async function _() {
      const a = ++v;
      L.value = [], Z.value = "", ie.value = !1, he.value = !1;
      const b = M.value;
      if (b.length) {
        A.value = !0;
        try {
          const r = await Promise.all(b.map(X));
          if (a !== v) return;
          if (L.value = r.filter((z) => z != null), I.value) {
            const z = await h(e.concept.id);
            if (a !== v) return;
            Z.value = z;
          }
        } finally {
          a === v && (A.value = !1);
        }
      }
    }
    ue(G, (a) => {
      o("original-available", a ? { contentType: a.origMime, sourceUrl: a.sourceUrl, title: a.title } : null);
    }, { immediate: !0 });
    function R(a) {
      return Math.max(Sl, Math.min(Rl, a));
    }
    function V() {
      const a = Number(localStorage.getItem(ht));
      return Number.isFinite(a) && a > 0 ? R(a) : 430;
    }
    const J = E(V()), ne = E(null), de = E(!1);
    function U(a) {
      const b = ne.value;
      if (!b) return;
      const r = b.getBoundingClientRect();
      J.value = R(r.right - a.clientX);
    }
    function x() {
      de.value = !1, window.removeEventListener("pointermove", U), window.removeEventListener("pointerup", x), localStorage.setItem(ht, String(Math.round(J.value)));
    }
    function W(a) {
      a.preventDefault(), de.value = !0, window.addEventListener("pointermove", U), window.addEventListener("pointerup", x);
    }
    const le = E(null), ie = E(!1), he = E(!1);
    function xe() {
      const a = le.value;
      if (!a) {
        he.value = !1;
        return;
      }
      he.value = a.scrollHeight - Ol > 24;
    }
    let Ce = null;
    function ye() {
      Ce?.disconnect();
      const a = le.value;
      a && (Ce = new ResizeObserver(() => xe()), Ce.observe(a), st(xe));
    }
    const B = T(() => he.value && !ie.value);
    return ue([L, A], () => {
      A.value || st(ye);
    }), ue(() => e.concept.id, _, { immediate: !0 }), Qe(() => {
      Ce?.disconnect(), x();
    }), (a, b) => (t(), s("aside", {
      ref_key: "asideRef",
      ref: ne,
      class: ke(["gx-inspect", { dragging: de.value }]),
      style: _e({ width: J.value + "px" })
    }, [
      l("div", {
        class: "gx-ins-resizer",
        role: "separator",
        "aria-orientation": "vertical",
        "aria-label": "Resize inspector",
        onPointerdown: W
      }, [...b[3] || (b[3] = [
        l("span", { class: "gx-ins-resizer-grip" }, null, -1)
      ])], 32),
      l("header", {
        class: "gx-ins-h",
        style: _e({ "--accent": f.value })
      }, [
        b[4] || (b[4] = l("span", { class: "gx-ins-dot" }, null, -1)),
        l("div", el, [
          l("h3", tl, F(i.concept.label), 1),
          G.value ? (t(), se(m(bt), {
            key: 0,
            class: ke(["gx-ins-orig-btn", { on: i.originalOpen }]),
            label: i.originalOpen ? "Hide original" : "View original",
            onOpen: b[0] || (b[0] = (r) => o("toggle-original"))
          }, null, 8, ["class", "label"])) : O("", !0)
        ]),
        l("button", {
          class: "gx-ins-x",
          "aria-label": "Close",
          onClick: b[1] || (b[1] = (r) => o("close"))
        }, [
          $(m(P), { icon: "tabler:x" })
        ])
      ], 4),
      l("div", nl, [
        l("div", ol, [
          i.concept.document_count ? (t(), s("div", ll, [
            $(m(P), { icon: "tabler:files" }),
            l("span", null, F(i.concept.document_count) + " linked", 1)
          ])) : O("", !0),
          C.value ? (t(), s("div", sl, [
            $(m(P), { icon: "tabler:arrows-split-2" }),
            b[5] || (b[5] = l("span", null, "relations", -1)),
            $(m(tn), { value: C.value }, null, 8, ["value"])
          ])) : O("", !0)
        ]),
        D.value ? (t(), se(m(kt), {
          key: i.concept.id,
          icon: D.value.icon,
          label: D.value.label,
          text: D.value.text,
          collapsible: ""
        }, null, 8, ["icon", "label", "text"])) : O("", !0),
        N.value.length ? (t(), s("section", al, [
          l("div", il, [
            $(m(P), { icon: "tabler:link" }),
            b[6] || (b[6] = ae("Filed under", -1))
          ]),
          l("div", cl, [
            (t(!0), s(te, null, fe(N.value, (r) => (t(), s("button", {
              key: r.id,
              class: "kc-ref",
              onClick: (z) => o("select", r.id)
            }, [
              l("span", {
                class: "kc-ref-dot",
                style: _e({ background: u(r.id) })
              }, null, 4),
              l("span", ul, F(r.label), 1),
              $(m(P), {
                class: "kc-ref-go",
                icon: "tabler:arrow-up-right"
              })
            ], 8, rl))), 128))
          ])
        ])) : O("", !0),
        I.value ? O("", !0) : (t(), s(te, { key: 2 }, [
          y.value.length ? (t(), s("section", dl, [
            l("div", vl, [
              $(m(P), { icon: "tabler:arrow-up-right" }),
              b[7] || (b[7] = ae("Relates to", -1))
            ]),
            (t(!0), s(te, null, fe(y.value, (r) => (t(), s("button", {
              key: r.id,
              class: "gx-rel-item",
              onClick: (z) => o("select", r.otherId)
            }, [
              l("span", pl, F(r.kind), 1),
              l("span", gl, F(r.label), 1),
              $(m(P), {
                class: "gx-rel-go",
                icon: "tabler:chevron-right"
              })
            ], 8, fl))), 128))
          ])) : O("", !0),
          k.value.length ? (t(), s("section", ml, [
            l("div", hl, [
              $(m(P), { icon: "tabler:arrow-down-left" }),
              b[8] || (b[8] = ae("Referenced by", -1))
            ]),
            (t(!0), s(te, null, fe(k.value, (r) => (t(), s("button", {
              key: r.id,
              class: "gx-rel-item",
              onClick: (z) => o("select", r.otherId)
            }, [
              l("span", bl, F(r.kind), 1),
              l("span", kl, F(r.label), 1),
              $(m(P), {
                class: "gx-rel-go",
                icon: "tabler:chevron-right"
              })
            ], 8, yl))), 128))
          ])) : O("", !0)
        ], 64)),
        A.value ? (t(), s("div", xl, [
          $(m(P), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          b[9] || (b[9] = l("span", null, "Loading content…", -1))
        ])) : L.value.length ? (t(), s("section", wl, [
          l("div", {
            class: ke(["gx-ins-clamp", { clamped: B.value }])
          }, [
            l("div", {
              ref_key: "contentRef",
              ref: le,
              class: "gx-ins-clamp-inner"
            }, [
              (t(!0), s(te, null, fe(L.value, (r) => (t(), s("div", {
                key: r.id,
                class: "gx-ins-doc"
              }, [
                L.value.length > 1 ? (t(), s("div", _l, F(r.title), 1)) : O("", !0),
                l("wc-resource-view", {
                  class: "gx-ins-rv",
                  "content-type": r.contentType,
                  source: r.content
                }, null, 8, $l)
              ]))), 128))
            ], 512),
            B.value ? (t(), s("div", Cl)) : O("", !0)
          ], 2),
          he.value ? (t(), s("button", {
            key: 0,
            type: "button",
            class: "gx-ins-more",
            "aria-expanded": ie.value,
            onClick: b[2] || (b[2] = (r) => ie.value = !ie.value)
          }, [
            $(m(P), {
              icon: ie.value ? "tabler:chevron-up" : "tabler:chevron-down",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            ae(" " + F(ie.value ? "Show less" : "Show more"), 1)
          ], 8, Il)) : O("", !0)
        ])) : O("", !0),
        !A.value && !D.value && !L.value.length && !N.value.length && !y.value.length && !k.value.length ? (t(), s("div", Ml, [
          $(m(P), { icon: "tabler:circle-dashed" }),
          b[10] || (b[10] = l("span", null, "An isolated concept with no extracted relations or content yet.", -1))
        ])) : O("", !0)
      ])
    ], 6));
  }
}), El = ["aria-label", "aria-expanded", "title"], Dl = { key: 0 }, Ll = {
  key: 0,
  class: "gx-legend-body"
}, Fl = { class: "gx-legend-row" }, Nl = { class: "gx-legend-row" }, Ul = /* @__PURE__ */ $e({
  __name: "GraphLegend",
  setup(i) {
    const d = E(!1);
    return (e, o) => (t(), s("div", {
      class: ke(["gx-legend", { collapsed: !d.value }])
    }, [
      l("button", {
        type: "button",
        class: "gx-legend-toggle",
        "aria-label": d.value ? "Hide legend" : "Show legend",
        "aria-expanded": d.value,
        title: d.value ? "Hide legend" : "Show legend",
        onClick: o[0] || (o[0] = (f) => d.value = !d.value)
      }, [
        $(m(P), {
          icon: d.value ? "tabler:chevron-down" : "tabler:list-details"
        }, null, 8, ["icon"]),
        d.value ? O("", !0) : (t(), s("span", Dl, "Legend"))
      ], 8, El),
      d.value ? (t(), s("div", Ll, [
        o[3] || (o[3] = l("div", { class: "gx-legend-row" }, [
          l("span", { class: "gx-legend-mark gx-legend-cluster" }),
          ae(" Color = topic cluster ")
        ], -1)),
        l("div", Fl, [
          l("span", {
            class: "gx-legend-mark",
            style: _e({ background: m(ft).root.fill })
          }, null, 4),
          o[1] || (o[1] = ae(" Root concept ", -1))
        ]),
        l("div", Nl, [
          l("span", {
            class: "gx-legend-mark doc",
            style: _e({ background: m(ft).document.fill })
          }, null, 4),
          o[2] || (o[2] = ae(" Source document ", -1))
        ]),
        o[4] || (o[4] = Ut('<div class="gx-legend-sep"></div><div class="gx-legend-row"><span class="gx-legend-line subtopic"></span>subtopic</div><div class="gx-legend-row"><span class="gx-legend-line categorized"></span>categorized</div>', 3))
      ])) : O("", !0)
    ], 2));
  }
}), Bl = { class: "gx-controls" }, zl = { class: "gx-ctrl-read" }, Al = /* @__PURE__ */ $e({
  __name: "GraphControls",
  props: {
    scale: {}
  },
  emits: ["zoom-in", "zoom-out", "fit"],
  setup(i, { emit: d }) {
    const e = d;
    return (o, f) => (t(), s("div", Bl, [
      l("button", {
        class: "gx-ctrl",
        type: "button",
        title: "Zoom in",
        "aria-label": "Zoom in",
        onClick: f[0] || (f[0] = (u) => e("zoom-in"))
      }, [
        $(m(P), { icon: "tabler:plus" })
      ]),
      l("div", zl, F(Math.round(i.scale * 100)) + "%", 1),
      l("button", {
        class: "gx-ctrl",
        type: "button",
        title: "Zoom out",
        "aria-label": "Zoom out",
        onClick: f[1] || (f[1] = (u) => e("zoom-out"))
      }, [
        $(m(P), { icon: "tabler:minus" })
      ]),
      l("button", {
        class: "gx-ctrl fit",
        type: "button",
        title: "Fit to view",
        "aria-label": "Fit to view",
        onClick: f[2] || (f[2] = (u) => e("fit"))
      }, [
        $(m(P), { icon: "tabler:focus-centered" })
      ])
    ]));
  }
}), Pl = { class: "gx-display" }, Vl = ["title"], Wl = ["max", "value"], Hl = { class: "gx-display-lvl" }, Xl = { class: "gx-display-lvl-max" }, Yl = ["aria-checked", "title"], Kl = /* @__PURE__ */ $e({
  __name: "GraphDisplayControls",
  props: {
    level: {},
    maxLevel: {},
    conceptsOnly: { type: Boolean },
    hiddenCount: {},
    focused: { type: Boolean }
  },
  emits: ["update:level", "toggle-concepts", "reset"],
  setup(i, { emit: d }) {
    const e = d;
    return (o, f) => (t(), s("div", Pl, [
      i.maxLevel > 1 ? (t(), s("div", {
        key: 0,
        class: "gx-display-slider",
        title: `Showing ${i.level} of ${i.maxLevel} levels`
      }, [
        $(m(P), {
          class: "gx-display-ic",
          icon: "tabler:stack-2",
          "aria-hidden": "true"
        }),
        l("input", {
          class: "gx-range",
          type: "range",
          min: "1",
          max: i.maxLevel,
          value: i.level,
          "aria-label": "Graph depth",
          onInput: f[0] || (f[0] = (u) => e("update:level", Number(u.target.value)))
        }, null, 40, Wl),
        l("span", Hl, [
          ae(F(i.level), 1),
          l("span", Xl, "/" + F(i.maxLevel), 1)
        ]),
        f[3] || (f[3] = l("span", {
          class: "gx-display-div",
          "aria-hidden": "true"
        }, null, -1))
      ], 8, Vl)) : O("", !0),
      l("button", {
        class: "gx-display-row",
        role: "switch",
        "aria-checked": i.conceptsOnly,
        title: i.conceptsOnly ? "Show document nodes" : "Hide document nodes — concepts only",
        onClick: f[1] || (f[1] = (u) => e("toggle-concepts"))
      }, [
        $(m(P), {
          icon: i.conceptsOnly ? "tabler:files-off" : "tabler:files",
          class: "gx-display-ic",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        f[5] || (f[5] = l("span", { class: "gx-display-label" }, "Concepts only", -1)),
        l("span", {
          class: ke(["gx-display-sw", { on: i.conceptsOnly }])
        }, [...f[4] || (f[4] = [
          l("span", { class: "gx-display-knob" }, null, -1)
        ])], 2)
      ], 8, Yl),
      i.hiddenCount || i.focused || i.level < i.maxLevel ? (t(), s(te, { key: 1 }, [
        f[7] || (f[7] = l("span", {
          class: "gx-display-div",
          "aria-hidden": "true"
        }, null, -1)),
        l("button", {
          class: "gx-display-reset",
          title: "Show every node and clear branch isolation",
          onClick: f[2] || (f[2] = (u) => e("reset"))
        }, [
          $(m(P), {
            icon: "tabler:arrow-back-up",
            "aria-hidden": "true"
          }),
          f[6] || (f[6] = l("span", null, "Reset", -1))
        ])
      ], 64)) : O("", !0)
    ]));
  }
});
function He(i) {
  return i !== null && typeof i == "object" && !Array.isArray(i);
}
function yt(i) {
  const d = He(i) ? i : { message: String(i) }, e = d.response, o = He(e) && e.status === 401 ? "auth-expired" : "other";
  Pe.handleError(o, d);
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
}, os = { class: "gx-treat" }, ls = { class: "gx-treat-check" }, ss = { class: "ap-field" }, as = ["value"], is = { class: "ap-field" }, cs = { class: "gx-treat-actions" }, rs = /* @__PURE__ */ $e({
  __name: "GraphView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    loading: { type: Boolean }
  },
  emits: ["select", "changed", "reload"],
  setup(i, { emit: d }) {
    const e = i, o = d, { navWidth: f, railRef: u, navDragging: I, onStart: y } = Lt(), k = E(null), C = E(1), N = /* @__PURE__ */ new Set(), M = T(() => {
      const c = /* @__PURE__ */ new Map();
      for (const n of e.concepts) c.set(n.id, n);
      return c;
    }), A = T(() => e.selectedId && M.value.get(e.selectedId) || null), L = T(() => {
      const c = /* @__PURE__ */ new Map();
      for (const n of e.concepts) c.set(n.id, n.label || n.id.slice(0, 8));
      return c;
    });
    function Z(c) {
      return L.value.get(c) || c.slice(0, 8);
    }
    const G = T(() => Qt(e.concepts, e.edges));
    function D(c) {
      return G.value.get(c)?.fill || De({}).fill;
    }
    const X = T(() => {
      const c = /* @__PURE__ */ new Map();
      for (const n of e.edges)
        (n.edge_type === "subtopic_of" || n.edge_type === "categorized_as") && M.value.has(n.from_node_id) && M.value.has(n.to_node_id) && c.set(n.from_node_id, n.to_node_id);
      return c;
    }), h = T(() => {
      const c = /* @__PURE__ */ new Map();
      for (const n of e.edges) {
        if (n.from_node_id === n.to_node_id) continue;
        const p = c.get(n.to_node_id) || [];
        p.push(n.from_node_id), c.set(n.to_node_id, p);
      }
      return c;
    });
    function v(c) {
      const n = /* @__PURE__ */ new Set([c]), p = [c];
      for (; p.length; ) {
        const Q = p.pop();
        for (const oe of h.value.get(Q) || [])
          n.has(oe) || (n.add(oe), p.push(oe));
      }
      return n;
    }
    const _ = T(() => {
      const c = /* @__PURE__ */ new Map(), n = X.value, p = (Q, oe) => {
        const pe = c.get(Q);
        if (pe !== void 0) return pe;
        const Fe = n.get(Q);
        if (Fe === void 0 || oe.has(Q))
          return c.set(Q, 0), 0;
        oe.add(Q);
        const We = p(Fe, oe) + 1;
        return c.set(Q, We), We;
      };
      for (const Q of e.concepts) p(Q.id, /* @__PURE__ */ new Set());
      return c;
    }), R = T(() => x.value ? _.value.get(x.value) ?? 0 : 0);
    function V(c) {
      return (_.value.get(c) ?? 0) - R.value;
    }
    const J = T(() => {
      let c = 1;
      const n = Ce.value;
      for (const p of e.concepts) {
        if (n && !n.has(p.id)) continue;
        const Q = V(p.id);
        Q > c && (c = Q);
      }
      return c;
    }), ne = E(99), de = T(() => Math.min(ne.value, J.value)), U = E(/* @__PURE__ */ new Set()), x = E(null), W = E(!1);
    function le(c) {
      ne.value = c;
    }
    function ie(c) {
      const n = new Set(U.value);
      n.add(c), U.value = n, e.selectedId && n.has(e.selectedId) && o("select", "");
    }
    function he(c) {
      const n = new Set(U.value);
      for (const p of v(c)) n.add(p);
      U.value = n, e.selectedId && n.has(e.selectedId) && o("select", "");
    }
    const xe = T(() => x.value && e.concepts.find((c) => c.id === x.value) || null), Ce = T(() => x.value ? v(x.value) : null);
    function ye(c) {
      x.value = x.value === c ? null : c, x.value && o("select", c);
    }
    function B(c) {
      x.value = c, o("select", c);
    }
    function a() {
      if (!x.value) return;
      const c = X.value.get(x.value);
      c && M.value.has(c) && !M.value.get(c)?.is_root ? (x.value = c, o("select", c)) : x.value = null;
    }
    const b = T(() => {
      if (!x.value) return "";
      const c = X.value.get(x.value), n = c ? M.value.get(c) : null;
      return n && !n.is_root ? n.label || "parent" : "all";
    });
    function r() {
      x.value = null;
    }
    function z() {
      U.value = /* @__PURE__ */ new Set(), x.value = null, ne.value = 99, W.value = !1;
    }
    ue(x, () => {
      ne.value = 99;
    });
    const H = T(() => {
      const c = Ce.value;
      if (!c && !W.value && !U.value.size && de.value >= J.value) return null;
      const n = /* @__PURE__ */ new Set();
      for (const p of e.concepts)
        c && !c.has(p.id) || V(p.id) > de.value || W.value && p.node_type === "document" || U.value.has(p.id) || n.add(p.id);
      return n;
    });
    function j(c) {
      o("select", c), k.value?.focus(c);
    }
    const q = E({
      open: !1,
      x: 0,
      y: 0,
      concept: null
    }), Te = T(() => {
      const c = q.value.concept;
      if (!c) return [];
      const n = [
        { id: "open", label: "Open", icon: "tabler:arrow-right" },
        { id: "isolate", label: x.value === c.id ? "Clear isolation" : "Isolate branch", icon: "tabler:focus-2" },
        { id: "hide", label: "Hide node", icon: "tabler:eye-off" },
        { id: "hide-branch", label: "Hide branch", icon: "tabler:binary-tree" }
      ];
      return c.node_type !== "document" && n.push(
        { id: "sep", divider: !0 },
        { id: "add", label: "Add child", icon: "tabler:plus" },
        { id: "rename", label: "Rename", icon: "tabler:pencil" },
        { id: "move", label: "Move to…", icon: "tabler:arrow-up-right", disabled: !!c.is_root },
        { id: "delete", label: "Delete", icon: "tabler:trash", danger: !0, disabled: !!c.is_root }
      ), n;
    });
    function Ie(c, n, p) {
      q.value = { open: !0, x: n, y: p, concept: c };
    }
    function Ue(c) {
      const n = M.value.get(c.id);
      n && Ie(n, c.x, c.y);
    }
    function Ve(c) {
      const n = q.value.concept;
      if (n)
        switch (c) {
          case "open":
            j(n.id);
            break;
          case "isolate":
            ye(n.id);
            break;
          case "hide":
            ie(n.id);
            break;
          case "hide-branch":
            he(n.id);
            break;
          default:
            Be.value = n, Se.value = c;
            break;
        }
    }
    const Se = E(""), Be = E(null), Je = T(() => ({ add: "Add child concept", rename: "Rename concept", move: "Move concept", delete: "Delete concept" })[Se.value] || "");
    function qe(c) {
      Se.value = "", c && o("select", c), o("changed");
    }
    const Le = E(!1);
    function et(c) {
      Le.value = !1;
      const n = c.parent_id || c.id;
      n && e.concepts.some((p) => p.id === n) && j(n);
    }
    const g = T(() => e.selectedId ? e.edges.filter((c) => c.from_node_id === e.selectedId || c.to_node_id === e.selectedId) : []), S = E(null), w = E(null);
    ue(() => e.selectedId, () => {
      S.value = null, w.value = null;
    });
    function Y() {
      if (S.value) {
        S.value = null;
        return;
      }
      w.value && (S.value = w.value);
    }
    const ee = T(() => e.concepts.length > 0 && e.concepts.length < 2), K = E(null);
    function me() {
      o("changed");
    }
    const ve = E(!1), be = E("class:fast"), ce = E(""), re = E(!1);
    async function we() {
      if (e.kbId)
        try {
          const { data: c } = await Me.get(`/api/v1/knowledge/${e.kbId}`);
          if (!He(c)) return;
          const n = He(c.knowledge_base) && c.knowledge_base.config || c.config, p = He(n) ? n : {};
          ve.value = p.treatment_enabled === !0, typeof p.treatment_model == "string" && p.treatment_model && (be.value = p.treatment_model), typeof p.treatment_prompt == "string" && (ce.value = p.treatment_prompt);
        } catch {
        }
    }
    async function Re() {
      if (!(!e.kbId || re.value)) {
        re.value = !0;
        try {
          await Me.put(`/api/v1/knowledge/${e.kbId}`, { config: {
            treatment_enabled: ve.value,
            treatment_model: be.value,
            treatment_prompt: ce.value
          } });
          try {
            Pe?.toast?.("Merge settings saved");
          } catch {
          }
        } catch (c) {
          try {
            yt(c);
          } catch {
          }
        } finally {
          re.value = !1;
        }
      }
    }
    async function ze() {
      if (!(!e.kbId || re.value)) {
        re.value = !0;
        try {
          await Me.post(`/api/v1/knowledge/${e.kbId}/treatment`, {});
          try {
            Pe?.toast?.("Merge started — duplicate concepts will be merged.");
          } catch {
          }
        } catch (c) {
          try {
            yt(c);
          } catch {
          }
        } finally {
          re.value = !1;
        }
      }
    }
    function Ae(c) {
      const n = c && (c.detail ?? (c.target && c.target.value));
      typeof n == "string" && n && (be.value = n);
    }
    return ct(() => {
      at("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      }), at("wc-model-picker", { timeoutMs: 1e4 }).catch(() => {
      }), we();
    }), ue(() => e.kbId, () => {
      U.value = /* @__PURE__ */ new Set(), x.value = null, ne.value = 99, W.value = !1, we();
    }), (c, n) => (t(), s("div", {
      ref_key: "railRef",
      ref: u,
      class: ke(["gx", { "wk-dragging": m(I) }]),
      style: _e({ "--kx-rail-width": m(f) + "px" })
    }, [
      i.concepts.length ? (t(), se(m(Ct), { key: 0 }, {
        rail: ge(() => [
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
                disabled: i.loading,
                spin: i.loading,
                onClick: n[3] || (n[3] = (p) => o("reload"))
              }, null, 8, ["disabled", "spin"])
            ])
          ]),
          $(Ot, {
            concepts: i.concepts,
            edges: i.edges,
            "selected-id": i.selectedId,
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
        default: ge(() => [
          Le.value ? (t(), s("div", Zl, [
            $(m(It), {
              "kb-id": i.kbId,
              layout: "panel",
              ask: "",
              onOpen: et,
              onClose: n[6] || (n[6] = (p) => Le.value = !1)
            }, null, 8, ["kb-id"])
          ])) : (t(), s("div", Ql, [
            $(qo, {
              ref_key: "canvasRef",
              ref: k,
              concepts: i.concepts,
              edges: i.edges,
              "visible-ids": H.value,
              colors: G.value,
              "selected-id": i.selectedId || null,
              "highlight-ids": m(N),
              onSelect: n[7] || (n[7] = (p) => o("select", p || "")),
              onScale: n[8] || (n[8] = (p) => C.value = p),
              onNodeContext: Ue,
              onNodeDblclick: B
            }, null, 8, ["concepts", "edges", "visible-ids", "colors", "selected-id", "highlight-ids"]),
            l("div", Jl, [
              $(Ul),
              $(Kl, {
                level: de.value,
                "max-level": J.value,
                "concepts-only": W.value,
                "hidden-count": U.value.size,
                focused: !!x.value,
                "onUpdate:level": le,
                onToggleConcepts: n[9] || (n[9] = (p) => W.value = !W.value),
                onReset: z
              }, null, 8, ["level", "max-level", "concepts-only", "hidden-count", "focused"])
            ]),
            $(Al, {
              scale: C.value,
              onZoomIn: n[10] || (n[10] = (p) => k.value?.zoomBy(1.25)),
              onZoomOut: n[11] || (n[11] = (p) => k.value?.zoomBy(0.8)),
              onFit: n[12] || (n[12] = (p) => k.value?.fit())
            }, null, 8, ["scale"]),
            $(Ke, { name: "gx-ins-fade" }, {
              default: ge(() => [
                xe.value ? (t(), s("div", ql, [
                  l("button", {
                    class: "gx-focusbar-up",
                    title: `Back to ${b.value}`,
                    onClick: a
                  }, [
                    $(m(P), {
                      icon: "tabler:arrow-up",
                      "aria-hidden": "true"
                    })
                  ], 8, es),
                  $(m(P), {
                    class: "gx-focusbar-ic",
                    icon: "tabler:focus-2",
                    "aria-hidden": "true"
                  }),
                  l("span", ts, F(xe.value.label || "concept"), 1),
                  l("button", {
                    class: "gx-focusbar-x",
                    title: "Show the whole graph",
                    onClick: r
                  }, [
                    $(m(P), {
                      icon: "tabler:x",
                      "aria-hidden": "true"
                    })
                  ])
                ])) : O("", !0)
              ]),
              _: 1
            }),
            $(Ke, { name: "gx-ins-fade" }, {
              default: ge(() => [
                A.value ? (t(), se(Tl, {
                  key: 0,
                  "kb-id": i.kbId,
                  concept: A.value,
                  edges: g.value,
                  "label-of": Z,
                  "color-of": D,
                  "original-open": !!S.value,
                  onSelect: n[13] || (n[13] = (p) => j(p)),
                  onClose: n[14] || (n[14] = (p) => o("select", "")),
                  onOriginalAvailable: n[15] || (n[15] = (p) => w.value = p),
                  onToggleOriginal: Y
                }, null, 8, ["kb-id", "concept", "edges", "original-open"])) : O("", !0)
              ]),
              _: 1
            }),
            $(Ke, { name: "gx-ins-fade" }, {
              default: ge(() => [
                ee.value ? (t(), s("div", ns, [
                  $(m(P), {
                    icon: "tabler:plant-2",
                    "aria-hidden": "true"
                  }),
                  n[28] || (n[28] = l("span", null, "Add more content to grow the graph.", -1)),
                  l("button", {
                    class: "gx-sparse-cta",
                    onClick: n[16] || (n[16] = (p) => K.value = "add")
                  }, [
                    $(m(P), {
                      icon: "tabler:plus",
                      "aria-hidden": "true"
                    }),
                    n[27] || (n[27] = ae(" Add content ", -1))
                  ])
                ])) : O("", !0)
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
        default: ge(() => [
          $(St, {
            "kb-id": i.kbId,
            noun: "document",
            onChanged: me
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
        default: ge(() => [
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
                value: be.value,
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
                disabled: re.value,
                onClick: Re
              }, {
                default: ge(() => [...n[32] || (n[32] = [
                  ae("Save", -1)
                ])]),
                _: 1
              }, 8, ["disabled"]),
              $(m(Ze), {
                variant: "primary",
                disabled: re.value,
                onClick: ze
              }, {
                default: ge(() => [...n[33] || (n[33] = [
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
        default: ge(() => [
          Se.value ? (t(), se(Rt, {
            key: 0,
            "kb-id": i.kbId,
            mode: Se.value,
            target: Be.value,
            concepts: i.concepts,
            edges: i.edges,
            onSaved: qe,
            onClose: n[22] || (n[22] = (p) => Se.value = "")
          }, null, 8, ["kb-id", "mode", "target", "concepts", "edges"])) : O("", !0)
        ]),
        _: 1
      }, 8, ["open", "title"]),
      $(m(xt), {
        contained: "",
        open: !!S.value,
        title: S.value?.title || A.value?.label || "",
        "content-type": S.value?.contentType || "",
        "source-url": S.value?.sourceUrl || "",
        onClose: n[24] || (n[24] = (p) => S.value = null)
      }, null, 8, ["open", "title", "content-type", "source-url"]),
      $(Tt, {
        open: q.value.open,
        x: q.value.x,
        y: q.value.y,
        items: Te.value,
        onPick: Ve,
        onClose: n[25] || (n[25] = (p) => q.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"])
    ], 6));
  }
}), us = { class: "kb-page" }, ds = ["disabled"], vs = "kb10:wiki:view", fs = /* @__PURE__ */ $e({
  __name: "KbWiki",
  setup(i) {
    const d = zt(), e = At(), o = T(() => d.value.config?.kb_id || ""), f = T(() => d.value.config?.route || "");
    let u = !1;
    function I() {
      const B = d.value.config?.view;
      return B === "graph" || B === "wiki" ? B : localStorage.getItem(vs) === "graph" ? "graph" : "wiki";
    }
    const y = E(I());
    ue(() => d.value.config?.view, (B) => {
      (B === "graph" || B === "wiki") && B !== y.value && (y.value = B);
    });
    const k = E(!1), C = E(""), N = E(""), M = E([]), A = E([]), L = E(""), Z = E(null), G = E(!1), D = T(() => {
      const B = Z.value;
      return B ? B.error ? `Graph enrichment failed: ${B.error}` : B.agent_missing ? B.agent_error || "The configured enrichment agent is unavailable; documents fall back to default placement." : "" : "";
    }), X = T(() => !!Z.value?.error);
    async function h() {
      if (!(!o.value || G.value)) {
        G.value = !0;
        try {
          await Me.post(`/api/v1/kb10/${o.value}/enrichment`), Z.value = null;
        } catch (B) {
          Pe.handleError(B?.response?.status === 401 ? "auth-expired" : "other", B);
        } finally {
          G.value = !1;
        }
      }
    }
    const v = T(() => {
      const B = /* @__PURE__ */ new Map();
      for (const a of M.value) B.set(a.id, a);
      return B;
    }), _ = T(() => $t(M.value, A.value)[0]?.concept.id || "");
    let R = 0, V = !1;
    async function J(B = !1) {
      const a = o.value;
      if (!a || V) return;
      const b = ++R;
      B || (k.value = !0), C.value = "";
      try {
        const { data: r } = await Me.get(`/api/v1/kb10/${a}/graph?include_indexing=true`);
        if (b !== R || o.value !== a) return;
        if (r?.success) {
          M.value = r.nodes || [], A.value = r.edges || [], N.value = Jt(r.pending_source);
          const z = r.enrichment || {};
          Z.value = z.error || z.agent_missing ? z : null, L.value && !v.value.has(L.value) && (L.value = ""), L.value || (f.value && v.value.has(f.value) ? ne(f.value) : y.value === "wiki" && _.value && (u = !0, L.value = _.value, u = !1));
        } else
          C.value = r?.error && gt(r.error) ? pt : r?.error || "";
      } catch (r) {
        if (b !== R) return;
        const z = r?.response?.data?.error || r?.message || "could not load the knowledge base";
        C.value = gt(z) ? pt : z, Pe.handleError(r?.response?.status === 401 ? "auth-expired" : "other", r);
      } finally {
        b === R && !B && (k.value = !1);
      }
    }
    function ne(B) {
      if ((B || "") !== (L.value || "")) {
        if (!B) {
          L.value = "";
          return;
        }
        v.value.has(B) && (u = !0, L.value = B, u = !1);
      }
    }
    ue(L, (B) => {
      u || e("navigate", B || "");
    }), ue(f, (B) => ne(B));
    let de = null;
    function U() {
      de && (clearTimeout(de), de = null);
    }
    function x() {
      V || !o.value || (U(), de = setTimeout(() => {
        de = null, J(!0);
      }, 400));
    }
    function W() {
      V = !0, R++, U(), k.value = !1;
    }
    let le = null, ie = 0;
    function he(B) {
      const a = ++ie;
      if (V = !1, le && (le(), le = null), !B) return;
      const b = qt(
        B,
        () => {
          a === ie && x();
        },
        () => {
          a === ie && W();
        }
      );
      if (a !== ie) {
        b && b();
        return;
      }
      le = b;
    }
    Qe(() => {
      ie++, U(), le && le();
    }), ue(y, (B) => {
      B === "wiki" && !L.value && _.value && (u = !0, L.value = _.value, u = !1);
    }), ue(o, (B) => {
      U(), L.value = "", N.value = "", he(B), J();
    }, { immediate: !0 });
    function xe(B) {
      B !== L.value && (L.value = B);
    }
    function Ce() {
      o.value && e("kb-changed", { kb_id: o.value }), J(!0);
    }
    function ye() {
      J();
    }
    return (B, a) => (t(), s("div", us, [
      C.value ? (t(), se(m(lt), {
        key: 0,
        tone: "info"
      }, {
        default: ge(() => [
          ae(F(C.value), 1)
        ]),
        _: 1
      })) : O("", !0),
      N.value ? (t(), se(m(lt), {
        key: 1,
        role: "status"
      }, {
        default: ge(() => [
          ae(F(N.value), 1)
        ]),
        _: 1
      })) : O("", !0),
      D.value ? (t(), se(m(lt), {
        key: 2,
        tone: "warn"
      }, {
        default: ge(() => [
          ae(F(D.value) + " ", 1),
          X.value ? (t(), s("button", {
            key: 0,
            type: "button",
            class: "kx-notice-action",
            disabled: G.value,
            onClick: h
          }, F(G.value ? "Retrying…" : "Retry"), 9, ds)) : O("", !0)
        ]),
        _: 1
      })) : O("", !0),
      k.value && !M.value.length ? (t(), se(m(sn), {
        key: 3,
        icon: y.value === "graph" ? "tabler:topology-star-3" : void 0,
        label: y.value === "graph" ? "Building the concept graph…" : void 0
      }, null, 8, ["icon", "label"])) : (t(), se(Ke, {
        key: 4,
        name: "kb-fade",
        mode: "out-in"
      }, {
        default: ge(() => [
          y.value === "wiki" ? (t(), se(zo, {
            key: "wiki",
            class: "kb-view",
            "kb-id": o.value,
            concepts: M.value,
            edges: A.value,
            "selected-id": L.value,
            loading: k.value,
            onSelect: xe,
            onChanged: Ce,
            onReload: ye
          }, null, 8, ["kb-id", "concepts", "edges", "selected-id", "loading"])) : (t(), se(rs, {
            key: "graph",
            class: "kb-view",
            "kb-id": o.value,
            concepts: M.value,
            edges: A.value,
            "selected-id": L.value,
            loading: k.value,
            onSelect: xe,
            onChanged: Ce,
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
