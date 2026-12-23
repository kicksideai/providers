import { defineComponent as _e, openBlock as l, createElementBlock as f, toDisplayString as N, createElementVNode as n, createVNode as y, unref as r, createCommentVNode as S, ref as R, computed as C, createTextVNode as ee, normalizeClass as we, defineAsyncComponent as Ct, onMounted as It, watch as he, Fragment as se, renderList as be, createBlock as te, withCtx as oe, withModifiers as Me, normalizeStyle as Se, withDirectives as Le, vModelText as Je, vModelSelect as pt, onBeforeUnmount as dt, onUnmounted as Lt, nextTick as st, createStaticVNode as Pt, Transition as Qe, vModelCheckbox as Ft } from "vue";
import { loadByTagName as it, api as Ie, host as Ne } from "@wippy-fe/proxy";
import { u as At, a as Ut } from "./wc-runtime-CuuaQDIp.js";
import { q as zt, t as Wt, v as Vt, e as ft, d as Ce, g as Ht, h as Ke, r as Kt, j as Xe, w as Pe, x as ct, y as Ze, l as ut, z as gt, A as Mt, B as Xt, C as mt, D as Yt, F as Gt, u as jt, a as St, b as Rt, k as Zt, m as ze, o as Tt, p as Qt, n as bt, c as Jt, G as qt, H as ht, I as en, J as tn, K as nn, N as yt, L as on, _ as at, f as ln, E as kt, i as xt, s as an } from "./AddPanel.vue_vue_type_script_setup_true_lang-Da5Hrg58.js";
import { Icon as z } from "@iconify/vue";
import { _ as Ee } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
import { _ as sn } from "./OriginalOverlay.vue_vue_type_script_setup_true_lang-BobrSbB2.js";
const cn = { class: "kx-count" }, rn = /* @__PURE__ */ _e({
  __name: "CountPill",
  props: {
    value: {}
  },
  setup(a) {
    return (p, t) => (l(), f("span", cn, N(a.value), 1));
  }
}), dn = { class: "kx-loading kx-loading-centered" }, un = { class: "kx-loading-inner" }, vn = { key: 0 }, pn = /* @__PURE__ */ _e({
  __name: "KbLoading",
  props: {
    icon: { default: "tabler:loader-2" },
    label: {}
  },
  setup(a) {
    return (p, t) => (l(), f("div", dn, [
      n("div", un, [
        y(r(z), {
          icon: a.icon,
          class: "spin",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        a.label ? (l(), f("span", vn, N(a.label), 1)) : S("", !0)
      ])
    ]));
  }
}), fn = /* @__PURE__ */ _e({
  __name: "ViewOriginalButton",
  props: {
    label: {}
  },
  emits: ["open"],
  setup(a, { emit: p }) {
    const t = p;
    return (o, s) => (l(), f("button", {
      type: "button",
      class: "kx-btn kx-btn-ghost sm",
      onClick: s[0] || (s[0] = (u) => t("open"))
    }, [
      y(r(z), {
        icon: "tabler:file-search",
        "aria-hidden": "true"
      }),
      n("span", null, N(a.label || "View original"), 1)
    ]));
  }
}), gn = { class: "kc-docsum" }, mn = { class: "kc-docsum-h" }, bn = /* @__PURE__ */ _e({
  __name: "KbSummary",
  props: {
    text: {},
    label: { default: "Summary" },
    icon: { default: "tabler:file-description" },
    collapsible: { type: Boolean }
  },
  setup(a) {
    const p = a, t = R(!1), o = C(() => p.collapsible === !0 && p.text.length > 320);
    return (s, u) => (l(), f("section", gn, [
      n("div", mn, [
        y(r(z), {
          icon: a.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        ee(" " + N(a.label), 1)
      ]),
      n("p", {
        class: we(["kc-docsum-b", { clamp: o.value && !t.value }])
      }, N(a.text), 3),
      o.value ? (l(), f("button", {
        key: 0,
        class: "kc-docsum-more",
        type: "button",
        onClick: u[0] || (u[0] = (O) => t.value = !t.value)
      }, N(t.value ? "Show less" : "Show more"), 1)) : S("", !0)
    ]));
  }
}), hn = {
  key: 0,
  class: "doc-shell wr-shell"
}, yn = { class: "doc-bar" }, kn = { class: "kx-cut" }, xn = { class: "doc-bar-title doc-wide kx-cut" }, wn = { class: "doc-prose" }, _n = { class: "doc-skel" }, $n = { class: "doc-bar" }, Cn = { class: "kx-cut" }, In = { class: "doc-bar-title doc-wide kx-cut" }, Mn = { class: "wr-state err" }, Sn = { class: "doc-bar" }, Rn = { class: "kx-cut" }, Tn = { class: "wk-bar-heading doc-wide" }, On = {
  key: 0,
  class: "wk-crumbs-inline",
  "aria-label": "Topic path"
}, En = ["onClick"], Dn = { class: "doc-bar-title kx-cut" }, Nn = { class: "doc-wide doc-bar-search" }, Bn = { class: "doc-phone" }, Ln = {
  key: 0,
  class: "doc-wide"
}, Pn = {
  key: 0,
  class: "wk-topic-desc"
}, Fn = ["aria-label"], An = ["onClick"], Un = { class: "doc-row-name" }, zn = { class: "kx-cut" }, Wn = { class: "doc-wide doc-quiet kx-cut" }, Vn = { class: "doc-row-acts" }, Hn = ["onClick"], Kn = { class: "doc-row-name" }, Xn = { class: "kx-cut" }, Yn = ["title"], Gn = { class: "doc-wide doc-quiet kx-cut doc-row-by" }, jn = { class: "doc-right doc-quiet" }, Zn = ["onClick"], Qn = {
  key: 1,
  class: "wr-foot"
}, Jn = { class: "wr-foot-group" }, qn = { class: "wr-foot-links" }, eo = ["onClick"], to = { class: "doc-bar" }, no = { class: "kx-cut" }, oo = { class: "wk-bar-heading doc-wide" }, lo = {
  key: 0,
  class: "wk-crumbs-inline",
  "aria-label": "Topic path"
}, ao = ["onClick"], so = { class: "doc-bar-title kx-cut" }, io = { class: "doc-wide doc-bar-search" }, co = { class: "doc-phone" }, ro = {
  key: 0,
  class: "doc-wide"
}, uo = { class: "wk-overview-scroll" }, vo = {
  key: 0,
  class: "wr-lede"
}, po = {
  key: 1,
  class: "wr-grid"
}, fo = ["onClick"], go = { class: "wr-card-top" }, mo = { class: "wr-card-ic" }, bo = { class: "wr-card-name" }, ho = {
  key: 0,
  class: "wr-card-desc"
}, yo = { class: "wr-card-meta" }, ko = {
  key: 0,
  class: "wr-card-stat"
}, xo = {
  key: 1,
  class: "wr-card-stat"
}, wo = {
  key: 2,
  class: "wr-card-stat"
}, _o = {
  key: 3,
  class: "wr-foot"
}, $o = { class: "wr-foot-group" }, Co = { class: "wr-foot-links" }, Io = ["onClick"], Mo = { class: "doc-bar" }, So = { class: "kx-cut" }, Ro = { class: "doc-bar-title doc-wide kx-cut" }, To = {
  key: 0,
  class: "doc-wide"
}, Oo = { class: "wk-overview-scroll" }, Eo = /* @__PURE__ */ _e({
  __name: "WikiReader",
  props: {
    kbId: {},
    concept: {},
    edges: {},
    conceptsById: {},
    canWrite: { type: Boolean, default: !1 },
    crumbs: { default: () => [] },
    editable: { type: Boolean, default: !1 },
    creatingPage: { type: Boolean, default: !1 }
  },
  emits: ["navigate", "updated", "new-page", "upload", "open-search", "open-topics", "open-structure", "delete-page"],
  setup(a, { emit: p }) {
    const t = Ct(() => import("./TiptapDocWorkspace-4p2mn-6E.js")), o = a, s = p, u = R(!1), O = R(""), w = R([]), E = R(""), P = R(""), U = R(""), B = C(() => zt(o.concept, o.edges)), Y = C(() => Wt(o.concept, o.edges, o.conceptsById)), K = C(() => Vt(o.concept, o.edges, o.conceptsById)), Z = C(() => o.crumbs.length ? o.crumbs[o.crumbs.length - 1] : null), j = C(() => {
      for (const g of o.conceptsById.values())
        if (g.is_root) return g;
      return null;
    }), D = C(() => w.value.length === 1 ? w.value[0] : E.value && w.value.find((g) => g.id === E.value) || null), X = C(() => w.value.length > 1 && !D.value), k = C(() => o.concept ? o.concept.is_root ? "Overview" : o.concept.label || o.concept.id : "Wiki"), h = C(() => {
      const g = P.value.trim().toLowerCase();
      return g ? w.value.filter((c) => {
        const e = I(c).toLowerCase();
        return c.title.toLowerCase().includes(g) || e.includes(g);
      }) : w.value;
    }), _ = C(() => {
      const g = (X.value ? P.value : U.value).trim().toLowerCase();
      return g ? Y.value.filter((c) => (c.label || c.id).toLowerCase().includes(g) || (c.description || "").toLowerCase().includes(g)) : Y.value;
    });
    function I(g) {
      const c = g.metadata?.relative_path;
      return typeof c == "string" && c.trim() ? c.trim() : "";
    }
    function V(g) {
      return {
        id: g.id,
        node_type: "document",
        content: g.content,
        content_type: g.contentType,
        metadata: g.metadata,
        external_id: g.externalId,
        external_source: g.externalSource,
        created_at: g.createdAt,
        updated_at: g.updatedAt,
        last_editor_name: g.lastEditorName,
        last_editor_kind: g.lastEditorKind,
        pending_suggestions: g.pendingSuggestions,
        active_editors: g.activeEditors
      };
    }
    function ae(g) {
      return g.lastEditorKind === "agent" ? { name: g.lastEditorName || "Agent", isAgent: !0 } : g.lastEditorName ? { name: g.lastEditorName, isAgent: !1 } : g.metadata?.source === "editor" ? { name: "Edited", isAgent: !1 } : { name: "Imported", isAgent: !1 };
    }
    const ve = C(() => {
      const g = [], c = /* @__PURE__ */ new Set(), e = (d) => {
        !d || d.is_root || d.node_type === "document" || c.has(d.id) || (c.add(d.id), g.push({ id: d.id, label: d.label || d.id }));
      };
      o.concept && o.concept.node_type !== "document" ? e(o.concept) : Z.value && e(Z.value);
      for (const d of Y.value) e(d);
      for (const d of K.value) e(d.concept);
      return g;
    }), ce = C(() => !!(w.value.length > 1 && D.value || Z.value || j.value && o.concept && j.value.id !== o.concept.id)), de = C(() => w.value.length > 1 && D.value ? `Back to ${k.value}` : Z.value ? `Back to ${Z.value.label || Z.value.id}` : "Back to Overview");
    function G() {
      if (w.value.length > 1 && D.value) {
        E.value = "";
        return;
      }
      if (Z.value) {
        s("navigate", Z.value);
        return;
      }
      if (j.value && o.concept && j.value.id !== o.concept.id) {
        s("navigate", j.value);
        return;
      }
      s("open-topics");
    }
    function fe(g) {
      if (o.concept?.id === g && w.value.length > 1 && D.value) {
        E.value = "";
        return;
      }
      const c = o.conceptsById.get(g);
      c && s("navigate", c);
    }
    const le = R({
      open: !1,
      x: 0,
      y: 0,
      page: null
    }), M = C(() => {
      if (!le.value.page) return [];
      const c = [{ id: "open", label: "Open page", icon: "tabler:arrow-right" }];
      return o.canWrite && (c.push({ id: "sep", divider: !0 }), c.push({ id: "delete", label: "Delete page", icon: "tabler:trash", danger: !0 })), c;
    });
    function H(g, c) {
      const d = g?.currentTarget?.getBoundingClientRect();
      le.value = { open: !0, x: d ? d.right : g?.clientX ?? 240, y: d ? d.bottom + 4 : g?.clientY ?? 140, page: c };
    }
    function L(g) {
      const c = le.value.page;
      c && (g === "open" ? E.value = c.id : g === "delete" && s("delete-page", V(c)));
    }
    const ne = R(null);
    function Q() {
      const c = ne.value?.$el?.getBoundingClientRect();
      s("open-structure", { x: c ? c.right : 240, y: c ? c.bottom + 4 : 64 });
    }
    async function F(g) {
      const { data: c } = await Ie.get(`/api/v1/kb10/${o.kbId}/browse?node_id=${encodeURIComponent(g)}`);
      if (!c?.success || !c.node) return null;
      const e = c.node, d = typeof e.content == "string" ? e.content : "", W = e.metadata || {};
      if (!d.trim() && W.status !== "failed") return null;
      const Oe = W.title || W.filename || W.original_filename || W.source_url || o.conceptsById.get(g)?.label || "Untitled page";
      return {
        id: g,
        title: Oe,
        content: d,
        contentType: e.content_type || "text/markdown",
        metadata: W,
        externalId: e.external_id,
        externalSource: e.external_source,
        createdAt: e.created_at,
        updatedAt: e.updated_at,
        lastEditorName: e.last_editor_name,
        lastEditorKind: e.last_editor_kind,
        pendingSuggestions: Number(e.pending_suggestions) || 0,
        activeEditors: Number(e.active_editors) || 0
      };
    }
    It(() => {
      it("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    });
    let x = 0;
    async function A() {
      const g = o.concept, c = ++x;
      if (w.value = [], E.value = "", P.value = "", U.value = "", O.value = "", !g || !o.kbId) return;
      const e = B.value;
      if (e.length) {
        u.value = !0;
        try {
          const d = await Promise.all(e.map((W) => F(W).catch(() => null)));
          if (c !== x) return;
          w.value = d.filter((W) => W != null), !w.value.length && e.length && (O.value = "The source for this page could not be loaded.");
        } catch (d) {
          if (c !== x) return;
          O.value = d?.response?.data?.error || d?.message || "Could not load this page";
        } finally {
          c === x && (u.value = !1);
        }
      }
    }
    return he([() => o.concept?.id, () => o.kbId], ([g, c], [e, d]) => {
      e !== void 0 && g === e && c === d || A();
    }, { immediate: !0 }), (g, c) => a.concept ? (l(), f("div", hn, [
      u.value ? (l(), f(se, { key: 0 }, [
        n("div", yn, [
          n("button", {
            type: "button",
            class: "doc-phone-folder",
            onClick: c[0] || (c[0] = (e) => s("open-topics"))
          }, [
            y(r(z), {
              icon: "tabler:topology-star-3",
              "aria-hidden": "true"
            }),
            n("span", kn, N(k.value), 1),
            c[22] || (c[22] = n("span", {
              class: "doc-tools-caret",
              "aria-hidden": "true"
            }, null, -1))
          ]),
          n("h2", xn, N(k.value), 1)
        ]),
        n("div", wn, [
          n("div", _n, [
            (l(), f(se, null, be(6, (e) => n("div", {
              key: e,
              class: "doc-skel-line"
            })), 64))
          ])
        ])
      ], 64)) : O.value ? (l(), f(se, { key: 1 }, [
        n("div", $n, [
          n("button", {
            type: "button",
            class: "doc-phone-folder",
            onClick: c[1] || (c[1] = (e) => s("open-topics"))
          }, [
            y(r(z), {
              icon: "tabler:topology-star-3",
              "aria-hidden": "true"
            }),
            n("span", Cn, N(k.value), 1),
            c[23] || (c[23] = n("span", {
              class: "doc-tools-caret",
              "aria-hidden": "true"
            }, null, -1))
          ]),
          n("h2", In, N(k.value), 1)
        ]),
        n("div", Mn, [
          y(r(z), {
            icon: "tabler:alert-circle",
            "aria-hidden": "true"
          }),
          n("span", null, N(O.value), 1)
        ])
      ], 64)) : D.value ? (l(), te(r(t), {
        key: D.value.id,
        "kb-id": a.kbId,
        node: V(D.value),
        "can-write": a.canWrite,
        "library-org": !1,
        "show-back": ce.value,
        "back-label": de.value,
        topics: ve.value,
        "relative-path": I(D.value),
        onBack: G,
        onSelectTopic: fe,
        onUpdated: c[2] || (c[2] = (e) => s("updated")),
        onDeletePermanent: c[3] || (c[3] = (e) => s("delete-page", e))
      }, null, 8, ["kb-id", "node", "can-write", "show-back", "back-label", "topics", "relative-path"])) : X.value ? (l(), f(se, { key: 3 }, [
        n("div", Sn, [
          n("button", {
            type: "button",
            class: "doc-phone-folder",
            onClick: c[4] || (c[4] = (e) => s("open-topics"))
          }, [
            y(r(z), {
              icon: "tabler:topology-star-3",
              "aria-hidden": "true"
            }),
            n("span", Rn, N(k.value), 1),
            c[24] || (c[24] = n("span", {
              class: "doc-tools-caret",
              "aria-hidden": "true"
            }, null, -1))
          ]),
          n("div", Tn, [
            a.crumbs.length ? (l(), f("nav", On, [
              (l(!0), f(se, null, be(a.crumbs, (e) => (l(), f(se, {
                key: e.id
              }, [
                n("button", {
                  type: "button",
                  class: "wk-crumb",
                  onClick: (d) => s("navigate", e)
                }, N(e.label || e.id), 9, En),
                y(r(z), {
                  class: "wk-crumb-sep",
                  icon: "tabler:chevron-right",
                  "aria-hidden": "true"
                })
              ], 64))), 128))
            ])) : S("", !0),
            n("h2", Dn, N(k.value), 1)
          ]),
          c[27] || (c[27] = n("span", { class: "doc-grow" }, null, -1)),
          n("div", Nn, [
            y(r(ft), {
              modelValue: P.value,
              "onUpdate:modelValue": c[5] || (c[5] = (e) => P.value = e),
              placeholder: "Search in this topic",
              onEnter: c[6] || (c[6] = (e) => P.value.trim() ? s("open-search") : void 0)
            }, null, 8, ["modelValue"])
          ]),
          n("span", Bn, [
            y(r(Ce), {
              icon: "tabler:search",
              label: "Search wiki",
              onClick: c[7] || (c[7] = (e) => s("open-search"))
            })
          ]),
          a.canWrite ? (l(), f("span", Ln, [
            y(r(Ee), {
              variant: "ghost",
              icon: "tabler:upload",
              small: "",
              onClick: c[8] || (c[8] = (e) => s("upload"))
            }, {
              default: oe(() => [...c[25] || (c[25] = [
                ee("Upload", -1)
              ])]),
              _: 1
            })
          ])) : S("", !0),
          a.canWrite ? (l(), te(r(Ee), {
            key: 1,
            icon: "tabler:plus",
            small: "",
            loading: a.creatingPage,
            disabled: a.creatingPage,
            onClick: c[9] || (c[9] = (e) => s("new-page"))
          }, {
            default: oe(() => [...c[26] || (c[26] = [
              ee("New page", -1)
            ])]),
            _: 1
          }, 8, ["loading", "disabled"])) : S("", !0),
          a.editable ? (l(), te(r(Ce), {
            key: 2,
            ref_key: "structBtnRef",
            ref: ne,
            icon: "tabler:dots",
            label: "Topic options",
            size: "sm",
            onClick: Q
          }, null, 512)) : S("", !0)
        ]),
        a.concept.description ? (l(), f("p", Pn, N(a.concept.description), 1)) : S("", !0),
        n("div", {
          class: "doc-list",
          role: "table",
          "aria-label": `Pages in ${k.value}`
        }, [
          c[31] || (c[31] = n("div", {
            class: "doc-row doc-row-head",
            role: "row"
          }, [
            n("span"),
            n("span", null, "Name"),
            n("span", { class: "doc-wide" }, "Last change by"),
            n("span", { class: "doc-right" }, "Changed"),
            n("span")
          ], -1)),
          (l(!0), f(se, null, be(_.value, (e) => (l(), f("div", {
            key: "topic-" + e.id,
            class: "doc-row doc-row-clickable",
            role: "row",
            onClick: (d) => s("navigate", e)
          }, [
            y(r(z), {
              icon: "tabler:topology-star-3",
              class: "doc-row-icon folder",
              "aria-hidden": "true"
            }),
            n("span", Un, [
              n("span", zn, N(e.label || e.id), 1)
            ]),
            n("span", Wn, N(e.document_count || 0) + " " + N((e.document_count || 0) === 1 ? "page" : "pages"), 1),
            c[28] || (c[28] = n("span", { class: "doc-right doc-quiet" }, null, -1)),
            n("span", Vn, [
              y(r(z), {
                class: "wk-row-go",
                icon: "tabler:chevron-right",
                "aria-hidden": "true"
              })
            ])
          ], 8, An))), 128)),
          (l(!0), f(se, null, be(h.value, (e) => (l(), f("div", {
            key: e.id,
            class: "doc-row doc-row-clickable",
            role: "row",
            "data-testid": "wiki-page-row",
            onClick: (d) => E.value = e.id
          }, [
            y(r(z), {
              icon: r(Ht)(V(e)),
              class: "doc-row-icon",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            n("span", Kn, [
              n("span", Xn, N(e.title), 1),
              I(e) ? (l(), f("span", {
                key: 0,
                class: "doc-row-path kx-cut",
                title: I(e)
              }, N(I(e)), 9, Yn)) : S("", !0),
              (e.activeEditors || 0) > 0 ? (l(), te(r(Ke), {
                key: 1,
                severity: "success"
              }, {
                default: oe(() => [
                  ee(N(e.activeEditors) + " editing", 1)
                ]),
                _: 2
              }, 1024)) : S("", !0),
              (e.pendingSuggestions || 0) > 0 ? (l(), te(r(Ke), {
                key: 2,
                severity: "info"
              }, {
                default: oe(() => [
                  ee(N(e.pendingSuggestions) + " new", 1)
                ]),
                _: 2
              }, 1024)) : S("", !0),
              e.metadata?.status === "failed" ? (l(), te(r(Ke), {
                key: 3,
                severity: "danger"
              }, {
                default: oe(() => [...c[29] || (c[29] = [
                  ee("Not readable", -1)
                ])]),
                _: 1
              })) : S("", !0)
            ]),
            n("span", Gn, [
              ae(e).isAgent ? (l(), te(r(z), {
                key: 0,
                icon: "tabler:robot",
                "aria-hidden": "true"
              })) : S("", !0),
              ee(N(ae(e).name), 1)
            ]),
            n("span", jn, N(r(Kt)(e.updatedAt || e.createdAt)), 1),
            n("span", {
              class: "doc-row-acts",
              onClick: c[10] || (c[10] = Me(() => {
              }, ["stop"]))
            }, [
              n("span", {
                onClick: Me((d) => H(d, e), ["stop"])
              }, [
                y(r(Ce), {
                  icon: "tabler:dots",
                  label: `More for ${e.title}`,
                  size: "sm"
                }, null, 8, ["label"])
              ], 8, Zn)
            ])
          ], 8, Hn))), 128)),
          !h.value.length && !_.value.length ? (l(), te(Xe, {
            key: 0,
            icon: "tabler:search-off",
            title: "No matching pages",
            hint: "Try a different filter or search the entire wiki.",
            tone: "muted"
          })) : S("", !0),
          K.value.length ? (l(), f("footer", Qn, [
            n("div", Jn, [
              c[30] || (c[30] = n("span", { class: "wr-foot-h" }, "Related topics", -1)),
              n("div", qn, [
                (l(!0), f(se, null, be(K.value, (e) => (l(), f("button", {
                  key: e.concept.id,
                  type: "button",
                  class: "doc-topic-btn",
                  onClick: (d) => s("navigate", e.concept)
                }, [
                  y(r(Ke), { icon: "tabler:topology-star-3" }, {
                    default: oe(() => [
                      ee(N(e.concept.label || e.concept.id), 1)
                    ]),
                    _: 2
                  }, 1024)
                ], 8, eo))), 128))
              ])
            ])
          ])) : S("", !0)
        ], 8, Fn)
      ], 64)) : Y.value.length ? (l(), f(se, { key: 4 }, [
        n("div", to, [
          n("button", {
            type: "button",
            class: "doc-phone-folder",
            onClick: c[11] || (c[11] = (e) => s("open-topics"))
          }, [
            y(r(z), {
              icon: a.concept.is_root ? "tabler:home" : "tabler:topology-star-3",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            n("span", no, N(k.value), 1),
            c[32] || (c[32] = n("span", {
              class: "doc-tools-caret",
              "aria-hidden": "true"
            }, null, -1))
          ]),
          n("div", oo, [
            a.crumbs.length ? (l(), f("nav", lo, [
              (l(!0), f(se, null, be(a.crumbs, (e) => (l(), f(se, {
                key: e.id
              }, [
                n("button", {
                  type: "button",
                  class: "wk-crumb",
                  onClick: (d) => s("navigate", e)
                }, N(e.label || e.id), 9, ao),
                y(r(z), {
                  class: "wk-crumb-sep",
                  icon: "tabler:chevron-right",
                  "aria-hidden": "true"
                })
              ], 64))), 128))
            ])) : S("", !0),
            n("h2", so, N(k.value), 1)
          ]),
          c[35] || (c[35] = n("span", { class: "doc-grow" }, null, -1)),
          n("div", io, [
            y(r(ft), {
              modelValue: U.value,
              "onUpdate:modelValue": c[12] || (c[12] = (e) => U.value = e),
              placeholder: "Filter topics…",
              onEnter: c[13] || (c[13] = (e) => U.value.trim() ? s("open-search") : void 0)
            }, null, 8, ["modelValue"])
          ]),
          n("span", co, [
            y(r(Ce), {
              icon: "tabler:search",
              label: "Search wiki",
              onClick: c[14] || (c[14] = (e) => s("open-search"))
            })
          ]),
          a.canWrite ? (l(), f("span", ro, [
            y(r(Ee), {
              variant: "ghost",
              icon: "tabler:upload",
              small: "",
              onClick: c[15] || (c[15] = (e) => s("upload"))
            }, {
              default: oe(() => [...c[33] || (c[33] = [
                ee("Upload", -1)
              ])]),
              _: 1
            })
          ])) : S("", !0),
          a.canWrite ? (l(), te(r(Ee), {
            key: 1,
            icon: "tabler:plus",
            small: "",
            loading: a.creatingPage,
            disabled: a.creatingPage,
            onClick: c[16] || (c[16] = (e) => s("new-page"))
          }, {
            default: oe(() => [...c[34] || (c[34] = [
              ee("New page", -1)
            ])]),
            _: 1
          }, 8, ["loading", "disabled"])) : S("", !0),
          a.editable ? (l(), te(r(Ce), {
            key: 2,
            ref_key: "structBtnRef",
            ref: ne,
            icon: "tabler:dots",
            label: "Topic options",
            size: "sm",
            onClick: Q
          }, null, 512)) : S("", !0)
        ]),
        n("div", uo, [
          a.concept.description ? (l(), f("p", vo, N(a.concept.description), 1)) : S("", !0),
          _.value.length ? (l(), f("div", po, [
            (l(!0), f(se, null, be(_.value, (e) => (l(), f("button", {
              key: e.id,
              type: "button",
              class: "wr-card",
              style: Se({ "--c": r(Pe)(e).fill }),
              onClick: (d) => s("navigate", e)
            }, [
              n("span", go, [
                n("span", mo, [
                  y(r(z), {
                    icon: r(ct)(e),
                    "aria-hidden": "true"
                  }, null, 8, ["icon"])
                ]),
                y(r(z), {
                  class: "wr-card-go",
                  icon: "tabler:arrow-up-right",
                  "aria-hidden": "true"
                })
              ]),
              n("span", bo, N(e.label || e.id), 1),
              e.description ? (l(), f("span", ho, N(e.description), 1)) : S("", !0),
              n("span", yo, [
                e.document_count ? (l(), f("span", ko, [
                  y(r(z), {
                    icon: "tabler:file-text",
                    "aria-hidden": "true"
                  }),
                  ee(" " + N(e.document_count) + " " + N(e.document_count === 1 ? "page" : "pages"), 1)
                ])) : S("", !0),
                r(Ze)(e.id, a.edges) ? (l(), f("span", xo, [
                  y(r(z), {
                    icon: "tabler:topology-star-3",
                    "aria-hidden": "true"
                  }),
                  ee(" " + N(r(Ze)(e.id, a.edges)) + " " + N(r(Ze)(e.id, a.edges) === 1 ? "subtopic" : "subtopics"), 1)
                ])) : S("", !0),
                !e.document_count && !r(Ze)(e.id, a.edges) ? (l(), f("span", wo, "No pages yet")) : S("", !0)
              ])
            ], 12, fo))), 128))
          ])) : (l(), te(Xe, {
            key: 2,
            icon: "tabler:search-off",
            title: "No matching topics",
            hint: "Try a different filter or search across the full wiki.",
            tone: "muted"
          })),
          K.value.length ? (l(), f("footer", _o, [
            n("div", $o, [
              c[36] || (c[36] = n("span", { class: "wr-foot-h" }, "Related topics", -1)),
              n("div", Co, [
                (l(!0), f(se, null, be(K.value, (e) => (l(), f("button", {
                  key: e.concept.id,
                  type: "button",
                  class: "doc-topic-btn",
                  onClick: (d) => s("navigate", e.concept)
                }, [
                  y(r(Ke), { icon: "tabler:topology-star-3" }, {
                    default: oe(() => [
                      ee(N(e.concept.label || e.concept.id), 1)
                    ]),
                    _: 2
                  }, 1024)
                ], 8, Io))), 128))
              ])
            ])
          ])) : S("", !0)
        ])
      ], 64)) : (l(), f(se, { key: 5 }, [
        n("div", Mo, [
          n("button", {
            type: "button",
            class: "doc-phone-folder",
            onClick: c[17] || (c[17] = (e) => s("open-topics"))
          }, [
            y(r(z), {
              icon: a.concept.is_root ? "tabler:home" : "tabler:topology-star-3",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            n("span", So, N(k.value), 1),
            c[37] || (c[37] = n("span", {
              class: "doc-tools-caret",
              "aria-hidden": "true"
            }, null, -1))
          ]),
          n("h2", Ro, N(k.value), 1),
          c[40] || (c[40] = n("span", { class: "doc-grow" }, null, -1)),
          a.canWrite ? (l(), f("span", To, [
            y(r(Ee), {
              variant: "ghost",
              icon: "tabler:upload",
              small: "",
              onClick: c[18] || (c[18] = (e) => s("upload"))
            }, {
              default: oe(() => [...c[38] || (c[38] = [
                ee("Upload", -1)
              ])]),
              _: 1
            })
          ])) : S("", !0),
          a.canWrite ? (l(), te(r(Ee), {
            key: 1,
            icon: "tabler:plus",
            small: "",
            loading: a.creatingPage,
            disabled: a.creatingPage,
            onClick: c[19] || (c[19] = (e) => s("new-page"))
          }, {
            default: oe(() => [...c[39] || (c[39] = [
              ee("New page", -1)
            ])]),
            _: 1
          }, 8, ["loading", "disabled"])) : S("", !0),
          a.editable ? (l(), te(r(Ce), {
            key: 2,
            ref_key: "structBtnRef",
            ref: ne,
            icon: "tabler:dots",
            label: "Topic options",
            size: "sm",
            onClick: Q
          }, null, 512)) : S("", !0)
        ]),
        n("div", Oo, [
          y(Xe, {
            icon: "tabler:file-plus",
            title: "No pages in this topic yet",
            hint: a.canWrite ? "Start writing a new page right here, or upload existing files to populate this topic." : "Pages attached to this topic will appear here.",
            cta: a.canWrite ? "New page" : void 0,
            "cta-icon": "tabler:plus",
            tone: "muted",
            onCta: c[20] || (c[20] = (e) => s("new-page"))
          }, null, 8, ["hint", "cta"])
        ])
      ], 64)),
      y(ut, {
        open: le.value.open,
        x: le.value.x,
        y: le.value.y,
        items: M.value,
        onPick: L,
        onClose: c[21] || (c[21] = (e) => le.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"])
    ])) : S("", !0);
  }
}), Do = { class: "wk-tax-h" }, No = ["value"], Bo = {
  key: 2,
  class: "wk-tax-del"
}, Lo = { class: "wk-tax-counts" }, Po = ["value"], Fo = {
  key: 3,
  class: "wk-tax-err"
}, Ao = { class: "wk-tax-foot" }, Ot = /* @__PURE__ */ _e({
  __name: "TaxonomyForm",
  props: {
    kbId: {},
    mode: {},
    target: {},
    concepts: {},
    edges: {}
  },
  emits: ["saved", "close"],
  setup(a, { emit: p }) {
    const t = a, o = p, s = R(""), u = R(""), O = R(""), w = R(""), E = R(!1), P = R(""), U = C(() => {
      const h = /* @__PURE__ */ new Map();
      for (const _ of t.concepts) h.set(_.id, _);
      return h;
    }), B = C(() => {
      const h = /* @__PURE__ */ new Map();
      for (const _ of t.edges)
        (_.edge_type === "subtopic_of" || _.edge_type === "categorized_as") && U.value.has(_.from_node_id) && U.value.has(_.to_node_id) && h.set(_.from_node_id, _.to_node_id);
      return h;
    }), Y = C(() => ({ add: "Add child concept", rename: "Rename", move: "Move to", delete: "Delete" })[t.mode] || ""), K = C(() => t.concepts.filter((h) => h.node_type !== "document"));
    function Z(h, _) {
      let I = h;
      const V = /* @__PURE__ */ new Set();
      for (; I && !V.has(I); ) {
        if (I === _) return !0;
        V.add(I), I = B.value.get(I);
      }
      return !1;
    }
    const j = C(() => {
      const h = t.target;
      return h ? K.value.filter((_) => _.id !== h.id && !Z(_.id, h.id)) : K.value;
    }), D = C(() => {
      const h = t.target;
      if (!h) return { childCount: 0, documentCount: 0, empty: !0 };
      let _ = 0, I = 0;
      for (const V of t.edges)
        V.to_node_id === h.id && (V.edge_type === "subtopic_of" && (_ += 1), V.edge_type === "categorized_as" && (I += 1));
      return { childCount: _, documentCount: I, empty: _ === 0 && I === 0 };
    }), X = C(() => {
      const h = t.target;
      return E.value ? !1 : t.mode === "add" ? s.value.trim() !== "" : !h || h.is_root && (t.mode === "move" || t.mode === "delete") ? !1 : t.mode === "rename" ? s.value.trim() !== "" : t.mode === "move" ? O.value !== "" && O.value !== h.id : t.mode === "delete" ? D.value.empty || w.value !== "" : !1;
    });
    he(() => [t.mode, t.target], () => {
      const h = t.target;
      s.value = t.mode === "rename" && h?.label || "", u.value = t.mode === "rename" && h?.description || "", O.value = h && B.value.get(h.id) || "", w.value = "", P.value = "";
    }, { immediate: !0 });
    async function k() {
      const h = t.target, _ = t.kbId;
      if (!(!_ || !X.value)) {
        E.value = !0, P.value = "";
        try {
          let I = h?.id || "";
          if (t.mode === "add") {
            const { data: V } = await Ie.post(`/api/v1/kb10/${_}/concepts`, {
              label: s.value.trim(),
              description: u.value.trim(),
              parent_id: h?.id
            });
            if (!V?.success) throw new Error(V?.error || "create failed");
            I = V.node_id || I;
          } else if (t.mode === "rename" && h) {
            const { data: V } = await Ie.patch(`/api/v1/kb10/${_}/concepts/${encodeURIComponent(h.id)}`, {
              label: s.value.trim(),
              description: u.value.trim()
            });
            if (!V?.success) throw new Error(V?.error || "update failed");
            I = h.id;
          } else if (t.mode === "move" && h) {
            const { data: V } = await Ie.put(`/api/v1/kb10/${_}/concepts/${encodeURIComponent(h.id)}/parent`, {
              parent_id: O.value
            });
            if (!V?.success) throw new Error(V?.error || "move failed");
            I = h.id;
          } else if (t.mode === "delete" && h) {
            const V = w.value ? { reassign_to_concept_id: w.value } : {}, { data: ae } = await Ie.delete(`/api/v1/kb10/${_}/concepts/${encodeURIComponent(h.id)}`, { data: V });
            if (!ae?.success) throw new Error(ae?.error || "delete failed");
            I = w.value || B.value.get(h.id) || "";
          }
          o("saved", I);
        } catch (I) {
          P.value = I?.response?.data?.error || I?.message || "taxonomy update failed", Ne.handleError(I?.response?.status === 401 ? "auth-expired" : "other", I);
        } finally {
          E.value = !1;
        }
      }
    }
    return (h, _) => (l(), f("form", {
      class: "wk-tax",
      onSubmit: Me(k, ["prevent"])
    }, [
      n("div", Do, [
        n("span", null, N(Y.value), 1),
        y(r(Ce), {
          icon: "tabler:x",
          label: "Close",
          size: "sm",
          onClick: _[0] || (_[0] = (I) => o("close"))
        })
      ]),
      a.mode === "add" || a.mode === "rename" ? (l(), f(se, { key: 0 }, [
        Le(n("input", {
          "onUpdate:modelValue": _[1] || (_[1] = (I) => s.value = I),
          class: "wk-tax-input",
          placeholder: "Label",
          maxlength: "120",
          autocomplete: "off"
        }, null, 512), [
          [Je, s.value]
        ]),
        Le(n("textarea", {
          "onUpdate:modelValue": _[2] || (_[2] = (I) => u.value = I),
          class: "wk-tax-textarea",
          rows: "2",
          placeholder: "Description (optional)"
        }, null, 512), [
          [Je, u.value]
        ])
      ], 64)) : S("", !0),
      a.mode === "move" ? Le((l(), f("select", {
        key: 1,
        "onUpdate:modelValue": _[3] || (_[3] = (I) => O.value = I),
        class: "wk-tax-input"
      }, [
        _[6] || (_[6] = n("option", {
          value: "",
          disabled: ""
        }, "Select a parent", -1)),
        (l(!0), f(se, null, be(j.value, (I) => (l(), f("option", {
          key: I.id,
          value: I.id
        }, N(I.label || I.id), 9, No))), 128))
      ], 512)), [
        [pt, O.value]
      ]) : S("", !0),
      a.mode === "delete" ? (l(), f("div", Bo, [
        n("div", Lo, [
          n("span", null, [
            y(r(z), {
              icon: "tabler:list-tree",
              "aria-hidden": "true"
            }),
            ee(N(D.value.childCount) + " subtopics", 1)
          ]),
          n("span", null, [
            y(r(z), {
              icon: "tabler:file-text",
              "aria-hidden": "true"
            }),
            ee(N(D.value.documentCount) + " pages", 1)
          ])
        ]),
        D.value.empty ? S("", !0) : Le((l(), f("select", {
          key: 0,
          "onUpdate:modelValue": _[4] || (_[4] = (I) => w.value = I),
          class: "wk-tax-input"
        }, [
          _[7] || (_[7] = n("option", {
            value: "",
            disabled: ""
          }, "Reassign contents to…", -1)),
          (l(!0), f(se, null, be(j.value, (I) => (l(), f("option", {
            key: I.id,
            value: I.id
          }, N(I.label || I.id), 9, Po))), 128))
        ], 512)), [
          [pt, w.value]
        ])
      ])) : S("", !0),
      P.value ? (l(), f("div", Fo, [
        y(r(z), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        n("span", null, N(P.value), 1)
      ])) : S("", !0),
      n("div", Ao, [
        y(r(Ee), {
          variant: "ghost",
          small: "",
          disabled: E.value,
          onClick: _[5] || (_[5] = (I) => o("close"))
        }, {
          default: oe(() => [..._[8] || (_[8] = [
            ee("Cancel", -1)
          ])]),
          _: 1
        }, 8, ["disabled"]),
        y(r(Ee), {
          type: "submit",
          small: "",
          variant: a.mode === "delete" ? "danger" : "primary",
          loading: E.value,
          disabled: !X.value
        }, {
          default: oe(() => [
            ee(N(a.mode === "delete" ? "Delete" : "Save"), 1)
          ]),
          _: 1
        }, 8, ["variant", "loading", "disabled"])
      ])
    ], 32));
  }
}), Uo = { class: "wn" }, zo = {
  key: 0,
  class: "wn-folder"
}, Wo = ["title"], Vo = {
  key: 1,
  class: "wn-list",
  role: "listbox",
  "aria-label": "Search results"
}, Ho = ["tabindex", "onFocus", "onKeydown", "aria-selected", "onClick", "onContextmenu"], Ko = { class: "wn-item-text" }, Xo = { class: "wn-label" }, Yo = {
  key: 0,
  class: "wn-path"
}, Go = {
  key: 0,
  class: "wn-path-sep"
}, jo = ["onClick"], Zo = {
  key: 0,
  class: "wn-empty"
}, Qo = {
  key: 2,
  class: "wn-list",
  role: "listbox",
  "aria-label": "Folder contents"
}, Jo = ["tabindex", "onFocus", "onKeydown", "aria-selected", "onClick", "onContextmenu"], qo = { class: "wn-label" }, el = {
  key: 0,
  class: "wn-count"
}, tl = ["onClick"], nl = {
  key: 0,
  class: "wn-empty"
}, ol = /* @__PURE__ */ _e({
  __name: "WikiNav",
  props: {
    crumbs: {},
    entries: {},
    selectedId: {},
    query: {},
    results: {}
  },
  emits: ["open", "enter", "up", "context"],
  setup(a, { emit: p }) {
    const t = a, o = p;
    function s(D, X) {
      const k = D.currentTarget.getBoundingClientRect();
      o("context", { concept: X, x: k.right, y: k.bottom });
    }
    function u(D, X) {
      o("context", { concept: X, x: D.clientX, y: D.clientY });
    }
    const O = C(() => t.query.trim().length > 0), w = C(() => t.crumbs.length > 1), E = C(() => t.crumbs[t.crumbs.length - 1] || null);
    function P(D) {
      return D.label || (D.node_type === "document" ? "Untitled page" : D.id);
    }
    function U(D) {
      D.isFolder ? o("enter", D.concept) : o("open", D.concept);
    }
    function B(D) {
      D.isFolder ? o("enter", D.concept) : o("open", D.concept);
    }
    const Y = R(""), K = C(() => O.value ? t.results : t.entries);
    function Z(D) {
      const X = K.value;
      return (X.find((h) => h.concept.id === Y.value) || X.find((h) => h.concept.id === t.selectedId) || X[0])?.concept.id === D ? 0 : -1;
    }
    function j(D, X) {
      if (D.target !== D.currentTarget) return;
      if (D.key === "Enter" || D.key === " ") {
        D.preventDefault(), X.isFolder ? o("enter", X.concept) : o("open", X.concept);
        return;
      }
      const k = D.currentTarget, h = Array.from(k.parentElement.querySelectorAll('[role="option"]')), _ = h.indexOf(k);
      let I;
      switch (D.key) {
        case "ArrowDown":
          I = Math.min(_ + 1, h.length - 1);
          break;
        case "ArrowUp":
          I = Math.max(_ - 1, 0);
          break;
        case "Home":
          I = 0;
          break;
        case "End":
          I = h.length - 1;
          break;
        default:
          return;
      }
      D.preventDefault(), h[I]?.focus();
    }
    return (D, X) => (l(), f("div", Uo, [
      !O.value && E.value ? (l(), f("div", zo, [
        w.value ? (l(), f("button", {
          key: 0,
          class: "wn-up",
          "aria-label": "Up one level",
          onClick: X[0] || (X[0] = (k) => o("up"))
        }, [
          y(r(z), {
            icon: "tabler:corner-left-up",
            "aria-hidden": "true"
          })
        ])) : S("", !0),
        n("span", {
          class: "wn-folder-name",
          title: P(E.value)
        }, N(P(E.value)), 9, Wo)
      ])) : S("", !0),
      O.value ? (l(), f("ul", Vo, [
        (l(!0), f(se, null, be(a.results, (k) => (l(), f("li", {
          key: k.concept.id,
          class: we(["wn-item", { active: k.concept.id === a.selectedId, folder: k.isFolder }]),
          role: "option",
          tabindex: Z(k.concept.id),
          onFocus: (h) => Y.value = k.concept.id,
          onKeydown: (h) => j(h, k),
          "aria-selected": k.concept.id === a.selectedId,
          onClick: (h) => B(k),
          onContextmenu: Me((h) => u(h, k.concept), ["prevent"])
        }, [
          n("span", {
            class: "wn-ico",
            style: Se({ color: r(Pe)(k.concept).fill })
          }, [
            y(r(z), {
              icon: k.isFolder ? r(ct)(k.concept) : r(gt)(k.concept),
              "aria-hidden": "true"
            }, null, 8, ["icon"])
          ], 4),
          n("span", Ko, [
            n("span", Xo, N(P(k.concept)), 1),
            k.path.length ? (l(), f("span", Yo, [
              (l(!0), f(se, null, be(k.path, (h, _) => (l(), f(se, {
                key: h.id
              }, [
                _ ? (l(), f("span", Go, "/")) : S("", !0),
                ee(N(h.label || h.id), 1)
              ], 64))), 128))
            ])) : S("", !0)
          ]),
          n("button", {
            class: "wn-kebab",
            "aria-label": "Concept actions",
            onClick: Me((h) => s(h, k.concept), ["stop"])
          }, [
            y(r(z), {
              icon: "tabler:dots-vertical",
              "aria-hidden": "true"
            })
          ], 8, jo),
          k.isFolder ? (l(), te(r(z), {
            key: 0,
            class: "wn-go",
            icon: "tabler:chevron-right",
            "aria-hidden": "true"
          })) : S("", !0)
        ], 42, Ho))), 128)),
        a.results.length ? S("", !0) : (l(), f("li", Zo, "No matches."))
      ])) : (l(), f("ul", Qo, [
        (l(!0), f(se, null, be(a.entries, (k) => (l(), f("li", {
          key: k.concept.id,
          class: we(["wn-item", { active: k.concept.id === a.selectedId, folder: k.isFolder }]),
          role: "option",
          tabindex: Z(k.concept.id),
          onFocus: (h) => Y.value = k.concept.id,
          onKeydown: (h) => j(h, k),
          "aria-selected": k.concept.id === a.selectedId,
          onClick: (h) => U(k),
          onContextmenu: Me((h) => u(h, k.concept), ["prevent"])
        }, [
          n("span", {
            class: "wn-ico",
            style: Se({ color: r(Pe)(k.concept).fill })
          }, [
            y(r(z), {
              icon: k.isFolder ? r(ct)(k.concept) : r(gt)(k.concept),
              "aria-hidden": "true"
            }, null, 8, ["icon"])
          ], 4),
          n("span", qo, N(P(k.concept)), 1),
          k.isFolder ? (l(), f("span", el, N(k.childCount), 1)) : S("", !0),
          n("button", {
            class: "wn-kebab",
            "aria-label": "Concept actions",
            onClick: Me((h) => s(h, k.concept), ["stop"])
          }, [
            y(r(z), {
              icon: "tabler:dots-vertical",
              "aria-hidden": "true"
            })
          ], 8, tl),
          k.isFolder ? (l(), te(r(z), {
            key: 1,
            class: "wn-go",
            icon: "tabler:chevron-right",
            "aria-hidden": "true"
          })) : S("", !0)
        ], 42, Jo))), 128)),
        a.entries.length ? S("", !0) : (l(), f("li", nl, "This level is empty."))
      ]))
    ]));
  }
}), ll = {
  key: 0,
  class: "wn-filter"
}, al = {
  class: "kx-rail-body",
  "aria-label": "Contents"
}, sl = {
  key: 0,
  class: "kx-rail-nav wn-wiki-nav",
  role: "tree",
  "aria-label": "Wiki topics"
}, il = ["aria-selected", "aria-expanded", "onContextmenu"], cl = ["aria-current", "onClick"], rl = { class: "kx-cut" }, dl = {
  key: 0,
  class: "kx-rail-count"
}, ul = ["aria-label", "onClick"], vl = ["aria-label", "onClick"], rt = /* @__PURE__ */ _e({
  __name: "ConceptNavRail",
  props: {
    concepts: {},
    edges: {},
    selectedId: {},
    variant: { default: "graph" },
    showFilter: { type: Boolean, default: !1 }
  },
  emits: ["select", "context"],
  setup(a, { emit: p }) {
    const t = a, o = p, s = C(() => Mt(t.concepts, t.edges)), u = C(() => Xt(s.value)), O = R(""), w = R(""), E = C(() => u.value.byId.get(O.value)), P = C(() => O.value ? mt(O.value, u.value.byId, u.value.parentOf) : []), U = C(() => Yt(E.value)), B = C(() => Gt(w.value, u.value.byId, u.value.parentOf));
    function Y(M) {
      const H = u.value.byId.get(M);
      if (H && H.children.length) return M;
      const L = u.value.parentOf.get(M);
      return L || s.value[0]?.concept.id || M;
    }
    function K() {
      return s.value[0]?.concept.id || "";
    }
    function Z(M) {
      const H = M ? Y(M) : O.value || K();
      H && H !== O.value && (O.value = H);
    }
    function j(M) {
      O.value = M.id, w.value = "", o("select", M.id);
    }
    function D(M) {
      o("select", M.id);
    }
    function X() {
      const M = u.value.parentOf.get(O.value);
      M && (O.value = M, o("select", M));
    }
    const k = C(() => s.value.find((H) => H.concept.is_root) || s.value[0] || null), h = C(() => {
      if (k.value && s.value.length === 1) return _(k.value.children);
      if (k.value && k.value.concept.is_root) {
        const M = s.value.filter((H) => H.concept.id !== k.value.concept.id);
        return _([...k.value.children, ...M]);
      }
      return _(s.value);
    });
    function _(M) {
      return M.slice().sort((H, L) => {
        const ne = H.concept.node_type === "document", Q = L.concept.node_type === "document";
        return ne !== Q ? ne ? 1 : -1 : (H.concept.label || H.concept.id).localeCompare(L.concept.label || L.concept.id);
      });
    }
    const I = R({});
    function V(M) {
      return _(M.children.filter((H) => H.concept.node_type !== "document"));
    }
    const ae = C(() => {
      const M = [];
      k.value && M.push({
        concept: k.value.concept,
        depth: 0,
        hasSubtopics: !1,
        isExpanded: !1,
        childCount: 0,
        isOverview: !0
      });
      const H = (L, ne) => {
        for (const Q of L) {
          const F = V(Q), x = !!I.value[Q.concept.id], A = Q.concept.document_count || Q.children.filter((g) => g.concept.node_type === "document").length;
          M.push({
            concept: Q.concept,
            depth: Math.min(ne, 3),
            hasSubtopics: F.length > 0,
            isExpanded: x,
            childCount: A
          }), F.length > 0 && x && H(F, ne + 1);
        }
      };
      return H(h.value, 0), M;
    });
    function ve(M) {
      I.value = { ...I.value, [M]: !I.value[M] };
    }
    function ce(M) {
      return M.isOverview ? "tabler:home" : M.concept.node_type === "document" ? "tabler:file-text" : "tabler:topology-star-3";
    }
    function de(M) {
      return M.isOverview ? "Overview" : M.concept.label || (M.concept.node_type === "document" ? "Untitled page" : M.concept.id);
    }
    function G(M) {
      return !!(M.concept.id === t.selectedId || t.selectedId && u.value.byId.get(t.selectedId)?.concept.node_type === "document" && u.value.parentOf.get(t.selectedId) === M.concept.id);
    }
    function fe(M, H) {
      const L = M.currentTarget.getBoundingClientRect();
      o("context", { concept: H, x: L.right, y: L.bottom + 4 });
    }
    function le(M, H) {
      o("context", { concept: H, x: M.clientX, y: M.clientY });
    }
    return he(() => t.selectedId, (M) => {
      if (Z(M), !M || t.variant !== "wiki") return;
      const H = mt(M, u.value.byId, u.value.parentOf), L = { ...I.value };
      let ne = !1;
      for (const Q of H.slice(0, -1))
        !Q.is_root && !L[Q.id] && (L[Q.id] = !0, ne = !0);
      ne && (I.value = L);
    }, { immediate: !0 }), he([() => u.value, O], () => {
      if (O.value && u.value.byId.has(O.value)) return;
      const M = t.selectedId ? Y(t.selectedId) : K();
      M && (O.value = M);
    }, { immediate: !0 }), (M, H) => (l(), f("div", {
      class: we(["cn", { "cn-wiki": a.variant === "wiki" }])
    }, [
      a.variant === "graph" || a.showFilter || w.value ? (l(), f("div", ll, [
        y(r(z), {
          class: "wn-filter-ic",
          icon: "tabler:filter-search",
          "aria-hidden": "true"
        }),
        Le(n("input", {
          "onUpdate:modelValue": H[0] || (H[0] = (L) => w.value = L),
          class: "wn-filter-input",
          type: "text",
          placeholder: "Filter topics & pages…",
          "aria-label": "Filter the contents"
        }, null, 512), [
          [Je, w.value]
        ]),
        w.value ? (l(), f("button", {
          key: 0,
          type: "button",
          class: "wn-filter-x",
          "aria-label": "Clear filter",
          onClick: H[1] || (H[1] = (L) => w.value = "")
        }, [
          y(r(z), {
            icon: "tabler:x",
            "aria-hidden": "true"
          })
        ])) : S("", !0)
      ])) : S("", !0),
      n("nav", al, [
        a.variant === "wiki" && !w.value.trim() ? (l(), f("div", sl, [
          (l(!0), f(se, null, be(ae.value, (L) => (l(), f("div", {
            key: L.concept.id,
            class: we(["wn-wiki-row", { active: G(L), nested: L.depth > 0, "has-sub": L.hasSubtopics }]),
            style: Se(L.depth > 0 ? { paddingLeft: `${L.depth * 14}px` } : void 0),
            role: "treeitem",
            "aria-selected": G(L),
            "aria-expanded": L.hasSubtopics ? L.isExpanded : void 0,
            onContextmenu: Me((ne) => !L.isOverview && le(ne, L.concept), ["prevent"])
          }, [
            n("button", {
              type: "button",
              class: we(["kx-rail-item wn-wiki-item", { on: G(L), "has-sub": L.hasSubtopics }]),
              "aria-current": G(L) ? "page" : void 0,
              onClick: (ne) => o("select", L.concept.id)
            }, [
              y(r(z), {
                icon: ce(L),
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              n("span", rl, N(de(L)), 1),
              !L.isOverview && L.childCount > 1 ? (l(), f("span", dl, N(L.childCount), 1)) : S("", !0)
            ], 10, cl),
            L.hasSubtopics ? (l(), f("button", {
              key: 0,
              type: "button",
              class: "wn-wiki-chev",
              "aria-label": L.isExpanded ? "Collapse subtopics" : "Expand subtopics",
              onClick: Me((ne) => ve(L.concept.id), ["stop"])
            }, [
              y(r(z), {
                icon: L.isExpanded ? "tabler:chevron-down" : "tabler:chevron-right",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, ul)) : S("", !0),
            L.isOverview ? S("", !0) : (l(), f("button", {
              key: 1,
              type: "button",
              class: "wn-kebab",
              "aria-label": `Actions for ${de(L)}`,
              onClick: Me((ne) => fe(ne, L.concept), ["stop"])
            }, [
              y(r(z), {
                icon: "tabler:dots-vertical",
                "aria-hidden": "true"
              })
            ], 8, vl))
          ], 46, il))), 128))
        ])) : (l(), te(ol, {
          key: 1,
          crumbs: P.value,
          entries: U.value,
          "selected-id": a.selectedId,
          query: w.value,
          results: B.value,
          onOpen: D,
          onEnter: j,
          onUp: X,
          onContext: H[2] || (H[2] = (L) => o("context", L))
        }, null, 8, ["crumbs", "entries", "selected-id", "query", "results"]))
      ])
    ], 2));
  }
}), Et = "kb10:wiki:navWidth", pl = 220, fl = 560;
function Dt(a) {
  return Math.max(pl, Math.min(fl, a));
}
function gl() {
  const a = Number(localStorage.getItem(Et));
  return Number.isFinite(a) && a > 0 ? Dt(a) : 300;
}
function Nt() {
  const a = R(gl()), p = R(null), t = R(!1);
  function o(O) {
    const w = p.value;
    if (!w) return;
    const E = w.getBoundingClientRect();
    a.value = Dt(O.clientX - E.left);
  }
  function s() {
    t.value = !1, window.removeEventListener("pointermove", o), window.removeEventListener("pointerup", s), localStorage.setItem(Et, String(Math.round(a.value)));
  }
  function u(O) {
    O.preventDefault(), t.value = !0, window.addEventListener("pointermove", o), window.addEventListener("pointerup", s);
  }
  return dt(s), { navWidth: a, railRef: p, navDragging: t, onStart: u };
}
const ml = {
  key: 0,
  class: "kx-main-scroll"
}, bl = /* @__PURE__ */ _e({
  __name: "WikiView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    loading: { type: Boolean }
  },
  emits: ["select", "changed", "reload"],
  setup(a, { emit: p }) {
    const t = Ct(() => import("./TiptapDocWorkspace-4p2mn-6E.js")), o = a, s = p, { navWidth: u, railRef: O, navDragging: w, onStart: E } = Nt(), { canWrite: P } = jt(() => o.kbId), U = C(() => {
      const e = /* @__PURE__ */ new Map();
      for (const d of o.concepts) e.set(d.id, d);
      return e;
    }), B = C(() => o.selectedId && U.value.get(o.selectedId) || null), Y = C(() => !!B.value && B.value.node_type !== "document" && !B.value.is_root), K = C(() => {
      const e = /* @__PURE__ */ new Map();
      for (const d of o.edges)
        (d.edge_type === "subtopic_of" || d.edge_type === "categorized_as") && U.value.has(d.from_node_id) && U.value.has(d.to_node_id) && e.set(d.from_node_id, d.to_node_id);
      return e;
    }), Z = C(() => {
      const e = [];
      let d = o.selectedId;
      const W = /* @__PURE__ */ new Set();
      for (; d && !W.has(d); ) {
        W.add(d);
        const Oe = U.value.get(d);
        if (!Oe) break;
        e.unshift(Oe), d = K.value.get(d);
      }
      return e.slice(0, -1).filter((Oe) => !Oe.is_root);
    }), j = C(() => {
      const e = B.value;
      if (!e) return "";
      if (e.node_type !== "document" && !e.is_root) return e.id;
      if (e.node_type === "document") {
        const d = K.value.get(e.id), W = d ? U.value.get(d) : null;
        if (W && !W.is_root) return W.id;
      }
      return "";
    }), D = R(!1), X = R(null), k = R(""), h = C(() => {
      if (!k.value) return [];
      const e = U.value.get(k.value);
      return e && !e.is_root ? [{ id: e.id, label: e.label || e.id }] : [];
    });
    async function _() {
      if (!(!o.kbId || !P.value || D.value)) {
        D.value = !0, Q.value = !1, F.value = !1;
        try {
          const e = j.value, { data: d } = await Ie.post(`/api/v1/kb10/${encodeURIComponent(o.kbId)}/documents`, {
            title: "Untitled page",
            content: `# Untitled page

`,
            concept_id: e || void 0
          });
          d?.success && d.document && (k.value = d.document.concept_id || e || "", X.value = {
            id: d.document.id,
            node_type: "document",
            content_type: d.document.content_type || "text/markdown",
            content: d.document.content || "",
            metadata: d.document.metadata || { title: d.document.title || "Untitled page" },
            external_id: d.document.external_id
          }, s("changed"));
        } catch (e) {
          try {
            Ne?.toast?.(e?.response?.data?.error || e?.message || "Could not create page");
          } catch {
          }
        } finally {
          D.value = !1;
        }
      }
    }
    function I() {
      const e = k.value;
      X.value = null, k.value = "", e && U.value.has(e) && s("select", e), s("changed");
    }
    he(() => o.selectedId, () => {
      X.value && (X.value = null, k.value = "");
    });
    const V = R(null), ae = R(!1);
    async function ve() {
      const e = V.value;
      if (!(!e || !o.kbId || ae.value)) {
        ae.value = !0;
        try {
          await Ie.delete(`/api/v1/knowledge/${encodeURIComponent(o.kbId)}/content`, {
            data: Jt(e)
          }), X.value?.id === e.id && (X.value = null), V.value = null, s("changed");
        } catch (d) {
          try {
            Ne?.toast?.(d?.response?.data?.error || d?.message || "Could not delete page");
          } catch {
          }
        } finally {
          ae.value = !1;
        }
      }
    }
    const ce = R({
      open: !1,
      x: 0,
      y: 0,
      concept: null
    }), de = C(() => {
      const e = ce.value.concept;
      if (!e) return [];
      if (e.node_type === "document") return [{ id: "open", label: "Open", icon: "tabler:arrow-right" }];
      const d = [{ id: "open", label: "Open", icon: "tabler:arrow-right" }];
      return P.value && d.push(
        { id: "sep", divider: !0 },
        { id: "add", label: "Add subtopic", icon: "tabler:plus" },
        { id: "rename", label: "Rename", icon: "tabler:pencil" },
        { id: "move", label: "Move to…", icon: "tabler:arrow-up-right", disabled: !!e.is_root },
        { id: "delete", label: "Delete topic", icon: "tabler:trash", danger: !0, disabled: !!e.is_root }
      ), d;
    });
    function G(e) {
      ce.value = { open: !0, x: e.x, y: e.y, concept: e.concept };
    }
    function fe(e) {
      B.value && (ce.value = { open: !0, x: e.x, y: e.y, concept: B.value });
    }
    const le = R(""), M = R(null), H = C(() => ({ add: "Add subtopic", rename: "Rename topic", move: "Move topic", delete: "Delete topic" })[le.value] || "");
    function L(e) {
      const d = ce.value.concept;
      if (d) {
        if (e === "open") {
          A(d.id);
          return;
        }
        M.value = d, le.value = e;
      }
    }
    function ne(e) {
      le.value = "", e && s("select", e), s("changed");
    }
    const Q = R(!1), F = R(!1), x = R("");
    function A(e) {
      Q.value = !1, F.value = !1, X.value = null, k.value = "", s("select", e);
    }
    function g(e) {
      const d = U.value.get(e.id) || (e.parent_id ? U.value.get(e.parent_id) : null);
      d && A(d.id), Q.value = !1;
    }
    function c(e) {
      e && (x.value = ""), s("changed");
    }
    return (e, d) => (l(), f("div", {
      ref_key: "railRef",
      ref: O,
      class: we(["wk", { "wk-dragging": r(w) }]),
      style: Se({ "--kx-rail-width": r(u) + "px" })
    }, [
      a.concepts.length || X.value ? (l(), te(r(St), { key: 0 }, {
        rail: oe(() => [
          y(r(Zt), { title: "Topics" }, {
            actions: oe(() => [
              y(r(Ce), {
                icon: "tabler:search",
                label: "Search wiki",
                size: "sm",
                active: Q.value,
                onClick: d[0] || (d[0] = (W) => Q.value = !Q.value)
              }, null, 8, ["active"]),
              y(r(Ce), {
                icon: "tabler:refresh",
                label: "Refresh",
                size: "sm",
                disabled: a.loading,
                spin: a.loading,
                onClick: d[1] || (d[1] = (W) => s("reload"))
              }, null, 8, ["disabled", "spin"]),
              r(P) ? (l(), te(r(Ce), {
                key: 0,
                icon: "tabler:plus",
                label: "New page",
                size: "sm",
                disabled: D.value,
                onClick: _
              }, null, 8, ["disabled"])) : S("", !0)
            ]),
            _: 1
          }),
          y(rt, {
            variant: "wiki",
            concepts: a.concepts,
            edges: a.edges,
            "selected-id": a.selectedId,
            onSelect: A,
            onContext: G
          }, null, 8, ["concepts", "edges", "selected-id"]),
          n("div", {
            class: "wn-resizer",
            role: "separator",
            "aria-orientation": "vertical",
            "aria-label": "Resize navigation",
            onPointerdown: d[2] || (d[2] = //@ts-ignore
            (...W) => r(E) && r(E)(...W))
          }, [...d[18] || (d[18] = [
            n("span", { class: "wn-resizer-grip" }, null, -1)
          ])], 32)
        ]),
        default: oe(() => [
          Q.value ? (l(), f("div", ml, [
            y(r(Rt), {
              "kb-id": a.kbId,
              layout: "panel",
              ask: "",
              placeholder: "Search this wiki…",
              onOpen: g,
              onClose: d[3] || (d[3] = (W) => Q.value = !1)
            }, null, 8, ["kb-id"])
          ])) : X.value ? (l(), te(r(t), {
            key: X.value.id,
            "kb-id": a.kbId,
            node: X.value,
            "can-write": r(P),
            "library-org": !1,
            "show-back": !0,
            "back-label": "Back to wiki",
            topics: h.value,
            onBack: I,
            onSelectTopic: A,
            onUpdated: d[4] || (d[4] = (W) => s("changed")),
            onDeletePermanent: d[5] || (d[5] = (W) => V.value = W)
          }, null, 8, ["kb-id", "node", "can-write", "topics"])) : (l(), te(Eo, {
            key: 2,
            "kb-id": a.kbId,
            concept: B.value,
            edges: a.edges,
            "concepts-by-id": U.value,
            "can-write": r(P),
            crumbs: Z.value,
            editable: Y.value,
            "creating-page": D.value,
            onNavigate: d[6] || (d[6] = (W) => A(W.id)),
            onUpdated: d[7] || (d[7] = (W) => s("changed")),
            onNewPage: _,
            onUpload: d[8] || (d[8] = (W) => x.value = "add"),
            onOpenSearch: d[9] || (d[9] = (W) => Q.value = !0),
            onOpenTopics: d[10] || (d[10] = (W) => F.value = !0),
            onOpenStructure: fe,
            onDeletePage: d[11] || (d[11] = (W) => V.value = W)
          }, null, 8, ["kb-id", "concept", "edges", "concepts-by-id", "can-write", "crumbs", "editable", "creating-page"]))
        ]),
        _: 1
      })) : (l(), te(Xe, {
        key: 1,
        icon: "tabler:book-2",
        title: "This wiki is empty",
        hint: "Create a new page or upload documents to start building this wiki — topics and cross-links appear here automatically.",
        cta: r(P) ? "New page" : void 0,
        "cta-icon": "tabler:plus",
        onCta: _
      }, null, 8, ["cta"])),
      y(r(ze), {
        open: x.value === "add",
        title: "Upload to wiki",
        icon: "tabler:upload",
        onClose: d[12] || (d[12] = (W) => x.value = "")
      }, {
        default: oe(() => [
          y(Tt, {
            "kb-id": a.kbId,
            noun: "page",
            onChanged: c
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      y(r(ze), {
        open: F.value,
        title: "Topics",
        icon: "tabler:topology-star-3",
        onClose: d[13] || (d[13] = (W) => F.value = !1)
      }, {
        default: oe(() => [
          y(rt, {
            variant: "wiki",
            concepts: a.concepts,
            edges: a.edges,
            "selected-id": a.selectedId,
            onSelect: A,
            onContext: G
          }, null, 8, ["concepts", "edges", "selected-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      y(r(ze), {
        open: !!le.value,
        title: H.value,
        icon: "tabler:sitemap",
        onClose: d[15] || (d[15] = (W) => le.value = "")
      }, {
        default: oe(() => [
          le.value ? (l(), te(Ot, {
            key: 0,
            "kb-id": a.kbId,
            mode: le.value,
            target: M.value,
            concepts: a.concepts,
            edges: a.edges,
            onSaved: ne,
            onClose: d[14] || (d[14] = (W) => le.value = "")
          }, null, 8, ["kb-id", "mode", "target", "concepts", "edges"])) : S("", !0)
        ]),
        _: 1
      }, 8, ["open", "title"]),
      y(ut, {
        open: ce.value.open,
        x: ce.value.x,
        y: ce.value.y,
        items: de.value,
        onPick: L,
        onClose: d[16] || (d[16] = (W) => ce.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"]),
      r(P) ? (l(), te(r(Qt), {
        key: 2,
        open: !!V.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete page",
        subtitle: V.value ? r(bt)(V.value) : "",
        "confirm-label": "Delete",
        busy: ae.value,
        onCancel: d[17] || (d[17] = (W) => V.value = null),
        onConfirm: ve
      }, {
        default: oe(() => [
          d[19] || (d[19] = ee(" Remove ", -1)),
          n("strong", null, N(V.value ? r(bt)(V.value) : ""), 1),
          d[20] || (d[20] = ee(" permanently from this wiki? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : S("", !0)
    ], 6));
  }
}), hl = 0.81, wt = 144;
class yl {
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
  constructor(p, t, o, s, u) {
    this.nodes = p, this.links = t, this.width = o, this.height = s, this.charge = u;
  }
  // One integration step. Returns true while still cooling.
  tick() {
    this.alpha += (this.alphaTarget - this.alpha) * this.alphaDecay;
    const p = this.alpha;
    return this.applyCharge(p), this.applyLinks(p), this.applyCenter(p), this.applyCollide(), this.integrate(), this.alpha >= this.alphaMin || this.alphaTarget > 0;
  }
  // ── Barnes-Hut many-body repulsion (O(n log n)) ──────────────────────────
  applyCharge(p) {
    const t = this.nodes, o = t.length;
    if (o < 2) return;
    let s = 1 / 0, u = 1 / 0, O = -1 / 0, w = -1 / 0;
    for (let B = 0; B < o; B++) {
      const Y = t[B];
      Y.x < s && (s = Y.x), Y.x > O && (O = Y.x), Y.y < u && (u = Y.y), Y.y > w && (w = Y.y);
    }
    const E = Math.max(O - s, w - u, 1) + 1, P = { x0: s, y0: u, x1: s + E, y1: u + E, mass: 0, cx: 0, cy: 0, node: null, kids: null };
    for (let B = 0; B < o; B++) this.insert(P, t[B]);
    this.computeMass(P);
    const U = this.charge * p;
    for (let B = 0; B < o; B++) this.repel(t[B], P, U);
  }
  // Insert p into the subtree rooted at q, subdividing leaves as needed.
  insert(p, t) {
    for (; p.kids; ) p = this.kid(p, t);
    if (p.node === null) {
      p.node = t;
      return;
    }
    if (p.node === t) return;
    p.node.x === t.x && p.node.y === t.y && (t.x += (Math.random() - 0.5) * 0.5, t.y += (Math.random() - 0.5) * 0.5);
    const o = p.node;
    p.node = null, p.kids = [null, null, null, null], this.insert(this.kid(p, o), o), this.insert(this.kid(p, t), t);
  }
  // Return the child quad of q containing point p, creating it on demand.
  kid(p, t) {
    const o = (p.x0 + p.x1) / 2, s = (p.y0 + p.y1) / 2, u = t.x >= o, O = t.y >= s, w = (O ? 2 : 0) + (u ? 1 : 0);
    let E = p.kids[w];
    return E || (E = {
      x0: u ? o : p.x0,
      x1: u ? p.x1 : o,
      y0: O ? s : p.y0,
      y1: O ? p.y1 : s,
      mass: 0,
      cx: 0,
      cy: 0,
      node: null,
      kids: null
    }, p.kids[w] = E), E;
  }
  computeMass(p) {
    if (!p.kids) {
      p.node && (p.mass = 1, p.cx = p.node.x, p.cy = p.node.y);
      return;
    }
    let t = 0, o = 0, s = 0;
    for (const u of p.kids)
      u && (this.computeMass(u), u.mass !== 0 && (t += u.mass, o += u.cx * u.mass, s += u.cy * u.mass));
    p.mass = t, t > 0 && (p.cx = o / t, p.cy = s / t);
  }
  repel(p, t, o) {
    if (t.mass === 0 || t.node === p) return;
    let s = t.cx - p.x, u = t.cy - p.y, O = s * s + u * u;
    O === 0 && (s = (Math.random() - 0.5) * 0.01, u = (Math.random() - 0.5) * 0.01, O = s * s + u * u);
    const w = t.x1 - t.x0;
    if (!t.kids || w * w / O < hl) {
      const E = O < wt ? wt : O, P = Math.sqrt(O), U = o * t.mass / E;
      p.vx -= s / P * U, p.vy -= u / P * U;
      return;
    }
    for (const E of t.kids) E && this.repel(p, E, o);
  }
  applyLinks(p) {
    for (const t of this.links) {
      const o = this.nodes[t.source], s = this.nodes[t.target];
      if (!o || !s) continue;
      const u = s.x - o.x, O = s.y - o.y, w = Math.sqrt(u * u + O * O) || 1e-6, E = (w - t.distance) / w * p * t.strength, P = u * E, U = O * E;
      o.vx += P * 0.5, o.vy += U * 0.5, s.vx -= P * 0.5, s.vy -= U * 0.5;
    }
  }
  applyCenter(p) {
    const t = this.width / 2, o = this.height / 2;
    for (const s of this.nodes)
      s.vx += (t - s.x) * this.centerStrength * p, s.vy += (o - s.y) * this.centerStrength * p;
  }
  // ── Collision via uniform spatial grid (O(n) average) ────────────────────
  applyCollide() {
    const p = this.nodes, t = p.length;
    if (t < 2) return;
    let o = 0;
    for (let w = 0; w < t; w++) p[w].radius > o && (o = p[w].radius);
    const s = o * 2 + 52, u = /* @__PURE__ */ new Map(), O = (w, E) => w * 73856093 ^ E * 19349663;
    for (let w = 0; w < t; w++) {
      const E = Math.floor(p[w].x / s), P = Math.floor(p[w].y / s), U = O(E, P), B = u.get(U);
      B ? B.push(w) : u.set(U, [w]);
    }
    for (let w = 0; w < t; w++) {
      const E = p[w], P = Math.floor(E.x / s), U = Math.floor(E.y / s);
      for (let B = -1; B <= 1; B++) for (let Y = -1; Y <= 1; Y++) {
        const K = u.get(O(P + B, U + Y));
        if (K)
          for (const Z of K) {
            if (Z <= w) continue;
            const j = p[Z], D = j.x - E.x, X = j.y - E.y, k = E.radius + j.radius + 44, h = D * D + X * X;
            if (h < k * k && h > 0) {
              const _ = Math.sqrt(h), I = (k - _) / _ * 0.5, V = D * I, ae = X * I;
              E.x -= V, E.y -= ae, j.x += V, j.y += ae;
            }
          }
      }
    }
  }
  integrate() {
    const p = this.width / 2, t = this.height / 2, o = Math.max(this.width, this.height) * 2 + 1500, s = this.maxVelocity * (1 + this.alpha * 8);
    for (const u of this.nodes)
      u.fx != null ? (u.x = u.fx, u.vx = 0) : (u.vx *= this.velocityDecay, u.vx > s ? u.vx = s : u.vx < -s && (u.vx = -s), u.x += u.vx), u.fy != null ? (u.y = u.fy, u.vy = 0) : (u.vy *= this.velocityDecay, u.vy > s ? u.vy = s : u.vy < -s && (u.vy = -s), u.y += u.vy), Number.isFinite(u.x) || (u.x = p, u.vx = 0), Number.isFinite(u.y) || (u.y = t, u.vy = 0), u.x = Math.max(p - o, Math.min(p + o, u.x)), u.y = Math.max(t - o, Math.min(t + o, u.y));
  }
  // A final, spring-free separation pass: run the collision grid repeatedly to push
  // apart any residual node overlap the cooled simulation left behind. Independent of
  // alpha and with nothing pulling nodes back together, so even a dense seed/cluster
  // ends up cleanly spaced. Cheap (O(n) per iteration).
  resolveOverlaps(p = 60) {
    for (let t = 0; t < p; t++) this.applyCollide();
  }
  // Re-energize the layout to a one-off alpha that then cools to alphaTarget.
  reheat(p = 0.3) {
    this.alpha < p && (this.alpha = p), this.alphaTarget = 0;
  }
  // Hold the layout gently "warm" at a low alpha — used during a drag so only a
  // light, continuous relaxation follows the cursor instead of a full reheat that
  // shakes the whole graph. Pair with settle() on release to cool back down.
  warm(p = 0.1) {
    this.alphaTarget = p, this.alpha < p && (this.alpha = p);
  }
  // Stop holding warm and let the layout cool to rest.
  settle() {
    this.alphaTarget = 0;
  }
}
const kl = ["transform"], xl = { class: "gx-links" }, wl = ["d"], _l = { class: "gx-nodes" }, $l = ["transform", "onMousedown", "onMouseenter", "onContextmenu", "onDblclick"], Cl = ["r"], Il = ["fill", "stroke"], Ml = ["r", "fill", "stroke", "stroke-width"], Sl = ["cx", "cy"], Rl = ["x", "y"], Tl = ["y"], Ol = /* @__PURE__ */ _e({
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
  setup(a, { expose: p, emit: t }) {
    const o = a;
    function s(b) {
      return !o.visibleIds || o.visibleIds.has(b);
    }
    function u(b) {
      return o.colors?.get(b.id) || Pe(b);
    }
    const O = t, w = R(null), E = R(null), P = R(0), U = R(0), B = R(1), Y = R(!1);
    he(B, (b) => O("scale", b));
    const K = R([]), Z = R([]);
    let j = null, D = null, X = 0, k = "";
    const h = /* @__PURE__ */ new Map(), _ = R(null), I = C(() => o.concepts.length > 220), V = C(() => {
      if (o.highlightIds.size) return new Set(o.highlightIds);
      if (_.value) {
        const b = /* @__PURE__ */ new Set([_.value]);
        for (const T of Z.value)
          T.from === _.value && b.add(T.to), T.to === _.value && b.add(T.from);
        return b;
      }
      return null;
    });
    function ae(b) {
      if (b.node_type === "document") return 8;
      if (b.is_root) return 22;
      const T = (b.edge_count || 0) + (b.document_count || 0);
      return Math.max(11, Math.min(24, 11 + T * 2));
    }
    function ve() {
      const b = E.value?.getBoundingClientRect();
      return { w: b?.width || 900, h: b?.height || 640 };
    }
    function ce() {
      return o.concepts.map((b) => b.id).join("|");
    }
    function de(b, T) {
      const $ = o.concepts, J = new Map($.map((m) => [m.id, m])), re = /* @__PURE__ */ new Map(), q = /* @__PURE__ */ new Set();
      for (const m of o.edges) {
        if (m.edge_type !== "subtopic_of" && m.edge_type !== "categorized_as" || !J.has(m.from_node_id) || !J.has(m.to_node_id)) continue;
        const ie = re.get(m.to_node_id) || [];
        ie.push(m.from_node_id), re.set(m.to_node_id, ie), q.add(m.from_node_id);
      }
      const ke = $.filter((m) => m.is_root || !q.has(m.id)).map((m) => m.id), me = /* @__PURE__ */ new Map(), xe = /* @__PURE__ */ new Set(), pe = (m) => {
        const ie = me.get(m);
        if (ie !== void 0) return ie;
        if (xe.has(m)) return 1;
        xe.add(m);
        const ue = re.get(m) || [];
        let ye = ue.length ? 0 : 1;
        for (const Be of ue) ye += pe(Be);
        return ye = Math.max(1, ye), me.set(m, ye), ye;
      };
      for (const m of ke) pe(m);
      const ge = 150, $e = /* @__PURE__ */ new Map(), Te = /* @__PURE__ */ new Set(), Ae = /* @__PURE__ */ new Set();
      let Ue = 0;
      const v = (m, ie, ue, ye) => {
        if (Ae.has(m)) return;
        Ae.add(m), Te.add(m);
        const Be = (ue + ye) / 2, He = ie * ge, vt = Ue++ * 2.399963;
        $e.set(m, { x: b + He * Math.cos(Be) + Math.cos(vt) * 4, y: T + He * Math.sin(Be) + Math.sin(vt) * 4 });
        const ot = re.get(m) || [];
        if (!ot.length) return;
        const Bt = ot.reduce((Ge, je) => Ge + pe(je), 0) || 1;
        let lt = ue;
        for (const Ge of ot) {
          const je = (ye - ue) * (pe(Ge) / Bt);
          v(Ge, ie + 1, lt, lt + je), lt += je;
        }
      };
      if (ke.length === 1)
        v(ke[0], 0, -Math.PI / 2, Math.PI * 1.5);
      else {
        const m = ke.reduce((ue, ye) => ue + pe(ye), 0) || 1;
        let ie = -Math.PI / 2;
        for (const ue of ke) {
          const ye = Math.PI * 2 * (pe(ue) / m);
          v(ue, 1, ie, ie + ye), ie += ye;
        }
      }
      const i = $.filter((m) => !Te.has(m.id));
      if (i.length) {
        let m = ge;
        for (const ie of $e.values()) {
          const ue = Math.hypot(ie.x - b, ie.y - T);
          ue > m && (m = ue);
        }
        i.forEach((ie, ue) => {
          const ye = ue / i.length * Math.PI * 2;
          $e.set(ie.id, { x: b + (m + ge) * Math.cos(ye), y: T + (m + ge) * Math.sin(ye) });
        });
      }
      return $e;
    }
    function G() {
      const { w: b, h: T } = ve(), $ = b / 2, J = T / 2, re = o.concepts, q = re.length, ke = de($, J);
      if (q < 3) return ke;
      const me = /* @__PURE__ */ new Map();
      re.forEach((v, i) => me.set(v.id, i));
      const xe = re.map((v) => {
        const i = ke.get(v.id) || { x: $, y: J };
        return { id: v.id, x: i.x, y: i.y, vx: 0, vy: 0, fx: null, fy: null, radius: ae(v) };
      }), pe = q > 250 ? 150 : 120, ge = q > 250 ? -1100 : -700, $e = o.edges.filter((v) => me.has(v.from_node_id) && me.has(v.to_node_id)).map((v) => ({
        source: me.get(v.from_node_id),
        target: me.get(v.to_node_id),
        distance: v.edge_type === "subtopic_of" ? pe * 0.8 : pe,
        strength: v.edge_type === "subtopic_of" ? 0.7 : 0.3
      })), Te = new yl(xe, $e, b, T, ge), Ae = q > 600 ? 70 : q > 250 ? 110 : 150;
      for (let v = 0; v < Ae; v++) Te.tick();
      Te.resolveOverlaps(q > 600 ? 50 : 80);
      const Ue = /* @__PURE__ */ new Map();
      for (const v of xe) Ue.set(v.id, { x: v.x, y: v.y });
      return Ue;
    }
    function fe(b) {
      const { w: T, h: $ } = ve();
      if ((T < 2 || $ < 2) && X < 60) {
        X++, requestAnimationFrame(() => fe(b));
        return;
      }
      X = 0;
      const J = G();
      h.clear();
      for (const [re, q] of J) h.set(re, q);
      H(), b && (L(), requestAnimationFrame(() => L())), Y.value = !0;
    }
    function le() {
      k = ce(), fe(!0);
    }
    function M() {
      if (!o.concepts.length) {
        K.value = [], Z.value = [], Y.value = !1, k = "", h.clear();
        return;
      }
      const b = ce();
      if (b === k) {
        H();
        return;
      }
      const T = !k;
      k = b, st(() => fe(T));
    }
    function H() {
      K.value = o.concepts.filter((b) => s(b.id)).map((b) => {
        const T = h.get(b.id) || { x: 0, y: 0 };
        return { id: b.id, x: T.x, y: T.y, radius: ae(b), concept: b, isDoc: b.node_type === "document" };
      }), Z.value = o.edges.filter((b) => h.has(b.from_node_id) && h.has(b.to_node_id) && s(b.from_node_id) && s(b.to_node_id)).map((b) => {
        const T = h.get(b.from_node_id), $ = h.get(b.to_node_id), J = (T.x + $.x) / 2, re = (T.y + $.y) / 2, q = $.x - T.x, ke = $.y - T.y, me = Math.hypot(q, ke) || 1, xe = Math.min(28, me * 0.12), pe = J - ke / me * xe, ge = re + q / me * xe;
        return {
          id: b.id,
          path: `M${T.x},${T.y} Q${pe},${ge} ${$.x},${$.y}`,
          edge_type: b.edge_type || "",
          from: b.from_node_id,
          to: b.to_node_id
        };
      });
    }
    function L() {
      if (!h.size) return;
      const { w: b, h: T } = ve();
      let $ = 1 / 0, J = 1 / 0, re = -1 / 0, q = -1 / 0;
      for (const ge of o.concepts) {
        if (!s(ge.id)) continue;
        const $e = h.get(ge.id);
        if (!$e) continue;
        const Te = ae(ge);
        $ = Math.min($, $e.x - Te), J = Math.min(J, $e.y - Te), re = Math.max(re, $e.x + Te), q = Math.max(q, $e.y + Te);
      }
      if (!Number.isFinite($)) return;
      const ke = Math.max(64, Math.min(b, T) * 0.12);
      $ -= ke, J -= ke, re += ke, q += ke;
      const me = Math.max(re - $, 1), xe = Math.max(q - J, 1), pe = Math.max(0.25, Math.min(b / me, T / xe, 1.25));
      B.value = pe, P.value = (b - me * pe) / 2 - $ * pe, U.value = (T - xe * pe) / 2 - J * pe;
    }
    function ne(b) {
      const T = h.get(b);
      if (!T) return;
      const { w: $, h: J } = ve(), re = Math.max(B.value, 1.1);
      B.value = re, P.value = $ / 2 - T.x * re, U.value = J / 2 - T.y * re;
    }
    let Q = !1, F = !1, x = { x: 0, y: 0, tx: 0, ty: 0 };
    function A(b) {
      b.preventDefault();
      const T = w.value.getBoundingClientRect(), $ = b.clientX - T.left, J = b.clientY - T.top, re = b.deltaY < 0 ? 1.12 : 1 / 1.12, q = Math.max(0.1, Math.min(6, B.value * re));
      P.value = $ - ($ - P.value) * (q / B.value), U.value = J - (J - U.value) * (q / B.value), B.value = q;
    }
    function g(b) {
      b.button === 0 && (Q = !0, F = !1, x = { x: b.clientX, y: b.clientY, tx: P.value, ty: U.value }, window.addEventListener("mousemove", c), window.addEventListener("mouseup", e));
    }
    function c(b) {
      Q && (Math.abs(b.clientX - x.x) + Math.abs(b.clientY - x.y) > 3 && (F = !0), P.value = x.tx + (b.clientX - x.x), U.value = x.ty + (b.clientY - x.y));
    }
    function e() {
      Q && !F && O("select", null), Q = !1, window.removeEventListener("mousemove", c), window.removeEventListener("mouseup", e);
    }
    let d = null, W = !1, Oe = 0, We = 0;
    function qe(b, T) {
      b.button === 0 && (b.stopPropagation(), h.has(T) && (d = T, W = !1, Oe = b.clientX, We = b.clientY, window.addEventListener("mousemove", Ve), window.addEventListener("mouseup", Fe)));
    }
    function Ve(b) {
      if (!d || !w.value) return;
      if (!W) {
        const re = b.clientX - Oe, q = b.clientY - We;
        if (re * re + q * q < 9) return;
        W = !0;
      }
      const T = w.value.getBoundingClientRect(), $ = (b.clientX - T.left - P.value) / B.value, J = (b.clientY - T.top - U.value) / B.value;
      Number.isFinite($) && Number.isFinite(J) && (h.set(d, { x: $, y: J }), H());
    }
    let Re = 0;
    function Fe() {
      const b = d, T = W;
      if (d = null, window.removeEventListener("mousemove", Ve), window.removeEventListener("mouseup", Fe), T || !b) return;
      const $ = Date.now();
      if ($ - Re < 350) {
        Re = 0;
        return;
      }
      Re = $, O("select", o.selectedId === b ? null : b);
    }
    function et(b) {
      const { w: T, h: $ } = ve(), J = Math.max(0.1, Math.min(6, B.value * b));
      P.value = T / 2 - (T / 2 - P.value) * (J / B.value), U.value = $ / 2 - ($ / 2 - U.value) * (J / B.value), B.value = J;
    }
    function tt(b) {
      return !!V.value && !V.value.has(b);
    }
    function De(b) {
      const T = ["gx-link"];
      b.edge_type === "subtopic_of" ? T.push("subtopic") : T.push("categorized");
      const $ = V.value;
      return $ && ($.has(b.from) && $.has(b.to) ? T.push("lit") : T.push("faded")), T;
    }
    function nt(b) {
      return !I.value || b.concept.is_root || b.id === o.selectedId || b.id === _.value;
    }
    return he(
      () => [o.concepts, o.edges],
      () => M(),
      { immediate: !0, deep: !1 }
    ), he(() => o.visibleIds, () => {
      k && H();
    }), he(E, (b) => {
      b && !j && (j = new ResizeObserver(() => {
        o.concepts.length && (D && clearTimeout(D), D = setTimeout(() => {
          k && L();
        }, 120));
      }), j.observe(b)), b && o.concepts.length && !k && M();
    }), Lt(() => {
      j?.disconnect(), D && clearTimeout(D), e(), window.removeEventListener("mousemove", Ve), window.removeEventListener("mouseup", Fe);
    }), p({ fit: L, focus: ne, zoomBy: et, relayout: le }), (b, T) => (l(), f("div", {
      ref_key: "containerRef",
      ref: E,
      class: "gx-canvas"
    }, [
      (l(), f("svg", {
        ref_key: "svgRef",
        ref: w,
        class: "gx-svg",
        onWheel: A,
        onMousedown: g,
        onContextmenu: T[1] || (T[1] = Me(() => {
        }, ["prevent"]))
      }, [
        T[2] || (T[2] = n("defs", null, [
          n("pattern", {
            id: "gx-grid",
            width: "26",
            height: "26",
            patternUnits: "userSpaceOnUse"
          }, [
            n("circle", {
              cx: "1",
              cy: "1",
              r: "1",
              class: "gx-grid-dot"
            })
          ])
        ], -1)),
        T[3] || (T[3] = n("rect", {
          class: "gx-grid-bg",
          x: "-50%",
          y: "-50%",
          width: "200%",
          height: "200%",
          fill: "url(#gx-grid)"
        }, null, -1)),
        n("g", {
          transform: `translate(${P.value},${U.value}) scale(${B.value})`,
          style: Se({ opacity: Y.value ? 1 : 0, transition: "opacity .35s ease" })
        }, [
          n("g", xl, [
            (l(!0), f(se, null, be(Z.value, ($) => (l(), f("path", {
              key: $.id,
              d: $.path,
              class: we(De($))
            }, null, 10, wl))), 128))
          ]),
          n("g", _l, [
            (l(!0), f(se, null, be(K.value, ($) => (l(), f("g", {
              key: $.id,
              transform: `translate(${$.x},${$.y})`,
              class: we(["gx-node", { dim: tt($.id), sel: $.id === a.selectedId, hov: $.id === _.value }]),
              onMousedown: (J) => qe(J, $.id),
              onMouseenter: (J) => _.value = $.id,
              onMouseleave: T[0] || (T[0] = (J) => _.value = null),
              onContextmenu: Me((J) => O("node-context", { id: $.id, x: J.clientX, y: J.clientY }), ["prevent", "stop"]),
              onDblclick: Me((J) => O("node-dblclick", $.id), ["stop"])
            }, [
              $.id === a.selectedId ? (l(), f("circle", {
                key: 0,
                r: $.radius + 7,
                class: "gx-halo",
                style: Se({ stroke: u($.concept).fill })
              }, null, 12, Cl)) : S("", !0),
              $.isDoc ? (l(), f("rect", {
                key: 1,
                x: -8,
                y: -6,
                width: "16",
                height: "12",
                rx: "3",
                fill: u($.concept).fill,
                stroke: u($.concept).stroke,
                "stroke-width": "1.5",
                class: "gx-shape"
              }, null, 8, Il)) : (l(), f("circle", {
                key: 2,
                r: $.radius,
                fill: u($.concept).fill,
                stroke: u($.concept).stroke,
                "stroke-width": $.concept.is_root ? 3 : 2,
                class: "gx-shape"
              }, null, 8, Ml)),
              !$.isDoc && ($.concept.document_count || 0) > 0 ? (l(), f(se, { key: 3 }, [
                n("circle", {
                  cx: $.radius * 0.72,
                  cy: -$.radius * 0.72,
                  r: "7.5",
                  class: "gx-badge-bg"
                }, null, 8, Sl),
                n("text", {
                  x: $.radius * 0.72,
                  y: -$.radius * 0.72,
                  "text-anchor": "middle",
                  "dominant-baseline": "central",
                  class: "gx-badge-txt"
                }, N($.concept.document_count), 9, Rl)
              ], 64)) : S("", !0),
              nt($) ? (l(), f("text", {
                key: 4,
                y: $.isDoc ? 20 : $.radius + 15,
                "text-anchor": "middle",
                class: we(["gx-label", { root: $.concept.is_root }])
              }, N(r(qt)($.concept.label, $.isDoc ? 26 : 24)), 11, Tl)) : S("", !0)
            ], 42, $l))), 128))
          ])
        ], 12, kl)
      ], 544))
    ], 512));
  }
}), El = { class: "gx-ins-id" }, Dl = { class: "gx-ins-name" }, Nl = { class: "gx-ins-body" }, Bl = { class: "gx-ins-stats" }, Ll = {
  key: 0,
  class: "gx-stat"
}, Pl = {
  key: 1,
  class: "gx-stat"
}, Fl = {
  key: 1,
  class: "gx-rel-group"
}, Al = { class: "gx-rel-title" }, Ul = { class: "kc-refs" }, zl = ["onClick"], Wl = { class: "kc-ref-label" }, Vl = {
  key: 0,
  class: "gx-rel-group"
}, Hl = { class: "gx-rel-title" }, Kl = ["onClick"], Xl = { class: "gx-rel-kind" }, Yl = { class: "gx-rel-label" }, Gl = {
  key: 1,
  class: "gx-rel-group"
}, jl = { class: "gx-rel-title" }, Zl = ["onClick"], Ql = { class: "gx-rel-kind" }, Jl = { class: "gx-rel-label" }, ql = {
  key: 3,
  class: "gx-ins-loading"
}, ea = {
  key: 4,
  class: "gx-ins-content"
}, ta = {
  key: 0,
  class: "gx-ins-doc-t"
}, na = ["content-type", "source"], oa = {
  key: 0,
  class: "gx-ins-clamp-fade",
  "aria-hidden": "true"
}, la = ["aria-expanded"], aa = {
  key: 5,
  class: "gx-ins-empty"
}, _t = "kb10:inspect:width", sa = 320, ia = 860, ca = 560, ra = /* @__PURE__ */ _e({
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
  setup(a, { emit: p }) {
    const t = a, o = p, s = C(() => t.colorOf?.(t.concept.id) || Pe(t.concept).fill);
    function u(x) {
      return t.colorOf?.(x) || Pe({}).fill;
    }
    const O = C(() => t.concept.node_type === "document"), w = C(() => t.edges.filter((x) => x.from_node_id === t.concept.id).map((x) => ({ id: x.id, kind: ht[x.edge_type || ""] || x.edge_type || "related", otherId: x.to_node_id, label: x.to_label || t.labelOf(x.to_node_id) }))), E = C(() => t.edges.filter((x) => x.to_node_id === t.concept.id).map((x) => ({ id: x.id, kind: ht[x.edge_type || ""] || x.edge_type || "related", otherId: x.from_node_id, label: x.from_label || t.labelOf(x.from_node_id) }))), P = C(() => w.value.length + E.value.length), U = C(() => O.value ? en(t.concept.id, t.edges).map((x) => ({ id: x.id, label: x.label || t.labelOf(x.id) })) : []), B = C(() => {
      if (O.value) return [t.concept.id];
      const x = [];
      for (const A of t.edges)
        A.edge_type === "categorized_as" && A.to_node_id === t.concept.id && x.push(A.from_node_id);
      return x;
    }), Y = R(!1), K = R([]), Z = R(""), j = C(() => K.value.find((x) => tn(x.origMime)) || null), D = C(() => Z.value ? { text: Z.value, label: "Summary", icon: "tabler:file-description" } : t.concept.description ? { text: t.concept.description, label: "Description", icon: "tabler:align-left" } : null);
    async function X(x) {
      try {
        const { data: A } = await Ie.get(`/api/v1/kb10/${t.kbId}/browse?node_id=${encodeURIComponent(x)}`);
        if (!A?.success || !A.node) return null;
        const g = A.node, c = String(g.content || "");
        if (!c.trim()) return null;
        const e = g.metadata || {}, d = String(e.original_mime_type || e.source_mime || ""), W = !!nn(e);
        return {
          id: x,
          title: e.title || e.filename || e.original_filename || t.labelOf(x),
          content: c,
          contentType: g.content_type || "text/markdown",
          origMime: W ? d : "",
          sourceUrl: `/api/v1/kb10/${t.kbId}/nodes/${encodeURIComponent(x)}/source`
        };
      } catch {
        return null;
      }
    }
    async function k(x) {
      try {
        const { data: A } = await Ie.get(`/api/v1/kb10/${t.kbId}/browse?parent_id=${encodeURIComponent(x)}&include_content=true&limit=200`);
        if (!A?.success) return "";
        const g = A.nodes?.find((c) => c.node_type === "summary");
        return String(g?.content || "");
      } catch {
        return "";
      }
    }
    let h = 0;
    async function _() {
      const x = ++h;
      K.value = [], Z.value = "", M.value = !1, H.value = !1;
      const A = B.value;
      if (A.length) {
        Y.value = !0;
        try {
          const g = await Promise.all(A.map(X));
          if (x !== h) return;
          if (K.value = g.filter((c) => c != null), O.value) {
            const c = await k(t.concept.id);
            if (x !== h) return;
            Z.value = c;
          }
        } finally {
          x === h && (Y.value = !1);
        }
      }
    }
    he(j, (x) => {
      o("original-available", x ? { contentType: x.origMime, sourceUrl: x.sourceUrl, title: x.title } : null);
    }, { immediate: !0 });
    function I(x) {
      return Math.max(sa, Math.min(ia, x));
    }
    function V() {
      const x = Number(localStorage.getItem(_t));
      return Number.isFinite(x) && x > 0 ? I(x) : 430;
    }
    const ae = R(V()), ve = R(null), ce = R(!1);
    function de(x) {
      const A = ve.value;
      if (!A) return;
      const g = A.getBoundingClientRect();
      ae.value = I(g.right - x.clientX);
    }
    function G() {
      ce.value = !1, window.removeEventListener("pointermove", de), window.removeEventListener("pointerup", G), localStorage.setItem(_t, String(Math.round(ae.value)));
    }
    function fe(x) {
      x.preventDefault(), ce.value = !0, window.addEventListener("pointermove", de), window.addEventListener("pointerup", G);
    }
    const le = R(null), M = R(!1), H = R(!1);
    function L() {
      const x = le.value;
      if (!x) {
        H.value = !1;
        return;
      }
      H.value = x.scrollHeight - ca > 24;
    }
    let ne = null;
    function Q() {
      ne?.disconnect();
      const x = le.value;
      x && (ne = new ResizeObserver(() => L()), ne.observe(x), st(L));
    }
    const F = C(() => H.value && !M.value);
    return he([K, Y], () => {
      Y.value || st(Q);
    }), he(() => t.concept.id, _, { immediate: !0 }), dt(() => {
      ne?.disconnect(), G();
    }), (x, A) => (l(), f("aside", {
      ref_key: "asideRef",
      ref: ve,
      class: we(["gx-inspect", { dragging: ce.value }]),
      style: Se({ width: ae.value + "px" })
    }, [
      n("div", {
        class: "gx-ins-resizer",
        role: "separator",
        "aria-orientation": "vertical",
        "aria-label": "Resize inspector",
        onPointerdown: fe
      }, [...A[3] || (A[3] = [
        n("span", { class: "gx-ins-resizer-grip" }, null, -1)
      ])], 32),
      n("header", {
        class: "gx-ins-h",
        style: Se({ "--accent": s.value })
      }, [
        A[4] || (A[4] = n("span", { class: "gx-ins-dot" }, null, -1)),
        n("div", El, [
          n("h3", Dl, N(a.concept.label), 1),
          j.value ? (l(), te(r(fn), {
            key: 0,
            class: we(["gx-ins-orig-btn", { on: a.originalOpen }]),
            label: a.originalOpen ? "Hide original" : "View original",
            onOpen: A[0] || (A[0] = (g) => o("toggle-original"))
          }, null, 8, ["class", "label"])) : S("", !0)
        ]),
        n("button", {
          class: "gx-ins-x",
          "aria-label": "Close",
          onClick: A[1] || (A[1] = (g) => o("close"))
        }, [
          y(r(z), { icon: "tabler:x" })
        ])
      ], 4),
      n("div", Nl, [
        n("div", Bl, [
          a.concept.document_count ? (l(), f("div", Ll, [
            y(r(z), { icon: "tabler:files" }),
            n("span", null, N(a.concept.document_count) + " linked", 1)
          ])) : S("", !0),
          P.value ? (l(), f("div", Pl, [
            y(r(z), { icon: "tabler:arrows-split-2" }),
            A[5] || (A[5] = n("span", null, "relations", -1)),
            y(r(rn), { value: P.value }, null, 8, ["value"])
          ])) : S("", !0)
        ]),
        D.value ? (l(), te(r(bn), {
          key: a.concept.id,
          icon: D.value.icon,
          label: D.value.label,
          text: D.value.text,
          collapsible: ""
        }, null, 8, ["icon", "label", "text"])) : S("", !0),
        U.value.length ? (l(), f("section", Fl, [
          n("div", Al, [
            y(r(z), { icon: "tabler:link" }),
            A[6] || (A[6] = ee("Filed under", -1))
          ]),
          n("div", Ul, [
            (l(!0), f(se, null, be(U.value, (g) => (l(), f("button", {
              key: g.id,
              class: "kc-ref",
              onClick: (c) => o("select", g.id)
            }, [
              n("span", {
                class: "kc-ref-dot",
                style: Se({ background: u(g.id) })
              }, null, 4),
              n("span", Wl, N(g.label), 1),
              y(r(z), {
                class: "kc-ref-go",
                icon: "tabler:arrow-up-right"
              })
            ], 8, zl))), 128))
          ])
        ])) : S("", !0),
        O.value ? S("", !0) : (l(), f(se, { key: 2 }, [
          w.value.length ? (l(), f("section", Vl, [
            n("div", Hl, [
              y(r(z), { icon: "tabler:arrow-up-right" }),
              A[7] || (A[7] = ee("Relates to", -1))
            ]),
            (l(!0), f(se, null, be(w.value, (g) => (l(), f("button", {
              key: g.id,
              class: "gx-rel-item",
              onClick: (c) => o("select", g.otherId)
            }, [
              n("span", Xl, N(g.kind), 1),
              n("span", Yl, N(g.label), 1),
              y(r(z), {
                class: "gx-rel-go",
                icon: "tabler:chevron-right"
              })
            ], 8, Kl))), 128))
          ])) : S("", !0),
          E.value.length ? (l(), f("section", Gl, [
            n("div", jl, [
              y(r(z), { icon: "tabler:arrow-down-left" }),
              A[8] || (A[8] = ee("Referenced by", -1))
            ]),
            (l(!0), f(se, null, be(E.value, (g) => (l(), f("button", {
              key: g.id,
              class: "gx-rel-item",
              onClick: (c) => o("select", g.otherId)
            }, [
              n("span", Ql, N(g.kind), 1),
              n("span", Jl, N(g.label), 1),
              y(r(z), {
                class: "gx-rel-go",
                icon: "tabler:chevron-right"
              })
            ], 8, Zl))), 128))
          ])) : S("", !0)
        ], 64)),
        Y.value ? (l(), f("div", ql, [
          y(r(z), {
            icon: "tabler:loader-2",
            class: "spin",
            "aria-hidden": "true"
          }),
          A[9] || (A[9] = n("span", null, "Loading content…", -1))
        ])) : K.value.length ? (l(), f("section", ea, [
          n("div", {
            class: we(["gx-ins-clamp", { clamped: F.value }])
          }, [
            n("div", {
              ref_key: "contentRef",
              ref: le,
              class: "gx-ins-clamp-inner"
            }, [
              (l(!0), f(se, null, be(K.value, (g) => (l(), f("div", {
                key: g.id,
                class: "gx-ins-doc"
              }, [
                K.value.length > 1 ? (l(), f("div", ta, N(g.title), 1)) : S("", !0),
                n("wc-resource-view", {
                  class: "gx-ins-rv",
                  "content-type": g.contentType,
                  source: g.content
                }, null, 8, na)
              ]))), 128))
            ], 512),
            F.value ? (l(), f("div", oa)) : S("", !0)
          ], 2),
          H.value ? (l(), f("button", {
            key: 0,
            type: "button",
            class: "gx-ins-more",
            "aria-expanded": M.value,
            onClick: A[2] || (A[2] = (g) => M.value = !M.value)
          }, [
            y(r(z), {
              icon: M.value ? "tabler:chevron-up" : "tabler:chevron-down",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            ee(" " + N(M.value ? "Show less" : "Show more"), 1)
          ], 8, la)) : S("", !0)
        ])) : S("", !0),
        !Y.value && !D.value && !K.value.length && !U.value.length && !w.value.length && !E.value.length ? (l(), f("div", aa, [
          y(r(z), { icon: "tabler:circle-dashed" }),
          A[10] || (A[10] = n("span", null, "An isolated concept with no extracted relations or content yet.", -1))
        ])) : S("", !0)
      ])
    ], 6));
  }
}), da = ["aria-label", "aria-expanded", "title"], ua = { key: 0 }, va = {
  key: 0,
  class: "gx-legend-body"
}, pa = { class: "gx-legend-row" }, fa = { class: "gx-legend-row" }, ga = /* @__PURE__ */ _e({
  __name: "GraphLegend",
  setup(a) {
    const p = R(!1);
    return (t, o) => (l(), f("div", {
      class: we(["gx-legend", { collapsed: !p.value }])
    }, [
      n("button", {
        type: "button",
        class: "gx-legend-toggle",
        "aria-label": p.value ? "Hide legend" : "Show legend",
        "aria-expanded": p.value,
        title: p.value ? "Hide legend" : "Show legend",
        onClick: o[0] || (o[0] = (s) => p.value = !p.value)
      }, [
        y(r(z), {
          icon: p.value ? "tabler:chevron-down" : "tabler:list-details"
        }, null, 8, ["icon"]),
        p.value ? S("", !0) : (l(), f("span", ua, "Legend"))
      ], 8, da),
      p.value ? (l(), f("div", va, [
        o[3] || (o[3] = n("div", { class: "gx-legend-row" }, [
          n("span", { class: "gx-legend-mark gx-legend-cluster" }),
          ee(" Color = topic cluster ")
        ], -1)),
        n("div", pa, [
          n("span", {
            class: "gx-legend-mark",
            style: Se({ background: r(yt).root.fill })
          }, null, 4),
          o[1] || (o[1] = ee(" Root concept ", -1))
        ]),
        n("div", fa, [
          n("span", {
            class: "gx-legend-mark doc",
            style: Se({ background: r(yt).document.fill })
          }, null, 4),
          o[2] || (o[2] = ee(" Source document ", -1))
        ]),
        o[4] || (o[4] = Pt('<div class="gx-legend-sep"></div><div class="gx-legend-row"><span class="gx-legend-line subtopic"></span>subtopic</div><div class="gx-legend-row"><span class="gx-legend-line categorized"></span>categorized</div>', 3))
      ])) : S("", !0)
    ], 2));
  }
}), ma = { class: "gx-controls" }, ba = { class: "gx-ctrl-read" }, ha = /* @__PURE__ */ _e({
  __name: "GraphControls",
  props: {
    scale: {}
  },
  emits: ["zoom-in", "zoom-out", "fit"],
  setup(a, { emit: p }) {
    const t = p;
    return (o, s) => (l(), f("div", ma, [
      n("button", {
        class: "gx-ctrl",
        type: "button",
        title: "Zoom in",
        "aria-label": "Zoom in",
        onClick: s[0] || (s[0] = (u) => t("zoom-in"))
      }, [
        y(r(z), { icon: "tabler:plus" })
      ]),
      n("div", ba, N(Math.round(a.scale * 100)) + "%", 1),
      n("button", {
        class: "gx-ctrl",
        type: "button",
        title: "Zoom out",
        "aria-label": "Zoom out",
        onClick: s[1] || (s[1] = (u) => t("zoom-out"))
      }, [
        y(r(z), { icon: "tabler:minus" })
      ]),
      n("button", {
        class: "gx-ctrl fit",
        type: "button",
        title: "Fit to view",
        "aria-label": "Fit to view",
        onClick: s[2] || (s[2] = (u) => t("fit"))
      }, [
        y(r(z), { icon: "tabler:focus-centered" })
      ])
    ]));
  }
}), ya = { class: "gx-display" }, ka = ["title"], xa = ["max", "value"], wa = { class: "gx-display-lvl" }, _a = { class: "gx-display-lvl-max" }, $a = ["aria-checked", "title"], Ca = /* @__PURE__ */ _e({
  __name: "GraphDisplayControls",
  props: {
    level: {},
    maxLevel: {},
    conceptsOnly: { type: Boolean },
    hiddenCount: {},
    focused: { type: Boolean }
  },
  emits: ["update:level", "toggle-concepts", "reset"],
  setup(a, { emit: p }) {
    const t = p;
    return (o, s) => (l(), f("div", ya, [
      a.maxLevel > 1 ? (l(), f("div", {
        key: 0,
        class: "gx-display-slider",
        title: `Showing ${a.level} of ${a.maxLevel} levels`
      }, [
        y(r(z), {
          class: "gx-display-ic",
          icon: "tabler:stack-2",
          "aria-hidden": "true"
        }),
        n("input", {
          class: "gx-range",
          type: "range",
          min: "1",
          max: a.maxLevel,
          value: a.level,
          "aria-label": "Graph depth",
          onInput: s[0] || (s[0] = (u) => t("update:level", Number(u.target.value)))
        }, null, 40, xa),
        n("span", wa, [
          ee(N(a.level), 1),
          n("span", _a, "/" + N(a.maxLevel), 1)
        ]),
        s[3] || (s[3] = n("span", {
          class: "gx-display-div",
          "aria-hidden": "true"
        }, null, -1))
      ], 8, ka)) : S("", !0),
      n("button", {
        class: "gx-display-row",
        role: "switch",
        "aria-checked": a.conceptsOnly,
        title: a.conceptsOnly ? "Show document nodes" : "Hide document nodes — concepts only",
        onClick: s[1] || (s[1] = (u) => t("toggle-concepts"))
      }, [
        y(r(z), {
          icon: a.conceptsOnly ? "tabler:files-off" : "tabler:files",
          class: "gx-display-ic",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        s[5] || (s[5] = n("span", { class: "gx-display-label" }, "Concepts only", -1)),
        n("span", {
          class: we(["gx-display-sw", { on: a.conceptsOnly }])
        }, [...s[4] || (s[4] = [
          n("span", { class: "gx-display-knob" }, null, -1)
        ])], 2)
      ], 8, $a),
      a.hiddenCount || a.focused || a.level < a.maxLevel ? (l(), f(se, { key: 1 }, [
        s[7] || (s[7] = n("span", {
          class: "gx-display-div",
          "aria-hidden": "true"
        }, null, -1)),
        n("button", {
          class: "gx-display-reset",
          title: "Show every node and clear branch isolation",
          onClick: s[2] || (s[2] = (u) => t("reset"))
        }, [
          y(r(z), {
            icon: "tabler:arrow-back-up",
            "aria-hidden": "true"
          }),
          s[6] || (s[6] = n("span", null, "Reset", -1))
        ])
      ], 64)) : S("", !0)
    ]));
  }
});
function Ye(a) {
  return a !== null && typeof a == "object" && !Array.isArray(a);
}
function $t(a) {
  const p = Ye(a) ? a : { message: String(a) }, t = p.response, o = Ye(t) && t.status === 401 ? "auth-expired" : "other";
  Ne.handleError(o, p);
}
const Ia = { class: "kb-railtop" }, Ma = { class: "kb-railtop-acts" }, Sa = {
  key: 0,
  class: "kx-main-scroll"
}, Ra = {
  key: 1,
  class: "gx-canvas-wrap"
}, Ta = { class: "gx-botleft" }, Oa = {
  key: 0,
  class: "gx-focusbar"
}, Ea = ["title"], Da = { class: "gx-focusbar-name" }, Na = {
  key: 0,
  class: "gx-sparse"
}, Ba = { class: "gx-treat" }, La = { class: "gx-treat-check" }, Pa = { class: "ap-field" }, Fa = ["value"], Aa = { class: "ap-field" }, Ua = { class: "gx-treat-actions" }, za = /* @__PURE__ */ _e({
  __name: "GraphView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    loading: { type: Boolean }
  },
  emits: ["select", "changed", "reload"],
  setup(a, { emit: p }) {
    const t = a, o = p, { navWidth: s, railRef: u, navDragging: O, onStart: w } = Nt(), E = R(null), P = R(1), U = /* @__PURE__ */ new Set(), B = C(() => {
      const v = /* @__PURE__ */ new Map();
      for (const i of t.concepts) v.set(i.id, i);
      return v;
    }), Y = C(() => t.selectedId && B.value.get(t.selectedId) || null), K = C(() => {
      const v = /* @__PURE__ */ new Map();
      for (const i of t.concepts) v.set(i.id, i.label || i.id.slice(0, 8));
      return v;
    });
    function Z(v) {
      return K.value.get(v) || v.slice(0, 8);
    }
    const j = C(() => on(t.concepts, t.edges));
    function D(v) {
      return j.value.get(v)?.fill || Pe({}).fill;
    }
    const X = C(() => {
      const v = /* @__PURE__ */ new Map();
      for (const i of t.edges)
        (i.edge_type === "subtopic_of" || i.edge_type === "categorized_as") && B.value.has(i.from_node_id) && B.value.has(i.to_node_id) && v.set(i.from_node_id, i.to_node_id);
      return v;
    }), k = C(() => {
      const v = /* @__PURE__ */ new Map();
      for (const i of t.edges) {
        if (i.from_node_id === i.to_node_id) continue;
        const m = v.get(i.to_node_id) || [];
        m.push(i.from_node_id), v.set(i.to_node_id, m);
      }
      return v;
    });
    function h(v) {
      const i = /* @__PURE__ */ new Set([v]), m = [v];
      for (; m.length; ) {
        const ie = m.pop();
        for (const ue of k.value.get(ie) || [])
          i.has(ue) || (i.add(ue), m.push(ue));
      }
      return i;
    }
    const _ = C(() => {
      const v = /* @__PURE__ */ new Map(), i = X.value, m = (ie, ue) => {
        const ye = v.get(ie);
        if (ye !== void 0) return ye;
        const Be = i.get(ie);
        if (Be === void 0 || ue.has(ie))
          return v.set(ie, 0), 0;
        ue.add(ie);
        const He = m(Be, ue) + 1;
        return v.set(ie, He), He;
      };
      for (const ie of t.concepts) m(ie.id, /* @__PURE__ */ new Set());
      return v;
    }), I = C(() => G.value ? _.value.get(G.value) ?? 0 : 0);
    function V(v) {
      return (_.value.get(v) ?? 0) - I.value;
    }
    const ae = C(() => {
      let v = 1;
      const i = ne.value;
      for (const m of t.concepts) {
        if (i && !i.has(m.id)) continue;
        const ie = V(m.id);
        ie > v && (v = ie);
      }
      return v;
    }), ve = R(99), ce = C(() => Math.min(ve.value, ae.value)), de = R(/* @__PURE__ */ new Set()), G = R(null), fe = R(!1);
    function le(v) {
      ve.value = v;
    }
    function M(v) {
      const i = new Set(de.value);
      i.add(v), de.value = i, t.selectedId && i.has(t.selectedId) && o("select", "");
    }
    function H(v) {
      const i = new Set(de.value);
      for (const m of h(v)) i.add(m);
      de.value = i, t.selectedId && i.has(t.selectedId) && o("select", "");
    }
    const L = C(() => G.value && t.concepts.find((v) => v.id === G.value) || null), ne = C(() => G.value ? h(G.value) : null);
    function Q(v) {
      G.value = G.value === v ? null : v, G.value && o("select", v);
    }
    function F(v) {
      G.value = v, o("select", v);
    }
    function x() {
      if (!G.value) return;
      const v = X.value.get(G.value);
      v && B.value.has(v) && !B.value.get(v)?.is_root ? (G.value = v, o("select", v)) : G.value = null;
    }
    const A = C(() => {
      if (!G.value) return "";
      const v = X.value.get(G.value), i = v ? B.value.get(v) : null;
      return i && !i.is_root ? i.label || "parent" : "all";
    });
    function g() {
      G.value = null;
    }
    function c() {
      de.value = /* @__PURE__ */ new Set(), G.value = null, ve.value = 99, fe.value = !1;
    }
    he(G, () => {
      ve.value = 99;
    });
    const e = C(() => {
      const v = ne.value;
      if (!v && !fe.value && !de.value.size && ce.value >= ae.value) return null;
      const i = /* @__PURE__ */ new Set();
      for (const m of t.concepts)
        v && !v.has(m.id) || V(m.id) > ce.value || fe.value && m.node_type === "document" || de.value.has(m.id) || i.add(m.id);
      return i;
    });
    function d(v) {
      o("select", v), E.value?.focus(v);
    }
    const W = R({
      open: !1,
      x: 0,
      y: 0,
      concept: null
    }), Oe = C(() => {
      const v = W.value.concept;
      if (!v) return [];
      const i = [
        { id: "open", label: "Open", icon: "tabler:arrow-right" },
        { id: "isolate", label: G.value === v.id ? "Clear isolation" : "Isolate branch", icon: "tabler:focus-2" },
        { id: "hide", label: "Hide node", icon: "tabler:eye-off" },
        { id: "hide-branch", label: "Hide branch", icon: "tabler:binary-tree" }
      ];
      return v.node_type !== "document" && i.push(
        { id: "sep", divider: !0 },
        { id: "add", label: "Add child", icon: "tabler:plus" },
        { id: "rename", label: "Rename", icon: "tabler:pencil" },
        { id: "move", label: "Move to…", icon: "tabler:arrow-up-right", disabled: !!v.is_root },
        { id: "delete", label: "Delete", icon: "tabler:trash", danger: !0, disabled: !!v.is_root }
      ), i;
    });
    function We(v, i, m) {
      W.value = { open: !0, x: i, y: m, concept: v };
    }
    function qe(v) {
      const i = B.value.get(v.id);
      i && We(i, v.x, v.y);
    }
    function Ve(v) {
      const i = W.value.concept;
      if (i)
        switch (v) {
          case "open":
            d(i.id);
            break;
          case "isolate":
            Q(i.id);
            break;
          case "hide":
            M(i.id);
            break;
          case "hide-branch":
            H(i.id);
            break;
          default:
            Fe.value = i, Re.value = v;
            break;
        }
    }
    const Re = R(""), Fe = R(null), et = C(() => ({ add: "Add child concept", rename: "Rename concept", move: "Move concept", delete: "Delete concept" })[Re.value] || "");
    function tt(v) {
      Re.value = "", v && o("select", v), o("changed");
    }
    const De = R(!1);
    function nt(v) {
      De.value = !1;
      const i = v.parent_id || v.id;
      i && t.concepts.some((m) => m.id === i) && d(i);
    }
    const b = C(() => t.selectedId ? t.edges.filter((v) => v.from_node_id === t.selectedId || v.to_node_id === t.selectedId) : []), T = R(null), $ = R(null);
    he(() => t.selectedId, () => {
      T.value = null, $.value = null;
    });
    function J() {
      if (T.value) {
        T.value = null;
        return;
      }
      $.value && (T.value = $.value);
    }
    const re = C(() => t.concepts.length > 0 && t.concepts.length < 2), q = R(null);
    function ke() {
      o("changed");
    }
    const me = R(!1), xe = R("class:fast"), pe = R(""), ge = R(!1);
    async function $e() {
      if (t.kbId)
        try {
          const { data: v } = await Ie.get(`/api/v1/knowledge/${t.kbId}`);
          if (!Ye(v)) return;
          const i = Ye(v.knowledge_base) && v.knowledge_base.config || v.config, m = Ye(i) ? i : {};
          me.value = m.treatment_enabled === !0, typeof m.treatment_model == "string" && m.treatment_model && (xe.value = m.treatment_model), typeof m.treatment_prompt == "string" && (pe.value = m.treatment_prompt);
        } catch {
        }
    }
    async function Te() {
      if (!(!t.kbId || ge.value)) {
        ge.value = !0;
        try {
          await Ie.put(`/api/v1/knowledge/${t.kbId}`, { config: {
            treatment_enabled: me.value,
            treatment_model: xe.value,
            treatment_prompt: pe.value
          } });
          try {
            Ne?.toast?.("Merge settings saved");
          } catch {
          }
        } catch (v) {
          try {
            $t(v);
          } catch {
          }
        } finally {
          ge.value = !1;
        }
      }
    }
    async function Ae() {
      if (!(!t.kbId || ge.value)) {
        ge.value = !0;
        try {
          await Ie.post(`/api/v1/knowledge/${t.kbId}/treatment`, {});
          try {
            Ne?.toast?.("Merge started — duplicate concepts will be merged.");
          } catch {
          }
        } catch (v) {
          try {
            $t(v);
          } catch {
          }
        } finally {
          ge.value = !1;
        }
      }
    }
    function Ue(v) {
      const i = v && (v.detail ?? (v.target && v.target.value));
      typeof i == "string" && i && (xe.value = i);
    }
    return It(() => {
      it("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      }), it("wc-model-picker", { timeoutMs: 1e4 }).catch(() => {
      }), $e();
    }), he(() => t.kbId, () => {
      de.value = /* @__PURE__ */ new Set(), G.value = null, ve.value = 99, fe.value = !1, $e();
    }), (v, i) => (l(), f("div", {
      ref_key: "railRef",
      ref: u,
      class: we(["gx", { "wk-dragging": r(O) }]),
      style: Se({ "--kx-rail-width": r(s) + "px" })
    }, [
      a.concepts.length ? (l(), te(r(St), { key: 0 }, {
        rail: oe(() => [
          n("div", Ia, [
            n("div", Ma, [
              y(r(Ce), {
                icon: "tabler:search",
                label: "Search",
                active: De.value,
                onClick: i[0] || (i[0] = (m) => De.value = !De.value)
              }, null, 8, ["active"]),
              y(r(Ce), {
                icon: "tabler:plus",
                label: "Add content",
                active: q.value === "add",
                onClick: i[1] || (i[1] = (m) => q.value = "add")
              }, null, 8, ["active"]),
              y(r(Ce), {
                icon: "tabler:wand",
                label: "Merge duplicate concepts",
                active: q.value === "treatment",
                onClick: i[2] || (i[2] = (m) => q.value = "treatment")
              }, null, 8, ["active"]),
              y(r(Ce), {
                icon: "tabler:refresh",
                label: "Refresh",
                disabled: a.loading,
                spin: a.loading,
                onClick: i[3] || (i[3] = (m) => o("reload"))
              }, null, 8, ["disabled", "spin"])
            ])
          ]),
          y(rt, {
            concepts: a.concepts,
            edges: a.edges,
            "selected-id": a.selectedId,
            onSelect: d,
            onContext: i[4] || (i[4] = (m) => We(m.concept, m.x, m.y))
          }, null, 8, ["concepts", "edges", "selected-id"]),
          n("div", {
            class: "wn-resizer",
            role: "separator",
            "aria-orientation": "vertical",
            "aria-label": "Resize navigation",
            onPointerdown: i[5] || (i[5] = //@ts-ignore
            (...m) => r(w) && r(w)(...m))
          }, [...i[26] || (i[26] = [
            n("span", { class: "wn-resizer-grip" }, null, -1)
          ])], 32)
        ]),
        default: oe(() => [
          De.value ? (l(), f("div", Sa, [
            y(r(Rt), {
              "kb-id": a.kbId,
              layout: "panel",
              ask: "",
              onOpen: nt,
              onClose: i[6] || (i[6] = (m) => De.value = !1)
            }, null, 8, ["kb-id"])
          ])) : (l(), f("div", Ra, [
            y(Ol, {
              ref_key: "canvasRef",
              ref: E,
              concepts: a.concepts,
              edges: a.edges,
              "visible-ids": e.value,
              colors: j.value,
              "selected-id": a.selectedId || null,
              "highlight-ids": r(U),
              onSelect: i[7] || (i[7] = (m) => o("select", m || "")),
              onScale: i[8] || (i[8] = (m) => P.value = m),
              onNodeContext: qe,
              onNodeDblclick: F
            }, null, 8, ["concepts", "edges", "visible-ids", "colors", "selected-id", "highlight-ids"]),
            n("div", Ta, [
              y(ga),
              y(Ca, {
                level: ce.value,
                "max-level": ae.value,
                "concepts-only": fe.value,
                "hidden-count": de.value.size,
                focused: !!G.value,
                "onUpdate:level": le,
                onToggleConcepts: i[9] || (i[9] = (m) => fe.value = !fe.value),
                onReset: c
              }, null, 8, ["level", "max-level", "concepts-only", "hidden-count", "focused"])
            ]),
            y(ha, {
              scale: P.value,
              onZoomIn: i[10] || (i[10] = (m) => E.value?.zoomBy(1.25)),
              onZoomOut: i[11] || (i[11] = (m) => E.value?.zoomBy(0.8)),
              onFit: i[12] || (i[12] = (m) => E.value?.fit())
            }, null, 8, ["scale"]),
            y(Qe, { name: "gx-ins-fade" }, {
              default: oe(() => [
                L.value ? (l(), f("div", Oa, [
                  n("button", {
                    class: "gx-focusbar-up",
                    title: `Back to ${A.value}`,
                    onClick: x
                  }, [
                    y(r(z), {
                      icon: "tabler:arrow-up",
                      "aria-hidden": "true"
                    })
                  ], 8, Ea),
                  y(r(z), {
                    class: "gx-focusbar-ic",
                    icon: "tabler:focus-2",
                    "aria-hidden": "true"
                  }),
                  n("span", Da, N(L.value.label || "concept"), 1),
                  n("button", {
                    class: "gx-focusbar-x",
                    title: "Show the whole graph",
                    onClick: g
                  }, [
                    y(r(z), {
                      icon: "tabler:x",
                      "aria-hidden": "true"
                    })
                  ])
                ])) : S("", !0)
              ]),
              _: 1
            }),
            y(Qe, { name: "gx-ins-fade" }, {
              default: oe(() => [
                Y.value ? (l(), te(ra, {
                  key: 0,
                  "kb-id": a.kbId,
                  concept: Y.value,
                  edges: b.value,
                  "label-of": Z,
                  "color-of": D,
                  "original-open": !!T.value,
                  onSelect: i[13] || (i[13] = (m) => d(m)),
                  onClose: i[14] || (i[14] = (m) => o("select", "")),
                  onOriginalAvailable: i[15] || (i[15] = (m) => $.value = m),
                  onToggleOriginal: J
                }, null, 8, ["kb-id", "concept", "edges", "original-open"])) : S("", !0)
              ]),
              _: 1
            }),
            y(Qe, { name: "gx-ins-fade" }, {
              default: oe(() => [
                re.value ? (l(), f("div", Na, [
                  y(r(z), {
                    icon: "tabler:plant-2",
                    "aria-hidden": "true"
                  }),
                  i[28] || (i[28] = n("span", null, "Add more content to grow the graph.", -1)),
                  n("button", {
                    class: "gx-sparse-cta",
                    onClick: i[16] || (i[16] = (m) => q.value = "add")
                  }, [
                    y(r(z), {
                      icon: "tabler:plus",
                      "aria-hidden": "true"
                    }),
                    i[27] || (i[27] = ee(" Add content ", -1))
                  ])
                ])) : S("", !0)
              ]),
              _: 1
            })
          ]))
        ]),
        _: 1
      })) : (l(), te(Xe, {
        key: 1,
        icon: "tabler:topology-star-3",
        title: "No concepts yet",
        hint: "Add documents to start building the concept graph — relationships are extracted automatically.",
        cta: "Add content",
        "cta-icon": "tabler:plus",
        onCta: i[17] || (i[17] = (m) => q.value = "add")
      })),
      y(r(ze), {
        open: q.value === "add",
        title: "Add content",
        icon: "tabler:plus",
        onClose: i[18] || (i[18] = (m) => q.value = null)
      }, {
        default: oe(() => [
          y(Tt, {
            "kb-id": a.kbId,
            noun: "document",
            onChanged: ke
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      y(r(ze), {
        open: q.value === "treatment",
        title: "Merge duplicate concepts",
        icon: "tabler:wand",
        onClose: i[21] || (i[21] = (m) => q.value = null)
      }, {
        default: oe(() => [
          n("div", Ba, [
            n("label", La, [
              Le(n("input", {
                type: "checkbox",
                "onUpdate:modelValue": i[19] || (i[19] = (m) => me.value = m)
              }, null, 512), [
                [Ft, me.value]
              ]),
              i[29] || (i[29] = n("span", null, "Automatically merge duplicate concepts after adding content", -1))
            ]),
            n("div", Pa, [
              i[30] || (i[30] = n("span", { class: "ap-label" }, "Model", -1)),
              n("wc-model-picker", {
                value: xe.value,
                capability: "generate",
                onSelect: Ue
              }, null, 40, Fa)
            ]),
            n("div", Aa, [
              i[31] || (i[31] = n("span", { class: "ap-label" }, [
                ee("Prompt "),
                n("span", { class: "ap-opt" }, "optional")
              ], -1)),
              Le(n("textarea", {
                "onUpdate:modelValue": i[20] || (i[20] = (m) => pe.value = m),
                rows: "3",
                class: "ap-textarea",
                placeholder: "Extra rules for merging duplicate concepts…"
              }, null, 512), [
                [Je, pe.value]
              ])
            ]),
            n("div", Ua, [
              y(r(Ee), {
                variant: "soft",
                disabled: ge.value,
                onClick: Te
              }, {
                default: oe(() => [...i[32] || (i[32] = [
                  ee("Save", -1)
                ])]),
                _: 1
              }, 8, ["disabled"]),
              y(r(Ee), {
                variant: "primary",
                disabled: ge.value,
                onClick: Ae
              }, {
                default: oe(() => [...i[33] || (i[33] = [
                  ee("Run now", -1)
                ])]),
                _: 1
              }, 8, ["disabled"])
            ]),
            i[34] || (i[34] = n("p", { class: "gx-treat-hint" }, "Merges concepts with the same or very similar meanings. Run it here, or enable automatic merging after adding content.", -1))
          ])
        ]),
        _: 1
      }, 8, ["open"]),
      y(r(ze), {
        open: !!Re.value,
        title: et.value,
        icon: "tabler:sitemap",
        onClose: i[23] || (i[23] = (m) => Re.value = "")
      }, {
        default: oe(() => [
          Re.value ? (l(), te(Ot, {
            key: 0,
            "kb-id": a.kbId,
            mode: Re.value,
            target: Fe.value,
            concepts: a.concepts,
            edges: a.edges,
            onSaved: tt,
            onClose: i[22] || (i[22] = (m) => Re.value = "")
          }, null, 8, ["kb-id", "mode", "target", "concepts", "edges"])) : S("", !0)
        ]),
        _: 1
      }, 8, ["open", "title"]),
      y(r(sn), {
        contained: "",
        open: !!T.value,
        title: T.value?.title || Y.value?.label || "",
        "content-type": T.value?.contentType || "",
        "source-url": T.value?.sourceUrl || "",
        onClose: i[24] || (i[24] = (m) => T.value = null)
      }, null, 8, ["open", "title", "content-type", "source-url"]),
      y(ut, {
        open: W.value.open,
        x: W.value.x,
        y: W.value.y,
        items: Oe.value,
        onPick: Ve,
        onClose: i[25] || (i[25] = (m) => W.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"])
    ], 6));
  }
}), Wa = { class: "kb-page" }, Va = ["disabled"], Ha = "kb10:wiki:view", Ka = /* @__PURE__ */ _e({
  __name: "KbWiki",
  setup(a) {
    const p = At(), t = Ut(), o = C(() => p.value.config?.kb_id || ""), s = C(() => p.value.config?.route || "");
    let u = !1;
    function O() {
      const F = p.value.config?.view;
      return F === "graph" || F === "wiki" ? F : localStorage.getItem(Ha) === "graph" ? "graph" : "wiki";
    }
    const w = R(O());
    he(() => p.value.config?.view, (F) => {
      (F === "graph" || F === "wiki") && F !== w.value && (w.value = F);
    });
    const E = R(!1), P = R(""), U = R(""), B = R([]), Y = R([]), K = R(""), Z = R(null), j = R(!1), D = C(() => {
      const F = Z.value;
      return F ? F.error ? `Graph enrichment failed: ${F.error}` : F.agent_missing ? F.agent_error || "The configured enrichment agent is unavailable; documents fall back to default placement." : "" : "";
    }), X = C(() => !!Z.value?.error);
    async function k() {
      if (!(!o.value || j.value)) {
        j.value = !0;
        try {
          await Ie.post(`/api/v1/kb10/${o.value}/enrichment`), Z.value = null;
        } catch (F) {
          Ne.handleError(F?.response?.status === 401 ? "auth-expired" : "other", F);
        } finally {
          j.value = !1;
        }
      }
    }
    const h = C(() => {
      const F = /* @__PURE__ */ new Map();
      for (const x of B.value) F.set(x.id, x);
      return F;
    }), _ = C(() => Mt(B.value, Y.value)[0]?.concept.id || "");
    let I = 0, V = !1;
    async function ae(F = !1) {
      const x = o.value;
      if (!x || V) return;
      const A = ++I;
      F || (E.value = !0), P.value = "";
      try {
        const { data: g } = await Ie.get(`/api/v1/kb10/${x}/graph?include_indexing=true`);
        if (A !== I || o.value !== x) return;
        if (g?.success) {
          B.value = g.nodes || [], Y.value = g.edges || [], U.value = ln(g.pending_source);
          const c = g.enrichment || {};
          Z.value = c.error || c.agent_missing ? c : null, K.value && !h.value.has(K.value) && (K.value = ""), K.value || (s.value && h.value.has(s.value) ? ve(s.value) : w.value === "wiki" && _.value && (u = !0, K.value = _.value, u = !1));
        } else
          P.value = g?.error && xt(g.error) ? kt : g?.error || "";
      } catch (g) {
        if (A !== I) return;
        const c = g?.response?.data?.error || g?.message || "could not load the knowledge base";
        P.value = xt(c) ? kt : c, Ne.handleError(g?.response?.status === 401 ? "auth-expired" : "other", g);
      } finally {
        A === I && !F && (E.value = !1);
      }
    }
    function ve(F) {
      if ((F || "") !== (K.value || "")) {
        if (!F) {
          K.value = "";
          return;
        }
        h.value.has(F) && (u = !0, K.value = F, u = !1);
      }
    }
    he(K, (F) => {
      u || t("navigate", F || "");
    }), he(s, (F) => ve(F));
    let ce = null;
    function de() {
      ce && (clearTimeout(ce), ce = null);
    }
    function G() {
      V || !o.value || (de(), ce = setTimeout(() => {
        ce = null, ae(!0);
      }, 400));
    }
    function fe() {
      V = !0, I++, de(), E.value = !1;
    }
    let le = null, M = 0;
    function H(F) {
      const x = ++M;
      if (V = !1, le && (le(), le = null), !F) return;
      const A = an(
        F,
        () => {
          x === M && G();
        },
        () => {
          x === M && fe();
        }
      );
      if (x !== M) {
        A && A();
        return;
      }
      le = A;
    }
    dt(() => {
      M++, de(), le && le();
    }), he(w, (F) => {
      F === "wiki" && !K.value && _.value && (u = !0, K.value = _.value, u = !1);
    }), he(o, (F) => {
      de(), K.value = "", U.value = "", H(F), ae();
    }, { immediate: !0 });
    function L(F) {
      F !== K.value && (K.value = F);
    }
    function ne() {
      o.value && t("kb-changed", { kb_id: o.value }), ae(!0);
    }
    function Q() {
      ae();
    }
    return (F, x) => (l(), f("div", Wa, [
      P.value ? (l(), te(r(at), {
        key: 0,
        tone: "info"
      }, {
        default: oe(() => [
          ee(N(P.value), 1)
        ]),
        _: 1
      })) : S("", !0),
      U.value ? (l(), te(r(at), {
        key: 1,
        role: "status"
      }, {
        default: oe(() => [
          ee(N(U.value), 1)
        ]),
        _: 1
      })) : S("", !0),
      D.value ? (l(), te(r(at), {
        key: 2,
        tone: "warn"
      }, {
        default: oe(() => [
          ee(N(D.value) + " ", 1),
          X.value ? (l(), f("button", {
            key: 0,
            type: "button",
            class: "kx-notice-action",
            disabled: j.value,
            onClick: k
          }, N(j.value ? "Retrying…" : "Retry"), 9, Va)) : S("", !0)
        ]),
        _: 1
      })) : S("", !0),
      E.value && !B.value.length ? (l(), te(r(pn), {
        key: 3,
        icon: w.value === "graph" ? "tabler:topology-star-3" : void 0,
        label: w.value === "graph" ? "Building the concept graph…" : void 0
      }, null, 8, ["icon", "label"])) : (l(), te(Qe, {
        key: 4,
        name: "kb-fade",
        mode: "out-in"
      }, {
        default: oe(() => [
          w.value === "wiki" ? (l(), te(bl, {
            key: "wiki",
            class: "kb-view",
            "kb-id": o.value,
            concepts: B.value,
            edges: Y.value,
            "selected-id": K.value,
            loading: E.value,
            onSelect: L,
            onChanged: ne,
            onReload: Q
          }, null, 8, ["kb-id", "concepts", "edges", "selected-id", "loading"])) : (l(), te(za, {
            key: "graph",
            class: "kb-view",
            "kb-id": o.value,
            concepts: B.value,
            edges: Y.value,
            "selected-id": K.value,
            loading: E.value,
            onSelect: L,
            onChanged: ne,
            onReload: Q
          }, null, 8, ["kb-id", "concepts", "edges", "selected-id", "loading"]))
        ]),
        _: 1
      }))
    ]));
  }
}), qa = {
  rootComponent: Ka
};
export {
  qa as mountConfig
};
