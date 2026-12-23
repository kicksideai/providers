import { defineComponent as u, openBlock as a, createElementBlock as l, normalizeClass as d, createBlock as f, unref as p, createCommentVNode as m, renderSlot as h } from "vue";
import { Icon as y } from "@iconify/vue";
function k(t) {
  const r = t.metadata || {}, e = String(r.original_mime_type || r.source_mime || "").toLowerCase() || (t.content_type || "").toLowerCase();
  return r.source_url ? "tabler:world" : e === "application/pdf" ? "tabler:file-type-pdf" : e.includes("wordprocessingml") || e === "application/msword" ? "tabler:file-type-docx" : e.includes("spreadsheet") || e.includes("excel") ? "tabler:file-type-xls" : e === "text/csv" ? "tabler:table" : e === "application/json" ? "tabler:json" : e.includes("presentation") || e.includes("powerpoint") ? "tabler:presentation" : e === "text/html" ? "tabler:file-code" : e.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function x(t) {
  if (!t) return "";
  const r = new Date(t), n = r.getTime();
  if (Number.isNaN(n)) return "";
  const e = Date.now() - n, s = Math.round(e / 1e3);
  if (s < 45) return "just now";
  const o = Math.round(s / 60);
  if (o < 60) return `${o}m ago`;
  const i = Math.round(o / 60);
  if (i < 24) return `${i}h ago`;
  const c = Math.round(i / 24);
  return c < 7 ? `${c}d ago` : r.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
const b = {
  key: 0,
  class: "kp-pill-dot",
  "aria-hidden": "true"
}, _ = /* @__PURE__ */ u({
  __name: "StatusPill",
  props: {
    severity: { default: "secondary" },
    icon: {},
    dot: { type: Boolean }
  },
  setup(t) {
    return (r, n) => (a(), l("span", {
      class: d(["kp-pill", `kp-pill-${t.severity}`])
    }, [
      t.dot ? (a(), l("span", b)) : t.icon ? (a(), f(p(y), {
        key: 1,
        icon: t.icon,
        "aria-hidden": "true"
      }, null, 8, ["icon"])) : m("", !0),
      h(r.$slots, "default")
    ], 2));
  }
});
export {
  _,
  k as d,
  x as r
};
