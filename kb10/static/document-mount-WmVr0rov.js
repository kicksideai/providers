import { ref as r, computed as O, onBeforeUnmount as xe, watch as ce, defineComponent as _e, openBlock as n, createElementBlock as l, createElementVNode as a, createTextVNode as L, toDisplayString as c, createCommentVNode as p, renderSlot as Me, createBlock as J, Transition as qe, withCtx as ee, withModifiers as We, normalizeClass as se, createVNode as S, unref as e, onMounted as Oe, withDirectives as Te, vModelText as De, Fragment as ne, renderList as me, nextTick as Ne } from "vue";
import { Icon as Y } from "@iconify/vue";
import { api as ae, host as ye, loadByTagName as Ue } from "@wippy-fe/proxy";
import { u as je, a as ze } from "./wc-runtime-CuuaQDIp.js";
import { s as Ae, E as Le, i as Re, f as Fe, c as Ke, _ as pe, a as Ce, b as He, d as Xe, u as Ge, e as Qe, n as be, g as Je, h as Be, j as Ye, k as Ze, l as we, m as et, o as tt, p as nt, q as at, r as lt, t as ot } from "./AddPanel.vue_vue_type_script_setup_true_lang-Dhp-dA8l.js";
import { _ as ke } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const Ve = {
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
function st(o) {
  const v = o.content_type || "";
  if (Ve[v]) return Ve[v];
  const t = o.metadata || {}, f = String(t.filename || t.source_url || t.title || ""), g = f.lastIndexOf(".");
  if (g > 0 && g < f.length - 1) {
    const b = f.slice(g + 1).split(/[?#]/)[0];
    if (b.length <= 5) return b.toUpperCase();
  }
  return t.source_url ? "URL" : v.startsWith("image/") ? "IMG" : "DOC";
}
function Pe(o) {
  const v = o.content_type || "";
  return (o.metadata || {}).source_url ? "tabler:world" : v === "application/pdf" ? "tabler:file-type-pdf" : v === "text/markdown" ? "tabler:markdown" : v === "text/csv" || v.includes("spreadsheet") || v.includes("excel") ? "tabler:table" : v === "application/json" ? "tabler:json" : v.includes("word") || v.includes("document") ? "tabler:file-text" : v.includes("presentation") || v.includes("powerpoint") ? "tabler:presentation" : v === "text/html" ? "tabler:file-code" : v.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function Ee(o) {
  if (!o) return "";
  const v = new Date(o), t = v.getTime();
  if (Number.isNaN(t)) return "";
  const f = Date.now() - t, g = Math.round(f / 1e3);
  if (g < 45) return "just now";
  const b = Math.round(g / 60);
  if (b < 60) return `${b}m ago`;
  const s = Math.round(b / 60);
  if (s < 24) return `${s}h ago`;
  const i = Math.round(s / 24);
  return i < 7 ? `${i}d ago` : v.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function Se(o) {
  if (!o) return "";
  const v = new Date(o);
  return Number.isNaN(v.getTime()) ? "" : v.toLocaleString(void 0, {
    year: "numeric",
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit"
  });
}
function it(o) {
  const v = o.metadata || {}, t = v.contextual_prefix_chunks, f = v.contextual_prefix_total_chunks;
  return !Number.isInteger(t) || !Number.isInteger(f) || t < 0 || f < 0 || t > f ? null : { prefixed: t, total: f };
}
const rt = 400;
function ut(o, v = {}) {
  const t = r(!1), f = r(""), g = r(""), b = r(!1), s = r([]), i = r(0), _ = r(50), C = r(0), V = O(() => Math.max(1, Math.ceil(C.value / _.value))), W = O(() => i.value > 0), H = O(() => i.value < V.value - 1), P = r({}), Z = 2e4, q = /* @__PURE__ */ new Map(), X = /* @__PURE__ */ new Map();
  function re(k) {
    const I = { ...P.value };
    delete I[k], P.value = I;
    const A = q.get(k);
    A && (clearTimeout(A), q.delete(k)), X.delete(k);
  }
  const K = s;
  function $(k) {
    return K.value.find((I) => I.id === k);
  }
  let B = 0, y = !1;
  async function le() {
    const k = o();
    if (!k || y) return;
    const I = ++B;
    t.value = !0, f.value = "";
    try {
      const A = i.value * _.value, F = v.includeIndexing ? "&include_indexing=true" : "", j = v.scope?.(), ge = j ? `scope=${j}` : "node_type=document", { data: oe } = await ae.get(`/api/v1/kb10/${k}/browse?${ge}&limit=${_.value}&offset=${A}${F}`);
      if (I !== B || o() !== k) return;
      if (!oe?.success) {
        f.value = oe?.error && Re(oe.error) ? Le : oe?.error || "Could not load contents";
        return;
      }
      return s.value = oe.nodes || [], C.value = Number(oe.total) || 0, g.value = Fe(oe.pending_source), b.value = oe.pending_source?.retrying === !0, !0;
    } catch (A) {
      if (I !== B) return;
      const F = A?.response?.data?.error || A?.message || "could not load contents";
      f.value = Re(F) ? Le : F, ye.handleError(A?.response?.status === 401 ? "auth-expired" : "other", A);
    } finally {
      I === B && (t.value = !1);
    }
  }
  function de(k) {
    const I = Math.max(0, Math.min(k, V.value - 1));
    I !== i.value && (i.value = I, x(), le());
  }
  function ve() {
    H.value && de(i.value + 1);
  }
  function w() {
    W.value && de(i.value - 1);
  }
  async function m(k) {
    const I = o();
    if (!I || P.value[k.id]) return !1;
    const A = Ke(k);
    X.set(k.id, { kbId: I, scope: v.scope?.() }), P.value = { ...P.value, [k.id]: !0 };
    let F = !1;
    try {
      const { data: j } = await ae.delete(`/api/v1/knowledge/${I}/content`, { data: A });
      j?.success ? (F = !0, f.value = "Delete queued. The row clears once indexing catches up.") : f.value = j?.error || "could not queue delete";
    } catch (j) {
      f.value = j?.response?.data?.error || j?.message || "could not queue delete", ye.handleError(j?.response?.status === 401 ? "auth-expired" : "other", j);
    } finally {
      if (!F)
        re(k.id);
      else {
        const j = k.id;
        q.set(j, setTimeout(() => {
          P.value[j] && (re(j), f.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, Z));
      }
    }
    return F;
  }
  function T() {
    const k = Object.keys(P.value);
    if (k.length === 0) return;
    const I = new Set(s.value.map((F) => F.id)), A = k.filter((F) => {
      const j = X.get(F);
      return j?.kbId === o() && j.scope === v.scope?.() && !I.has(F);
    });
    if (A.length) {
      for (const F of A) re(F);
      Object.keys(P.value).length || (f.value = ""), v.onChanged?.();
    }
  }
  let G, U = !1, R = !1;
  function x() {
    G !== void 0 && clearTimeout(G), G = void 0, R = !1;
  }
  function D() {
    if (!(!o() || y)) {
      if (U) {
        R = !0;
        return;
      }
      G === void 0 && (G = setTimeout(async () => {
        G = void 0, U = !0;
        try {
          await le() && T();
        } finally {
          U = !1;
          const k = R;
          R = !1, k && D();
        }
      }, rt));
    }
  }
  function N() {
    y = !0, x(), B++, t.value = !1, q.forEach((k) => clearTimeout(k)), q.clear(), X.clear(), P.value = {};
  }
  let Q = null, ie = 0;
  function ue(k) {
    const I = ++ie;
    if (y = !1, Q && (Q(), Q = null), !k) return;
    const A = Ae(
      k,
      () => {
        I === ie && D();
      },
      () => {
        I === ie && N();
      }
    );
    if (I !== ie) {
      A && A();
      return;
    }
    Q = A;
  }
  return xe(() => {
    ie++, x(), B++, Q && Q(), q.forEach((k) => clearTimeout(k)), q.clear();
  }), ce([o, () => v.scope?.()], ([k], [I]) => {
    x(), i.value = 0, C.value = 0, s.value = [], g.value = "", b.value = !1, k !== I && ue(k), le();
  }, { immediate: !0 }), {
    loading: t,
    notice: f,
    indexingNotice: g,
    indexingRetrying: b,
    nodes: s,
    documents: K,
    deleting: P,
    load: le,
    reload: le,
    remove: m,
    findDoc: $,
    page: i,
    pageSize: _,
    total: C,
    pageCount: V,
    hasPrev: W,
    hasNext: H,
    next: ve,
    prev: w,
    goToPage: de,
    scheduleRefresh: D
  };
}
const dt = 2;
function ct(o) {
  const v = r(null), t = r("");
  let f = 0;
  async function g() {
    const s = o(), i = ++f;
    if (v.value = null, t.value = "", !!s)
      try {
        const { data: _ } = await ae.get(`/api/v1/knowledge/${encodeURIComponent(s)}`);
        if (i !== f) return;
        if (!_?.success || typeof _.access_level != "number") {
          t.value = _?.error || "Could not read your access to this knowledge base";
          return;
        }
        v.value = _.access_level;
      } catch (_) {
        if (i !== f) return;
        t.value = _?.response?.data?.error || _?.message || "Could not read your access to this knowledge base", ye.handleError(_?.response?.status === 401 ? "auth-expired" : "other", _);
      }
  }
  ce(o, () => {
    g();
  }, { immediate: !0 });
  const b = O(() => v.value !== null && (v.value & dt) !== 0);
  return { accessLevel: v, canWrite: b, error: t };
}
const vt = { class: "kx-railhead" }, ft = { class: "kx-railhead-title" }, mt = { key: 0 }, pt = { class: "kx-railhead-acts" }, bt = /* @__PURE__ */ _e({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(o) {
    return (v, t) => (n(), l("div", vt, [
      a("span", ft, [
        L(c(o.title), 1),
        o.count !== void 0 ? (n(), l("b", mt, c(o.count), 1)) : p("", !0)
      ]),
      a("div", pt, [
        Me(v.$slots, "actions")
      ])
    ]));
  }
}), kt = ["aria-label"], ht = { class: "kx-modal-h" }, yt = { class: "kx-modal-h-ico" }, _t = { class: "kx-modal-h-text" }, gt = { class: "kx-modal-h-title" }, $t = {
  key: 0,
  class: "kx-modal-h-sub"
}, wt = { class: "kx-modal-body" }, xt = { class: "kx-modal-foot" }, Ct = /* @__PURE__ */ _e({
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
  setup(o, { emit: v }) {
    const t = o, f = v;
    function g(b) {
      b.key === "Escape" && !t.busy && f("cancel");
    }
    return ce(() => t.open, (b) => {
      b ? window.addEventListener("keydown", g) : window.removeEventListener("keydown", g);
    }), xe(() => window.removeEventListener("keydown", g)), (b, s) => (n(), J(qe, { name: "kx-modal" }, {
      default: ee(() => [
        o.open ? (n(), l("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: s[3] || (s[3] = We((i) => !o.busy && f("cancel"), ["self"]))
        }, [
          a("div", {
            class: se(["kx-modal", { danger: o.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": o.title
          }, [
            a("div", ht, [
              a("span", yt, [
                S(e(Y), {
                  icon: o.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              a("span", _t, [
                a("span", gt, c(o.title), 1),
                o.subtitle ? (n(), l("span", $t, c(o.subtitle), 1)) : p("", !0)
              ]),
              S(pe, {
                icon: "tabler:x",
                label: "Close",
                disabled: o.busy,
                onClick: s[0] || (s[0] = (i) => f("cancel"))
              }, null, 8, ["disabled"])
            ]),
            a("div", wt, [
              Me(b.$slots, "default")
            ]),
            a("div", xt, [
              S(ke, {
                variant: "ghost",
                disabled: o.busy,
                onClick: s[1] || (s[1] = (i) => f("cancel"))
              }, {
                default: ee(() => [
                  L(c(o.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              S(ke, {
                variant: o.danger ? "danger" : "primary",
                loading: o.busy,
                disabled: o.busy,
                onClick: s[2] || (s[2] = (i) => f("confirm"))
              }, {
                default: ee(() => [
                  L(c(o.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, kt)
        ])) : p("", !0)
      ]),
      _: 3
    }));
  }
}), It = {
  class: "de",
  "aria-label": "Document editor"
}, St = { class: "de-top" }, Et = { class: "de-top-meta" }, Tt = {
  key: 0,
  class: "dr-chip"
}, Dt = { class: "de-words" }, Nt = {
  key: 0,
  class: "de-conflict",
  role: "alert"
}, Lt = { class: "de-conflict-head" }, Rt = { class: "de-conflict-body" }, Vt = { class: "de-conflict-actions" }, Mt = {
  key: 1,
  class: "de-alert err",
  role: "alert"
}, Ot = {
  key: 2,
  class: "de-alert ok",
  role: "status"
}, Bt = {
  class: "de-toolbar",
  role: "toolbar",
  "aria-label": "Formatting"
}, Pt = { class: "de-toolbar-group" }, qt = {
  class: "de-mode-switch",
  role: "tablist",
  "aria-label": "Editor layout"
}, Wt = ["aria-selected"], Ut = ["aria-selected"], jt = ["aria-selected"], zt = {
  key: 1,
  class: "de-preview",
  "aria-label": "Document preview"
}, At = ["source"], Ft = { class: "de-foot" }, Kt = { class: "de-hint" }, Ht = { class: "de-foot-actions" }, Xt = /* @__PURE__ */ _e({
  __name: "DocEditor",
  props: {
    kbId: {},
    nodeId: {},
    initialTitle: {},
    initialContent: {},
    initialVersion: {},
    contentType: {}
  },
  emits: ["saved", "cancel"],
  setup(o, { emit: v }) {
    const t = o, f = v, g = r(t.initialTitle), b = r(t.initialContent), s = r(t.initialVersion), i = r("write"), _ = r(!1), C = r(""), V = r(""), W = r(null), H = r("idle"), P = r(null), Z = O(
      () => g.value !== t.initialTitle || b.value !== t.initialContent
    ), q = O(() => {
      const w = b.value.trim();
      return w ? w.split(/\s+/).length : 0;
    }), X = O(() => Ce(b.value));
    ce(() => t.nodeId, () => {
      g.value = t.initialTitle, b.value = t.initialContent, s.value = t.initialVersion, W.value = null, C.value = "", V.value = "";
    });
    async function re() {
      if (!(!t.kbId || !t.nodeId))
        try {
          const { data: w } = await ae.post(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}/live/join`, {});
          w?.success ? (H.value = "connected", typeof w.settled_version == "number" && w.settled_version > s.value && (s.value = w.settled_version)) : H.value = "offline";
        } catch {
          H.value = "offline";
        }
    }
    async function K() {
      if (!(H.value !== "connected" || !t.kbId || !t.nodeId))
        try {
          await ae.post(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}/live/leave`, {});
        } catch {
        }
    }
    function $(w) {
      const m = P.value, T = b.value, G = m ? m.selectionStart : T.length, U = m ? m.selectionEnd : T.length, R = T.slice(G, U);
      let x = "", D = 0;
      switch (w) {
        case "h1":
          x = `# ${R || "Heading"}`, D = x.length;
          break;
        case "h2":
          x = `## ${R || "Section"}`, D = x.length;
          break;
        case "bold":
          x = `**${R || "bold text"}**`, D = x.length - 2;
          break;
        case "italic":
          x = `*${R || "italic text"}*`, D = x.length - 1;
          break;
        case "code":
          x = `\`${R || "code"}\``, D = x.length - 1;
          break;
        case "link": {
          const N = R || "link text", Q = "https://example.com";
          x = He(Q) ? `[${N}](${Q})` : N, D = x.length - 1;
          break;
        }
        case "ul":
          x = R ? R.split(`
`).map((N) => `- ${N}`).join(`
`) : "- List item", D = x.length;
          break;
        case "ol":
          x = R ? R.split(`
`).map((N, Q) => `${Q + 1}. ${N}`).join(`
`) : "1. First item", D = x.length;
          break;
        case "check":
          x = R ? R.split(`
`).map((N) => `- [ ] ${N}`).join(`
`) : "- [ ] Action item", D = x.length;
          break;
        case "quote":
          x = R ? R.split(`
`).map((N) => `> ${N}`).join(`
`) : "> Quoted note", D = x.length;
          break;
        case "table":
          x = `| Column | Value |
| --- | --- |
| Item | Detail |`, D = x.length;
          break;
        case "codeblock":
          x = `\`\`\`
${R || "code"}
\`\`\``, D = x.length - 4;
          break;
        default:
          return;
      }
      b.value = T.slice(0, G) + x + T.slice(U), requestAnimationFrame(() => {
        if (!P.value) return;
        P.value.focus();
        const N = G + D;
        P.value.setSelectionRange(N, N);
      });
    }
    async function B(w) {
      if (_.value) return;
      const m = g.value.trim();
      if (!m) {
        C.value = "Document title is required.";
        return;
      }
      _.value = !0, C.value = "", V.value = "", W.value = null;
      const T = Ce(b.value), G = w !== void 0 ? w : s.value;
      try {
        const { data: U } = await ae.put(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}`, {
          title: m,
          content: T,
          expected_version: G
        });
        if (!U?.success || !U.document)
          throw new Error(U?.error || "Could not save document");
        const R = {
          id: U.document.id,
          title: U.document.title || m,
          content: U.document.content ?? T,
          version: Number(U.document.version ?? G + 1),
          content_type: U.document.content_type || t.contentType,
          updated_at: U.document.updated_at
        };
        s.value = R.version, b.value = R.content, g.value = R.title, V.value = `Saved v${R.version} — indexing changed sections…`, f("saved", R);
      } catch (U) {
        const R = U?.response?.status, x = U?.response?.data;
        if (R === 409) {
          W.value = {
            currentVersion: typeof x?.current_version == "number" ? x.current_version : void 0,
            message: x?.error || "This document was updated by another user or agent while you were editing."
          };
          return;
        }
        C.value = x?.error || U?.message || "Could not save document", R === 401 && ye.handleError("auth-expired", U);
      } finally {
        _.value = !1;
      }
    }
    async function y() {
      _.value = !0, C.value = "";
      try {
        const { data: w } = await ae.get(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}`);
        if (!w?.success || !w.document) throw new Error(w?.error || "Could not load latest version");
        g.value = w.document.title || g.value, b.value = String(w.document.content || ""), s.value = Number(w.document.version || 0), W.value = null, V.value = `Loaded latest v${s.value}.`;
      } catch (w) {
        C.value = w?.response?.data?.error || w?.message || "Could not load latest version";
      } finally {
        _.value = !1;
      }
    }
    async function le() {
      try {
        const { data: w } = await ae.get(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}`), m = Number(w?.document?.version ?? W.value?.currentVersion ?? s.value);
        await B(m);
      } catch (w) {
        C.value = w?.response?.data?.error || w?.message || "Could not resolve conflict";
      }
    }
    function de(w) {
      (w.metaKey || w.ctrlKey) && w.key.toLowerCase() === "s" && (w.preventDefault(), B());
    }
    const ve = [
      { id: "h1", icon: "tabler:h-1", label: "Heading 1" },
      { id: "h2", icon: "tabler:h-2", label: "Heading 2" },
      { id: "bold", icon: "tabler:bold", label: "Bold" },
      { id: "italic", icon: "tabler:italic", label: "Italic" },
      { id: "code", icon: "tabler:code", label: "Inline code" },
      { id: "link", icon: "tabler:link", label: "Link" },
      { id: "ul", icon: "tabler:list", label: "Bullet list" },
      { id: "ol", icon: "tabler:list-numbers", label: "Numbered list" },
      { id: "check", icon: "tabler:checkbox", label: "Checklist" },
      { id: "quote", icon: "tabler:blockquote", label: "Quote" },
      { id: "table", icon: "tabler:table", label: "Table" },
      { id: "codeblock", icon: "tabler:file-code", label: "Code block" }
    ];
    return Oe(() => {
      window.addEventListener("keydown", de), re();
    }), xe(() => {
      window.removeEventListener("keydown", de), K();
    }), (w, m) => (n(), l("section", It, [
      a("div", St, [
        Te(a("input", {
          "onUpdate:modelValue": m[0] || (m[0] = (T) => g.value = T),
          type: "text",
          class: "de-title",
          "aria-label": "Document title",
          placeholder: "Untitled document",
          maxlength: "240"
        }, null, 512), [
          [De, g.value]
        ]),
        a("div", Et, [
          a("span", {
            class: se(["de-pill", H.value])
          }, [
            m[7] || (m[7] = a("span", {
              class: "de-dot",
              "aria-hidden": "true"
            }, null, -1)),
            L(" " + c(H.value === "connected" ? "Live room" : "Versioned"), 1)
          ], 2),
          s.value > 0 ? (n(), l("span", Tt, "v" + c(s.value), 1)) : p("", !0),
          a("span", Dt, c(q.value.toLocaleString()) + " words", 1)
        ])
      ]),
      W.value ? (n(), l("div", Nt, [
        a("div", Lt, [
          S(e(Y), {
            icon: "tabler:git-merge",
            "aria-hidden": "true"
          }),
          m[8] || (m[8] = a("strong", null, "Version conflict detected", -1))
        ]),
        a("p", Rt, c(W.value.message), 1),
        a("div", Vt, [
          S(e(ke), {
            variant: "ghost",
            small: "",
            onClick: y
          }, {
            default: ee(() => [...m[9] || (m[9] = [
              L("Reload latest", -1)
            ])]),
            _: 1
          }),
          S(e(ke), {
            variant: "primary",
            small: "",
            disabled: _.value,
            onClick: le
          }, {
            default: ee(() => [...m[10] || (m[10] = [
              L("Save mine as new version", -1)
            ])]),
            _: 1
          }, 8, ["disabled"])
        ])
      ])) : p("", !0),
      C.value ? (n(), l("div", Mt, [
        S(e(Y), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        a("span", null, c(C.value), 1)
      ])) : p("", !0),
      V.value ? (n(), l("div", Ot, [
        S(e(Y), {
          icon: "tabler:circle-check",
          "aria-hidden": "true"
        }),
        a("span", null, c(V.value), 1)
      ])) : p("", !0),
      a("div", Bt, [
        a("div", Pt, [
          (n(), l(ne, null, me(ve, (T) => S(e(pe), {
            key: T.id,
            icon: T.icon,
            label: T.label,
            size: "sm",
            onClick: (G) => $(T.id)
          }, null, 8, ["icon", "label", "onClick"])), 64))
        ]),
        a("div", qt, [
          a("button", {
            type: "button",
            class: se(["de-mode-btn", { on: i.value === "write" }]),
            role: "tab",
            "aria-selected": i.value === "write",
            onClick: m[1] || (m[1] = (T) => i.value = "write")
          }, "Write", 10, Wt),
          a("button", {
            type: "button",
            class: se(["de-mode-btn", { on: i.value === "split" }]),
            role: "tab",
            "aria-selected": i.value === "split",
            onClick: m[2] || (m[2] = (T) => i.value = "split")
          }, "Split", 10, Ut),
          a("button", {
            type: "button",
            class: se(["de-mode-btn", { on: i.value === "preview" }]),
            role: "tab",
            "aria-selected": i.value === "preview",
            onClick: m[3] || (m[3] = (T) => i.value = "preview")
          }, "Preview", 10, jt)
        ])
      ]),
      a("div", {
        class: se(["de-surface", i.value])
      }, [
        i.value !== "preview" ? Te((n(), l("textarea", {
          key: 0,
          ref_key: "textareaRef",
          ref: P,
          "onUpdate:modelValue": m[4] || (m[4] = (T) => b.value = T),
          class: "de-input",
          "aria-label": "Document content",
          placeholder: "Write Markdown content…",
          spellcheck: "true"
        }, null, 512)), [
          [De, b.value]
        ]) : p("", !0),
        i.value !== "write" ? (n(), l("div", zt, [
          a("wc-resource-view", {
            class: "dr-rv",
            "content-type": "text/markdown",
            source: X.value
          }, null, 8, At)
        ])) : p("", !0)
      ], 2),
      a("footer", Ft, [
        a("span", Kt, [
          S(e(Y), {
            icon: "tabler:sparkles",
            "aria-hidden": "true"
          }),
          m[11] || (m[11] = L(" Only modified sections are re-embedded on save. ", -1))
        ]),
        a("div", Ht, [
          S(e(ke), {
            variant: "ghost",
            small: "",
            disabled: _.value,
            onClick: m[5] || (m[5] = (T) => f("cancel"))
          }, {
            default: ee(() => [...m[12] || (m[12] = [
              L("Cancel", -1)
            ])]),
            _: 1
          }, 8, ["disabled"]),
          S(e(ke), {
            variant: "primary",
            small: "",
            icon: _.value ? void 0 : "tabler:device-floppy",
            loading: _.value,
            disabled: _.value || !g.value.trim(),
            onClick: m[6] || (m[6] = (T) => B())
          }, {
            default: ee(() => [
              L(c(_.value ? "Saving…" : Z.value ? "Save changes" : "Save"), 1)
            ]),
            _: 1
          }, 8, ["icon", "loading", "disabled"])
        ])
      ])
    ]));
  }
}), Gt = { class: "dv" }, Qt = {
  key: 0,
  class: "dr-skel"
}, Jt = {
  key: 1,
  class: "dr-state err"
}, Yt = {
  key: 2,
  class: "dr-state"
}, Zt = {
  key: 3,
  class: "dv-grid"
}, en = {
  class: "dv-list",
  "aria-label": "Version history"
}, tn = ["onClick"], nn = { class: "dv-item-main" }, an = { class: "dv-item-top" }, ln = {
  key: 0,
  class: "dv-current"
}, on = ["title"], sn = { class: "dv-item-sub" }, rn = { class: "dv-item-meta" }, un = { key: 0 }, dn = {
  key: 1,
  class: "mono"
}, cn = { class: "dv-pane" }, vn = {
  key: 0,
  class: "dr-skel"
}, fn = { class: "dv-pane-head" }, mn = { class: "dv-pane-title" }, pn = {
  key: 0,
  class: "dv-pane-sub"
}, bn = { class: "dv-pane-actions" }, kn = {
  class: "de-mode-switch",
  role: "tablist",
  "aria-label": "Version view"
}, hn = ["aria-selected"], yn = ["aria-selected"], _n = {
  key: 0,
  class: "dv-snapshot"
}, gn = ["content-type", "source"], $n = {
  key: 1,
  class: "dv-diff",
  "aria-label": "Diff against current version"
}, wn = {
  class: "dv-diff-sig",
  "aria-hidden": "true"
}, xn = { class: "dv-diff-text" }, Cn = /* @__PURE__ */ _e({
  __name: "DocVersions",
  props: {
    kbId: {},
    nodeId: {},
    currentVersion: {},
    currentContent: {},
    canWrite: { type: Boolean }
  },
  emits: ["restored"],
  setup(o, { emit: v }) {
    const t = o, f = v, g = r(!1), b = r(!1), s = r(!1), i = r(""), _ = r([]), C = r(null), V = r(null), W = r("snapshot"), H = O(
      () => C.value !== null && C.value !== t.currentVersion
    ), P = O(() => V.value ? Xe(V.value.content, t.currentContent) : []), Z = O(
      () => V.value ? Ce(V.value.content) : ""
    );
    async function q() {
      if (!(!t.kbId || !t.nodeId)) {
        g.value = !0, i.value = "";
        try {
          const { data: $ } = await ae.get(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}/versions?limit=50`);
          if (!$?.success) throw new Error($?.error || "Could not load version history");
          _.value = Array.isArray($.versions) ? $.versions : [], _.value.length && C.value === null && await X(_.value[0].version);
        } catch ($) {
          i.value = $?.response?.data?.error || $?.message || "Could not load version history", $?.response?.status === 401 && ye.handleError("auth-expired", $);
        } finally {
          g.value = !1;
        }
      }
    }
    async function X($) {
      C.value = $, b.value = !0, i.value = "";
      try {
        const { data: B } = await ae.get(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}/versions?version=${$}`);
        if (!B?.success || !B.version) throw new Error(B?.error || `Could not load v${$}`);
        V.value = B.version;
      } catch (B) {
        i.value = B?.response?.data?.error || B?.message || `Could not load v${$}`;
      } finally {
        b.value = !1;
      }
    }
    async function re() {
      if (!(!t.canWrite || C.value === null || s.value)) {
        s.value = !0, i.value = "";
        try {
          const { data: $ } = await ae.post(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}/restore`, {
            version: C.value,
            expected_version: t.currentVersion
          });
          if (!$?.success || !$.document) throw new Error($?.error || "Could not restore version");
          f("restored", {
            id: $.document.id,
            title: $.document.title || "",
            content: $.document.content || "",
            version: Number($.document.version || t.currentVersion + 1)
          }), await q();
        } catch ($) {
          i.value = $?.response?.data?.error || $?.message || "Could not restore version";
        } finally {
          s.value = !1;
        }
      }
    }
    function K($) {
      return $ === "agent" ? "tabler:robot" : $ === "restore" ? "tabler:history" : "tabler:user";
    }
    return ce(() => [t.kbId, t.nodeId, t.currentVersion], () => {
      C.value = null, V.value = null, q();
    }, { immediate: !0 }), ($, B) => (n(), l("div", Gt, [
      g.value ? (n(), l("div", Qt, [
        (n(), l(ne, null, me(4, (y) => a("div", {
          key: y,
          class: "dr-skel-line"
        })), 64))
      ])) : i.value ? (n(), l("div", Jt, [
        S(e(Y), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        L(" " + c(i.value), 1)
      ])) : _.value.length ? (n(), l("div", Zt, [
        a("nav", en, [
          (n(!0), l(ne, null, me(_.value, (y) => (n(), l("button", {
            key: y.version,
            type: "button",
            class: se(["dv-item", { on: C.value === y.version }]),
            onClick: (le) => X(y.version)
          }, [
            S(e(Y), {
              icon: K(y.author_kind),
              class: "dv-item-ic",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            a("span", nn, [
              a("span", an, [
                a("strong", null, "v" + c(y.version), 1),
                y.version === o.currentVersion ? (n(), l("span", ln, "Current")) : p("", !0),
                y.created_at ? (n(), l("span", {
                  key: 1,
                  class: "dv-time",
                  title: e(Se)(y.created_at)
                }, c(e(Ee)(y.created_at)), 9, on)) : p("", !0)
              ]),
              a("span", sn, c(y.title || "Untitled"), 1),
              a("span", rn, [
                a("span", null, c(y.author_kind || "human"), 1),
                y.byte_size ? (n(), l("span", un, c(y.byte_size.toLocaleString()) + " B", 1)) : p("", !0),
                y.content_hash ? (n(), l("span", dn, c(y.content_hash.slice(0, 7)), 1)) : p("", !0)
              ])
            ])
          ], 10, tn))), 128))
        ]),
        a("div", cn, [
          b.value ? (n(), l("div", vn, [
            (n(), l(ne, null, me(4, (y) => a("div", {
              key: y,
              class: "dr-skel-line"
            })), 64))
          ])) : V.value ? (n(), l(ne, { key: 1 }, [
            a("header", fn, [
              a("div", null, [
                a("h3", mn, "v" + c(V.value.version) + " — " + c(V.value.title || "Untitled"), 1),
                V.value.created_at ? (n(), l("span", pn, c(e(Se)(V.value.created_at)), 1)) : p("", !0)
              ]),
              a("div", bn, [
                a("div", kn, [
                  a("button", {
                    type: "button",
                    class: se(["de-mode-btn", { on: W.value === "snapshot" }]),
                    role: "tab",
                    "aria-selected": W.value === "snapshot",
                    onClick: B[0] || (B[0] = (y) => W.value = "snapshot")
                  }, "Snapshot", 10, hn),
                  a("button", {
                    type: "button",
                    class: se(["de-mode-btn", { on: W.value === "diff" }]),
                    role: "tab",
                    "aria-selected": W.value === "diff",
                    onClick: B[1] || (B[1] = (y) => W.value = "diff")
                  }, "Diff vs current", 10, yn)
                ]),
                o.canWrite && H.value ? (n(), J(e(ke), {
                  key: 0,
                  variant: "primary",
                  small: "",
                  icon: s.value ? void 0 : "tabler:history",
                  loading: s.value,
                  disabled: s.value,
                  onClick: re
                }, {
                  default: ee(() => [
                    L(c(s.value ? "Restoring…" : `Restore v${V.value.version}`), 1)
                  ]),
                  _: 1
                }, 8, ["icon", "loading", "disabled"])) : p("", !0)
              ])
            ]),
            W.value === "snapshot" ? (n(), l("div", _n, [
              a("wc-resource-view", {
                class: "dr-rv",
                "content-type": V.value.content_type || "text/markdown",
                source: Z.value
              }, null, 8, gn)
            ])) : (n(), l("div", $n, [
              (n(!0), l(ne, null, me(P.value, (y, le) => (n(), l("div", {
                key: le,
                class: se(["dv-diff-line", y.kind])
              }, [
                a("span", wn, c(y.kind === "add" ? "+" : y.kind === "del" ? "−" : " "), 1),
                a("span", xn, c(y.text || " "), 1)
              ], 2))), 128))
            ]))
          ], 64)) : p("", !0)
        ])
      ])) : (n(), l("div", Yt, [
        S(e(Y), {
          icon: "tabler:history",
          "aria-hidden": "true"
        }),
        B[2] || (B[2] = L(" No saved versions yet. Edit and save this document to start version history. ", -1))
      ]))
    ]));
  }
}), In = { class: "dr" }, Sn = { class: "dr-head" }, En = { class: "dr-badge" }, Tn = { class: "dr-head-body" }, Dn = { class: "dr-head-top" }, Nn = { class: "dr-title" }, Ln = { class: "dr-head-actions" }, Rn = ["title"], Vn = { class: "dr-facts" }, Mn = {
  key: 0,
  class: "dr-fact"
}, On = {
  key: 1,
  class: "dr-fact"
}, Bn = ["title"], Pn = ["href"], qn = {
  key: 0,
  class: "dr-state err",
  role: "status"
}, Wn = { key: 0 }, Un = {
  key: 1,
  class: "dr-skel"
}, jn = {
  key: 2,
  class: "dr-state err"
}, zn = {
  key: 1,
  class: "dr-doc"
}, An = { class: "dr-doc-main" }, Fn = ["content-type", "source", "filename"], Kn = {
  key: 0,
  class: "dr-clamp-fade",
  "aria-hidden": "true"
}, Hn = ["aria-expanded"], Xn = {
  key: 3,
  class: "dr-state"
}, Gn = {
  key: 3,
  class: "dr-chunks"
}, Qn = {
  key: 0,
  class: "dr-state"
}, Jn = ["aria-expanded", "onClick"], Yn = { class: "dr-chunk-n" }, Zn = { class: "dr-chunk-label" }, ea = {
  key: 0,
  class: "dr-chunk-cx"
}, ta = 720, na = /* @__PURE__ */ _e({
  __name: "DocReader",
  props: {
    kbId: {},
    node: {},
    canWrite: { type: Boolean }
  },
  emits: ["updated"],
  setup(o, { emit: v }) {
    const t = o, f = v, g = r(!1), b = r(""), s = r(""), i = r(""), _ = r(""), C = r(0), V = r([]), W = r(0), H = r(""), P = r("read"), Z = r(!1), q = r(!1), X = r({});
    function re(E) {
      return String((E.metadata || {}).contextual_prefix || "");
    }
    const K = O(() => t.node.metadata || {}), $ = O(() => K.value.status === "failed"), B = O(() => typeof K.value.error == "string" ? K.value.error.trim() : ""), y = O(() => K.value.source_url), le = O(() => i.value || t.node.content_type || "text/markdown"), de = O(() => String(K.value.original_mime_type || K.value.source_mime || "")), ve = O(() => Ge(K.value) ? Qe(de.value || t.node.content_type || "") : !1), w = O(() => `/api/v1/kb10/${t.kbId}/nodes/${t.node.id}/source`), m = O(() => String(K.value.filename || K.value.original_filename || "")), T = O(() => s.value ? s.value : V.value.map((E) => E.content).filter(Boolean).join(`

`)), G = O(() => _.value || be(t.node)), U = O(() => Ce(T.value)), R = O(() => {
      const E = T.value.trim();
      return E ? E.split(/\s+/).length : 0;
    });
    function x() {
      ve.value && (q.value = !q.value);
    }
    const D = r(null), N = r(!1), Q = r(!1);
    function ie() {
      const E = D.value;
      if (!E) {
        Q.value = !1;
        return;
      }
      Q.value = E.scrollHeight - ta > 24;
    }
    let ue = null;
    function k() {
      ue?.disconnect();
      const E = D.value;
      E && (ue = new ResizeObserver(() => ie()), ue.observe(E), Ne(ie));
    }
    const I = O(() => Q.value && !N.value);
    let A = 0;
    async function F() {
      if (!t.kbId || !t.node?.id) return;
      const E = ++A;
      g.value = !0, b.value = "", s.value = "", i.value = "", _.value = be(t.node), C.value = Number((t.node.metadata || {}).version || 0), Z.value = !1, V.value = [], W.value = 0, H.value = "", P.value = "read", X.value = {}, N.value = !1, Q.value = !1;
      try {
        const [{ data: M }, { data: z }, { data: fe }] = await Promise.all([
          ae.get(`/api/v1/kb10/${t.kbId}/browse?node_id=${t.node.id}`),
          ae.get(`/api/v1/kb10/${t.kbId}/browse?parent_id=${t.node.id}&node_type=chunk&include_content=true&limit=200`),
          ae.get(`/api/v1/kb10/${t.kbId}/browse?parent_id=${t.node.id}&node_type=summary&include_content=true&limit=1`)
        ]);
        if (E !== A) return;
        if (M?.success && M.node) {
          s.value = String(M.node.content || ""), i.value = String(M.node.content_type || "");
          const h = M.node.metadata || {};
          (h.title || h.label) && (_.value = String(h.title || h.label)), typeof h.version == "number" && (C.value = h.version);
        }
        if (z?.success) {
          if (!Number.isInteger(z.total) || z.total < 0) throw new Error("Invalid chunk total");
          W.value = z.total;
          const h = z.nodes;
          if (V.value = h.filter((u) => u.node_type === "chunk").sort((u, d) => Number((u.metadata || {}).index ?? (u.metadata || {}).chunk_index ?? 0) - Number((d.metadata || {}).index ?? (d.metadata || {}).chunk_index ?? 0)), !fe?.success) throw new Error(fe?.error || "could not load summary");
          H.value = fe.nodes[0]?.content || "", s.value || (s.value = H.value || t.node.content || "");
        }
        !M?.success && !z?.success && (b.value = M?.error || z?.error || "could not load document");
      } catch (M) {
        if (E !== A) return;
        b.value = M?.response?.data?.error || M?.message || "could not load document", ye.handleError(M?.response?.status === 401 ? "auth-expired" : "other", M);
      } finally {
        E === A && (g.value = !1);
      }
    }
    const j = O(() => [
      { id: "read", label: "Read", icon: "tabler:book-2" },
      { id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: W.value || void 0 },
      { id: "history", label: "History", icon: "tabler:history", count: C.value > 0 ? C.value : void 0 }
    ]);
    function ge() {
      t.canWrite && (Z.value = !0, P.value = "read");
    }
    function oe(E) {
      s.value = E.content, _.value = E.title, C.value = E.version, E.content_type && (i.value = E.content_type), Z.value = !1, f("updated");
    }
    function Ie(E) {
      s.value = E.content, E.title && (_.value = E.title), C.value = E.version, P.value = "read", f("updated");
    }
    function $e(E) {
      X.value = { ...X.value, [E.id]: !X.value[E.id] };
    }
    return ce([T, P, g], () => {
      P.value === "read" && !g.value && Ne(k);
    }), ce(ve, (E) => {
      E || (q.value = !1);
    }), ce(() => t.node?.id, () => F(), { immediate: !0 }), xe(() => {
      ue?.disconnect();
    }), (E, M) => (n(), l("div", In, [
      a("header", Sn, [
        a("span", En, [
          S(e(Y), {
            icon: e(Pe)(o.node),
            "aria-hidden": "true"
          }, null, 8, ["icon"])
        ]),
        a("div", Tn, [
          a("div", Dn, [
            a("h2", Nn, c(G.value), 1),
            a("div", Ln, [
              C.value > 0 ? (n(), l("span", {
                key: 0,
                class: "dr-chip",
                title: `Version ${C.value}`
              }, "v" + c(C.value), 9, Rn)) : p("", !0),
              o.canWrite && !Z.value && !g.value ? (n(), J(e(ke), {
                key: 1,
                variant: "primary",
                small: "",
                icon: "tabler:pencil",
                class: "dr-edit-btn",
                onClick: ge
              }, {
                default: ee(() => [...M[4] || (M[4] = [
                  L(" Edit ", -1)
                ])]),
                _: 1
              })) : p("", !0),
              ve.value ? (n(), J(e(Je), {
                key: 2,
                class: se(["dr-orig-btn", { on: q.value }]),
                label: q.value ? "Hide original" : "View original",
                onOpen: x
              }, null, 8, ["class", "label"])) : p("", !0)
            ])
          ]),
          a("div", Vn, [
            W.value ? (n(), l("span", Mn, [
              S(e(Y), { icon: "tabler:layout-grid" }),
              L(c(W.value.toLocaleString()) + " chunks", 1)
            ])) : p("", !0),
            R.value ? (n(), l("span", On, [
              S(e(Y), { icon: "tabler:align-left" }),
              L(c(R.value.toLocaleString()) + " words", 1)
            ])) : p("", !0),
            o.node.created_at ? (n(), l("span", {
              key: 2,
              class: "dr-fact",
              title: e(Se)(o.node.created_at)
            }, [
              S(e(Y), { icon: "tabler:clock" }),
              L(c(e(Ee)(o.node.created_at)), 1)
            ], 8, Bn)) : p("", !0),
            y.value ? (n(), l("a", {
              key: 3,
              class: "dr-fact link",
              href: y.value,
              target: "_blank",
              rel: "noopener"
            }, [
              S(e(Y), { icon: "tabler:external-link" }),
              M[5] || (M[5] = L("Source", -1))
            ], 8, Pn)) : p("", !0)
          ])
        ])
      ]),
      $.value ? (n(), l("div", qn, [
        S(e(Y), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        a("span", null, [
          M[6] || (M[6] = L("Indexing failed", -1)),
          B.value ? (n(), l("span", Wn, ": " + c(B.value), 1)) : p("", !0)
        ])
      ])) : p("", !0),
      S(e(Be), {
        tabs: j.value,
        active: P.value,
        onSelect: M[0] || (M[0] = (z) => P.value = z)
      }, null, 8, ["tabs", "active"]),
      g.value ? (n(), l("div", Un, [
        (n(), l(ne, null, me(6, (z) => a("div", {
          key: z,
          class: "dr-skel-line"
        })), 64))
      ])) : b.value ? (n(), l("div", jn, [
        S(e(Y), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        L(" " + c(b.value), 1)
      ])) : (n(), l(ne, { key: 3 }, [
        Z.value && o.canWrite ? (n(), J(Xt, {
          key: 0,
          "kb-id": o.kbId,
          "node-id": o.node.id,
          "initial-title": G.value,
          "initial-content": T.value,
          "initial-version": C.value,
          "content-type": le.value,
          onSaved: oe,
          onCancel: M[1] || (M[1] = (z) => Z.value = !1)
        }, null, 8, ["kb-id", "node-id", "initial-title", "initial-content", "initial-version", "content-type"])) : P.value === "read" ? (n(), l("div", zn, [
          a("div", An, [
            H.value ? (n(), J(e(Ye), {
              key: 0,
              text: H.value
            }, null, 8, ["text"])) : p("", !0),
            T.value ? (n(), l("div", {
              key: 1,
              class: se(["dr-clamp", { clamped: I.value }])
            }, [
              a("div", {
                ref_key: "bodyRef",
                ref: D,
                class: "dr-clamp-inner"
              }, [
                a("wc-resource-view", {
                  class: "dr-rv",
                  "content-type": le.value,
                  source: U.value,
                  filename: m.value
                }, null, 8, Fn)
              ], 512),
              I.value ? (n(), l("div", Kn)) : p("", !0)
            ], 2)) : p("", !0),
            Q.value ? (n(), l("button", {
              key: 2,
              type: "button",
              class: "dr-more",
              "aria-expanded": N.value,
              onClick: M[2] || (M[2] = (z) => N.value = !N.value)
            }, [
              S(e(Y), {
                icon: N.value ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              L(" " + c(N.value ? "Show less" : "Show more"), 1)
            ], 8, Hn)) : p("", !0),
            !T.value && !$.value ? (n(), l("div", Xn, [
              S(e(Y), {
                icon: "tabler:file-off",
                "aria-hidden": "true"
              }),
              M[7] || (M[7] = L(" No readable content was indexed for this document.", -1))
            ])) : p("", !0)
          ])
        ])) : P.value === "history" ? (n(), J(Cn, {
          key: 2,
          "kb-id": o.kbId,
          "node-id": o.node.id,
          "current-version": C.value,
          "current-content": T.value,
          "can-write": !!o.canWrite,
          onRestored: Ie
        }, null, 8, ["kb-id", "node-id", "current-version", "current-content", "can-write"])) : (n(), l("div", Gn, [
          V.value.length ? p("", !0) : (n(), l("div", Qn, [
            S(e(Y), {
              icon: "tabler:layout-grid",
              "aria-hidden": "true"
            }),
            M[8] || (M[8] = L(" This document has no chunks.", -1))
          ])),
          (n(!0), l(ne, null, me(V.value, (z, fe) => (n(), l("div", {
            key: z.id,
            class: se(["dr-chunk", { open: X.value[z.id] }])
          }, [
            a("button", {
              type: "button",
              class: "dr-chunk-h",
              "aria-expanded": !!X.value[z.id],
              onClick: (h) => $e(z)
            }, [
              a("span", Yn, c(fe + 1), 1),
              a("span", Zn, "Chunk " + c(fe + 1), 1),
              S(e(Y), {
                class: "dr-chunk-chev",
                icon: X.value[z.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, Jn),
            re(z) ? (n(), l("p", ea, [
              S(e(Y), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              a("span", null, c(re(z)), 1)
            ])) : p("", !0),
            a("p", {
              class: se(["dr-chunk-body", { clamp: !X.value[z.id] }])
            }, c(z.content), 3)
          ], 2))), 128))
        ]))
      ], 64)),
      S(e(Ze), {
        contained: "",
        open: q.value && ve.value,
        title: m.value || "Original",
        "content-type": de.value || o.node.content_type || "",
        "source-url": w.value,
        filename: m.value,
        onClose: M[3] || (M[3] = (z) => q.value = !1)
      }, null, 8, ["open", "title", "content-type", "source-url", "filename"])
    ]));
  }
}), aa = { class: "kb-page kd" }, la = { class: "kd-filter" }, oa = ["aria-label"], sa = {
  key: 0,
  class: "kd-list-skel"
}, ia = ["disabled", "onClick"], ra = { class: "kd-row-ic" }, ua = { class: "kd-row-main" }, da = { class: "kd-row-title" }, ca = ["title"], va = { class: "kd-row-sub" }, fa = {
  key: 1,
  class: "kd-row-sub kd-row-coverage"
}, ma = {
  key: 2,
  class: "kd-row-sub kd-row-coverage"
}, pa = {
  key: 1,
  class: "kd-list-empty"
}, ba = {
  key: 0,
  class: "kd-pager"
}, ka = { class: "kd-pager-label" }, ha = { class: "kx-main-scroll kd-reader" }, ya = /* @__PURE__ */ _e({
  __name: "KbDocument",
  setup(o) {
    const v = je(), t = ze(), f = O(() => v.value.config?.kb_id || ""), g = O(() => v.value.config?.route || "");
    let b = "", s = !1;
    const i = r("documents"), _ = [
      { id: "documents", label: "Documents" },
      { id: "failures", label: "Indexing failures" }
    ], C = O(() => i.value === "documents" ? "Documents" : "Indexing failures"), {
      loading: V,
      notice: W,
      indexingNotice: H,
      indexingRetrying: P,
      documents: Z,
      deleting: q,
      scheduleRefresh: X,
      remove: re,
      findDoc: K,
      page: $,
      pageSize: B,
      total: y,
      hasPrev: le,
      hasNext: de,
      next: ve,
      prev: w
    } = ut(() => f.value, { includeIndexing: !0, scope: () => i.value }), { canWrite: m, error: T } = ct(() => f.value), G = r(""), U = O(() => {
      const h = G.value.trim().toLowerCase();
      return h ? Z.value.filter((u) => be(u).toLowerCase().includes(h)) : Z.value;
    }), R = O(() => y.value === 0 ? 0 : $.value * B.value + 1), x = O(() => Math.min(($.value + 1) * B.value, y.value)), D = r(""), N = r(null), Q = O(() => q.value[D.value] ? null : K(D.value) || (N.value?.id === D.value ? N.value : null));
    let ie = 0;
    const ue = r(!1), k = r(!1), I = r(null), A = O(() => !!I.value && !!q.value[I.value.id]), F = r(""), j = r({});
    async function ge(h) {
      const u = f.value, d = h.retry_source_event_id;
      if (!(!u || !d || j.value[d])) {
        j.value[d] = !0, F.value = "";
        try {
          const { data: te } = await ae.post(`/api/v1/knowledge/${encodeURIComponent(u)}/retry-source`, {
            node_id: h.id,
            failed_event_id: d
          });
          if (u !== f.value) return;
          if (!te?.success) throw new Error(te?.error || "Could not retry indexing");
          F.value = "Indexing retry requested.", X();
        } catch (te) {
          if (u !== f.value) return;
          F.value = te?.response?.data?.error || te?.message || "Could not retry indexing";
        } finally {
          u === f.value && delete j.value[d];
        }
      }
    }
    function oe(h) {
      if (q.value[h.id]) return;
      const u = D.value !== h.id;
      D.value = h.id, u && !s && (b = h.id, t("navigate", h.id));
    }
    function Ie(h) {
      const u = K(h);
      u && (oe(u), k.value = !1);
    }
    function $e(h) {
      return it(h);
    }
    function E(h) {
      h !== i.value && (ie++, k.value = !1, F.value = "", D.value = "", N.value = null, G.value = "", i.value = h === "failures" ? "failures" : "documents");
    }
    function M(h) {
      I.value = h;
    }
    async function z() {
      const h = I.value;
      if (!h) return;
      await re(h) && (D.value === h.id && (D.value = ""), N.value?.id === h.id && (N.value = null), b === h.id && (ie++, b = "", t("navigate", "")), I.value = null);
    }
    function fe(h) {
      h.key === "Escape" && k.value && (k.value = !1);
    }
    return Oe(() => {
      window.addEventListener("keydown", fe), Ue("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), xe(() => {
      ie++, window.removeEventListener("keydown", fe);
    }), ce(Z, (h) => {
      if (N.value && K(N.value.id) && (N.value = null), Q.value) return;
      const u = h.filter((he) => !q.value[he.id]), te = u.find((he) => he.id === b) || u[0];
      if (te) {
        s = !0;
        try {
          oe(te);
        } finally {
          s = !1;
        }
      } else K(D.value) || (D.value = "");
    }), ce(f, () => {
      D.value = "", F.value = "", j.value = {};
    }), ce([f, g], async ([h, u]) => {
      b = u;
      const d = ++ie;
      if (N.value?.id !== u && (N.value = null), !h || !u || u === D.value) return;
      let te = K(u);
      if (!te)
        try {
          const { data: he } = await ae.get(`/api/v1/kb10/${h}/browse?node_id=${encodeURIComponent(u)}`);
          if (d !== ie || he?.node?.node_type !== "document" || he.node.parent_id) return;
          te = he.node;
        } catch {
          return;
        }
      E(te.metadata?.status === "failed" ? "failures" : "documents"), N.value = K(te.id) ? null : te, s = !0;
      try {
        oe(te);
      } finally {
        s = !1;
      }
    }, { immediate: !0 }), (h, u) => (n(), l("div", aa, [
      e(T) ? (n(), J(e(we), {
        key: 0,
        class: "kd-notice"
      }, {
        default: ee(() => [
          L(c(e(T)), 1)
        ]),
        _: 1
      })) : p("", !0),
      e(W) ? (n(), J(e(we), {
        key: 1,
        class: "kd-notice"
      }, {
        default: ee(() => [
          L(c(e(W)), 1)
        ]),
        _: 1
      })) : p("", !0),
      e(H) ? (n(), J(e(we), {
        key: 2,
        class: "kd-notice",
        role: "status"
      }, {
        default: ee(() => [
          L(c(e(H)), 1)
        ]),
        _: 1
      })) : p("", !0),
      e(H) && e(P) ? (n(), J(e(we), {
        key: 3,
        class: "kd-notice",
        role: "status"
      }, {
        default: ee(() => [...u[9] || (u[9] = [
          L("Work is delayed and will retry automatically.", -1)
        ])]),
        _: 1
      })) : p("", !0),
      F.value ? (n(), J(e(we), {
        key: 4,
        class: "kd-notice",
        role: "status"
      }, {
        default: ee(() => [
          L(c(F.value), 1)
        ]),
        _: 1
      })) : p("", !0),
      S(e(et), null, {
        rail: ee(() => [
          S(e(bt), {
            title: C.value,
            count: e(y)
          }, {
            actions: ee(() => [
              i.value === "documents" ? (n(), J(e(pe), {
                key: 0,
                icon: "tabler:search",
                label: "Search",
                active: k.value,
                onClick: u[0] || (u[0] = (d) => k.value = !k.value)
              }, null, 8, ["active"])) : p("", !0),
              e(m) ? (n(), J(e(pe), {
                key: 1,
                icon: "tabler:plus",
                label: "Add document",
                active: ue.value,
                onClick: u[1] || (u[1] = (d) => ue.value = !0)
              }, null, 8, ["active"])) : p("", !0)
            ]),
            _: 1
          }, 8, ["title", "count"]),
          S(e(Be), {
            tabs: _,
            active: i.value,
            onSelect: E
          }, null, 8, ["active"]),
          a("div", la, [
            S(e(at), {
              modelValue: G.value,
              "onUpdate:modelValue": u[2] || (u[2] = (d) => G.value = d),
              placeholder: i.value === "failures" ? "Filter indexing failures…" : "Filter documents…"
            }, null, 8, ["modelValue", "placeholder"])
          ]),
          a("nav", {
            class: "kd-list",
            "aria-label": C.value
          }, [
            e(V) && !e(Z).length ? (n(), l("div", sa, [
              (n(), l(ne, null, me(6, (d) => a("div", {
                key: d,
                class: "kd-skel-row"
              })), 64))
            ])) : p("", !0),
            (n(!0), l(ne, null, me(U.value, (d) => (n(), l("div", {
              key: d.id,
              class: se(["kd-row", { on: D.value === d.id }])
            }, [
              a("button", {
                class: "kd-row-select",
                type: "button",
                disabled: !!e(q)[d.id],
                onClick: (te) => oe(d)
              }, [
                a("span", ra, [
                  S(e(Y), {
                    icon: e(Pe)(d),
                    "aria-hidden": "true"
                  }, null, 8, ["icon"])
                ]),
                a("span", ua, [
                  a("span", da, c(e(be)(d)), 1),
                  typeof d.metadata?.relative_path == "string" && d.metadata.relative_path ? (n(), l("span", {
                    key: 0,
                    class: "kd-row-sub",
                    title: d.metadata.relative_path
                  }, c(d.metadata.relative_path), 9, ca)) : p("", !0),
                  a("span", va, [
                    L(c(e(st)(d)), 1),
                    d.created_at ? (n(), l(ne, { key: 0 }, [
                      L(" · " + c(e(Ee)(d.created_at)), 1)
                    ], 64)) : p("", !0)
                  ]),
                  $e(d) ? (n(), l("span", fa, c($e(d).prefixed) + "/" + c($e(d).total) + " contextual ", 1)) : (n(), l("span", ma, "Context unknown"))
                ])
              ], 8, ia),
              d.retry_source_event_id ? (n(), J(e(pe), {
                key: 0,
                icon: "tabler:refresh",
                label: `Retry indexing ${e(be)(d)}`,
                size: "sm",
                spin: !!j.value[d.retry_source_event_id],
                disabled: !!j.value[d.retry_source_event_id] || !!e(q)[d.id],
                onClick: (te) => ge(d)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : p("", !0),
              e(m) ? (n(), J(e(pe), {
                key: 1,
                class: "kd-row-del",
                icon: "tabler:trash",
                label: `Delete ${e(be)(d)}`,
                variant: "danger",
                size: "sm",
                spin: !!e(q)[d.id],
                disabled: !!e(q)[d.id],
                onClick: (te) => M(d)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : p("", !0)
            ], 2))), 128)),
            !e(V) && !e(W) && !U.value.length ? (n(), l("div", pa, [
              i.value === "failures" ? (n(), l(ne, { key: 0 }, [
                L(c(e(Z).length ? "No indexing failures match." : "No indexing failures."), 1)
              ], 64)) : e(Z).length ? (n(), l(ne, { key: 1 }, [
                L("No documents match.")
              ], 64)) : e(H) ? (n(), l(ne, { key: 2 }, [
                L("Documents appear here after indexing.")
              ], 64)) : (n(), l(ne, { key: 3 }, [
                L("No documents yet.")
              ], 64))
            ])) : p("", !0)
          ], 8, oa),
          e(y) > e(B) ? (n(), l("div", ba, [
            S(e(pe), {
              icon: "tabler:chevron-left",
              label: "Previous page",
              size: "sm",
              disabled: !e(le),
              onClick: e(w)
            }, null, 8, ["disabled", "onClick"]),
            a("span", ka, c(R.value) + "–" + c(x.value) + " of " + c(e(y)), 1),
            S(e(pe), {
              icon: "tabler:chevron-right",
              label: "Next page",
              size: "sm",
              disabled: !e(de),
              onClick: e(ve)
            }, null, 8, ["disabled", "onClick"])
          ])) : p("", !0)
        ]),
        default: ee(() => [
          a("div", ha, [
            k.value ? (n(), J(e(tt), {
              key: 0,
              "kb-id": f.value,
              layout: "panel",
              ask: "",
              onOpen: u[3] || (u[3] = (d) => d.parent_id && Ie(d.parent_id)),
              onClose: u[4] || (u[4] = (d) => k.value = !1)
            }, null, 8, ["kb-id"])) : Q.value ? (n(), J(na, {
              key: 1,
              "kb-id": f.value,
              node: Q.value,
              "can-write": e(m),
              onUpdated: u[5] || (u[5] = (d) => e(X)())
            }, null, 8, ["kb-id", "node", "can-write"])) : (n(), J(nt, {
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
      e(m) ? (n(), J(e(lt), {
        key: 5,
        open: ue.value,
        title: "Add to library",
        icon: "tabler:plus",
        onClose: u[7] || (u[7] = (d) => ue.value = !1)
      }, {
        default: ee(() => [
          S(ot, {
            "kb-id": f.value,
            noun: "document",
            onChanged: u[6] || (u[6] = (d) => {
              d && (ue.value = !1), e(X)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"])) : p("", !0),
      e(m) ? (n(), J(e(Ct), {
        key: 6,
        open: !!I.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: I.value ? e(be)(I.value) : "",
        "confirm-label": "Delete",
        busy: A.value,
        onCancel: u[8] || (u[8] = (d) => I.value = null),
        onConfirm: z
      }, {
        default: ee(() => [
          u[10] || (u[10] = L(" Remove ", -1)),
          a("strong", null, c(I.value ? e(be)(I.value) : ""), 1),
          u[11] || (u[11] = L(" from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : p("", !0)
    ]));
  }
}), Ia = {
  rootComponent: ya
};
export {
  Ia as mountConfig
};
