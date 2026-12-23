import { ref as f, computed as I, onBeforeUnmount as qe, watch as De, defineComponent as Ee, openBlock as o, createElementBlock as g, createElementVNode as n, createTextVNode as T, toDisplayString as c, createCommentVNode as m, renderSlot as Xe, createBlock as C, Transition as lt, withCtx as x, withModifiers as pe, normalizeClass as $e, createVNode as u, unref as l, defineAsyncComponent as at, onMounted as nt, withKeys as ot, Fragment as fe, renderList as me, withDirectives as st, vModelText as it } from "vue";
import { Icon as ee } from "@iconify/vue";
import { api as te, host as Ve, loadByTagName as rt } from "@wippy-fe/proxy";
import { u as ut, a as dt } from "./wc-runtime-CuuaQDIp.js";
import { s as ct, E as We, i as je, f as vt, c as ft, _ as K, u as mt, n as ue, a as we, b as pt, d as bt, e as yt, g as kt, h as gt, j as Le, k as ht } from "./AddPanel.vue_vue_type_script_setup_true_lang-ClMHSbCZ.js";
import { d as _t, _ as Fe, r as wt } from "./StatusPill.vue_vue_type_script_setup_true_lang-DiP6qyJ8.js";
import { _ as Ce } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const $t = 400;
function Ct(s, N = {}) {
  const S = f(!1), h = f(""), v = f(""), L = f(!1), y = f([]), V = f({ templates: 0, trash: 0 }), R = f(0), d = f(50), w = f(0), M = I(() => Math.max(1, Math.ceil(w.value / d.value))), H = I(() => R.value > 0), Q = I(() => R.value < M.value - 1), D = f({}), ne = 2e4, B = /* @__PURE__ */ new Map(), oe = /* @__PURE__ */ new Map();
  function se(r) {
    const p = { ...D.value };
    delete p[r], D.value = p;
    const _ = B.get(r);
    _ && (clearTimeout(_), B.delete(r)), oe.delete(r);
  }
  const ie = y;
  function Ie(r) {
    return ie.value.find((p) => p.id === r);
  }
  let W = 0, A = !1;
  async function j() {
    const r = s();
    if (!r || A) return;
    const p = ++W;
    S.value = !0, h.value = "";
    try {
      const _ = R.value * d.value, $ = N.includeIndexing ? "&include_indexing=true" : "", k = N.scope?.(), ge = N.folderId?.() || "", Me = k === "documents" && ge ? `&folder_id=${encodeURIComponent(ge)}` : "", Be = k ? `scope=${k}${Me}` : "node_type=document", { data: b } = await te.get(`/api/v1/kb10/${r}/browse?${Be}&limit=${d.value}&offset=${_}${$}`);
      if (p !== W || s() !== r) return;
      if (!b?.success) {
        h.value = b?.error && je(b.error) ? We : b?.error || "Could not load contents";
        return;
      }
      return y.value = b.nodes || [], w.value = Number(b.total) || 0, b.scope_counts && typeof b.scope_counts == "object" && (V.value = {
        templates: Number(b.scope_counts.templates) || 0,
        trash: Number(b.scope_counts.trash) || 0
      }), v.value = vt(b.pending_source), L.value = b.pending_source?.retrying === !0, !0;
    } catch (_) {
      if (p !== W) return;
      const $ = _?.response?.data?.error || _?.message || "could not load contents";
      h.value = je($) ? We : $, Ve.handleError(_?.response?.status === 401 ? "auth-expired" : "other", _);
    } finally {
      p === W && (S.value = !1);
    }
  }
  function F(r) {
    const p = Math.max(0, Math.min(r, M.value - 1));
    p !== R.value && (R.value = p, ve(), j());
  }
  function Se() {
    Q.value && F(R.value + 1);
  }
  function de() {
    H.value && F(R.value - 1);
  }
  async function xe(r) {
    const p = s();
    if (!p || D.value[r.id]) return !1;
    const _ = ft(r);
    oe.set(r.id, { kbId: p, scope: N.scope?.() }), D.value = { ...D.value, [r.id]: !0 };
    let $ = !1;
    try {
      const { data: k } = await te.delete(`/api/v1/knowledge/${p}/content`, { data: _ });
      k?.success ? ($ = !0, h.value = "Delete queued. The row clears once indexing catches up.") : h.value = k?.error || "could not queue delete";
    } catch (k) {
      h.value = k?.response?.data?.error || k?.message || "could not queue delete", Ve.handleError(k?.response?.status === 401 ? "auth-expired" : "other", k);
    } finally {
      if (!$)
        se(r.id);
      else {
        const k = r.id;
        B.set(k, setTimeout(() => {
          D.value[k] && (se(k), h.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, ne));
      }
    }
    return $;
  }
  function be() {
    const r = Object.keys(D.value);
    if (r.length === 0) return;
    const p = new Set(y.value.map(($) => $.id)), _ = r.filter(($) => {
      const k = oe.get($);
      return k?.kbId === s() && k.scope === N.scope?.() && !p.has($);
    });
    if (_.length) {
      for (const $ of _) se($);
      Object.keys(D.value).length || (h.value = ""), N.onChanged?.();
    }
  }
  let q, ye = !1, ce = !1;
  function ve() {
    q !== void 0 && clearTimeout(q), q = void 0, ce = !1;
  }
  function ke() {
    if (!(!s() || A)) {
      if (ye) {
        ce = !0;
        return;
      }
      q === void 0 && (q = setTimeout(async () => {
        q = void 0, ye = !0;
        try {
          await j() && be();
        } finally {
          ye = !1;
          const r = ce;
          ce = !1, r && ke();
        }
      }, $t));
    }
  }
  function U() {
    A = !0, ve(), W++, S.value = !1, B.forEach((r) => clearTimeout(r)), B.clear(), oe.clear(), D.value = {};
  }
  let J = null, E = 0;
  function Te(r) {
    const p = ++E;
    if (A = !1, J && (J(), J = null), !r) return;
    const _ = ct(
      r,
      () => {
        p === E && ke();
      },
      () => {
        p === E && U();
      }
    );
    if (p !== E) {
      _ && _();
      return;
    }
    J = _;
  }
  return qe(() => {
    E++, ve(), W++, J && J(), B.forEach((r) => clearTimeout(r)), B.clear();
  }), De([s, () => N.scope?.(), () => N.folderId?.()], ([r], [p]) => {
    ve(), R.value = 0, w.value = 0, y.value = [], v.value = "", L.value = !1, r !== p && Te(r), j();
  }, { immediate: !0 }), {
    loading: S,
    notice: h,
    indexingNotice: v,
    indexingRetrying: L,
    nodes: y,
    documents: ie,
    deleting: D,
    scopeCounts: V,
    load: j,
    reload: j,
    remove: xe,
    findDoc: Ie,
    page: R,
    pageSize: d,
    total: w,
    pageCount: M,
    hasPrev: H,
    hasNext: Q,
    next: Se,
    prev: de,
    goToPage: F,
    scheduleRefresh: ke
  };
}
const xt = { class: "kx-railhead" }, Tt = { class: "kx-railhead-title" }, Nt = { key: 0 }, Rt = { class: "kx-railhead-acts" }, Dt = /* @__PURE__ */ Ee({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(s) {
    return (N, S) => (o(), g("div", xt, [
      n("span", Tt, [
        T(c(s.title), 1),
        s.count !== void 0 ? (o(), g("b", Nt, c(s.count), 1)) : m("", !0)
      ]),
      n("div", Rt, [
        Xe(N.$slots, "actions")
      ])
    ]));
  }
}), Et = ["aria-label"], It = { class: "kx-modal-h" }, St = { class: "kx-modal-h-ico" }, Mt = { class: "kx-modal-h-text" }, Bt = { class: "kx-modal-h-title" }, Ut = {
  key: 0,
  class: "kx-modal-h-sub"
}, Lt = { class: "kx-modal-body" }, Ft = { class: "kx-modal-foot" }, qt = /* @__PURE__ */ Ee({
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
  setup(s, { emit: N }) {
    const S = s, h = N;
    function v(L) {
      L.key === "Escape" && !S.busy && h("cancel");
    }
    return De(() => S.open, (L) => {
      L ? window.addEventListener("keydown", v) : window.removeEventListener("keydown", v);
    }), qe(() => window.removeEventListener("keydown", v)), (L, y) => (o(), C(lt, { name: "kx-modal" }, {
      default: x(() => [
        s.open ? (o(), g("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: y[3] || (y[3] = pe((V) => !s.busy && h("cancel"), ["self"]))
        }, [
          n("div", {
            class: $e(["kx-modal", { danger: s.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": s.title
          }, [
            n("div", It, [
              n("span", St, [
                u(l(ee), {
                  icon: s.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              n("span", Mt, [
                n("span", Bt, c(s.title), 1),
                s.subtitle ? (o(), g("span", Ut, c(s.subtitle), 1)) : m("", !0)
              ]),
              u(K, {
                icon: "tabler:x",
                label: "Close",
                disabled: s.busy,
                onClick: y[0] || (y[0] = (V) => h("cancel"))
              }, null, 8, ["disabled"])
            ]),
            n("div", Lt, [
              Xe(L.$slots, "default")
            ]),
            n("div", Ft, [
              u(Ce, {
                variant: "ghost",
                disabled: s.busy,
                onClick: y[1] || (y[1] = (V) => h("cancel"))
              }, {
                default: x(() => [
                  T(c(s.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              u(Ce, {
                variant: s.danger ? "danger" : "primary",
                loading: s.busy,
                disabled: s.busy,
                onClick: y[2] || (y[2] = (V) => h("confirm"))
              }, {
                default: x(() => [
                  T(c(s.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, Et)
        ])) : m("", !0)
      ]),
      _: 3
    }));
  }
}), Ot = ["aria-current"], At = { class: "kx-cut" }, Pt = {
  key: 1,
  class: "kx-rail-count"
}, G = /* @__PURE__ */ Ee({
  __name: "RailItem",
  props: {
    label: {},
    icon: {},
    active: { type: Boolean },
    count: {}
  },
  emits: ["select"],
  setup(s, { emit: N }) {
    const S = N;
    return (h, v) => (o(), g("button", {
      type: "button",
      class: $e(["kx-rail-item", { on: s.active }]),
      "aria-current": s.active ? "page" : void 0,
      onClick: v[0] || (v[0] = (L) => S("select"))
    }, [
      s.icon ? (o(), C(l(ee), {
        key: 0,
        icon: s.icon,
        "aria-hidden": "true"
      }, null, 8, ["icon"])) : m("", !0),
      n("span", At, c(s.label), 1),
      typeof s.count == "number" && s.count > 0 ? (o(), g("span", Pt, c(s.count), 1)) : m("", !0)
    ], 10, Ot));
  }
}), zt = { class: "kb-page kd" }, Kt = { class: "kx-rail-body" }, Vt = {
  class: "kx-rail-nav",
  "aria-label": "Library folders"
}, Wt = {
  key: 0,
  class: "kx-main-scroll kd-main"
}, jt = {
  key: 1,
  class: "doc-shell"
}, Xt = { class: "doc-bar" }, Yt = { class: "doc-bar-title kx-cut" }, Gt = { class: "doc-prose" }, Ht = {
  class: "doc-alert err",
  role: "status"
}, Qt = {
  key: 3,
  class: "doc-shell"
}, Jt = { class: "doc-bar" }, Zt = { class: "doc-bar-title doc-wide" }, el = { class: "doc-wide doc-bar-search" }, tl = { class: "doc-phone" }, ll = {
  key: 0,
  class: "doc-wide"
}, al = ["aria-label"], nl = {
  key: 0,
  class: "kd-list-skel"
}, ol = ["onClick"], sl = { class: "doc-row-name" }, il = { class: "kx-cut" }, rl = { class: "doc-wide doc-quiet kx-cut" }, ul = ["onClick"], dl = ["onClick"], cl = { class: "doc-row-name" }, vl = { class: "kx-cut" }, fl = ["title"], ml = { class: "doc-wide doc-quiet kx-cut doc-row-by" }, pl = { class: "doc-right doc-quiet" }, bl = ["onClick"], yl = {
  key: 0,
  class: "kd-pager"
}, kl = { class: "kd-pager-label" }, gl = {
  class: "kx-rail-nav",
  "aria-label": "Folders"
}, hl = {
  key: 0,
  class: "doc-move-list"
}, _l = ["onClick"], wl = { class: "kx-cut" }, $l = /* @__PURE__ */ Ee({
  __name: "KbDocument",
  setup(s) {
    const N = at(() => import("./TiptapDocWorkspace-B-8VxeaH.js")), S = ut(), h = dt(), v = I(() => S.value.config?.kb_id || ""), L = I(() => S.value.config?.route || "");
    let y = "", V = !1, R = 0;
    const d = f("documents"), w = f(""), M = f([]), H = f(!1), Q = f(""), D = f(!1), ne = f(!1), B = f(!1), {
      loading: oe,
      notice: se,
      indexingNotice: ie,
      indexingRetrying: Ie,
      documents: W,
      deleting: A,
      scopeCounts: j,
      scheduleRefresh: F,
      remove: Se,
      findDoc: de,
      page: xe,
      pageSize: be,
      total: q,
      hasPrev: ye,
      hasNext: ce,
      next: ve,
      prev: ke
    } = Ct(() => v.value, {
      includeIndexing: !0,
      scope: () => d.value,
      folderId: () => w.value
    }), { canWrite: U, error: J } = mt(() => v.value);
    async function E() {
      const a = v.value;
      if (!a) {
        M.value = [];
        return;
      }
      try {
        const { data: e } = await te.get(`/api/v1/kb10/${encodeURIComponent(a)}/folders`);
        if (a !== v.value) return;
        e?.success && Array.isArray(e.folders) && (M.value = e.folders);
      } catch {
      }
    }
    async function Te() {
      const a = v.value, e = Q.value.trim();
      if (!(!a || !e || D.value)) {
        D.value = !0;
        try {
          const { data: t } = await te.post(`/api/v1/kb10/${encodeURIComponent(a)}/folders`, {
            name: e,
            parent_id: w.value || void 0
          });
          t?.success && t.folder && (Q.value = "", H.value = !1, await E());
        } finally {
          D.value = !1;
        }
      }
    }
    async function r(a) {
      const e = v.value;
      if (e)
        try {
          const { data: t } = await te.delete(`/api/v1/kb10/${encodeURIComponent(e)}/folders/${encodeURIComponent(a.id)}`);
          t?.success && (w.value === a.id && (w.value = ""), await E(), F());
        } catch {
        }
    }
    const p = I(() => M.value.find((a) => a.id === w.value) || null), _ = I(() => d.value !== "documents" ? [] : M.value.filter((a) => (a.parent_id || "") === w.value)), $ = I(() => d.value === "templates" ? "Templates" : d.value === "trash" ? "Trash" : d.value === "failures" ? "Indexing failures" : p.value ? p.value.name : "All documents"), k = f(""), ge = I(() => {
      const a = k.value.trim().toLowerCase();
      return a ? W.value.filter((e) => ue(e).toLowerCase().includes(a)) : W.value;
    }), Me = I(() => q.value === 0 ? 0 : xe.value * be.value + 1), Be = I(() => Math.min((xe.value + 1) * be.value, q.value)), b = f(""), O = f(null), X = I(() => !b.value || A.value[b.value] ? null : de(b.value) || (O.value?.id === b.value ? O.value : null)), Ne = f(!1), Y = f(!1), P = f(null), Ye = I(() => !!P.value && !!A.value[P.value.id]), le = f(""), re = f({}), Z = f(null), z = f({
      open: !1,
      x: 0,
      y: 0,
      node: null,
      folder: null
    }), Ge = I(() => {
      if (z.value.folder) {
        const t = [{ id: "open-folder", label: "Open folder", icon: "tabler:folder-open" }];
        return U.value && t.push({ id: "delete-folder", label: "Delete folder", icon: "tabler:trash", danger: !0 }), t;
      }
      const a = z.value.node;
      if (!a) return [];
      const e = [{ id: "open", label: "Open", icon: "tabler:arrow-right" }];
      return U.value && (e.push({ id: "sep1", divider: !0 }), M.value.length > 0 && !a.trashed_at && e.push({ id: "move", label: "Move to folder…", icon: "tabler:folder-symlink" }), a.trashed_at || e.push({
        id: "template",
        label: a.is_template ? "Remove from templates" : "Save as template",
        icon: "tabler:template"
      }), e.push({ id: "sep2", divider: !0 }), a.trashed_at ? (e.push({ id: "restore-trash", label: "Restore from Trash", icon: "tabler:restore" }), e.push({ id: "delete", label: "Delete permanently", icon: "tabler:trash", danger: !0 })) : (e.push({ id: "trash", label: "Move to Trash", icon: "tabler:trash", danger: !0 }), e.push({ id: "delete", label: "Delete permanently", icon: "tabler:trash-x", danger: !0 }))), e;
    });
    function He(a, e) {
      const i = a?.currentTarget?.getBoundingClientRect();
      z.value = { open: !0, x: i ? i.right : a?.clientX ?? 240, y: i ? i.bottom + 4 : a?.clientY ?? 140, node: e, folder: null };
    }
    function Qe(a, e) {
      const i = a?.currentTarget?.getBoundingClientRect();
      z.value = { open: !0, x: i ? i.right : a?.clientX ?? 240, y: i ? i.bottom + 4 : a?.clientY ?? 140, node: null, folder: e };
    }
    async function he(a, e) {
      const t = v.value;
      if (t)
        try {
          const { data: i } = await te.patch(
            `/api/v1/kb10/${encodeURIComponent(t)}/documents/${encodeURIComponent(a.id)}/org`,
            e
          );
          i?.success && (Z.value = null, await E(), F());
        } catch {
        }
    }
    async function Je(a) {
      if (z.value.folder) {
        const t = z.value.folder;
        a === "open-folder" ? Re(t.id) : a === "delete-folder" && await r(t);
        return;
      }
      const e = z.value.node;
      e && (a === "open" ? _e(e) : a === "move" ? Z.value = e : a === "template" ? await he(e, { is_template: !e.is_template }) : a === "trash" ? await he(e, { trash: !0 }) : a === "restore-trash" ? await he(e, { restore: !0 }) : a === "delete" && Pe(e));
    }
    async function Ze(a) {
      const e = v.value;
      if (!(!e || !U.value || B.value)) {
        B.value = !0;
        try {
          const { data: t } = await te.post(`/api/v1/kb10/${encodeURIComponent(e)}/documents`, {
            title: "Untitled document",
            content: `# Untitled document

`,
            folder_id: d.value === "documents" && w.value ? w.value : void 0,
            is_template: d.value === "templates",
            template_id: a
          });
          if (t?.success && t.document) {
            const i = {
              id: t.document.id,
              node_type: "document",
              content_type: t.document.content_type || "text/markdown",
              content: t.document.content || "",
              metadata: t.document.metadata || { title: t.document.title },
              folder_id: t.document.folder_id || null,
              is_template: !!t.document.is_template
            };
            O.value = i, _e(i), await E(), F();
          }
        } finally {
          B.value = !1;
        }
      }
    }
    async function Oe(a) {
      const e = v.value, t = a.retry_source_event_id;
      if (!(!e || !t || re.value[t])) {
        re.value[t] = !0, le.value = "";
        try {
          const { data: i } = await te.post(`/api/v1/knowledge/${encodeURIComponent(e)}/retry-source`, {
            node_id: a.id,
            failed_event_id: t
          });
          if (e !== v.value) return;
          if (!i?.success) throw new Error(i?.error || "Could not retry indexing");
          le.value = "Indexing retry requested.", F();
        } catch (i) {
          if (e !== v.value) return;
          le.value = i?.response?.data?.error || i?.message || "Could not retry indexing";
        } finally {
          e === v.value && delete re.value[t];
        }
      }
    }
    function _e(a) {
      if (A.value[a.id]) return;
      Y.value = !1;
      const e = b.value !== a.id;
      b.value = a.id, e && !V && (y = a.id, h("navigate", a.id));
    }
    function Ae() {
      b.value = "", O.value = null, y && (y = "", h("navigate", "")), E(), F();
    }
    function et(a) {
      const e = de(a);
      e && (_e(e), Y.value = !1);
    }
    function ae(a) {
      R++, Y.value = !1, le.value = "", b.value = "", O.value = null, ne.value = !1, k.value = "", w.value = "", d.value = a, y && (y = "", h("navigate", ""));
    }
    function Re(a) {
      R++, Y.value = !1, le.value = "", b.value = "", O.value = null, ne.value = !1, k.value = "", d.value = "documents", w.value = a, y && (y = "", h("navigate", ""));
    }
    function Pe(a) {
      P.value = a;
    }
    async function tt() {
      const a = P.value;
      if (!a) return;
      await Se(a) && (b.value === a.id && (b.value = ""), O.value?.id === a.id && (O.value = null), y === a.id && (R++, y = "", h("navigate", "")), P.value = null, await E());
    }
    function ze(a) {
      return a.last_editor_kind === "agent" ? { name: a.last_editor_name || "Agent", isAgent: !0 } : a.last_editor_name ? { name: a.last_editor_name, isAgent: !1 } : a.metadata?.source === "editor" ? { name: "Edited", isAgent: !1 } : { name: "Imported", isAgent: !1 };
    }
    function Ke(a) {
      a.key === "Escape" && Y.value && (Y.value = !1);
    }
    return nt(() => {
      window.addEventListener("keydown", Ke), rt("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), qe(() => {
      R++, window.removeEventListener("keydown", Ke);
    }), De(v, () => {
      b.value = "", O.value = null, w.value = "", le.value = "", re.value = {}, E();
    }, { immediate: !0 }), De([v, L], async ([a, e]) => {
      y = e;
      const t = ++R;
      if (O.value?.id !== e && (O.value = null), !a || !e || e === b.value) return;
      let i = de(e);
      if (!i)
        try {
          const { data: Ue } = await te.get(`/api/v1/kb10/${a}/browse?node_id=${encodeURIComponent(e)}`);
          if (t !== R || Ue?.node?.node_type !== "document" || Ue.node.parent_id) return;
          i = Ue.node;
        } catch {
          return;
        }
      i.metadata?.status === "failed" && (d.value = "failures"), O.value = de(i.id) ? null : i, V = !0;
      try {
        _e(i);
      } finally {
        V = !1;
      }
    }, { immediate: !0 }), (a, e) => (o(), g("div", zt, [
      l(J) ? (o(), C(l(we), {
        key: 0,
        class: "kd-notice"
      }, {
        default: x(() => [
          T(c(l(J)), 1)
        ]),
        _: 1
      })) : m("", !0),
      l(se) ? (o(), C(l(we), {
        key: 1,
        class: "kd-notice"
      }, {
        default: x(() => [
          T(c(l(se)), 1)
        ]),
        _: 1
      })) : m("", !0),
      l(ie) ? (o(), C(l(we), {
        key: 2,
        class: "kd-notice",
        role: "status"
      }, {
        default: x(() => [
          T(c(l(ie)), 1)
        ]),
        _: 1
      })) : m("", !0),
      l(ie) && l(Ie) ? (o(), C(l(we), {
        key: 3,
        class: "kd-notice",
        role: "status"
      }, {
        default: x(() => [...e[30] || (e[30] = [
          T("Work is delayed and will retry automatically.", -1)
        ])]),
        _: 1
      })) : m("", !0),
      le.value ? (o(), C(l(we), {
        key: 4,
        class: "kd-notice",
        role: "status"
      }, {
        default: x(() => [
          T(c(le.value), 1)
        ]),
        _: 1
      })) : m("", !0),
      u(l(pt), null, {
        rail: x(() => [
          u(l(Dt), {
            title: "Folders",
            count: l(q)
          }, {
            actions: x(() => [
              l(U) ? (o(), C(l(K), {
                key: 0,
                icon: "tabler:folder-plus",
                label: "New folder",
                size: "sm",
                active: H.value,
                onClick: e[0] || (e[0] = (t) => H.value = !H.value)
              }, null, 8, ["active"])) : m("", !0)
            ]),
            _: 1
          }, 8, ["count"]),
          H.value && l(U) ? (o(), g("form", {
            key: 0,
            class: "kd-new-folder",
            onSubmit: pe(Te, ["prevent"])
          }, [
            st(n("input", {
              "onUpdate:modelValue": e[1] || (e[1] = (t) => Q.value = t),
              class: "kd-new-folder-input",
              type: "text",
              placeholder: "Folder name…",
              "aria-label": "New folder name",
              autofocus: ""
            }, null, 512), [
              [it, Q.value]
            ]),
            u(l(K), {
              icon: "tabler:check",
              label: "Create folder",
              size: "sm",
              disabled: !Q.value.trim() || D.value,
              onClick: Te
            }, null, 8, ["disabled"]),
            u(l(K), {
              icon: "tabler:x",
              label: "Cancel",
              size: "sm",
              onClick: e[2] || (e[2] = (t) => {
                H.value = !1, Q.value = "";
              })
            })
          ], 32)) : m("", !0),
          n("div", Kt, [
            n("nav", Vt, [
              u(l(G), {
                label: "All documents",
                icon: "tabler:files",
                active: d.value === "documents" && !w.value,
                onSelect: e[3] || (e[3] = (t) => ae("documents"))
              }, null, 8, ["active"]),
              (o(!0), g(fe, null, me(M.value, (t) => (o(), C(l(G), {
                key: t.id,
                label: t.name,
                icon: w.value === t.id && d.value === "documents" ? "tabler:folder-open" : "tabler:folder",
                active: d.value === "documents" && w.value === t.id,
                count: t.document_count,
                onSelect: (i) => Re(t.id)
              }, null, 8, ["label", "icon", "active", "count", "onSelect"]))), 128)),
              u(l(G), {
                label: "Templates",
                icon: "tabler:template",
                active: d.value === "templates",
                count: l(j).templates,
                onSelect: e[4] || (e[4] = (t) => ae("templates"))
              }, null, 8, ["active", "count"]),
              u(l(G), {
                label: "Trash",
                icon: "tabler:trash",
                active: d.value === "trash",
                count: l(j).trash,
                onSelect: e[5] || (e[5] = (t) => ae("trash"))
              }, null, 8, ["active", "count"]),
              u(l(G), {
                label: "Indexing failures",
                icon: "tabler:alert-triangle",
                active: d.value === "failures",
                onSelect: e[6] || (e[6] = (t) => ae("failures"))
              }, null, 8, ["active"])
            ])
          ])
        ]),
        default: x(() => [
          Y.value ? (o(), g("div", Wt, [
            u(l(bt), {
              "kb-id": v.value,
              layout: "panel",
              ask: "",
              onOpen: e[7] || (e[7] = (t) => t.parent_id && et(t.parent_id)),
              onClose: e[8] || (e[8] = (t) => Y.value = !1)
            }, null, 8, ["kb-id"])
          ])) : X.value && X.value.metadata?.status === "failed" ? (o(), g("div", jt, [
            n("div", Xt, [
              u(l(K), {
                icon: "tabler:arrow-left",
                label: `Back to ${$.value}`,
                onClick: Ae
              }, null, 8, ["label"]),
              n("h2", Yt, c(l(ue)(X.value)), 1),
              e[32] || (e[32] = n("span", { class: "doc-grow" }, null, -1)),
              X.value.retry_source_event_id ? (o(), C(l(Ce), {
                key: 0,
                small: "",
                icon: "tabler:refresh",
                loading: !!re.value[X.value.retry_source_event_id],
                onClick: e[9] || (e[9] = (t) => Oe(X.value))
              }, {
                default: x(() => [...e[31] || (e[31] = [
                  T("Retry indexing", -1)
                ])]),
                _: 1
              }, 8, ["loading"])) : m("", !0)
            ]),
            n("div", Gt, [
              n("div", Ht, [
                u(l(ee), {
                  icon: "tabler:alert-circle",
                  "aria-hidden": "true"
                }),
                n("span", null, "Indexing failed: " + c(X.value.metadata?.error || "This document could not be read."), 1)
              ])
            ])
          ])) : X.value ? (o(), C(l(N), {
            key: X.value.id,
            "kb-id": v.value,
            node: X.value,
            "can-write": l(U),
            "back-label": `Back to ${$.value}`,
            folders: M.value,
            onBack: Ae,
            onUpdated: e[10] || (e[10] = (t) => l(F)()),
            onOrgChanged: e[11] || (e[11] = (t) => {
              E(), l(F)();
            }),
            onDeletePermanent: Pe
          }, null, 8, ["kb-id", "node", "can-write", "back-label", "folders"])) : (o(), g("div", Qt, [
            n("div", Jt, [
              n("button", {
                type: "button",
                class: "doc-phone-folder",
                onClick: e[12] || (e[12] = (t) => ne.value = !0)
              }, [
                u(l(ee), {
                  icon: "tabler:folder-open",
                  "aria-hidden": "true"
                }),
                n("span", null, c($.value), 1),
                e[33] || (e[33] = n("span", {
                  class: "doc-tools-caret",
                  "aria-hidden": "true"
                }, null, -1))
              ]),
              n("h2", Zt, c($.value), 1),
              e[36] || (e[36] = n("span", { class: "doc-grow" }, null, -1)),
              n("div", el, [
                u(l(yt), {
                  modelValue: k.value,
                  "onUpdate:modelValue": e[13] || (e[13] = (t) => k.value = t),
                  placeholder: "Search in this library",
                  onKeydown: e[14] || (e[14] = ot(pe((t) => k.value.trim() ? Y.value = !0 : void 0, ["prevent"]), ["enter"]))
                }, null, 8, ["modelValue"])
              ]),
              n("span", tl, [
                u(l(K), {
                  icon: "tabler:search",
                  label: "Search",
                  onClick: e[15] || (e[15] = (t) => Y.value = !0)
                })
              ]),
              l(U) ? (o(), g("span", ll, [
                u(l(Ce), {
                  variant: "ghost",
                  icon: "tabler:upload",
                  small: "",
                  onClick: e[16] || (e[16] = (t) => Ne.value = !0)
                }, {
                  default: x(() => [...e[34] || (e[34] = [
                    T("Upload", -1)
                  ])]),
                  _: 1
                })
              ])) : m("", !0),
              l(U) && d.value !== "trash" && d.value !== "failures" ? (o(), C(l(Ce), {
                key: 1,
                icon: "tabler:plus",
                small: "",
                loading: B.value,
                disabled: B.value,
                onClick: e[17] || (e[17] = (t) => Ze())
              }, {
                default: x(() => [...e[35] || (e[35] = [
                  T("New", -1)
                ])]),
                _: 1
              }, 8, ["loading", "disabled"])) : m("", !0)
            ]),
            n("div", {
              class: "doc-list",
              role: "table",
              "aria-label": `Documents in ${$.value}`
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
              l(oe) && !l(W).length && !_.value.length ? (o(), g("div", nl, [
                (o(), g(fe, null, me(6, (t) => n("div", {
                  key: t,
                  class: "kd-skel-row"
                })), 64))
              ])) : m("", !0),
              (o(!0), g(fe, null, me(_.value, (t) => (o(), g("div", {
                key: "folder-" + t.id,
                class: "doc-row doc-row-clickable",
                role: "row",
                onClick: (i) => Re(t.id)
              }, [
                u(l(ee), {
                  icon: "tabler:folder",
                  class: "doc-row-icon folder",
                  "aria-hidden": "true"
                }),
                n("span", sl, [
                  n("span", il, c(t.name), 1)
                ]),
                n("span", rl, c(t.document_count || 0) + " " + c((t.document_count || 0) === 1 ? "document" : "documents"), 1),
                e[37] || (e[37] = n("span", { class: "doc-right doc-quiet" }, null, -1)),
                n("span", {
                  onClick: pe((i) => Qe(i, t), ["stop"])
                }, [
                  u(l(K), {
                    icon: "tabler:dots",
                    label: "More for " + t.name,
                    size: "sm"
                  }, null, 8, ["label"])
                ], 8, ul)
              ], 8, ol))), 128)),
              (o(!0), g(fe, null, me(ge.value, (t) => (o(), g("div", {
                key: t.id,
                class: $e(["doc-row doc-row-clickable", { "is-deleting": !!l(A)[t.id] }]),
                role: "row",
                onClick: (i) => _e(t)
              }, [
                u(l(ee), {
                  icon: l(_t)(t),
                  class: "doc-row-icon",
                  "aria-hidden": "true"
                }, null, 8, ["icon"]),
                n("span", cl, [
                  n("span", vl, c(l(ue)(t)), 1),
                  typeof t.metadata?.relative_path == "string" && t.metadata.relative_path ? (o(), g("span", {
                    key: 0,
                    class: "doc-row-path kx-cut",
                    title: t.metadata.relative_path
                  }, c(t.metadata.relative_path), 9, fl)) : m("", !0),
                  (t.active_editors || 0) > 0 ? (o(), C(l(Fe), {
                    key: 1,
                    severity: "success"
                  }, {
                    default: x(() => [
                      T(c(t.active_editors) + " editing", 1)
                    ]),
                    _: 2
                  }, 1024)) : m("", !0),
                  (t.pending_suggestions || 0) > 0 ? (o(), C(l(Fe), {
                    key: 2,
                    severity: "info"
                  }, {
                    default: x(() => [
                      T(c(t.pending_suggestions) + " new", 1)
                    ]),
                    _: 2
                  }, 1024)) : m("", !0),
                  t.metadata?.status === "failed" ? (o(), C(l(Fe), {
                    key: 3,
                    severity: "danger"
                  }, {
                    default: x(() => [...e[38] || (e[38] = [
                      T("Not readable", -1)
                    ])]),
                    _: 1
                  })) : m("", !0)
                ]),
                n("span", ml, [
                  ze(t).isAgent ? (o(), C(l(ee), {
                    key: 0,
                    icon: "tabler:robot",
                    "aria-hidden": "true"
                  })) : m("", !0),
                  T(c(ze(t).name), 1)
                ]),
                n("span", pl, c(l(wt)(t.updated_at || t.created_at)), 1),
                n("span", {
                  class: "doc-row-acts",
                  onClick: e[18] || (e[18] = pe(() => {
                  }, ["stop"]))
                }, [
                  t.retry_source_event_id ? (o(), C(l(K), {
                    key: 0,
                    icon: "tabler:refresh",
                    label: `Retry indexing ${l(ue)(t)}`,
                    size: "sm",
                    spin: !!re.value[t.retry_source_event_id],
                    disabled: !!re.value[t.retry_source_event_id] || !!l(A)[t.id],
                    onClick: (i) => Oe(t)
                  }, null, 8, ["label", "spin", "disabled", "onClick"])) : m("", !0),
                  n("span", {
                    onClick: pe((i) => He(i, t), ["stop"])
                  }, [
                    u(l(K), {
                      icon: "tabler:dots",
                      label: `More for ${l(ue)(t)}`,
                      size: "sm",
                      disabled: !!l(A)[t.id]
                    }, null, 8, ["label", "disabled"])
                  ], 8, bl)
                ])
              ], 10, dl))), 128)),
              !l(oe) && !l(se) && !ge.value.length && !_.value.length ? (o(), C(kt, {
                key: 1,
                class: "kd-empty",
                icon: d.value === "trash" ? "tabler:trash" : d.value === "templates" ? "tabler:template" : "tabler:files",
                title: d.value === "failures" ? "No indexing failures" : d.value === "trash" ? "Trash is empty" : d.value === "templates" ? "No templates yet" : l(ie) ? "Documents appear here after indexing." : "No documents yet.",
                hint: d.value === "documents" && l(U) ? "Create a new visual document or upload files to build this library." : "",
                tone: "muted"
              }, null, 8, ["icon", "title", "hint"])) : m("", !0)
            ], 8, al),
            l(q) > l(be) ? (o(), g("div", yl, [
              u(l(K), {
                icon: "tabler:chevron-left",
                label: "Previous page",
                size: "sm",
                disabled: !l(ye),
                onClick: l(ke)
              }, null, 8, ["disabled", "onClick"]),
              n("span", kl, c(Me.value) + "–" + c(Be.value) + " of " + c(l(q)), 1),
              u(l(K), {
                icon: "tabler:chevron-right",
                label: "Next page",
                size: "sm",
                disabled: !l(ce),
                onClick: l(ve)
              }, null, 8, ["disabled", "onClick"])
            ])) : m("", !0)
          ]))
        ]),
        _: 1
      }),
      u(gt, {
        open: z.value.open,
        x: z.value.x,
        y: z.value.y,
        items: Ge.value,
        onPick: Je,
        onClose: e[19] || (e[19] = (t) => z.value.open = !1)
      }, null, 8, ["open", "x", "y", "items"]),
      l(U) ? (o(), C(l(Le), {
        key: 5,
        open: Ne.value,
        title: "Upload to library",
        icon: "tabler:upload",
        onClose: e[21] || (e[21] = (t) => Ne.value = !1)
      }, {
        default: x(() => [
          u(ht, {
            "kb-id": v.value,
            noun: "document",
            onChanged: e[20] || (e[20] = (t) => {
              t && (Ne.value = !1), l(F)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"])) : m("", !0),
      u(l(Le), {
        open: ne.value,
        title: "Folders",
        icon: "tabler:folder",
        onClose: e[26] || (e[26] = (t) => ne.value = !1)
      }, {
        default: x(() => [
          n("nav", gl, [
            u(l(G), {
              label: "All documents",
              icon: "tabler:files",
              active: d.value === "documents" && !w.value,
              onSelect: e[22] || (e[22] = (t) => ae("documents"))
            }, null, 8, ["active"]),
            (o(!0), g(fe, null, me(M.value, (t) => (o(), C(l(G), {
              key: t.id,
              label: t.name,
              icon: "tabler:folder",
              active: d.value === "documents" && w.value === t.id,
              count: t.document_count,
              onSelect: (i) => Re(t.id)
            }, null, 8, ["label", "active", "count", "onSelect"]))), 128)),
            u(l(G), {
              label: "Templates",
              icon: "tabler:template",
              active: d.value === "templates",
              count: l(j).templates,
              onSelect: e[23] || (e[23] = (t) => ae("templates"))
            }, null, 8, ["active", "count"]),
            u(l(G), {
              label: "Trash",
              icon: "tabler:trash",
              active: d.value === "trash",
              count: l(j).trash,
              onSelect: e[24] || (e[24] = (t) => ae("trash"))
            }, null, 8, ["active", "count"]),
            u(l(G), {
              label: "Indexing failures",
              icon: "tabler:alert-triangle",
              active: d.value === "failures",
              onSelect: e[25] || (e[25] = (t) => ae("failures"))
            }, null, 8, ["active"])
          ])
        ]),
        _: 1
      }, 8, ["open"]),
      u(l(Le), {
        open: !!Z.value,
        title: "Move to folder",
        icon: "tabler:folder-symlink",
        onClose: e[28] || (e[28] = (t) => Z.value = null)
      }, {
        default: x(() => [
          Z.value ? (o(), g("div", hl, [
            n("button", {
              type: "button",
              class: $e(["kx-rail-item", { on: !Z.value.folder_id }]),
              onClick: e[27] || (e[27] = (t) => he(Z.value, { folder_id: "" }))
            }, [
              u(l(ee), {
                icon: "tabler:files",
                "aria-hidden": "true"
              }),
              e[40] || (e[40] = n("span", null, "No folder (Library root)", -1))
            ], 2),
            (o(!0), g(fe, null, me(M.value, (t) => (o(), g("button", {
              key: t.id,
              type: "button",
              class: $e(["kx-rail-item", { on: Z.value.folder_id === t.id }]),
              onClick: (i) => he(Z.value, { folder_id: t.id })
            }, [
              u(l(ee), {
                icon: "tabler:folder",
                "aria-hidden": "true"
              }),
              n("span", wl, c(t.name), 1)
            ], 10, _l))), 128))
          ])) : m("", !0)
        ]),
        _: 1
      }, 8, ["open"]),
      l(U) ? (o(), C(l(qt), {
        key: 6,
        open: !!P.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: P.value ? l(ue)(P.value) : "",
        "confirm-label": "Delete",
        busy: Ye.value,
        onCancel: e[29] || (e[29] = (t) => P.value = null),
        onConfirm: tt
      }, {
        default: x(() => [
          e[41] || (e[41] = T(" Remove ", -1)),
          n("strong", null, c(P.value ? l(ue)(P.value) : ""), 1),
          e[42] || (e[42] = T(" permanently from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : m("", !0)
    ]));
  }
}), Il = {
  rootComponent: $l
};
export {
  Il as mountConfig
};
