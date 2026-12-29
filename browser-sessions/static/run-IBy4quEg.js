import { defineComponent as I, ref as v, computed as C, onMounted as K, openBlock as t, createElementBlock as r, normalizeClass as $, createElementVNode as n, createVNode as T, toDisplayString as u, createBlock as p, withCtx as A, createTextVNode as B, unref as E, createCommentVNode as d, Fragment as k, renderList as F, normalizeStyle as M } from "vue";
import { z as U, A as J, B as Q, o as D, C as W, D as X, v as Y, w as O, E as P, d as G, e as Z, F as ee, n as te, G as ae, H as le } from "./lazy-mount-D3k2vllC.js";
const se = { class: "bs-head" }, ne = ["title"], re = {
  key: 1,
  class: "bs-sub"
}, oe = {
  key: 3,
  class: "br-body"
}, ue = {
  class: "br-steps",
  "aria-label": "Steps"
}, ie = ["aria-current", "onClick"], ve = { class: "br-number" }, de = ["title"], ce = { class: "br-side" }, fe = {
  key: 1,
  class: "bv-bar"
}, pe = { class: "bv-note is-first" }, be = ["src", "alt"], me = {
  key: 2,
  class: "br-facts"
}, ke = { class: "is-bad" }, ye = { class: "br-calls" }, we = /* @__PURE__ */ I({
  __name: "run",
  props: {
    id: {}
  },
  emits: ["back", "remove"],
  setup(R, { emit: j }) {
    const L = R, N = j, s = v([]), i = v(0), b = v(""), h = v(0), f = v(!1), c = v(""), y = v(!1), S = v(!1), g = v(""), q = le(), o = C(() => s.value[i.value]), V = C(() => o.value ? U(o.value) : []), z = C(() => s.value.find((l) => l.title)?.title || s.value[0]?.url || "A page"), _ = C(() => {
      const l = s.value.at(-1);
      return !!l && J({ ended: l.kind === "close", last_at: l.at }, l.kind === "handoff");
    });
    async function x() {
      const l = q();
      try {
        const e = await ee(L.id);
        if (e.actor && !g.value && (g.value = (await te([e.actor]))[e.actor] || "Another person"), !l()) return;
        const a = i.value === s.value.length - 1;
        s.value = e.steps, S.value = e.can_delete === !0, c.value = "", y.value && a && _.value && await m(s.value.length - 1);
      } catch (e) {
        if (!l()) return;
        c.value = e.message;
      }
      y.value || (y.value = !0, await m(_.value ? s.value.length - 1 : 0));
    }
    async function m(l) {
      if (l < 0 || l >= s.value.length) return;
      i.value = l, c.value = "";
      const e = s.value.slice(0, l + 1).reverse().find((a) => a.has_picture);
      if (!e) {
        b.value = "";
        return;
      }
      try {
        const a = await ae(L.id, e.step);
        if (i.value !== l) return;
        b.value = a, h.value = e.step;
      } catch (a) {
        if (i.value !== l) return;
        b.value = "", c.value = a.message;
      }
    }
    function H(l) {
      const e = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[l.key];
      e && (l.preventDefault(), m(i.value + e));
    }
    return K(x), Q(async () => {
      (_.value || !y.value) && await x();
    }, 0), (l, e) => (t(), r("div", {
      class: $(["bv br", { "is-fit": !f.value }]),
      onKeydown: H
    }, [
      n("header", se, [
        T(D, {
          icon: "tabler:arrow-left",
          label: "Back",
          onClick: e[0] || (e[0] = (a) => N("back"))
        }),
        n("h1", {
          class: "kx-cut",
          title: z.value
        }, u(z.value), 9, ne),
        _.value ? (t(), p(W, {
          key: 0,
          severity: "info",
          dot: ""
        }, {
          default: A(() => [...e[6] || (e[6] = [
            B("Going on now", -1)
          ])]),
          _: 1
        })) : s.value.length ? (t(), r("span", re, u(E(X)(s.value[0].at)), 1)) : d("", !0),
        S.value ? (t(), p(D, {
          key: 2,
          variant: "danger",
          icon: "tabler:trash",
          label: "Delete",
          class: "bs-end",
          onClick: e[1] || (e[1] = (a) => N("remove"))
        })) : d("", !0),
        s.value.length ? (t(), r("span", {
          key: 3,
          class: $(["bs-time", { "bs-end": !S.value }])
        }, u(i.value + 1) + " of " + u(s.value.length), 3)) : d("", !0),
        T(D, {
          variant: "bordered",
          icon: "tabler:chevron-left",
          label: "Previous",
          disabled: i.value < 1,
          onClick: e[2] || (e[2] = (a) => m(i.value - 1))
        }, null, 8, ["disabled"]),
        T(D, {
          variant: "bordered",
          icon: "tabler:chevron-right",
          label: "Next",
          disabled: i.value >= s.value.length - 1,
          onClick: e[3] || (e[3] = (a) => m(i.value + 1))
        }, null, 8, ["disabled"])
      ]),
      y.value ? !s.value.length && c.value ? (t(), p(O, {
        key: 1,
        icon: "tabler:alert-triangle",
        title: "This history could not be read",
        hint: c.value,
        cta: "Try again",
        onCta: x
      }, null, 8, ["hint"])) : s.value.length ? (t(), r("div", oe, [
        n("ol", ue, [
          (t(!0), r(k, null, F(s.value, (a, w) => (t(), r("li", {
            key: a.step
          }, [
            n("button", {
              class: "br-step",
              type: "button",
              "aria-current": w === i.value ? "step" : void 0,
              onClick: (he) => m(w)
            }, [
              n("span", ve, u(a.step), 1),
              n("span", {
                class: $(["br-text", { "is-bad": !a.ok }]),
                title: E(P)(a, g.value)
              }, u(E(P)(a, g.value)), 11, de)
            ], 8, ie)
          ]))), 128))
        ]),
        n("div", ce, [
          c.value ? (t(), p(G, {
            key: 0,
            tone: "error"
          }, {
            default: A(() => [
              B(u(c.value), 1)
            ]),
            _: 1
          })) : d("", !0),
          b.value ? (t(), r("div", fe, [
            n("span", pe, u(o.value && h.value !== o.value.step ? `This step has no picture. This is the page after step ${h.value}.` : ""), 1),
            T(Z, {
              variant: "ghost",
              small: "",
              "aria-pressed": f.value,
              onClick: e[5] || (e[5] = (a) => f.value = !f.value)
            }, {
              default: A(() => [
                B(u(f.value ? "Fit" : "Enlarge"), 1)
              ]),
              _: 1
            }, 8, ["aria-pressed"])
          ])) : d("", !0),
          n("div", {
            class: $(["bv-frame", { "is-large": f.value }])
          }, [
            b.value ? (t(), r("img", {
              key: 0,
              class: "bv-picture",
              src: b.value,
              style: M(f.value ? { width: "max(100%, 900px)" } : {}),
              alt: `The page after step ${h.value}`
            }, null, 12, be)) : (t(), p(G, { key: 1 }, {
              default: A(() => [...e[7] || (e[7] = [
                B("This step has no picture.", -1)
              ])]),
              _: 1
            }))
          ], 2),
          o.value ? (t(), r("dl", me, [
            o.value.error ? (t(), r(k, { key: 0 }, [
              e[8] || (e[8] = n("dt", null, "Problem", -1)),
              n("dd", ke, u(o.value.error), 1)
            ], 64)) : d("", !0),
            o.value.url ? (t(), r(k, { key: 1 }, [
              e[9] || (e[9] = n("dt", null, "Page", -1)),
              n("dd", null, u(o.value.url), 1)
            ], 64)) : d("", !0),
            V.value.length ? (t(), r(k, { key: 2 }, [
              e[10] || (e[10] = n("dt", null, "Steps", -1)),
              n("dd", null, [
                n("ol", ye, [
                  (t(!0), r(k, null, F(V.value, (a, w) => (t(), r("li", { key: w }, u(a), 1))), 128))
                ])
              ])
            ], 64)) : o.value.kind !== "open" && (o.value.name || o.value.detail) ? (t(), r(k, { key: 3 }, [
              e[11] || (e[11] = n("dt", null, "Call", -1)),
              n("dd", null, u([o.value.name, o.value.detail].filter(Boolean).join(" ")), 1)
            ], 64)) : d("", !0)
          ])) : d("", !0)
        ])
      ])) : (t(), p(O, {
        key: 2,
        icon: "tabler:history-off",
        title: "This history is not there",
        hint: "It was deleted, or its days are over.",
        cta: "Back",
        onCta: e[4] || (e[4] = (a) => N("back"))
      })) : (t(), p(Y, {
        key: 0,
        label: "Loading steps"
      }))
    ], 34));
  }
});
export {
  we as default
};
