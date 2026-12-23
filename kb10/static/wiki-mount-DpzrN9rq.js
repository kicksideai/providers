import { defineComponent as Ne, openBlock as c, createElementBlock as k, createElementVNode as e, createVNode as C, unref as f, toDisplayString as w, createCommentVNode as N, ref as D, computed as W, normalizeClass as ee, Fragment as q, renderList as re, withModifiers as Me, normalizeStyle as Ke, renderSlot as Ve, createBlock as te, withCtx as J, createTextVNode as j, watch as ge, nextTick as rt, withDirectives as ct, vModelText as dt, onBeforeUnmount as Qe, defineAsyncComponent as kt, onMounted as ht, onUnmounted as ft, createStaticVNode as qe, Transition as ut } from "vue";
import { Icon as A } from "@iconify/vue";
import { api as Re, host as Be } from "@wippy-fe/proxy";
import { d as Le, r as et, e as mt, h as tt, u as yt, a as wt, b as bt, n as He, k as _t, j as xt, m as Ye, o as $t, l as Ct, p as It, c as Mt, t as Xe, _ as Ge, f as St, E as nt, i as it, s as Tt } from "./AddPanel.vue_vue_type_script_setup_true_lang-DQaF_ctI.js";
import { _ as Ue } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
import { u as Pt, a as Dt } from "./wc-runtime-CuuaQDIp.js";
const Lt = { class: "kx-loading kx-loading-centered" }, Rt = { class: "kx-loading-inner" }, Nt = { key: 0 }, Et = /* @__PURE__ */ Ne({
  __name: "KbLoading",
  props: {
    icon: { default: "tabler:loader-2" },
    label: {}
  },
  setup(y) {
    return (g, p) => (c(), k("div", Lt, [
      e("div", Rt, [
        C(f(A), {
          icon: y.icon,
          class: "spin",
          "aria-hidden": "true"
        }, null, 8, ["icon"]),
        y.label ? (c(), k("span", Nt, w(y.label), 1)) : N("", !0)
      ])
    ]));
  }
}), At = { class: "wkt-root" }, Ot = { class: "wkt-section" }, Wt = {
  key: 0,
  class: "kx-rail-count"
}, Bt = { class: "wkt-sec-label" }, Ht = {
  key: 0,
  class: "wkt-drop-hint"
}, Ut = {
  key: 0,
  class: "wkt-tree",
  role: "tree",
  "aria-label": "Wiki pages"
}, Vt = ["draggable", "onDragstart", "onDragover", "onDragleave", "onDrop", "onContextmenu"], Ft = ["aria-label", "onClick"], zt = {
  key: 1,
  class: "wkt-chev-spacer",
  "aria-hidden": "true"
}, Yt = ["onClick"], Xt = { class: "wkt-title kx-cut" }, Gt = {
  key: 0,
  class: "wkt-live-dot",
  title: "Editing now"
}, Kt = ["title"], Qt = {
  key: 2,
  class: "wkt-row-acts"
}, jt = ["onClick"], Zt = ["onClick"], Jt = {
  key: 1,
  class: "wkt-empty"
}, qt = {
  key: 0,
  class: "wkt-section wkt-topics"
}, en = { class: "kx-rail-count" }, tn = {
  key: 0,
  class: "wkt-topic-list"
}, nn = ["onClick"], on = { class: "kx-cut" }, sn = {
  key: 0,
  class: "kx-rail-count"
}, ot = /* @__PURE__ */ Ne({
  __name: "WikiPageTree",
  props: {
    pages: {},
    topics: {},
    selectedPageId: {},
    activeTopicId: {},
    homeActive: { type: Boolean },
    canWrite: { type: Boolean }
  },
  emits: ["select-home", "select-page", "select-topic", "create-subpage", "reparent", "context"],
  setup(y, { emit: g }) {
    const p = y, i = g, d = D(/* @__PURE__ */ new Set()), l = D(!0), I = D(null), x = D(null), M = D(!1), b = W(() => {
      const P = /* @__PURE__ */ new Map();
      for (const _ of p.pages) P.set(_.id, _);
      return P;
    }), v = W(() => {
      const P = /* @__PURE__ */ new Map(), _ = (m, S) => m.is_home !== S.is_home ? m.is_home ? -1 : 1 : m.position !== S.position ? m.position - S.position : (m.title || "").localeCompare(S.title || "");
      for (const m of p.pages) {
        const S = m.parent_page_id && b.value.has(m.parent_page_id) ? m.parent_page_id : "", Y = P.get(S) || [];
        Y.push(m), P.set(S, Y);
      }
      for (const m of P.values()) m.sort(_);
      return P;
    }), n = W(() => {
      const P = [], _ = /* @__PURE__ */ new Set(), m = (Y) => {
        for (const X of v.value.get(Y) || [])
          _.has(X.id) || (_.add(X.id), m(X.id));
      }, S = (Y, X) => {
        const pe = v.value.get(Y) || [];
        for (const U of pe) {
          if (_.has(U.id)) continue;
          _.add(U.id);
          const ie = (v.value.get(U.id) || []).length > 0, ce = !d.value.has(U.id);
          P.push({ page: U, depth: X, hasChildren: ie, expanded: ce }), ie && (ce ? S(U.id, X + 1) : m(U.id));
        }
      };
      S("", 0);
      for (const Y of p.pages)
        _.has(Y.id) || P.push({ page: Y, depth: 0, hasChildren: !1, expanded: !0 });
      return P;
    });
    function a(P) {
      const _ = new Set(d.value);
      _.has(P) ? _.delete(P) : _.add(P), d.value = _;
    }
    function L(P, _) {
      let m = P;
      const S = /* @__PURE__ */ new Set();
      for (; m && !S.has(m); ) {
        if (m === _) return !0;
        S.add(m), m = b.value.get(m)?.parent_page_id;
      }
      return !1;
    }
    function B(P, _) {
      !p.canWrite || _.is_home || (I.value = _.id, P.dataTransfer && (P.dataTransfer.effectAllowed = "move", P.dataTransfer.setData("text/plain", _.id)));
    }
    function E(P, _) {
      !p.canWrite || !I.value || I.value === _.id || L(_.id, I.value) || (P.preventDefault(), x.value = _.id, M.value = !1);
    }
    function R(P, _) {
      P.preventDefault();
      const m = I.value || P.dataTransfer?.getData("text/plain") || "";
      V(), !(!m || m === _.id || L(_.id, m)) && i("reparent", { pageId: m, parentPageId: _.id });
    }
    function z(P) {
      !p.canWrite || !I.value || (P.preventDefault(), M.value = !0, x.value = null);
    }
    function Z(P) {
      P.preventDefault();
      const _ = I.value || P.dataTransfer?.getData("text/plain") || "";
      V(), _ && i("reparent", { pageId: _, parentPageId: null });
    }
    function V() {
      I.value = null, x.value = null, M.value = !1;
    }
    function ne(P, _) {
      const m = P.currentTarget.getBoundingClientRect();
      i("context", { page: _, x: m.right, y: m.bottom + 4 });
    }
    return (P, _) => (c(), k("div", At, [
      e("div", Ot, [
        e("button", {
          type: "button",
          class: ee(["kx-rail-item wkt-home-btn", { on: y.homeActive && !y.activeTopicId }]),
          onClick: _[0] || (_[0] = (m) => i("select-home"))
        }, [
          C(f(A), {
            icon: "tabler:home",
            "aria-hidden": "true"
          }),
          _[3] || (_[3] = e("span", { class: "kx-cut" }, "Home", -1)),
          y.pages.length ? (c(), k("span", Wt, w(y.pages.length), 1)) : N("", !0)
        ], 2)
      ]),
      e("div", {
        class: ee(["wkt-section wkt-pages", { "drop-root": M.value }]),
        onDragover: z,
        onDragleave: _[1] || (_[1] = (m) => M.value = !1),
        onDrop: Z
      }, [
        e("div", Bt, [
          _[4] || (_[4] = e("span", null, "Pages", -1)),
          I.value ? (c(), k("span", Ht, "Drop to move to root")) : N("", !0)
        ]),
        n.value.length ? (c(), k("div", Ut, [
          (c(!0), k(q, null, re(n.value, (m) => (c(), k("div", {
            key: m.page.id,
            role: "treeitem",
            class: ee(["wkt-row", {
              active: !y.homeActive && y.selectedPageId === m.page.id,
              dragging: I.value === m.page.id,
              "drop-target": x.value === m.page.id
            }]),
            style: Ke({ "--depth": m.depth }),
            draggable: y.canWrite && !m.page.is_home,
            onDragstart: (S) => B(S, m.page),
            onDragover: Me((S) => E(S, m.page), ["stop"]),
            onDragleave: (S) => x.value === m.page.id ? x.value = null : void 0,
            onDrop: Me((S) => R(S, m.page), ["stop"]),
            onDragend: V,
            onContextmenu: Me((S) => ne(S, m.page), ["prevent"])
          }, [
            m.hasChildren ? (c(), k("button", {
              key: 0,
              type: "button",
              class: "wkt-chev",
              "aria-label": m.expanded ? "Collapse subpages" : "Expand subpages",
              onClick: Me((S) => a(m.page.id), ["stop"])
            }, [
              C(f(A), {
                icon: m.expanded ? "tabler:chevron-down" : "tabler:chevron-right",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, Ft)) : (c(), k("span", zt)),
            e("button", {
              type: "button",
              class: "wkt-btn",
              onClick: (S) => i("select-page", m.page.id)
            }, [
              C(f(A), {
                icon: m.page.icon || (m.page.is_home ? "tabler:star" : "tabler:file-text"),
                class: "wkt-page-ic",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e("span", Xt, w(m.page.title), 1),
              (m.page.active_editors || 0) > 0 ? (c(), k("span", Gt)) : (m.page.incoming_links || 0) > 0 ? (c(), k("span", {
                key: 1,
                class: "wkt-link-badge",
                title: `${m.page.incoming_links} incoming links`
              }, w(m.page.incoming_links), 9, Kt)) : N("", !0)
            ], 8, Yt),
            y.canWrite ? (c(), k("div", Qt, [
              e("button", {
                type: "button",
                class: "wkt-act",
                title: "Add subpage",
                "aria-label": "Add subpage",
                onClick: Me((S) => i("create-subpage", m.page.id), ["stop"])
              }, [
                C(f(A), {
                  icon: "tabler:plus",
                  "aria-hidden": "true"
                })
              ], 8, jt),
              e("button", {
                type: "button",
                class: "wkt-act",
                title: "Page actions",
                "aria-label": "Page actions",
                onClick: Me((S) => ne(S, m.page), ["stop"])
              }, [
                C(f(A), {
                  icon: "tabler:dots",
                  "aria-hidden": "true"
                })
              ], 8, Zt)
            ])) : N("", !0)
          ], 46, Vt))), 128))
        ])) : (c(), k("p", Jt, "No pages yet"))
      ], 34),
      y.topics.length ? (c(), k("div", qt, [
        e("button", {
          type: "button",
          class: "wkt-sec-toggle",
          onClick: _[2] || (_[2] = (m) => l.value = !l.value)
        }, [
          C(f(A), {
            icon: l.value ? "tabler:chevron-down" : "tabler:chevron-right",
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          _[5] || (_[5] = e("span", null, "Topics", -1)),
          e("span", en, w(y.topics.length), 1)
        ]),
        l.value ? (c(), k("div", tn, [
          (c(!0), k(q, null, re(y.topics, (m) => (c(), k("button", {
            key: m.id,
            type: "button",
            class: ee(["kx-rail-item wkt-topic-item", { on: y.activeTopicId === m.id }]),
            onClick: (S) => i("select-topic", m.id)
          }, [
            C(f(A), {
              icon: "tabler:topology-star-3",
              "aria-hidden": "true"
            }),
            e("span", on, w(m.label), 1),
            m.count ? (c(), k("span", sn, w(m.count), 1)) : N("", !0)
          ], 10, nn))), 128))
        ])) : N("", !0)
      ])) : N("", !0)
    ]));
  }
}), an = { class: "doc-shell wkh-shell" }, ln = { class: "doc-bar" }, rn = { class: "wkh-bar-title" }, cn = { class: "doc-bar-title kx-cut" }, dn = { class: "wkh-scroll" }, un = {
  key: 0,
  class: "wkh-hero"
}, pn = { class: "wkh-hero-main" }, gn = { class: "wkh-hero-eyebrow" }, vn = { class: "wkh-hero-title" }, kn = { class: "wkh-hero-desc" }, hn = { class: "wkh-hero-acts" }, fn = {
  key: 1,
  class: "wkh-topic-desc"
}, mn = {
  key: 2,
  class: "wkh-block"
}, yn = { class: "wkh-block-h" }, wn = { class: "wkh-cards" }, bn = ["onClick"], _n = { class: "wkh-card-top" }, xn = { class: "wkh-card-ic" }, $n = {
  key: 0,
  class: "wkh-card-links"
}, Cn = { class: "wkh-card-title kx-cut" }, In = {
  key: 0,
  class: "wkh-card-excerpt"
}, Mn = { class: "wkh-card-meta" }, Sn = { key: 0 }, Tn = { key: 1 }, Pn = {
  key: 3,
  class: "wkh-block"
}, Dn = { class: "wkh-block-h" }, Ln = { class: "wkh-sections" }, Rn = ["onClick"], Nn = { class: "wkh-sec-chip" }, En = { class: "kx-cut" }, An = { class: "wkh-sec-page kx-cut" }, On = { class: "wkh-sec-right" }, Wn = { class: "wkh-sec-count" }, Bn = { class: "wkh-block" }, Hn = { class: "wkh-block-h wkh-table-head" }, Un = {
  key: 0,
  class: "wkh-table"
}, Vn = ["onClick"], Fn = { class: "doc-row-name" }, zn = { class: "kx-cut" }, Yn = { class: "doc-quiet doc-wide doc-row-by kx-cut" }, Xn = { class: "kx-cut" }, Gn = { class: "doc-quiet doc-wide wkh-row-links" }, Kn = { class: "doc-quiet doc-right" }, Qn = {
  key: 1,
  class: "wkh-empty"
}, jn = /* @__PURE__ */ Ne({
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
  setup(y, { emit: g }) {
    const p = y, i = g, d = D(""), l = W(
      () => p.activeTopicId && p.topics.find((b) => b.id === p.activeTopicId) || null
    ), I = W(() => {
      let b = p.pages;
      p.activeTopicId && (b = b.filter((n) => (n.topics || []).some((a) => a.id === p.activeTopicId)));
      const v = d.value.trim().toLowerCase();
      return v && (b = b.filter(
        (n) => (n.title || "").toLowerCase().includes(v) || (n.excerpt || "").toLowerCase().includes(v) || (n.headings || []).some((a) => a.title.toLowerCase().includes(v))
      )), b;
    }), x = W(() => {
      const b = I.value.filter((v) => v.pinned || v.is_home);
      return b.length > 0 ? b.slice(0, 6) : I.value.slice(0, 4);
    }), M = W(
      () => [...I.value].sort((b, v) => {
        const n = b.updated_at || b.created_at || "";
        return (v.updated_at || v.created_at || "").localeCompare(n);
      })
    );
    return (b, v) => (c(), k("div", an, [
      e("div", ln, [
        C(f(Le), {
          class: "doc-phone",
          icon: "tabler:menu-2",
          label: "Pages",
          onClick: v[0] || (v[0] = (n) => i("open-mobile-nav"))
        }),
        e("div", rn, [
          e("h2", cn, w(l.value ? l.value.label : y.title || "Wiki"), 1),
          l.value ? (c(), k("button", {
            key: 0,
            type: "button",
            class: "wkh-topic-clear",
            title: "Clear topic filter",
            onClick: v[1] || (v[1] = (n) => i("clear-topic"))
          }, [
            C(f(A), {
              icon: "tabler:x",
              "aria-hidden": "true"
            }),
            v[9] || (v[9] = e("span", null, "All pages", -1))
          ])) : N("", !0)
        ]),
        v[13] || (v[13] = e("span", { class: "doc-grow" }, null, -1)),
        e("button", {
          type: "button",
          class: "wkh-cmdk-btn doc-wide",
          "aria-label": "Quick search",
          onClick: v[2] || (v[2] = (n) => i("open-quick-search"))
        }, [
          C(f(A), {
            icon: "tabler:search",
            "aria-hidden": "true"
          }),
          v[10] || (v[10] = e("span", null, "Search pages & sections…", -1)),
          v[11] || (v[11] = e("kbd", null, "⌘K", -1))
        ]),
        Ve(b.$slots, "view-switch"),
        y.canWrite ? (c(), te(f(Le), {
          key: 0,
          icon: "tabler:upload",
          label: "Upload document",
          onClick: v[3] || (v[3] = (n) => i("upload"))
        })) : N("", !0),
        y.canWrite ? (c(), te(f(Ue), {
          key: 1,
          variant: "primary",
          icon: "tabler:plus",
          loading: y.creatingPage,
          disabled: y.creatingPage,
          onClick: v[4] || (v[4] = (n) => i("create-page"))
        }, {
          default: J(() => [...v[12] || (v[12] = [
            j("New page", -1)
          ])]),
          _: 1
        }, 8, ["loading", "disabled"])) : N("", !0)
      ]),
      e("div", dn, [
        l.value ? l.value.description ? (c(), k("p", fn, w(l.value.description), 1)) : N("", !0) : (c(), k("section", un, [
          e("div", pn, [
            e("div", gn, [
              C(f(A), {
                icon: "tabler:book-2",
                "aria-hidden": "true"
              }),
              e("span", null, w(y.pages.length) + " " + w(y.pages.length === 1 ? "page" : "pages"), 1),
              v[15] || (v[15] = e("span", {
                class: "wkh-dot",
                "aria-hidden": "true"
              }, "·", -1)),
              e("span", null, w(y.totalLinks) + " section " + w(y.totalLinks === 1 ? "link" : "links"), 1),
              y.topics.length ? (c(), k(q, { key: 0 }, [
                v[14] || (v[14] = e("span", {
                  class: "wkh-dot",
                  "aria-hidden": "true"
                }, "·", -1)),
                e("span", null, w(y.topics.length) + " " + w(y.topics.length === 1 ? "topic" : "topics"), 1)
              ], 64)) : N("", !0)
            ]),
            e("h1", vn, w(y.homePage?.title || y.title || "Team Handbook"), 1),
            e("p", kn, w(y.homePage?.excerpt || y.description || "Living pages, linked sections, and team knowledge — edit any page collaboratively or inspect how sections connect in the Wiki Graph."), 1)
          ]),
          e("div", hn, [
            y.homePage ? (c(), te(f(Ue), {
              key: 0,
              variant: "soft",
              icon: "tabler:pencil",
              onClick: v[5] || (v[5] = (n) => i("open-page", { pageId: y.homePage.id }))
            }, {
              default: J(() => [...v[16] || (v[16] = [
                j("Edit home", -1)
              ])]),
              _: 1
            })) : N("", !0),
            C(f(Ue), {
              variant: "ghost",
              icon: "tabler:topology-star-3",
              onClick: v[6] || (v[6] = (n) => i("open-graph"))
            }, {
              default: J(() => [...v[17] || (v[17] = [
                j("Explore graph", -1)
              ])]),
              _: 1
            })
          ])
        ])),
        x.value.length ? (c(), k("section", mn, [
          e("div", yn, [
            C(f(A), {
              icon: "tabler:pin",
              "aria-hidden": "true"
            }),
            e("h3", null, w(l.value ? "Pages in topic" : "Pinned pages"), 1)
          ]),
          e("div", wn, [
            (c(!0), k(q, null, re(x.value, (n) => (c(), k("button", {
              key: n.id,
              type: "button",
              class: "wkh-card",
              onClick: (a) => i("open-page", { pageId: n.id })
            }, [
              e("div", _n, [
                e("span", xn, [
                  C(f(A), {
                    icon: n.icon || (n.is_home ? "tabler:home" : "tabler:file-text"),
                    "aria-hidden": "true"
                  }, null, 8, ["icon"])
                ]),
                (n.incoming_links || 0) > 0 ? (c(), k("span", $n, [
                  C(f(A), {
                    icon: "tabler:link",
                    "aria-hidden": "true"
                  }),
                  j(" " + w(n.incoming_links), 1)
                ])) : N("", !0),
                C(f(A), {
                  icon: "tabler:arrow-up-right",
                  class: "wkh-card-go",
                  "aria-hidden": "true"
                })
              ]),
              e("span", Cn, w(n.title), 1),
              n.excerpt ? (c(), k("span", In, w(n.excerpt), 1)) : N("", !0),
              e("div", Mn, [
                n.headings?.length ? (c(), k("span", Sn, w(n.headings.length) + " " + w(n.headings.length === 1 ? "section" : "sections"), 1)) : N("", !0),
                n.updated_at || n.created_at ? (c(), k("span", Tn, w(f(et)(n.updated_at || n.created_at)), 1)) : N("", !0)
              ])
            ], 8, bn))), 128))
          ])
        ])) : N("", !0),
        y.topSections.length && !l.value ? (c(), k("section", Pn, [
          e("div", Dn, [
            C(f(A), {
              icon: "tabler:hash",
              "aria-hidden": "true"
            }),
            v[19] || (v[19] = e("h3", null, "Most connected sections", -1)),
            e("button", {
              type: "button",
              class: "wkh-link-more",
              onClick: v[7] || (v[7] = (n) => i("open-graph"))
            }, [
              v[18] || (v[18] = e("span", null, "Inspect in Graph", -1)),
              C(f(A), {
                icon: "tabler:arrow-right",
                "aria-hidden": "true"
              })
            ])
          ]),
          e("div", Ln, [
            (c(!0), k(q, null, re(y.topSections, (n) => (c(), k("div", {
              key: `${n.page_id}#${n.section_slug}`,
              class: "wkh-sec-card"
            }, [
              e("button", {
                type: "button",
                class: "wkh-sec-main",
                onClick: (a) => i("open-page", { pageId: n.page_id, sectionSlug: n.section_slug })
              }, [
                e("span", Nn, [
                  C(f(A), {
                    icon: "tabler:hash",
                    "aria-hidden": "true"
                  }),
                  e("span", En, w(n.section_title), 1)
                ]),
                e("span", An, w(n.page_title), 1)
              ], 8, Rn),
              e("div", On, [
                e("span", Wn, w(n.link_count) + " " + w(n.link_count === 1 ? "link" : "links"), 1),
                C(f(Le), {
                  icon: "tabler:topology-star-3",
                  label: "View section in graph",
                  size: "sm",
                  onClick: (a) => i("open-graph", `sec:${n.page_id}#${n.section_slug}`)
                }, null, 8, ["onClick"])
              ])
            ]))), 128))
          ])
        ])) : N("", !0),
        e("section", Bn, [
          e("div", Hn, [
            C(f(A), {
              icon: "tabler:clock",
              "aria-hidden": "true"
            }),
            v[20] || (v[20] = e("h3", null, "Recently updated", -1)),
            C(f(mt), {
              modelValue: d.value,
              "onUpdate:modelValue": v[8] || (v[8] = (n) => d.value = n),
              class: "wkh-inline-filter",
              placeholder: "Filter pages…"
            }, null, 8, ["modelValue"])
          ]),
          M.value.length ? (c(), k("div", Un, [
            v[21] || (v[21] = e("div", { class: "doc-row doc-row-head wkh-row" }, [
              e("span"),
              e("span", null, "Page"),
              e("span", { class: "doc-wide" }, "Last change by"),
              e("span", { class: "doc-wide" }, "Links"),
              e("span", { class: "doc-right" }, "Changed")
            ], -1)),
            (c(!0), k(q, null, re(M.value, (n) => (c(), k("div", {
              key: n.id,
              class: "doc-row doc-row-clickable wkh-row",
              "data-testid": "wiki-home-page-row",
              onClick: (a) => i("open-page", { pageId: n.id })
            }, [
              C(f(A), {
                icon: n.icon || (n.is_home ? "tabler:home" : "tabler:file-text"),
                class: "doc-row-icon",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e("div", Fn, [
                e("span", zn, w(n.title), 1),
                (n.active_editors || 0) > 0 ? (c(), te(f(tt), {
                  key: 0,
                  severity: "success",
                  dot: ""
                }, {
                  default: J(() => [
                    j(w(n.active_editors) + " editing ", 1)
                  ]),
                  _: 2
                }, 1024)) : N("", !0),
                (n.pending_suggestions || 0) > 0 ? (c(), te(f(tt), {
                  key: 1,
                  severity: "info"
                }, {
                  default: J(() => [
                    j(w(n.pending_suggestions) + " new ", 1)
                  ]),
                  _: 2
                }, 1024)) : N("", !0)
              ]),
              e("span", Yn, [
                n.last_editor_kind === "agent" ? (c(), te(f(A), {
                  key: 0,
                  icon: "tabler:robot",
                  "aria-hidden": "true"
                })) : N("", !0),
                e("span", Xn, w(n.last_editor_name || "—"), 1)
              ]),
              e("span", Gn, [
                (n.incoming_links || 0) + (n.outgoing_links || 0) > 0 ? (c(), k(q, { key: 0 }, [
                  C(f(A), {
                    icon: "tabler:link",
                    "aria-hidden": "true"
                  }),
                  j(" " + w((n.incoming_links || 0) + (n.outgoing_links || 0)), 1)
                ], 64)) : (c(), k(q, { key: 1 }, [
                  j("—")
                ], 64))
              ]),
              e("span", Kn, w(f(et)(n.updated_at || n.created_at)), 1)
            ], 8, Vn))), 128))
          ])) : (c(), k("p", Qn, "No pages match your filter."))
        ])
      ])
    ]));
  }
}), Zn = { class: "wkr-rail" }, Jn = {
  key: 0,
  class: "wkr-sec"
}, qn = {
  class: "wkr-toc",
  "aria-label": "On this page"
}, ei = ["onClick"], ti = { class: "kx-cut" }, ni = { class: "wkr-sec" }, ii = { class: "wkr-sec-h" }, oi = { class: "wkr-minimap" }, si = ["aria-label"], ai = ["x2", "y2"], li = ["onClick"], ri = ["cx", "cy"], ci = ["x", "y"], di = { class: "wkr-mm-center" }, ui = {
  x: "118",
  y: "81",
  "text-anchor": "middle",
  class: "wkr-mm-center-lbl"
}, pi = {
  key: 0,
  class: "wkr-mm-hint"
}, gi = { class: "wkr-sec" }, vi = { class: "wkr-sec-h" }, ki = { class: "wkr-count" }, hi = {
  key: 0,
  class: "wkr-backlinks"
}, fi = ["onClick"], mi = { class: "wkr-bl-head" }, yi = { class: "kx-cut" }, wi = {
  key: 0,
  class: "wkr-sec-pill"
}, bi = { class: "kx-cut" }, _i = {
  key: 1,
  class: "wkr-bl-snippet"
}, xi = {
  key: 1,
  class: "wkr-quiet"
}, $i = {
  key: 1,
  class: "wkr-sec"
}, Ci = { class: "wkr-sec-h" }, Ii = { class: "wkr-count" }, Mi = { class: "wkr-outlinks" }, Si = ["onClick"], Ti = { class: "kx-cut" }, Pi = {
  key: 2,
  class: "wkr-sec"
}, Di = { class: "wkr-topics" }, Li = ["onClick"], Ri = { class: "kx-cut" }, st = /* @__PURE__ */ Ne({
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
  setup(y, { emit: g }) {
    const p = y, i = g, d = D({
      incoming: [],
      outgoing: [],
      topics: [],
      local_graph: { center_id: "", neighbors: [] }
    }), l = D(!1);
    let I = 0;
    async function x() {
      if (!p.kbId || !p.pageId) return;
      const v = ++I;
      l.value = !0;
      try {
        const { data: n } = await Re.get(
          `/api/v1/kb10/${encodeURIComponent(p.kbId)}/wiki/pages/${encodeURIComponent(p.pageId)}/connections`
        );
        if (v !== I) return;
        n?.success && (d.value = {
          incoming: Array.isArray(n.incoming) ? n.incoming : [],
          outgoing: Array.isArray(n.outgoing) ? n.outgoing : [],
          topics: Array.isArray(n.topics) ? n.topics : [],
          local_graph: n.local_graph || { center_id: p.pageId, neighbors: [] }
        });
      } catch {
        v === I && (d.value = {
          incoming: [],
          outgoing: [],
          topics: p.fallbackTopics || [],
          local_graph: { center_id: p.pageId, neighbors: [] }
        });
      } finally {
        v === I && (l.value = !1);
      }
    }
    ge(
      () => [p.kbId, p.pageId, p.refreshNonce],
      () => {
        x();
      },
      { immediate: !0 }
    );
    const M = W(
      () => d.value.topics.length ? d.value.topics : p.fallbackTopics || []
    ), b = W(() => {
      const v = (d.value.local_graph?.neighbors || []).slice(0, 7), n = 118, a = 62, L = 80, B = 42;
      return v.map((E, R) => {
        const z = -Math.PI / 2 + R / Math.max(v.length, 1) * Math.PI * 2;
        return {
          ...E,
          x: Math.round(n + Math.cos(z) * L),
          y: Math.round(a + Math.sin(z) * B),
          short: (E.title || "").length > 15 ? `${(E.title || "").slice(0, 14)}…` : E.title || ""
        };
      });
    });
    return (v, n) => (c(), k("div", Zn, [
      y.headings.length ? (c(), k("section", Jn, [
        n[1] || (n[1] = e("div", { class: "wkr-sec-h" }, "On this page", -1)),
        e("nav", qn, [
          (c(!0), k(q, null, re(y.headings, (a) => (c(), k("button", {
            key: a.slug,
            type: "button",
            class: ee(["wkr-toc-item", { on: y.activeHeading === a.slug, [`lvl-${a.level}`]: !0 }]),
            onClick: (L) => i("scroll-heading", a.slug)
          }, [
            e("span", ti, w(a.title), 1)
          ], 10, ei))), 128))
        ])
      ])) : N("", !0),
      e("section", ni, [
        e("div", ii, [
          n[3] || (n[3] = e("span", null, "Local graph", -1)),
          e("button", {
            type: "button",
            class: "wkr-sec-act",
            onClick: n[0] || (n[0] = (a) => i("open-graph", y.pageId))
          }, [
            n[2] || (n[2] = e("span", null, "Full graph", -1)),
            C(f(A), {
              icon: "tabler:arrow-up-right",
              "aria-hidden": "true"
            })
          ])
        ]),
        e("div", oi, [
          (c(), k("svg", {
            viewBox: "0 0 236 124",
            class: "wkr-minimap-svg",
            role: "img",
            "aria-label": `Connections for ${y.pageTitle}`
          }, [
            e("g", null, [
              (c(!0), k(q, null, re(b.value, (a) => (c(), k("line", {
                key: `l:${a.id}`,
                x1: "118",
                y1: "62",
                x2: a.x,
                y2: a.y,
                class: ee(["wkr-mm-edge", a.direction])
              }, null, 10, ai))), 128))
            ]),
            (c(!0), k(q, null, re(b.value, (a) => (c(), k("g", {
              key: a.id,
              class: "wkr-mm-node",
              onClick: (L) => i("open-page", { pageId: a.id })
            }, [
              e("circle", {
                cx: a.x,
                cy: a.y,
                r: "5",
                class: ee(a.direction)
              }, null, 10, ri),
              e("text", {
                x: a.x,
                y: a.y > 62 ? a.y + 13 : a.y - 8,
                "text-anchor": "middle",
                class: "wkr-mm-lbl"
              }, w(a.short), 9, ci)
            ], 8, li))), 128)),
            e("g", di, [
              n[4] || (n[4] = e("circle", {
                cx: "118",
                cy: "62",
                r: "8"
              }, null, -1)),
              e("text", ui, w(y.pageTitle.length > 18 ? y.pageTitle.slice(0, 17) + "…" : y.pageTitle), 1)
            ])
          ], 8, si)),
          !l.value && !b.value.length ? (c(), k("p", pi, [...n[5] || (n[5] = [
            j(" Type ", -1),
            e("code", null, "[[", -1),
            j(" to link a page or section ", -1)
          ])])) : N("", !0)
        ])
      ]),
      e("section", gi, [
        e("div", vi, [
          n[6] || (n[6] = e("span", null, "Linked from", -1)),
          e("span", ki, w(d.value.incoming.length), 1)
        ]),
        d.value.incoming.length ? (c(), k("div", hi, [
          (c(!0), k(q, null, re(d.value.incoming, (a) => (c(), k("button", {
            key: a.id,
            type: "button",
            class: "wkr-bl-card",
            onClick: (L) => i("open-page", { pageId: a.page_id, sectionSlug: a.from_section_slug || void 0 })
          }, [
            e("div", mi, [
              C(f(A), {
                icon: "tabler:corner-down-right",
                "aria-hidden": "true"
              }),
              e("b", yi, w(a.page_title), 1)
            ]),
            a.to_section_title || a.to_section_slug ? (c(), k("span", wi, [
              C(f(A), {
                icon: "tabler:hash",
                "aria-hidden": "true"
              }),
              e("span", bi, w(a.to_section_title || a.to_section_slug), 1)
            ])) : N("", !0),
            a.context_snippet ? (c(), k("p", _i, w(a.context_snippet), 1)) : N("", !0)
          ], 8, fi))), 128))
        ])) : (c(), k("p", xi, "No pages link here yet."))
      ]),
      d.value.outgoing.length ? (c(), k("section", $i, [
        e("div", Ci, [
          n[7] || (n[7] = e("span", null, "Links to", -1)),
          e("span", Ii, w(d.value.outgoing.length), 1)
        ]),
        e("div", Mi, [
          (c(!0), k(q, null, re(d.value.outgoing, (a) => (c(), k("button", {
            key: a.id,
            type: "button",
            class: "wkr-out-pill",
            onClick: (L) => i("open-page", { pageId: a.page_id, sectionSlug: a.to_section_slug || void 0 })
          }, [
            C(f(A), {
              icon: a.to_section_slug ? "tabler:hash" : "tabler:file-text",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            e("span", Ti, [
              j(w(a.page_title), 1),
              a.to_section_title || a.to_section_slug ? (c(), k(q, { key: 0 }, [
                j(" · " + w(a.to_section_title || a.to_section_slug), 1)
              ], 64)) : N("", !0)
            ])
          ], 8, Si))), 128))
        ])
      ])) : N("", !0),
      M.value.length ? (c(), k("section", Pi, [
        n[8] || (n[8] = e("div", { class: "wkr-sec-h" }, "Topics", -1)),
        e("div", Di, [
          (c(!0), k(q, null, re(M.value, (a) => (c(), k("button", {
            key: a.id,
            type: "button",
            class: "wkr-topic-chip",
            onClick: (L) => i("select-topic", a.id)
          }, [
            C(f(A), {
              icon: "tabler:topology-star-3",
              "aria-hidden": "true"
            }),
            e("span", Ri, w(a.label), 1)
          ], 8, Li))), 128))
        ])
      ])) : N("", !0)
    ]));
  }
}), Ni = { class: "wkq-input-row" }, Ei = {
  class: "wkq-list",
  role: "listbox"
}, Ai = ["aria-selected", "onMouseenter", "onClick"], Oi = { class: "wkq-item-body" }, Wi = { class: "kx-cut" }, Bi = { class: "doc-quiet kx-cut" }, Hi = { class: "wkq-item-tag" }, Ui = {
  key: 0,
  class: "wkq-empty"
}, Vi = { class: "wkq-foot" }, Fi = /* @__PURE__ */ Ne({
  __name: "WikiQuickSearch",
  props: {
    kbId: {},
    open: { type: Boolean },
    pages: {},
    topics: {}
  },
  emits: ["close", "open-page", "select-topic", "open-semantic-search"],
  setup(y, { emit: g }) {
    const p = y, i = g, d = D(""), l = D(0), I = D(null), x = D([]);
    let M = 0;
    ge(() => p.open, (a) => {
      a && (d.value = "", l.value = 0, rt(() => I.value?.focus()));
    }), ge(d, (a) => {
      if (l.value = 0, !p.open || !p.kbId) return;
      const L = ++M;
      Re.get(`/api/v1/kb10/${encodeURIComponent(p.kbId)}/wiki/links/search?q=${encodeURIComponent(a)}&limit=20`).then(({ data: B }) => {
        L === M && B?.success && Array.isArray(B.items) && (x.value = B.items);
      }).catch(() => {
      });
    });
    const b = W(() => {
      const a = d.value.trim().toLowerCase(), L = [], B = /* @__PURE__ */ new Set(), E = (R) => {
        const z = `${R.kind}:${R.node_id}:${R.section_slug || ""}`;
        B.has(z) || (B.add(z), L.push({
          key: z,
          kind: R.kind,
          id: R.node_id,
          title: R.title,
          subtitle: R.kind === "section" && R.parent_title ? `Section in ${R.parent_title}` : "Wiki page",
          sectionSlug: R.section_slug,
          icon: R.kind === "section" ? "tabler:hash" : R.icon || "tabler:file-text"
        }));
      };
      if (x.value.length && a)
        for (const R of x.value) E(R);
      for (const R of p.pages) {
        (!a || R.title.toLowerCase().includes(a) || (R.excerpt || "").toLowerCase().includes(a)) && E({ kind: "page", node_id: R.id, title: R.title, icon: R.icon });
        for (const z of R.headings || [])
          (!a || `${R.title} ${z.title}`.toLowerCase().includes(a)) && E({
            kind: "section",
            node_id: R.id,
            title: z.title,
            parent_title: R.title,
            section_slug: z.slug,
            section_title: z.title
          });
        if (L.length >= 24) break;
      }
      for (const R of p.topics)
        (!a || R.label.toLowerCase().includes(a)) && L.push({
          key: `topic:${R.id}`,
          kind: "topic",
          id: R.id,
          title: R.label,
          subtitle: `Topic · ${R.count || 0} pages`,
          icon: "tabler:topology-star-3"
        });
      return L.slice(0, 20);
    });
    function v(a) {
      a.kind === "topic" ? i("select-topic", a.id) : i("open-page", { pageId: a.id, sectionSlug: a.sectionSlug }), i("close");
    }
    function n(a) {
      a.key === "Escape" ? i("close") : a.key === "ArrowDown" && b.value.length ? (a.preventDefault(), l.value = (l.value + 1) % b.value.length) : a.key === "ArrowUp" && b.value.length ? (a.preventDefault(), l.value = (l.value - 1 + b.value.length) % b.value.length) : a.key === "Enter" && b.value[l.value] && (a.preventDefault(), v(b.value[l.value]));
    }
    return (a, L) => y.open ? (c(), k("div", {
      key: 0,
      class: "wkq-backdrop",
      onMousedown: L[2] || (L[2] = Me((B) => i("close"), ["self"]))
    }, [
      e("div", {
        class: "wkq-modal",
        role: "dialog",
        "aria-modal": "true",
        "aria-label": "Quick search",
        onKeydown: n
      }, [
        e("div", Ni, [
          C(f(A), {
            icon: "tabler:search",
            class: "wkq-ic",
            "aria-hidden": "true"
          }),
          ct(e("input", {
            ref_key: "inputRef",
            ref: I,
            "onUpdate:modelValue": L[0] || (L[0] = (B) => d.value = B),
            type: "text",
            class: "wkq-input",
            placeholder: "Jump to page, # section, or topic…"
          }, null, 512), [
            [dt, d.value]
          ]),
          L[3] || (L[3] = e("kbd", { class: "wkq-esc" }, "ESC", -1))
        ]),
        e("div", Ei, [
          (c(!0), k(q, null, re(b.value, (B, E) => (c(), k("button", {
            key: B.key,
            type: "button",
            role: "option",
            class: ee(["wkq-item", { on: E === l.value, [B.kind]: !0 }]),
            "aria-selected": E === l.value,
            onMouseenter: (R) => l.value = E,
            onClick: (R) => v(B)
          }, [
            e("span", {
              class: ee(["wkq-item-ic", B.kind])
            }, [
              C(f(A), {
                icon: B.icon,
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 2),
            e("span", Oi, [
              e("b", Wi, w(B.title), 1),
              e("span", Bi, w(B.subtitle), 1)
            ]),
            e("span", Hi, w(B.kind), 1)
          ], 42, Ai))), 128)),
          b.value.length ? N("", !0) : (c(), k("div", Ui, " No matching pages, sections, or topics. "))
        ]),
        e("div", Vi, [
          e("button", {
            type: "button",
            class: "wkq-semantic-btn",
            onClick: L[1] || (L[1] = (B) => {
              i("open-semantic-search", d.value), i("close");
            })
          }, [
            C(f(A), {
              icon: "tabler:sparkles",
              "aria-hidden": "true"
            }),
            L[4] || (L[4] = e("span", null, "Full semantic search & Ask AI", -1))
          ])
        ])
      ], 32)
    ], 32)) : N("", !0);
  }
}), pt = "kb10:wiki:navWidth", zi = 220, Yi = 560;
function gt(y) {
  return Math.max(zi, Math.min(Yi, y));
}
function Xi() {
  const y = Number(localStorage.getItem(pt));
  return Number.isFinite(y) && y > 0 ? gt(y) : 300;
}
function Gi() {
  const y = D(Xi()), g = D(null), p = D(!1);
  function i(I) {
    const x = g.value;
    if (!x) return;
    const M = x.getBoundingClientRect();
    y.value = gt(I.clientX - M.left);
  }
  function d() {
    p.value = !1, window.removeEventListener("pointermove", i), window.removeEventListener("pointerup", d), localStorage.setItem(pt, String(Math.round(y.value)));
  }
  function l(I) {
    I.preventDefault(), p.value = !0, window.addEventListener("pointermove", i), window.addEventListener("pointerup", d);
  }
  return Qe(d), { navWidth: y, railRef: g, navDragging: p, onStart: l };
}
const Ki = {
  key: 0,
  class: "kx-main-scroll"
}, Qi = /* @__PURE__ */ Ne({
  __name: "WikiView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    wikiTree: { default: null },
    selectedId: {},
    targetSection: { default: "" },
    connectionsNonce: { default: 0 },
    loading: { type: Boolean }
  },
  emits: ["select", "open-graph", "changed", "reload"],
  setup(y, { emit: g }) {
    const p = kt(() => import("./TiptapDocWorkspace-DZWiJcjc.js")), i = y, d = g, { navWidth: l, railRef: I, navDragging: x, onStart: M } = Gi(), { canWrite: b } = yt(() => i.kbId), v = W(() => i.concepts.find((h) => h.is_root) || null), n = W(() => {
      if (i.wikiTree && Array.isArray(i.wikiTree.pages)) return i.wikiTree.pages;
      const h = /* @__PURE__ */ new Map();
      for (const u of i.concepts)
        u.node_type !== "document" && u.node_type !== "section" && !u.is_root && h.set(u.id, u.label || u.id.slice(0, 8));
      const o = /* @__PURE__ */ new Map();
      for (const u of i.edges)
        if (u.edge_type === "categorized_as" && h.has(u.to_node_id)) {
          const r = o.get(u.from_node_id) || [];
          r.push({ id: u.to_node_id, label: h.get(u.to_node_id) }), o.set(u.from_node_id, r);
        }
      return i.concepts.filter((u) => u.node_type === "document").map((u, r) => ({
        id: u.id,
        title: u.label || "Untitled page",
        parent_page_id: u.parent_page_id || null,
        position: r,
        icon: "",
        is_home: !!u.is_home,
        pinned: !!u.pinned,
        excerpt: u.description || "",
        headings: u.headings || [],
        topics: u.topics || o.get(u.id) || [],
        incoming_links: u.incoming_links || 0,
        outgoing_links: u.outgoing_links || 0,
        metadata: { title: u.label || "Untitled page" }
      }));
    }), a = W(() => i.wikiTree && Array.isArray(i.wikiTree.topics) ? i.wikiTree.topics : i.concepts.filter((h) => h.node_type !== "document" && h.node_type !== "section" && !h.is_root).map((h) => ({
      id: h.id,
      label: h.label || h.id.slice(0, 8),
      description: h.description || "",
      count: h.document_count || 0
    }))), L = W(() => i.wikiTree?.top_sections || []), B = W(() => i.wikiTree?.total_links || 0), E = W(() => i.wikiTree?.home || n.value.find((h) => h.is_home) || null), R = W(() => v.value?.label || "Wiki"), z = W(() => i.wikiTree?.description || v.value?.description || ""), Z = W(() => {
      const h = /* @__PURE__ */ new Map();
      for (const o of n.value) h.set(o.id, o);
      return h;
    }), V = D(null), ne = D(!1), P = D(""), _ = D(i.targetSection || ""), m = D(!1), S = D(!1), Y = D(!1), X = D(!1), pe = D(""), U = D(0), se = D(null), ie = D([]), ce = D("");
    ge(() => i.targetSection, (h) => {
      h && (_.value = h);
    });
    const ae = W(() => i.selectedId && Z.value.has(i.selectedId) && Z.value.get(i.selectedId) || null), K = W(() => {
      if (V.value) return V.value;
      const h = ae.value;
      return h ? {
        id: h.id,
        node_type: "document",
        content_type: h.content_type || "text/markdown",
        metadata: h.metadata || { title: h.title },
        external_id: h.external_id,
        external_source: h.external_source,
        created_at: h.created_at,
        updated_at: h.updated_at
      } : null;
    }), ye = W(() => !K.value), Se = W(() => {
      const h = ae.value;
      if (!h) return [];
      const o = [];
      let u = h.parent_page_id;
      const r = /* @__PURE__ */ new Set([h.id]);
      for (; u && !r.has(u); ) {
        r.add(u);
        const t = Z.value.get(u);
        if (!t) break;
        o.unshift({ id: t.id, title: t.title }), u = t.parent_page_id;
      }
      return o;
    }), fe = W(() => ie.value.length ? ie.value : ae.value?.headings || []);
    ge(() => K.value?.id, () => {
      ie.value = [], ce.value = "";
    });
    async function ve(h) {
      if (!(!i.kbId || !b.value || ne.value)) {
        ne.value = !0, m.value = !1, Y.value = !1;
        try {
          const o = h ? "Untitled subpage" : "Untitled page", { data: u } = await Re.post(`/api/v1/kb10/${encodeURIComponent(i.kbId)}/documents`, {
            title: o,
            content: `# ${o}

`,
            parent_page_id: h || void 0,
            concept_id: P.value || void 0
          });
          u?.success && u.document && (V.value = {
            id: u.document.id,
            node_type: "document",
            content_type: u.document.content_type || "text/markdown",
            content: u.document.content || "",
            metadata: u.document.metadata || { title: u.document.title || o },
            external_id: u.document.external_id
          }, _.value = "", d("select", u.document.id), d("changed"));
        } catch (o) {
          try {
            Be?.toast?.(o?.response?.data?.error || o?.message || "Could not create page");
          } catch {
          }
        } finally {
          ne.value = !1;
        }
      }
    }
    async function $e(h, o) {
      if (!(!i.kbId || !b.value))
        try {
          const { data: u } = await Re.patch(
            `/api/v1/kb10/${encodeURIComponent(i.kbId)}/wiki/pages/${encodeURIComponent(h)}`,
            o
          );
          u?.success && d("changed");
        } catch (u) {
          try {
            Be?.toast?.(u?.response?.data?.error || u?.message || "Could not update page");
          } catch {
          }
        }
    }
    async function Ae(h) {
      await $e(h.pageId, { parent_page_id: h.parentPageId ?? "" });
    }
    function Ce() {
      V.value = null, P.value = "", _.value = "", m.value = !1, Y.value = !1, d("select", "");
    }
    function $(h) {
      V.value = null, P.value = "", m.value = !1, Y.value = !1, X.value = !1;
      const o = h.pageId === K.value?.id;
      _.value = h.sectionSlug || "", o && h.sectionSlug ? se.value?.scrollToHeading?.(h.sectionSlug) : d("select", h.pageId);
    }
    function O(h) {
      V.value = null, P.value = P.value === h ? "" : h, m.value = !1, Y.value = !1, d("select", "");
    }
    function oe() {
      U.value++, d("changed");
    }
    function le(h) {
      const o = Z.value.has(h.id) ? h.id : h.parent_id && Z.value.has(h.parent_id) ? h.parent_id : "";
      o && $({ pageId: o }), m.value = !1;
    }
    const G = D({
      open: !1,
      x: 0,
      y: 0,
      page: null
    }), de = W(() => {
      const h = G.value.page;
      if (!h) return [];
      const o = [
        { id: "open", label: "Open page", icon: "tabler:arrow-right" },
        { id: "graph", label: "Show in Graph", icon: "tabler:topology-star-3" }
      ];
      return b.value && (o.push(
        { id: "sep1", divider: !0 },
        { id: "subpage", label: "Add subpage", icon: "tabler:file-plus" },
        { id: "pin", label: h.pinned ? "Unpin from Home" : "Pin to Home", icon: "tabler:pin" },
        { id: "home", label: h.is_home ? "Unset Wiki Home" : "Set as Wiki Home", icon: "tabler:home" }
      ), h.parent_page_id && o.push({ id: "root", label: "Move to top level", icon: "tabler:arrow-up-left" }), o.push(
        { id: "sep2", divider: !0 },
        { id: "delete", label: "Delete page", icon: "tabler:trash", danger: !0 }
      )), o;
    });
    function we(h) {
      G.value = { open: !0, x: h.x, y: h.y, page: h.page };
    }
    async function Fe(h) {
      const o = G.value.page;
      if (o) {
        if (h === "open") {
          $({ pageId: o.id });
          return;
        }
        if (h === "graph") {
          d("open-graph", o.id);
          return;
        }
        if (h === "subpage") {
          await ve(o.id);
          return;
        }
        if (h === "pin") {
          await $e(o.id, { pinned: !o.pinned });
          return;
        }
        if (h === "home") {
          await $e(o.id, { is_home: !o.is_home });
          return;
        }
        if (h === "root") {
          await $e(o.id, { parent_page_id: "" });
          return;
        }
        h === "delete" && (ue.value = { id: o.id, metadata: o.metadata || { title: o.title }, external_id: o.external_id });
      }
    }
    const ue = D(null), Te = D(!1);
    async function ze() {
      const h = ue.value;
      if (!(!h || !i.kbId || Te.value)) {
        Te.value = !0;
        try {
          await Re.delete(`/api/v1/knowledge/${encodeURIComponent(i.kbId)}/content`, {
            data: Mt(h)
          }), V.value?.id === h.id && (V.value = null), i.selectedId === h.id && d("select", ""), ue.value = null, d("changed");
        } catch (o) {
          try {
            Be?.toast?.(o?.response?.data?.error || o?.message || "Could not delete page");
          } catch {
          }
        } finally {
          Te.value = !1;
        }
      }
    }
    function Oe(h) {
      (h.metaKey || h.ctrlKey) && h.key.toLowerCase() === "k" && (h.preventDefault(), S.value = !S.value);
    }
    ht(() => window.addEventListener("keydown", Oe)), Qe(() => window.removeEventListener("keydown", Oe)), ge(() => i.selectedId, (h) => {
      V.value && h !== V.value.id && (V.value = null);
    });
    function We(h) {
      h && (pe.value = ""), d("changed");
    }
    return (h, o) => (c(), k("div", {
      ref_key: "railRef",
      ref: I,
      class: ee(["wk", { "wk-dragging": f(x) }]),
      style: Ke({ "--kx-rail-width": f(l) + "px" })
    }, [
      n.value.length || a.value.length || V.value || y.concepts.length ? (c(), te(f(wt), { key: 0 }, {
        rail: J(() => [
          C(f(_t), { title: "Wiki" }, {
            actions: J(() => [
              C(f(Le), {
                icon: "tabler:search",
                label: "Quick search (Cmd+K)",
                size: "sm",
                active: S.value || m.value,
                onClick: o[0] || (o[0] = (u) => S.value = !0)
              }, null, 8, ["active"]),
              C(f(Le), {
                icon: "tabler:refresh",
                label: "Refresh",
                size: "sm",
                disabled: y.loading,
                spin: y.loading,
                onClick: o[1] || (o[1] = (u) => d("reload"))
              }, null, 8, ["disabled", "spin"]),
              f(b) ? (c(), te(f(Le), {
                key: 0,
                icon: "tabler:plus",
                label: "New page",
                size: "sm",
                disabled: ne.value,
                onClick: o[2] || (o[2] = (u) => ve())
              }, null, 8, ["disabled"])) : N("", !0)
            ]),
            _: 1
          }),
          C(ot, {
            pages: n.value,
            topics: a.value,
            "selected-page-id": K.value?.id || "",
            "active-topic-id": P.value,
            "home-active": ye.value,
            "can-write": f(b),
            onSelectHome: Ce,
            onSelectPage: o[3] || (o[3] = (u) => $({ pageId: u })),
            onSelectTopic: O,
            onCreateSubpage: o[4] || (o[4] = (u) => ve(u)),
            onReparent: Ae,
            onContext: we
          }, null, 8, ["pages", "topics", "selected-page-id", "active-topic-id", "home-active", "can-write"]),
          e("div", {
            class: "wn-resizer",
            role: "separator",
            "aria-orientation": "vertical",
            "aria-label": "Resize navigation",
            onPointerdown: o[5] || (o[5] = //@ts-ignore
            (...u) => f(M) && f(M)(...u))
          }, [...o[37] || (o[37] = [
            e("span", { class: "wn-resizer-grip" }, null, -1)
          ])], 32)
        ]),
        default: J(() => [
          m.value ? (c(), k("div", Ki, [
            C(f(bt), {
              "kb-id": y.kbId,
              layout: "panel",
              ask: "",
              placeholder: "Search or ask this wiki…",
              onOpen: le,
              onClose: o[6] || (o[6] = (u) => m.value = !1)
            }, null, 8, ["kb-id"])
          ])) : K.value ? (c(), te(f(p), {
            ref_key: "editorRef",
            ref: se,
            key: K.value.id,
            "kb-id": y.kbId,
            node: K.value,
            "can-write": f(b),
            "library-org": !1,
            "wiki-mode": !0,
            "wiki-pages": n.value,
            "scroll-to-section": _.value,
            breadcrumbs: Se.value,
            "has-right-rail": !0,
            "show-mobile-nav": !0,
            "show-back": !0,
            "back-label": "Back to Home",
            topics: ae.value?.topics || [],
            onBack: Ce,
            onOpenCrumb: o[10] || (o[10] = (u) => $({ pageId: u })),
            onOpenMobileNav: o[11] || (o[11] = (u) => Y.value = !0),
            onOpenWikiLink: o[12] || (o[12] = (u) => $({ pageId: u.nodeId, sectionSlug: u.sectionSlug })),
            onHeadingsChange: o[13] || (o[13] = (u) => ie.value = u),
            onActiveHeading: o[14] || (o[14] = (u) => ce.value = u),
            onCreateSubpage: o[15] || (o[15] = (u) => ve(K.value.id)),
            onSelectTopic: O,
            onUpdated: oe,
            onDeletePermanent: o[16] || (o[16] = (u) => ue.value = u)
          }, {
            "bar-extra": J(() => [
              Ve(h.$slots, "view-switch"),
              C(f(Le), {
                class: "wk-outline-btn",
                icon: "tabler:list-details",
                label: "Outline & connections",
                onClick: o[7] || (o[7] = (u) => X.value = !0)
              })
            ]),
            "right-rail": J(() => [
              C(st, {
                "kb-id": y.kbId,
                "page-id": K.value.id,
                "page-title": ae.value?.title || f(He)(K.value),
                headings: fe.value,
                "active-heading": ce.value,
                "fallback-topics": ae.value?.topics || [],
                "refresh-nonce": y.connectionsNonce + U.value,
                onScrollHeading: o[8] || (o[8] = (u) => se.value?.scrollToHeading?.(u)),
                onOpenPage: $,
                onOpenGraph: o[9] || (o[9] = (u) => d("open-graph", u)),
                onSelectTopic: O
              }, null, 8, ["kb-id", "page-id", "page-title", "headings", "active-heading", "fallback-topics", "refresh-nonce"])
            ]),
            _: 3
          }, 8, ["kb-id", "node", "can-write", "wiki-pages", "scroll-to-section", "breadcrumbs", "topics"])) : (c(), te(jn, {
            key: 2,
            title: R.value,
            description: z.value,
            "home-page": E.value,
            pages: n.value,
            topics: a.value,
            "top-sections": L.value,
            "total-links": B.value,
            "active-topic-id": P.value,
            "can-write": f(b),
            "creating-page": ne.value,
            onOpenPage: $,
            onCreatePage: o[17] || (o[17] = (u) => ve()),
            onUpload: o[18] || (o[18] = (u) => pe.value = "add"),
            onOpenGraph: o[19] || (o[19] = (u) => d("open-graph", u)),
            onClearTopic: o[20] || (o[20] = (u) => P.value = ""),
            onOpenQuickSearch: o[21] || (o[21] = (u) => S.value = !0),
            onOpenMobileNav: o[22] || (o[22] = (u) => Y.value = !0),
            onDeletePage: o[23] || (o[23] = (u) => ue.value = { id: u.id, metadata: u.metadata || { title: u.title }, external_id: u.external_id })
          }, {
            "view-switch": J(() => [
              Ve(h.$slots, "view-switch")
            ]),
            _: 3
          }, 8, ["title", "description", "home-page", "pages", "topics", "top-sections", "total-links", "active-topic-id", "can-write", "creating-page"]))
        ]),
        _: 3
      })) : (c(), te(xt, {
        key: 1,
        icon: "tabler:book-2",
        title: "This wiki is empty",
        hint: "Create your first page or upload documents to start building a connected team handbook.",
        cta: f(b) ? "New page" : void 0,
        "cta-icon": "tabler:plus",
        onCta: o[24] || (o[24] = (u) => ve())
      }, null, 8, ["cta"])),
      C(Fi, {
        "kb-id": y.kbId,
        open: S.value,
        pages: n.value,
        topics: a.value,
        onClose: o[25] || (o[25] = (u) => S.value = !1),
        onOpenPage: $,
        onSelectTopic: O,
        onOpenSemanticSearch: o[26] || (o[26] = (u) => m.value = !0)
      }, null, 8, ["kb-id", "open", "pages", "topics"]),
      C(f(Ye), {
        open: pe.value === "add",
        title: "Upload to wiki",
        icon: "tabler:upload",
        onClose: o[27] || (o[27] = (u) => pe.value = "")
      }, {
        default: J(() => [
          C($t, {
            "kb-id": y.kbId,
            noun: "page",
            onChanged: We
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"]),
      C(f(Ye), {
        open: Y.value,
        title: "Pages & Topics",
        icon: "tabler:book-2",
        onClose: o[30] || (o[30] = (u) => Y.value = !1)
      }, {
        default: J(() => [
          C(ot, {
            pages: n.value,
            topics: a.value,
            "selected-page-id": K.value?.id || "",
            "active-topic-id": P.value,
            "home-active": ye.value,
            "can-write": f(b),
            onSelectHome: Ce,
            onSelectPage: o[28] || (o[28] = (u) => $({ pageId: u })),
            onSelectTopic: O,
            onCreateSubpage: o[29] || (o[29] = (u) => ve(u)),
            onReparent: Ae,
            onContext: we
          }, null, 8, ["pages", "topics", "selected-page-id", "active-topic-id", "home-active", "can-write"])
        ]),
        _: 1
      }, 8, ["open"]),
      K.value ? (c(), te(f(Ye), {
        key: 2,
        open: X.value,
        title: "Outline & Connections",
        icon: "tabler:list-details",
        onClose: o[34] || (o[34] = (u) => X.value = !1)
      }, {
        default: J(() => [
          C(st, {
            "kb-id": y.kbId,
            "page-id": K.value.id,
            "page-title": ae.value?.title || f(He)(K.value),
            headings: fe.value,
            "active-heading": ce.value,
            "fallback-topics": ae.value?.topics || [],
            "refresh-nonce": y.connectionsNonce + U.value,
            onScrollHeading: o[31] || (o[31] = (u) => {
              X.value = !1, se.value?.scrollToHeading?.(u);
            }),
            onOpenPage: $,
            onOpenGraph: o[32] || (o[32] = (u) => {
              X.value = !1, d("open-graph", u);
            }),
            onSelectTopic: o[33] || (o[33] = (u) => {
              X.value = !1, O(u);
            })
          }, null, 8, ["kb-id", "page-id", "page-title", "headings", "active-heading", "fallback-topics", "refresh-nonce"])
        ]),
        _: 1
      }, 8, ["open"])) : N("", !0),
      C(Ct, {
        open: G.value.open,
        x: G.value.x,
        y: G.value.y,
        items: de.value,
        onPick: Fe,
        onClose: o[35] || (o[35] = (u) => G.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"]),
      f(b) ? (c(), te(f(It), {
        key: 3,
        open: !!ue.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete page",
        subtitle: ue.value ? f(He)(ue.value) : "",
        "confirm-label": "Delete",
        busy: Te.value,
        onCancel: o[36] || (o[36] = (u) => ue.value = null),
        onConfirm: ze
      }, {
        default: J(() => [
          o[38] || (o[38] = j(" Remove ", -1)),
          e("strong", null, w(ue.value ? f(He)(ue.value) : ""), 1),
          o[39] || (o[39] = j(" permanently from this wiki? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : N("", !0)
    ], 6));
  }
}), ji = 0.81, at = 144;
class Zi {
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
  constructor(g, p, i, d, l) {
    this.nodes = g, this.links = p, this.width = i, this.height = d, this.charge = l;
  }
  // One integration step. Returns true while still cooling.
  tick() {
    this.alpha += (this.alphaTarget - this.alpha) * this.alphaDecay;
    const g = this.alpha;
    return this.applyCharge(g), this.applyLinks(g), this.applyCenter(g), this.applyCollide(), this.integrate(), this.alpha >= this.alphaMin || this.alphaTarget > 0;
  }
  // ── Barnes-Hut many-body repulsion (O(n log n)) ──────────────────────────
  applyCharge(g) {
    const p = this.nodes, i = p.length;
    if (i < 2) return;
    let d = 1 / 0, l = 1 / 0, I = -1 / 0, x = -1 / 0;
    for (let n = 0; n < i; n++) {
      const a = p[n];
      a.x < d && (d = a.x), a.x > I && (I = a.x), a.y < l && (l = a.y), a.y > x && (x = a.y);
    }
    const M = Math.max(I - d, x - l, 1) + 1, b = { x0: d, y0: l, x1: d + M, y1: l + M, mass: 0, cx: 0, cy: 0, node: null, kids: null };
    for (let n = 0; n < i; n++) this.insert(b, p[n]);
    this.computeMass(b);
    const v = this.charge * g;
    for (let n = 0; n < i; n++) this.repel(p[n], b, v);
  }
  // Insert p into the subtree rooted at q, subdividing leaves as needed.
  insert(g, p) {
    for (; g.kids; ) g = this.kid(g, p);
    if (g.node === null) {
      g.node = p;
      return;
    }
    if (g.node === p) return;
    g.node.x === p.x && g.node.y === p.y && (p.x += (Math.random() - 0.5) * 0.5, p.y += (Math.random() - 0.5) * 0.5);
    const i = g.node;
    g.node = null, g.kids = [null, null, null, null], this.insert(this.kid(g, i), i), this.insert(this.kid(g, p), p);
  }
  // Return the child quad of q containing point p, creating it on demand.
  kid(g, p) {
    const i = (g.x0 + g.x1) / 2, d = (g.y0 + g.y1) / 2, l = p.x >= i, I = p.y >= d, x = (I ? 2 : 0) + (l ? 1 : 0);
    let M = g.kids[x];
    return M || (M = {
      x0: l ? i : g.x0,
      x1: l ? g.x1 : i,
      y0: I ? d : g.y0,
      y1: I ? g.y1 : d,
      mass: 0,
      cx: 0,
      cy: 0,
      node: null,
      kids: null
    }, g.kids[x] = M), M;
  }
  computeMass(g) {
    if (!g.kids) {
      g.node && (g.mass = 1, g.cx = g.node.x, g.cy = g.node.y);
      return;
    }
    let p = 0, i = 0, d = 0;
    for (const l of g.kids)
      l && (this.computeMass(l), l.mass !== 0 && (p += l.mass, i += l.cx * l.mass, d += l.cy * l.mass));
    g.mass = p, p > 0 && (g.cx = i / p, g.cy = d / p);
  }
  repel(g, p, i) {
    if (p.mass === 0 || p.node === g) return;
    let d = p.cx - g.x, l = p.cy - g.y, I = d * d + l * l;
    I === 0 && (d = (Math.random() - 0.5) * 0.01, l = (Math.random() - 0.5) * 0.01, I = d * d + l * l);
    const x = p.x1 - p.x0;
    if (!p.kids || x * x / I < ji) {
      const M = I < at ? at : I, b = Math.sqrt(I), v = i * p.mass / M;
      g.vx -= d / b * v, g.vy -= l / b * v;
      return;
    }
    for (const M of p.kids) M && this.repel(g, M, i);
  }
  applyLinks(g) {
    for (const p of this.links) {
      const i = this.nodes[p.source], d = this.nodes[p.target];
      if (!i || !d) continue;
      const l = d.x - i.x, I = d.y - i.y, x = Math.sqrt(l * l + I * I) || 1e-6, M = (x - p.distance) / x * g * p.strength, b = l * M, v = I * M;
      i.vx += b * 0.5, i.vy += v * 0.5, d.vx -= b * 0.5, d.vy -= v * 0.5;
    }
  }
  applyCenter(g) {
    const p = this.width / 2, i = this.height / 2;
    for (const d of this.nodes)
      d.vx += (p - d.x) * this.centerStrength * g, d.vy += (i - d.y) * this.centerStrength * g;
  }
  // ── Collision via uniform spatial grid (O(n) average) ────────────────────
  applyCollide() {
    const g = this.nodes, p = g.length;
    if (p < 2) return;
    let i = 0;
    for (let x = 0; x < p; x++) g[x].radius > i && (i = g[x].radius);
    const d = i * 2 + 52, l = /* @__PURE__ */ new Map(), I = (x, M) => x * 73856093 ^ M * 19349663;
    for (let x = 0; x < p; x++) {
      const M = Math.floor(g[x].x / d), b = Math.floor(g[x].y / d), v = I(M, b), n = l.get(v);
      n ? n.push(x) : l.set(v, [x]);
    }
    for (let x = 0; x < p; x++) {
      const M = g[x], b = Math.floor(M.x / d), v = Math.floor(M.y / d);
      for (let n = -1; n <= 1; n++) for (let a = -1; a <= 1; a++) {
        const L = l.get(I(b + n, v + a));
        if (L)
          for (const B of L) {
            if (B <= x) continue;
            const E = g[B], R = E.x - M.x, z = E.y - M.y, Z = M.radius + E.radius + 44, V = R * R + z * z;
            if (V < Z * Z && V > 0) {
              const ne = Math.sqrt(V), P = (Z - ne) / ne * 0.5, _ = R * P, m = z * P;
              M.x -= _, M.y -= m, E.x += _, E.y += m;
            }
          }
      }
    }
  }
  integrate() {
    const g = this.width / 2, p = this.height / 2, i = Math.max(this.width, this.height) * 2 + 1500, d = this.maxVelocity * (1 + this.alpha * 8);
    for (const l of this.nodes)
      l.fx != null ? (l.x = l.fx, l.vx = 0) : (l.vx *= this.velocityDecay, l.vx > d ? l.vx = d : l.vx < -d && (l.vx = -d), l.x += l.vx), l.fy != null ? (l.y = l.fy, l.vy = 0) : (l.vy *= this.velocityDecay, l.vy > d ? l.vy = d : l.vy < -d && (l.vy = -d), l.y += l.vy), Number.isFinite(l.x) || (l.x = g, l.vx = 0), Number.isFinite(l.y) || (l.y = p, l.vy = 0), l.x = Math.max(g - i, Math.min(g + i, l.x)), l.y = Math.max(p - i, Math.min(p + i, l.y));
  }
  // A final, spring-free separation pass: run the collision grid repeatedly to push
  // apart any residual node overlap the cooled simulation left behind. Independent of
  // alpha and with nothing pulling nodes back together, so even a dense seed/cluster
  // ends up cleanly spaced. Cheap (O(n) per iteration).
  resolveOverlaps(g = 60) {
    for (let p = 0; p < g; p++) this.applyCollide();
  }
  // Re-energize the layout to a one-off alpha that then cools to alphaTarget.
  reheat(g = 0.3) {
    this.alpha < g && (this.alpha = g), this.alphaTarget = 0;
  }
  // Hold the layout gently "warm" at a low alpha — used during a drag so only a
  // light, continuous relaxation follows the cursor instead of a full reheat that
  // shakes the whole graph. Pair with settle() on release to cool back down.
  warm(g = 0.1) {
    this.alphaTarget = g, this.alpha < g && (this.alpha = g);
  }
  // Stop holding warm and let the layout cool to rest.
  settle() {
    this.alphaTarget = 0;
  }
}
const Ji = { class: "wkg-root" }, qi = { class: "wkg-topbar" }, eo = { class: "wkg-search-box" }, to = {
  class: "wkg-pills",
  role: "group",
  "aria-label": "Graph filters"
}, no = ["transform"], io = { class: "wkg-edges" }, oo = ["d", "marker-end"], so = { class: "wkg-nodes" }, ao = ["transform", "onMousedown", "onMouseenter", "onDblclick"], lo = {
  y: "34",
  "text-anchor": "middle",
  class: "wkg-node-lbl is-topic"
}, ro = ["x", "y", "width", "height"], co = {
  y: "1",
  "text-anchor": "middle",
  "dominant-baseline": "central",
  class: "wkg-sec-lbl"
}, uo = ["x", "y", "width", "height"], po = {
  y: "1",
  "text-anchor": "middle",
  "dominant-baseline": "central",
  class: "wkg-page-lbl"
}, go = ["transform"], vo = {
  "text-anchor": "middle",
  "dominant-baseline": "central",
  class: "wkg-badge-txt"
}, ko = { class: "wkg-zoom" }, ho = { class: "gx-ctrl-read" }, fo = {
  key: 0,
  class: "wkg-preview",
  "aria-label": "Selected node details"
}, mo = { class: "wkg-prev-head" }, yo = { class: "wkg-prev-title" }, wo = {
  key: 0,
  class: "wkg-prev-sub"
}, bo = {
  key: 1,
  class: "wkg-prev-desc"
}, _o = {
  key: 2,
  class: "wkg-prev-cta"
}, xo = { class: "wkg-prev-scroll" }, $o = {
  key: 0,
  class: "wkg-prev-group"
}, Co = { class: "wkg-prev-gh" }, Io = ["onClick"], Mo = { class: "wkg-prev-rel-t kx-cut" }, So = {
  key: 0,
  class: "wkg-prev-rel-s"
}, To = {
  key: 1,
  class: "wkg-prev-group"
}, Po = { class: "wkg-prev-gh" }, Do = ["onClick"], Lo = { class: "wkg-prev-rel-t kx-cut" }, Ro = {
  key: 0,
  class: "wkg-prev-rel-s"
}, No = {
  key: 2,
  class: "wkr-quiet"
}, Eo = /* @__PURE__ */ Ne({
  __name: "WikiGraphView",
  props: {
    kbId: {},
    concepts: {},
    edges: {},
    selectedId: {},
    loading: { type: Boolean }
  },
  emits: ["select", "open-page", "reload"],
  setup(y, { expose: g, emit: p }) {
    const i = y, d = p, l = D("all"), I = D(!0), x = D(""), M = D(null), b = D(null), v = D(null), n = D(0), a = D(0), L = D(1), B = D(!1), E = /* @__PURE__ */ new Map(), R = D([]), z = D([]);
    let Z = "", V = 0, ne = null, P = null;
    const _ = W(() => {
      const r = i.concepts.filter((t) => !t.is_root);
      return r.length ? r : i.concepts;
    }), m = W(() => {
      const r = /* @__PURE__ */ new Map();
      for (const t of _.value) r.set(t.id, t);
      return r;
    });
    function S(r) {
      return r.node_type === "section" ? "section" : r.node_type === "document" ? "page" : "topic";
    }
    const Y = W(() => {
      const r = /* @__PURE__ */ new Map();
      for (const t of i.edges)
        !m.value.has(t.from_node_id) || !m.value.has(t.to_node_id) || (r.set(t.from_node_id, (r.get(t.from_node_id) || 0) + 1), r.set(t.to_node_id, (r.get(t.to_node_id) || 0) + 1));
      return r;
    }), X = W(() => {
      let r = 0, t = 0, s = 0, T = 0;
      for (const F of _.value) {
        const Q = S(F);
        Q === "page" ? (r++, (Y.value.get(F.id) || 0) === 0 && T++) : Q === "section" ? t++ : s++;
      }
      return { all: _.value.length, pages: r, sections: t, topics: s, orphans: T };
    }), pe = W(() => {
      const r = x.value.trim().toLowerCase(), t = /* @__PURE__ */ new Set();
      for (const s of _.value) {
        const T = S(s);
        l.value === "pages" && T !== "page" || l.value === "sections" && T !== "section" && T !== "page" || l.value === "topics" && T !== "topic" || l.value === "orphans" && !(T === "page" && (Y.value.get(s.id) || 0) === 0) || !I.value && T === "section" || r && !`${s.label || ""} ${s.page_title || ""} ${s.description || ""}`.toLowerCase().includes(r) || t.add(s.id);
      }
      return t;
    }), U = W(() => i.selectedId && m.value.get(i.selectedId) || null), se = W(() => {
      if (!U.value) return [];
      const r = U.value.id;
      return i.edges.filter((t) => t.to_node_id === r && t.edge_type !== "has_section");
    }), ie = W(() => {
      if (!U.value) return [];
      const r = U.value.id;
      return i.edges.filter((t) => t.from_node_id === r && t.edge_type !== "has_section");
    }), ce = W(() => {
      const r = M.value || i.selectedId;
      if (!r || !pe.value.has(r)) return null;
      const t = /* @__PURE__ */ new Set([r]);
      for (const s of z.value)
        s.from === r && t.add(s.to), s.to === r && t.add(s.from);
      return t;
    });
    function ae() {
      const r = b.value?.getBoundingClientRect();
      return { w: r?.width || 1e3, h: r?.height || 660 };
    }
    function K(r) {
      const t = S(r), s = Math.min(24, (r.label || "").length);
      if (t === "section") {
        const F = Math.max(106, Math.min(184, 34 + s * 6.8));
        return { w: F, h: 28, radius: Math.max(F / 2, 22) };
      }
      if (t === "topic")
        return { w: 46, h: 46, radius: 28 };
      const T = Math.max(126, Math.min(196, 42 + s * 7.1));
      return { w: T, h: 38, radius: Math.max(T / 2, 34) };
    }
    function ye() {
      const { w: r, h: t } = ae(), s = r / 2, T = t / 2, F = _.value, Q = /* @__PURE__ */ new Map(), ke = F.filter((H) => S(H) === "topic"), Ie = F.filter((H) => S(H) === "page"), Pe = F.filter((H) => S(H) === "section");
      ke.forEach((H, he) => {
        const xe = -Math.PI / 2 + he / Math.max(ke.length, 1) * Math.PI * 2, De = Math.min(r, t) * 0.34;
        Q.set(H.id, { x: s + Math.cos(xe) * De, y: T + Math.sin(xe) * De });
      }), Ie.forEach((H, he) => {
        const xe = -Math.PI / 2 + he / Math.max(Ie.length, 1) * Math.PI * 2 + 0.35, De = Ie.length <= 1 ? 0 : Math.min(r, t) * (H.is_home ? 0.08 : 0.24);
        Q.set(H.id, { x: s + Math.cos(xe) * De, y: T + Math.sin(xe) * De });
      });
      const me = /* @__PURE__ */ new Map();
      if (Pe.forEach((H) => {
        const he = H.page_id || H.parent_id || "", xe = Q.get(he) || { x: s, y: T }, De = me.get(he) || 0;
        me.set(he, De + 1);
        const Je = -Math.PI / 3 + De * 1.15;
        Q.set(H.id, { x: xe.x + Math.cos(Je) * 110, y: xe.y + Math.sin(Je) * 86 });
      }), F.length < 2) return Q;
      const be = /* @__PURE__ */ new Map();
      F.forEach((H, he) => be.set(H.id, he));
      const Ee = F.map((H) => {
        const he = Q.get(H.id) || { x: s, y: T }, xe = K(H);
        return { id: H.id, x: he.x, y: he.y, vx: 0, vy: 0, fx: null, fy: null, radius: xe.radius * 0.85 };
      }), _e = i.edges.filter((H) => be.has(H.from_node_id) && be.has(H.to_node_id)).map((H) => ({
        source: be.get(H.from_node_id),
        target: be.get(H.to_node_id),
        distance: H.edge_type === "has_section" ? 92 : H.edge_type === "section_link" ? 175 : 155,
        strength: H.edge_type === "has_section" ? 0.85 : H.edge_type === "section_link" ? 0.55 : 0.35
      })), je = new Zi(Ee, _e, r, t, -950), vt = F.length > 150 ? 90 : 140;
      for (let H = 0; H < vt; H++) je.tick();
      je.resolveOverlaps(70);
      const Ze = /* @__PURE__ */ new Map();
      for (const H of Ee) Ze.set(H.id, { x: H.x, y: H.y });
      return Ze;
    }
    function Se() {
      const r = pe.value;
      R.value = _.value.filter((t) => r.has(t.id)).map((t) => {
        const s = E.get(t.id) || { x: 0, y: 0 }, T = K(t);
        return { id: t.id, x: s.x, y: s.y, kind: S(t), w: T.w, h: T.h, radius: T.radius, node: t };
      }), z.value = i.edges.filter((t) => !I.value && (t.edge_type === "section_link" || t.edge_type === "has_section") ? !1 : E.has(t.from_node_id) && E.has(t.to_node_id) && r.has(t.from_node_id) && r.has(t.to_node_id)).map((t) => {
        const s = E.get(t.from_node_id), T = E.get(t.to_node_id), F = (s.x + T.x) / 2, Q = (s.y + T.y) / 2, ke = T.x - s.x, Ie = T.y - s.y, Pe = Math.hypot(ke, Ie) || 1, me = t.edge_type === "has_section" ? 0 : Math.min(34, Pe * 0.14), be = F - Ie / Pe * me, Ee = Q + ke / Pe * me;
        return {
          id: t.id,
          from: t.from_node_id,
          to: t.to_node_id,
          edge_type: t.edge_type || "related",
          path: `M${s.x},${s.y} Q${be},${Ee} ${T.x},${T.y}`,
          labelX: (s.x + 2 * be + T.x) / 4,
          labelY: (s.y + 2 * Ee + T.y) / 4,
          linkText: t.link_text || (t.edge_type === "section_link" ? "links to" : "")
        };
      });
    }
    function fe() {
      if (!R.value.length) return;
      const { w: r, h: t } = ae();
      let s = 1 / 0, T = 1 / 0, F = -1 / 0, Q = -1 / 0;
      for (const _e of R.value)
        s = Math.min(s, _e.x - _e.w / 2), T = Math.min(T, _e.y - _e.h / 2), F = Math.max(F, _e.x + _e.w / 2), Q = Math.max(Q, _e.y + _e.h / 2);
      if (!Number.isFinite(s)) return;
      const ke = 76;
      s -= ke, T -= ke, F += ke, Q += ke;
      const Ie = Math.max(F - s, 1), Pe = Math.max(Q - T, 1), me = Math.max(0.32, Math.min(r / Ie, t / Pe, 1.18));
      L.value = me;
      const be = i.selectedId && r > 760 ? -150 : 0, Ee = i.selectedId && r <= 760 ? -130 : 0;
      n.value = (r - Ie * me) / 2 + be - s * me, a.value = (t - Pe * me) / 2 + Ee - T * me;
    }
    function ve(r) {
      const t = E.get(r);
      if (!t) return;
      const { w: s, h: T } = ae(), F = Math.max(L.value, 1.05);
      L.value = F;
      const Q = i.selectedId && s > 760 ? -150 : 0, ke = i.selectedId && s <= 760 ? -130 : 0;
      n.value = s / 2 + Q - t.x * F, a.value = T / 2 + ke - t.y * F;
    }
    function $e(r) {
      const { w: t, h: s } = ae();
      if ((t < 2 || s < 2) && V < 40) {
        V++, requestAnimationFrame(() => $e(r));
        return;
      }
      V = 0;
      const T = ye();
      E.clear();
      for (const [F, Q] of T) E.set(F, Q);
      Se(), r && (fe(), requestAnimationFrame(() => fe())), B.value = !0;
    }
    function Ae() {
      if (!_.value.length) {
        R.value = [], z.value = [], Z = "", B.value = !0;
        return;
      }
      const r = _.value.map((s) => s.id).join("|") + "::" + i.edges.length;
      if (r === Z) {
        Se();
        return;
      }
      const t = !Z;
      Z = r, rt(() => $e(t));
    }
    function Ce(r) {
      const { w: t, h: s } = ae(), T = Math.max(0.18, Math.min(4, L.value * r));
      n.value = t / 2 - (t / 2 - n.value) * (T / L.value), a.value = s / 2 - (s / 2 - a.value) * (T / L.value), L.value = T;
    }
    function $(r) {
      r.preventDefault();
      const t = v.value?.getBoundingClientRect();
      if (!t) return;
      const s = r.clientX - t.left, T = r.clientY - t.top, F = r.deltaY < 0 ? 1.12 : 1 / 1.12, Q = Math.max(0.18, Math.min(4, L.value * F));
      n.value = s - (s - n.value) * (Q / L.value), a.value = T - (T - a.value) * (Q / L.value), L.value = Q;
    }
    let O = !1, oe = !1, le = { x: 0, y: 0, tx: 0, ty: 0 }, G = null, de = !1, we = { x: 0, y: 0 };
    function Fe(r) {
      r.button === 0 && (O = !0, oe = !1, le = { x: r.clientX, y: r.clientY, tx: n.value, ty: a.value }, window.addEventListener("mousemove", ue), window.addEventListener("mouseup", Te));
    }
    function ue(r) {
      O && (Math.abs(r.clientX - le.x) + Math.abs(r.clientY - le.y) > 3 && (oe = !0), n.value = le.tx + (r.clientX - le.x), a.value = le.ty + (r.clientY - le.y));
    }
    function Te() {
      O && !oe && d("select", ""), O = !1, window.removeEventListener("mousemove", ue), window.removeEventListener("mouseup", Te);
    }
    function ze(r, t) {
      r.button === 0 && (r.stopPropagation(), G = t, de = !1, we = { x: r.clientX, y: r.clientY }, window.addEventListener("mousemove", Oe), window.addEventListener("mouseup", We));
    }
    function Oe(r) {
      if (!G || !v.value) return;
      if (!de) {
        if (Math.hypot(r.clientX - we.x, r.clientY - we.y) < 3) return;
        de = !0;
      }
      const t = v.value.getBoundingClientRect(), s = (r.clientX - t.left - n.value) / L.value, T = (r.clientY - t.top - a.value) / L.value;
      Number.isFinite(s) && Number.isFinite(T) && (E.set(G, { x: s, y: T }), Se());
    }
    function We() {
      const r = G, t = de;
      G = null, window.removeEventListener("mousemove", Oe), window.removeEventListener("mouseup", We), !t && r && d("select", i.selectedId === r ? "" : r);
    }
    function h() {
      const r = U.value;
      r && (S(r) === "section" && r.page_id ? d("open-page", { pageId: r.page_id, sectionSlug: r.section_slug }) : S(r) === "page" && d("open-page", { pageId: r.id }));
    }
    function o(r) {
      return !!ce.value && !ce.value.has(r);
    }
    function u(r) {
      const t = ["wkg-edge", `is-${r.edge_type}`];
      return ce.value && (ce.value.has(r.from) && ce.value.has(r.to) ? t.push("lit") : t.push("faded")), t;
    }
    return ge(() => [i.concepts, i.edges], () => Ae(), { immediate: !0 }), ge([l, I, x], () => {
      Z && Se();
    }), ge(() => i.selectedId, (r) => {
      r && E.has(r) && ve(r);
    }), ge(b, (r) => {
      r && !ne && (ne = new ResizeObserver(() => {
        P && clearTimeout(P), P = setTimeout(() => {
          Z && fe();
        }, 120);
      }), ne.observe(r));
    }), ft(() => {
      ne?.disconnect(), P && clearTimeout(P), window.removeEventListener("mousemove", ue), window.removeEventListener("mouseup", Te), window.removeEventListener("mousemove", Oe), window.removeEventListener("mouseup", We);
    }), g({ fit: fe, focusNode: ve }), (r, t) => (c(), k("div", Ji, [
      e("div", qi, [
        e("div", eo, [
          C(f(A), {
            icon: "tabler:search",
            "aria-hidden": "true"
          }),
          ct(e("input", {
            "onUpdate:modelValue": t[0] || (t[0] = (s) => x.value = s),
            type: "text",
            class: "wkg-search-input",
            placeholder: "Filter pages, # sections, topics…",
            "aria-label": "Filter graph nodes"
          }, null, 512), [
            [dt, x.value]
          ]),
          x.value ? (c(), k("button", {
            key: 0,
            type: "button",
            class: "wkg-search-clear",
            "aria-label": "Clear filter",
            onClick: t[1] || (t[1] = (s) => x.value = "")
          }, [
            C(f(A), {
              icon: "tabler:x",
              "aria-hidden": "true"
            })
          ])) : N("", !0)
        ]),
        e("div", to, [
          e("button", {
            type: "button",
            class: ee(["wkg-pill", { on: l.value === "all" }]),
            onClick: t[2] || (t[2] = (s) => l.value = "all")
          }, [
            t[15] || (t[15] = j(" All ", -1)),
            e("span", null, w(X.value.all), 1)
          ], 2),
          e("button", {
            type: "button",
            class: ee(["wkg-pill", { on: l.value === "pages" }]),
            onClick: t[3] || (t[3] = (s) => l.value = "pages")
          }, [
            t[16] || (t[16] = j(" Pages ", -1)),
            e("span", null, w(X.value.pages), 1)
          ], 2),
          e("button", {
            type: "button",
            class: ee(["wkg-pill is-sec", { on: l.value === "sections" }]),
            onClick: t[4] || (t[4] = (s) => l.value = "sections")
          }, [
            t[17] || (t[17] = j(" # Sections ", -1)),
            e("span", null, w(X.value.sections), 1)
          ], 2),
          X.value.topics ? (c(), k("button", {
            key: 0,
            type: "button",
            class: ee(["wkg-pill is-topic", { on: l.value === "topics" }]),
            onClick: t[5] || (t[5] = (s) => l.value = "topics")
          }, [
            t[18] || (t[18] = j(" Topics ", -1)),
            e("span", null, w(X.value.topics), 1)
          ], 2)) : N("", !0),
          X.value.orphans ? (c(), k("button", {
            key: 1,
            type: "button",
            class: ee(["wkg-pill is-warn", { on: l.value === "orphans" }]),
            onClick: t[6] || (t[6] = (s) => l.value = "orphans")
          }, [
            t[19] || (t[19] = j(" Orphans ", -1)),
            e("span", null, w(X.value.orphans), 1)
          ], 2)) : N("", !0)
        ]),
        e("button", {
          type: "button",
          class: ee(["wkg-toggle-chip doc-wide", { on: I.value }]),
          onClick: t[7] || (t[7] = (s) => I.value = !I.value)
        }, [
          C(f(A), {
            icon: "tabler:link",
            "aria-hidden": "true"
          }),
          t[20] || (t[20] = e("span", null, "Section links", -1))
        ], 2),
        t[21] || (t[21] = e("span", { class: "doc-grow" }, null, -1)),
        Ve(r.$slots, "view-switch"),
        C(f(Le), {
          icon: "tabler:refresh",
          label: "Refresh graph",
          size: "sm",
          spin: y.loading,
          onClick: t[8] || (t[8] = (s) => d("reload"))
        }, null, 8, ["spin"])
      ]),
      e("div", {
        ref_key: "containerRef",
        ref: b,
        class: "wkg-canvas-wrap"
      }, [
        (c(), k("svg", {
          ref_key: "svgRef",
          ref: v,
          class: "wkg-svg",
          onWheel: $,
          onMousedown: Fe,
          onContextmenu: t[10] || (t[10] = Me(() => {
          }, ["prevent"]))
        }, [
          t[25] || (t[25] = qe('<defs><pattern id="wkg-dots" width="28" height="28" patternUnits="userSpaceOnUse"><circle cx="1.5" cy="1.5" r="1.1" class="wkg-dot"></circle></pattern><marker id="wkg-arrow-sec" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M 1 1 L 9 5 L 1 9 z" class="wkg-arrow-sec"></path></marker><marker id="wkg-arrow-page" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="5" markerHeight="5" orient="auto-start-reverse"><path d="M 1 1 L 9 5 L 1 9 z" class="wkg-arrow-page"></path></marker></defs><rect x="-50%" y="-50%" width="200%" height="200%" fill="url(#wkg-dots)" class="wkg-grid-bg"></rect>', 2)),
          e("g", {
            transform: `translate(${n.value},${a.value}) scale(${L.value})`,
            style: Ke({ opacity: B.value ? 1 : 0, transition: "opacity .25s ease" })
          }, [
            e("g", io, [
              (c(!0), k(q, null, re(z.value, (s) => (c(), k("path", {
                key: s.id,
                d: s.path,
                class: ee(u(s)),
                "marker-end": s.edge_type === "section_link" ? "url(#wkg-arrow-sec)" : s.edge_type === "links_to" ? "url(#wkg-arrow-page)" : void 0
              }, null, 10, oo))), 128))
            ]),
            e("g", so, [
              (c(!0), k(q, null, re(R.value, (s) => (c(), k("g", {
                key: s.id,
                transform: `translate(${s.x},${s.y})`,
                class: ee(["wkg-node", [`kind-${s.kind}`, { dim: o(s.id), sel: s.id === y.selectedId, hov: s.id === M.value }]]),
                onMousedown: (T) => ze(T, s.id),
                onMouseenter: (T) => M.value = s.id,
                onMouseleave: t[9] || (t[9] = (T) => M.value = null),
                onDblclick: Me((T) => s.kind === "section" && s.node.page_id ? d("open-page", { pageId: s.node.page_id, sectionSlug: s.node.section_slug }) : s.kind === "page" ? d("open-page", { pageId: s.id }) : void 0, ["stop"])
              }, [
                s.kind === "topic" ? (c(), k(q, { key: 0 }, [
                  t[22] || (t[22] = e("circle", {
                    r: "32",
                    class: "wkg-topic-halo"
                  }, null, -1)),
                  t[23] || (t[23] = e("rect", {
                    x: "-15",
                    y: "-15",
                    width: "30",
                    height: "30",
                    rx: "7",
                    transform: "rotate(45)",
                    class: "wkg-topic-shape"
                  }, null, -1)),
                  e("text", lo, w(f(Xe)(s.node.label, 24)), 1)
                ], 64)) : s.kind === "section" ? (c(), k(q, { key: 1 }, [
                  e("rect", {
                    x: -s.w / 2,
                    y: -s.h / 2,
                    width: s.w,
                    height: s.h,
                    rx: "14",
                    class: "wkg-sec-shape"
                  }, null, 8, ro),
                  e("text", co, " # " + w(f(Xe)(s.node.label, 22)), 1)
                ], 64)) : (c(), k(q, { key: 2 }, [
                  e("rect", {
                    x: -s.w / 2,
                    y: -s.h / 2,
                    width: s.w,
                    height: s.h,
                    rx: "10",
                    class: ee(["wkg-page-shape", { home: s.node.is_home }])
                  }, null, 10, uo),
                  e("text", po, w(f(Xe)(s.node.label, 24)), 1),
                  (s.node.incoming_links || 0) > 0 ? (c(), k("g", {
                    key: 0,
                    transform: `translate(${s.w / 2 - 4}, ${-s.h / 2 + 2})`
                  }, [
                    t[24] || (t[24] = e("circle", {
                      r: "9",
                      class: "wkg-badge-bg"
                    }, null, -1)),
                    e("text", vo, w(s.node.incoming_links), 1)
                  ], 8, go)) : N("", !0)
                ], 64))
              ], 42, ao))), 128))
            ])
          ], 12, no)
        ], 544)),
        t[27] || (t[27] = qe('<div class="wkg-legend"><span class="wkg-leg-item"><i class="wkg-swatch page"></i>Page</span><span class="wkg-leg-item"><i class="wkg-swatch sec"></i># Linked Section</span><span class="wkg-leg-item"><i class="wkg-swatch topic"></i>Topic</span><span class="wkg-leg-item"><i class="wkg-line sec"></i>Section link</span></div>', 1)),
        e("div", ko, [
          e("button", {
            type: "button",
            class: "gx-ctrl",
            title: "Zoom in",
            "aria-label": "Zoom in",
            onClick: t[11] || (t[11] = (s) => Ce(1.25))
          }, [
            C(f(A), {
              icon: "tabler:plus",
              "aria-hidden": "true"
            })
          ]),
          e("span", ho, w(Math.round(L.value * 100)) + "%", 1),
          e("button", {
            type: "button",
            class: "gx-ctrl",
            title: "Zoom out",
            "aria-label": "Zoom out",
            onClick: t[12] || (t[12] = (s) => Ce(0.8))
          }, [
            C(f(A), {
              icon: "tabler:minus",
              "aria-hidden": "true"
            })
          ]),
          e("button", {
            type: "button",
            class: "gx-ctrl fit",
            title: "Fit graph",
            "aria-label": "Fit graph",
            onClick: t[13] || (t[13] = (s) => fe())
          }, [
            C(f(A), {
              icon: "tabler:focus-centered",
              "aria-hidden": "true"
            })
          ])
        ]),
        C(ut, { name: "gx-ins-fade" }, {
          default: J(() => [
            U.value ? (c(), k("aside", fo, [
              e("div", mo, [
                e("span", {
                  class: ee(["wkg-prev-badge", S(U.value)])
                }, [
                  C(f(A), {
                    icon: S(U.value) === "section" ? "tabler:hash" : S(U.value) === "topic" ? "tabler:topology-star-3" : "tabler:file-text",
                    "aria-hidden": "true"
                  }, null, 8, ["icon"]),
                  e("span", null, w(S(U.value) === "section" ? "Linked Section" : S(U.value) === "topic" ? "Topic" : "Wiki Page"), 1)
                ], 2),
                e("button", {
                  type: "button",
                  class: "gx-ins-x",
                  "aria-label": "Close preview",
                  onClick: t[14] || (t[14] = (s) => d("select", ""))
                }, [
                  C(f(A), {
                    icon: "tabler:x",
                    "aria-hidden": "true"
                  })
                ])
              ]),
              e("h3", yo, w(U.value.label), 1),
              S(U.value) === "section" && U.value.page_title ? (c(), k("p", wo, [
                t[26] || (t[26] = j(" Section inside ", -1)),
                e("b", null, w(U.value.page_title), 1)
              ])) : U.value.description ? (c(), k("p", bo, w(U.value.description), 1)) : N("", !0),
              S(U.value) !== "topic" ? (c(), k("div", _o, [
                C(f(Ue), {
                  variant: "primary",
                  icon: S(U.value) === "section" ? "tabler:arrow-right" : "tabler:pencil",
                  onClick: h
                }, {
                  default: J(() => [
                    j(w(S(U.value) === "section" ? "Jump to § Section" : "Open page"), 1)
                  ]),
                  _: 1
                }, 8, ["icon"])
              ])) : N("", !0),
              e("div", xo, [
                se.value.length ? (c(), k("div", $o, [
                  e("div", Co, "Linked from (" + w(se.value.length) + ")", 1),
                  (c(!0), k(q, null, re(se.value, (s) => (c(), k("button", {
                    key: s.id,
                    type: "button",
                    class: "wkg-prev-rel",
                    onClick: (T) => d("select", s.from_node_id)
                  }, [
                    e("span", Mo, w(s.from_label || s.from_node_id.slice(0, 8)), 1),
                    s.context_snippet ? (c(), k("span", So, w(s.context_snippet), 1)) : N("", !0)
                  ], 8, Io))), 128))
                ])) : N("", !0),
                ie.value.length ? (c(), k("div", To, [
                  e("div", Po, "Links to (" + w(ie.value.length) + ")", 1),
                  (c(!0), k(q, null, re(ie.value, (s) => (c(), k("button", {
                    key: s.id,
                    type: "button",
                    class: "wkg-prev-rel",
                    onClick: (T) => d("select", s.to_node_id)
                  }, [
                    e("span", Lo, w(s.to_label || s.to_node_id.slice(0, 8)), 1),
                    s.link_text ? (c(), k("span", Ro, w(s.link_text), 1)) : N("", !0)
                  ], 8, Do))), 128))
                ])) : N("", !0),
                !se.value.length && !ie.value.length ? (c(), k("p", No, " No direct links yet. ")) : N("", !0)
              ])
            ])) : N("", !0)
          ]),
          _: 1
        })
      ], 512)
    ]));
  }
}), Ao = { class: "kb-page" }, Oo = ["disabled"], Wo = {
  class: "wk-view-seg",
  role: "tablist",
  "aria-label": "Wiki mode"
}, Bo = {
  class: "wk-view-seg",
  role: "tablist",
  "aria-label": "Wiki mode"
}, lt = "kb10:wiki:view", Ho = /* @__PURE__ */ Ne({
  __name: "KbWiki",
  setup(y) {
    const g = Pt(), p = Dt(), i = W(() => g.value.config?.kb_id || ""), d = W(() => g.value.config?.route || "");
    let l = !1;
    function I() {
      const $ = g.value.config?.view;
      return $ === "graph" || $ === "wiki" ? $ : localStorage.getItem(lt) === "graph" ? "graph" : "wiki";
    }
    const x = D(I());
    ge(() => g.value.config?.view, ($) => {
      ($ === "graph" || $ === "wiki") && $ !== x.value && (x.value = $);
    });
    function M($) {
      x.value = $;
      try {
        localStorage.setItem(lt, $);
      } catch {
      }
    }
    const b = D(!1), v = D(""), n = D(""), a = D([]), L = D([]), B = D(null), E = D(""), R = D(""), z = D(0), Z = D(null), V = D(!1), ne = W(() => {
      const $ = Z.value;
      return $ ? $.error ? `Graph enrichment failed: ${$.error}` : $.agent_missing ? $.agent_error || "The configured enrichment agent is unavailable; documents fall back to default placement." : "" : "";
    }), P = W(() => !!Z.value?.error);
    async function _() {
      if (!(!i.value || V.value)) {
        V.value = !0;
        try {
          await Re.post(`/api/v1/kb10/${i.value}/enrichment`), Z.value = null;
        } catch ($) {
          Be.handleError($?.response?.status === 401 ? "auth-expired" : "other", $);
        } finally {
          V.value = !1;
        }
      }
    }
    const m = W(() => {
      const $ = /* @__PURE__ */ new Map();
      for (const O of a.value) $.set(O.id, O);
      return $;
    }), S = W(() => new Set((B.value?.pages || []).map(($) => $.id)));
    let Y = 0, X = !1;
    async function pe($ = !1) {
      const O = i.value;
      if (!O || X) return;
      const oe = ++Y;
      $ || (b.value = !0), v.value = "";
      try {
        const [le, G] = await Promise.all([
          Re.get(`/api/v1/kb10/${O}/graph?include_indexing=true&include_sections=true`),
          Re.get(`/api/v1/kb10/${O}/wiki/tree`).catch(() => null)
        ]);
        if (oe !== Y || i.value !== O) return;
        const de = le?.data;
        if (de?.success) {
          a.value = de.nodes || [], L.value = de.edges || [], n.value = St(de.pending_source);
          const we = de.enrichment || {};
          Z.value = we.error || we.agent_missing ? we : null;
        } else
          v.value = de?.error && it(de.error) ? nt : de?.error || "";
        G?.data?.success && (B.value = {
          home: G.data.home || null,
          description: G.data.description || "",
          pages: Array.isArray(G.data.pages) ? G.data.pages : [],
          topics: Array.isArray(G.data.topics) ? G.data.topics : [],
          top_sections: Array.isArray(G.data.top_sections) ? G.data.top_sections : [],
          total_links: Number(G.data.total_links) || 0
        }), E.value && !m.value.has(E.value) && !S.value.has(E.value) && (E.value = ""), !E.value && d.value && (m.value.has(d.value) || S.value.has(d.value)) && U(d.value), z.value++;
      } catch (le) {
        if (oe !== Y) return;
        const G = le?.response?.data?.error || le?.message || "could not load the knowledge base";
        v.value = it(G) ? nt : G, Be.handleError(le?.response?.status === 401 ? "auth-expired" : "other", le);
      } finally {
        oe === Y && !$ && (b.value = !1);
      }
    }
    function U($) {
      if (($ || "") !== (E.value || "")) {
        if (!$) {
          E.value = "";
          return;
        }
        !m.value.has($) && !S.value.has($) || (l = !0, E.value = $, l = !1);
      }
    }
    ge(E, ($) => {
      l || p("navigate", $ || "");
    }), ge(d, ($) => U($));
    let se = null;
    function ie() {
      se && (clearTimeout(se), se = null);
    }
    function ce() {
      X || !i.value || (ie(), se = setTimeout(() => {
        se = null, pe(!0);
      }, 400));
    }
    function ae() {
      X = !0, Y++, ie(), b.value = !1;
    }
    let K = null, ye = 0;
    function Se($) {
      const O = ++ye;
      if (X = !1, K && (K(), K = null), !$) return;
      const oe = Tt(
        $,
        () => {
          O === ye && ce();
        },
        () => {
          O === ye && ae();
        }
      );
      if (O !== ye) {
        oe && oe();
        return;
      }
      K = oe;
    }
    Qe(() => {
      ye++, ie(), K && K();
    }), ge(i, ($) => {
      ie(), E.value = "", R.value = "", n.value = "", B.value = null, Se($), pe();
    }, { immediate: !0 });
    function fe($) {
      $ !== E.value && (E.value = $);
    }
    function ve($) {
      E.value = $.pageId, R.value = $.sectionSlug || "", M("wiki");
    }
    function $e($) {
      $ && (E.value = $), M("graph");
    }
    function Ae() {
      i.value && p("kb-changed", { kb_id: i.value }), pe(!0);
    }
    function Ce() {
      pe();
    }
    return ($, O) => (c(), k("div", Ao, [
      v.value ? (c(), te(f(Ge), {
        key: 0,
        tone: "info"
      }, {
        default: J(() => [
          j(w(v.value), 1)
        ]),
        _: 1
      })) : N("", !0),
      n.value ? (c(), te(f(Ge), {
        key: 1,
        role: "status"
      }, {
        default: J(() => [
          j(w(n.value), 1)
        ]),
        _: 1
      })) : N("", !0),
      ne.value ? (c(), te(f(Ge), {
        key: 2,
        tone: "warn"
      }, {
        default: J(() => [
          j(w(ne.value) + " ", 1),
          P.value ? (c(), k("button", {
            key: 0,
            type: "button",
            class: "kx-notice-action",
            disabled: V.value,
            onClick: _
          }, w(V.value ? "Retrying…" : "Retry"), 9, Oo)) : N("", !0)
        ]),
        _: 1
      })) : N("", !0),
      b.value && !a.value.length && !B.value?.pages?.length ? (c(), te(f(Et), {
        key: 3,
        icon: x.value === "graph" ? "tabler:topology-star-3" : void 0,
        label: x.value === "graph" ? "Building the wiki graph…" : void 0
      }, null, 8, ["icon", "label"])) : (c(), te(ut, {
        key: 4,
        name: "kb-fade",
        mode: "out-in"
      }, {
        default: J(() => [
          x.value === "wiki" ? (c(), te(Qi, {
            key: "wiki",
            class: "kb-view",
            "kb-id": i.value,
            concepts: a.value,
            edges: L.value,
            "wiki-tree": B.value,
            "selected-id": E.value,
            "target-section": R.value,
            "connections-nonce": z.value,
            loading: b.value,
            onSelect: fe,
            onOpenGraph: $e,
            onChanged: Ae,
            onReload: Ce
          }, {
            "view-switch": J(() => [
              e("div", Wo, [
                e("button", {
                  type: "button",
                  role: "tab",
                  class: "wk-seg-btn on",
                  "aria-selected": "true",
                  onClick: O[0] || (O[0] = (oe) => M("wiki"))
                }, [
                  C(f(A), {
                    icon: "tabler:book-2",
                    "aria-hidden": "true"
                  }),
                  O[4] || (O[4] = e("span", null, "Pages", -1))
                ]),
                e("button", {
                  type: "button",
                  role: "tab",
                  class: "wk-seg-btn",
                  "aria-selected": "false",
                  onClick: O[1] || (O[1] = (oe) => M("graph"))
                }, [
                  C(f(A), {
                    icon: "tabler:topology-star-3",
                    "aria-hidden": "true"
                  }),
                  O[5] || (O[5] = e("span", null, "Graph", -1))
                ])
              ])
            ]),
            _: 1
          }, 8, ["kb-id", "concepts", "edges", "wiki-tree", "selected-id", "target-section", "connections-nonce", "loading"])) : (c(), te(Eo, {
            key: "graph",
            class: "kb-view",
            "kb-id": i.value,
            concepts: a.value,
            edges: L.value,
            "selected-id": E.value,
            loading: b.value,
            onSelect: fe,
            onOpenPage: ve,
            onReload: Ce
          }, {
            "view-switch": J(() => [
              e("div", Bo, [
                e("button", {
                  type: "button",
                  role: "tab",
                  class: "wk-seg-btn",
                  "aria-selected": "false",
                  onClick: O[2] || (O[2] = (oe) => M("wiki"))
                }, [
                  C(f(A), {
                    icon: "tabler:book-2",
                    "aria-hidden": "true"
                  }),
                  O[6] || (O[6] = e("span", null, "Pages", -1))
                ]),
                e("button", {
                  type: "button",
                  role: "tab",
                  class: "wk-seg-btn on",
                  "aria-selected": "true",
                  onClick: O[3] || (O[3] = (oe) => M("graph"))
                }, [
                  C(f(A), {
                    icon: "tabler:topology-star-3",
                    "aria-hidden": "true"
                  }),
                  O[7] || (O[7] = e("span", null, "Graph", -1))
                ])
              ])
            ]),
            _: 1
          }, 8, ["kb-id", "concepts", "edges", "selected-id", "loading"]))
        ]),
        _: 1
      }))
    ]));
  }
}), Go = {
  rootComponent: Ho
};
export {
  Go as mountConfig
};
