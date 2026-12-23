import { defineComponent as _, ref as a, watch as v, nextTick as C, onMounted as x, onBeforeUnmount as b, openBlock as u, createBlock as B, Transition as F, withCtx as U, createElementBlock as k, withModifiers as L, normalizeClass as T, createElementVNode as c, createVNode as y, unref as N, toDisplayString as V, createCommentVNode as p } from "vue";
import { Icon as $ } from "@iconify/vue";
import { d as q } from "./AddPanel.vue_vue_type_script_setup_true_lang-Da5Hrg58.js";
import { api as M } from "@wippy-fe/proxy";
const O = ["aria-label"], R = { class: "kc-orig-h" }, S = { class: "kc-orig-title" }, z = { class: "kc-orig-title-t" }, D = { class: "kc-orig-b" }, I = ["content-type", "source-url", "filename"], H = /* @__PURE__ */ _({
  __name: "OriginalOverlay",
  props: {
    open: { type: Boolean },
    title: {},
    contentType: {},
    sourceUrl: {},
    filename: {},
    contained: { type: Boolean, default: !1 }
  },
  emits: ["close"],
  setup(t, { emit: g }) {
    const n = t, l = g, d = a(null);
    function h() {
      if (n.contained) return;
      const e = d.value;
      e && e.requestFullscreen && !document.fullscreenElement && e.requestFullscreen().catch(() => {
      });
    }
    function f() {
      document.fullscreenElement && document.exitFullscreen().catch(() => {
      });
    }
    function i(e) {
      e.key === "Escape" && l("close");
    }
    function m() {
      n.open && !document.fullscreenElement && l("close");
    }
    v(() => n.open, (e) => {
      e ? (window.addEventListener("keydown", i), C(h)) : (window.removeEventListener("keydown", i), f());
    });
    const o = a(""), s = a("");
    async function w() {
      if (o.value = "", s.value = "", !(!n.open || !n.sourceUrl))
        try {
          const { data: e } = await M.get(n.sourceUrl);
          e?.success && typeof e.url == "string" && (o.value = e.url, s.value = typeof e.content_type == "string" ? e.content_type : "");
        } catch {
        }
    }
    return v(() => [n.open, n.sourceUrl], w, { immediate: !0 }), x(() => {
      n.contained || document.addEventListener("fullscreenchange", m);
    }), b(() => {
      document.removeEventListener("fullscreenchange", m), window.removeEventListener("keydown", i), f();
    }), (e, r) => (u(), B(F, { name: "kc-orig" }, {
      default: U(() => [
        t.open ? (u(), k("div", {
          key: 0,
          ref_key: "maskRef",
          ref: d,
          class: T(["kc-orig-mask", { "kc-orig-contained": t.contained }]),
          onClick: r[1] || (r[1] = L((E) => l("close"), ["self"]))
        }, [
          c("section", {
            class: "kc-orig",
            role: "dialog",
            "aria-label": t.title
          }, [
            c("header", R, [
              c("span", S, [
                y(N($), {
                  icon: "tabler:file-search",
                  "aria-hidden": "true"
                }),
                c("span", z, V(t.title), 1)
              ]),
              y(q, {
                icon: "tabler:x",
                label: "Close",
                onClick: r[0] || (r[0] = (E) => l("close"))
              })
            ]),
            c("div", D, [
              o.value ? (u(), k("wc-resource-view", {
                key: o.value,
                class: "kc-orig-rv",
                "content-type": s.value || t.contentType,
                "source-url": o.value,
                filename: t.filename
              }, null, 8, I)) : p("", !0)
            ])
          ], 8, O)
        ], 2)) : p("", !0)
      ]),
      _: 1
    }));
  }
});
export {
  H as _
};
