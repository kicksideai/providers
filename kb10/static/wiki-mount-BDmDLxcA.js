import { defineComponent as Be, openBlock as s, createElementBlock as p, createElementVNode as t, createVNode as $, unref as h, toDisplayString as _, createCommentVNode as L, ref as S, computed as B, onBeforeUnmount as Xe, normalizeClass as oe, Fragment as J, renderList as de, withModifiers as Ae, normalizeStyle as bt, renderSlot as at, createBlock as pe, withCtx as ae, createTextVNode as ne, watch as me, nextTick as wt, withDirectives as st, vModelText as Bt, defineAsyncComponent as Qt, onMounted as _t, createStaticVNode as Dt, Transition as Zt, vShow as Lt } from "vue";
import { Icon as O } from "@iconify/vue";
import { api as Ve, host as Je } from "@wippy-fe/proxy";
import { d as We, r as yt, e as Jt, h as Nt, u as qt, a as en, b as tn, n as it, k as nn, j as on, m as ht, o as an, l as sn, p as ln, c as rn, t as kt, _ as mt, f as cn, E as Rt, i as Et, s as un } from "./AddPanel.vue_vue_type_script_setup_true_lang-DtK0vF8l.js";
import { _ as qe } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
import { g as dn, f as pn, p as xt, a as lt, i as At, b as vn, c as gn, d as ot } from "./wikiCache-CbfVvyxJ.js";
import { u as fn, a as hn } from "./wc-runtime-CuuaQDIp.js";
const kn = { class: "kx-loading kx-loading-centered" }, mn = { class: "kx-loading-inner" }, wn = { key: 0 }, yn = /* @__PURE__ */ Be({
  __name: "KbLoading",
  props: {
    icon: { default: "tabler:loader-2" },
    label: {}
  },
  setup(w) {
    return (f, g) => (s(), p("div", kn, [
      t("div", mn, [
        $(h(O), {
          icon: w.icon,
          class: "spin",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        w.label ? (s(), p("span", wn, _(w.label), 1)) : L("", !0)
      ])
    ]));
  }
}), bn = { class: "wkt-root" }, _n = { class: "wkt-section" }, xn = {
  key: 0,
  class: "kx-rail-count"
}, $n = { class: "wkt-sec-label" }, Cn = {
  key: 0,
  class: "wkt-drop-hint"
}, In = {
  key: 0,
  class: "wkt-tree",
  role: "tree",
  "aria-label": "Wiki pages"
}, Mn = ["draggable", "onDragstart", "onDragover", "onDragleave", "onDrop", "onContextmenu"], Tn = ["aria-label", "onClick"], Sn = {
  key: 1,
  class: "wkt-chev-spacer",
  "aria-hidden": "true"
}, Pn = ["onMouseenter", "onClick"], Dn = { class: "wkt-title kx-cut" }, Ln = {
  key: 0,
  class: "wkt-live-dot",
  title: "Editing now"
}, Nn = ["title"], Rn = {
  key: 2,
  class: "wkt-row-acts"
}, En = ["onClick"], An = ["onClick"], Fn = {
  key: 1,
  class: "wkt-empty"
}, On = {
  key: 0,
  class: "wkt-section wkt-topics"
}, Gn = { class: "kx-rail-count" }, Wn = {
  key: 0,
  class: "wkt-topic-list"
}, Bn = ["onClick"], Hn = { class: "kx-cut" }, Un = {
  key: 0,
  class: "kx-rail-count"
}, Ft = /* @__PURE__ */ Be({
  __name: "WikiPageTree",
  props: {
    pages: {},
    topics: {},
    selectedPageId: {},
    activeTopicId: {},
    homeActive: { type: Boolean },
    canWrite: { type: Boolean }
  },
  emits: ["select-home", "select-page", "select-topic", "create-subpage", "reparent", "context", "prefetch-page"],
  setup(w, { emit: f }) {
    const g = w, o = f, r = S(/* @__PURE__ */ new Set()), l = S(!0), N = S(null), x = S(null), A = S(!1), M = B(() => {
      const E = /* @__PURE__ */ new Map();
      for (const C of g.pages) E.set(C.id, C);
      return E;
    }), k = B(() => {
      const E = /* @__PURE__ */ new Map(), C = (b, U) => b.is_home !== U.is_home ? b.is_home ? -1 : 1 : b.position !== U.position ? b.position - U.position : (b.title || "").localeCompare(U.title || "");
      for (const b of g.pages) {
        const U = b.parent_page_id && M.value.has(b.parent_page_id) ? b.parent_page_id : "", j = E.get(U) || [];
        j.push(b), E.set(U, j);
      }
      for (const b of E.values()) b.sort(C);
      return E;
    }), c = B(() => {
      const E = [], C = /* @__PURE__ */ new Set(), b = (j) => {
        for (const ee of k.value.get(j) || [])
          C.has(ee.id) || (C.add(ee.id), b(ee.id));
      }, U = (j, ee) => {
        const Ie = k.value.get(j) || [];
        for (const Q of Ie) {
          if (C.has(Q.id)) continue;
          C.add(Q.id);
          const Y = (k.value.get(Q.id) || []).length > 0, De = !r.value.has(Q.id);
          E.push({ page: Q, depth: ee, hasChildren: Y, expanded: De }), Y && (De ? U(Q.id, ee + 1) : b(Q.id));
        }
      };
      U("", 0);
      for (const j of g.pages)
        C.has(j.id) || E.push({ page: j, depth: 0, hasChildren: !1, expanded: !0 });
      return E;
    });
    function D(E) {
      const C = new Set(r.value);
      C.has(E) ? C.delete(E) : C.add(E), r.value = C;
    }
    function P(E, C) {
      let b = E;
      const U = /* @__PURE__ */ new Set();
      for (; b && !U.has(b); ) {
        if (b === C) return !0;
        U.add(b), b = M.value.get(b)?.parent_page_id;
      }
      return !1;
    }
    function v(E, C) {
      !g.canWrite || C.is_home || (N.value = C.id, E.dataTransfer && (E.dataTransfer.effectAllowed = "move", E.dataTransfer.setData("text/plain", C.id)));
    }
    function T(E, C) {
      !g.canWrite || !N.value || N.value === C.id || P(C.id, N.value) || (E.preventDefault(), x.value = C.id, A.value = !1);
    }
    function X(E, C) {
      E.preventDefault();
      const b = N.value || E.dataTransfer?.getData("text/plain") || "";
      G(), !(!b || b === C.id || P(C.id, b)) && o("reparent", { pageId: b, parentPageId: C.id });
    }
    function K(E) {
      !g.canWrite || !N.value || (E.preventDefault(), A.value = !0, x.value = null);
    }
    function I(E) {
      E.preventDefault();
      const C = N.value || E.dataTransfer?.getData("text/plain") || "";
      G(), C && o("reparent", { pageId: C, parentPageId: null });
    }
    function G() {
      N.value = null, x.value = null, A.value = !1;
    }
    let W = null;
    function Z(E) {
      W && clearTimeout(W), W = setTimeout(() => {
        W = null, o("prefetch-page", E);
      }, 140);
    }
    function ce() {
      W && (clearTimeout(W), W = null);
    }
    Xe(ce);
    function q(E, C) {
      const b = E.currentTarget.getBoundingClientRect();
      o("context", { page: C, x: b.right, y: b.bottom + 4 });
    }
    return (E, C) => (s(), p("div", bn, [
      t("div", _n, [
        t("button", {
          type: "button",
          class: oe(["kx-rail-item wkt-home-btn", { on: w.homeActive && !w.activeTopicId }]),
          onClick: C[0] || (C[0] = (b) => o("select-home"))
        }, [
          $(h(O), {
            icon: "tabler:home",
            "aria-hidden": "true"
          }),
          C[3] || (C[3] = t("span", { class: "kx-cut" }, "Home", -1)),
          w.pages.length ? (s(), p("span", xn, _(w.pages.length), 1)) : L("", !0)
        ], 2)
      ]),
      t("div", {
        class: oe(["wkt-section wkt-pages", { "drop-root": A.value }]),
        onDragover: K,
        onDragleave: C[1] || (C[1] = (b) => A.value = !1),
        onDrop: I
      }, [
        t("div", $n, [
          C[4] || (C[4] = t("span", null, "Pages", -1)),
          N.value ? (s(), p("span", Cn, "Drop to move to root")) : L("", !0)
        ]),
        c.value.length ? (s(), p("div", In, [
          (s(!0), p(J, null, de(c.value, (b) => (s(), p("div", {
            key: b.page.id,
            role: "treeitem",
            class: oe(["wkt-row", {
              active: !w.homeActive && w.selectedPageId === b.page.id,
              dragging: N.value === b.page.id,
              "drop-target": x.value === b.page.id
            }]),
            style: bt({ "--depth": b.depth }),
            draggable: w.canWrite && !b.page.is_home,
            onDragstart: (U) => v(U, b.page),
            onDragover: Ae((U) => T(U, b.page), ["stop"]),
            onDragleave: (U) => x.value === b.page.id ? x.value = null : void 0,
            onDrop: Ae((U) => X(U, b.page), ["stop"]),
            onDragend: G,
            onContextmenu: Ae((U) => q(U, b.page), ["prevent"])
          }, [
            b.hasChildren ? (s(), p("button", {
              key: 0,
              type: "button",
              class: "wkt-chev",
              "aria-label": b.expanded ? "Collapse subpages" : "Expand subpages",
              onClick: Ae((U) => D(b.page.id), ["stop"])
            }, [
              $(h(O), {
                icon: b.expanded ? "tabler:chevron-down" : "tabler:chevron-right",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, Tn)) : (s(), p("span", Sn)),
            t("button", {
              type: "button",
              class: "wkt-btn",
              onMouseenter: (U) => Z(b.page.id),
              onMouseleave: ce,
              onClick: (U) => o("select-page", b.page.id)
            }, [
              $(h(O), {
                icon: b.page.icon || (b.page.is_home ? "tabler:star" : "tabler:file-text"),
                class: "wkt-page-ic",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              t("span", Dn, _(b.page.title), 1),
              (b.page.active_editors || 0) > 0 ? (s(), p("span", Ln)) : (b.page.incoming_links || 0) > 0 ? (s(), p("span", {
                key: 1,
                class: "wkt-link-badge",
                title: `${b.page.incoming_links} incoming links`
              }, _(b.page.incoming_links), 9, Nn)) : L("", !0)
            ], 40, Pn),
            w.canWrite ? (s(), p("div", Rn, [
              t("button", {
                type: "button",
                class: "wkt-act",
                title: "Add subpage",
                "aria-label": "Add subpage",
                onClick: Ae((U) => o("create-subpage", b.page.id), ["stop"])
              }, [
                $(h(O), {
                  icon: "tabler:plus",
                  "aria-hidden": "true"
                })
              ], 8, En),
              t("button", {
                type: "button",
                class: "wkt-act",
                title: "Page actions",
                "aria-label": "Page actions",
                onClick: Ae((U) => q(U, b.page), ["stop"])
              }, [
                $(h(O), {
                  icon: "tabler:dots",
                  "aria-hidden": "true"
                })
              ], 8, An)
            ])) : L("", !0)
          ], 46, Mn))), 128))
        ])) : (s(), p("p", Fn, "No pages yet"))
      ], 34),
      w.topics.length ? (s(), p("div", On, [
        t("button", {
          type: "button",
          class: "wkt-sec-toggle",
          onClick: C[2] || (C[2] = (b) => l.value = !l.value)
        }, [
          $(h(O), {
            icon: l.value ? "tabler:chevron-down" : "tabler:chevron-right",
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          C[5] || (C[5] = t("span", null, "Topics", -1)),
          t("span", Gn, _(w.topics.length), 1)
        ]),
        l.value ? (s(), p("div", Wn, [
          (s(!0), p(J, null, de(w.topics, (b) => (s(), p("button", {
            key: b.id,
            type: "button",
            class: oe(["kx-rail-item wkt-topic-item", { on: w.activeTopicId === b.id }]),
            onClick: (U) => o("select-topic", b.id)
          }, [
            $(h(O), {
              icon: "tabler:topology-star-3",
              "aria-hidden": "true"
            }),
            t("span", Hn, _(b.label), 1),
            b.count ? (s(), p("span", Un, _(b.count), 1)) : L("", !0)
          ], 10, Bn))), 128))
        ])) : L("", !0)
      ])) : L("", !0)
    ]));
  }
}), Vn = { class: "doc-shell wkh-shell" }, zn = { class: "doc-bar" }, Kn = { class: "wkh-bar-title" }, Xn = { class: "doc-bar-title kx-cut" }, Yn = { class: "wkh-scroll" }, jn = {
  key: 0,
  class: "wkh-hero"
}, Qn = { class: "wkh-hero-main" }, Zn = { class: "wkh-hero-eyebrow" }, Jn = { class: "wkh-hero-title" }, qn = { class: "wkh-hero-desc" }, ei = { class: "wkh-hero-acts" }, ti = {
  key: 1,
  class: "wkh-topic-desc"
}, ni = {
  key: 2,
  class: "wkh-block"
}, ii = { class: "wkh-block-h" }, oi = { class: "wkh-cards" }, ai = ["onClick"], si = { class: "wkh-card-top" }, li = { class: "wkh-card-ic" }, ri = {
  key: 0,
  class: "wkh-card-links"
}, ci = { class: "wkh-card-title kx-cut" }, ui = {
  key: 0,
  class: "wkh-card-excerpt"
}, di = { class: "wkh-card-meta" }, pi = { key: 0 }, vi = { key: 1 }, gi = {
  key: 3,
  class: "wkh-block"
}, fi = { class: "wkh-block-h" }, hi = { class: "wkh-sections" }, ki = ["onClick"], mi = { class: "wkh-sec-chip" }, wi = { class: "kx-cut" }, yi = { class: "wkh-sec-page kx-cut" }, bi = { class: "wkh-sec-right" }, _i = { class: "wkh-sec-count" }, xi = { class: "wkh-block" }, $i = { class: "wkh-block-h wkh-table-head" }, Ci = {
  key: 0,
  class: "wkh-table"
}, Ii = ["onClick"], Mi = { class: "doc-row-name" }, Ti = { class: "kx-cut" }, Si = { class: "doc-quiet doc-wide doc-row-by kx-cut" }, Pi = { class: "kx-cut" }, Di = { class: "doc-quiet doc-wide wkh-row-links" }, Li = { class: "doc-quiet doc-right" }, Ni = {
  key: 1,
  class: "wkh-empty"
}, Ri = /* @__PURE__ */ Be({
  __name: "WikiHomeView",
  props: {
    title: {},
    description: {},
    homePage: {},
    pages: {},
    topics: {},
    topSections: {},
    totalLinks: {},
    activeTopicId: {},
    canWrite: { type: Boolean },
    creatingPage: { type: Boolean }
  },
  emits: ["open-page", "create-page", "upload", "open-graph", "clear-topic", "open-quick-search", "open-mobile-nav", "delete-page"],
  setup(w, { emit: f }) {
    const g = w, o = f, r = S(""), l = B(
      () => g.activeTopicId && g.topics.find((M) => M.id === g.activeTopicId) || null
    ), N = B(() => {
      let M = g.pages;
      g.activeTopicId && (M = M.filter((c) => (c.topics || []).some((D) => D.id === g.activeTopicId)));
      const k = r.value.trim().toLowerCase();
      return k && (M = M.filter(
        (c) => (c.title || "").toLowerCase().includes(k) || (c.excerpt || "").toLowerCase().includes(k) || (c.headings || []).some((D) => D.title.toLowerCase().includes(k))
      )), M;
    }), x = B(() => {
      const M = N.value.filter((k) => k.pinned || k.is_home);
      return M.length > 0 ? M.slice(0, 6) : N.value.slice(0, 4);
    }), A = B(
      () => [...N.value].sort((M, k) => {
        const c = M.updated_at || M.created_at || "";
        return (k.updated_at || k.created_at || "").localeCompare(c);
      })
    );
    return (M, k) => (s(), p("div", Vn, [
      t("div", zn, [
        $(h(We), {
          class: "doc-phone",
          icon: "tabler:menu-2",
          label: "Pages",
          onClick: k[0] || (k[0] = (c) => o("open-mobile-nav"))
        }),
        t("div", Kn, [
          t("h2", Xn, _(l.value ? l.value.label : w.title || "Wiki"), 1),
          l.value ? (s(), p("button", {
            key: 0,
            type: "button",
            class: "wkh-topic-clear",
            title: "Clear topic filter",
            onClick: k[1] || (k[1] = (c) => o("clear-topic"))
          }, [
            $(h(O), {
              icon: "tabler:x",
              "aria-hidden": "true"
            }),
            k[9] || (k[9] = t("span", null, "All pages", -1))
          ])) : L("", !0)
        ]),
        k[13] || (k[13] = t("span", { class: "doc-grow" }, null, -1)),
        t("button", {
          type: "button",
          class: "wkh-cmdk-btn doc-wide",
          "aria-label": "Quick search",
          onClick: k[2] || (k[2] = (c) => o("open-quick-search"))
        }, [
          $(h(O), {
            icon: "tabler:search",
            "aria-hidden": "true"
          }),
          k[10] || (k[10] = t("span", null, "Search pages & sections…", -1)),
          k[11] || (k[11] = t("kbd", null, "⌘K", -1))
        ]),
        at(M.$slots, "view-switch"),
        w.canWrite ? (s(), pe(h(We), {
          key: 0,
          icon: "tabler:upload",
          label: "Upload document",
          onClick: k[3] || (k[3] = (c) => o("upload"))
        })) : L("", !0),
        w.canWrite ? (s(), pe(h(qe), {
          key: 1,
          variant: "primary",
          icon: "tabler:plus",
          loading: w.creatingPage,
          disabled: w.creatingPage,
          onClick: k[4] || (k[4] = (c) => o("create-page"))
        }, {
          default: ae(() => [...k[12] || (k[12] = [
            ne("New page", -1)
          ])]),
          _: 1
        }, 8, ["loading", "disabled"])) : L("", !0)
      ]),
      t("div", Yn, [
        l.value ? l.value.description ? (s(), p("p", ti, _(l.value.description), 1)) : L("", !0) : (s(), p("section", jn, [
          t("div", Qn, [
            t("div", Zn, [
              $(h(O), {
                icon: "tabler:book-2",
                "aria-hidden": "true"
              }),
              t("span", null, _(w.pages.length) + " " + _(w.pages.length === 1 ? "page" : "pages"), 1),
              k[15] || (k[15] = t("span", {
                class: "wkh-dot",
                "aria-hidden": "true"
              }, "·", -1)),
              t("span", null, _(w.totalLinks) + " section " + _(w.totalLinks === 1 ? "link" : "links"), 1),
              w.topics.length ? (s(), p(J, { key: 0 }, [
                k[14] || (k[14] = t("span", {
                  class: "wkh-dot",
                  "aria-hidden": "true"
                }, "·", -1)),
                t("span", null, _(w.topics.length) + " " + _(w.topics.length === 1 ? "topic" : "topics"), 1)
              ], 64)) : L("", !0)
            ]),
            t("h1", Jn, _(w.homePage?.title || w.title || "Team Handbook"), 1),
            t("p", qn, _(w.homePage?.excerpt || w.description || "Living pages, linked sections, and team knowledge — edit any page collaboratively or inspect how sections connect in the Wiki Graph."), 1)
          ]),
          t("div", ei, [
            w.homePage ? (s(), pe(h(qe), {
              key: 0,
              variant: "soft",
              icon: "tabler:pencil",
              onClick: k[5] || (k[5] = (c) => o("open-page", { pageId: w.homePage.id }))
            }, {
              default: ae(() => [...k[16] || (k[16] = [
                ne("Edit home", -1)
              ])]),
              _: 1
            })) : L("", !0),
            $(h(qe), {
              variant: "ghost",
              icon: "tabler:topology-star-3",
              onClick: k[6] || (k[6] = (c) => o("open-graph"))
            }, {
              default: ae(() => [...k[17] || (k[17] = [
                ne("Explore graph", -1)
              ])]),
              _: 1
            })
          ])
        ])),
        x.value.length ? (s(), p("section", ni, [
          t("div", ii, [
            $(h(O), {
              icon: "tabler:pin",
              "aria-hidden": "true"
            }),
            t("h3", null, _(l.value ? "Pages in topic" : "Pinned pages"), 1)
          ]),
          t("div", oi, [
            (s(!0), p(J, null, de(x.value, (c) => (s(), p("button", {
              key: c.id,
              type: "button",
              class: "wkh-card",
              onClick: (D) => o("open-page", { pageId: c.id })
            }, [
              t("div", si, [
                t("span", li, [
                  $(h(O), {
                    icon: c.icon || (c.is_home ? "tabler:home" : "tabler:file-text"),
                    "aria-hidden": "true"
                  }, null, 8, ["icon"])
                ]),
                (c.incoming_links || 0) > 0 ? (s(), p("span", ri, [
                  $(h(O), {
                    icon: "tabler:link",
                    "aria-hidden": "true"
                  }),
                  ne(" " + _(c.incoming_links), 1)
                ])) : L("", !0),
                $(h(O), {
                  icon: "tabler:arrow-up-right",
                  class: "wkh-card-go",
                  "aria-hidden": "true"
                })
              ]),
              t("span", ci, _(c.title), 1),
              c.excerpt ? (s(), p("span", ui, _(c.excerpt), 1)) : L("", !0),
              t("div", di, [
                c.headings?.length ? (s(), p("span", pi, _(c.headings.length) + " " + _(c.headings.length === 1 ? "section" : "sections"), 1)) : L("", !0),
                c.updated_at || c.created_at ? (s(), p("span", vi, _(h(yt)(c.updated_at || c.created_at)), 1)) : L("", !0)
              ])
            ], 8, ai))), 128))
          ])
        ])) : L("", !0),
        w.topSections.length && !l.value ? (s(), p("section", gi, [
          t("div", fi, [
            $(h(O), {
              icon: "tabler:hash",
              "aria-hidden": "true"
            }),
            k[19] || (k[19] = t("h3", null, "Most connected sections", -1)),
            t("button", {
              type: "button",
              class: "wkh-link-more",
              onClick: k[7] || (k[7] = (c) => o("open-graph"))
            }, [
              k[18] || (k[18] = t("span", null, "Inspect in Graph", -1)),
              $(h(O), {
                icon: "tabler:arrow-right",
                "aria-hidden": "true"
              })
            ])
          ]),
          t("div", hi, [
            (s(!0), p(J, null, de(w.topSections, (c) => (s(), p("div", {
              key: `${c.page_id}#${c.section_slug}`,
              class: "wkh-sec-card"
            }, [
              t("button", {
                type: "button",
                class: "wkh-sec-main",
                onClick: (D) => o("open-page", { pageId: c.page_id, sectionSlug: c.section_slug })
              }, [
                t("span", mi, [
                  $(h(O), {
                    icon: "tabler:hash",
                    "aria-hidden": "true"
                  }),
                  t("span", wi, _(c.section_title), 1)
                ]),
                t("span", yi, _(c.page_title), 1)
              ], 8, ki),
              t("div", bi, [
                t("span", _i, _(c.link_count) + " " + _(c.link_count === 1 ? "link" : "links"), 1),
                $(h(We), {
                  icon: "tabler:topology-star-3",
                  label: "View section in graph",
                  size: "sm",
                  onClick: (D) => o("open-graph", `sec:${c.page_id}#${c.section_slug}`)
                }, null, 8, ["onClick"])
              ])
            ]))), 128))
          ])
        ])) : L("", !0),
        t("section", xi, [
          t("div", $i, [
            $(h(O), {
              icon: "tabler:clock",
              "aria-hidden": "true"
            }),
            k[20] || (k[20] = t("h3", null, "Recently updated", -1)),
            $(h(Jt), {
              modelValue: r.value,
              "onUpdate:modelValue": k[8] || (k[8] = (c) => r.value = c),
              class: "wkh-inline-filter",
              placeholder: "Filter pages…"
            }, null, 8, ["modelValue"])
          ]),
          A.value.length ? (s(), p("div", Ci, [
            k[21] || (k[21] = t("div", { class: "doc-row doc-row-head wkh-row" }, [
              t("span"),
              t("span", null, "Page"),
              t("span", { class: "doc-wide" }, "Last change by"),
              t("span", { class: "doc-wide" }, "Links"),
              t("span", { class: "doc-right" }, "Changed")
            ], -1)),
            (s(!0), p(J, null, de(A.value, (c) => (s(), p("div", {
              key: c.id,
              class: "doc-row doc-row-clickable wkh-row",
              "data-testid": "wiki-home-page-row",
              onClick: (D) => o("open-page", { pageId: c.id })
            }, [
              $(h(O), {
                icon: c.icon || (c.is_home ? "tabler:home" : "tabler:file-text"),
                class: "doc-row-icon",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              t("div", Mi, [
                t("span", Ti, _(c.title), 1),
                (c.active_editors || 0) > 0 ? (s(), pe(h(Nt), {
                  key: 0,
                  severity: "success",
                  dot: ""
                }, {
                  default: ae(() => [
                    ne(_(c.active_editors) + " editing ", 1)
                  ]),
                  _: 2
                }, 1024)) : L("", !0),
                (c.pending_suggestions || 0) > 0 ? (s(), pe(h(Nt), {
                  key: 1,
                  severity: "info"
                }, {
                  default: ae(() => [
                    ne(_(c.pending_suggestions) + " new ", 1)
                  ]),
                  _: 2
                }, 1024)) : L("", !0)
              ]),
              t("span", Si, [
                c.last_editor_kind === "agent" ? (s(), pe(h(O), {
                  key: 0,
                  icon: "tabler:robot",
                  "aria-hidden": "true"
                })) : L("", !0),
                t("span", Pi, _(c.last_editor_name || "—"), 1)
              ]),
              t("span", Di, [
                (c.incoming_links || 0) + (c.outgoing_links || 0) > 0 ? (s(), p(J, { key: 0 }, [
                  $(h(O), {
                    icon: "tabler:link",
                    "aria-hidden": "true"
                  }),
                  ne(" " + _((c.incoming_links || 0) + (c.outgoing_links || 0)), 1)
                ], 64)) : (s(), p(J, { key: 1 }, [
                  ne("—")
                ], 64))
              ]),
              t("span", Li, _(h(yt)(c.updated_at || c.created_at)), 1)
            ], 8, Ii))), 128))
          ])) : (s(), p("p", Ni, "No pages match your filter."))
        ])
      ])
    ]));
  }
}), Ei = { class: "wkr-rail" }, Ai = {
  key: 0,
  class: "wkr-sec"
}, Fi = {
  class: "wkr-toc",
  "aria-label": "On this page"
}, Oi = ["onClick"], Gi = { class: "kx-cut" }, Wi = { class: "wkr-sec" }, Bi = { class: "wkr-sec-h" }, Hi = { class: "wkr-minimap" }, Ui = ["aria-label"], Vi = ["x2", "y2"], zi = ["onMouseenter", "onClick"], Ki = ["cx", "cy"], Xi = ["x", "y"], Yi = {
  x: "118",
  y: "81",
  "text-anchor": "middle",
  class: "wkr-mm-center-lbl"
}, ji = {
  key: 0,
  class: "wkr-mm-hint"
}, Qi = { class: "wkr-sec" }, Zi = { class: "wkr-sec-h" }, Ji = { class: "wkr-count" }, qi = {
  key: 0,
  class: "wkr-backlinks"
}, eo = ["onMouseenter", "onClick"], to = { class: "wkr-bl-head" }, no = { class: "kx-cut" }, io = {
  key: 0,
  class: "wkr-sec-pill"
}, oo = { class: "kx-cut" }, ao = {
  key: 1,
  class: "wkr-bl-snippet"
}, so = {
  key: 1,
  class: "wkr-quiet"
}, lo = {
  key: 1,
  class: "wkr-sec"
}, ro = { class: "wkr-sec-h" }, co = { class: "wkr-count" }, uo = { class: "wkr-outlinks" }, po = ["onMouseenter", "onClick"], vo = { class: "kx-cut" }, go = {
  key: 2,
  class: "wkr-sec"
}, fo = { class: "wkr-topics" }, ho = ["onClick"], ko = { class: "kx-cut" }, Ot = /* @__PURE__ */ Be({
  __name: "WikiRightRail",
  props: {
    kbId: {},
    pageId: {},
    pageTitle: {},
    headings: {},
    activeHeading: {},
    fallbackTopics: {},
    refreshNonce: {}
  },
  emits: ["scroll-heading", "open-page", "open-graph", "select-topic"],
  setup(w, { emit: f }) {
    const g = w, o = f, r = S({
      incoming: [],
      outgoing: [],
      topics: [],
      local_graph: { center_id: "", neighbors: [] }
    }), l = S(!1);
    let N = 0, x = g.refreshNonce;
    async function A(D = !1) {
      if (!g.kbId || !g.pageId) return;
      const P = ++N, v = dn(g.kbId, g.pageId, -1);
      v && (r.value = v), l.value = !v;
      try {
        const T = await pn(g.kbId, g.pageId, {
          force: D,
          fallbackTopics: g.fallbackTopics
        });
        P === N && (r.value = T);
      } finally {
        P === N && (l.value = !1);
      }
    }
    function M(D) {
      !g.kbId || !D || D === g.pageId || (xt(g.kbId, D), lt(g.kbId, D));
    }
    me(
      () => [g.kbId, g.pageId, g.refreshNonce],
      ([, , D]) => {
        const P = D !== x;
        x = D, A(P);
      },
      { immediate: !0 }
    );
    const k = B(
      () => r.value.topics.length ? r.value.topics : g.fallbackTopics || []
    ), c = B(() => {
      const D = (r.value.local_graph?.neighbors || []).slice(0, 7), P = 118, v = 62, T = 80, X = 42;
      return D.map((K, I) => {
        const G = -Math.PI / 2 + I / Math.max(D.length, 1) * Math.PI * 2;
        return {
          ...K,
          x: Math.round(P + Math.cos(G) * T),
          y: Math.round(v + Math.sin(G) * X),
          short: (K.title || "").length > 15 ? `${(K.title || "").slice(0, 14)}…` : K.title || ""
        };
      });
    });
    return (D, P) => (s(), p("div", Ei, [
      w.headings.length ? (s(), p("section", Ai, [
        P[2] || (P[2] = t("div", { class: "wkr-sec-h" }, "On this page", -1)),
        t("nav", Fi, [
          (s(!0), p(J, null, de(w.headings, (v) => (s(), p("button", {
            key: v.slug,
            type: "button",
            class: oe(["wkr-toc-item", { on: w.activeHeading === v.slug, [`lvl-${v.level}`]: !0 }]),
            onClick: (T) => o("scroll-heading", v.slug)
          }, [
            t("span", Gi, _(v.title), 1)
          ], 10, Oi))), 128))
        ])
      ])) : L("", !0),
      t("section", Wi, [
        t("div", Bi, [
          P[4] || (P[4] = t("span", null, "Local graph", -1)),
          t("button", {
            type: "button",
            class: "wkr-sec-act",
            onClick: P[0] || (P[0] = (v) => o("open-graph", w.pageId))
          }, [
            P[3] || (P[3] = t("span", null, "Full graph", -1)),
            $(h(O), {
              icon: "tabler:arrow-up-right",
              "aria-hidden": "true"
            })
          ])
        ]),
        t("div", Hi, [
          (s(), p("svg", {
            viewBox: "0 0 236 124",
            class: "wkr-minimap-svg",
            role: "img",
            "aria-label": `Connections for ${w.pageTitle}`
          }, [
            t("g", null, [
              (s(!0), p(J, null, de(c.value, (v) => (s(), p("line", {
                key: `l:${v.id}`,
                x1: "118",
                y1: "62",
                x2: v.x,
                y2: v.y,
                class: oe(["wkr-mm-edge", v.direction])
              }, null, 10, Vi))), 128))
            ]),
            (s(!0), p(J, null, de(c.value, (v) => (s(), p("g", {
              key: v.id,
              class: "wkr-mm-node",
              onMouseenter: (T) => M(v.id),
              onClick: (T) => o("open-page", { pageId: v.id })
            }, [
              t("circle", {
                cx: v.x,
                cy: v.y,
                r: "5",
                class: oe(v.direction)
              }, null, 10, Ki),
              t("text", {
                x: v.x,
                y: v.y > 62 ? v.y + 13 : v.y - 8,
                "text-anchor": "middle",
                class: "wkr-mm-lbl"
              }, _(v.short), 9, Xi)
            ], 40, zi))), 128)),
            t("g", {
              class: "wkr-mm-center",
              role: "button",
              tabindex: "0",
              onClick: P[1] || (P[1] = (v) => o("open-graph", w.pageId))
            }, [
              P[5] || (P[5] = t("title", null, "Focus this page in the full graph", -1)),
              P[6] || (P[6] = t("circle", {
                cx: "118",
                cy: "62",
                r: "8"
              }, null, -1)),
              t("text", Yi, _(w.pageTitle.length > 18 ? w.pageTitle.slice(0, 17) + "…" : w.pageTitle), 1)
            ])
          ], 8, Ui)),
          !l.value && !c.value.length ? (s(), p("p", ji, [...P[7] || (P[7] = [
            ne(" Type ", -1),
            t("code", null, "[[", -1),
            ne(" to link a page or section ", -1)
          ])])) : L("", !0)
        ])
      ]),
      t("section", Qi, [
        t("div", Zi, [
          P[8] || (P[8] = t("span", null, "Linked from", -1)),
          t("span", Ji, _(r.value.incoming.length), 1)
        ]),
        r.value.incoming.length ? (s(), p("div", qi, [
          (s(!0), p(J, null, de(r.value.incoming, (v) => (s(), p("button", {
            key: v.id,
            type: "button",
            class: "wkr-bl-card",
            onMouseenter: (T) => M(v.page_id),
            onClick: (T) => o("open-page", { pageId: v.page_id, sectionSlug: v.from_section_slug || void 0 })
          }, [
            t("div", to, [
              $(h(O), {
                icon: "tabler:corner-down-right",
                "aria-hidden": "true"
              }),
              t("b", no, _(v.page_title), 1)
            ]),
            v.to_section_title || v.to_section_slug ? (s(), p("span", io, [
              $(h(O), {
                icon: "tabler:hash",
                "aria-hidden": "true"
              }),
              t("span", oo, _(v.to_section_title || v.to_section_slug), 1)
            ])) : L("", !0),
            v.context_snippet ? (s(), p("p", ao, _(v.context_snippet), 1)) : L("", !0)
          ], 40, eo))), 128))
        ])) : (s(), p("p", so, "No pages link here yet."))
      ]),
      r.value.outgoing.length ? (s(), p("section", lo, [
        t("div", ro, [
          P[9] || (P[9] = t("span", null, "Links to", -1)),
          t("span", co, _(r.value.outgoing.length), 1)
        ]),
        t("div", uo, [
          (s(!0), p(J, null, de(r.value.outgoing, (v) => (s(), p("button", {
            key: v.id,
            type: "button",
            class: "wkr-out-pill",
            onMouseenter: (T) => M(v.page_id),
            onClick: (T) => o("open-page", { pageId: v.page_id, sectionSlug: v.to_section_slug || void 0 })
          }, [
            $(h(O), {
              icon: v.to_section_slug ? "tabler:hash" : "tabler:file-text",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            t("span", vo, [
              ne(_(v.page_title), 1),
              v.to_section_title || v.to_section_slug ? (s(), p(J, { key: 0 }, [
                ne(" · " + _(v.to_section_title || v.to_section_slug), 1)
              ], 64)) : L("", !0)
            ])
          ], 40, po))), 128))
        ])
      ])) : L("", !0),
      k.value.length ? (s(), p("section", go, [
        P[10] || (P[10] = t("div", { class: "wkr-sec-h" }, "Topics", -1)),
        t("div", fo, [
          (s(!0), p(J, null, de(k.value, (v) => (s(), p("button", {
            key: v.id,
            type: "button",
            class: "wkr-topic-chip",
            onClick: (T) => o("select-topic", v.id)
          }, [
            $(h(O), {
              icon: "tabler:topology-star-3",
              "aria-hidden": "true"
            }),
            t("span", ko, _(v.label), 1)
          ], 8, ho))), 128))
        ])
      ])) : L("", !0)
    ]));
  }
}), mo = { class: "wkq-input-row" }, wo = {
  class: "wkq-list",
  role: "listbox"
}, yo = ["aria-selected", "onMouseenter", "onClick"], bo = { class: "wkq-item-body" }, _o = { class: "kx-cut" }, xo = { class: "doc-quiet kx-cut" }, $o = { class: "wkq-item-tag" }, Co = {
  key: 0,
  class: "wkq-empty"
}, Io = { class: "wkq-foot" }, Mo = /* @__PURE__ */ Be({
  __name: "WikiQuickSearch",
  props: {
    kbId: {},
    open: { type: Boolean },
    pages: {},
    topics: {}
  },
  emits: ["close", "open-page", "select-topic", "open-semantic-search"],
  setup(w, { emit: f }) {
    const g = w, o = f, r = S(""), l = S(0), N = S(null), x = S([]);
    let A = 0, M = null;
    function k() {
      M && (clearTimeout(M), M = null);
    }
    me(() => g.open, (v) => {
      v ? (r.value = "", l.value = 0, wt(() => N.value?.focus())) : k();
    }), me(r, (v) => {
      if (l.value = 0, k(), !g.open || !g.kbId) return;
      const T = v.trim();
      if (!T) {
        x.value = [];
        return;
      }
      const X = ++A;
      M = setTimeout(() => {
        M = null, Ve.get(`/api/v1/kb10/${encodeURIComponent(g.kbId)}/wiki/links/search?q=${encodeURIComponent(T)}&limit=20`).then(({ data: K }) => {
          X === A && K?.success && Array.isArray(K.items) && (x.value = K.items);
        }).catch(() => {
        });
      }, 150);
    }), Xe(k);
    const c = B(() => {
      const v = r.value.trim().toLowerCase(), T = [], X = /* @__PURE__ */ new Set(), K = (I) => {
        const G = `${I.kind}:${I.node_id}:${I.section_slug || ""}`;
        X.has(G) || (X.add(G), T.push({
          key: G,
          kind: I.kind,
          id: I.node_id,
          title: I.title,
          subtitle: I.kind === "section" && I.parent_title ? `Section in ${I.parent_title}` : "Wiki page",
          sectionSlug: I.section_slug,
          icon: I.kind === "section" ? "tabler:hash" : I.icon || "tabler:file-text"
        }));
      };
      if (x.value.length && v)
        for (const I of x.value) K(I);
      for (const I of g.pages) {
        (!v || I.title.toLowerCase().includes(v) || (I.excerpt || "").toLowerCase().includes(v)) && K({ kind: "page", node_id: I.id, title: I.title, icon: I.icon });
        for (const G of I.headings || [])
          (!v || `${I.title} ${G.title}`.toLowerCase().includes(v)) && K({
            kind: "section",
            node_id: I.id,
            title: G.title,
            parent_title: I.title,
            section_slug: G.slug,
            section_title: G.title
          });
        if (T.length >= 24) break;
      }
      for (const I of g.topics)
        (!v || I.label.toLowerCase().includes(v)) && T.push({
          key: `topic:${I.id}`,
          kind: "topic",
          id: I.id,
          title: I.label,
          subtitle: `Topic · ${I.count || 0} pages`,
          icon: "tabler:topology-star-3"
        });
      return T.slice(0, 20);
    });
    function D(v) {
      v.kind === "topic" ? o("select-topic", v.id) : o("open-page", { pageId: v.id, sectionSlug: v.sectionSlug }), o("close");
    }
    function P(v) {
      v.key === "Escape" ? o("close") : v.key === "ArrowDown" && c.value.length ? (v.preventDefault(), l.value = (l.value + 1) % c.value.length) : v.key === "ArrowUp" && c.value.length ? (v.preventDefault(), l.value = (l.value - 1 + c.value.length) % c.value.length) : v.key === "Enter" && c.value[l.value] && (v.preventDefault(), D(c.value[l.value]));
    }
    return (v, T) => w.open ? (s(), p("div", {
      key: 0,
      class: "wkq-backdrop",
      onMousedown: T[2] || (T[2] = Ae((X) => o("close"), ["self"]))
    }, [
      t("div", {
        class: "wkq-modal",
        role: "dialog",
        "aria-modal": "true",
        "aria-label": "Quick search",
        onKeydown: P
      }, [
        t("div", mo, [
          $(h(O), {
            icon: "tabler:search",
            class: "wkq-ic",
            "aria-hidden": "true"
          }),
          st(t("input", {
            ref_key: "inputRef",
            ref: N,
            "onUpdate:modelValue": T[0] || (T[0] = (X) => r.value = X),
            type: "text",
            class: "wkq-input",
            placeholder: "Jump to page, # section, or topic…"
          }, null, 512), [
            [Bt, r.value]
          ]),
          T[3] || (T[3] = t("kbd", { class: "wkq-esc" }, "ESC", -1))
        ]),
        t("div", wo, [
          (s(!0), p(J, null, de(c.value, (X, K) => (s(), p("button", {
            key: X.key,
            type: "button",
            role: "option",
            class: oe(["wkq-item", { on: K === l.value, [X.kind]: !0 }]),
            "aria-selected": K === l.value,
            onMouseenter: (I) => l.value = K,
            onClick: (I) => D(X)
          }, [
            t("span", {
              class: oe(["wkq-item-ic", X.kind])
            }, [
              $(h(O), {
                icon: X.icon,
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 2),
            t("span", bo, [
              t("b", _o, _(X.title), 1),
              t("span", xo, _(X.subtitle), 1)
            ]),
            t("span", $o, _(X.kind), 1)
          ], 42, yo))), 128)),
          c.value.length ? L("", !0) : (s(), p("div", Co, " No matching pages, sections, or topics. "))
        ]),
        t("div", Io, [
          t("button", {
            type: "button",
            class: "wkq-semantic-btn",
            onClick: T[1] || (T[1] = (X) => {
              o("open-semantic-search", r.value), o("close");
            })
          }, [
            $(h(O), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            T[4] || (T[4] = t("span", null, "Full semantic search & Ask AI", -1))
          ])
        ])
      ], 32)
    ], 32)) : L("", !0);
  }
}), Ht = "kb10:wiki:navWidth", To = 220, So = 560;
function Ut(w) {
  return Math.max(To, Math.min(So, w));
}
function Po() {
  const w = Number(localStorage.getItem(Ht));
  return Number.isFinite(w) && w > 0 ? Ut(w) : 300;
}
function Do() {
  const w = S(Po()), f = S(null), g = S(!1);
  function o(N) {
    const x = f.value;
    if (!x) return;
    const A = x.getBoundingClientRect();
    w.value = Ut(N.clientX - A.left);
  }
  function r() {
    g.value = !1, window.removeEventListener("pointermove", o), window.removeEventListener("pointerup", r), localStorage.setItem(Ht, String(Math.round(w.value)));
  }
  function l(N) {
    N.preventDefault(), g.value = !0, window.addEventListener("pointermove", o), window.addEventListener("pointerup", r);
  }
  return Xe(r), { navWidth: w, railRef: f, navDragging: g, onStart: l };
}
const Lo = {
  key: 0,
  class: "kx-main-scroll"
}, No = ["title"], Ro = { class: "doc-wide" }, Eo = /* @__PURE__ */ Be({
  __name: "WikiView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    wikiTree: { default: null },
    selectedId: {},
    targetSection: { default: "" },
    activeTopicId: { default: "" },
    openedFromGraph: { type: Boolean, default: !1 },
    active: { type: Boolean, default: !0 },
    kbDeleted: { type: Boolean, default: !1 },
    connectionsNonce: { default: 0 },
    loading: { type: Boolean }
  },
  emits: ["select", "update:activeTopicId", "open-graph", "changed", "reload"],
  setup(w, { emit: f }) {
    const g = Qt(() => import("./TiptapDocWorkspace-GLAGKMP0.js")), o = w, r = f, { navWidth: l, railRef: N, navDragging: x, onStart: A } = Do(), { canWrite: M } = qt(() => o.kbId), k = B(() => o.concepts.find((d) => d.is_root) || null), c = B(() => {
      if (o.wikiTree && Array.isArray(o.wikiTree.pages)) return o.wikiTree.pages;
      const d = /* @__PURE__ */ new Map();
      for (const u of o.concepts)
        u.node_type !== "document" && u.node_type !== "section" && !u.is_root && d.set(u.id, u.label || u.id.slice(0, 8));
      const a = /* @__PURE__ */ new Map();
      for (const u of o.edges)
        if (u.edge_type === "categorized_as" && d.has(u.to_node_id)) {
          const Ne = a.get(u.from_node_id) || [];
          Ne.push({ id: u.to_node_id, label: d.get(u.to_node_id) }), a.set(u.from_node_id, Ne);
        }
      return o.concepts.filter((u) => u.node_type === "document").map((u, Ne) => ({
        id: u.id,
        title: u.label || "Untitled page",
        parent_page_id: u.parent_page_id || null,
        position: Ne,
        icon: "",
        is_home: !!u.is_home,
        pinned: !!u.pinned,
        excerpt: u.description || "",
        headings: u.headings || [],
        topics: u.topics || a.get(u.id) || [],
        incoming_links: u.incoming_links || 0,
        outgoing_links: u.outgoing_links || 0,
        metadata: { title: u.label || "Untitled page" }
      }));
    }), D = B(() => o.wikiTree && Array.isArray(o.wikiTree.topics) ? o.wikiTree.topics : o.concepts.filter((d) => d.node_type !== "document" && d.node_type !== "section" && !d.is_root).map((d) => ({
      id: d.id,
      label: d.label || d.id.slice(0, 8),
      description: d.description || "",
      count: d.document_count || 0
    }))), P = B(() => o.wikiTree?.top_sections || []), v = B(() => o.wikiTree?.total_links || 0), T = B(() => o.wikiTree?.home || c.value.find((d) => d.is_home) || null), X = B(() => k.value?.label || "Wiki"), K = B(() => o.wikiTree?.description || k.value?.description || ""), I = B(() => {
      const d = /* @__PURE__ */ new Map();
      for (const a of c.value) d.set(a.id, a);
      return d;
    }), G = S(null), W = S(!1), Z = S(o.activeTopicId || ""), ce = S(o.targetSection || ""), q = S(!1), E = S(!1), C = S(!1), b = S(!1), U = S(""), j = S(0), ee = S(null), Ie = S([]), Q = S("");
    me(() => o.activeTopicId, (d) => {
      d !== void 0 && d !== Z.value && (Z.value = d);
    });
    function te(d) {
      Z.value = d, r("update:activeTopicId", d);
    }
    const Y = B(() => new Set(o.concepts.map((d) => d.id))), De = B(() => {
      const d = se.value?.id;
      if (!d) return Z.value || "";
      const a = Q.value || ce.value;
      if (a) {
        const u = `sec:${d}#${a}`;
        if (Y.value.has(u)) return u;
      }
      return d;
    });
    function we(d) {
      !o.kbId || !d || d === se.value?.id || (xt(o.kbId, d), lt(o.kbId, d));
    }
    me(() => o.targetSection, (d) => {
      d && (ce.value = d);
    });
    const fe = B(() => o.selectedId && I.value.has(o.selectedId) && I.value.get(o.selectedId) || null), se = B(() => {
      if (G.value) return G.value;
      const d = fe.value;
      return d ? {
        id: d.id,
        node_type: "document",
        content_type: d.content_type || "text/markdown",
        metadata: d.metadata || { title: d.title },
        external_id: d.external_id,
        external_source: d.external_source,
        created_at: d.created_at,
        updated_at: d.updated_at
      } : null;
    }), V = B(() => !se.value), xe = B(() => {
      const d = fe.value;
      if (!d) return [];
      const a = [];
      let u = d.parent_page_id;
      const Ne = /* @__PURE__ */ new Set([d.id]);
      for (; u && !Ne.has(u); ) {
        Ne.add(u);
        const Ke = I.value.get(u);
        if (!Ke) break;
        a.unshift({ id: Ke.id, title: Ke.title }), u = Ke.parent_page_id;
      }
      return a;
    }), $e = B(() => Ie.value.length ? Ie.value : fe.value?.headings || []);
    me(() => se.value?.id, () => {
      Ie.value = [], Q.value = "";
    });
    async function he(d) {
      if (!(!o.kbId || !M.value || W.value)) {
        W.value = !0, q.value = !1, C.value = !1;
        try {
          const a = d ? "Untitled subpage" : "Untitled page", { data: u } = await Ve.post(`/api/v1/kb10/${encodeURIComponent(o.kbId)}/documents`, {
            title: a,
            content: `# ${a}

`,
            parent_page_id: d || void 0,
            concept_id: Z.value || void 0
          });
          u?.success && u.document && (G.value = {
            id: u.document.id,
            node_type: "document",
            content_type: u.document.content_type || "text/markdown",
            content: u.document.content || "",
            metadata: u.document.metadata || { title: u.document.title || a },
            external_id: u.document.external_id
          }, ce.value = "", r("select", u.document.id), r("changed"));
        } catch (a) {
          try {
            Je?.toast?.(a?.response?.data?.error || a?.message || "Could not create page");
          } catch {
          }
        } finally {
          W.value = !1;
        }
      }
    }
    async function Me(d, a) {
      if (!(!o.kbId || !M.value))
        try {
          const { data: u } = await Ve.patch(
            `/api/v1/kb10/${encodeURIComponent(o.kbId)}/wiki/pages/${encodeURIComponent(d)}`,
            a
          );
          u?.success && r("changed");
        } catch (u) {
          try {
            Je?.toast?.(u?.response?.data?.error || u?.message || "Could not update page");
          } catch {
          }
        }
    }
    async function Le(d) {
      await Me(d.pageId, { parent_page_id: d.parentPageId ?? "" });
    }
    function Fe() {
      G.value = null, te(""), ce.value = "", q.value = !1, C.value = !1, r("select", "");
    }
    function ze() {
      if (o.openedFromGraph) {
        r("open-graph", De.value);
        return;
      }
      Fe();
    }
    function ke(d) {
      G.value = null, te(""), q.value = !1, C.value = !1, b.value = !1;
      const a = d.pageId === se.value?.id;
      ce.value = d.sectionSlug || "", a && d.sectionSlug ? ee.value?.scrollToHeading?.(d.sectionSlug) : r("select", d.pageId);
    }
    function _e(d) {
      G.value = null, te(Z.value === d ? "" : d), q.value = !1, C.value = !1, r("select", "");
    }
    function Ye() {
      o.kbId && se.value?.id && At(o.kbId, se.value.id), j.value++, r("changed");
    }
    function je(d) {
      const a = I.value.has(d.id) ? d.id : d.parent_id && I.value.has(d.parent_id) ? d.parent_id : "";
      a && ke({ pageId: a }), q.value = !1;
    }
    const Te = S({
      open: !1,
      x: 0,
      y: 0,
      page: null
    }), y = B(() => {
      const d = Te.value.page;
      if (!d) return [];
      const a = [
        { id: "open", label: "Open page", icon: "tabler:arrow-right" },
        { id: "graph", label: "Show in Graph", icon: "tabler:topology-star-3" }
      ];
      return M.value && (a.push(
        { id: "sep1", divider: !0 },
        { id: "subpage", label: "Add subpage", icon: "tabler:file-plus" },
        { id: "pin", label: d.pinned ? "Unpin from Home" : "Pin to Home", icon: "tabler:pin" },
        { id: "home", label: d.is_home ? "Unset Wiki Home" : "Set as Wiki Home", icon: "tabler:home" }
      ), d.parent_page_id && a.push({ id: "root", label: "Move to top level", icon: "tabler:arrow-up-left" }), a.push(
        { id: "sep2", divider: !0 },
        { id: "delete", label: "Delete page", icon: "tabler:trash", danger: !0 }
      )), a;
    });
    function R(d) {
      Te.value = { open: !0, x: d.x, y: d.y, page: d.page };
    }
    async function ue(d) {
      const a = Te.value.page;
      if (a) {
        if (d === "open") {
          ke({ pageId: a.id });
          return;
        }
        if (d === "graph") {
          r("open-graph", a.id);
          return;
        }
        if (d === "subpage") {
          await he(a.id);
          return;
        }
        if (d === "pin") {
          await Me(a.id, { pinned: !a.pinned });
          return;
        }
        if (d === "home") {
          await Me(a.id, { is_home: !a.is_home });
          return;
        }
        if (d === "root") {
          await Me(a.id, { parent_page_id: "" });
          return;
        }
        d === "delete" && (re.value = { id: a.id, metadata: a.metadata || { title: a.title }, external_id: a.external_id });
      }
    }
    const re = S(null), ie = S(!1);
    async function Se() {
      const d = re.value;
      if (!(!d || !o.kbId || ie.value)) {
        ie.value = !0;
        try {
          await Ve.delete(`/api/v1/knowledge/${encodeURIComponent(o.kbId)}/content`, {
            data: rn(d)
          }), At(o.kbId, d.id), G.value?.id === d.id && (G.value = null), o.selectedId === d.id && r("select", ""), re.value = null, r("changed");
        } catch (a) {
          try {
            Je?.toast?.(a?.response?.data?.error || a?.message || "Could not delete page");
          } catch {
          }
        } finally {
          ie.value = !1;
        }
      }
    }
    function He(d) {
      (d.metaKey || d.ctrlKey) && d.key.toLowerCase() === "k" && (d.preventDefault(), E.value = !E.value);
    }
    _t(() => window.addEventListener("keydown", He)), Xe(() => window.removeEventListener("keydown", He)), me(() => o.selectedId, (d) => {
      G.value && d !== G.value.id && (G.value = null);
    });
    function et(d) {
      d && (U.value = ""), r("changed");
    }
    return (d, a) => (s(), p("div", {
      ref_key: "railRef",
      ref: N,
      class: oe(["wk", { "wk-dragging": h(x) }]),
      style: bt({ "--kx-rail-width": h(l) + "px" })
    }, [
      c.value.length || D.value.length || G.value || w.concepts.length ? (s(), pe(h(en), { key: 0 }, {
        rail: ae(() => [
          $(h(nn), { title: "Wiki" }, {
            actions: ae(() => [
              $(h(We), {
                icon: "tabler:search",
                label: "Quick search (Cmd+K)",
                size: "sm",
                active: E.value || q.value,
                onClick: a[0] || (a[0] = (u) => E.value = !0)
              }, null, 8, ["active"]),
              $(h(We), {
                icon: "tabler:refresh",
                label: "Refresh",
                size: "sm",
                disabled: w.loading,
                spin: w.loading,
                onClick: a[1] || (a[1] = (u) => r("reload"))
              }, null, 8, ["disabled", "spin"]),
              h(M) ? (s(), pe(h(We), {
                key: 0,
                icon: "tabler:plus",
                label: "New page",
                size: "sm",
                disabled: W.value,
                onClick: a[2] || (a[2] = (u) => he())
              }, null, 8, ["disabled"])) : L("", !0)
            ]),
            _: 1
          }),
          $(Ft, {
            pages: c.value,
            topics: D.value,
            "selected-page-id": se.value?.id || "",
            "active-topic-id": Z.value,
            "home-active": V.value,
            "can-write": h(M),
            onSelectHome: Fe,
            onSelectPage: a[3] || (a[3] = (u) => ke({ pageId: u })),
            onSelectTopic: _e,
            onCreateSubpage: a[4] || (a[4] = (u) => he(u)),
            onReparent: Le,
            onContext: R,
            onPrefetchPage: we
          }, null, 8, ["pages", "topics", "selected-page-id", "active-topic-id", "home-active", "can-write"]),
          t("div", {
            class: "wn-resizer",
            role: "separator",
            "aria-orientation": "vertical",
            "aria-label": "Resize navigation",
            onPointerdown: a[5] || (a[5] = //@ts-ignore
            (...u) => h(A) && h(A)(...u))
          }, [...a[38] || (a[38] = [
            t("span", { class: "wn-resizer-grip" }, null, -1)
          ])], 32)
        ]),
        default: ae(() => [
          q.value ? (s(), p("div", Lo, [
            $(h(tn), {
              "kb-id": w.kbId,
              layout: "panel",
              ask: "",
              placeholder: "Search or ask this wiki…",
              onOpen: je,
              onClose: a[6] || (a[6] = (u) => q.value = !1)
            }, null, 8, ["kb-id"])
          ])) : se.value ? (s(), pe(h(g), {
            ref_key: "editorRef",
            ref: ee,
            key: se.value.id,
            "kb-id": w.kbId,
            node: se.value,
            "can-write": h(M),
            active: w.active,
            "kb-deleted": w.kbDeleted,
            "library-org": !1,
            "wiki-mode": !0,
            "wiki-pages": c.value,
            "scroll-to-section": ce.value,
            breadcrumbs: xe.value,
            "has-right-rail": !0,
            "show-mobile-nav": !0,
            "show-back": !0,
            "back-label": w.openedFromGraph ? "Back to Graph" : "Back to Home",
            topics: fe.value?.topics || [],
            onBack: ze,
            onOpenCrumb: a[11] || (a[11] = (u) => ke({ pageId: u })),
            onOpenMobileNav: a[12] || (a[12] = (u) => C.value = !0),
            onOpenWikiLink: a[13] || (a[13] = (u) => ke({ pageId: u.nodeId, sectionSlug: u.sectionSlug })),
            onHeadingsChange: a[14] || (a[14] = (u) => Ie.value = u),
            onActiveHeading: a[15] || (a[15] = (u) => Q.value = u),
            onCreateSubpage: a[16] || (a[16] = (u) => he(se.value.id)),
            onSelectTopic: _e,
            onUpdated: Ye,
            onDeletePermanent: a[17] || (a[17] = (u) => re.value = u)
          }, {
            "bar-extra": ae(() => [
              t("button", {
                type: "button",
                class: oe(["wk-graph-jump", { "is-return": w.openedFromGraph }]),
                "data-testid": "doc-show-in-graph",
                title: w.openedFromGraph ? "Return to this node in Graph (Alt+G)" : "Show this page in Graph (Alt+G)",
                onClick: a[7] || (a[7] = (u) => r("open-graph", De.value))
              }, [
                $(h(O), {
                  icon: w.openedFromGraph ? "tabler:arrow-back-up" : "tabler:topology-star-3",
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                t("span", Ro, _(w.openedFromGraph ? "Back to Graph" : "Show in Graph"), 1)
              ], 10, No),
              at(d.$slots, "view-switch"),
              $(h(We), {
                class: "wk-outline-btn",
                icon: "tabler:list-details",
                label: "Outline & connections",
                onClick: a[8] || (a[8] = (u) => b.value = !0)
              })
            ]),
            "right-rail": ae(() => [
              $(Ot, {
                "kb-id": w.kbId,
                "page-id": se.value.id,
                "page-title": fe.value?.title || h(it)(se.value),
                headings: $e.value,
                "active-heading": Q.value,
                "fallback-topics": fe.value?.topics || [],
                "refresh-nonce": w.connectionsNonce + j.value,
                onScrollHeading: a[9] || (a[9] = (u) => ee.value?.scrollToHeading?.(u)),
                onOpenPage: ke,
                onOpenGraph: a[10] || (a[10] = (u) => r("open-graph", u)),
                onSelectTopic: _e
              }, null, 8, ["kb-id", "page-id", "page-title", "headings", "active-heading", "fallback-topics", "refresh-nonce"])
            ]),
            _: 3
          }, 8, ["kb-id", "node", "can-write", "active", "kb-deleted", "wiki-pages", "scroll-to-section", "breadcrumbs", "back-label", "topics"])) : (s(), pe(Ri, {
            key: 2,
            title: X.value,
            description: K.value,
            "home-page": T.value,
            pages: c.value,
            topics: D.value,
            "top-sections": P.value,
            "total-links": v.value,
            "active-topic-id": Z.value,
            "can-write": h(M),
            "creating-page": W.value,
            onOpenPage: ke,
            onCreatePage: a[18] || (a[18] = (u) => he()),
            onUpload: a[19] || (a[19] = (u) => U.value = "add"),
            onOpenGraph: a[20] || (a[20] = (u) => r("open-graph", u)),
            onClearTopic: a[21] || (a[21] = (u) => te("")),
            onOpenQuickSearch: a[22] || (a[22] = (u) => E.value = !0),
            onOpenMobileNav: a[23] || (a[23] = (u) => C.value = !0),
            onDeletePage: a[24] || (a[24] = (u) => re.value = { id: u.id, metadata: u.metadata || { title: u.title }, external_id: u.external_id })
          }, {
            "view-switch": ae(() => [
              at(d.$slots, "view-switch")
            ]),
            _: 3
          }, 8, ["title", "description", "home-page", "pages", "topics", "top-sections", "total-links", "active-topic-id", "can-write", "creating-page"]))
        ]),
        _: 3
      })) : (s(), pe(on, {
        key: 1,
        icon: "tabler:book-2",
        title: "This wiki is empty",
        hint: "Create your first page or upload documents to start building a connected team handbook.",
        cta: h(M) ? "New page" : void 0,
        "cta-icon": "tabler:plus",
        onCta: a[25] || (a[25] = (u) => he())
      }, null, 8, ["cta"])),
      $(Mo, {
        "kb-id": w.kbId,
        open: E.value,
        pages: c.value,
        topics: D.value,
        onClose: a[26] || (a[26] = (u) => E.value = !1),
        onOpenPage: ke,
        onSelectTopic: _e,
        onOpenSemanticSearch: a[27] || (a[27] = (u) => q.value = !0)
      }, null, 8, ["kb-id", "open", "pages", "topics"]),
      $(h(ht), {
        open: U.value === "add",
        title: "Upload to wiki",
        icon: "tabler:upload",
        onClose: a[28] || (a[28] = (u) => U.value = "")
      }, {
        default: ae(() => [
          $(an, {
            "kb-id": w.kbId,
            noun: "page",
            onChanged: et
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      $(h(ht), {
        open: C.value,
        title: "Pages & Topics",
        icon: "tabler:book-2",
        onClose: a[31] || (a[31] = (u) => C.value = !1)
      }, {
        default: ae(() => [
          $(Ft, {
            pages: c.value,
            topics: D.value,
            "selected-page-id": se.value?.id || "",
            "active-topic-id": Z.value,
            "home-active": V.value,
            "can-write": h(M),
            onSelectHome: Fe,
            onSelectPage: a[29] || (a[29] = (u) => ke({ pageId: u })),
            onSelectTopic: _e,
            onCreateSubpage: a[30] || (a[30] = (u) => he(u)),
            onReparent: Le,
            onContext: R,
            onPrefetchPage: we
          }, null, 8, ["pages", "topics", "selected-page-id", "active-topic-id", "home-active", "can-write"])
        ]),
        _: 1
      }, 8, ["open"]),
      se.value ? (s(), pe(h(ht), {
        key: 2,
        open: b.value,
        title: "Outline & Connections",
        icon: "tabler:list-details",
        onClose: a[35] || (a[35] = (u) => b.value = !1)
      }, {
        default: ae(() => [
          $(Ot, {
            "kb-id": w.kbId,
            "page-id": se.value.id,
            "page-title": fe.value?.title || h(it)(se.value),
            headings: $e.value,
            "active-heading": Q.value,
            "fallback-topics": fe.value?.topics || [],
            "refresh-nonce": w.connectionsNonce + j.value,
            onScrollHeading: a[32] || (a[32] = (u) => {
              b.value = !1, ee.value?.scrollToHeading?.(u);
            }),
            onOpenPage: ke,
            onOpenGraph: a[33] || (a[33] = (u) => {
              b.value = !1, r("open-graph", u);
            }),
            onSelectTopic: a[34] || (a[34] = (u) => {
              b.value = !1, _e(u);
            })
          }, null, 8, ["kb-id", "page-id", "page-title", "headings", "active-heading", "fallback-topics", "refresh-nonce"])
        ]),
        _: 1
      }, 8, ["open"])) : L("", !0),
      $(sn, {
        open: Te.value.open,
        x: Te.value.x,
        y: Te.value.y,
        items: y.value,
        onPick: ue,
        onClose: a[36] || (a[36] = (u) => Te.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"]),
      h(M) ? (s(), pe(h(ln), {
        key: 3,
        open: !!re.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete page",
        subtitle: re.value ? h(it)(re.value) : "",
        "confirm-label": "Delete",
        busy: ie.value,
        onCancel: a[37] || (a[37] = (u) => re.value = null),
        onConfirm: Se
      }, {
        default: ae(() => [
          a[39] || (a[39] = ne(" Remove ", -1)),
          t("strong", null, _(re.value ? h(it)(re.value) : ""), 1),
          a[40] || (a[40] = ne(" permanently from this wiki? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : L("", !0)
    ], 6));
  }
}), Ao = 0.81, Gt = 144;
class Fo {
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
  constructor(f, g, o, r, l) {
    this.nodes = f, this.links = g, this.width = o, this.height = r, this.charge = l;
  }
  // One integration step. Returns true while still cooling.
  tick() {
    this.alpha += (this.alphaTarget - this.alpha) * this.alphaDecay;
    const f = this.alpha;
    return this.applyCharge(f), this.applyLinks(f), this.applyCenter(f), this.applyCollide(), this.integrate(), this.alpha >= this.alphaMin || this.alphaTarget > 0;
  }
  // ── Barnes-Hut many-body repulsion (O(n log n)) ──────────────────────────
  applyCharge(f) {
    const g = this.nodes, o = g.length;
    if (o < 2) return;
    let r = 1 / 0, l = 1 / 0, N = -1 / 0, x = -1 / 0;
    for (let c = 0; c < o; c++) {
      const D = g[c];
      D.x < r && (r = D.x), D.x > N && (N = D.x), D.y < l && (l = D.y), D.y > x && (x = D.y);
    }
    const A = Math.max(N - r, x - l, 1) + 1, M = { x0: r, y0: l, x1: r + A, y1: l + A, mass: 0, cx: 0, cy: 0, node: null, kids: null };
    for (let c = 0; c < o; c++) this.insert(M, g[c]);
    this.computeMass(M);
    const k = this.charge * f;
    for (let c = 0; c < o; c++) this.repel(g[c], M, k);
  }
  // Insert p into the subtree rooted at q, subdividing leaves as needed.
  insert(f, g) {
    for (; f.kids; ) f = this.kid(f, g);
    if (f.node === null) {
      f.node = g;
      return;
    }
    if (f.node === g) return;
    f.node.x === g.x && f.node.y === g.y && (g.x += (Math.random() - 0.5) * 0.5, g.y += (Math.random() - 0.5) * 0.5);
    const o = f.node;
    f.node = null, f.kids = [null, null, null, null], this.insert(this.kid(f, o), o), this.insert(this.kid(f, g), g);
  }
  // Return the child quad of q containing point p, creating it on demand.
  kid(f, g) {
    const o = (f.x0 + f.x1) / 2, r = (f.y0 + f.y1) / 2, l = g.x >= o, N = g.y >= r, x = (N ? 2 : 0) + (l ? 1 : 0);
    let A = f.kids[x];
    return A || (A = {
      x0: l ? o : f.x0,
      x1: l ? f.x1 : o,
      y0: N ? r : f.y0,
      y1: N ? f.y1 : r,
      mass: 0,
      cx: 0,
      cy: 0,
      node: null,
      kids: null
    }, f.kids[x] = A), A;
  }
  computeMass(f) {
    if (!f.kids) {
      f.node && (f.mass = 1, f.cx = f.node.x, f.cy = f.node.y);
      return;
    }
    let g = 0, o = 0, r = 0;
    for (const l of f.kids)
      l && (this.computeMass(l), l.mass !== 0 && (g += l.mass, o += l.cx * l.mass, r += l.cy * l.mass));
    f.mass = g, g > 0 && (f.cx = o / g, f.cy = r / g);
  }
  repel(f, g, o) {
    if (g.mass === 0 || g.node === f) return;
    let r = g.cx - f.x, l = g.cy - f.y, N = r * r + l * l;
    N === 0 && (r = (Math.random() - 0.5) * 0.01, l = (Math.random() - 0.5) * 0.01, N = r * r + l * l);
    const x = g.x1 - g.x0;
    if (!g.kids || x * x / N < Ao) {
      const A = N < Gt ? Gt : N, M = Math.sqrt(N), k = o * g.mass / A;
      f.vx -= r / M * k, f.vy -= l / M * k;
      return;
    }
    for (const A of g.kids) A && this.repel(f, A, o);
  }
  applyLinks(f) {
    for (const g of this.links) {
      const o = this.nodes[g.source], r = this.nodes[g.target];
      if (!o || !r) continue;
      const l = r.x - o.x, N = r.y - o.y, x = Math.sqrt(l * l + N * N) || 1e-6, A = (x - g.distance) / x * f * g.strength, M = l * A, k = N * A;
      o.vx += M * 0.5, o.vy += k * 0.5, r.vx -= M * 0.5, r.vy -= k * 0.5;
    }
  }
  applyCenter(f) {
    const g = this.width / 2, o = this.height / 2;
    for (const r of this.nodes)
      r.vx += (g - r.x) * this.centerStrength * f, r.vy += (o - r.y) * this.centerStrength * f;
  }
  // ── Collision via uniform spatial grid (O(n) average) ────────────────────
  applyCollide() {
    const f = this.nodes, g = f.length;
    if (g < 2) return;
    let o = 0;
    for (let x = 0; x < g; x++) f[x].radius > o && (o = f[x].radius);
    const r = o * 2 + 52, l = /* @__PURE__ */ new Map(), N = (x, A) => x * 73856093 ^ A * 19349663;
    for (let x = 0; x < g; x++) {
      const A = Math.floor(f[x].x / r), M = Math.floor(f[x].y / r), k = N(A, M), c = l.get(k);
      c ? c.push(x) : l.set(k, [x]);
    }
    for (let x = 0; x < g; x++) {
      const A = f[x], M = Math.floor(A.x / r), k = Math.floor(A.y / r);
      for (let c = -1; c <= 1; c++) for (let D = -1; D <= 1; D++) {
        const P = l.get(N(M + c, k + D));
        if (P)
          for (const v of P) {
            if (v <= x) continue;
            const T = f[v], X = T.x - A.x, K = T.y - A.y, I = A.radius + T.radius + 44, G = X * X + K * K;
            if (G < I * I && G > 0) {
              const W = Math.sqrt(G), Z = (I - W) / W * 0.5, ce = X * Z, q = K * Z;
              A.x -= ce, A.y -= q, T.x += ce, T.y += q;
            }
          }
      }
    }
  }
  integrate() {
    const f = this.width / 2, g = this.height / 2, o = Math.max(this.width, this.height) * 2 + 1500, r = this.maxVelocity * (1 + this.alpha * 8);
    for (const l of this.nodes)
      l.fx != null ? (l.x = l.fx, l.vx = 0) : (l.vx *= this.velocityDecay, l.vx > r ? l.vx = r : l.vx < -r && (l.vx = -r), l.x += l.vx), l.fy != null ? (l.y = l.fy, l.vy = 0) : (l.vy *= this.velocityDecay, l.vy > r ? l.vy = r : l.vy < -r && (l.vy = -r), l.y += l.vy), Number.isFinite(l.x) || (l.x = f, l.vx = 0), Number.isFinite(l.y) || (l.y = g, l.vy = 0), l.x = Math.max(f - o, Math.min(f + o, l.x)), l.y = Math.max(g - o, Math.min(g + o, l.y));
  }
  // A final, spring-free separation pass: run the collision grid repeatedly to push
  // apart any residual node overlap the cooled simulation left behind. Independent of
  // alpha and with nothing pulling nodes back together, so even a dense seed/cluster
  // ends up cleanly spaced. Cheap (O(n) per iteration).
  resolveOverlaps(f = 60) {
    for (let g = 0; g < f; g++) this.applyCollide();
  }
  // Re-energize the layout to a one-off alpha that then cools to alphaTarget.
  reheat(f = 0.3) {
    this.alpha < f && (this.alpha = f), this.alphaTarget = 0;
  }
  // Hold the layout gently "warm" at a low alpha — used during a drag so only a
  // light, continuous relaxation follows the cursor instead of a full reheat that
  // shakes the whole graph. Pair with settle() on release to cool back down.
  warm(f = 0.1) {
    this.alphaTarget = f, this.alpha < f && (this.alpha = f);
  }
  // Stop holding warm and let the layout cool to rest.
  settle() {
    this.alphaTarget = 0;
  }
}
const Oo = { class: "wkg-root" }, Go = { class: "wkg-topbar" }, Wo = { class: "wkg-search-box" }, Bo = {
  class: "wkg-pills",
  role: "group",
  "aria-label": "Graph filters"
}, Ho = ["transform"], Uo = { class: "wkg-edges" }, Vo = ["d", "marker-end"], zo = { class: "wkg-nodes" }, Ko = ["transform", "data-node-id", "onMousedown", "onMouseenter", "onDblclick"], Xo = ["x", "y", "width", "height", "rx"], Yo = {
  key: 1,
  r: "38",
  class: "wkg-focus-pulse topic"
}, jo = {
  y: "34",
  "text-anchor": "middle",
  class: "wkg-node-lbl is-topic"
}, Qo = ["x", "y", "width", "height"], Zo = {
  y: "1",
  "text-anchor": "middle",
  "dominant-baseline": "central",
  class: "wkg-sec-lbl"
}, Jo = ["x", "y", "width", "height"], qo = {
  y: "1",
  "text-anchor": "middle",
  "dominant-baseline": "central",
  class: "wkg-page-lbl"
}, ea = ["transform"], ta = {
  "text-anchor": "middle",
  "dominant-baseline": "central",
  class: "wkg-badge-txt"
}, na = { class: "gx-ctrl-read" }, ia = {
  key: 0,
  class: "wkg-preview",
  "aria-label": "Selected node details"
}, oa = { class: "wkg-prev-head" }, aa = {
  key: 0,
  class: "wkg-prev-time"
}, sa = { class: "wkg-prev-title" }, la = { class: "kx-cut" }, ra = {
  key: 1,
  class: "wkg-prev-desc"
}, ca = { class: "wkg-prev-cta" }, ua = { class: "wkg-prev-scroll" }, da = {
  key: 0,
  class: "wkg-prev-group"
}, pa = { class: "wkg-prev-gh" }, va = { class: "wkg-prev-secs" }, ga = ["onClick"], fa = { class: "kx-cut" }, ha = {
  key: 1,
  class: "wkg-prev-group"
}, ka = { class: "wkg-prev-gh" }, ma = ["onMouseenter", "onClick"], wa = { class: "wkg-prev-rel-t kx-cut" }, ya = {
  key: 0,
  class: "wkg-prev-rel-s"
}, ba = ["onClick"], _a = {
  key: 2,
  class: "wkg-prev-group"
}, xa = { class: "wkg-prev-secs" }, $a = ["onClick"], Ca = { class: "kx-cut" }, Ia = {
  key: 3,
  class: "wkg-prev-group"
}, Ma = { class: "wkg-prev-gh" }, Ta = ["onMouseenter", "onClick"], Sa = { class: "wkg-prev-rel-t kx-cut" }, Pa = {
  key: 0,
  class: "wkg-prev-rel-s"
}, Da = ["onClick"], La = {
  key: 4,
  class: "wkg-prev-group"
}, Na = { class: "wkg-prev-gh" }, Ra = ["onMouseenter", "onClick"], Ea = { class: "wkg-prev-rel-t kx-cut" }, Aa = {
  key: 0,
  class: "wkg-prev-rel-s"
}, Fa = ["onClick"], Oa = {
  key: 5,
  class: "wkr-quiet"
}, Ga = /* @__PURE__ */ Be({
  __name: "WikiGraphView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    active: { type: Boolean, default: !0 },
    focusNonce: { default: 0 },
    loading: { type: Boolean }
  },
  emits: ["select", "open-page", "open-topic", "back-to-pages", "reload"],
  setup(w, { expose: f, emit: g }) {
    const o = w, r = g, l = S("all"), N = S(!0), x = S(""), A = S(null), M = S(null), k = S(""), c = S(null), D = S(null), P = S(0), v = S(0), T = S(1), X = S(!1);
    let K = !1;
    const I = /* @__PURE__ */ new Map(), G = S([]), W = S([]);
    let Z = "", ce = 0, q = null, E = null, C = null, b = null, U = null, j = null, ee = null, Ie = 0;
    const Q = B(() => {
      const i = o.concepts.filter((e) => !e.is_root);
      return i.length ? i : o.concepts;
    }), te = B(() => {
      const i = /* @__PURE__ */ new Map();
      for (const e of Q.value) i.set(e.id, e);
      return i;
    });
    function Y(i) {
      return i.node_type === "section" ? "section" : i.node_type === "document" ? "page" : "topic";
    }
    const De = B(() => {
      const i = /* @__PURE__ */ new Map();
      for (const e of o.edges)
        !te.value.has(e.from_node_id) || !te.value.has(e.to_node_id) || (i.set(e.from_node_id, (i.get(e.from_node_id) || 0) + 1), i.set(e.to_node_id, (i.get(e.to_node_id) || 0) + 1));
      return i;
    }), we = B(() => {
      let i = 0, e = 0, n = 0, m = 0;
      for (const F of Q.value) {
        const H = Y(F);
        H === "page" ? (i++, (De.value.get(F.id) || 0) === 0 && m++) : H === "section" ? e++ : n++;
      }
      return { all: Q.value.length, pages: i, sections: e, topics: n, orphans: m };
    }), fe = B(() => {
      const i = x.value.trim().toLowerCase(), e = /* @__PURE__ */ new Set();
      for (const n of Q.value) {
        const m = Y(n);
        l.value === "pages" && m !== "page" || l.value === "sections" && m !== "section" && m !== "page" || l.value === "topics" && m !== "topic" || l.value === "orphans" && !(m === "page" && (De.value.get(n.id) || 0) === 0) || !N.value && m === "section" || i && !`${n.label || ""} ${n.page_title || ""} ${n.description || ""}`.toLowerCase().includes(i) || e.add(n.id);
      }
      return e;
    }), se = B(() => {
      const i = /* @__PURE__ */ new Map();
      for (const e of W.value) {
        let n = i.get(e.from);
        n || (n = /* @__PURE__ */ new Set([e.from]), i.set(e.from, n)), n.add(e.to);
        let m = i.get(e.to);
        m || (m = /* @__PURE__ */ new Set([e.to]), i.set(e.to, m)), m.add(e.from);
      }
      return i;
    }), V = B(() => o.selectedId && te.value.get(o.selectedId) || null), xe = B(() => {
      if (!V.value) return [];
      const i = V.value.id;
      return o.edges.filter((e) => e.to_node_id === i && e.edge_type !== "has_section" && e.edge_type !== "categorized_as");
    }), $e = B(() => {
      if (!V.value) return [];
      const i = V.value.id;
      return o.edges.filter((e) => e.from_node_id === i && e.edge_type !== "has_section" && e.edge_type !== "categorized_as");
    }), he = B(() => {
      const i = V.value;
      if (!i || Y(i) !== "topic") return [];
      const e = /* @__PURE__ */ new Set();
      for (const m of o.edges)
        m.edge_type === "categorized_as" && m.to_node_id === i.id && e.add(m.from_node_id);
      const n = [];
      for (const m of e) {
        const F = te.value.get(m);
        F && Y(F) === "page" && n.push(F);
      }
      return n.sort((m, F) => (m.label || "").localeCompare(F.label || "")), n;
    }), Me = B(() => {
      const i = V.value;
      return !i || Y(i) !== "page" ? [] : (i.headings || []).slice(0, 8);
    }), Le = B(() => {
      const i = A.value || o.selectedId;
      return !i || !fe.value.has(i) ? null : se.value.get(i) || /* @__PURE__ */ new Set([i]);
    });
    function Fe(i) {
      if (!i) return "";
      let e = !1;
      for (const n of i.split(/\r?\n/)) {
        const m = n.trim();
        if (m.startsWith("```")) {
          e = !e;
          continue;
        }
        if (e || !m || m.startsWith("#") || m.startsWith("|") || m.startsWith("---")) continue;
        const F = m.replace(/\[\[node:[^\]|]+\|([^\]]+)\]\]/g, "$1").replace(/\[\[([^\]|]+)\|([^\]]+)\]\]/g, "$2").replace(/\[\[([^\]]+)\]\]/g, "$1").replace(/\[([^\]]+)\]\([^)]+\)/g, "$1").replace(/[`*_]/g, "");
        return F.length > 200 ? `${F.slice(0, 197)}…` : F;
      }
      return "";
    }
    function ze(i) {
      if (!i) return "";
      const e = Y(i);
      return e === "page" ? i.id : e === "section" && i.page_id || "";
    }
    function ke(i) {
      C && clearTimeout(C);
      const e = te.value.get(i), n = ze(e);
      !n || !o.kbId || (C = setTimeout(() => {
        C = null, xt(o.kbId, n), lt(o.kbId, n);
      }, 140));
    }
    function _e() {
      C && (clearTimeout(C), C = null);
    }
    function Ye(i) {
      A.value = i, ke(i);
    }
    function je() {
      A.value = null, _e();
    }
    async function Te(i) {
      const e = ++Ie;
      k.value = "";
      const n = ze(i);
      if (!n || !o.kbId) return;
      lt(o.kbId, n);
      const m = vn(o.kbId, n);
      if (m?.document?.content) {
        k.value = Fe(m.document.content);
        return;
      }
      try {
        const F = await gn(o.kbId, n, { fallbackBrowse: !1 });
        e === Ie && F.document?.content && (k.value = Fe(F.document.content));
      } catch {
      }
    }
    me(V, (i) => {
      Te(i);
    }, { immediate: !0 });
    function y() {
      const i = c.value?.getBoundingClientRect();
      return { w: i?.width || 1e3, h: i?.height || 660 };
    }
    function R(i) {
      const e = Y(i), n = Math.min(24, (i.label || "").length);
      if (e === "section") {
        const F = Math.max(106, Math.min(184, 34 + n * 6.8));
        return { w: F, h: 28, radius: Math.max(F / 2, 22) };
      }
      if (e === "topic")
        return { w: 46, h: 46, radius: 28 };
      const m = Math.max(126, Math.min(196, 42 + n * 7.1));
      return { w: m, h: 38, radius: Math.max(m / 2, 34) };
    }
    function ue(i, e, n) {
      const m = (e.x + n.x) / 2, F = (e.y + n.y) / 2, H = n.x - e.x, le = n.y - e.y, ve = Math.hypot(H, le) || 1, ye = i.edge_type === "has_section" ? 0 : Math.min(34, ve * 0.14), be = m - le / ve * ye, Ce = F + H / ve * ye;
      return {
        id: i.id,
        from: i.from_node_id,
        to: i.to_node_id,
        edge_type: i.edge_type || "related",
        path: `M${e.x},${e.y} Q${be},${Ce} ${n.x},${n.y}`,
        labelX: (e.x + 2 * be + n.x) / 4,
        labelY: (e.y + 2 * Ce + n.y) / 4,
        linkText: i.link_text || (i.edge_type === "section_link" ? "links to" : "")
      };
    }
    function re() {
      const { w: i, h: e } = y(), n = i / 2, m = e / 2, F = Q.value, H = /* @__PURE__ */ new Map();
      let le = 0;
      const ve = F.filter((z) => Y(z) === "topic"), ye = F.filter((z) => Y(z) === "page"), be = F.filter((z) => Y(z) === "section");
      for (const z of F) {
        const ge = I.get(z.id);
        ge && Number.isFinite(ge.x) && Number.isFinite(ge.y) && (H.set(z.id, { x: ge.x, y: ge.y }), le++);
      }
      ve.forEach((z, ge) => {
        if (H.has(z.id)) return;
        const Ee = -Math.PI / 2 + ge / Math.max(ve.length, 1) * Math.PI * 2, Ge = Math.min(i, e) * 0.34;
        H.set(z.id, { x: n + Math.cos(Ee) * Ge, y: m + Math.sin(Ee) * Ge });
      }), ye.forEach((z, ge) => {
        if (H.has(z.id)) return;
        const Ee = -Math.PI / 2 + ge / Math.max(ye.length, 1) * Math.PI * 2 + 0.35, Ge = ye.length <= 1 ? 0 : Math.min(i, e) * (z.is_home ? 0.08 : 0.24);
        H.set(z.id, { x: n + Math.cos(Ee) * Ge, y: m + Math.sin(Ee) * Ge });
      });
      const Ce = /* @__PURE__ */ new Map();
      if (be.forEach((z) => {
        if (H.has(z.id)) return;
        const ge = z.page_id || z.parent_id || "", Ee = H.get(ge) || { x: n, y: m }, Ge = Ce.get(ge) || 0;
        Ce.set(ge, Ge + 1);
        const Pt = -Math.PI / 3 + Ge * 1.15;
        H.set(z.id, { x: Ee.x + Math.cos(Pt) * 110, y: Ee.y + Math.sin(Pt) * 86 });
      }), F.length < 2) return H;
      const Re = /* @__PURE__ */ new Map();
      F.forEach((z, ge) => Re.set(z.id, ge));
      const Oe = F.map((z) => {
        const ge = H.get(z.id) || { x: n, y: m }, Ee = R(z);
        return { id: z.id, x: ge.x, y: ge.y, vx: 0, vy: 0, fx: null, fy: null, radius: Ee.radius * 0.85 };
      }), ft = o.edges.filter((z) => Re.has(z.from_node_id) && Re.has(z.to_node_id)).map((z) => ({
        source: Re.get(z.from_node_id),
        target: Re.get(z.to_node_id),
        distance: z.edge_type === "has_section" ? 92 : z.edge_type === "section_link" ? 175 : 155,
        strength: z.edge_type === "has_section" ? 0.85 : z.edge_type === "section_link" ? 0.55 : 0.35
      })), Ze = le >= Math.max(1, Math.floor(F.length * 0.6)), Pe = new Fo(Oe, ft, i, e, -950);
      Ze && (Pe.alpha = 0.28);
      const jt = Ze ? 42 : F.length > 150 ? 85 : 130;
      for (let z = 0; z < jt; z++) Pe.tick();
      Pe.resolveOverlaps(Ze ? 30 : 65);
      const St = /* @__PURE__ */ new Map();
      for (const z of Oe) St.set(z.id, { x: z.x, y: z.y });
      return St;
    }
    function ie() {
      const i = fe.value;
      G.value = Q.value.filter((e) => i.has(e.id)).map((e) => {
        const n = I.get(e.id) || { x: 0, y: 0 }, m = R(e);
        return { id: e.id, x: n.x, y: n.y, kind: Y(e), w: m.w, h: m.h, radius: m.radius, node: e };
      }), W.value = o.edges.filter((e) => !N.value && (e.edge_type === "section_link" || e.edge_type === "has_section") ? !1 : I.has(e.from_node_id) && I.has(e.to_node_id) && i.has(e.from_node_id) && i.has(e.to_node_id)).map((e) => ue(e, I.get(e.from_node_id), I.get(e.to_node_id)));
    }
    function Se() {
      U !== null && (cancelAnimationFrame(U), U = null);
    }
    function He() {
      try {
        return typeof window < "u" && window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
      } catch {
        return !1;
      }
    }
    function et(i, e, n, m = !0) {
      if (Se(), K = !0, !m || !X.value || He() || typeof requestAnimationFrame != "function") {
        P.value = i, v.value = e, T.value = n;
        return;
      }
      const F = P.value, H = v.value, le = T.value, ve = 240, ye = performance.now(), be = (Ce) => {
        const Re = Math.min(1, (Ce - ye) / ve), Oe = 1 - Math.pow(1 - Re, 3);
        P.value = F + (i - F) * Oe, v.value = H + (e - H) * Oe, T.value = le + (n - le) * Oe, Re < 1 ? U = requestAnimationFrame(be) : U = null;
      };
      U = requestAnimationFrame(be);
    }
    function d(i) {
      b && clearTimeout(b), M.value = i, b = setTimeout(() => {
        b = null, M.value === i && (M.value = null);
      }, 1500);
    }
    function a(i = !1) {
      if (!G.value.length) return;
      const { w: e, h: n } = y();
      if (e < 2 || n < 2) return;
      let m = 1 / 0, F = 1 / 0, H = -1 / 0, le = -1 / 0;
      for (const Pe of G.value)
        m = Math.min(m, Pe.x - Pe.w / 2), F = Math.min(F, Pe.y - Pe.h / 2), H = Math.max(H, Pe.x + Pe.w / 2), le = Math.max(le, Pe.y + Pe.h / 2);
      if (!Number.isFinite(m)) return;
      const ve = 76;
      m -= ve, F -= ve, H += ve, le += ve;
      const ye = Math.max(H - m, 1), be = Math.max(le - F, 1), Ce = Math.max(0.32, Math.min(e / ye, n / be, 1.18)), Re = o.selectedId && e > 760 ? -155 : 0, Oe = o.selectedId && e <= 760 ? -130 : 0, ft = (e - ye * Ce) / 2 + Re - m * Ce, Ze = (n - be * Ce) / 2 + Oe - F * Ce;
      et(ft, Ze, Ce, i);
    }
    function u(i, e) {
      if (!i) return;
      e?.ensureVisible && te.value.has(i) && !fe.value.has(i) && (l.value = "all", x.value = "", Y(te.value.get(i)) === "section" && (N.value = !0), Z && ie());
      const n = I.get(i);
      if (!n) return;
      const { w: m, h: F } = y();
      if (m < 2 || F < 2) return;
      const H = Math.max(T.value, 1.05), le = m > 760 ? -155 : 0, ve = m <= 760 ? -130 : 0, ye = m / 2 + le - n.x * H, be = F / 2 + ve - n.y * H;
      et(ye, be, H, e?.animate ?? !0), e?.pulse && d(i);
    }
    function Ne(i) {
      if (!o.active) return;
      const { w: e, h: n } = y();
      if ((e < 2 || n < 2) && ce < 40) {
        ce++, requestAnimationFrame(() => Ne(i));
        return;
      }
      ce = 0;
      const m = re();
      I.clear();
      for (const [F, H] of m) I.set(F, H);
      ie(), i && (o.selectedId && I.has(o.selectedId) ? u(o.selectedId, { animate: !1, pulse: o.focusNonce > 0, ensureVisible: !0 }) : (a(!1), requestAnimationFrame(() => {
        o.selectedId || a(!1);
      }))), X.value = !0;
    }
    function Ke() {
      if (!Q.value.length) {
        G.value = [], W.value = [], Z = "", X.value = !0;
        return;
      }
      const i = Q.value.map((n) => n.id).join("|") + "::" + o.edges.length;
      if (i === Z) {
        ie();
        return;
      }
      const e = !Z || !K;
      Z = i, o.active && wt(() => Ne(e));
    }
    function $t(i) {
      Se();
      const { w: e, h: n } = y(), m = Math.max(0.18, Math.min(4, T.value * i));
      P.value = e / 2 - (e / 2 - P.value) * (m / T.value), v.value = n / 2 - (n / 2 - v.value) * (m / T.value), T.value = m, K = !0;
    }
    function Vt(i) {
      i.preventDefault(), Se();
      const e = D.value?.getBoundingClientRect();
      if (!e) return;
      const n = i.clientX - e.left, m = i.clientY - e.top, F = i.deltaY < 0 ? 1.12 : 1 / 1.12, H = Math.max(0.18, Math.min(4, T.value * F));
      P.value = n - (n - P.value) * (H / T.value), v.value = m - (m - v.value) * (H / T.value), T.value = H, K = !0;
    }
    let tt = !1, rt = !1, Ue = { x: 0, y: 0, tx: 0, ty: 0 }, Qe = null, nt = !1, ct = { x: 0, y: 0 };
    function zt(i) {
      i.button === 0 && (Se(), tt = !0, rt = !1, Ue = { x: i.clientX, y: i.clientY, tx: P.value, ty: v.value }, window.addEventListener("mousemove", ut), window.addEventListener("mouseup", dt));
    }
    function ut(i) {
      tt && (Math.abs(i.clientX - Ue.x) + Math.abs(i.clientY - Ue.y) > 3 && (rt = !0), P.value = Ue.tx + (i.clientX - Ue.x), v.value = Ue.ty + (i.clientY - Ue.y), K = !0);
    }
    function dt() {
      tt && !rt && r("select", ""), tt = !1, window.removeEventListener("mousemove", ut), window.removeEventListener("mouseup", dt);
    }
    function Ct(i, e, n) {
      I.set(i, { x: e, y: n });
      const m = G.value.find((H) => H.id === i);
      m && (m.x = e, m.y = n);
      const F = /* @__PURE__ */ new Map();
      for (const H of o.edges) F.set(H.id, H);
      for (let H = 0; H < W.value.length; H++) {
        const le = W.value[H];
        if (le.from !== i && le.to !== i) continue;
        const ve = I.get(le.from), ye = I.get(le.to), be = F.get(le.id);
        ve && ye && be && (W.value[H] = ue(be, ve, ye));
      }
    }
    function Kt(i, e) {
      i.button === 0 && (i.stopPropagation(), Se(), Qe = e, nt = !1, ct = { x: i.clientX, y: i.clientY }, window.addEventListener("mousemove", pt), window.addEventListener("mouseup", vt));
    }
    function pt(i) {
      if (!Qe || !D.value) return;
      if (!nt) {
        if (Math.hypot(i.clientX - ct.x, i.clientY - ct.y) < 3) return;
        nt = !0;
      }
      const e = D.value.getBoundingClientRect(), n = (i.clientX - e.left - P.value) / T.value, m = (i.clientY - e.top - v.value) / T.value;
      !Number.isFinite(n) || !Number.isFinite(m) || (ee = { id: Qe, x: n, y: m }, j === null && (j = requestAnimationFrame(() => {
        if (j = null, ee) {
          const F = ee;
          ee = null, Ct(F.id, F.x, F.y);
        }
      })));
    }
    function vt() {
      const i = Qe, e = nt;
      Qe = null, j !== null && (cancelAnimationFrame(j), j = null), ee && (Ct(ee.id, ee.x, ee.y), ee = null), window.removeEventListener("mousemove", pt), window.removeEventListener("mouseup", vt), !e && i && r("select", o.selectedId === i ? "" : i);
    }
    function gt(i) {
      if (!i) return;
      const e = Y(i);
      e === "section" && i.page_id ? r("open-page", { pageId: i.page_id, sectionSlug: i.section_slug }) : e === "page" ? r("open-page", { pageId: i.id }) : e === "topic" && r("open-topic", i.id);
    }
    function It(i) {
      const e = te.value.get(i);
      e && gt(e);
    }
    function Mt() {
      gt(V.value);
    }
    function Xt(i) {
      return !!Le.value && !Le.value.has(i);
    }
    function Yt(i) {
      const e = ["wkg-edge", `is-${i.edge_type}`];
      return Le.value && (Le.value.has(i.from) && Le.value.has(i.to) ? e.push("lit") : e.push("faded")), e;
    }
    function Tt(i) {
      if (!o.active) return;
      const e = i.target?.tagName;
      e === "INPUT" || e === "TEXTAREA" || i.target?.isContentEditable || i.metaKey || i.ctrlKey || i.altKey || (i.key === "Enter" && V.value ? (i.preventDefault(), Mt()) : i.key === "Escape" ? o.selectedId ? (i.preventDefault(), r("select", "")) : (i.preventDefault(), r("back-to-pages")) : i.key.toLowerCase() === "f" && (i.preventDefault(), a(!0)));
    }
    return _t(() => window.addEventListener("keydown", Tt)), me(() => [o.concepts, o.edges], () => Ke(), { immediate: !0 }), me([l, N, x], () => {
      Z && ie();
    }), me(() => o.selectedId, (i) => {
      o.active && i && I.has(i) && u(i, { animate: !0, ensureVisible: !0 });
    }), me(
      () => [o.active, o.focusNonce],
      ([i, e], [, n]) => {
        i && wt(() => {
          if (!I.size && Q.value.length) {
            Ne(!0);
            return;
          }
          o.selectedId && (e !== n || !K) ? u(o.selectedId, { animate: K, pulse: !0, ensureVisible: !0 }) : !K && G.value.length && a(!1);
        });
      }
    ), me(c, (i) => {
      i && !q && (q = new ResizeObserver((e) => {
        if (!o.active) return;
        const n = e[0]?.contentRect;
        !n || n.width < 2 || n.height < 2 || (E && clearTimeout(E), E = setTimeout(() => {
          !o.active || !Z || K || a(!1);
        }, 120));
      }), q.observe(i));
    }), Xe(() => {
      window.removeEventListener("keydown", Tt), q?.disconnect(), Se(), _e(), j !== null && cancelAnimationFrame(j), E && clearTimeout(E), b && clearTimeout(b), window.removeEventListener("mousemove", ut), window.removeEventListener("mouseup", dt), window.removeEventListener("mousemove", pt), window.removeEventListener("mouseup", vt);
    }), f({ fit: a, focusNode: u }), (i, e) => (s(), p("div", Oo, [
      t("div", Go, [
        t("div", Wo, [
          $(h(O), {
            icon: "tabler:search",
            "aria-hidden": "true"
          }),
          st(t("input", {
            "onUpdate:modelValue": e[0] || (e[0] = (n) => x.value = n),
            type: "text",
            class: "wkg-search-input",
            placeholder: "Filter pages, # sections, topics…",
            "aria-label": "Filter graph nodes"
          }, null, 512), [
            [Bt, x.value]
          ]),
          x.value ? (s(), p("button", {
            key: 0,
            type: "button",
            class: "wkg-search-clear",
            "aria-label": "Clear filter",
            onClick: e[1] || (e[1] = (n) => x.value = "")
          }, [
            $(h(O), {
              icon: "tabler:x",
              "aria-hidden": "true"
            })
          ])) : L("", !0)
        ]),
        t("div", Bo, [
          t("button", {
            type: "button",
            class: oe(["wkg-pill", { on: l.value === "all" }]),
            onClick: e[2] || (e[2] = (n) => l.value = "all")
          }, [
            e[16] || (e[16] = ne(" All ", -1)),
            t("span", null, _(we.value.all), 1)
          ], 2),
          t("button", {
            type: "button",
            class: oe(["wkg-pill", { on: l.value === "pages" }]),
            onClick: e[3] || (e[3] = (n) => l.value = "pages")
          }, [
            e[17] || (e[17] = ne(" Pages ", -1)),
            t("span", null, _(we.value.pages), 1)
          ], 2),
          t("button", {
            type: "button",
            class: oe(["wkg-pill is-sec", { on: l.value === "sections" }]),
            onClick: e[4] || (e[4] = (n) => l.value = "sections")
          }, [
            e[18] || (e[18] = ne(" # Sections ", -1)),
            t("span", null, _(we.value.sections), 1)
          ], 2),
          we.value.topics ? (s(), p("button", {
            key: 0,
            type: "button",
            class: oe(["wkg-pill is-topic", { on: l.value === "topics" }]),
            onClick: e[5] || (e[5] = (n) => l.value = "topics")
          }, [
            e[19] || (e[19] = ne(" Topics ", -1)),
            t("span", null, _(we.value.topics), 1)
          ], 2)) : L("", !0),
          we.value.orphans ? (s(), p("button", {
            key: 1,
            type: "button",
            class: oe(["wkg-pill is-warn", { on: l.value === "orphans" }]),
            onClick: e[6] || (e[6] = (n) => l.value = "orphans")
          }, [
            e[20] || (e[20] = ne(" Orphans ", -1)),
            t("span", null, _(we.value.orphans), 1)
          ], 2)) : L("", !0)
        ]),
        t("button", {
          type: "button",
          class: oe(["wkg-toggle-chip doc-wide", { on: N.value }]),
          onClick: e[7] || (e[7] = (n) => N.value = !N.value)
        }, [
          $(h(O), {
            icon: "tabler:link",
            "aria-hidden": "true"
          }),
          e[21] || (e[21] = t("span", null, "Section links", -1))
        ], 2),
        e[22] || (e[22] = t("span", { class: "doc-grow" }, null, -1)),
        at(i.$slots, "view-switch"),
        $(h(We), {
          icon: "tabler:refresh",
          label: "Refresh graph",
          size: "sm",
          spin: w.loading,
          onClick: e[8] || (e[8] = (n) => r("reload"))
        }, null, 8, ["spin"])
      ]),
      t("div", {
        ref_key: "containerRef",
        ref: c,
        class: "wkg-canvas-wrap"
      }, [
        (s(), p("svg", {
          ref_key: "svgRef",
          ref: D,
          class: "wkg-svg",
          onWheel: Vt,
          onMousedown: zt,
          onContextmenu: e[9] || (e[9] = Ae(() => {
          }, ["prevent"]))
        }, [
          e[26] || (e[26] = Dt('<defs><pattern id="wkg-dots" width="28" height="28" patternUnits="userSpaceOnUse"><circle cx="1.5" cy="1.5" r="1.1" class="wkg-dot"></circle></pattern><marker id="wkg-arrow-sec" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M 1 1 L 9 5 L 1 9 z" class="wkg-arrow-sec"></path></marker><marker id="wkg-arrow-page" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse"><path d="M 1 1 L 9 5 L 1 9 z" class="wkg-arrow-page"></path></marker></defs><rect x="-50%" y="-50%" width="200%" height="200%" fill="url(#wkg-dots)" class="wkg-grid-bg"></rect>', 2)),
          t("g", {
            transform: `translate(${P.value},${v.value}) scale(${T.value})`,
            style: bt({ opacity: X.value ? 1 : 0, transition: "opacity .2s ease" })
          }, [
            t("g", Uo, [
              (s(!0), p(J, null, de(W.value, (n) => (s(), p("path", {
                key: n.id,
                d: n.path,
                class: oe(Yt(n)),
                "marker-end": n.edge_type === "section_link" ? "url(#wkg-arrow-sec)" : n.edge_type === "links_to" ? "url(#wkg-arrow-page)" : void 0
              }, null, 10, Vo))), 128))
            ]),
            t("g", zo, [
              (s(!0), p(J, null, de(G.value, (n) => (s(), p("g", {
                key: n.id,
                transform: `translate(${n.x},${n.y})`,
                class: oe(["wkg-node", [`kind-${n.kind}`, { dim: Xt(n.id), sel: n.id === w.selectedId, hov: n.id === A.value, pulsing: n.id === M.value }]]),
                "data-node-id": n.id,
                onMousedown: (m) => Kt(m, n.id),
                onMouseenter: (m) => Ye(n.id),
                onMouseleave: je,
                onDblclick: Ae((m) => gt(n.node), ["stop"])
              }, [
                n.id === M.value && n.kind !== "topic" ? (s(), p("rect", {
                  key: 0,
                  x: -n.w / 2 - 8,
                  y: -n.h / 2 - 8,
                  width: n.w + 16,
                  height: n.h + 16,
                  rx: n.kind === "section" ? 20 : 14,
                  class: oe(["wkg-focus-pulse", n.kind])
                }, null, 10, Xo)) : n.id === M.value && n.kind === "topic" ? (s(), p("circle", Yo)) : L("", !0),
                n.kind === "topic" ? (s(), p(J, { key: 2 }, [
                  e[23] || (e[23] = t("circle", {
                    r: "32",
                    class: "wkg-topic-halo"
                  }, null, -1)),
                  e[24] || (e[24] = t("rect", {
                    x: "-15",
                    y: "-15",
                    width: "30",
                    height: "30",
                    rx: "7",
                    transform: "rotate(45)",
                    class: "wkg-topic-shape"
                  }, null, -1)),
                  t("text", jo, _(h(kt)(n.node.label, 24)), 1)
                ], 64)) : n.kind === "section" ? (s(), p(J, { key: 3 }, [
                  t("rect", {
                    x: -n.w / 2,
                    y: -n.h / 2,
                    width: n.w,
                    height: n.h,
                    rx: "14",
                    class: "wkg-sec-shape"
                  }, null, 8, Qo),
                  t("text", Zo, " # " + _(h(kt)(n.node.label, 22)), 1)
                ], 64)) : (s(), p(J, { key: 4 }, [
                  t("rect", {
                    x: -n.w / 2,
                    y: -n.h / 2,
                    width: n.w,
                    height: n.h,
                    rx: "10",
                    class: oe(["wkg-page-shape", { home: n.node.is_home }])
                  }, null, 10, Jo),
                  t("text", qo, _(h(kt)(n.node.label, 24)), 1),
                  (n.node.incoming_links || 0) > 0 ? (s(), p("g", {
                    key: 0,
                    transform: `translate(${n.w / 2 - 4}, ${-n.h / 2 + 2})`
                  }, [
                    e[25] || (e[25] = t("circle", {
                      r: "9",
                      class: "wkg-badge-bg"
                    }, null, -1)),
                    t("text", ta, _(n.node.incoming_links), 1)
                  ], 8, ea)) : L("", !0)
                ], 64))
              ], 42, Ko))), 128))
            ])
          ], 12, Ho)
        ], 544)),
        e[31] || (e[31] = Dt('<div class="wkg-legend"><span class="wkg-leg-item"><i class="wkg-swatch page"></i>Page</span><span class="wkg-leg-item"><i class="wkg-swatch sec"></i># Linked Section</span><span class="wkg-leg-item"><i class="wkg-swatch topic"></i>Topic</span><span class="wkg-leg-item"><i class="wkg-line sec"></i>Section link</span></div>', 1)),
        t("div", {
          class: oe(["wkg-zoom", { "with-preview": !!V.value }])
        }, [
          t("button", {
            type: "button",
            class: "gx-ctrl",
            title: "Zoom in",
            "aria-label": "Zoom in",
            onClick: e[10] || (e[10] = (n) => $t(1.25))
          }, [
            $(h(O), {
              icon: "tabler:plus",
              "aria-hidden": "true"
            })
          ]),
          t("span", na, _(Math.round(T.value * 100)) + "%", 1),
          t("button", {
            type: "button",
            class: "gx-ctrl",
            title: "Zoom out",
            "aria-label": "Zoom out",
            onClick: e[11] || (e[11] = (n) => $t(0.8))
          }, [
            $(h(O), {
              icon: "tabler:minus",
              "aria-hidden": "true"
            })
          ]),
          t("button", {
            type: "button",
            class: "gx-ctrl fit",
            title: "Fit graph (F)",
            "aria-label": "Fit graph",
            onClick: e[12] || (e[12] = (n) => a(!0))
          }, [
            $(h(O), {
              icon: "tabler:focus-centered",
              "aria-hidden": "true"
            })
          ])
        ], 2),
        $(Zt, { name: "gx-ins-fade" }, {
          default: ae(() => [
            V.value ? (s(), p("aside", ia, [
              t("div", oa, [
                t("span", {
                  class: oe(["wkg-prev-badge", Y(V.value)])
                }, [
                  $(h(O), {
                    icon: Y(V.value) === "section" ? "tabler:hash" : Y(V.value) === "topic" ? "tabler:topology-star-3" : "tabler:file-text",
                    "aria-hidden": "true"
                  }, null, 8, ["icon"]),
                  t("span", null, _(Y(V.value) === "section" ? "Linked Section" : Y(V.value) === "topic" ? "Topic" : "Wiki Page"), 1)
                ], 2),
                V.value.updated_at || V.value.created_at ? (s(), p("span", aa, _(h(yt)(V.value.updated_at || V.value.created_at)), 1)) : L("", !0),
                t("button", {
                  type: "button",
                  class: "gx-ins-x",
                  "aria-label": "Close preview",
                  onClick: e[13] || (e[13] = (n) => r("select", ""))
                }, [
                  $(h(O), {
                    icon: "tabler:x",
                    "aria-hidden": "true"
                  })
                ])
              ]),
              t("h3", sa, _(V.value.label), 1),
              Y(V.value) === "section" && V.value.page_title && V.value.page_id ? (s(), p("button", {
                key: 0,
                type: "button",
                class: "wkg-prev-parent",
                onClick: e[14] || (e[14] = (n) => r("select", V.value.page_id))
              }, [
                $(h(O), {
                  icon: "tabler:file-text",
                  "aria-hidden": "true"
                }),
                t("span", la, [
                  e[27] || (e[27] = ne("Inside ", -1)),
                  t("b", null, _(V.value.page_title), 1)
                ])
              ])) : V.value.description || k.value ? (s(), p("p", ra, _(V.value.description || k.value), 1)) : L("", !0),
              t("div", ca, [
                $(h(qe), {
                  variant: "primary",
                  icon: Y(V.value) === "section" ? "tabler:arrow-right" : Y(V.value) === "topic" ? "tabler:folders" : "tabler:pencil",
                  onClick: Mt
                }, {
                  default: ae(() => [
                    ne(_(Y(V.value) === "section" ? "Jump to § Section" : Y(V.value) === "topic" ? he.value.length ? `Browse ${he.value.length} ${he.value.length === 1 ? "page" : "pages"}` : "View in Wiki" : "Open page"), 1)
                  ]),
                  _: 1
                }, 8, ["icon"]),
                Y(V.value) === "section" && V.value.page_id ? (s(), pe(h(qe), {
                  key: 0,
                  variant: "ghost",
                  small: "",
                  icon: "tabler:file-text",
                  onClick: e[15] || (e[15] = (n) => r("open-page", { pageId: V.value.page_id }))
                }, {
                  default: ae(() => [...e[28] || (e[28] = [
                    ne("Full page", -1)
                  ])]),
                  _: 1
                })) : L("", !0),
                e[29] || (e[29] = t("kbd", {
                  class: "wkg-enter-hint doc-wide",
                  title: "Press Enter to open"
                }, "↵", -1))
              ]),
              t("div", ua, [
                Me.value.length ? (s(), p("div", da, [
                  t("div", pa, "Sections (" + _(Me.value.length) + ")", 1),
                  t("div", va, [
                    (s(!0), p(J, null, de(Me.value, (n) => (s(), p("button", {
                      key: n.slug,
                      type: "button",
                      class: "wkg-prev-sec-chip",
                      onClick: (m) => r("open-page", { pageId: V.value.id, sectionSlug: n.slug })
                    }, [
                      $(h(O), {
                        icon: "tabler:hash",
                        "aria-hidden": "true"
                      }),
                      t("span", fa, _(n.title), 1)
                    ], 8, ga))), 128))
                  ])
                ])) : L("", !0),
                he.value.length ? (s(), p("div", ha, [
                  t("div", ka, "Pages in topic (" + _(he.value.length) + ")", 1),
                  (s(!0), p(J, null, de(he.value, (n) => (s(), p("div", {
                    key: n.id,
                    class: "wkg-prev-rel-row"
                  }, [
                    t("button", {
                      type: "button",
                      class: "wkg-prev-rel",
                      onMouseenter: (m) => ke(n.id),
                      onClick: (m) => r("open-page", { pageId: n.id })
                    }, [
                      t("span", wa, _(n.label), 1),
                      n.description ? (s(), p("span", ya, _(n.description), 1)) : L("", !0)
                    ], 40, ma),
                    t("button", {
                      type: "button",
                      class: "wkg-prev-rel-go",
                      title: "Focus page in graph",
                      "aria-label": "Focus page in graph",
                      onClick: (m) => r("select", n.id)
                    }, [
                      $(h(O), {
                        icon: "tabler:focus-2",
                        "aria-hidden": "true"
                      })
                    ], 8, ba)
                  ]))), 128))
                ])) : L("", !0),
                V.value.topics?.length ? (s(), p("div", _a, [
                  e[30] || (e[30] = t("div", { class: "wkg-prev-gh" }, "Topics", -1)),
                  t("div", xa, [
                    (s(!0), p(J, null, de(V.value.topics, (n) => (s(), p("button", {
                      key: n.id,
                      type: "button",
                      class: "wkr-topic-chip",
                      onClick: (m) => te.value.has(n.id) ? r("select", n.id) : r("open-topic", n.id)
                    }, [
                      $(h(O), {
                        icon: "tabler:topology-star-3",
                        "aria-hidden": "true"
                      }),
                      t("span", Ca, _(n.label), 1)
                    ], 8, $a))), 128))
                  ])
                ])) : L("", !0),
                xe.value.length ? (s(), p("div", Ia, [
                  t("div", Ma, "Linked from (" + _(xe.value.length) + ")", 1),
                  (s(!0), p(J, null, de(xe.value, (n) => (s(), p("div", {
                    key: n.id,
                    class: "wkg-prev-rel-row"
                  }, [
                    t("button", {
                      type: "button",
                      class: "wkg-prev-rel",
                      onMouseenter: (m) => ke(n.from_node_id),
                      onClick: (m) => r("select", n.from_node_id)
                    }, [
                      t("span", Sa, _(n.from_label || te.value.get(n.from_node_id)?.label || n.from_node_id.slice(0, 8)), 1),
                      n.context_snippet ? (s(), p("span", Pa, _(n.context_snippet), 1)) : L("", !0)
                    ], 40, Ta),
                    te.value.has(n.from_node_id) ? (s(), p("button", {
                      key: 0,
                      type: "button",
                      class: "wkg-prev-rel-go",
                      title: "Open directly",
                      "aria-label": "Open directly",
                      onClick: (m) => It(n.from_node_id)
                    }, [
                      $(h(O), {
                        icon: "tabler:arrow-up-right",
                        "aria-hidden": "true"
                      })
                    ], 8, Da)) : L("", !0)
                  ]))), 128))
                ])) : L("", !0),
                $e.value.length ? (s(), p("div", La, [
                  t("div", Na, "Links to (" + _($e.value.length) + ")", 1),
                  (s(!0), p(J, null, de($e.value, (n) => (s(), p("div", {
                    key: n.id,
                    class: "wkg-prev-rel-row"
                  }, [
                    t("button", {
                      type: "button",
                      class: "wkg-prev-rel",
                      onMouseenter: (m) => ke(n.to_node_id),
                      onClick: (m) => r("select", n.to_node_id)
                    }, [
                      t("span", Ea, _(n.to_label || te.value.get(n.to_node_id)?.label || n.to_node_id.slice(0, 8)), 1),
                      n.link_text ? (s(), p("span", Aa, _(n.link_text), 1)) : L("", !0)
                    ], 40, Ra),
                    te.value.has(n.to_node_id) ? (s(), p("button", {
                      key: 0,
                      type: "button",
                      class: "wkg-prev-rel-go",
                      title: "Open directly",
                      "aria-label": "Open directly",
                      onClick: (m) => It(n.to_node_id)
                    }, [
                      $(h(O), {
                        icon: "tabler:arrow-up-right",
                        "aria-hidden": "true"
                      })
                    ], 8, Fa)) : L("", !0)
                  ]))), 128))
                ])) : L("", !0),
                !xe.value.length && !$e.value.length && !Me.value.length && !he.value.length ? (s(), p("p", Oa, " No direct links yet. ")) : L("", !0)
              ])
            ])) : L("", !0)
          ]),
          _: 1
        })
      ], 512)
    ]));
  }
}), Wa = { class: "kb-page" }, Ba = ["disabled"], Ha = {
  key: 4,
  class: "kb-surface-host"
}, Ua = {
  class: "wk-view-seg",
  role: "tablist",
  "aria-label": "Wiki mode"
}, Va = {
  class: "wk-view-seg",
  role: "tablist",
  "aria-label": "Wiki mode"
}, Wt = "kb10:wiki:view", za = /* @__PURE__ */ Be({
  __name: "KbWiki",
  setup(w) {
    const f = fn(), g = hn(), o = B(() => f.value.config?.kb_id || ""), r = B(() => f.value.config?.route || "");
    let l = !1;
    function N() {
      const y = f.value.config?.view;
      return y === "graph" || y === "wiki" ? y : localStorage.getItem(Wt) === "graph" ? "graph" : "wiki";
    }
    const x = S(N()), A = S(x.value === "graph"), M = S(0), k = S(!1), c = S(""), D = S("");
    function P(y, R) {
      y === "graph" ? (A.value = !0, k.value = !1, R?.focusGraph && M.value++) : R?.fromGraph !== void 0 && (k.value = R.fromGraph), x.value = y;
      try {
        localStorage.setItem(Wt, y);
      } catch {
      }
    }
    me(() => f.value.config?.view, (y) => {
      y === "graph" && x.value !== "graph" ? _e() : y === "wiki" && x.value !== "wiki" && P("wiki", { fromGraph: !1 });
    });
    const v = S(!1), T = S(""), X = S(""), K = S([]), I = S([]), G = S(null), W = S(""), Z = S(""), ce = S(0), q = S(null), E = S(!1), C = B(() => {
      const y = q.value;
      return y ? y.error ? `Graph enrichment failed: ${y.error}` : y.agent_missing ? y.agent_error || "The configured enrichment agent is unavailable; documents fall back to default placement." : "" : "";
    }), b = B(() => !!q.value?.error);
    async function U() {
      if (!(!o.value || E.value)) {
        E.value = !0;
        try {
          await Ve.post(`/api/v1/kb10/${encodeURIComponent(o.value)}/enrichment`), q.value = null;
        } catch (y) {
          Je.handleError(y?.response?.status === 401 ? "auth-expired" : "other", y);
        } finally {
          E.value = !1;
        }
      }
    }
    const j = B(() => {
      const y = /* @__PURE__ */ new Map();
      for (const R of K.value) y.set(R.id, R);
      return y;
    }), ee = B(() => new Set((G.value?.pages || []).map((y) => y.id)));
    function Ie(y) {
      return {
        home: y.home || null,
        description: y.description || "",
        pages: Array.isArray(y.pages) ? y.pages : [],
        topics: Array.isArray(y.topics) ? y.topics : [],
        top_sections: Array.isArray(y.top_sections) ? y.top_sections : [],
        total_links: Number(y.total_links) || 0
      };
    }
    let Q = 0;
    const te = S(!1);
    async function Y(y = !1) {
      const R = o.value;
      if (!R || te.value) return;
      const ue = ++Q;
      y || (v.value = !0), T.value = "";
      try {
        const re = await Ve.get(
          `/api/v1/kb10/${encodeURIComponent(R)}/graph?include_indexing=true&include_sections=true&include_tree=true`
        );
        if (ue !== Q || o.value !== R) return;
        const ie = re?.data;
        if (ie?.success) {
          K.value = ie.nodes || [], I.value = ie.edges || [], X.value = cn(ie.pending_source);
          const Se = ie.enrichment || {};
          if (q.value = Se.error || Se.agent_missing ? Se : null, ie.wiki_tree && typeof ie.wiki_tree == "object")
            G.value = Ie(ie.wiki_tree);
          else {
            const He = await Ve.get(`/api/v1/kb10/${encodeURIComponent(R)}/wiki/tree`).catch(() => null);
            if (ue !== Q || o.value !== R) return;
            He?.data?.success && (G.value = Ie(He.data));
          }
        } else
          T.value = ie?.error && Et(ie.error) ? Rt : ie?.error || "";
        W.value && !j.value.has(W.value) && !ee.value.has(W.value) && (W.value = ""), !W.value && r.value && (j.value.has(r.value) || ee.value.has(r.value)) && De(r.value), ce.value++;
      } catch (re) {
        if (ue !== Q) return;
        const ie = re?.response?.data?.error || re?.message || "could not load the knowledge base";
        T.value = Et(ie) ? Rt : ie, Je.handleError(re?.response?.status === 401 ? "auth-expired" : "other", re);
      } finally {
        ue === Q && !y && (v.value = !1);
      }
    }
    function De(y) {
      if ((y || "") !== (W.value || "")) {
        if (!y) {
          W.value = "";
          return;
        }
        !j.value.has(y) && !ee.value.has(y) || (l = !0, W.value = y, l = !1);
      }
    }
    me(W, (y) => {
      l || g("navigate", y || "");
    }), me(r, (y) => De(y));
    let we = null;
    function fe() {
      we && (clearTimeout(we), we = null);
    }
    function se() {
      te.value || !o.value || (fe(), we = setTimeout(() => {
        we = null, ot(o.value), Y(!0);
      }, 400));
    }
    function V() {
      te.value = !0, Q++, fe(), v.value = !1;
    }
    let xe = null, $e = 0;
    function he(y) {
      const R = ++$e;
      if (te.value = !1, xe && (xe(), xe = null), !y) return;
      const ue = un(
        y,
        () => {
          R === $e && se();
        },
        () => {
          R === $e && V();
        }
      );
      if (R !== $e) {
        ue && ue();
        return;
      }
      xe = ue;
    }
    function Me(y) {
      if (y.altKey && !y.metaKey && !y.ctrlKey && y.key.toLowerCase() === "g") {
        const R = y.target?.tagName;
        if (R === "INPUT" || R === "TEXTAREA") return;
        y.preventDefault(), x.value === "graph" ? P("wiki", { fromGraph: !1 }) : _e();
      }
    }
    _t(() => window.addEventListener("keydown", Me)), Xe(() => {
      $e++, fe(), window.removeEventListener("keydown", Me), xe && xe();
    }), me(o, (y, R) => {
      R && R !== y && ot(R), fe(), W.value = "", Z.value = "", D.value = "", k.value = !1, c.value = "", X.value = "", G.value = null, he(y), Y();
    }, { immediate: !0 });
    function Le(y) {
      y !== W.value && (W.value = y), x.value === "wiki" && y !== c.value && (k.value = !1);
    }
    function Fe(y) {
      D.value = "", W.value = y.pageId, Z.value = y.sectionSlug || "";
      const R = y.sectionSlug ? `sec:${y.pageId}#${y.sectionSlug}` : "";
      c.value = R && j.value.has(R) ? R : y.pageId, P("wiki", { fromGraph: !0 });
    }
    function ze(y) {
      D.value = y, W.value = "", Z.value = "", c.value = y, P("wiki", { fromGraph: !0 });
    }
    function ke(y) {
      if (y && j.value.has(y)) return y;
      if (W.value && Z.value) {
        const R = `sec:${W.value}#${Z.value}`;
        if (j.value.has(R)) return R;
      }
      return W.value && j.value.has(W.value) ? W.value : D.value && j.value.has(D.value) ? D.value : c.value && j.value.has(c.value) ? c.value : "";
    }
    function _e(y) {
      const R = ke(y);
      R && (W.value = R), P("graph", { focusGraph: !!R });
    }
    function Ye() {
      P("wiki", { fromGraph: !1 });
    }
    function je() {
      o.value && (ot(o.value), g("kb-changed", { kb_id: o.value })), Y(!0);
    }
    function Te() {
      o.value && ot(o.value), Y();
    }
    return (y, R) => (s(), p("div", Wa, [
      T.value ? (s(), pe(h(mt), {
        key: 0,
        tone: "info"
      }, {
        default: ae(() => [
          ne(_(T.value), 1)
        ]),
        _: 1
      })) : L("", !0),
      X.value ? (s(), pe(h(mt), {
        key: 1,
        role: "status"
      }, {
        default: ae(() => [
          ne(_(X.value), 1)
        ]),
        _: 1
      })) : L("", !0),
      C.value ? (s(), pe(h(mt), {
        key: 2,
        tone: "warn"
      }, {
        default: ae(() => [
          ne(_(C.value) + " ", 1),
          b.value ? (s(), p("button", {
            key: 0,
            type: "button",
            class: "kx-notice-action",
            disabled: E.value,
            onClick: U
          }, _(E.value ? "Retrying…" : "Retry"), 9, Ba)) : L("", !0)
        ]),
        _: 1
      })) : L("", !0),
      v.value && !K.value.length && !G.value?.pages?.length ? (s(), pe(h(yn), {
        key: 3,
        icon: x.value === "graph" ? "tabler:topology-star-3" : void 0,
        label: x.value === "graph" ? "Building the wiki graph…" : void 0
      }, null, 8, ["icon", "label"])) : (s(), p("div", Ha, [
        st($(Eo, {
          class: "kb-view",
          "kb-id": o.value,
          concepts: K.value,
          edges: I.value,
          "wiki-tree": G.value,
          "selected-id": W.value,
          "target-section": Z.value,
          "active-topic-id": D.value,
          "opened-from-graph": k.value,
          active: x.value === "wiki",
          "kb-deleted": te.value,
          "connections-nonce": ce.value,
          loading: v.value,
          onSelect: Le,
          "onUpdate:activeTopicId": R[2] || (R[2] = (ue) => D.value = ue),
          onOpenGraph: _e,
          onChanged: je,
          onReload: Te
        }, {
          "view-switch": ae(() => [
            t("div", Ua, [
              t("button", {
                type: "button",
                role: "tab",
                class: "wk-seg-btn on",
                "aria-selected": "true",
                onClick: R[0] || (R[0] = (ue) => P("wiki", { fromGraph: !1 }))
              }, [
                $(h(O), {
                  icon: "tabler:book-2",
                  "aria-hidden": "true"
                }),
                R[5] || (R[5] = t("span", null, "Pages", -1))
              ]),
              t("button", {
                type: "button",
                role: "tab",
                class: "wk-seg-btn",
                "aria-selected": "false",
                onClick: R[1] || (R[1] = (ue) => _e())
              }, [
                $(h(O), {
                  icon: "tabler:topology-star-3",
                  "aria-hidden": "true"
                }),
                R[6] || (R[6] = t("span", null, "Graph", -1))
              ])
            ])
          ]),
          _: 1
        }, 8, ["kb-id", "concepts", "edges", "wiki-tree", "selected-id", "target-section", "active-topic-id", "opened-from-graph", "active", "kb-deleted", "connections-nonce", "loading"]), [
          [Lt, x.value === "wiki"]
        ]),
        A.value ? st((s(), pe(Ga, {
          key: 0,
          class: "kb-view",
          "kb-id": o.value,
          concepts: K.value,
          edges: I.value,
          "selected-id": W.value,
          active: x.value === "graph",
          "focus-nonce": M.value,
          loading: v.value,
          onSelect: Le,
          onOpenPage: Fe,
          onOpenTopic: ze,
          onBackToPages: Ye,
          onReload: Te
        }, {
          "view-switch": ae(() => [
            t("div", Va, [
              t("button", {
                type: "button",
                role: "tab",
                class: "wk-seg-btn",
                "aria-selected": "false",
                onClick: R[3] || (R[3] = (ue) => P("wiki", { fromGraph: !1 }))
              }, [
                $(h(O), {
                  icon: "tabler:book-2",
                  "aria-hidden": "true"
                }),
                R[7] || (R[7] = t("span", null, "Pages", -1))
              ]),
              t("button", {
                type: "button",
                role: "tab",
                class: "wk-seg-btn on",
                "aria-selected": "true",
                onClick: R[4] || (R[4] = (ue) => P("graph"))
              }, [
                $(h(O), {
                  icon: "tabler:topology-star-3",
                  "aria-hidden": "true"
                }),
                R[8] || (R[8] = t("span", null, "Graph", -1))
              ])
            ])
          ]),
          _: 1
        }, 8, ["kb-id", "concepts", "edges", "selected-id", "active", "focus-nonce", "loading"])), [
          [Lt, x.value === "graph"]
        ]) : L("", !0)
      ]))
    ]));
  }
}), qa = {
  rootComponent: za
};
export {
  qa as mountConfig
};
