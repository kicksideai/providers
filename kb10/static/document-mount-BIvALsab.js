import { ref as c, computed as D, onBeforeUnmount as Xe, watch as qe, defineComponent as Ye, openBlock as o, createElementBlock as _, normalizeClass as De, createBlock as b, unref as l, createCommentVNode as f, createElementVNode as r, toDisplayString as m, defineAsyncComponent as ot, onMounted as rt, withCtx as k, createTextVNode as T, createVNode as d, withKeys as st, withModifiers as Re, Fragment as _e, renderList as he, withDirectives as ut, vModelText as it } from "vue";
import { Icon as de } from "@iconify/vue";
import { api as H, host as Ke, loadByTagName as dt } from "@wippy-fe/proxy";
import { u as ct, a as vt } from "./wc-runtime-CuuaQDIp.js";
import { s as ft, E as We, i as je, f as mt, c as pt, u as bt, n as be, _ as ie, a as yt, b as gt, d as z, e as kt, g as _t, h as Ue, r as ht, j as wt, k as Ct, l as $t, m as Fe, o as xt, p as Tt } from "./AddPanel.vue_vue_type_script_setup_true_lang-DtK0vF8l.js";
import { _ as Be } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const Et = 400;
function Rt(E, U = {}) {
  const K = c(!1), R = c(""), u = c(""), ye = c(!1), N = c([]), ge = c({ templates: 0, trash: 0 }), $ = c(0), i = c(50), y = c(0), M = D(() => Math.max(1, Math.ceil(y.value / i.value))), W = D(() => $.value > 0), j = D(() => $.value < M.value - 1), I = c({}), J = 2e4, g = /* @__PURE__ */ new Map(), x = /* @__PURE__ */ new Map();
  function X(n) {
    const p = { ...I.value };
    delete p[n], I.value = p;
    const v = g.get(n);
    v && (clearTimeout(v), g.delete(n)), x.delete(n);
  }
  const Z = N;
  function ee(n) {
    return Z.value.find((p) => p.id === n);
  }
  let Y = 0, te = !1;
  async function O() {
    const n = E();
    if (!n || te) return;
    const p = ++Y;
    K.value = !0, R.value = "";
    try {
      const v = $.value * i.value, C = U.includeIndexing ? "&include_indexing=true" : "", h = U.scope?.(), $e = U.folderId?.() || "", xe = h === "documents" && $e ? `&folder_id=${encodeURIComponent($e)}` : "", fe = h ? `scope=${h}${xe}` : "node_type=document", { data: w } = await H.get(`/api/v1/kb10/${encodeURIComponent(n)}/browse?${fe}&limit=${i.value}&offset=${v}${C}`);
      if (p !== Y || E() !== n) return;
      if (!w?.success) {
        R.value = w?.error && je(w.error) ? We : w?.error || "Could not load contents";
        return;
      }
      return N.value = w.nodes || [], y.value = Number(w.total) || 0, w.scope_counts && typeof w.scope_counts == "object" && (ge.value = {
        templates: Number(w.scope_counts.templates) || 0,
        trash: Number(w.scope_counts.trash) || 0
      }), u.value = mt(w.pending_source), ye.value = w.pending_source?.retrying === !0, !0;
    } catch (v) {
      if (p !== Y) return;
      const C = v?.response?.data?.error || v?.message || "could not load contents";
      R.value = je(C) ? We : C, Ke.handleError(v?.response?.status === 401 ? "auth-expired" : "other", v);
    } finally {
      p === Y && (K.value = !1);
    }
  }
  function we(n) {
    const p = Math.max(0, Math.min(n, M.value - 1));
    p !== $.value && ($.value = p, oe(), O());
  }
  function Ce() {
    j.value && we($.value + 1);
  }
  function le() {
    W.value && we($.value - 1);
  }
  async function ke(n) {
    const p = E();
    if (!p || I.value[n.id]) return !1;
    const v = pt(n);
    x.set(n.id, { kbId: p, scope: U.scope?.() }), I.value = { ...I.value, [n.id]: !0 };
    let C = !1;
    try {
      const { data: h } = await H.delete(`/api/v1/knowledge/${encodeURIComponent(p)}/content`, { data: v });
      h?.success ? (C = !0, R.value = "Delete queued. The row clears once indexing catches up.") : R.value = h?.error || "could not queue delete";
    } catch (h) {
      R.value = h?.response?.data?.error || h?.message || "could not queue delete", Ke.handleError(h?.response?.status === 401 ? "auth-expired" : "other", h);
    } finally {
      if (!C)
        X(n.id);
      else {
        const h = n.id;
        g.set(h, setTimeout(() => {
          I.value[h] && (X(h), R.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, J));
      }
    }
    return C;
  }
  function A() {
    const n = Object.keys(I.value);
    if (n.length === 0) return;
    const p = new Set(N.value.map((C) => C.id)), v = n.filter((C) => {
      const h = x.get(C);
      return h?.kbId === E() && h.scope === U.scope?.() && !p.has(C);
    });
    if (v.length) {
      for (const C of v) X(C);
      Object.keys(I.value).length || (R.value = ""), U.onChanged?.();
    }
  }
  let ae, ne = !1, ce = !1;
  function oe() {
    ae !== void 0 && clearTimeout(ae), ae = void 0, ce = !1;
  }
  function G() {
    if (!(!E() || te)) {
      if (ne) {
        ce = !0;
        return;
      }
      ae === void 0 && (ae = setTimeout(async () => {
        ae = void 0, ne = !0;
        try {
          await O() && A();
        } finally {
          ne = !1;
          const n = ce;
          ce = !1, n && G();
        }
      }, Et));
    }
  }
  function Me() {
    te = !0, oe(), Y++, K.value = !1, g.forEach((n) => clearTimeout(n)), g.clear(), x.clear(), I.value = {};
  }
  let re = null, ve = 0;
  function Se(n) {
    const p = ++ve;
    if (te = !1, re && (re(), re = null), !n) return;
    const v = ft(
      n,
      () => {
        p === ve && G();
      },
      () => {
        p === ve && Me();
      }
    );
    if (p !== ve) {
      v && v();
      return;
    }
    re = v;
  }
  return Xe(() => {
    ve++, oe(), Y++, re && re(), g.forEach((n) => clearTimeout(n)), g.clear();
  }), qe([E, () => U.scope?.(), () => U.folderId?.()], ([n], [p]) => {
    oe(), $.value = 0, y.value = 0, N.value = [], u.value = "", ye.value = !1, n !== p && Se(n), O();
  }, { immediate: !0 }), {
    loading: K,
    notice: R,
    indexingNotice: u,
    indexingRetrying: ye,
    nodes: N,
    documents: Z,
    deleting: I,
    scopeCounts: ge,
    load: O,
    reload: O,
    remove: ke,
    findDoc: ee,
    page: $,
    pageSize: i,
    total: y,
    pageCount: M,
    hasPrev: W,
    hasNext: j,
    next: Ce,
    prev: le,
    goToPage: we,
    scheduleRefresh: G
  };
}
const Nt = ["aria-current"], It = { class: "kx-cut" }, Dt = {
  key: 1,
  class: "kx-rail-count"
}, V = /* @__PURE__ */ Ye({
  __name: "RailItem",
  props: {
    label: {},
    icon: {},
    active: { type: Boolean },
    count: {}
  },
  emits: ["select"],
  setup(E, { emit: U }) {
    const K = U;
    return (R, u) => (o(), _("button", {
      type: "button",
      class: De(["kx-rail-item", { on: E.active }]),
      "aria-current": E.active ? "page" : void 0,
      onClick: u[0] || (u[0] = (ye) => K("select"))
    }, [
      E.icon ? (o(), b(l(de), {
        key: 0,
        icon: E.icon,
        "aria-hidden": "true"
      }, null, 8, ["icon"])) : f("", !0),
      r("span", It, m(E.label), 1),
      typeof E.count == "number" && E.count > 0 ? (o(), _("span", Dt, m(E.count), 1)) : f("", !0)
    ], 10, Nt));
  }
}), Mt = { class: "kb-page kd" }, St = { class: "kx-rail-body" }, Ut = {
  class: "kx-rail-nav",
  "aria-label": "Library folders"
}, Ft = {
  key: 0,
  class: "kx-main-scroll kd-main"
}, Bt = {
  key: 1,
  class: "doc-shell"
}, qt = { class: "doc-bar" }, Ot = { class: "doc-bar-title kx-cut" }, At = { class: "doc-prose" }, Pt = {
  class: "doc-alert err",
  role: "status"
}, Lt = {
  key: 3,
  class: "doc-shell"
}, zt = { class: "doc-bar" }, Vt = { class: "doc-bar-title doc-wide" }, Kt = { class: "doc-wide doc-bar-search" }, Wt = { class: "doc-phone" }, jt = {
  key: 0,
  class: "doc-wide"
}, Xt = ["aria-label"], Yt = {
  key: 0,
  class: "kd-list-skel"
}, Gt = ["onClick"], Qt = { class: "doc-row-name" }, Ht = { class: "kx-cut" }, Jt = { class: "doc-wide doc-quiet kx-cut" }, Zt = ["onClick"], el = ["onClick"], tl = { class: "doc-row-name" }, ll = { class: "kx-cut" }, al = ["title"], nl = { class: "doc-wide doc-quiet kx-cut doc-row-by" }, ol = { class: "doc-right doc-quiet" }, rl = ["onClick"], sl = {
  key: 0,
  class: "kd-pager"
}, ul = { class: "kd-pager-label" }, il = {
  class: "kx-rail-nav",
  "aria-label": "Folders"
}, dl = {
  key: 0,
  class: "doc-move-list"
}, cl = ["onClick"], vl = { class: "kx-cut" }, fl = /* @__PURE__ */ Ye({
  __name: "KbDocument",
  setup(E) {
    const U = ot(() => import("./TiptapDocWorkspace-GLAGKMP0.js")), K = ct(), R = vt(), u = D(() => K.value.config?.kb_id || ""), ye = D(() => K.value.config?.route || "");
    let N = "", ge = !1, $ = 0;
    const i = c("documents"), y = c(""), M = c([]), W = c(!1), j = c(""), I = c(!1), J = c(""), g = c(""), x = c(""), X = c(!1), Z = c(!1);
    function ee(a, e) {
      const t = a;
      return t?.response?.data?.error || t?.message || e;
    }
    const {
      loading: Y,
      notice: te,
      indexingNotice: O,
      indexingRetrying: we,
      documents: Ce,
      deleting: le,
      scopeCounts: ke,
      scheduleRefresh: A,
      remove: ae,
      findDoc: ne,
      page: ce,
      pageSize: oe,
      total: G,
      hasPrev: Me,
      hasNext: re,
      next: ve,
      prev: Se
    } = Rt(() => u.value, {
      includeIndexing: !0,
      scope: () => i.value,
      folderId: () => y.value
    }), { canWrite: n, error: p } = bt(() => u.value);
    async function v() {
      const a = u.value;
      if (!a) {
        M.value = [], J.value = "";
        return;
      }
      J.value = "";
      try {
        const { data: e } = await H.get(`/api/v1/kb10/${encodeURIComponent(a)}/folders`);
        if (a !== u.value) return;
        if (!e?.success || !Array.isArray(e.folders))
          throw new Error(e?.error || "Could not load folders");
        M.value = e.folders;
      } catch (e) {
        if (a !== u.value) return;
        J.value = ee(e, "Could not load folders");
      }
    }
    async function C() {
      const a = u.value, e = j.value.trim();
      if (!(!a || !e || I.value)) {
        I.value = !0, g.value = "";
        try {
          const { data: t } = await H.post(`/api/v1/kb10/${encodeURIComponent(a)}/folders`, {
            name: e,
            parent_id: y.value || void 0
          });
          if (a !== u.value) return;
          if (!t?.success || !t.folder)
            throw new Error(t?.error || "Could not create folder");
          j.value = "", W.value = !1, await v();
        } catch (t) {
          if (a !== u.value) return;
          g.value = ee(t, "Could not create folder");
        } finally {
          I.value = !1;
        }
      }
    }
    async function h(a) {
      const e = u.value;
      if (e) {
        g.value = "";
        try {
          const { data: t } = await H.delete(`/api/v1/kb10/${encodeURIComponent(e)}/folders/${encodeURIComponent(a.id)}`);
          if (e !== u.value) return;
          if (!t?.success)
            throw new Error(t?.error || "Could not delete folder");
          y.value === a.id && (y.value = ""), await v(), A();
        } catch (t) {
          if (e !== u.value) return;
          g.value = ee(t, "Could not delete folder");
        }
      }
    }
    const $e = D(() => M.value.find((a) => a.id === y.value) || null), xe = D(() => i.value !== "documents" ? [] : M.value.filter((a) => (a.parent_id || "") === y.value)), fe = D(() => i.value === "templates" ? "Templates" : i.value === "trash" ? "Trash" : i.value === "failures" ? "Indexing failures" : $e.value ? $e.value.name : "All documents"), w = c(""), Oe = D(() => {
      const a = w.value.trim().toLowerCase();
      return a ? Ce.value.filter((e) => be(e).toLowerCase().includes(a)) : Ce.value;
    }), Ge = D(() => G.value === 0 ? 0 : ce.value * oe.value + 1), Qe = D(() => Math.min((ce.value + 1) * oe.value, G.value)), S = c(""), F = c(null), P = D(() => !S.value || le.value[S.value] ? null : ne(S.value) || (F.value?.id === S.value ? F.value : null)), Ne = c(!1), L = c(!1), B = c(null), He = D(() => !!B.value && !!le.value[B.value.id]), se = c(""), me = c({}), Q = c(null), q = c({
      open: !1,
      x: 0,
      y: 0,
      node: null,
      folder: null
    }), Je = D(() => {
      if (q.value.folder) {
        const t = [{ id: "open-folder", label: "Open folder", icon: "tabler:folder-open" }];
        return n.value && t.push({ id: "delete-folder", label: "Delete folder", icon: "tabler:trash", danger: !0 }), t;
      }
      const a = q.value.node;
      if (!a) return [];
      const e = [{ id: "open", label: "Open", icon: "tabler:arrow-right" }];
      return n.value && (e.push({ id: "sep1", divider: !0 }), M.value.length > 0 && !a.trashed_at && e.push({ id: "move", label: "Move to folder…", icon: "tabler:folder-symlink" }), a.trashed_at || e.push({
        id: "template",
        label: a.is_template ? "Remove from templates" : "Save as template",
        icon: "tabler:template"
      }), e.push({ id: "sep2", divider: !0 }), a.trashed_at ? (e.push({ id: "restore-trash", label: "Restore from Trash", icon: "tabler:restore" }), e.push({ id: "delete", label: "Delete permanently", icon: "tabler:trash", danger: !0 })) : (e.push({ id: "trash", label: "Move to Trash", icon: "tabler:trash", danger: !0 }), e.push({ id: "delete", label: "Delete permanently", icon: "tabler:trash-x", danger: !0 }))), e;
    });
    function Ze(a, e) {
      const s = a?.currentTarget?.getBoundingClientRect();
      q.value = { open: !0, x: s ? s.right : a?.clientX ?? 240, y: s ? s.bottom + 4 : a?.clientY ?? 140, node: e, folder: null };
    }
    function et(a, e) {
      const s = a?.currentTarget?.getBoundingClientRect();
      q.value = { open: !0, x: s ? s.right : a?.clientX ?? 240, y: s ? s.bottom + 4 : a?.clientY ?? 140, node: null, folder: e };
    }
    async function Te(a, e) {
      const t = u.value;
      if (t) {
        g.value = "";
        try {
          const { data: s } = await H.patch(
            `/api/v1/kb10/${encodeURIComponent(t)}/documents/${encodeURIComponent(a.id)}/org`,
            e
          );
          if (t !== u.value) return;
          if (!s?.success)
            throw new Error(s?.error || "Could not update document");
          Q.value = null, await v(), A();
        } catch (s) {
          if (t !== u.value) return;
          g.value = ee(s, "Could not update document");
        }
      }
    }
    async function tt(a) {
      if (q.value.folder) {
        const t = q.value.folder;
        a === "open-folder" ? Ie(t.id) : a === "delete-folder" && await h(t);
        return;
      }
      const e = q.value.node;
      e && (a === "open" ? Ee(e) : a === "move" ? Q.value = e : a === "template" ? await Te(e, { is_template: !e.is_template }) : a === "trash" ? await Te(e, { trash: !0 }) : a === "restore-trash" ? await Te(e, { restore: !0 }) : a === "delete" && Le(e));
    }
    async function lt(a) {
      const e = u.value;
      if (!(!e || !n.value || Z.value)) {
        Z.value = !0, g.value = "";
        try {
          const { data: t } = await H.post(`/api/v1/kb10/${encodeURIComponent(e)}/documents`, {
            title: "Untitled document",
            content: `# Untitled document

`,
            folder_id: i.value === "documents" && y.value ? y.value : void 0,
            is_template: i.value === "templates",
            template_id: a
          });
          if (e !== u.value) return;
          if (!t?.success || !t.document)
            throw new Error(t?.error || "Could not create document");
          const s = {
            id: t.document.id,
            node_type: "document",
            content_type: t.document.content_type || "text/markdown",
            content: t.document.content || "",
            metadata: t.document.metadata || { title: t.document.title },
            folder_id: t.document.folder_id || null,
            is_template: !!t.document.is_template
          };
          F.value = s, Ee(s), await v(), A();
        } catch (t) {
          if (e !== u.value) return;
          g.value = ee(t, "Could not create document");
        } finally {
          Z.value = !1;
        }
      }
    }
    async function Ae(a) {
      const e = u.value, t = a.retry_source_event_id;
      if (!(!e || !t || me.value[t])) {
        me.value[t] = !0, se.value = "";
        try {
          const { data: s } = await H.post(`/api/v1/knowledge/${encodeURIComponent(e)}/retry-source`, {
            node_id: a.id,
            failed_event_id: t
          });
          if (e !== u.value) return;
          if (!s?.success) throw new Error(s?.error || "Could not retry indexing");
          se.value = "Indexing retry requested.", A();
        } catch (s) {
          if (e !== u.value) return;
          se.value = s?.response?.data?.error || s?.message || "Could not retry indexing";
        } finally {
          e === u.value && delete me.value[t];
        }
      }
    }
    function Ee(a) {
      if (le.value[a.id]) return;
      L.value = !1, x.value = "";
      const e = S.value !== a.id;
      S.value = a.id, e && !ge && (N = a.id, R("navigate", a.id));
    }
    function Pe() {
      S.value = "", F.value = null, x.value = "", N && (N = "", R("navigate", "")), v(), A();
    }
    function at(a) {
      const e = ne(a);
      e && (Ee(e), L.value = !1);
    }
    function ue(a) {
      $++, L.value = !1, se.value = "", g.value = "", x.value = "", S.value = "", F.value = null, X.value = !1, w.value = "", y.value = "", i.value = a, N && (N = "", R("navigate", ""));
    }
    function Ie(a) {
      $++, L.value = !1, se.value = "", g.value = "", x.value = "", S.value = "", F.value = null, X.value = !1, w.value = "", i.value = "documents", y.value = a, N && (N = "", R("navigate", ""));
    }
    function Le(a) {
      B.value = a;
    }
    async function nt() {
      const a = B.value;
      if (!a) return;
      await ae(a) && (S.value === a.id && (S.value = ""), F.value?.id === a.id && (F.value = null), N === a.id && ($++, N = "", R("navigate", "")), B.value = null, await v());
    }
    function ze(a) {
      return a.last_editor_kind === "agent" ? { name: a.last_editor_name || "Agent", isAgent: !0 } : a.last_editor_name ? { name: a.last_editor_name, isAgent: !1 } : a.metadata?.source === "editor" ? { name: "Edited", isAgent: !1 } : { name: "Imported", isAgent: !1 };
    }
    function Ve(a) {
      a.key === "Escape" && L.value && (L.value = !1);
    }
    return rt(() => {
      window.addEventListener("keydown", Ve), dt("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), Xe(() => {
      $++, window.removeEventListener("keydown", Ve);
    }), qe(u, () => {
      S.value = "", F.value = null, y.value = "", se.value = "", J.value = "", g.value = "", x.value = "", me.value = {}, v();
    }, { immediate: !0 }), qe([u, ye], async ([a, e]) => {
      N = e;
      const t = ++$;
      if (x.value = "", F.value?.id !== e && (F.value = null), !a || !e || e === S.value) return;
      let s = ne(e);
      if (!s)
        try {
          const { data: pe } = await H.get(`/api/v1/kb10/${encodeURIComponent(a)}/browse?node_id=${encodeURIComponent(e)}`);
          if (t !== $ || a !== u.value) return;
          if (!pe?.success) {
            x.value = pe?.error || "Could not load linked document";
            return;
          }
          if (pe?.node?.node_type !== "document" || pe.node.parent_id) {
            x.value = "Linked document could not be found";
            return;
          }
          s = pe.node;
        } catch (pe) {
          if (t !== $ || a !== u.value) return;
          x.value = ee(pe, "Could not load linked document");
          return;
        }
      s.metadata?.status === "failed" && (i.value = "failures"), F.value = ne(s.id) ? null : s, ge = !0;
      try {
        Ee(s);
      } finally {
        ge = !1;
      }
    }, { immediate: !0 }), (a, e) => (o(), _("div", Mt, [
      l(p) ? (o(), b(l(ie), {
        key: 0,
        class: "kd-notice"
      }, {
        default: k(() => [
          T(m(l(p)), 1)
        ]),
        _: 1
      })) : f("", !0),
      l(te) ? (o(), b(l(ie), {
        key: 1,
        class: "kd-notice"
      }, {
        default: k(() => [
          T(m(l(te)), 1)
        ]),
        _: 1
      })) : f("", !0),
      J.value ? (o(), b(l(ie), {
        key: 2,
        class: "kd-notice",
        tone: "error",
        role: "alert"
      }, {
        default: k(() => [
          T(m(J.value), 1)
        ]),
        _: 1
      })) : f("", !0),
      g.value ? (o(), b(l(ie), {
        key: 3,
        class: "kd-notice",
        tone: "error",
        role: "alert"
      }, {
        default: k(() => [
          T(m(g.value), 1)
        ]),
        _: 1
      })) : f("", !0),
      x.value ? (o(), b(l(ie), {
        key: 4,
        class: "kd-notice",
        tone: "error",
        role: "alert"
      }, {
        default: k(() => [
          T(m(x.value), 1)
        ]),
        _: 1
      })) : f("", !0),
      l(O) ? (o(), b(l(ie), {
        key: 5,
        class: "kd-notice",
        role: "status"
      }, {
        default: k(() => [
          T(m(l(O)), 1)
        ]),
        _: 1
      })) : f("", !0),
      l(O) && l(we) ? (o(), b(l(ie), {
        key: 6,
        class: "kd-notice",
        role: "status"
      }, {
        default: k(() => [...e[30] || (e[30] = [
          T("Work is delayed and will retry automatically.", -1)
        ])]),
        _: 1
      })) : f("", !0),
      se.value ? (o(), b(l(ie), {
        key: 7,
        class: "kd-notice",
        role: "status"
      }, {
        default: k(() => [
          T(m(se.value), 1)
        ]),
        _: 1
      })) : f("", !0),
      d(l(yt), null, {
        rail: k(() => [
          d(l(Ct), {
            title: "Folders",
            count: l(G)
          }, {
            actions: k(() => [
              l(n) ? (o(), b(l(z), {
                key: 0,
                icon: "tabler:folder-plus",
                label: "New folder",
                size: "sm",
                active: W.value,
                onClick: e[0] || (e[0] = (t) => W.value = !W.value)
              }, null, 8, ["active"])) : f("", !0)
            ]),
            _: 1
          }, 8, ["count"]),
          W.value && l(n) ? (o(), _("form", {
            key: 0,
            class: "kd-new-folder",
            onSubmit: Re(C, ["prevent"])
          }, [
            ut(r("input", {
              "onUpdate:modelValue": e[1] || (e[1] = (t) => j.value = t),
              class: "kd-new-folder-input",
              type: "text",
              placeholder: "Folder name…",
              "aria-label": "New folder name",
              autofocus: ""
            }, null, 512), [
              [it, j.value]
            ]),
            d(l(z), {
              icon: "tabler:check",
              label: "Create folder",
              size: "sm",
              disabled: !j.value.trim() || I.value,
              onClick: C
            }, null, 8, ["disabled"]),
            d(l(z), {
              icon: "tabler:x",
              label: "Cancel",
              size: "sm",
              onClick: e[2] || (e[2] = (t) => {
                W.value = !1, j.value = "";
              })
            })
          ], 32)) : f("", !0),
          r("div", St, [
            r("nav", Ut, [
              d(l(V), {
                label: "All documents",
                icon: "tabler:files",
                active: i.value === "documents" && !y.value,
                onSelect: e[3] || (e[3] = (t) => ue("documents"))
              }, null, 8, ["active"]),
              (o(!0), _(_e, null, he(M.value, (t) => (o(), b(l(V), {
                key: t.id,
                label: t.name,
                icon: y.value === t.id && i.value === "documents" ? "tabler:folder-open" : "tabler:folder",
                active: i.value === "documents" && y.value === t.id,
                count: t.document_count,
                onSelect: (s) => Ie(t.id)
              }, null, 8, ["label", "icon", "active", "count", "onSelect"]))), 128)),
              d(l(V), {
                label: "Templates",
                icon: "tabler:template",
                active: i.value === "templates",
                count: l(ke).templates,
                onSelect: e[4] || (e[4] = (t) => ue("templates"))
              }, null, 8, ["active", "count"]),
              d(l(V), {
                label: "Trash",
                icon: "tabler:trash",
                active: i.value === "trash",
                count: l(ke).trash,
                onSelect: e[5] || (e[5] = (t) => ue("trash"))
              }, null, 8, ["active", "count"]),
              d(l(V), {
                label: "Indexing failures",
                icon: "tabler:alert-triangle",
                active: i.value === "failures",
                onSelect: e[6] || (e[6] = (t) => ue("failures"))
              }, null, 8, ["active"])
            ])
          ])
        ]),
        default: k(() => [
          L.value ? (o(), _("div", Ft, [
            d(l(gt), {
              "kb-id": u.value,
              layout: "panel",
              ask: "",
              onOpen: e[7] || (e[7] = (t) => t.parent_id && at(t.parent_id)),
              onClose: e[8] || (e[8] = (t) => L.value = !1)
            }, null, 8, ["kb-id"])
          ])) : P.value && P.value.metadata?.status === "failed" ? (o(), _("div", Bt, [
            r("div", qt, [
              d(l(z), {
                icon: "tabler:arrow-left",
                label: `Back to ${fe.value}`,
                onClick: Pe
              }, null, 8, ["label"]),
              r("h2", Ot, m(l(be)(P.value)), 1),
              e[32] || (e[32] = r("span", { class: "doc-grow" }, null, -1)),
              P.value.retry_source_event_id ? (o(), b(l(Be), {
                key: 0,
                small: "",
                icon: "tabler:refresh",
                loading: !!me.value[P.value.retry_source_event_id],
                onClick: e[9] || (e[9] = (t) => Ae(P.value))
              }, {
                default: k(() => [...e[31] || (e[31] = [
                  T("Retry indexing", -1)
                ])]),
                _: 1
              }, 8, ["loading"])) : f("", !0)
            ]),
            r("div", At, [
              r("div", Pt, [
                d(l(de), {
                  icon: "tabler:alert-circle",
                  "aria-hidden": "true"
                }),
                r("span", null, "Indexing failed: " + m(P.value.metadata?.error || "This document could not be read."), 1)
              ])
            ])
          ])) : P.value ? (o(), b(l(U), {
            key: P.value.id,
            "kb-id": u.value,
            node: P.value,
            "can-write": l(n),
            "back-label": `Back to ${fe.value}`,
            folders: M.value,
            onBack: Pe,
            onUpdated: e[10] || (e[10] = (t) => l(A)()),
            onOrgChanged: e[11] || (e[11] = (t) => {
              v(), l(A)();
            }),
            onDeletePermanent: Le
          }, null, 8, ["kb-id", "node", "can-write", "back-label", "folders"])) : (o(), _("div", Lt, [
            r("div", zt, [
              r("button", {
                type: "button",
                class: "doc-phone-folder",
                onClick: e[12] || (e[12] = (t) => X.value = !0)
              }, [
                d(l(de), {
                  icon: "tabler:folder-open",
                  "aria-hidden": "true"
                }),
                r("span", null, m(fe.value), 1),
                e[33] || (e[33] = r("span", {
                  class: "doc-tools-caret",
                  "aria-hidden": "true"
                }, null, -1))
              ]),
              r("h2", Vt, m(fe.value), 1),
              e[36] || (e[36] = r("span", { class: "doc-grow" }, null, -1)),
              r("div", Kt, [
                d(l(kt), {
                  modelValue: w.value,
                  "onUpdate:modelValue": e[13] || (e[13] = (t) => w.value = t),
                  placeholder: "Search in this library",
                  onKeydown: e[14] || (e[14] = st(Re((t) => w.value.trim() ? L.value = !0 : void 0, ["prevent"]), ["enter"]))
                }, null, 8, ["modelValue"])
              ]),
              r("span", Wt, [
                d(l(z), {
                  icon: "tabler:search",
                  label: "Search",
                  onClick: e[15] || (e[15] = (t) => L.value = !0)
                })
              ]),
              l(n) ? (o(), _("span", jt, [
                d(l(Be), {
                  variant: "ghost",
                  icon: "tabler:upload",
                  small: "",
                  onClick: e[16] || (e[16] = (t) => Ne.value = !0)
                }, {
                  default: k(() => [...e[34] || (e[34] = [
                    T("Upload", -1)
                  ])]),
                  _: 1
                })
              ])) : f("", !0),
              l(n) && i.value !== "trash" && i.value !== "failures" ? (o(), b(l(Be), {
                key: 1,
                icon: "tabler:plus",
                small: "",
                loading: Z.value,
                disabled: Z.value,
                onClick: e[17] || (e[17] = (t) => lt())
              }, {
                default: k(() => [...e[35] || (e[35] = [
                  T("New", -1)
                ])]),
                _: 1
              }, 8, ["loading", "disabled"])) : f("", !0)
            ]),
            r("div", {
              class: "doc-list",
              role: "table",
              "aria-label": `Documents in ${fe.value}`
            }, [
              e[39] || (e[39] = r("div", {
                class: "doc-row doc-row-head",
                role: "row"
              }, [
                r("span"),
                r("span", null, "Name"),
                r("span", { class: "doc-wide" }, "Last change by"),
                r("span", { class: "doc-right" }, "Changed"),
                r("span")
              ], -1)),
              l(Y) && !l(Ce).length && !xe.value.length ? (o(), _("div", Yt, [
                (o(), _(_e, null, he(6, (t) => r("div", {
                  key: t,
                  class: "kd-skel-row"
                })), 64))
              ])) : f("", !0),
              (o(!0), _(_e, null, he(xe.value, (t) => (o(), _("div", {
                key: "folder-" + t.id,
                class: "doc-row doc-row-clickable",
                role: "row",
                onClick: (s) => Ie(t.id)
              }, [
                d(l(de), {
                  icon: "tabler:folder",
                  class: "doc-row-icon folder",
                  "aria-hidden": "true"
                }),
                r("span", Qt, [
                  r("span", Ht, m(t.name), 1)
                ]),
                r("span", Jt, m(t.document_count || 0) + " " + m((t.document_count || 0) === 1 ? "document" : "documents"), 1),
                e[37] || (e[37] = r("span", { class: "doc-right doc-quiet" }, null, -1)),
                r("span", {
                  onClick: Re((s) => et(s, t), ["stop"])
                }, [
                  d(l(z), {
                    icon: "tabler:dots",
                    label: "More for " + t.name,
                    size: "sm"
                  }, null, 8, ["label"])
                ], 8, Zt)
              ], 8, Gt))), 128)),
              (o(!0), _(_e, null, he(Oe.value, (t) => (o(), _("div", {
                key: t.id,
                class: De(["doc-row doc-row-clickable", { "is-deleting": !!l(le)[t.id] }]),
                role: "row",
                onClick: (s) => Ee(t)
              }, [
                d(l(de), {
                  icon: l(_t)(t),
                  class: "doc-row-icon",
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                r("span", tl, [
                  r("span", ll, m(l(be)(t)), 1),
                  typeof t.metadata?.relative_path == "string" && t.metadata.relative_path ? (o(), _("span", {
                    key: 0,
                    class: "doc-row-path kx-cut",
                    title: t.metadata.relative_path
                  }, m(t.metadata.relative_path), 9, al)) : f("", !0),
                  (t.active_editors || 0) > 0 ? (o(), b(l(Ue), {
                    key: 1,
                    severity: "success"
                  }, {
                    default: k(() => [
                      T(m(t.active_editors) + " editing", 1)
                    ]),
                    _: 2
                  }, 1024)) : f("", !0),
                  (t.pending_suggestions || 0) > 0 ? (o(), b(l(Ue), {
                    key: 2,
                    severity: "info"
                  }, {
                    default: k(() => [
                      T(m(t.pending_suggestions) + " new", 1)
                    ]),
                    _: 2
                  }, 1024)) : f("", !0),
                  t.metadata?.status === "failed" ? (o(), b(l(Ue), {
                    key: 3,
                    severity: "danger"
                  }, {
                    default: k(() => [...e[38] || (e[38] = [
                      T("Not readable", -1)
                    ])]),
                    _: 1
                  })) : f("", !0)
                ]),
                r("span", nl, [
                  ze(t).isAgent ? (o(), b(l(de), {
                    key: 0,
                    icon: "tabler:robot",
                    "aria-hidden": "true"
                  })) : f("", !0),
                  T(m(ze(t).name), 1)
                ]),
                r("span", ol, m(l(ht)(t.updated_at || t.created_at)), 1),
                r("span", {
                  class: "doc-row-acts",
                  onClick: e[18] || (e[18] = Re(() => {
                  }, ["stop"]))
                }, [
                  t.retry_source_event_id ? (o(), b(l(z), {
                    key: 0,
                    icon: "tabler:refresh",
                    label: `Retry indexing ${l(be)(t)}`,
                    size: "sm",
                    spin: !!me.value[t.retry_source_event_id],
                    disabled: !!me.value[t.retry_source_event_id] || !!l(le)[t.id],
                    onClick: (s) => Ae(t)
                  }, null, 8, ["label", "spin", "disabled", "onClick"])) : f("", !0),
                  r("span", {
                    onClick: Re((s) => Ze(s, t), ["stop"])
                  }, [
                    d(l(z), {
                      icon: "tabler:dots",
                      label: `More for ${l(be)(t)}`,
                      size: "sm",
                      disabled: !!l(le)[t.id]
                    }, null, 8, ["label", "disabled"])
                  ], 8, rl)
                ])
              ], 10, el))), 128)),
              !l(Y) && !l(te) && !x.value && !Oe.value.length && !xe.value.length ? (o(), b(wt, {
                key: 1,
                class: "kd-empty",
                icon: i.value === "trash" ? "tabler:trash" : i.value === "templates" ? "tabler:template" : "tabler:files",
                title: i.value === "failures" ? "No indexing failures" : i.value === "trash" ? "Trash is empty" : i.value === "templates" ? "No templates yet" : l(O) ? "Documents appear here after indexing." : "No documents yet.",
                hint: i.value === "documents" && l(n) ? "Create a new visual document or upload files to build this library." : "",
                tone: "muted"
              }, null, 8, ["icon", "title", "hint"])) : f("", !0)
            ], 8, Xt),
            l(G) > l(oe) ? (o(), _("div", sl, [
              d(l(z), {
                icon: "tabler:chevron-left",
                label: "Previous page",
                size: "sm",
                disabled: !l(Me),
                onClick: l(Se)
              }, null, 8, ["disabled", "onClick"]),
              r("span", ul, m(Ge.value) + "–" + m(Qe.value) + " of " + m(l(G)), 1),
              d(l(z), {
                icon: "tabler:chevron-right",
                label: "Next page",
                size: "sm",
                disabled: !l(re),
                onClick: l(ve)
              }, null, 8, ["disabled", "onClick"])
            ])) : f("", !0)
          ]))
        ]),
        _: 1
      }),
      d($t, {
        open: q.value.open,
        x: q.value.x,
        y: q.value.y,
        items: Je.value,
        onPick: tt,
        onClose: e[19] || (e[19] = (t) => q.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"]),
      l(n) ? (o(), b(l(Fe), {
        key: 8,
        open: Ne.value,
        title: "Upload to library",
        icon: "tabler:upload",
        onClose: e[21] || (e[21] = (t) => Ne.value = !1)
      }, {
        default: k(() => [
          d(xt, {
            "kb-id": u.value,
            noun: "document",
            onChanged: e[20] || (e[20] = (t) => {
              t && (Ne.value = !1), l(A)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"])) : f("", !0),
      d(l(Fe), {
        open: X.value,
        title: "Folders",
        icon: "tabler:folder",
        onClose: e[26] || (e[26] = (t) => X.value = !1)
      }, {
        default: k(() => [
          r("nav", il, [
            d(l(V), {
              label: "All documents",
              icon: "tabler:files",
              active: i.value === "documents" && !y.value,
              onSelect: e[22] || (e[22] = (t) => ue("documents"))
            }, null, 8, ["active"]),
            (o(!0), _(_e, null, he(M.value, (t) => (o(), b(l(V), {
              key: t.id,
              label: t.name,
              icon: "tabler:folder",
              active: i.value === "documents" && y.value === t.id,
              count: t.document_count,
              onSelect: (s) => Ie(t.id)
            }, null, 8, ["label", "active", "count", "onSelect"]))), 128)),
            d(l(V), {
              label: "Templates",
              icon: "tabler:template",
              active: i.value === "templates",
              count: l(ke).templates,
              onSelect: e[23] || (e[23] = (t) => ue("templates"))
            }, null, 8, ["active", "count"]),
            d(l(V), {
              label: "Trash",
              icon: "tabler:trash",
              active: i.value === "trash",
              count: l(ke).trash,
              onSelect: e[24] || (e[24] = (t) => ue("trash"))
            }, null, 8, ["active", "count"]),
            d(l(V), {
              label: "Indexing failures",
              icon: "tabler:alert-triangle",
              active: i.value === "failures",
              onSelect: e[25] || (e[25] = (t) => ue("failures"))
            }, null, 8, ["active"])
          ])
        ]),
        _: 1
      }, 8, ["open"]),
      d(l(Fe), {
        open: !!Q.value,
        title: "Move to folder",
        icon: "tabler:folder-symlink",
        onClose: e[28] || (e[28] = (t) => Q.value = null)
      }, {
        default: k(() => [
          Q.value ? (o(), _("div", dl, [
            r("button", {
              type: "button",
              class: De(["kx-rail-item", { on: !Q.value.folder_id }]),
              onClick: e[27] || (e[27] = (t) => Te(Q.value, { folder_id: "" }))
            }, [
              d(l(de), {
                icon: "tabler:files",
                "aria-hidden": "true"
              }),
              e[40] || (e[40] = r("span", null, "No folder (Library root)", -1))
            ], 2),
            (o(!0), _(_e, null, he(M.value, (t) => (o(), _("button", {
              key: t.id,
              type: "button",
              class: De(["kx-rail-item", { on: Q.value.folder_id === t.id }]),
              onClick: (s) => Te(Q.value, { folder_id: t.id })
            }, [
              d(l(de), {
                icon: "tabler:folder",
                "aria-hidden": "true"
              }),
              r("span", vl, m(t.name), 1)
            ], 10, cl))), 128))
          ])) : f("", !0)
        ]),
        _: 1
      }, 8, ["open"]),
      l(n) ? (o(), b(l(Tt), {
        key: 9,
        open: !!B.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: B.value ? l(be)(B.value) : "",
        "confirm-label": "Delete",
        busy: He.value,
        onCancel: e[29] || (e[29] = (t) => B.value = null),
        onConfirm: nt
      }, {
        default: k(() => [
          e[41] || (e[41] = T(" Remove ", -1)),
          r("strong", null, m(B.value ? l(be)(B.value) : ""), 1),
          e[42] || (e[42] = T(" permanently from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : f("", !0)
    ]));
  }
}), _l = {
  rootComponent: fl
};
export {
  _l as mountConfig
};
