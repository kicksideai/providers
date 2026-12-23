import { ref as d, computed as I, onBeforeUnmount as We, watch as Be, defineComponent as je, openBlock as o, createElementBlock as _, normalizeClass as Ne, createBlock as h, unref as l, createCommentVNode as p, createElementVNode as n, toDisplayString as b, defineAsyncComponent as tt, onMounted as lt, withCtx as w, createTextVNode as D, createVNode as u, withKeys as at, withModifiers as he, Fragment as fe, renderList as me, withDirectives as nt, vModelText as ot } from "vue";
import { Icon as te } from "@iconify/vue";
import { api as J, host as Le, loadByTagName as st } from "@wippy-fe/proxy";
import { u as it, a as rt } from "./wc-runtime-CuuaQDIp.js";
import { s as ut, E as Ve, i as Ke, f as dt, c as ct, u as vt, n as ie, _ as we, a as ft, b as mt, d as W, e as pt, g as bt, h as Ee, r as yt, j as gt, k as kt, l as _t, m as Ue, o as ht, p as wt } from "./AddPanel.vue_vue_type_script_setup_true_lang-Da5Hrg58.js";
import { _ as Fe } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const Ct = 400;
function $t(C, U = {}) {
  const X = d(!1), $ = d(""), m = d(""), re = d(!1), x = d([]), ue = d({ templates: 0, trash: 0 }), T = d(0), r = d(50), g = d(0), M = I(() => Math.max(1, Math.ceil(g.value / r.value))), Y = I(() => T.value > 0), G = I(() => T.value < M.value - 1), N = d({}), le = 2e4, S = /* @__PURE__ */ new Map(), ae = /* @__PURE__ */ new Map();
  function ne(i) {
    const c = { ...N.value };
    delete c[i], N.value = c;
    const y = S.get(i);
    y && (clearTimeout(y), S.delete(i)), ae.delete(i);
  }
  const oe = x;
  function Re(i) {
    return oe.value.find((c) => c.id === i);
  }
  let z = 0, O = !1;
  async function L() {
    const i = C();
    if (!i || O) return;
    const c = ++z;
    X.value = !0, $.value = "";
    try {
      const y = T.value * r.value, k = U.includeIndexing ? "&include_indexing=true" : "", f = U.scope?.(), ge = U.folderId?.() || "", Ie = f === "documents" && ge ? `&folder_id=${encodeURIComponent(ge)}` : "", Me = f ? `scope=${f}${Ie}` : "node_type=document", { data: v } = await J.get(`/api/v1/kb10/${i}/browse?${Me}&limit=${r.value}&offset=${y}${k}`);
      if (c !== z || C() !== i) return;
      if (!v?.success) {
        $.value = v?.error && Ke(v.error) ? Ve : v?.error || "Could not load contents";
        return;
      }
      return x.value = v.nodes || [], g.value = Number(v.total) || 0, v.scope_counts && typeof v.scope_counts == "object" && (ue.value = {
        templates: Number(v.scope_counts.templates) || 0,
        trash: Number(v.scope_counts.trash) || 0
      }), m.value = dt(v.pending_source), re.value = v.pending_source?.retrying === !0, !0;
    } catch (y) {
      if (c !== z) return;
      const k = y?.response?.data?.error || y?.message || "could not load contents";
      $.value = Ke(k) ? Ve : k, Le.handleError(y?.response?.status === 401 ? "auth-expired" : "other", y);
    } finally {
      c === z && (X.value = !1);
    }
  }
  function F(i) {
    const c = Math.max(0, Math.min(i, M.value - 1));
    c !== T.value && (T.value = c, ve(), L());
  }
  function De() {
    G.value && F(T.value + 1);
  }
  function de() {
    Y.value && F(T.value - 1);
  }
  async function Ce(i) {
    const c = C();
    if (!c || N.value[i.id]) return !1;
    const y = ct(i);
    ae.set(i.id, { kbId: c, scope: U.scope?.() }), N.value = { ...N.value, [i.id]: !0 };
    let k = !1;
    try {
      const { data: f } = await J.delete(`/api/v1/knowledge/${c}/content`, { data: y });
      f?.success ? (k = !0, $.value = "Delete queued. The row clears once indexing catches up.") : $.value = f?.error || "could not queue delete";
    } catch (f) {
      $.value = f?.response?.data?.error || f?.message || "could not queue delete", Le.handleError(f?.response?.status === 401 ? "auth-expired" : "other", f);
    } finally {
      if (!k)
        ne(i.id);
      else {
        const f = i.id;
        S.set(f, setTimeout(() => {
          N.value[f] && (ne(f), $.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, le));
      }
    }
    return k;
  }
  function pe() {
    const i = Object.keys(N.value);
    if (i.length === 0) return;
    const c = new Set(x.value.map((k) => k.id)), y = i.filter((k) => {
      const f = ae.get(k);
      return f?.kbId === C() && f.scope === U.scope?.() && !c.has(k);
    });
    if (y.length) {
      for (const k of y) ne(k);
      Object.keys(N.value).length || ($.value = ""), U.onChanged?.();
    }
  }
  let B, be = !1, ce = !1;
  function ve() {
    B !== void 0 && clearTimeout(B), B = void 0, ce = !1;
  }
  function ye() {
    if (!(!C() || O)) {
      if (be) {
        ce = !0;
        return;
      }
      B === void 0 && (B = setTimeout(async () => {
        B = void 0, be = !0;
        try {
          await L() && pe();
        } finally {
          be = !1;
          const i = ce;
          ce = !1, i && ye();
        }
      }, Ct));
    }
  }
  function E() {
    O = !0, ve(), z++, X.value = !1, S.forEach((i) => clearTimeout(i)), S.clear(), ae.clear(), N.value = {};
  }
  let Q = null, R = 0;
  function $e(i) {
    const c = ++R;
    if (O = !1, Q && (Q(), Q = null), !i) return;
    const y = ut(
      i,
      () => {
        c === R && ye();
      },
      () => {
        c === R && E();
      }
    );
    if (c !== R) {
      y && y();
      return;
    }
    Q = y;
  }
  return We(() => {
    R++, ve(), z++, Q && Q(), S.forEach((i) => clearTimeout(i)), S.clear();
  }), Be([C, () => U.scope?.(), () => U.folderId?.()], ([i], [c]) => {
    ve(), T.value = 0, g.value = 0, x.value = [], m.value = "", re.value = !1, i !== c && $e(i), L();
  }, { immediate: !0 }), {
    loading: X,
    notice: $,
    indexingNotice: m,
    indexingRetrying: re,
    nodes: x,
    documents: oe,
    deleting: N,
    scopeCounts: ue,
    load: L,
    reload: L,
    remove: Ce,
    findDoc: Re,
    page: T,
    pageSize: r,
    total: g,
    pageCount: M,
    hasPrev: Y,
    hasNext: G,
    next: De,
    prev: de,
    goToPage: F,
    scheduleRefresh: ye
  };
}
const xt = ["aria-current"], Tt = { class: "kx-cut" }, Nt = {
  key: 1,
  class: "kx-rail-count"
}, j = /* @__PURE__ */ je({
  __name: "RailItem",
  props: {
    label: {},
    icon: {},
    active: { type: Boolean },
    count: {}
  },
  emits: ["select"],
  setup(C, { emit: U }) {
    const X = U;
    return ($, m) => (o(), _("button", {
      type: "button",
      class: Ne(["kx-rail-item", { on: C.active }]),
      "aria-current": C.active ? "page" : void 0,
      onClick: m[0] || (m[0] = (re) => X("select"))
    }, [
      C.icon ? (o(), h(l(te), {
        key: 0,
        icon: C.icon,
        "aria-hidden": "true"
      }, null, 8, ["icon"])) : p("", !0),
      n("span", Tt, b(C.label), 1),
      typeof C.count == "number" && C.count > 0 ? (o(), _("span", Nt, b(C.count), 1)) : p("", !0)
    ], 10, xt));
  }
}), Rt = { class: "kb-page kd" }, Dt = { class: "kx-rail-body" }, It = {
  class: "kx-rail-nav",
  "aria-label": "Library folders"
}, Mt = {
  key: 0,
  class: "kx-main-scroll kd-main"
}, St = {
  key: 1,
  class: "doc-shell"
}, Et = { class: "doc-bar" }, Ut = { class: "doc-bar-title kx-cut" }, Ft = { class: "doc-prose" }, Bt = {
  class: "doc-alert err",
  role: "status"
}, qt = {
  key: 3,
  class: "doc-shell"
}, Ot = { class: "doc-bar" }, At = { class: "doc-bar-title doc-wide" }, Pt = { class: "doc-wide doc-bar-search" }, zt = { class: "doc-phone" }, Lt = {
  key: 0,
  class: "doc-wide"
}, Vt = ["aria-label"], Kt = {
  key: 0,
  class: "kd-list-skel"
}, Wt = ["onClick"], jt = { class: "doc-row-name" }, Xt = { class: "kx-cut" }, Yt = { class: "doc-wide doc-quiet kx-cut" }, Gt = ["onClick"], Qt = ["onClick"], Ht = { class: "doc-row-name" }, Jt = { class: "kx-cut" }, Zt = ["title"], el = { class: "doc-wide doc-quiet kx-cut doc-row-by" }, tl = { class: "doc-right doc-quiet" }, ll = ["onClick"], al = {
  key: 0,
  class: "kd-pager"
}, nl = { class: "kd-pager-label" }, ol = {
  class: "kx-rail-nav",
  "aria-label": "Folders"
}, sl = {
  key: 0,
  class: "doc-move-list"
}, il = ["onClick"], rl = { class: "kx-cut" }, ul = /* @__PURE__ */ je({
  __name: "KbDocument",
  setup(C) {
    const U = tt(() => import("./TiptapDocWorkspace-4p2mn-6E.js")), X = it(), $ = rt(), m = I(() => X.value.config?.kb_id || ""), re = I(() => X.value.config?.route || "");
    let x = "", ue = !1, T = 0;
    const r = d("documents"), g = d(""), M = d([]), Y = d(!1), G = d(""), N = d(!1), le = d(!1), S = d(!1), {
      loading: ae,
      notice: ne,
      indexingNotice: oe,
      indexingRetrying: Re,
      documents: z,
      deleting: O,
      scopeCounts: L,
      scheduleRefresh: F,
      remove: De,
      findDoc: de,
      page: Ce,
      pageSize: pe,
      total: B,
      hasPrev: be,
      hasNext: ce,
      next: ve,
      prev: ye
    } = $t(() => m.value, {
      includeIndexing: !0,
      scope: () => r.value,
      folderId: () => g.value
    }), { canWrite: E, error: Q } = vt(() => m.value);
    async function R() {
      const a = m.value;
      if (!a) {
        M.value = [];
        return;
      }
      try {
        const { data: e } = await J.get(`/api/v1/kb10/${encodeURIComponent(a)}/folders`);
        if (a !== m.value) return;
        e?.success && Array.isArray(e.folders) && (M.value = e.folders);
      } catch {
      }
    }
    async function $e() {
      const a = m.value, e = G.value.trim();
      if (!(!a || !e || N.value)) {
        N.value = !0;
        try {
          const { data: t } = await J.post(`/api/v1/kb10/${encodeURIComponent(a)}/folders`, {
            name: e,
            parent_id: g.value || void 0
          });
          t?.success && t.folder && (G.value = "", Y.value = !1, await R());
        } finally {
          N.value = !1;
        }
      }
    }
    async function i(a) {
      const e = m.value;
      if (e)
        try {
          const { data: t } = await J.delete(`/api/v1/kb10/${encodeURIComponent(e)}/folders/${encodeURIComponent(a.id)}`);
          t?.success && (g.value === a.id && (g.value = ""), await R(), F());
        } catch {
        }
    }
    const c = I(() => M.value.find((a) => a.id === g.value) || null), y = I(() => r.value !== "documents" ? [] : M.value.filter((a) => (a.parent_id || "") === g.value)), k = I(() => r.value === "templates" ? "Templates" : r.value === "trash" ? "Trash" : r.value === "failures" ? "Indexing failures" : c.value ? c.value.name : "All documents"), f = d(""), ge = I(() => {
      const a = f.value.trim().toLowerCase();
      return a ? z.value.filter((e) => ie(e).toLowerCase().includes(a)) : z.value;
    }), Ie = I(() => B.value === 0 ? 0 : Ce.value * pe.value + 1), Me = I(() => Math.min((Ce.value + 1) * pe.value, B.value)), v = d(""), q = d(null), V = I(() => !v.value || O.value[v.value] ? null : de(v.value) || (q.value?.id === v.value ? q.value : null)), xe = d(!1), K = d(!1), A = d(null), Xe = I(() => !!A.value && !!O.value[A.value.id]), Z = d(""), se = d({}), H = d(null), P = d({
      open: !1,
      x: 0,
      y: 0,
      node: null,
      folder: null
    }), Ye = I(() => {
      if (P.value.folder) {
        const t = [{ id: "open-folder", label: "Open folder", icon: "tabler:folder-open" }];
        return E.value && t.push({ id: "delete-folder", label: "Delete folder", icon: "tabler:trash", danger: !0 }), t;
      }
      const a = P.value.node;
      if (!a) return [];
      const e = [{ id: "open", label: "Open", icon: "tabler:arrow-right" }];
      return E.value && (e.push({ id: "sep1", divider: !0 }), M.value.length > 0 && !a.trashed_at && e.push({ id: "move", label: "Move to folder…", icon: "tabler:folder-symlink" }), a.trashed_at || e.push({
        id: "template",
        label: a.is_template ? "Remove from templates" : "Save as template",
        icon: "tabler:template"
      }), e.push({ id: "sep2", divider: !0 }), a.trashed_at ? (e.push({ id: "restore-trash", label: "Restore from Trash", icon: "tabler:restore" }), e.push({ id: "delete", label: "Delete permanently", icon: "tabler:trash", danger: !0 })) : (e.push({ id: "trash", label: "Move to Trash", icon: "tabler:trash", danger: !0 }), e.push({ id: "delete", label: "Delete permanently", icon: "tabler:trash-x", danger: !0 }))), e;
    });
    function Ge(a, e) {
      const s = a?.currentTarget?.getBoundingClientRect();
      P.value = { open: !0, x: s ? s.right : a?.clientX ?? 240, y: s ? s.bottom + 4 : a?.clientY ?? 140, node: e, folder: null };
    }
    function Qe(a, e) {
      const s = a?.currentTarget?.getBoundingClientRect();
      P.value = { open: !0, x: s ? s.right : a?.clientX ?? 240, y: s ? s.bottom + 4 : a?.clientY ?? 140, node: null, folder: e };
    }
    async function ke(a, e) {
      const t = m.value;
      if (t)
        try {
          const { data: s } = await J.patch(
            `/api/v1/kb10/${encodeURIComponent(t)}/documents/${encodeURIComponent(a.id)}/org`,
            e
          );
          s?.success && (H.value = null, await R(), F());
        } catch {
        }
    }
    async function He(a) {
      if (P.value.folder) {
        const t = P.value.folder;
        a === "open-folder" ? Te(t.id) : a === "delete-folder" && await i(t);
        return;
      }
      const e = P.value.node;
      e && (a === "open" ? _e(e) : a === "move" ? H.value = e : a === "template" ? await ke(e, { is_template: !e.is_template }) : a === "trash" ? await ke(e, { trash: !0 }) : a === "restore-trash" ? await ke(e, { restore: !0 }) : a === "delete" && Ae(e));
    }
    async function Je(a) {
      const e = m.value;
      if (!(!e || !E.value || S.value)) {
        S.value = !0;
        try {
          const { data: t } = await J.post(`/api/v1/kb10/${encodeURIComponent(e)}/documents`, {
            title: "Untitled document",
            content: `# Untitled document

`,
            folder_id: r.value === "documents" && g.value ? g.value : void 0,
            is_template: r.value === "templates",
            template_id: a
          });
          if (t?.success && t.document) {
            const s = {
              id: t.document.id,
              node_type: "document",
              content_type: t.document.content_type || "text/markdown",
              content: t.document.content || "",
              metadata: t.document.metadata || { title: t.document.title },
              folder_id: t.document.folder_id || null,
              is_template: !!t.document.is_template
            };
            q.value = s, _e(s), await R(), F();
          }
        } finally {
          S.value = !1;
        }
      }
    }
    async function qe(a) {
      const e = m.value, t = a.retry_source_event_id;
      if (!(!e || !t || se.value[t])) {
        se.value[t] = !0, Z.value = "";
        try {
          const { data: s } = await J.post(`/api/v1/knowledge/${encodeURIComponent(e)}/retry-source`, {
            node_id: a.id,
            failed_event_id: t
          });
          if (e !== m.value) return;
          if (!s?.success) throw new Error(s?.error || "Could not retry indexing");
          Z.value = "Indexing retry requested.", F();
        } catch (s) {
          if (e !== m.value) return;
          Z.value = s?.response?.data?.error || s?.message || "Could not retry indexing";
        } finally {
          e === m.value && delete se.value[t];
        }
      }
    }
    function _e(a) {
      if (O.value[a.id]) return;
      K.value = !1;
      const e = v.value !== a.id;
      v.value = a.id, e && !ue && (x = a.id, $("navigate", a.id));
    }
    function Oe() {
      v.value = "", q.value = null, x && (x = "", $("navigate", "")), R(), F();
    }
    function Ze(a) {
      const e = de(a);
      e && (_e(e), K.value = !1);
    }
    function ee(a) {
      T++, K.value = !1, Z.value = "", v.value = "", q.value = null, le.value = !1, f.value = "", g.value = "", r.value = a, x && (x = "", $("navigate", ""));
    }
    function Te(a) {
      T++, K.value = !1, Z.value = "", v.value = "", q.value = null, le.value = !1, f.value = "", r.value = "documents", g.value = a, x && (x = "", $("navigate", ""));
    }
    function Ae(a) {
      A.value = a;
    }
    async function et() {
      const a = A.value;
      if (!a) return;
      await De(a) && (v.value === a.id && (v.value = ""), q.value?.id === a.id && (q.value = null), x === a.id && (T++, x = "", $("navigate", "")), A.value = null, await R());
    }
    function Pe(a) {
      return a.last_editor_kind === "agent" ? { name: a.last_editor_name || "Agent", isAgent: !0 } : a.last_editor_name ? { name: a.last_editor_name, isAgent: !1 } : a.metadata?.source === "editor" ? { name: "Edited", isAgent: !1 } : { name: "Imported", isAgent: !1 };
    }
    function ze(a) {
      a.key === "Escape" && K.value && (K.value = !1);
    }
    return lt(() => {
      window.addEventListener("keydown", ze), st("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), We(() => {
      T++, window.removeEventListener("keydown", ze);
    }), Be(m, () => {
      v.value = "", q.value = null, g.value = "", Z.value = "", se.value = {}, R();
    }, { immediate: !0 }), Be([m, re], async ([a, e]) => {
      x = e;
      const t = ++T;
      if (q.value?.id !== e && (q.value = null), !a || !e || e === v.value) return;
      let s = de(e);
      if (!s)
        try {
          const { data: Se } = await J.get(`/api/v1/kb10/${a}/browse?node_id=${encodeURIComponent(e)}`);
          if (t !== T || Se?.node?.node_type !== "document" || Se.node.parent_id) return;
          s = Se.node;
        } catch {
          return;
        }
      s.metadata?.status === "failed" && (r.value = "failures"), q.value = de(s.id) ? null : s, ue = !0;
      try {
        _e(s);
      } finally {
        ue = !1;
      }
    }, { immediate: !0 }), (a, e) => (o(), _("div", Rt, [
      l(Q) ? (o(), h(l(we), {
        key: 0,
        class: "kd-notice"
      }, {
        default: w(() => [
          D(b(l(Q)), 1)
        ]),
        _: 1
      })) : p("", !0),
      l(ne) ? (o(), h(l(we), {
        key: 1,
        class: "kd-notice"
      }, {
        default: w(() => [
          D(b(l(ne)), 1)
        ]),
        _: 1
      })) : p("", !0),
      l(oe) ? (o(), h(l(we), {
        key: 2,
        class: "kd-notice",
        role: "status"
      }, {
        default: w(() => [
          D(b(l(oe)), 1)
        ]),
        _: 1
      })) : p("", !0),
      l(oe) && l(Re) ? (o(), h(l(we), {
        key: 3,
        class: "kd-notice",
        role: "status"
      }, {
        default: w(() => [...e[30] || (e[30] = [
          D("Work is delayed and will retry automatically.", -1)
        ])]),
        _: 1
      })) : p("", !0),
      Z.value ? (o(), h(l(we), {
        key: 4,
        class: "kd-notice",
        role: "status"
      }, {
        default: w(() => [
          D(b(Z.value), 1)
        ]),
        _: 1
      })) : p("", !0),
      u(l(ft), null, {
        rail: w(() => [
          u(l(kt), {
            title: "Folders",
            count: l(B)
          }, {
            actions: w(() => [
              l(E) ? (o(), h(l(W), {
                key: 0,
                icon: "tabler:folder-plus",
                label: "New folder",
                size: "sm",
                active: Y.value,
                onClick: e[0] || (e[0] = (t) => Y.value = !Y.value)
              }, null, 8, ["active"])) : p("", !0)
            ]),
            _: 1
          }, 8, ["count"]),
          Y.value && l(E) ? (o(), _("form", {
            key: 0,
            class: "kd-new-folder",
            onSubmit: he($e, ["prevent"])
          }, [
            nt(n("input", {
              "onUpdate:modelValue": e[1] || (e[1] = (t) => G.value = t),
              class: "kd-new-folder-input",
              type: "text",
              placeholder: "Folder name…",
              "aria-label": "New folder name",
              autofocus: ""
            }, null, 512), [
              [ot, G.value]
            ]),
            u(l(W), {
              icon: "tabler:check",
              label: "Create folder",
              size: "sm",
              disabled: !G.value.trim() || N.value,
              onClick: $e
            }, null, 8, ["disabled"]),
            u(l(W), {
              icon: "tabler:x",
              label: "Cancel",
              size: "sm",
              onClick: e[2] || (e[2] = (t) => {
                Y.value = !1, G.value = "";
              })
            })
          ], 32)) : p("", !0),
          n("div", Dt, [
            n("nav", It, [
              u(l(j), {
                label: "All documents",
                icon: "tabler:files",
                active: r.value === "documents" && !g.value,
                onSelect: e[3] || (e[3] = (t) => ee("documents"))
              }, null, 8, ["active"]),
              (o(!0), _(fe, null, me(M.value, (t) => (o(), h(l(j), {
                key: t.id,
                label: t.name,
                icon: g.value === t.id && r.value === "documents" ? "tabler:folder-open" : "tabler:folder",
                active: r.value === "documents" && g.value === t.id,
                count: t.document_count,
                onSelect: (s) => Te(t.id)
              }, null, 8, ["label", "icon", "active", "count", "onSelect"]))), 128)),
              u(l(j), {
                label: "Templates",
                icon: "tabler:template",
                active: r.value === "templates",
                count: l(L).templates,
                onSelect: e[4] || (e[4] = (t) => ee("templates"))
              }, null, 8, ["active", "count"]),
              u(l(j), {
                label: "Trash",
                icon: "tabler:trash",
                active: r.value === "trash",
                count: l(L).trash,
                onSelect: e[5] || (e[5] = (t) => ee("trash"))
              }, null, 8, ["active", "count"]),
              u(l(j), {
                label: "Indexing failures",
                icon: "tabler:alert-triangle",
                active: r.value === "failures",
                onSelect: e[6] || (e[6] = (t) => ee("failures"))
              }, null, 8, ["active"])
            ])
          ])
        ]),
        default: w(() => [
          K.value ? (o(), _("div", Mt, [
            u(l(mt), {
              "kb-id": m.value,
              layout: "panel",
              ask: "",
              onOpen: e[7] || (e[7] = (t) => t.parent_id && Ze(t.parent_id)),
              onClose: e[8] || (e[8] = (t) => K.value = !1)
            }, null, 8, ["kb-id"])
          ])) : V.value && V.value.metadata?.status === "failed" ? (o(), _("div", St, [
            n("div", Et, [
              u(l(W), {
                icon: "tabler:arrow-left",
                label: `Back to ${k.value}`,
                onClick: Oe
              }, null, 8, ["label"]),
              n("h2", Ut, b(l(ie)(V.value)), 1),
              e[32] || (e[32] = n("span", { class: "doc-grow" }, null, -1)),
              V.value.retry_source_event_id ? (o(), h(l(Fe), {
                key: 0,
                small: "",
                icon: "tabler:refresh",
                loading: !!se.value[V.value.retry_source_event_id],
                onClick: e[9] || (e[9] = (t) => qe(V.value))
              }, {
                default: w(() => [...e[31] || (e[31] = [
                  D("Retry indexing", -1)
                ])]),
                _: 1
              }, 8, ["loading"])) : p("", !0)
            ]),
            n("div", Ft, [
              n("div", Bt, [
                u(l(te), {
                  icon: "tabler:alert-circle",
                  "aria-hidden": "true"
                }),
                n("span", null, "Indexing failed: " + b(V.value.metadata?.error || "This document could not be read."), 1)
              ])
            ])
          ])) : V.value ? (o(), h(l(U), {
            key: V.value.id,
            "kb-id": m.value,
            node: V.value,
            "can-write": l(E),
            "back-label": `Back to ${k.value}`,
            folders: M.value,
            onBack: Oe,
            onUpdated: e[10] || (e[10] = (t) => l(F)()),
            onOrgChanged: e[11] || (e[11] = (t) => {
              R(), l(F)();
            }),
            onDeletePermanent: Ae
          }, null, 8, ["kb-id", "node", "can-write", "back-label", "folders"])) : (o(), _("div", qt, [
            n("div", Ot, [
              n("button", {
                type: "button",
                class: "doc-phone-folder",
                onClick: e[12] || (e[12] = (t) => le.value = !0)
              }, [
                u(l(te), {
                  icon: "tabler:folder-open",
                  "aria-hidden": "true"
                }),
                n("span", null, b(k.value), 1),
                e[33] || (e[33] = n("span", {
                  class: "doc-tools-caret",
                  "aria-hidden": "true"
                }, null, -1))
              ]),
              n("h2", At, b(k.value), 1),
              e[36] || (e[36] = n("span", { class: "doc-grow" }, null, -1)),
              n("div", Pt, [
                u(l(pt), {
                  modelValue: f.value,
                  "onUpdate:modelValue": e[13] || (e[13] = (t) => f.value = t),
                  placeholder: "Search in this library",
                  onKeydown: e[14] || (e[14] = at(he((t) => f.value.trim() ? K.value = !0 : void 0, ["prevent"]), ["enter"]))
                }, null, 8, ["modelValue"])
              ]),
              n("span", zt, [
                u(l(W), {
                  icon: "tabler:search",
                  label: "Search",
                  onClick: e[15] || (e[15] = (t) => K.value = !0)
                })
              ]),
              l(E) ? (o(), _("span", Lt, [
                u(l(Fe), {
                  variant: "ghost",
                  icon: "tabler:upload",
                  small: "",
                  onClick: e[16] || (e[16] = (t) => xe.value = !0)
                }, {
                  default: w(() => [...e[34] || (e[34] = [
                    D("Upload", -1)
                  ])]),
                  _: 1
                })
              ])) : p("", !0),
              l(E) && r.value !== "trash" && r.value !== "failures" ? (o(), h(l(Fe), {
                key: 1,
                icon: "tabler:plus",
                small: "",
                loading: S.value,
                disabled: S.value,
                onClick: e[17] || (e[17] = (t) => Je())
              }, {
                default: w(() => [...e[35] || (e[35] = [
                  D("New", -1)
                ])]),
                _: 1
              }, 8, ["loading", "disabled"])) : p("", !0)
            ]),
            n("div", {
              class: "doc-list",
              role: "table",
              "aria-label": `Documents in ${k.value}`
            }, [
              e[39] || (e[39] = n("div", {
                class: "doc-row doc-row-head",
                role: "row"
              }, [
                n("span"),
                n("span", null, "Name"),
                n("span", { class: "doc-wide" }, "Last change by"),
                n("span", { class: "doc-right" }, "Changed"),
                n("span")
              ], -1)),
              l(ae) && !l(z).length && !y.value.length ? (o(), _("div", Kt, [
                (o(), _(fe, null, me(6, (t) => n("div", {
                  key: t,
                  class: "kd-skel-row"
                })), 64))
              ])) : p("", !0),
              (o(!0), _(fe, null, me(y.value, (t) => (o(), _("div", {
                key: "folder-" + t.id,
                class: "doc-row doc-row-clickable",
                role: "row",
                onClick: (s) => Te(t.id)
              }, [
                u(l(te), {
                  icon: "tabler:folder",
                  class: "doc-row-icon folder",
                  "aria-hidden": "true"
                }),
                n("span", jt, [
                  n("span", Xt, b(t.name), 1)
                ]),
                n("span", Yt, b(t.document_count || 0) + " " + b((t.document_count || 0) === 1 ? "document" : "documents"), 1),
                e[37] || (e[37] = n("span", { class: "doc-right doc-quiet" }, null, -1)),
                n("span", {
                  onClick: he((s) => Qe(s, t), ["stop"])
                }, [
                  u(l(W), {
                    icon: "tabler:dots",
                    label: "More for " + t.name,
                    size: "sm"
                  }, null, 8, ["label"])
                ], 8, Gt)
              ], 8, Wt))), 128)),
              (o(!0), _(fe, null, me(ge.value, (t) => (o(), _("div", {
                key: t.id,
                class: Ne(["doc-row doc-row-clickable", { "is-deleting": !!l(O)[t.id] }]),
                role: "row",
                onClick: (s) => _e(t)
              }, [
                u(l(te), {
                  icon: l(bt)(t),
                  class: "doc-row-icon",
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                n("span", Ht, [
                  n("span", Jt, b(l(ie)(t)), 1),
                  typeof t.metadata?.relative_path == "string" && t.metadata.relative_path ? (o(), _("span", {
                    key: 0,
                    class: "doc-row-path kx-cut",
                    title: t.metadata.relative_path
                  }, b(t.metadata.relative_path), 9, Zt)) : p("", !0),
                  (t.active_editors || 0) > 0 ? (o(), h(l(Ee), {
                    key: 1,
                    severity: "success"
                  }, {
                    default: w(() => [
                      D(b(t.active_editors) + " editing", 1)
                    ]),
                    _: 2
                  }, 1024)) : p("", !0),
                  (t.pending_suggestions || 0) > 0 ? (o(), h(l(Ee), {
                    key: 2,
                    severity: "info"
                  }, {
                    default: w(() => [
                      D(b(t.pending_suggestions) + " new", 1)
                    ]),
                    _: 2
                  }, 1024)) : p("", !0),
                  t.metadata?.status === "failed" ? (o(), h(l(Ee), {
                    key: 3,
                    severity: "danger"
                  }, {
                    default: w(() => [...e[38] || (e[38] = [
                      D("Not readable", -1)
                    ])]),
                    _: 1
                  })) : p("", !0)
                ]),
                n("span", el, [
                  Pe(t).isAgent ? (o(), h(l(te), {
                    key: 0,
                    icon: "tabler:robot",
                    "aria-hidden": "true"
                  })) : p("", !0),
                  D(b(Pe(t).name), 1)
                ]),
                n("span", tl, b(l(yt)(t.updated_at || t.created_at)), 1),
                n("span", {
                  class: "doc-row-acts",
                  onClick: e[18] || (e[18] = he(() => {
                  }, ["stop"]))
                }, [
                  t.retry_source_event_id ? (o(), h(l(W), {
                    key: 0,
                    icon: "tabler:refresh",
                    label: `Retry indexing ${l(ie)(t)}`,
                    size: "sm",
                    spin: !!se.value[t.retry_source_event_id],
                    disabled: !!se.value[t.retry_source_event_id] || !!l(O)[t.id],
                    onClick: (s) => qe(t)
                  }, null, 8, ["label", "spin", "disabled", "onClick"])) : p("", !0),
                  n("span", {
                    onClick: he((s) => Ge(s, t), ["stop"])
                  }, [
                    u(l(W), {
                      icon: "tabler:dots",
                      label: `More for ${l(ie)(t)}`,
                      size: "sm",
                      disabled: !!l(O)[t.id]
                    }, null, 8, ["label", "disabled"])
                  ], 8, ll)
                ])
              ], 10, Qt))), 128)),
              !l(ae) && !l(ne) && !ge.value.length && !y.value.length ? (o(), h(gt, {
                key: 1,
                class: "kd-empty",
                icon: r.value === "trash" ? "tabler:trash" : r.value === "templates" ? "tabler:template" : "tabler:files",
                title: r.value === "failures" ? "No indexing failures" : r.value === "trash" ? "Trash is empty" : r.value === "templates" ? "No templates yet" : l(oe) ? "Documents appear here after indexing." : "No documents yet.",
                hint: r.value === "documents" && l(E) ? "Create a new visual document or upload files to build this library." : "",
                tone: "muted"
              }, null, 8, ["icon", "title", "hint"])) : p("", !0)
            ], 8, Vt),
            l(B) > l(pe) ? (o(), _("div", al, [
              u(l(W), {
                icon: "tabler:chevron-left",
                label: "Previous page",
                size: "sm",
                disabled: !l(be),
                onClick: l(ye)
              }, null, 8, ["disabled", "onClick"]),
              n("span", nl, b(Ie.value) + "–" + b(Me.value) + " of " + b(l(B)), 1),
              u(l(W), {
                icon: "tabler:chevron-right",
                label: "Next page",
                size: "sm",
                disabled: !l(ce),
                onClick: l(ve)
              }, null, 8, ["disabled", "onClick"])
            ])) : p("", !0)
          ]))
        ]),
        _: 1
      }),
      u(_t, {
        open: P.value.open,
        x: P.value.x,
        y: P.value.y,
        items: Ye.value,
        onPick: He,
        onClose: e[19] || (e[19] = (t) => P.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"]),
      l(E) ? (o(), h(l(Ue), {
        key: 5,
        open: xe.value,
        title: "Upload to library",
        icon: "tabler:upload",
        onClose: e[21] || (e[21] = (t) => xe.value = !1)
      }, {
        default: w(() => [
          u(ht, {
            "kb-id": m.value,
            noun: "document",
            onChanged: e[20] || (e[20] = (t) => {
              t && (xe.value = !1), l(F)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"])) : p("", !0),
      u(l(Ue), {
        open: le.value,
        title: "Folders",
        icon: "tabler:folder",
        onClose: e[26] || (e[26] = (t) => le.value = !1)
      }, {
        default: w(() => [
          n("nav", ol, [
            u(l(j), {
              label: "All documents",
              icon: "tabler:files",
              active: r.value === "documents" && !g.value,
              onSelect: e[22] || (e[22] = (t) => ee("documents"))
            }, null, 8, ["active"]),
            (o(!0), _(fe, null, me(M.value, (t) => (o(), h(l(j), {
              key: t.id,
              label: t.name,
              icon: "tabler:folder",
              active: r.value === "documents" && g.value === t.id,
              count: t.document_count,
              onSelect: (s) => Te(t.id)
            }, null, 8, ["label", "active", "count", "onSelect"]))), 128)),
            u(l(j), {
              label: "Templates",
              icon: "tabler:template",
              active: r.value === "templates",
              count: l(L).templates,
              onSelect: e[23] || (e[23] = (t) => ee("templates"))
            }, null, 8, ["active", "count"]),
            u(l(j), {
              label: "Trash",
              icon: "tabler:trash",
              active: r.value === "trash",
              count: l(L).trash,
              onSelect: e[24] || (e[24] = (t) => ee("trash"))
            }, null, 8, ["active", "count"]),
            u(l(j), {
              label: "Indexing failures",
              icon: "tabler:alert-triangle",
              active: r.value === "failures",
              onSelect: e[25] || (e[25] = (t) => ee("failures"))
            }, null, 8, ["active"])
          ])
        ]),
        _: 1
      }, 8, ["open"]),
      u(l(Ue), {
        open: !!H.value,
        title: "Move to folder",
        icon: "tabler:folder-symlink",
        onClose: e[28] || (e[28] = (t) => H.value = null)
      }, {
        default: w(() => [
          H.value ? (o(), _("div", sl, [
            n("button", {
              type: "button",
              class: Ne(["kx-rail-item", { on: !H.value.folder_id }]),
              onClick: e[27] || (e[27] = (t) => ke(H.value, { folder_id: "" }))
            }, [
              u(l(te), {
                icon: "tabler:files",
                "aria-hidden": "true"
              }),
              e[40] || (e[40] = n("span", null, "No folder (Library root)", -1))
            ], 2),
            (o(!0), _(fe, null, me(M.value, (t) => (o(), _("button", {
              key: t.id,
              type: "button",
              class: Ne(["kx-rail-item", { on: H.value.folder_id === t.id }]),
              onClick: (s) => ke(H.value, { folder_id: t.id })
            }, [
              u(l(te), {
                icon: "tabler:folder",
                "aria-hidden": "true"
              }),
              n("span", rl, b(t.name), 1)
            ], 10, il))), 128))
          ])) : p("", !0)
        ]),
        _: 1
      }, 8, ["open"]),
      l(E) ? (o(), h(l(wt), {
        key: 6,
        open: !!A.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: A.value ? l(ie)(A.value) : "",
        "confirm-label": "Delete",
        busy: Xe.value,
        onCancel: e[29] || (e[29] = (t) => A.value = null),
        onConfirm: et
      }, {
        default: w(() => [
          e[41] || (e[41] = D(" Remove ", -1)),
          n("strong", null, b(A.value ? l(ie)(A.value) : ""), 1),
          e[42] || (e[42] = D(" permanently from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : p("", !0)
    ]));
  }
}), bl = {
  rootComponent: ul
};
export {
  bl as mountConfig
};
