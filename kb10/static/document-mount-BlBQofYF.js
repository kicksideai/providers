import { ref as $, computed as z, onBeforeUnmount as wt, watch as Te, defineComponent as bt, openBlock as m, createElementBlock as b, createElementVNode as y, createTextVNode as J, toDisplayString as D, createCommentVNode as O, renderSlot as ni, createBlock as ne, Transition as mr, withCtx as ce, withModifiers as kr, normalizeClass as _e, createVNode as B, unref as g, onMounted as si, withDirectives as yr, vModelText as wr, Fragment as ye, renderList as ze, nextTick as Kn } from "vue";
import { Icon as te } from "@iconify/vue";
import { api as ie, host as ft, on as Gt, loadByTagName as br } from "@wippy-fe/proxy";
import { u as _r, a as Cr } from "./wc-runtime-CuuaQDIp.js";
import { s as Sr, E as Is, i as As, f as $r, c as Er, _ as Ke, a as en, b as Dr, d as xr, u as Ir, e as Ar, n as Xe, g as Tr, h as ii, j as Lr, k as Or, l as Dt, m as Rr, o as Nr, p as Mr, q as Ur, r as Vr, t as Fr } from "./AddPanel.vue_vue_type_script_setup_true_lang-Dhp-dA8l.js";
import { _ as Ye } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const Ts = {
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
function jr(n) {
  const e = n.content_type || "";
  if (Ts[e]) return Ts[e];
  const t = n.metadata || {}, s = String(t.filename || t.source_url || t.title || ""), i = s.lastIndexOf(".");
  if (i > 0 && i < s.length - 1) {
    const r = s.slice(i + 1).split(/[?#]/)[0];
    if (r.length <= 5) return r.toUpperCase();
  }
  return t.source_url ? "URL" : e.startsWith("image/") ? "IMG" : "DOC";
}
function ri(n) {
  const e = n.content_type || "";
  return (n.metadata || {}).source_url ? "tabler:world" : e === "application/pdf" ? "tabler:file-type-pdf" : e === "text/markdown" ? "tabler:markdown" : e === "text/csv" || e.includes("spreadsheet") || e.includes("excel") ? "tabler:table" : e === "application/json" ? "tabler:json" : e.includes("word") || e.includes("document") ? "tabler:file-text" : e.includes("presentation") || e.includes("powerpoint") ? "tabler:presentation" : e === "text/html" ? "tabler:file-code" : e.startsWith("image/") ? "tabler:photo" : "tabler:file-text";
}
function os(n) {
  if (!n) return "";
  const e = new Date(n), t = e.getTime();
  if (Number.isNaN(t)) return "";
  const s = Date.now() - t, i = Math.round(s / 1e3);
  if (i < 45) return "just now";
  const r = Math.round(i / 60);
  if (r < 60) return `${r}m ago`;
  const o = Math.round(r / 60);
  if (o < 24) return `${o}h ago`;
  const l = Math.round(o / 24);
  return l < 7 ? `${l}d ago` : e.toLocaleDateString(void 0, { year: "numeric", month: "short", day: "numeric" });
}
function Xn(n) {
  if (!n) return "";
  const e = new Date(n);
  return Number.isNaN(e.getTime()) ? "" : e.toLocaleString(void 0, {
    year: "numeric",
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit"
  });
}
function Br(n) {
  const e = n.metadata || {}, t = e.contextual_prefix_chunks, s = e.contextual_prefix_total_chunks;
  return !Number.isInteger(t) || !Number.isInteger(s) || t < 0 || s < 0 || t > s ? null : { prefixed: t, total: s };
}
const qr = 400;
function zr(n, e = {}) {
  const t = $(!1), s = $(""), i = $(""), r = $(!1), o = $([]), l = $(0), c = $(50), u = $(0), a = z(() => Math.max(1, Math.ceil(u.value / c.value))), d = z(() => l.value > 0), f = z(() => l.value < a.value - 1), h = $({}), v = 2e4, w = /* @__PURE__ */ new Map(), q = /* @__PURE__ */ new Map();
  function oe(p) {
    const k = { ...h.value };
    delete k[p], h.value = k;
    const C = w.get(p);
    C && (clearTimeout(C), w.delete(p)), q.delete(p);
  }
  const P = o;
  function U(p) {
    return P.value.find((k) => k.id === p);
  }
  let K = 0, R = !1;
  async function ve() {
    const p = n();
    if (!p || R) return;
    const k = ++K;
    t.value = !0, s.value = "";
    try {
      const C = l.value * c.value, S = e.includeIndexing ? "&include_indexing=true" : "", V = e.scope?.(), le = V ? `scope=${V}` : "node_type=document", { data: ee } = await ie.get(`/api/v1/kb10/${p}/browse?${le}&limit=${c.value}&offset=${C}${S}`);
      if (k !== K || n() !== p) return;
      if (!ee?.success) {
        s.value = ee?.error && As(ee.error) ? Is : ee?.error || "Could not load contents";
        return;
      }
      return o.value = ee.nodes || [], u.value = Number(ee.total) || 0, i.value = $r(ee.pending_source), r.value = ee.pending_source?.retrying === !0, !0;
    } catch (C) {
      if (k !== K) return;
      const S = C?.response?.data?.error || C?.message || "could not load contents";
      s.value = As(S) ? Is : S, ft.handleError(C?.response?.status === 401 ? "auth-expired" : "other", C);
    } finally {
      k === K && (t.value = !1);
    }
  }
  function be(p) {
    const k = Math.max(0, Math.min(p, a.value - 1));
    k !== l.value && (l.value = k, F(), ve());
  }
  function Se() {
    f.value && be(l.value + 1);
  }
  function Re() {
    d.value && be(l.value - 1);
  }
  async function me(p) {
    const k = n();
    if (!k || h.value[p.id]) return !1;
    const C = Er(p);
    q.set(p.id, { kbId: k, scope: e.scope?.() }), h.value = { ...h.value, [p.id]: !0 };
    let S = !1;
    try {
      const { data: V } = await ie.delete(`/api/v1/knowledge/${k}/content`, { data: C });
      V?.success ? (S = !0, s.value = "Delete queued. The row clears once indexing catches up.") : s.value = V?.error || "could not queue delete";
    } catch (V) {
      s.value = V?.response?.data?.error || V?.message || "could not queue delete", ft.handleError(V?.response?.status === 401 ? "auth-expired" : "other", V);
    } finally {
      if (!S)
        oe(p.id);
      else {
        const V = p.id;
        w.set(V, setTimeout(() => {
          h.value[V] && (oe(V), s.value = "Delete is taking longer than expected — refresh to verify, then retry if it is still listed.");
        }, v));
      }
    }
    return S;
  }
  function se() {
    const p = Object.keys(h.value);
    if (p.length === 0) return;
    const k = new Set(o.value.map((S) => S.id)), C = p.filter((S) => {
      const V = q.get(S);
      return V?.kbId === n() && V.scope === e.scope?.() && !k.has(S);
    });
    if (C.length) {
      for (const S of C) oe(S);
      Object.keys(h.value).length || (s.value = ""), e.onChanged?.();
    }
  }
  let de, x = !1, I = !1;
  function F() {
    de !== void 0 && clearTimeout(de), de = void 0, I = !1;
  }
  function j() {
    if (!(!n() || R)) {
      if (x) {
        I = !0;
        return;
      }
      de === void 0 && (de = setTimeout(async () => {
        de = void 0, x = !0;
        try {
          await ve() && se();
        } finally {
          x = !1;
          const p = I;
          I = !1, p && j();
        }
      }, qr));
    }
  }
  function N() {
    R = !0, F(), K++, t.value = !1, w.forEach((p) => clearTimeout(p)), w.clear(), q.clear(), h.value = {};
  }
  let L = null, E = 0;
  function _(p) {
    const k = ++E;
    if (R = !1, L && (L(), L = null), !p) return;
    const C = Sr(
      p,
      () => {
        k === E && j();
      },
      () => {
        k === E && N();
      }
    );
    if (k !== E) {
      C && C();
      return;
    }
    L = C;
  }
  return wt(() => {
    E++, F(), K++, L && L(), w.forEach((p) => clearTimeout(p)), w.clear();
  }), Te([n, () => e.scope?.()], ([p], [k]) => {
    F(), l.value = 0, u.value = 0, o.value = [], i.value = "", r.value = !1, p !== k && _(p), ve();
  }, { immediate: !0 }), {
    loading: t,
    notice: s,
    indexingNotice: i,
    indexingRetrying: r,
    nodes: o,
    documents: P,
    deleting: h,
    load: ve,
    reload: ve,
    remove: me,
    findDoc: U,
    page: l,
    pageSize: c,
    total: u,
    pageCount: a,
    hasPrev: d,
    hasNext: f,
    next: Se,
    prev: Re,
    goToPage: be,
    scheduleRefresh: j
  };
}
const Gr = 2;
function Jr(n) {
  const e = $(null), t = $("");
  let s = 0;
  async function i() {
    const o = n(), l = ++s;
    if (e.value = null, t.value = "", !!o)
      try {
        const { data: c } = await ie.get(`/api/v1/knowledge/${encodeURIComponent(o)}`);
        if (l !== s) return;
        if (!c?.success || typeof c.access_level != "number") {
          t.value = c?.error || "Could not read your access to this knowledge base";
          return;
        }
        e.value = c.access_level;
      } catch (c) {
        if (l !== s) return;
        t.value = c?.response?.data?.error || c?.message || "Could not read your access to this knowledge base", ft.handleError(c?.response?.status === 401 ? "auth-expired" : "other", c);
      }
  }
  Te(n, () => {
    i();
  }, { immediate: !0 });
  const r = z(() => e.value !== null && (e.value & Gr) !== 0);
  return { accessLevel: e, canWrite: r, error: t };
}
const Wr = { class: "kx-railhead" }, Hr = { class: "kx-railhead-title" }, Kr = { key: 0 }, Xr = { class: "kx-railhead-acts" }, Yr = /* @__PURE__ */ bt({
  __name: "RailHeader",
  props: {
    title: {},
    count: {}
  },
  setup(n) {
    return (e, t) => (m(), b("div", Wr, [
      y("span", Hr, [
        J(D(n.title), 1),
        n.count !== void 0 ? (m(), b("b", Kr, D(n.count), 1)) : O("", !0)
      ]),
      y("div", Xr, [
        ni(e.$slots, "actions")
      ])
    ]));
  }
}), Pr = ["aria-label"], Qr = { class: "kx-modal-h" }, Zr = { class: "kx-modal-h-ico" }, eo = { class: "kx-modal-h-text" }, to = { class: "kx-modal-h-title" }, no = {
  key: 0,
  class: "kx-modal-h-sub"
}, so = { class: "kx-modal-body" }, io = { class: "kx-modal-foot" }, ro = /* @__PURE__ */ bt({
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
  setup(n, { emit: e }) {
    const t = n, s = e;
    function i(r) {
      r.key === "Escape" && !t.busy && s("cancel");
    }
    return Te(() => t.open, (r) => {
      r ? window.addEventListener("keydown", i) : window.removeEventListener("keydown", i);
    }), wt(() => window.removeEventListener("keydown", i)), (r, o) => (m(), ne(mr, { name: "kx-modal" }, {
      default: ce(() => [
        n.open ? (m(), b("div", {
          key: 0,
          class: "kx-modal-mask",
          onClick: o[3] || (o[3] = kr((l) => !n.busy && s("cancel"), ["self"]))
        }, [
          y("div", {
            class: _e(["kx-modal", { danger: n.danger }]),
            role: "dialog",
            "aria-modal": "true",
            "aria-label": n.title
          }, [
            y("div", Qr, [
              y("span", Zr, [
                B(g(te), {
                  icon: n.icon,
                  "aria-hidden": "true"
                }, null, 8, ["icon"])
              ]),
              y("span", eo, [
                y("span", to, D(n.title), 1),
                n.subtitle ? (m(), b("span", no, D(n.subtitle), 1)) : O("", !0)
              ]),
              B(Ke, {
                icon: "tabler:x",
                label: "Close",
                disabled: n.busy,
                onClick: o[0] || (o[0] = (l) => s("cancel"))
              }, null, 8, ["disabled"])
            ]),
            y("div", so, [
              ni(r.$slots, "default")
            ]),
            y("div", io, [
              B(Ye, {
                variant: "ghost",
                disabled: n.busy,
                onClick: o[1] || (o[1] = (l) => s("cancel"))
              }, {
                default: ce(() => [
                  J(D(n.cancelLabel), 1)
                ]),
                _: 1
              }, 8, ["disabled"]),
              B(Ye, {
                variant: n.danger ? "danger" : "primary",
                loading: n.busy,
                disabled: n.busy,
                onClick: o[2] || (o[2] = (l) => s("confirm"))
              }, {
                default: ce(() => [
                  J(D(n.confirmLabel), 1)
                ]),
                _: 1
              }, 8, ["variant", "loading", "disabled"])
            ])
          ], 10, Pr)
        ])) : O("", !0)
      ]),
      _: 3
    }));
  }
}), Le = () => /* @__PURE__ */ new Map(), Yn = (n) => {
  const e = Le();
  return n.forEach((t, s) => {
    e.set(s, t);
  }), e;
}, Ze = (n, e, t) => {
  let s = n.get(e);
  return s === void 0 && n.set(e, s = t()), s;
}, oo = (n, e) => {
  const t = [];
  for (const [s, i] of n)
    t.push(e(i, s));
  return t;
}, lo = (n, e) => {
  for (const [t, s] of n)
    if (e(s, t))
      return !0;
  return !1;
}, gt = () => /* @__PURE__ */ new Set(), Ln = (n) => n[n.length - 1], co = (n, e) => {
  for (let t = 0; t < e.length; t++)
    n.push(e[t]);
}, nt = Array.from, ls = (n, e) => {
  for (let t = 0; t < n.length; t++)
    if (!e(n[t], t, n))
      return !1;
  return !0;
}, oi = (n, e) => {
  for (let t = 0; t < n.length; t++)
    if (e(n[t], t, n))
      return !0;
  return !1;
}, ao = (n, e) => {
  const t = new Array(n);
  for (let s = 0; s < n; s++)
    t[s] = e(s, t);
  return t;
}, pn = Array.isArray;
class uo {
  constructor() {
    this._observers = Le();
  }
  /**
   * @template {keyof EVENTS & string} NAME
   * @param {NAME} name
   * @param {EVENTS[NAME]} f
   */
  on(e, t) {
    return Ze(
      this._observers,
      /** @type {string} */
      e,
      gt
    ).add(t), t;
  }
  /**
   * @template {keyof EVENTS & string} NAME
   * @param {NAME} name
   * @param {EVENTS[NAME]} f
   */
  once(e, t) {
    const s = (...i) => {
      this.off(
        e,
        /** @type {any} */
        s
      ), t(...i);
    };
    this.on(
      e,
      /** @type {any} */
      s
    );
  }
  /**
   * @template {keyof EVENTS & string} NAME
   * @param {NAME} name
   * @param {EVENTS[NAME]} f
   */
  off(e, t) {
    const s = this._observers.get(e);
    s !== void 0 && (s.delete(t), s.size === 0 && this._observers.delete(e));
  }
  /**
   * Emit a named event. All registered event listeners that listen to the
   * specified name will receive the event.
   *
   * @todo This should catch exceptions
   *
   * @template {keyof EVENTS & string} NAME
   * @param {NAME} name The event name.
   * @param {Parameters<EVENTS[NAME]>} args The arguments that are applied to the event listener.
   */
  emit(e, t) {
    return nt((this._observers.get(e) || Le()).values()).forEach((s) => s(...t));
  }
  destroy() {
    this._observers = Le();
  }
}
const Ue = Math.floor, Xt = Math.abs, li = (n, e) => n < e ? n : e, _t = (n, e) => n > e ? n : e, ci = (n) => n !== 0 ? n < 0 : 1 / n < 0, Ls = 1, Os = 2, On = 4, Rn = 8, At = 32, Ge = 64, De = 128, vn = 31, Pn = 63, tt = 127, ho = 2147483647, tn = Number.MAX_SAFE_INTEGER, Rs = Number.MIN_SAFE_INTEGER, fo = Number.isInteger || ((n) => typeof n == "number" && isFinite(n) && Ue(n) === n), go = String.fromCharCode, po = (n) => n.toLowerCase(), vo = /^\s*/g, mo = (n) => n.replace(vo, ""), ko = /([A-Z])/g, Ns = (n, e) => mo(n.replace(ko, (t) => `${e}${po(t)}`)), yo = (n) => {
  const e = unescape(encodeURIComponent(n)), t = e.length, s = new Uint8Array(t);
  for (let i = 0; i < t; i++)
    s[i] = /** @type {number} */
    e.codePointAt(i);
  return s;
}, Tt = (
  /** @type {TextEncoder} */
  typeof TextEncoder < "u" ? new TextEncoder() : null
), wo = (n) => Tt.encode(n), bo = Tt ? wo : yo;
let It = typeof TextDecoder > "u" ? null : new TextDecoder("utf-8", { fatal: !0, ignoreBOM: !0 });
It && It.decode(new Uint8Array()).length === 1 && (It = null);
const _o = (n, e) => ao(e, () => n).join("");
class jt {
  constructor() {
    this.cpos = 0, this.cbuf = new Uint8Array(100), this.bufs = [];
  }
}
const mn = () => new jt(), Co = (n) => {
  let e = n.cpos;
  for (let t = 0; t < n.bufs.length; t++)
    e += n.bufs[t].length;
  return e;
}, Me = (n) => {
  const e = new Uint8Array(Co(n));
  let t = 0;
  for (let s = 0; s < n.bufs.length; s++) {
    const i = n.bufs[s];
    e.set(i, t), t += i.length;
  }
  return e.set(new Uint8Array(n.cbuf.buffer, 0, n.cpos), t), e;
}, So = (n, e) => {
  const t = n.cbuf.length;
  t - n.cpos < e && (n.bufs.push(new Uint8Array(n.cbuf.buffer, 0, n.cpos)), n.cbuf = new Uint8Array(_t(t, e) * 2), n.cpos = 0);
}, fe = (n, e) => {
  const t = n.cbuf.length;
  n.cpos === t && (n.bufs.push(n.cbuf), n.cbuf = new Uint8Array(t * 2), n.cpos = 0), n.cbuf[n.cpos++] = e;
}, Qn = fe, Y = (n, e) => {
  for (; e > tt; )
    fe(n, De | tt & e), e = Ue(e / 128);
  fe(n, tt & e);
}, cs = (n, e) => {
  const t = ci(e);
  for (t && (e = -e), fe(n, (e > Pn ? De : 0) | (t ? Ge : 0) | Pn & e), e = Ue(e / 64); e > 0; )
    fe(n, (e > tt ? De : 0) | tt & e), e = Ue(e / 128);
}, Zn = new Uint8Array(3e4), $o = Zn.length / 3, Eo = (n, e) => {
  if (e.length < $o) {
    const t = Tt.encodeInto(e, Zn).written || 0;
    Y(n, t);
    for (let s = 0; s < t; s++)
      fe(n, Zn[s]);
  } else
    $e(n, bo(e));
}, Do = (n, e) => {
  const t = unescape(encodeURIComponent(e)), s = t.length;
  Y(n, s);
  for (let i = 0; i < s; i++)
    fe(
      n,
      /** @type {number} */
      t.codePointAt(i)
    );
}, ct = Tt && /** @type {any} */
Tt.encodeInto ? Eo : Do, kn = (n, e) => {
  const t = n.cbuf.length, s = n.cpos, i = li(t - s, e.length), r = e.length - i;
  n.cbuf.set(e.subarray(0, i), s), n.cpos += i, r > 0 && (n.bufs.push(n.cbuf), n.cbuf = new Uint8Array(_t(t * 2, r)), n.cbuf.set(e.subarray(i)), n.cpos = r);
}, $e = (n, e) => {
  Y(n, e.byteLength), kn(n, e);
}, as = (n, e) => {
  So(n, e);
  const t = new DataView(n.cbuf.buffer, n.cpos, e);
  return n.cpos += e, t;
}, xo = (n, e) => as(n, 4).setFloat32(0, e, !1), Io = (n, e) => as(n, 8).setFloat64(0, e, !1), Ao = (n, e) => (
  /** @type {any} */
  as(n, 8).setBigInt64(0, e, !1)
), Ms = new DataView(new ArrayBuffer(4)), To = (n) => (Ms.setFloat32(0, n), Ms.getFloat32(0) === n), Lt = (n, e) => {
  switch (typeof e) {
    case "string":
      fe(n, 119), ct(n, e);
      break;
    case "number":
      fo(e) && Xt(e) <= ho ? (fe(n, 125), cs(n, e)) : To(e) ? (fe(n, 124), xo(n, e)) : (fe(n, 123), Io(n, e));
      break;
    case "bigint":
      fe(n, 122), Ao(n, e);
      break;
    case "object":
      if (e === null)
        fe(n, 126);
      else if (pn(e)) {
        fe(n, 117), Y(n, e.length);
        for (let t = 0; t < e.length; t++)
          Lt(n, e[t]);
      } else if (e instanceof Uint8Array)
        fe(n, 116), $e(n, e);
      else {
        fe(n, 118);
        const t = Object.keys(e);
        Y(n, t.length);
        for (let s = 0; s < t.length; s++) {
          const i = t[s];
          ct(n, i), Lt(n, e[i]);
        }
      }
      break;
    case "boolean":
      fe(n, e ? 120 : 121);
      break;
    default:
      fe(n, 127);
  }
};
class Us extends jt {
  /**
   * @param {function(Encoder, T):void} writer
   */
  constructor(e) {
    super(), this.w = e, this.s = null, this.count = 0;
  }
  /**
   * @param {T} v
   */
  write(e) {
    this.s === e ? this.count++ : (this.count > 0 && Y(this, this.count - 1), this.count = 1, this.w(this, e), this.s = e);
  }
}
const Vs = (n) => {
  n.count > 0 && (cs(n.encoder, n.count === 1 ? n.s : -n.s), n.count > 1 && Y(n.encoder, n.count - 2));
};
class Yt {
  constructor() {
    this.encoder = new jt(), this.s = 0, this.count = 0;
  }
  /**
   * @param {number} v
   */
  write(e) {
    this.s === e ? this.count++ : (Vs(this), this.count = 1, this.s = e);
  }
  /**
   * Flush the encoded state and transform this to a Uint8Array.
   *
   * Note that this should only be called once.
   */
  toUint8Array() {
    return Vs(this), Me(this.encoder);
  }
}
const Fs = (n) => {
  if (n.count > 0) {
    const e = n.diff * 2 + (n.count === 1 ? 0 : 1);
    cs(n.encoder, e), n.count > 1 && Y(n.encoder, n.count - 2);
  }
};
class Nn {
  constructor() {
    this.encoder = new jt(), this.s = 0, this.count = 0, this.diff = 0;
  }
  /**
   * @param {number} v
   */
  write(e) {
    this.diff === e - this.s ? (this.s = e, this.count++) : (Fs(this), this.count = 1, this.diff = e - this.s, this.s = e);
  }
  /**
   * Flush the encoded state and transform this to a Uint8Array.
   *
   * Note that this should only be called once.
   */
  toUint8Array() {
    return Fs(this), Me(this.encoder);
  }
}
class Lo {
  constructor() {
    this.sarr = [], this.s = "", this.lensE = new Yt();
  }
  /**
   * @param {string} string
   */
  write(e) {
    this.s += e, this.s.length > 19 && (this.sarr.push(this.s), this.s = ""), this.lensE.write(e.length);
  }
  toUint8Array() {
    const e = new jt();
    return this.sarr.push(this.s), this.s = "", ct(e, this.sarr.join("")), kn(e, this.lensE.toUint8Array()), Me(e);
  }
}
const Ve = (n) => new Error(n), Oe = () => {
  throw Ve("Method unimplemented");
}, Ie = () => {
  throw Ve("Unexpected case");
}, yn = Ve("Unexpected end of array"), ai = Ve("Integer out of Range"), Oo = (n, e, t) => {
  if (e < 0 || t < 0 || e + t > n.length)
    throw yn;
  return new Uint8Array(n.buffer, n.byteOffset + e, t);
}, Ro = (n, e, t) => {
  if (e < 0 || t < 0 || e + t > n.length)
    throw yn;
  return new DataView(n.buffer, n.byteOffset + e, t);
};
class wn {
  /**
   * @param {Uint8Array<Buf>} uint8Array Binary data to decode
   */
  constructor(e) {
    this.arr = e, this.pos = 0;
  }
}
const us = (n) => new wn(n), No = (n) => n.pos !== n.arr.length, Mo = (n, e) => {
  const t = Oo(n.arr, n.pos, e);
  return n.pos += e, t;
}, Ee = (n) => Mo(n, W(n)), pt = (n) => n.arr[n.pos++], W = (n) => {
  let e = 0, t = 1;
  const s = n.arr.length;
  for (; n.pos < s; ) {
    const i = n.arr[n.pos++];
    if (e = e + (i & tt) * t, t *= 128, i < De)
      return e;
    if (e > tn)
      throw ai;
  }
  throw yn;
}, ds = (n) => {
  let e = n.arr[n.pos++], t = e & Pn, s = 64;
  const i = (e & Ge) > 0 ? -1 : 1;
  if ((e & De) === 0)
    return i * t;
  const r = n.arr.length;
  for (; n.pos < r; ) {
    if (e = n.arr[n.pos++], t = t + (e & tt) * s, s *= 128, e < De)
      return i * t;
    if (t > tn)
      throw ai;
  }
  throw yn;
}, Uo = (n) => {
  let e = W(n);
  if (e === 0)
    return "";
  {
    let t = String.fromCodePoint(pt(n));
    if (--e < 100)
      for (; e--; )
        t += String.fromCodePoint(pt(n));
    else
      for (; e > 0; ) {
        const s = e < 1e4 ? e : 1e4, i = n.arr.subarray(n.pos, n.pos + s);
        n.pos += s, t += String.fromCodePoint.apply(
          null,
          /** @type {any} */
          i
        ), e -= s;
      }
    return decodeURIComponent(escape(t));
  }
}, Vo = (n) => (
  /** @type any */
  It.decode(Ee(n))
), at = It ? Vo : Uo, hs = (n, e) => {
  const t = Ro(n.arr, n.pos, e);
  return n.pos += e, t;
}, Fo = (n) => hs(n, 4).getFloat32(0, !1), jo = (n) => hs(n, 8).getFloat64(0, !1), Bo = (n) => (
  /** @type {any} */
  hs(n, 8).getBigInt64(0, !1)
), qo = [
  (n) => {
  },
  // CASE 127: undefined
  (n) => null,
  // CASE 126: null
  ds,
  // CASE 125: integer
  Fo,
  // CASE 124: float32
  jo,
  // CASE 123: float64
  Bo,
  // CASE 122: bigint
  (n) => !1,
  // CASE 121: boolean (false)
  (n) => !0,
  // CASE 120: boolean (true)
  at,
  // CASE 119: string
  (n) => {
    const e = W(n), t = {};
    for (let s = 0; s < e; s++) {
      const i = at(n);
      t[i] = Ot(n);
    }
    return t;
  },
  (n) => {
    const e = W(n), t = [];
    for (let s = 0; s < e; s++)
      t.push(Ot(n));
    return t;
  },
  Ee
  // CASE 116: Uint8Array
], Ot = (n) => qo[127 - pt(n)](n);
class js extends wn {
  /**
   * @param {Uint8Array} uint8Array
   * @param {function(Decoder):T} reader
   */
  constructor(e, t) {
    super(e), this.reader = t, this.s = null, this.count = 0;
  }
  read() {
    return this.count === 0 && (this.s = this.reader(this), No(this) ? this.count = W(this) + 1 : this.count = -1), this.count--, /** @type {T} */
    this.s;
  }
}
class Pt extends wn {
  /**
   * @param {Uint8Array} uint8Array
   */
  constructor(e) {
    super(e), this.s = 0, this.count = 0;
  }
  read() {
    if (this.count === 0) {
      this.s = ds(this);
      const e = ci(this.s);
      this.count = 1, e && (this.s = -this.s, this.count = W(this) + 2);
    }
    return this.count--, /** @type {number} */
    this.s;
  }
}
class Mn extends wn {
  /**
   * @param {Uint8Array} uint8Array
   */
  constructor(e) {
    super(e), this.s = 0, this.count = 0, this.diff = 0;
  }
  /**
   * @return {number}
   */
  read() {
    if (this.count === 0) {
      const e = ds(this), t = e & 1;
      this.diff = Ue(e / 2), this.count = 1, t && (this.count = W(this) + 2);
    }
    return this.s += this.diff, this.count--, this.s;
  }
}
class zo {
  /**
   * @param {Uint8Array} uint8Array
   */
  constructor(e) {
    this.decoder = new Pt(e), this.str = at(this.decoder), this.spos = 0;
  }
  /**
   * @return {string}
   */
  read() {
    const e = this.spos + this.decoder.read(), t = this.str.slice(this.spos, e);
    return this.spos = e, t;
  }
}
const Go = crypto.getRandomValues.bind(crypto), ui = () => Go(new Uint32Array(1))[0], Jo = "10000000-1000-4000-8000" + -1e11, Wo = () => Jo.replace(
  /[018]/g,
  /** @param {number} c */
  (n) => (n ^ ui() & 15 >> n / 4).toString(16)
), Bs = (n) => (
  /** @type {Promise<T>} */
  new Promise(n)
);
Promise.all.bind(Promise);
const qs = (n) => n === void 0 ? null : n;
class Ho {
  constructor() {
    this.map = /* @__PURE__ */ new Map();
  }
  /**
   * @param {string} key
   * @param {any} newValue
   */
  setItem(e, t) {
    this.map.set(e, t);
  }
  /**
   * @param {string} key
   */
  getItem(e) {
    return this.map.get(e);
  }
}
let di = new Ho(), Ko = !0;
try {
  typeof window < "u" && typeof localStorage < "u" && localStorage && (di = localStorage, Ko = !1);
} catch {
}
const Xo = di, Rt = Symbol("Equality"), hi = (n, e) => n === e || !!n?.[Rt]?.(e) || !1, Yo = (n) => typeof n == "object", Po = Object.assign, Qo = Object.keys, Zo = (n, e) => {
  for (const t in n)
    e(n[t], t);
}, nn = (n) => Qo(n).length, el = (n) => {
  for (const e in n)
    return !1;
  return !0;
}, Bt = (n, e) => {
  for (const t in n)
    if (!e(n[t], t))
      return !1;
  return !0;
}, fs = (n, e) => Object.prototype.hasOwnProperty.call(n, e), tl = (n, e) => n === e || nn(n) === nn(e) && Bt(n, (t, s) => (t !== void 0 || fs(e, s)) && hi(e[s], t)), nl = Object.freeze, fi = (n) => {
  for (const e in n) {
    const t = n[e];
    (typeof t == "object" || typeof t == "function") && fi(n[e]);
  }
  return nl(n);
}, gs = (n, e, t = 0) => {
  try {
    for (; t < n.length; t++)
      n[t](...e);
  } finally {
    t < n.length && gs(n, e, t + 1);
  }
}, Qt = (n, e) => {
  if (n === e)
    return !0;
  if (n == null || e == null || n.constructor !== e.constructor && (n.constructor || Object) !== (e.constructor || Object))
    return !1;
  if (n[Rt] != null)
    return n[Rt](e);
  switch (n.constructor) {
    case ArrayBuffer:
      n = new Uint8Array(n), e = new Uint8Array(e);
    // eslint-disable-next-line no-fallthrough
    case Uint8Array: {
      if (n.byteLength !== e.byteLength)
        return !1;
      for (let t = 0; t < n.length; t++)
        if (n[t] !== e[t])
          return !1;
      break;
    }
    case Set: {
      if (n.size !== e.size)
        return !1;
      for (const t of n)
        if (!e.has(t))
          return !1;
      break;
    }
    case Map: {
      if (n.size !== e.size)
        return !1;
      for (const t of n.keys())
        if (!e.has(t) || !Qt(n.get(t), e.get(t)))
          return !1;
      break;
    }
    case void 0:
    case Object:
      if (nn(n) !== nn(e))
        return !1;
      for (const t in n)
        if (!fs(n, t) || !Qt(n[t], e[t]))
          return !1;
      break;
    case Array:
      if (n.length !== e.length)
        return !1;
      for (let t = 0; t < n.length; t++)
        if (!Qt(n[t], e[t]))
          return !1;
      break;
    default:
      return !1;
  }
  return !0;
}, sl = (n, e) => e.includes(n);
var gi = {};
const Nt = typeof process < "u" && process.release && /node|io\.js/.test(process.release.name) && Object.prototype.toString.call(typeof process < "u" ? process : 0) === "[object process]";
let Ne;
const il = () => {
  if (Ne === void 0)
    if (Nt) {
      Ne = Le();
      const n = process.argv;
      let e = null;
      for (let t = 0; t < n.length; t++) {
        const s = n[t];
        s[0] === "-" ? (e !== null && Ne.set(e, ""), e = s) : e !== null && (Ne.set(e, s), e = null);
      }
      e !== null && Ne.set(e, "");
    } else typeof location == "object" ? (Ne = Le(), (location.search || "?").slice(1).split("&").forEach((n) => {
      if (n.length !== 0) {
        const [e, t] = n.split("=");
        Ne.set(`--${Ns(e, "-")}`, t), Ne.set(`-${Ns(e, "-")}`, t);
      }
    })) : Ne = Le();
  return Ne;
}, es = (n) => il().has(n), sn = (n) => qs(Nt ? gi[n.toUpperCase().replaceAll("-", "_")] : Xo.getItem(n)), pi = (n) => es("--" + n) || sn(n) !== null, rl = pi("production"), ol = Nt && sl(gi.FORCE_COLOR, ["true", "1", "2"]), ll = ol || !es("--no-colors") && // @todo deprecate --no-colors
!pi("no-color") && (!Nt || process.stdout.isTTY) && (!Nt || es("--color") || sn("COLORTERM") !== null || (sn("TERM") || "").includes("color")), cl = (n) => new Uint8Array(n), al = (n) => {
  const e = cl(n.byteLength);
  return e.set(n), e;
};
class ul {
  /**
   * @param {L} left
   * @param {R} right
   */
  constructor(e, t) {
    this.left = e, this.right = t;
  }
}
const qe = (n, e) => new ul(n, e), zs = (n) => n.next() >= 0.5, Un = (n, e, t) => Ue(n.next() * (t + 1 - e) + e), vi = (n, e, t) => Ue(n.next() * (t + 1 - e) + e), ps = (n, e, t) => vi(n, e, t), dl = (n) => go(ps(n, 97, 122)), hl = (n, e = 0, t = 20) => {
  const s = ps(n, e, t);
  let i = "";
  for (let r = 0; r < s; r++)
    i += dl(n);
  return i;
}, Vn = (n, e) => e[ps(n, 0, e.length - 1)], fl = Symbol("0schema");
class gl {
  constructor() {
    this._rerrs = [];
  }
  /**
   * @param {string?} path
   * @param {string} expected
   * @param {string} has
   * @param {string?} message
   */
  extend(e, t, s, i = null) {
    this._rerrs.push({ path: e, expected: t, has: s, message: i });
  }
  toString() {
    const e = [];
    for (let t = this._rerrs.length - 1; t > 0; t--) {
      const s = this._rerrs[t];
      e.push(_o(" ", (this._rerrs.length - t) * 2) + `${s.path != null ? `[${s.path}] ` : ""}${s.has} doesn't match ${s.expected}. ${s.message}`);
    }
    return e.join(`
`);
  }
}
const ts = (n, e) => n === e ? !0 : n == null || e == null || n.constructor !== e.constructor ? !1 : n[Rt] ? hi(n, e) : pn(n) ? ls(
  n,
  (t) => oi(e, (s) => ts(t, s))
) : Yo(n) ? Bt(
  n,
  (t, s) => ts(t, e[s])
) : !1;
class Ce {
  // this.shape must not be defined on Schema. Otherwise typecheck on metatypes (e.g. $$object) won't work as expected anymore
  /**
   * If true, the more things are added to the shape the more objects this schema will accept (e.g.
   * union). By default, the more objects are added, the the fewer objects this schema will accept.
   * @protected
   */
  static _dilutes = !1;
  /**
   * @param {Schema<any>} other
   */
  extends(e) {
    let [t, s] = [
      /** @type {any} */
      this.shape,
      /** @type {any} */
      e.shape
    ];
    return (
      /** @type {typeof Schema<any>} */
      this.constructor._dilutes && ([s, t] = [t, s]), ts(t, s)
    );
  }
  /**
   * Overwrite this when necessary. By default, we only check the `shape` property which every shape
   * should have.
   * @param {Schema<any>} other
   */
  equals(e) {
    return this.constructor === e.constructor && Qt(this.shape, e.shape);
  }
  [fl]() {
    return !0;
  }
  /**
   * @param {object} other
   */
  [Rt](e) {
    return this.equals(
      /** @type {any} */
      e
    );
  }
  /**
   * Use `schema.validate(obj)` with a typed parameter that is already of typed to be an instance of
   * Schema. Validate will check the structure of the parameter and return true iff the instance
   * really is an instance of Schema.
   *
   * @param {T} o
   * @return {boolean}
   */
  validate(e) {
    return this.check(e);
  }
  /* c8 ignore start */
  /**
   * Similar to validate, but this method accepts untyped parameters.
   *
   * @param {any} _o
   * @param {ValidationError} [_err]
   * @return {_o is T}
   */
  check(e, t) {
    Oe();
  }
  /* c8 ignore stop */
  /**
   * @type {Schema<T?>}
   */
  get nullable() {
    return Ct(this, $n);
  }
  /**
   * @type {$Optional<Schema<T>>}
   */
  get optional() {
    return new yi(
      /** @type {Schema<T>} */
      this
    );
  }
  /**
   * Cast a variable to a specific type. Returns the casted value, or throws an exception otherwise.
   * Use this if you know that the type is of a specific type and you just want to convince the type
   * system.
   *
   * **Do not rely on these error messages!**
   * Performs an assertion check only if not in a production environment.
   *
   * @template OO
   * @param {OO} o
   * @return {Extract<OO, T> extends never ? T : (OO extends Array<never> ? T : Extract<OO,T>)}
   */
  cast(e) {
    return Gs(e, this), /** @type {any} */
    e;
  }
  /**
   * EXPECTO PATRONUM!! 🪄
   * This function protects against type errors. Though it may not work in the real world.
   *
   * "After all this time?"
   * "Always." - Snape, talking about type safety
   *
   * Ensures that a variable is a a specific type. Returns the value, or throws an exception if the assertion check failed.
   * Use this if you know that the type is of a specific type and you just want to convince the type
   * system.
   *
   * Can be useful when defining lambdas: `s.lambda(s.$number, s.$void).expect((n) => n + 1)`
   *
   * **Do not rely on these error messages!**
   * Performs an assertion check if not in a production environment.
   *
   * @param {T} o
   * @return {o extends T ? T : never}
   */
  expect(e) {
    return Gs(e, this), e;
  }
}
class vs extends Ce {
  /**
   * @param {C} c
   * @param {((o:Instance<C>)=>boolean)|null} check
   */
  constructor(e, t) {
    super(), this.shape = e, this._c = t;
  }
  /**
   * @param {any} o
   * @param {ValidationError} [err]
   * @return {o is C extends ((...args:any[]) => infer T) ? T : (C extends (new (...args:any[]) => any) ? InstanceType<C> : never)} o
   */
  check(e, t = void 0) {
    const s = e?.constructor === this.shape && (this._c == null || this._c(e));
    return !s && t?.extend(null, this.shape.name, e?.constructor.name, e?.constructor !== this.shape ? "Constructor match failed" : "Check failed"), s;
  }
}
const re = (n, e = null) => new vs(n, e);
re(vs);
class ms extends Ce {
  /**
   * @param {(o:any) => boolean} check
   */
  constructor(e) {
    super(), this.shape = e;
  }
  /**
   * @param {any} o
   * @param {ValidationError} err
   * @return {o is any}
   */
  check(e, t) {
    const s = this.shape(e);
    return !s && t?.extend(null, "custom prop", e?.constructor.name, "failed to check custom prop"), s;
  }
}
const pe = (n) => new ms(n);
re(ms);
class bn extends Ce {
  /**
   * @param {Array<T>} literals
   */
  constructor(e) {
    super(), this.shape = e;
  }
  /**
   *
   * @param {any} o
   * @param {ValidationError} [err]
   * @return {o is T}
   */
  check(e, t) {
    const s = this.shape.some((i) => i === e);
    return !s && t?.extend(null, this.shape.join(" | "), e.toString()), s;
  }
}
const _n = (...n) => new bn(n), mi = re(bn), pl = (
  /** @type {any} */
  RegExp.escape || /** @type {(str:string) => string} */
  ((n) => n.replace(/[().|&,$^[\]]/g, (e) => "\\" + e))
), ki = (n) => {
  if (vt.check(n))
    return [pl(n)];
  if (mi.check(n))
    return (
      /** @type {Array<string|number>} */
      n.shape.map((e) => e + "")
    );
  if (xi.check(n))
    return ["[+-]?\\d+.?\\d*"];
  if (Ii.check(n))
    return [".*"];
  if (rn.check(n))
    return n.shape.map(ki).flat(1);
  Ie();
};
class vl extends Ce {
  /**
   * @param {T} shape
   */
  constructor(e) {
    super(), this.shape = e, this._r = new RegExp("^" + e.map(ki).map((t) => `(${t.join("|")})`).join("") + "$");
  }
  /**
   * @param {any} o
   * @param {ValidationError} [err]
   * @return {o is CastStringTemplateArgsToTemplate<T>}
   */
  check(e, t) {
    const s = this._r.exec(e) != null;
    return !s && t?.extend(null, this._r.toString(), e.toString(), "String doesn't match string template."), s;
  }
}
re(vl);
const ml = Symbol("optional");
class yi extends Ce {
  /**
   * @param {S} shape
   */
  constructor(e) {
    super(), this.shape = e;
  }
  /**
   * @param {any} o
   * @param {ValidationError} [err]
   * @return {o is (Unwrap<S>|undefined)}
   */
  check(e, t) {
    const s = e === void 0 || this.shape.check(e);
    return !s && t?.extend(null, "undefined (optional)", "()"), s;
  }
  get [ml]() {
    return !0;
  }
}
const kl = re(yi);
class yl extends Ce {
  /**
   * @param {any} _o
   * @param {ValidationError} [err]
   * @return {_o is never}
   */
  check(e, t) {
    return t?.extend(null, "never", typeof e), !1;
  }
}
re(yl);
class Cn extends Ce {
  /**
   * @param {S} shape
   * @param {boolean} partial
   */
  constructor(e, t = !1) {
    super(), this.shape = e, this._isPartial = t;
  }
  static _dilutes = !0;
  /**
   * @type {Schema<Partial<$ObjectToType<S>>>}
   */
  get partial() {
    return new Cn(this.shape, !0);
  }
  /**
   * @param {any} o
   * @param {ValidationError} err
   * @return {o is $ObjectToType<S>}
   */
  check(e, t) {
    return e == null ? (t?.extend(null, "object", "null"), !1) : Bt(this.shape, (s, i) => {
      const r = this._isPartial && !fs(e, i) || s.check(e[i], t);
      return !r && t?.extend(i.toString(), s.toString(), typeof e[i], "Object property does not match"), r;
    });
  }
}
const wl = (n) => (
  /** @type {any} */
  new Cn(n)
), bl = re(Cn), _l = pe((n) => n != null && (n.constructor === Object || n.constructor == null));
class wi extends Ce {
  /**
   * @param {Keys} keys
   * @param {Values} values
   */
  constructor(e, t) {
    super(), this.shape = {
      keys: e,
      values: t
    };
  }
  /**
   * @param {any} o
   * @param {ValidationError} err
   * @return {o is { [key in Unwrap<Keys>]: Unwrap<Values> }}
   */
  check(e, t) {
    return e != null && Bt(e, (s, i) => {
      const r = this.shape.keys.check(i, t);
      return !r && t?.extend(i + "", "Record", typeof e, r ? "Key doesn't match schema" : "Value doesn't match value"), r && this.shape.values.check(s, t);
    });
  }
}
const bi = (n, e) => new wi(n, e), Cl = re(wi);
class _i extends Ce {
  /**
   * @param {S} shape
   */
  constructor(e) {
    super(), this.shape = e;
  }
  /**
   * @param {any} o
   * @param {ValidationError} err
   * @return {o is { [K in keyof S]: S[K] extends Schema<infer Type> ? Type : never }}
   */
  check(e, t) {
    return e != null && Bt(this.shape, (s, i) => {
      const r = (
        /** @type {Schema<any>} */
        s.check(e[i], t)
      );
      return !r && t?.extend(i.toString(), "Tuple", typeof s), r;
    });
  }
}
const Sl = (...n) => new _i(n);
re(_i);
class Ci extends Ce {
  /**
   * @param {Array<S>} v
   */
  constructor(e) {
    super(), this.shape = e.length === 1 ? e[0] : new ks(e);
  }
  /**
   * @param {any} o
   * @param {ValidationError} [err]
   * @return {o is Array<S extends Schema<infer T> ? T : never>} o
   */
  check(e, t) {
    const s = pn(e) && ls(e, (i) => this.shape.check(i));
    return !s && t?.extend(null, "Array", ""), s;
  }
}
const Si = (...n) => new Ci(n), $l = re(Ci), El = pe((n) => pn(n));
class $i extends Ce {
  /**
   * @param {new (...args:any) => T} constructor
   * @param {((o:T) => boolean)|null} check
   */
  constructor(e, t) {
    super(), this.shape = e, this._c = t;
  }
  /**
   * @param {any} o
   * @param {ValidationError} err
   * @return {o is T}
   */
  check(e, t) {
    const s = e instanceof this.shape && (this._c == null || this._c(e));
    return !s && t?.extend(null, this.shape.name, e?.constructor.name), s;
  }
}
const Dl = (n, e = null) => new $i(n, e);
re($i);
const xl = Dl(Ce);
class Il extends Ce {
  /**
   * @param {Args} args
   */
  constructor(e) {
    super(), this.len = e.length - 1, this.args = Sl(...e.slice(-1)), this.res = e[this.len];
  }
  /**
   * @param {any} f
   * @param {ValidationError} err
   * @return {f is _LArgsToLambdaDef<Args>}
   */
  check(e, t) {
    const s = e.constructor === Function && e.length <= this.len;
    return !s && t?.extend(null, "function", typeof e), s;
  }
}
const Al = re(Il), Tl = pe((n) => typeof n == "function");
class Ll extends Ce {
  /**
   * @param {T} v
   */
  constructor(e) {
    super(), this.shape = e;
  }
  /**
   * @param {any} o
   * @param {ValidationError} [err]
   * @return {o is Intersect<UnwrapArray<T>>}
   */
  check(e, t) {
    const s = ls(this.shape, (i) => i.check(e, t));
    return !s && t?.extend(null, "Intersectinon", typeof e), s;
  }
}
re(Ll, (n) => n.shape.length > 0);
class ks extends Ce {
  static _dilutes = !0;
  /**
   * @param {Array<Schema<S>>} v
   */
  constructor(e) {
    super(), this.shape = e;
  }
  /**
   * @param {any} o
   * @param {ValidationError} [err]
   * @return {o is S}
   */
  check(e, t) {
    const s = oi(this.shape, (i) => i.check(e, t));
    return t?.extend(null, "Union", typeof e), s;
  }
}
const Ct = (...n) => n.findIndex((e) => rn.check(e)) >= 0 ? Ct(...n.map((e) => Mt(e)).map((e) => rn.check(e) ? e.shape : [e]).flat(1)) : n.length === 1 ? n[0] : new ks(n), rn = (
  /** @type {Schema<$Union<any>>} */
  re(ks)
), Ei = () => !0, on = pe(Ei), Ol = (
  /** @type {Schema<Schema<any>>} */
  re(ms, (n) => n.shape === Ei)
), ys = pe((n) => typeof n == "bigint"), Rl = (
  /** @type {Schema<Schema<BigInt>>} */
  pe((n) => n === ys)
), Di = pe((n) => typeof n == "symbol");
pe((n) => n === Di);
const ut = pe((n) => typeof n == "number"), xi = (
  /** @type {Schema<Schema<number>>} */
  pe((n) => n === ut)
), vt = pe((n) => typeof n == "string"), Ii = (
  /** @type {Schema<Schema<string>>} */
  pe((n) => n === vt)
), Sn = pe((n) => typeof n == "boolean"), Nl = (
  /** @type {Schema<Schema<Boolean>>} */
  pe((n) => n === Sn)
), Ai = _n(void 0);
re(bn, (n) => n.shape.length === 1 && n.shape[0] === void 0);
_n(void 0);
const $n = _n(null), Ml = (
  /** @type {Schema<Schema<null>>} */
  re(bn, (n) => n.shape.length === 1 && n.shape[0] === null)
);
re(Uint8Array);
re(vs, (n) => n.shape === Uint8Array);
const Ul = Ct(ut, vt, $n, Ai, ys, Sn, Di);
(() => {
  const n = (
    /** @type {$Array<$any>} */
    Si(on)
  ), e = (
    /** @type {$Record<$string,$any>} */
    bi(vt, on)
  ), t = Ct(ut, vt, $n, Sn, n, e);
  return n.shape = t, e.shape.values = t, t;
})();
const Mt = (n) => {
  if (xl.check(n))
    return (
      /** @type {any} */
      n
    );
  if (_l.check(n)) {
    const e = {};
    for (const t in n)
      e[t] = Mt(n[t]);
    return (
      /** @type {any} */
      wl(e)
    );
  } else {
    if (El.check(n))
      return (
        /** @type {any} */
        Ct(...n.map(Mt))
      );
    if (Ul.check(n))
      return (
        /** @type {any} */
        _n(n)
      );
    if (Tl.check(n))
      return (
        /** @type {any} */
        re(
          /** @type {any} */
          n
        )
      );
  }
  Ie();
}, Gs = rl ? () => {
} : (n, e) => {
  const t = new gl();
  if (!e.check(n, t))
    throw Ve(`Expected value to be of type ${e.constructor.name}.
${t.toString()}`);
};
class Vl {
  /**
   * @param {Schema<State>} [$state]
   */
  constructor(e) {
    this.patterns = [], this.$state = e;
  }
  /**
   * @template P
   * @template R
   * @param {P} pattern
   * @param {(o:NoInfer<Unwrap<ReadSchema<P>>>,s:State)=>R} handler
   * @return {PatternMatcher<State,Patterns|Pattern<Unwrap<ReadSchema<P>>,R>>}
   */
  if(e, t) {
    return this.patterns.push({ if: Mt(e), h: t }), this;
  }
  /**
   * @template R
   * @param {(o:any,s:State)=>R} h
   */
  else(e) {
    return this.if(on, e);
  }
  /**
   * @return {State extends undefined
   *   ? <In extends Unwrap<Patterns['if']>>(o:In,state?:undefined)=>PatternMatchResult<Patterns,In>
   *   : <In extends Unwrap<Patterns['if']>>(o:In,state:State)=>PatternMatchResult<Patterns,In>}
   */
  done() {
    return (
      /** @type {any} */
      (e, t) => {
        for (let s = 0; s < this.patterns.length; s++) {
          const i = this.patterns[s];
          if (i.if.check(e))
            return i.h(e, t);
        }
        throw Ve("Unhandled pattern");
      }
    );
  }
}
const Fl = (n) => new Vl(
  /** @type {any} */
  n
), Ti = (
  /** @type {any} */
  Fl(
    /** @type {Schema<prng.PRNG>} */
    on
  ).if(xi, (n, e) => Un(e, Rs, tn)).if(Ii, (n, e) => hl(e)).if(Nl, (n, e) => zs(e)).if(Rl, (n, e) => BigInt(Un(e, Rs, tn))).if(rn, (n, e) => ot(e, Vn(e, n.shape))).if(bl, (n, e) => {
    const t = {};
    for (const s in n.shape) {
      let i = n.shape[s];
      if (kl.check(i)) {
        if (zs(e))
          continue;
        i = i.shape;
      }
      t[s] = Ti(i, e);
    }
    return t;
  }).if($l, (n, e) => {
    const t = [], s = vi(e, 0, 42);
    for (let i = 0; i < s; i++)
      t.push(ot(e, n.shape));
    return t;
  }).if(mi, (n, e) => Vn(e, n.shape)).if(Ml, (n, e) => null).if(Al, (n, e) => {
    const t = ot(e, n.res);
    return () => t;
  }).if(Ol, (n, e) => ot(e, Vn(e, [
    ut,
    vt,
    $n,
    Ai,
    ys,
    Sn,
    Si(ut),
    bi(Ct("a", "b", "c"), ut)
  ]))).if(Cl, (n, e) => {
    const t = {}, s = Un(e, 0, 3);
    for (let i = 0; i < s; i++) {
      const r = ot(e, n.shape.keys), o = ot(e, n.shape.values);
      t[r] = o;
    }
    return t;
  }).done()
), ot = (n, e) => (
  /** @type {any} */
  Ti(Mt(e), n)
), En = (
  /** @type {Document} */
  typeof document < "u" ? document : {}
);
pe((n) => n.nodeType === Gl);
typeof DOMParser < "u" && new DOMParser();
pe((n) => n.nodeType === Bl);
pe((n) => n.nodeType === ql);
const jl = (n) => oo(n, (e, t) => `${t}:${e};`).join(""), Bl = En.ELEMENT_NODE, ql = En.TEXT_NODE, zl = En.DOCUMENT_NODE, Gl = En.DOCUMENT_FRAGMENT_NODE;
pe((n) => n.nodeType === zl);
const Je = Symbol, Li = Je(), Oi = Je(), Jl = Je(), Wl = Je(), Hl = Je(), Ri = Je(), Kl = Je(), ws = Je(), Xl = Je(), Yl = (n) => {
  n.length === 1 && n[0]?.constructor === Function && (n = /** @type {Array<string|Symbol|Object|number>} */
  /** @type {[function]} */
  n[0]());
  const e = [], t = [];
  let s = 0;
  for (; s < n.length; s++) {
    const i = n[s];
    if (i === void 0)
      break;
    if (i.constructor === String || i.constructor === Number)
      e.push(i);
    else if (i.constructor === Object)
      break;
  }
  for (s > 0 && t.push(e.join("")); s < n.length; s++) {
    const i = n[s];
    i instanceof Symbol || t.push(i);
  }
  return t;
}, Pl = {
  [Li]: qe("font-weight", "bold"),
  [Oi]: qe("font-weight", "normal"),
  [Jl]: qe("color", "blue"),
  [Hl]: qe("color", "green"),
  [Wl]: qe("color", "grey"),
  [Ri]: qe("color", "red"),
  [Kl]: qe("color", "purple"),
  [ws]: qe("color", "orange"),
  // not well supported in chrome when debugging node with inspector - TODO: deprecate
  [Xl]: qe("color", "black")
}, Ql = (n) => {
  n.length === 1 && n[0]?.constructor === Function && (n = /** @type {Array<string|Symbol|Object|number>} */
  /** @type {[function]} */
  n[0]());
  const e = [], t = [], s = Le();
  let i = [], r = 0;
  for (; r < n.length; r++) {
    const o = n[r], l = Pl[o];
    if (l !== void 0)
      s.set(l.left, l.right);
    else {
      if (o === void 0)
        break;
      if (o.constructor === String || o.constructor === Number) {
        const c = jl(s);
        r > 0 || c.length > 0 ? (e.push("%c" + o), t.push(c)) : e.push(o);
      } else
        break;
    }
  }
  for (r > 0 && (i = t, i.unshift(e.join(""))); r < n.length; r++) {
    const o = n[r];
    o instanceof Symbol || i.push(o);
  }
  return i;
}, Ni = ll ? Ql : Yl, Zl = (...n) => {
  console.log(...Ni(n)), Mi.forEach((e) => e.print(n));
}, ec = (...n) => {
  console.warn(...Ni(n)), n.unshift(ws), Mi.forEach((e) => e.print(n));
}, Mi = gt(), Ui = (n) => ({
  /**
   * @return {IterableIterator<T>}
   */
  [Symbol.iterator]() {
    return this;
  },
  // @ts-ignore
  next: n
}), tc = (n, e) => Ui(() => {
  let t;
  do
    t = n.next();
  while (!t.done && !e(t.value));
  return t;
}), Fn = (n, e) => Ui(() => {
  const { done: t, value: s } = n.next();
  return { done: t, value: t ? void 0 : e(s) };
});
class bs {
  /**
   * @param {number} clock
   * @param {number} len
   */
  constructor(e, t) {
    this.clock = e, this.len = t;
  }
}
class Dn {
  constructor() {
    this.clients = /* @__PURE__ */ new Map();
  }
}
const Vi = (n, e, t) => e.clients.forEach((s, i) => {
  const r = (
    /** @type {Array<GC|Item>} */
    n.doc.store.clients.get(i)
  );
  if (r != null) {
    const o = r[r.length - 1], l = o.id.clock + o.length;
    for (let c = 0, u = s[c]; c < s.length && u.clock < l; u = s[++c])
      Ki(n, r, u.clock, u.len, t);
  }
}), nc = (n, e) => {
  let t = 0, s = n.length - 1;
  for (; t <= s; ) {
    const i = Ue((t + s) / 2), r = n[i], o = r.clock;
    if (o <= e) {
      if (e < o + r.len)
        return i;
      t = i + 1;
    } else
      s = i - 1;
  }
  return null;
}, Fi = (n, e) => {
  const t = n.clients.get(e.client);
  return t !== void 0 && nc(t, e.clock) !== null;
}, _s = (n) => {
  n.clients.forEach((e) => {
    e.sort((i, r) => i.clock - r.clock);
    let t, s;
    for (t = 1, s = 1; t < e.length; t++) {
      const i = e[s - 1], r = e[t];
      i.clock + i.len >= r.clock ? e[s - 1] = new bs(i.clock, _t(i.len, r.clock + r.len - i.clock)) : (s < t && (e[s] = r), s++);
    }
    e.length = s;
  });
}, sc = (n) => {
  const e = new Dn();
  for (let t = 0; t < n.length; t++)
    n[t].clients.forEach((s, i) => {
      if (!e.clients.has(i)) {
        const r = s.slice();
        for (let o = t + 1; o < n.length; o++)
          co(r, n[o].clients.get(i) || []);
        e.clients.set(i, r);
      }
    });
  return _s(e), e;
}, ln = (n, e, t, s) => {
  Ze(n.clients, e, () => (
    /** @type {Array<DeleteItem>} */
    []
  )).push(new bs(t, s));
}, Cs = (n, e) => {
  Y(n.restEncoder, e.clients.size), nt(e.clients.entries()).sort((t, s) => s[0] - t[0]).forEach(([t, s]) => {
    n.resetDsCurVal(), Y(n.restEncoder, t);
    const i = s.length;
    Y(n.restEncoder, i);
    for (let r = 0; r < i; r++) {
      const o = s[r];
      n.writeDsClock(o.clock), n.writeDsLen(o.len);
    }
  });
}, ic = (n) => {
  const e = new Dn(), t = W(n.restDecoder);
  for (let s = 0; s < t; s++) {
    n.resetDsCurVal();
    const i = W(n.restDecoder), r = W(n.restDecoder);
    if (r > 0) {
      const o = Ze(e.clients, i, () => (
        /** @type {Array<DeleteItem>} */
        []
      ));
      for (let l = 0; l < r; l++)
        o.push(new bs(n.readDsClock(), n.readDsLen()));
    }
  }
  return e;
}, Js = (n, e, t) => {
  const s = new Dn(), i = W(n.restDecoder);
  for (let r = 0; r < i; r++) {
    n.resetDsCurVal();
    const o = W(n.restDecoder), l = W(n.restDecoder), c = t.clients.get(o) || [], u = ge(t, o);
    for (let a = 0; a < l; a++) {
      const d = n.readDsClock(), f = d + n.readDsLen();
      if (d < u) {
        u < f && ln(s, o, u, f - u);
        let h = Fe(c, d), v = c[h];
        for (!v.deleted && v.id.clock < d && (c.splice(h + 1, 0, gn(e, v, d - v.id.clock)), h++); h < c.length && (v = c[h++], v.id.clock < f); )
          v.deleted || (f < v.id.clock + v.length && c.splice(h, 0, gn(e, v, f - v.id.clock)), v.delete(e));
      } else
        ln(s, o, d, f - d);
    }
  }
  if (s.clients.size > 0) {
    const r = new xn();
    return Y(r.restEncoder, 0), Cs(r, s), r.toUint8Array();
  }
  return null;
}, ji = ui;
class St extends uo {
  /**
   * @param {DocOpts} opts configuration
   */
  constructor({ guid: e = Wo(), collectionid: t = null, gc: s = !0, gcFilter: i = () => !0, meta: r = null, autoLoad: o = !1, shouldLoad: l = !0 } = {}) {
    super(), this.gc = s, this.gcFilter = i, this.clientID = ji(), this.guid = e, this.collectionid = t, this.share = /* @__PURE__ */ new Map(), this.store = new Wi(), this._transaction = null, this._transactionCleanups = [], this.subdocs = /* @__PURE__ */ new Set(), this._item = null, this.shouldLoad = l, this.autoLoad = o, this.meta = r, this.isLoaded = !1, this.isSynced = !1, this.isDestroyed = !1, this.whenLoaded = Bs((u) => {
      this.on("load", () => {
        this.isLoaded = !0, u(this);
      });
    });
    const c = () => Bs((u) => {
      const a = (d) => {
        (d === void 0 || d === !0) && (this.off("sync", a), u());
      };
      this.on("sync", a);
    });
    this.on("sync", (u) => {
      u === !1 && this.isSynced && (this.whenSynced = c()), this.isSynced = u === void 0 || u === !0, this.isSynced && !this.isLoaded && this.emit("load", [this]);
    }), this.whenSynced = c();
  }
  /**
   * Notify the parent document that you request to load data into this subdocument (if it is a subdocument).
   *
   * `load()` might be used in the future to request any provider to load the most current data.
   *
   * It is safe to call `load()` multiple times.
   */
  load() {
    const e = this._item;
    e !== null && !this.shouldLoad && Z(
      /** @type {any} */
      e.parent.doc,
      (t) => {
        t.subdocsLoaded.add(this);
      },
      null,
      !0
    ), this.shouldLoad = !0;
  }
  getSubdocs() {
    return this.subdocs;
  }
  getSubdocGuids() {
    return new Set(nt(this.subdocs).map((e) => e.guid));
  }
  /**
   * Changes that happen inside of a transaction are bundled. This means that
   * the observer fires _after_ the transaction is finished and that all changes
   * that happened inside of the transaction are sent as one message to the
   * other peers.
   *
   * @template T
   * @param {function(Transaction):T} f The function that should be executed as a transaction
   * @param {any} [origin] Origin of who started the transaction. Will be stored on transaction.origin
   * @return T
   *
   * @public
   */
  transact(e, t = null) {
    return Z(this, e, t);
  }
  /**
   * Define a shared data type.
   *
   * Multiple calls of `ydoc.get(name, TypeConstructor)` yield the same result
   * and do not overwrite each other. I.e.
   * `ydoc.get(name, Y.Array) === ydoc.get(name, Y.Array)`
   *
   * After this method is called, the type is also available on `ydoc.share.get(name)`.
   *
   * *Best Practices:*
   * Define all types right after the Y.Doc instance is created and store them in a separate object.
   * Also use the typed methods `getText(name)`, `getArray(name)`, ..
   *
   * @template {typeof AbstractType<any>} Type
   * @example
   *   const ydoc = new Y.Doc(..)
   *   const appState = {
   *     document: ydoc.getText('document')
   *     comments: ydoc.getArray('comments')
   *   }
   *
   * @param {string} name
   * @param {Type} TypeConstructor The constructor of the type definition. E.g. Y.Text, Y.Array, Y.Map, ...
   * @return {InstanceType<Type>} The created type. Constructed with TypeConstructor
   *
   * @public
   */
  get(e, t = (
    /** @type {any} */
    ke
  )) {
    const s = Ze(this.share, e, () => {
      const r = new t();
      return r._integrate(this, null), r;
    }), i = s.constructor;
    if (t !== ke && i !== t)
      if (i === ke) {
        const r = new t();
        r._map = s._map, s._map.forEach(
          /** @param {Item?} n */
          (o) => {
            for (; o !== null; o = o.left)
              o.parent = r;
          }
        ), r._start = s._start;
        for (let o = r._start; o !== null; o = o.right)
          o.parent = r;
        return r._length = s._length, this.share.set(e, r), r._integrate(this, null), /** @type {InstanceType<Type>} */
        r;
      } else
        throw new Error(`Type with the name ${e} has already been defined with a different constructor`);
    return (
      /** @type {InstanceType<Type>} */
      s
    );
  }
  /**
   * @template T
   * @param {string} [name]
   * @return {YArray<T>}
   *
   * @public
   */
  getArray(e = "") {
    return (
      /** @type {YArray<T>} */
      this.get(e, ht)
    );
  }
  /**
   * @param {string} [name]
   * @return {YText}
   *
   * @public
   */
  getText(e = "") {
    return this.get(e, kt);
  }
  /**
   * @template T
   * @param {string} [name]
   * @return {YMap<T>}
   *
   * @public
   */
  getMap(e = "") {
    return (
      /** @type {YMap<T>} */
      this.get(e, mt)
    );
  }
  /**
   * @param {string} [name]
   * @return {YXmlElement}
   *
   * @public
   */
  getXmlElement(e = "") {
    return (
      /** @type {YXmlElement<{[key:string]:string}>} */
      this.get(e, yt)
    );
  }
  /**
   * @param {string} [name]
   * @return {YXmlFragment}
   *
   * @public
   */
  getXmlFragment(e = "") {
    return this.get(e, st);
  }
  /**
   * Converts the entire document into a js object, recursively traversing each yjs type
   * Doesn't log types that have not been defined (using ydoc.getType(..)).
   *
   * @deprecated Do not use this method and rather call toJSON directly on the shared types.
   *
   * @return {Object<string, any>}
   */
  toJSON() {
    const e = {};
    return this.share.forEach((t, s) => {
      e[s] = t.toJSON();
    }), e;
  }
  /**
   * Emit `destroy` event and unregister all event handlers.
   */
  destroy() {
    this.isDestroyed = !0, nt(this.subdocs).forEach((t) => t.destroy());
    const e = this._item;
    if (e !== null) {
      this._item = null;
      const t = (
        /** @type {ContentDoc} */
        e.content
      );
      t.doc = new St({ guid: this.guid, ...t.opts, shouldLoad: !1 }), t.doc._item = e, Z(
        /** @type {any} */
        e.parent.doc,
        (s) => {
          const i = t.doc;
          e.deleted || s.subdocsAdded.add(i), s.subdocsRemoved.add(this);
        },
        null,
        !0
      );
    }
    this.emit("destroyed", [!0]), this.emit("destroy", [this]), super.destroy();
  }
}
class rc {
  /**
   * @param {decoding.Decoder} decoder
   */
  constructor(e) {
    this.restDecoder = e;
  }
  resetDsCurVal() {
  }
  /**
   * @return {number}
   */
  readDsClock() {
    return W(this.restDecoder);
  }
  /**
   * @return {number}
   */
  readDsLen() {
    return W(this.restDecoder);
  }
}
class Bi extends rc {
  /**
   * @return {ID}
   */
  readLeftID() {
    return H(W(this.restDecoder), W(this.restDecoder));
  }
  /**
   * @return {ID}
   */
  readRightID() {
    return H(W(this.restDecoder), W(this.restDecoder));
  }
  /**
   * Read the next client id.
   * Use this in favor of readID whenever possible to reduce the number of objects created.
   */
  readClient() {
    return W(this.restDecoder);
  }
  /**
   * @return {number} info An unsigned 8-bit integer
   */
  readInfo() {
    return pt(this.restDecoder);
  }
  /**
   * @return {string}
   */
  readString() {
    return at(this.restDecoder);
  }
  /**
   * @return {boolean} isKey
   */
  readParentInfo() {
    return W(this.restDecoder) === 1;
  }
  /**
   * @return {number} info An unsigned 8-bit integer
   */
  readTypeRef() {
    return W(this.restDecoder);
  }
  /**
   * Write len of a struct - well suited for Opt RLE encoder.
   *
   * @return {number} len
   */
  readLen() {
    return W(this.restDecoder);
  }
  /**
   * @return {any}
   */
  readAny() {
    return Ot(this.restDecoder);
  }
  /**
   * @return {Uint8Array}
   */
  readBuf() {
    return al(Ee(this.restDecoder));
  }
  /**
   * Legacy implementation uses JSON parse. We use any-decoding in v2.
   *
   * @return {any}
   */
  readJSON() {
    return JSON.parse(at(this.restDecoder));
  }
  /**
   * @return {string}
   */
  readKey() {
    return at(this.restDecoder);
  }
}
class oc {
  /**
   * @param {decoding.Decoder} decoder
   */
  constructor(e) {
    this.dsCurrVal = 0, this.restDecoder = e;
  }
  resetDsCurVal() {
    this.dsCurrVal = 0;
  }
  /**
   * @return {number}
   */
  readDsClock() {
    return this.dsCurrVal += W(this.restDecoder), this.dsCurrVal;
  }
  /**
   * @return {number}
   */
  readDsLen() {
    const e = W(this.restDecoder) + 1;
    return this.dsCurrVal += e, e;
  }
}
class cn extends oc {
  /**
   * @param {decoding.Decoder} decoder
   */
  constructor(e) {
    super(e), this.keys = [], W(e), this.keyClockDecoder = new Mn(Ee(e)), this.clientDecoder = new Pt(Ee(e)), this.leftClockDecoder = new Mn(Ee(e)), this.rightClockDecoder = new Mn(Ee(e)), this.infoDecoder = new js(Ee(e), pt), this.stringDecoder = new zo(Ee(e)), this.parentInfoDecoder = new js(Ee(e), pt), this.typeRefDecoder = new Pt(Ee(e)), this.lenDecoder = new Pt(Ee(e));
  }
  /**
   * @return {ID}
   */
  readLeftID() {
    return new dt(this.clientDecoder.read(), this.leftClockDecoder.read());
  }
  /**
   * @return {ID}
   */
  readRightID() {
    return new dt(this.clientDecoder.read(), this.rightClockDecoder.read());
  }
  /**
   * Read the next client id.
   * Use this in favor of readID whenever possible to reduce the number of objects created.
   */
  readClient() {
    return this.clientDecoder.read();
  }
  /**
   * @return {number} info An unsigned 8-bit integer
   */
  readInfo() {
    return (
      /** @type {number} */
      this.infoDecoder.read()
    );
  }
  /**
   * @return {string}
   */
  readString() {
    return this.stringDecoder.read();
  }
  /**
   * @return {boolean}
   */
  readParentInfo() {
    return this.parentInfoDecoder.read() === 1;
  }
  /**
   * @return {number} An unsigned 8-bit integer
   */
  readTypeRef() {
    return this.typeRefDecoder.read();
  }
  /**
   * Write len of a struct - well suited for Opt RLE encoder.
   *
   * @return {number}
   */
  readLen() {
    return this.lenDecoder.read();
  }
  /**
   * @return {any}
   */
  readAny() {
    return Ot(this.restDecoder);
  }
  /**
   * @return {Uint8Array}
   */
  readBuf() {
    return Ee(this.restDecoder);
  }
  /**
   * This is mainly here for legacy purposes.
   *
   * Initial we incoded objects using JSON. Now we use the much faster lib0/any-encoder. This method mainly exists for legacy purposes for the v1 encoder.
   *
   * @return {any}
   */
  readJSON() {
    return Ot(this.restDecoder);
  }
  /**
   * @return {string}
   */
  readKey() {
    const e = this.keyClockDecoder.read();
    if (e < this.keys.length)
      return this.keys[e];
    {
      const t = this.stringDecoder.read();
      return this.keys.push(t), t;
    }
  }
}
class lc {
  constructor() {
    this.restEncoder = mn();
  }
  toUint8Array() {
    return Me(this.restEncoder);
  }
  resetDsCurVal() {
  }
  /**
   * @param {number} clock
   */
  writeDsClock(e) {
    Y(this.restEncoder, e);
  }
  /**
   * @param {number} len
   */
  writeDsLen(e) {
    Y(this.restEncoder, e);
  }
}
class qi extends lc {
  /**
   * @param {ID} id
   */
  writeLeftID(e) {
    Y(this.restEncoder, e.client), Y(this.restEncoder, e.clock);
  }
  /**
   * @param {ID} id
   */
  writeRightID(e) {
    Y(this.restEncoder, e.client), Y(this.restEncoder, e.clock);
  }
  /**
   * Use writeClient and writeClock instead of writeID if possible.
   * @param {number} client
   */
  writeClient(e) {
    Y(this.restEncoder, e);
  }
  /**
   * @param {number} info An unsigned 8-bit integer
   */
  writeInfo(e) {
    Qn(this.restEncoder, e);
  }
  /**
   * @param {string} s
   */
  writeString(e) {
    ct(this.restEncoder, e);
  }
  /**
   * @param {boolean} isYKey
   */
  writeParentInfo(e) {
    Y(this.restEncoder, e ? 1 : 0);
  }
  /**
   * @param {number} info An unsigned 8-bit integer
   */
  writeTypeRef(e) {
    Y(this.restEncoder, e);
  }
  /**
   * Write len of a struct - well suited for Opt RLE encoder.
   *
   * @param {number} len
   */
  writeLen(e) {
    Y(this.restEncoder, e);
  }
  /**
   * @param {any} any
   */
  writeAny(e) {
    Lt(this.restEncoder, e);
  }
  /**
   * @param {Uint8Array} buf
   */
  writeBuf(e) {
    $e(this.restEncoder, e);
  }
  /**
   * @param {any} embed
   */
  writeJSON(e) {
    ct(this.restEncoder, JSON.stringify(e));
  }
  /**
   * @param {string} key
   */
  writeKey(e) {
    ct(this.restEncoder, e);
  }
}
class cc {
  constructor() {
    this.restEncoder = mn(), this.dsCurrVal = 0;
  }
  toUint8Array() {
    return Me(this.restEncoder);
  }
  resetDsCurVal() {
    this.dsCurrVal = 0;
  }
  /**
   * @param {number} clock
   */
  writeDsClock(e) {
    const t = e - this.dsCurrVal;
    this.dsCurrVal = e, Y(this.restEncoder, t);
  }
  /**
   * @param {number} len
   */
  writeDsLen(e) {
    e === 0 && Ie(), Y(this.restEncoder, e - 1), this.dsCurrVal += e;
  }
}
class xn extends cc {
  constructor() {
    super(), this.keyMap = /* @__PURE__ */ new Map(), this.keyClock = 0, this.keyClockEncoder = new Nn(), this.clientEncoder = new Yt(), this.leftClockEncoder = new Nn(), this.rightClockEncoder = new Nn(), this.infoEncoder = new Us(Qn), this.stringEncoder = new Lo(), this.parentInfoEncoder = new Us(Qn), this.typeRefEncoder = new Yt(), this.lenEncoder = new Yt();
  }
  toUint8Array() {
    const e = mn();
    return Y(e, 0), $e(e, this.keyClockEncoder.toUint8Array()), $e(e, this.clientEncoder.toUint8Array()), $e(e, this.leftClockEncoder.toUint8Array()), $e(e, this.rightClockEncoder.toUint8Array()), $e(e, Me(this.infoEncoder)), $e(e, this.stringEncoder.toUint8Array()), $e(e, Me(this.parentInfoEncoder)), $e(e, this.typeRefEncoder.toUint8Array()), $e(e, this.lenEncoder.toUint8Array()), kn(e, Me(this.restEncoder)), Me(e);
  }
  /**
   * @param {ID} id
   */
  writeLeftID(e) {
    this.clientEncoder.write(e.client), this.leftClockEncoder.write(e.clock);
  }
  /**
   * @param {ID} id
   */
  writeRightID(e) {
    this.clientEncoder.write(e.client), this.rightClockEncoder.write(e.clock);
  }
  /**
   * @param {number} client
   */
  writeClient(e) {
    this.clientEncoder.write(e);
  }
  /**
   * @param {number} info An unsigned 8-bit integer
   */
  writeInfo(e) {
    this.infoEncoder.write(e);
  }
  /**
   * @param {string} s
   */
  writeString(e) {
    this.stringEncoder.write(e);
  }
  /**
   * @param {boolean} isYKey
   */
  writeParentInfo(e) {
    this.parentInfoEncoder.write(e ? 1 : 0);
  }
  /**
   * @param {number} info An unsigned 8-bit integer
   */
  writeTypeRef(e) {
    this.typeRefEncoder.write(e);
  }
  /**
   * Write len of a struct - well suited for Opt RLE encoder.
   *
   * @param {number} len
   */
  writeLen(e) {
    this.lenEncoder.write(e);
  }
  /**
   * @param {any} any
   */
  writeAny(e) {
    Lt(this.restEncoder, e);
  }
  /**
   * @param {Uint8Array} buf
   */
  writeBuf(e) {
    $e(this.restEncoder, e);
  }
  /**
   * This is mainly here for legacy purposes.
   *
   * Initial we incoded objects using JSON. Now we use the much faster lib0/any-encoder. This method mainly exists for legacy purposes for the v1 encoder.
   *
   * @param {any} embed
   */
  writeJSON(e) {
    Lt(this.restEncoder, e);
  }
  /**
   * Property keys are often reused. For example, in y-prosemirror the key `bold` might
   * occur very often. For a 3d application, the key `position` might occur very often.
   *
   * We cache these keys in a Map and refer to them via a unique number.
   *
   * @param {string} key
   */
  writeKey(e) {
    const t = this.keyMap.get(e);
    t === void 0 ? (this.keyClockEncoder.write(this.keyClock++), this.stringEncoder.write(e)) : this.keyClockEncoder.write(t);
  }
}
const ac = (n, e, t, s) => {
  s = _t(s, e[0].id.clock);
  const i = Fe(e, s);
  Y(n.restEncoder, e.length - i), n.writeClient(t), Y(n.restEncoder, s);
  const r = e[i];
  r.write(n, s - r.id.clock);
  for (let o = i + 1; o < e.length; o++)
    e[o].write(n, 0);
}, zi = (n, e, t) => {
  const s = /* @__PURE__ */ new Map();
  t.forEach((i, r) => {
    ge(e, r) > i && s.set(r, i);
  }), Ss(e).forEach((i, r) => {
    t.has(r) || s.set(r, 0);
  }), Y(n.restEncoder, s.size), nt(s.entries()).sort((i, r) => r[0] - i[0]).forEach(([i, r]) => {
    ac(
      n,
      /** @type {Array<GC|Item>} */
      e.clients.get(i),
      i,
      r
    );
  });
}, uc = (n, e) => {
  const t = Le(), s = W(n.restDecoder);
  for (let i = 0; i < s; i++) {
    const r = W(n.restDecoder), o = new Array(r), l = n.readClient();
    let c = W(n.restDecoder);
    t.set(l, { i: 0, refs: o });
    for (let u = 0; u < r; u++) {
      const a = n.readInfo();
      switch (vn & a) {
        case 0: {
          const d = n.readLen();
          o[u] = new xe(H(l, c), d), c += d;
          break;
        }
        case 10: {
          const d = W(n.restDecoder);
          o[u] = new Ae(H(l, c), d), c += d;
          break;
        }
        default: {
          const d = (a & (Ge | De)) === 0, f = new ae(
            H(l, c),
            null,
            // left
            (a & De) === De ? n.readLeftID() : null,
            // origin
            null,
            // right
            (a & Ge) === Ge ? n.readRightID() : null,
            // right origin
            d ? n.readParentInfo() ? e.get(n.readString()) : n.readLeftID() : null,
            // parent
            d && (a & At) === At ? n.readString() : null,
            // parentSub
            fr(n, a)
            // item content
          );
          o[u] = f, c += f.length;
        }
      }
    }
  }
  return t;
}, dc = (n, e, t) => {
  const s = [];
  let i = nt(t.keys()).sort((h, v) => h - v);
  if (i.length === 0)
    return null;
  const r = () => {
    if (i.length === 0)
      return null;
    let h = (
      /** @type {{i:number,refs:Array<GC|Item>}} */
      t.get(i[i.length - 1])
    );
    for (; h.refs.length === h.i; )
      if (i.pop(), i.length > 0)
        h = /** @type {{i:number,refs:Array<GC|Item>}} */
        t.get(i[i.length - 1]);
      else
        return null;
    return h;
  };
  let o = r();
  if (o === null)
    return null;
  const l = new Wi(), c = /* @__PURE__ */ new Map(), u = (h, v) => {
    const w = c.get(h);
    (w == null || w > v) && c.set(h, v);
  };
  let a = (
    /** @type {any} */
    o.refs[
      /** @type {any} */
      o.i++
    ]
  );
  const d = /* @__PURE__ */ new Map(), f = () => {
    for (const h of s) {
      const v = h.id.client, w = t.get(v);
      w ? (w.i--, l.clients.set(v, w.refs.slice(w.i)), t.delete(v), w.i = 0, w.refs = []) : l.clients.set(v, [h]), i = i.filter((q) => q !== v);
    }
    s.length = 0;
  };
  for (; ; ) {
    if (a.constructor !== Ae) {
      const v = Ze(d, a.id.client, () => ge(e, a.id.client)) - a.id.clock;
      if (v < 0)
        s.push(a), u(a.id.client, a.id.clock - 1), f();
      else {
        const w = a.getMissing(n, e);
        if (w !== null) {
          s.push(a);
          const q = t.get(
            /** @type {number} */
            w
          ) || { refs: [], i: 0 };
          if (q.refs.length === q.i)
            u(
              /** @type {number} */
              w,
              ge(e, w)
            ), f();
          else {
            a = q.refs[q.i++];
            continue;
          }
        } else (v === 0 || v < a.length) && (a.integrate(n, v), d.set(a.id.client, a.id.clock + a.length));
      }
    }
    if (s.length > 0)
      a = /** @type {GC|Item} */
      s.pop();
    else if (o !== null && o.i < o.refs.length)
      a = /** @type {GC|Item} */
      o.refs[o.i++];
    else {
      if (o = r(), o === null)
        break;
      a = /** @type {GC|Item} */
      o.refs[o.i++];
    }
  }
  if (l.clients.size > 0) {
    const h = new xn();
    return zi(h, l, /* @__PURE__ */ new Map()), Y(h.restEncoder, 0), { missing: c, update: h.toUint8Array() };
  }
  return null;
}, hc = (n, e) => zi(n, e.doc.store, e.beforeState), fc = (n, e, t, s = new cn(n)) => Z(e, (i) => {
  i.local = !1;
  let r = !1;
  const o = i.doc, l = o.store, c = uc(s, o), u = dc(i, l, c), a = l.pendingStructs;
  if (a) {
    for (const [f, h] of a.missing)
      if (h < ge(l, f)) {
        r = !0;
        break;
      }
    if (u) {
      for (const [f, h] of u.missing) {
        const v = a.missing.get(f);
        (v == null || v > h) && a.missing.set(f, h);
      }
      a.update = is([a.update, u.update]);
    }
  } else
    l.pendingStructs = u;
  const d = Js(s, i, l);
  if (l.pendingDs) {
    const f = new cn(us(l.pendingDs));
    W(f.restDecoder);
    const h = Js(f, i, l);
    d && h ? l.pendingDs = is([d, h]) : l.pendingDs = d || h;
  } else
    l.pendingDs = d;
  if (r) {
    const f = (
      /** @type {{update: Uint8Array}} */
      l.pendingStructs.update
    );
    l.pendingStructs = null, Gi(i.doc, f);
  }
}, t, !1), Gi = (n, e, t, s = cn) => {
  const i = us(e);
  fc(i, n, t, new s(i));
}, jn = (n, e, t) => Gi(n, e, t, Bi);
class gc {
  constructor() {
    this.l = [];
  }
}
const Ws = () => new gc(), Hs = (n, e) => n.l.push(e), Ks = (n, e) => {
  const t = n.l, s = t.length;
  n.l = t.filter((i) => e !== i), s === n.l.length && console.error("[yjs] Tried to remove event handler that doesn't exist.");
}, Ji = (n, e, t) => gs(n.l, [e, t]);
class dt {
  /**
   * @param {number} client client id
   * @param {number} clock unique per client id, continuous number
   */
  constructor(e, t) {
    this.client = e, this.clock = t;
  }
}
const Jt = (n, e) => n === e || n !== null && e !== null && n.client === e.client && n.clock === e.clock, H = (n, e) => new dt(n, e), pc = (n) => {
  for (const [e, t] of n.doc.share.entries())
    if (t === n)
      return e;
  throw Ie();
}, lt = (n, e) => e === void 0 ? !n.deleted : e.sv.has(n.id.client) && (e.sv.get(n.id.client) || 0) > n.id.clock && !Fi(e.ds, n.id), ns = (n, e) => {
  const t = Ze(n.meta, ns, gt), s = n.doc.store;
  t.has(e) || (e.sv.forEach((i, r) => {
    i < ge(s, r) && Qe(n, H(r, i));
  }), Vi(n, e.ds, (i) => {
  }), t.add(e));
};
class Wi {
  constructor() {
    this.clients = /* @__PURE__ */ new Map(), this.pendingStructs = null, this.pendingDs = null;
  }
}
const Ss = (n) => {
  const e = /* @__PURE__ */ new Map();
  return n.clients.forEach((t, s) => {
    const i = t[t.length - 1];
    e.set(s, i.id.clock + i.length);
  }), e;
}, ge = (n, e) => {
  const t = n.clients.get(e);
  if (t === void 0)
    return 0;
  const s = t[t.length - 1];
  return s.id.clock + s.length;
}, Hi = (n, e) => {
  let t = n.clients.get(e.id.client);
  if (t === void 0)
    t = [], n.clients.set(e.id.client, t);
  else {
    const s = t[t.length - 1];
    if (s.id.clock + s.length !== e.id.clock)
      throw Ie();
  }
  t.push(e);
}, Fe = (n, e) => {
  let t = 0, s = n.length - 1, i = n[s], r = i.id.clock;
  if (r === e)
    return s;
  let o = Ue(e / (r + i.length - 1) * s);
  for (; t <= s; ) {
    if (i = n[o], r = i.id.clock, r <= e) {
      if (e < r + i.length)
        return o;
      t = o + 1;
    } else
      s = o - 1;
    o = Ue((t + s) / 2);
  }
  throw Ie();
}, vc = (n, e) => {
  const t = n.clients.get(e.client);
  return t[Fe(t, e.clock)];
}, Bn = (
  /** @type {function(StructStore,ID):Item} */
  vc
), ss = (n, e, t) => {
  const s = Fe(e, t), i = e[s];
  return i.id.clock < t && i instanceof ae ? (e.splice(s + 1, 0, gn(n, i, t - i.id.clock)), s + 1) : s;
}, Qe = (n, e) => {
  const t = (
    /** @type {Array<Item>} */
    n.doc.store.clients.get(e.client)
  );
  return t[ss(n, t, e.clock)];
}, Xs = (n, e, t) => {
  const s = e.clients.get(t.client), i = Fe(s, t.clock), r = s[i];
  return t.clock !== r.id.clock + r.length - 1 && r.constructor !== xe && s.splice(i + 1, 0, gn(n, r, t.clock - r.id.clock + 1)), r;
}, mc = (n, e, t) => {
  const s = (
    /** @type {Array<GC|Item>} */
    n.clients.get(e.id.client)
  );
  s[Fe(s, e.id.clock)] = t;
}, Ki = (n, e, t, s, i) => {
  if (s === 0)
    return;
  const r = t + s;
  let o = ss(n, e, t), l;
  do
    l = e[o++], r < l.id.clock + l.length && ss(n, e, r), i(l);
  while (o < e.length && e[o].id.clock < r);
};
class kc {
  /**
   * @param {Doc} doc
   * @param {any} origin
   * @param {boolean} local
   */
  constructor(e, t, s) {
    this.doc = e, this.deleteSet = new Dn(), this.beforeState = Ss(e.store), this.afterState = /* @__PURE__ */ new Map(), this.changed = /* @__PURE__ */ new Map(), this.changedParentTypes = /* @__PURE__ */ new Map(), this._mergeStructs = [], this.origin = t, this.meta = /* @__PURE__ */ new Map(), this.local = s, this.subdocsAdded = /* @__PURE__ */ new Set(), this.subdocsRemoved = /* @__PURE__ */ new Set(), this.subdocsLoaded = /* @__PURE__ */ new Set(), this._needFormattingCleanup = !1;
  }
}
const Ys = (n, e) => e.deleteSet.clients.size === 0 && !lo(e.afterState, (t, s) => e.beforeState.get(s) !== t) ? !1 : (_s(e.deleteSet), hc(n, e), Cs(n, e.deleteSet), !0), Ps = (n, e, t) => {
  const s = e._item;
  (s === null || s.id.clock < (n.beforeState.get(s.id.client) || 0) && !s.deleted) && Ze(n.changed, e, gt).add(t);
}, Zt = (n, e) => {
  let t = n[e], s = n[e - 1], i = e;
  for (; i > 0; t = s, s = n[--i - 1]) {
    if (s.deleted === t.deleted && s.constructor === t.constructor && s.mergeWith(t)) {
      t instanceof ae && t.parentSub !== null && /** @type {AbstractType<any>} */
      t.parent._map.get(t.parentSub) === t && t.parent._map.set(
        t.parentSub,
        /** @type {Item} */
        s
      );
      continue;
    }
    break;
  }
  const r = e - i;
  return r && n.splice(e + 1 - r, r), r;
}, yc = (n, e, t) => {
  for (const [s, i] of n.clients.entries()) {
    const r = (
      /** @type {Array<GC|Item>} */
      e.clients.get(s)
    );
    for (let o = i.length - 1; o >= 0; o--) {
      const l = i[o], c = l.clock + l.len;
      for (let u = Fe(r, l.clock), a = r[u]; u < r.length && a.id.clock < c; a = r[++u]) {
        const d = r[u];
        if (l.clock + l.len <= d.id.clock)
          break;
        d instanceof ae && d.deleted && !d.keep && t(d) && d.gc(e, !1);
      }
    }
  }
}, wc = (n, e) => {
  n.clients.forEach((t, s) => {
    const i = (
      /** @type {Array<GC|Item>} */
      e.clients.get(s)
    );
    for (let r = t.length - 1; r >= 0; r--) {
      const o = t[r], l = li(i.length - 1, 1 + Fe(i, o.clock + o.len - 1));
      for (let c = l, u = i[c]; c > 0 && u.id.clock >= o.clock; u = i[c])
        c -= 1 + Zt(i, c);
    }
  });
}, Xi = (n, e) => {
  if (e < n.length) {
    const t = n[e], s = t.doc, i = s.store, r = t.deleteSet, o = t._mergeStructs;
    try {
      _s(r), t.afterState = Ss(t.doc.store), s.emit("beforeObserverCalls", [t, s]);
      const l = [];
      t.changed.forEach(
        (c, u) => l.push(() => {
          (u._item === null || !u._item.deleted) && u._callObserver(t, c);
        })
      ), l.push(() => {
        t.changedParentTypes.forEach((c, u) => {
          u._dEH.l.length > 0 && (u._item === null || !u._item.deleted) && l.push(() => {
            c = c.filter(
              (a) => a.target._item === null || !a.target._item.deleted
            ), c.forEach((a) => {
              a.currentTarget = u, a._path = null;
            }), c.sort((a, d) => a.path.length - d.path.length), Ji(u._dEH, c, t);
          });
        }), l.push(() => s.emit("afterTransaction", [t, s])), l.push(() => {
          t._needFormattingCleanup && jc(t);
        });
      }), gs(l, []);
    } finally {
      s.gc && yc(r, i, s.gcFilter), wc(r, i), t.afterState.forEach((a, d) => {
        const f = t.beforeState.get(d) || 0;
        if (f !== a) {
          const h = (
            /** @type {Array<GC|Item>} */
            i.clients.get(d)
          ), v = _t(Fe(h, f), 1);
          for (let w = h.length - 1; w >= v; )
            w -= 1 + Zt(h, w);
        }
      });
      for (let a = o.length - 1; a >= 0; a--) {
        const { client: d, clock: f } = o[a].id, h = (
          /** @type {Array<GC|Item>} */
          i.clients.get(d)
        ), v = Fe(h, f);
        v + 1 < h.length && Zt(h, v + 1) > 1 || v > 0 && Zt(h, v);
      }
      if (!t.local && t.afterState.get(s.clientID) !== t.beforeState.get(s.clientID) && (Zl(ws, Li, "[yjs] ", Oi, Ri, "Changed the client-id because another client seems to be using it."), s.clientID = ji()), s.emit("afterTransactionCleanup", [t, s]), s._observers.has("update")) {
        const a = new qi();
        Ys(a, t) && s.emit("update", [a.toUint8Array(), t.origin, s, t]);
      }
      if (s._observers.has("updateV2")) {
        const a = new xn();
        Ys(a, t) && s.emit("updateV2", [a.toUint8Array(), t.origin, s, t]);
      }
      const { subdocsAdded: l, subdocsLoaded: c, subdocsRemoved: u } = t;
      (l.size > 0 || u.size > 0 || c.size > 0) && (l.forEach((a) => {
        a.clientID = s.clientID, a.collectionid == null && (a.collectionid = s.collectionid), s.subdocs.add(a);
      }), u.forEach((a) => s.subdocs.delete(a)), s.emit("subdocs", [{ loaded: c, added: l, removed: u }, s, t]), u.forEach((a) => a.destroy())), n.length <= e + 1 ? (s._transactionCleanups = [], s.emit("afterAllTransactions", [s, n])) : Xi(n, e + 1);
    }
  }
}, Z = (n, e, t = null, s = !0) => {
  const i = n._transactionCleanups;
  let r = !1, o = null;
  n._transaction === null && (r = !0, n._transaction = new kc(n, t, s), i.push(n._transaction), i.length === 1 && n.emit("beforeAllTransactions", [n]), n.emit("beforeTransaction", [n._transaction, n]));
  try {
    o = e(n._transaction);
  } finally {
    if (r) {
      const l = n._transaction === i[0];
      n._transaction = null, l && Xi(i, 0);
    }
  }
  return o;
};
function* bc(n) {
  const e = W(n.restDecoder);
  for (let t = 0; t < e; t++) {
    const s = W(n.restDecoder), i = n.readClient();
    let r = W(n.restDecoder);
    for (let o = 0; o < s; o++) {
      const l = n.readInfo();
      if (l === 10) {
        const c = W(n.restDecoder);
        yield new Ae(H(i, r), c), r += c;
      } else if ((vn & l) !== 0) {
        const c = (l & (Ge | De)) === 0, u = new ae(
          H(i, r),
          null,
          // left
          (l & De) === De ? n.readLeftID() : null,
          // origin
          null,
          // right
          (l & Ge) === Ge ? n.readRightID() : null,
          // right origin
          // @ts-ignore Force writing a string here.
          c ? n.readParentInfo() ? n.readString() : n.readLeftID() : null,
          // parent
          c && (l & At) === At ? n.readString() : null,
          // parentSub
          fr(n, l)
          // item content
        );
        yield u, r += u.length;
      } else {
        const c = n.readLen();
        yield new xe(H(i, r), c), r += c;
      }
    }
  }
}
class _c {
  /**
   * @param {UpdateDecoderV1 | UpdateDecoderV2} decoder
   * @param {boolean} filterSkips
   */
  constructor(e, t) {
    this.gen = bc(e), this.curr = null, this.done = !1, this.filterSkips = t, this.next();
  }
  /**
   * @return {Item | GC | Skip |null}
   */
  next() {
    do
      this.curr = this.gen.next().value || null;
    while (this.filterSkips && this.curr !== null && this.curr.constructor === Ae);
    return this.curr;
  }
}
class Cc {
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   */
  constructor(e) {
    this.currClient = 0, this.startClock = 0, this.written = 0, this.encoder = e, this.clientStructs = [];
  }
}
const Sc = (n) => is(n, Bi, qi), $c = (n, e) => {
  if (n.constructor === xe) {
    const { client: t, clock: s } = n.id;
    return new xe(H(t, s + e), n.length - e);
  } else if (n.constructor === Ae) {
    const { client: t, clock: s } = n.id;
    return new Ae(H(t, s + e), n.length - e);
  } else {
    const t = (
      /** @type {Item} */
      n
    ), { client: s, clock: i } = t.id;
    return new ae(
      H(s, i + e),
      null,
      H(s, i + e - 1),
      null,
      t.rightOrigin,
      t.parent,
      t.parentSub,
      t.content.splice(e)
    );
  }
}, is = (n, e = cn, t = xn) => {
  if (n.length === 1)
    return n[0];
  const s = n.map((a) => new e(us(a)));
  let i = s.map((a) => new _c(a, !0)), r = null;
  const o = new t(), l = new Cc(o);
  for (; i = i.filter((f) => f.curr !== null), i.sort(
    /** @type {function(any,any):number} */
    (f, h) => {
      if (f.curr.id.client === h.curr.id.client) {
        const v = f.curr.id.clock - h.curr.id.clock;
        return v === 0 ? f.curr.constructor === h.curr.constructor ? 0 : f.curr.constructor === Ae ? 1 : -1 : v;
      } else
        return h.curr.id.client - f.curr.id.client;
    }
  ), i.length !== 0; ) {
    const a = i[0], d = (
      /** @type {Item | GC} */
      a.curr.id.client
    );
    if (r !== null) {
      let f = (
        /** @type {Item | GC | null} */
        a.curr
      ), h = !1;
      for (; f !== null && f.id.clock + f.length <= r.struct.id.clock + r.struct.length && f.id.client >= r.struct.id.client; )
        f = a.next(), h = !0;
      if (f === null || // current decoder is empty
      f.id.client !== d || // check whether there is another decoder that has has updates from `firstClient`
      h && f.id.clock > r.struct.id.clock + r.struct.length)
        continue;
      if (d !== r.struct.id.client)
        xt(l, r.struct, r.offset), r = { struct: f, offset: 0 }, a.next();
      else if (r.struct.id.clock + r.struct.length < f.id.clock)
        if (r.struct.constructor === Ae)
          r.struct.length = f.id.clock + f.length - r.struct.id.clock;
        else {
          xt(l, r.struct, r.offset);
          const v = f.id.clock - r.struct.id.clock - r.struct.length;
          r = { struct: new Ae(H(d, r.struct.id.clock + r.struct.length), v), offset: 0 };
        }
      else {
        const v = r.struct.id.clock + r.struct.length - f.id.clock;
        v > 0 && (r.struct.constructor === Ae ? r.struct.length -= v : f = $c(f, v)), r.struct.mergeWith(
          /** @type {any} */
          f
        ) || (xt(l, r.struct, r.offset), r = { struct: f, offset: 0 }, a.next());
      }
    } else
      r = { struct: (
        /** @type {Item | GC} */
        a.curr
      ), offset: 0 }, a.next();
    for (let f = a.curr; f !== null && f.id.client === d && f.id.clock === r.struct.id.clock + r.struct.length && f.constructor !== Ae; f = a.next())
      xt(l, r.struct, r.offset), r = { struct: f, offset: 0 };
  }
  r !== null && (xt(l, r.struct, r.offset), r = null), Ec(l);
  const c = s.map((a) => ic(a)), u = sc(c);
  return Cs(o, u), o.toUint8Array();
}, Yi = (n) => {
  n.written > 0 && (n.clientStructs.push({ written: n.written, restEncoder: Me(n.encoder.restEncoder) }), n.encoder.restEncoder = mn(), n.written = 0);
}, xt = (n, e, t) => {
  n.written > 0 && n.currClient !== e.id.client && Yi(n), n.written === 0 && (n.currClient = e.id.client, n.encoder.writeClient(e.id.client), Y(n.encoder.restEncoder, e.id.clock + t)), e.write(n.encoder, t), n.written++;
}, Ec = (n) => {
  Yi(n);
  const e = n.encoder.restEncoder;
  Y(e, n.clientStructs.length);
  for (let t = 0; t < n.clientStructs.length; t++) {
    const s = n.clientStructs[t];
    Y(e, s.written), kn(e, s.restEncoder);
  }
}, Qs = "You must not compute changes after the event-handler fired.";
class In {
  /**
   * @param {T} target The changed type.
   * @param {Transaction} transaction
   */
  constructor(e, t) {
    this.target = e, this.currentTarget = e, this.transaction = t, this._changes = null, this._keys = null, this._delta = null, this._path = null;
  }
  /**
   * Computes the path from `y` to the changed type.
   *
   * @todo v14 should standardize on path: Array<{parent, index}> because that is easier to work with.
   *
   * The following property holds:
   * @example
   *   let type = y
   *   event.path.forEach(dir => {
   *     type = type.get(dir)
   *   })
   *   type === event.target // => true
   */
  get path() {
    return this._path || (this._path = Dc(this.currentTarget, this.target));
  }
  /**
   * Check if a struct is deleted by this event.
   *
   * In contrast to change.deleted, this method also returns true if the struct was added and then deleted.
   *
   * @param {AbstractStruct} struct
   * @return {boolean}
   */
  deletes(e) {
    return Fi(this.transaction.deleteSet, e.id);
  }
  /**
   * @type {Map<string, { action: 'add' | 'update' | 'delete', oldValue: any }>}
   */
  get keys() {
    if (this._keys === null) {
      if (this.transaction.doc._transactionCleanups.length === 0)
        throw Ve(Qs);
      const e = /* @__PURE__ */ new Map(), t = this.target;
      /** @type Set<string|null> */
      this.transaction.changed.get(t).forEach((i) => {
        if (i !== null) {
          const r = (
            /** @type {Item} */
            t._map.get(i)
          );
          let o, l;
          if (this.adds(r)) {
            let c = r.left;
            for (; c !== null && this.adds(c); )
              c = c.left;
            if (this.deletes(r))
              if (c !== null && this.deletes(c))
                o = "delete", l = Ln(c.content.getContent());
              else
                return;
            else
              c !== null && this.deletes(c) ? (o = "update", l = Ln(c.content.getContent())) : (o = "add", l = void 0);
          } else if (this.deletes(r))
            o = "delete", l = Ln(
              /** @type {Item} */
              r.content.getContent()
            );
          else
            return;
          e.set(i, { action: o, oldValue: l });
        }
      }), this._keys = e;
    }
    return this._keys;
  }
  /**
   * This is a computed property. Note that this can only be safely computed during the
   * event call. Computing this property after other changes happened might result in
   * unexpected behavior (incorrect computation of deltas). A safe way to collect changes
   * is to store the `changes` or the `delta` object. Avoid storing the `transaction` object.
   *
   * @type {Array<{insert?: string | Array<any> | object | AbstractType<any>, retain?: number, delete?: number, attributes?: Object<string, any>}>}
   */
  get delta() {
    return this.changes.delta;
  }
  /**
   * Check if a struct is added by this event.
   *
   * In contrast to change.deleted, this method also returns true if the struct was added and then deleted.
   *
   * @param {AbstractStruct} struct
   * @return {boolean}
   */
  adds(e) {
    return e.id.clock >= (this.transaction.beforeState.get(e.id.client) || 0);
  }
  /**
   * This is a computed property. Note that this can only be safely computed during the
   * event call. Computing this property after other changes happened might result in
   * unexpected behavior (incorrect computation of deltas). A safe way to collect changes
   * is to store the `changes` or the `delta` object. Avoid storing the `transaction` object.
   *
   * @type {{added:Set<Item>,deleted:Set<Item>,keys:Map<string,{action:'add'|'update'|'delete',oldValue:any}>,delta:Array<{insert?:Array<any>|string, delete?:number, retain?:number}>}}
   */
  get changes() {
    let e = this._changes;
    if (e === null) {
      if (this.transaction.doc._transactionCleanups.length === 0)
        throw Ve(Qs);
      const t = this.target, s = gt(), i = gt(), r = [];
      if (e = {
        added: s,
        deleted: i,
        delta: r,
        keys: this.keys
      }, /** @type Set<string|null> */
      this.transaction.changed.get(t).has(null)) {
        let l = null;
        const c = () => {
          l && r.push(l);
        };
        for (let u = t._start; u !== null; u = u.right)
          u.deleted ? this.deletes(u) && !this.adds(u) && ((l === null || l.delete === void 0) && (c(), l = { delete: 0 }), l.delete += u.length, i.add(u)) : this.adds(u) ? ((l === null || l.insert === void 0) && (c(), l = { insert: [] }), l.insert = l.insert.concat(u.content.getContent()), s.add(u)) : ((l === null || l.retain === void 0) && (c(), l = { retain: 0 }), l.retain += u.length);
        l !== null && l.retain === void 0 && c();
      }
      this._changes = e;
    }
    return (
      /** @type {any} */
      e
    );
  }
}
const Dc = (n, e) => {
  const t = [];
  for (; e._item !== null && e !== n; ) {
    if (e._item.parentSub !== null)
      t.unshift(e._item.parentSub);
    else {
      let s = 0, i = (
        /** @type {AbstractType<any>} */
        e._item.parent._start
      );
      for (; i !== e._item && i !== null; )
        !i.deleted && i.countable && (s += i.length), i = i.right;
      t.unshift(s);
    }
    e = /** @type {AbstractType<any>} */
    e._item.parent;
  }
  return t;
}, we = () => {
  ec("Invalid access: Add Yjs type to a document before reading data.");
}, Pi = 80;
let $s = 0;
class xc {
  /**
   * @param {Item} p
   * @param {number} index
   */
  constructor(e, t) {
    e.marker = !0, this.p = e, this.index = t, this.timestamp = $s++;
  }
}
const Ic = (n) => {
  n.timestamp = $s++;
}, Qi = (n, e, t) => {
  n.p.marker = !1, n.p = e, e.marker = !0, n.index = t, n.timestamp = $s++;
}, Ac = (n, e, t) => {
  if (n.length >= Pi) {
    const s = n.reduce((i, r) => i.timestamp < r.timestamp ? i : r);
    return Qi(s, e, t), s;
  } else {
    const s = new xc(e, t);
    return n.push(s), s;
  }
}, An = (n, e) => {
  if (n._start === null || e === 0 || n._searchMarker === null)
    return null;
  const t = n._searchMarker.length === 0 ? null : n._searchMarker.reduce((r, o) => Xt(e - r.index) < Xt(e - o.index) ? r : o);
  let s = n._start, i = 0;
  for (t !== null && (s = t.p, i = t.index, Ic(t)); s.right !== null && i < e; ) {
    if (!s.deleted && s.countable) {
      if (e < i + s.length)
        break;
      i += s.length;
    }
    s = s.right;
  }
  for (; s.left !== null && i > e; )
    s = s.left, !s.deleted && s.countable && (i -= s.length);
  for (; s.left !== null && s.left.id.client === s.id.client && s.left.id.clock + s.left.length === s.id.clock; )
    s = s.left, !s.deleted && s.countable && (i -= s.length);
  return t !== null && Xt(t.index - i) < /** @type {YText|YArray<any>} */
  s.parent.length / Pi ? (Qi(t, s, i), t) : Ac(n._searchMarker, s, i);
}, Ut = (n, e, t) => {
  for (let s = n.length - 1; s >= 0; s--) {
    const i = n[s];
    if (t > 0) {
      let r = i.p;
      for (r.marker = !1; r && (r.deleted || !r.countable); )
        r = r.left, r && !r.deleted && r.countable && (i.index -= r.length);
      if (r === null || r.marker === !0) {
        n.splice(s, 1);
        continue;
      }
      i.p = r, r.marker = !0;
    }
    (e < i.index || t > 0 && e === i.index) && (i.index = _t(e, i.index + t));
  }
}, Tn = (n, e, t) => {
  const s = n, i = e.changedParentTypes;
  for (; Ze(i, n, () => []).push(t), n._item !== null; )
    n = /** @type {AbstractType<any>} */
    n._item.parent;
  Ji(s._eH, t, e);
};
class ke {
  constructor() {
    this._item = null, this._map = /* @__PURE__ */ new Map(), this._start = null, this.doc = null, this._length = 0, this._eH = Ws(), this._dEH = Ws(), this._searchMarker = null;
  }
  /**
   * @return {AbstractType<any>|null}
   */
  get parent() {
    return this._item ? (
      /** @type {AbstractType<any>} */
      this._item.parent
    ) : null;
  }
  /**
   * Integrate this type into the Yjs instance.
   *
   * * Save this struct in the os
   * * This type is sent to other client
   * * Observer functions are fired
   *
   * @param {Doc} y The Yjs instance
   * @param {Item|null} item
   */
  _integrate(e, t) {
    this.doc = e, this._item = t;
  }
  /**
   * @return {AbstractType<EventType>}
   */
  _copy() {
    throw Oe();
  }
  /**
   * Makes a copy of this data type that can be included somewhere else.
   *
   * Note that the content is only readable _after_ it has been included somewhere in the Ydoc.
   *
   * @return {AbstractType<EventType>}
   */
  clone() {
    throw Oe();
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} _encoder
   */
  _write(e) {
  }
  /**
   * The first non-deleted item
   */
  get _first() {
    let e = this._start;
    for (; e !== null && e.deleted; )
      e = e.right;
    return e;
  }
  /**
   * Creates YEvent and calls all type observers.
   * Must be implemented by each type.
   *
   * @param {Transaction} transaction
   * @param {Set<null|string>} _parentSubs Keys changed on this type. `null` if list was modified.
   */
  _callObserver(e, t) {
    !e.local && this._searchMarker && (this._searchMarker.length = 0);
  }
  /**
   * Observe all events that are created on this type.
   *
   * @param {function(EventType, Transaction):void} f Observer function
   */
  observe(e) {
    Hs(this._eH, e);
  }
  /**
   * Observe all events that are created by this type and its children.
   *
   * @param {function(Array<YEvent<any>>,Transaction):void} f Observer function
   */
  observeDeep(e) {
    Hs(this._dEH, e);
  }
  /**
   * Unregister an observer function.
   *
   * @param {function(EventType,Transaction):void} f Observer function
   */
  unobserve(e) {
    Ks(this._eH, e);
  }
  /**
   * Unregister an observer function.
   *
   * @param {function(Array<YEvent<any>>,Transaction):void} f Observer function
   */
  unobserveDeep(e) {
    Ks(this._dEH, e);
  }
  /**
   * @abstract
   * @return {any}
   */
  toJSON() {
  }
}
const Zi = (n, e, t) => {
  n.doc ?? we(), e < 0 && (e = n._length + e), t < 0 && (t = n._length + t);
  let s = t - e;
  const i = [];
  let r = n._start;
  for (; r !== null && s > 0; ) {
    if (r.countable && !r.deleted) {
      const o = r.content.getContent();
      if (o.length <= e)
        e -= o.length;
      else {
        for (let l = e; l < o.length && s > 0; l++)
          i.push(o[l]), s--;
        e = 0;
      }
    }
    r = r.right;
  }
  return i;
}, er = (n) => {
  n.doc ?? we();
  const e = [];
  let t = n._start;
  for (; t !== null; ) {
    if (t.countable && !t.deleted) {
      const s = t.content.getContent();
      for (let i = 0; i < s.length; i++)
        e.push(s[i]);
    }
    t = t.right;
  }
  return e;
}, Vt = (n, e) => {
  let t = 0, s = n._start;
  for (n.doc ?? we(); s !== null; ) {
    if (s.countable && !s.deleted) {
      const i = s.content.getContent();
      for (let r = 0; r < i.length; r++)
        e(i[r], t++, n);
    }
    s = s.right;
  }
}, tr = (n, e) => {
  const t = [];
  return Vt(n, (s, i) => {
    t.push(e(s, i, n));
  }), t;
}, Tc = (n) => {
  let e = n._start, t = null, s = 0;
  return {
    [Symbol.iterator]() {
      return this;
    },
    next: () => {
      if (t === null) {
        for (; e !== null && e.deleted; )
          e = e.right;
        if (e === null)
          return {
            done: !0,
            value: void 0
          };
        t = e.content.getContent(), s = 0, e = e.right;
      }
      const i = t[s++];
      return t.length <= s && (t = null), {
        done: !1,
        value: i
      };
    }
  };
}, nr = (n, e) => {
  n.doc ?? we();
  const t = An(n, e);
  let s = n._start;
  for (t !== null && (s = t.p, e -= t.index); s !== null; s = s.right)
    if (!s.deleted && s.countable) {
      if (e < s.length)
        return s.content.getContent()[e];
      e -= s.length;
    }
}, an = (n, e, t, s) => {
  let i = t;
  const r = n.doc, o = r.clientID, l = r.store, c = t === null ? e._start : t.right;
  let u = [];
  const a = () => {
    u.length > 0 && (i = new ae(H(o, ge(l, o)), i, i && i.lastId, c, c && c.id, e, null, new it(u)), i.integrate(n, 0), u = []);
  };
  s.forEach((d) => {
    if (d === null)
      u.push(d);
    else
      switch (d.constructor) {
        case Number:
        case Object:
        case Boolean:
        case Array:
        case String:
          u.push(d);
          break;
        default:
          switch (a(), d.constructor) {
            case Uint8Array:
            case ArrayBuffer:
              i = new ae(H(o, ge(l, o)), i, i && i.lastId, c, c && c.id, e, null, new qt(new Uint8Array(
                /** @type {Uint8Array} */
                d
              ))), i.integrate(n, 0);
              break;
            case St:
              i = new ae(H(o, ge(l, o)), i, i && i.lastId, c, c && c.id, e, null, new zt(
                /** @type {Doc} */
                d
              )), i.integrate(n, 0);
              break;
            default:
              if (d instanceof ke)
                i = new ae(H(o, ge(l, o)), i, i && i.lastId, c, c && c.id, e, null, new We(d)), i.integrate(n, 0);
              else
                throw new Error("Unexpected content type in insert operation");
          }
      }
  }), a();
}, sr = () => Ve("Length exceeded!"), ir = (n, e, t, s) => {
  if (t > e._length)
    throw sr();
  if (t === 0)
    return e._searchMarker && Ut(e._searchMarker, t, s.length), an(n, e, null, s);
  const i = t, r = An(e, t);
  let o = e._start;
  for (r !== null && (o = r.p, t -= r.index, t === 0 && (o = o.prev, t += o && o.countable && !o.deleted ? o.length : 0)); o !== null; o = o.right)
    if (!o.deleted && o.countable) {
      if (t <= o.length) {
        t < o.length && Qe(n, H(o.id.client, o.id.clock + t));
        break;
      }
      t -= o.length;
    }
  return e._searchMarker && Ut(e._searchMarker, i, s.length), an(n, e, o, s);
}, Lc = (n, e, t) => {
  let i = (e._searchMarker || []).reduce((r, o) => o.index > r.index ? o : r, { index: 0, p: e._start }).p;
  if (i)
    for (; i.right; )
      i = i.right;
  return an(n, e, i, t);
}, rr = (n, e, t, s) => {
  if (s === 0)
    return;
  const i = t, r = s, o = An(e, t);
  let l = e._start;
  for (o !== null && (l = o.p, t -= o.index); l !== null && t > 0; l = l.right)
    !l.deleted && l.countable && (t < l.length && Qe(n, H(l.id.client, l.id.clock + t)), t -= l.length);
  for (; s > 0 && l !== null; )
    l.deleted || (s < l.length && Qe(n, H(l.id.client, l.id.clock + s)), l.delete(n), s -= l.length), l = l.right;
  if (s > 0)
    throw sr();
  e._searchMarker && Ut(
    e._searchMarker,
    i,
    -r + s
    /* in case we remove the above exception */
  );
}, un = (n, e, t) => {
  const s = e._map.get(t);
  s !== void 0 && s.delete(n);
}, Es = (n, e, t, s) => {
  const i = e._map.get(t) || null, r = n.doc, o = r.clientID;
  let l;
  if (s == null)
    l = new it([s]);
  else
    switch (s.constructor) {
      case Number:
      case Object:
      case Boolean:
      case Array:
      case String:
      case Date:
      case BigInt:
        l = new it([s]);
        break;
      case Uint8Array:
        l = new qt(
          /** @type {Uint8Array} */
          s
        );
        break;
      case St:
        l = new zt(
          /** @type {Doc} */
          s
        );
        break;
      default:
        if (s instanceof ke)
          l = new We(s);
        else
          throw new Error("Unexpected content type");
    }
  new ae(H(o, ge(r.store, o)), i, i && i.lastId, null, null, e, t, l).integrate(n, 0);
}, Ds = (n, e) => {
  n.doc ?? we();
  const t = n._map.get(e);
  return t !== void 0 && !t.deleted ? t.content.getContent()[t.length - 1] : void 0;
}, or = (n) => {
  const e = {};
  return n.doc ?? we(), n._map.forEach((t, s) => {
    t.deleted || (e[s] = t.content.getContent()[t.length - 1]);
  }), e;
}, lr = (n, e) => {
  n.doc ?? we();
  const t = n._map.get(e);
  return t !== void 0 && !t.deleted;
}, Oc = (n, e) => {
  const t = {};
  return n._map.forEach((s, i) => {
    let r = s;
    for (; r !== null && (!e.sv.has(r.id.client) || r.id.clock >= (e.sv.get(r.id.client) || 0)); )
      r = r.left;
    r !== null && lt(r, e) && (t[i] = r.content.getContent()[r.length - 1]);
  }), t;
}, Wt = (n) => (n.doc ?? we(), tc(
  n._map.entries(),
  /** @param {any} entry */
  (e) => !e[1].deleted
));
class Rc extends In {
}
class ht extends ke {
  constructor() {
    super(), this._prelimContent = [], this._searchMarker = [];
  }
  /**
   * Construct a new YArray containing the specified items.
   * @template {Object<string,any>|Array<any>|number|null|string|Uint8Array} T
   * @param {Array<T>} items
   * @return {YArray<T>}
   */
  static from(e) {
    const t = new ht();
    return t.push(e), t;
  }
  /**
   * Integrate this type into the Yjs instance.
   *
   * * Save this struct in the os
   * * This type is sent to other client
   * * Observer functions are fired
   *
   * @param {Doc} y The Yjs instance
   * @param {Item} item
   */
  _integrate(e, t) {
    super._integrate(e, t), this.insert(
      0,
      /** @type {Array<any>} */
      this._prelimContent
    ), this._prelimContent = null;
  }
  /**
   * @return {YArray<T>}
   */
  _copy() {
    return new ht();
  }
  /**
   * Makes a copy of this data type that can be included somewhere else.
   *
   * Note that the content is only readable _after_ it has been included somewhere in the Ydoc.
   *
   * @return {YArray<T>}
   */
  clone() {
    const e = new ht();
    return e.insert(0, this.toArray().map(
      (t) => t instanceof ke ? (
        /** @type {typeof el} */
        t.clone()
      ) : t
    )), e;
  }
  get length() {
    return this.doc ?? we(), this._length;
  }
  /**
   * Creates YArrayEvent and calls observers.
   *
   * @param {Transaction} transaction
   * @param {Set<null|string>} parentSubs Keys changed on this type. `null` if list was modified.
   */
  _callObserver(e, t) {
    super._callObserver(e, t), Tn(this, e, new Rc(this, e));
  }
  /**
   * Inserts new content at an index.
   *
   * Important: This function expects an array of content. Not just a content
   * object. The reason for this "weirdness" is that inserting several elements
   * is very efficient when it is done as a single operation.
   *
   * @example
   *  // Insert character 'a' at position 0
   *  yarray.insert(0, ['a'])
   *  // Insert numbers 1, 2 at position 1
   *  yarray.insert(1, [1, 2])
   *
   * @param {number} index The index to insert content at.
   * @param {Array<T>} content The array of content
   */
  insert(e, t) {
    this.doc !== null ? Z(this.doc, (s) => {
      ir(
        s,
        this,
        e,
        /** @type {any} */
        t
      );
    }) : this._prelimContent.splice(e, 0, ...t);
  }
  /**
   * Appends content to this YArray.
   *
   * @param {Array<T>} content Array of content to append.
   *
   * @todo Use the following implementation in all types.
   */
  push(e) {
    this.doc !== null ? Z(this.doc, (t) => {
      Lc(
        t,
        this,
        /** @type {any} */
        e
      );
    }) : this._prelimContent.push(...e);
  }
  /**
   * Prepends content to this YArray.
   *
   * @param {Array<T>} content Array of content to prepend.
   */
  unshift(e) {
    this.insert(0, e);
  }
  /**
   * Deletes elements starting from an index.
   *
   * @param {number} index Index at which to start deleting elements
   * @param {number} length The number of elements to remove. Defaults to 1.
   */
  delete(e, t = 1) {
    this.doc !== null ? Z(this.doc, (s) => {
      rr(s, this, e, t);
    }) : this._prelimContent.splice(e, t);
  }
  /**
   * Returns the i-th element from a YArray.
   *
   * @param {number} index The index of the element to return from the YArray
   * @return {T}
   */
  get(e) {
    return nr(this, e);
  }
  /**
   * Transforms this YArray to a JavaScript Array.
   *
   * @return {Array<T>}
   */
  toArray() {
    return er(this);
  }
  /**
   * Returns a portion of this YArray into a JavaScript Array selected
   * from start to end (end not included).
   *
   * @param {number} [start]
   * @param {number} [end]
   * @return {Array<T>}
   */
  slice(e = 0, t = this.length) {
    return Zi(this, e, t);
  }
  /**
   * Transforms this Shared Type to a JSON object.
   *
   * @return {Array<any>}
   */
  toJSON() {
    return this.map((e) => e instanceof ke ? e.toJSON() : e);
  }
  /**
   * Returns an Array with the result of calling a provided function on every
   * element of this YArray.
   *
   * @template M
   * @param {function(T,number,YArray<T>):M} f Function that produces an element of the new Array
   * @return {Array<M>} A new array with each element being the result of the
   *                 callback function
   */
  map(e) {
    return tr(
      this,
      /** @type {any} */
      e
    );
  }
  /**
   * Executes a provided function once on every element of this YArray.
   *
   * @param {function(T,number,YArray<T>):void} f A function to execute on every element of this YArray.
   */
  forEach(e) {
    Vt(this, e);
  }
  /**
   * @return {IterableIterator<T>}
   */
  [Symbol.iterator]() {
    return Tc(this);
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   */
  _write(e) {
    e.writeTypeRef(ra);
  }
}
const Nc = (n) => new ht();
class Mc extends In {
  /**
   * @param {YMap<T>} ymap The YArray that changed.
   * @param {Transaction} transaction
   * @param {Set<any>} subs The keys that changed.
   */
  constructor(e, t, s) {
    super(e, t), this.keysChanged = s;
  }
}
class mt extends ke {
  /**
   *
   * @param {Iterable<readonly [string, any]>=} entries - an optional iterable to initialize the YMap
   */
  constructor(e) {
    super(), this._prelimContent = null, e === void 0 ? this._prelimContent = /* @__PURE__ */ new Map() : this._prelimContent = new Map(e);
  }
  /**
   * Integrate this type into the Yjs instance.
   *
   * * Save this struct in the os
   * * This type is sent to other client
   * * Observer functions are fired
   *
   * @param {Doc} y The Yjs instance
   * @param {Item} item
   */
  _integrate(e, t) {
    super._integrate(e, t), this._prelimContent.forEach((s, i) => {
      this.set(i, s);
    }), this._prelimContent = null;
  }
  /**
   * @return {YMap<MapType>}
   */
  _copy() {
    return new mt();
  }
  /**
   * Makes a copy of this data type that can be included somewhere else.
   *
   * Note that the content is only readable _after_ it has been included somewhere in the Ydoc.
   *
   * @return {YMap<MapType>}
   */
  clone() {
    const e = new mt();
    return this.forEach((t, s) => {
      e.set(s, t instanceof ke ? (
        /** @type {typeof value} */
        t.clone()
      ) : t);
    }), e;
  }
  /**
   * Creates YMapEvent and calls observers.
   *
   * @param {Transaction} transaction
   * @param {Set<null|string>} parentSubs Keys changed on this type. `null` if list was modified.
   */
  _callObserver(e, t) {
    Tn(this, e, new Mc(this, e, t));
  }
  /**
   * Transforms this Shared Type to a JSON object.
   *
   * @return {Object<string,any>}
   */
  toJSON() {
    this.doc ?? we();
    const e = {};
    return this._map.forEach((t, s) => {
      if (!t.deleted) {
        const i = t.content.getContent()[t.length - 1];
        e[s] = i instanceof ke ? i.toJSON() : i;
      }
    }), e;
  }
  /**
   * Returns the size of the YMap (count of key/value pairs)
   *
   * @return {number}
   */
  get size() {
    return [...Wt(this)].length;
  }
  /**
   * Returns the keys for each element in the YMap Type.
   *
   * @return {IterableIterator<string>}
   */
  keys() {
    return Fn(
      Wt(this),
      /** @param {any} v */
      (e) => e[0]
    );
  }
  /**
   * Returns the values for each element in the YMap Type.
   *
   * @return {IterableIterator<MapType>}
   */
  values() {
    return Fn(
      Wt(this),
      /** @param {any} v */
      (e) => e[1].content.getContent()[e[1].length - 1]
    );
  }
  /**
   * Returns an Iterator of [key, value] pairs
   *
   * @return {IterableIterator<[string, MapType]>}
   */
  entries() {
    return Fn(
      Wt(this),
      /** @param {any} v */
      (e) => (
        /** @type {any} */
        [e[0], e[1].content.getContent()[e[1].length - 1]]
      )
    );
  }
  /**
   * Executes a provided function on once on every key-value pair.
   *
   * @param {function(MapType,string,YMap<MapType>):void} f A function to execute on every element of this YArray.
   */
  forEach(e) {
    this.doc ?? we(), this._map.forEach((t, s) => {
      t.deleted || e(t.content.getContent()[t.length - 1], s, this);
    });
  }
  /**
   * Returns an Iterator of [key, value] pairs
   *
   * @return {IterableIterator<[string, MapType]>}
   */
  [Symbol.iterator]() {
    return this.entries();
  }
  /**
   * Remove a specified element from this YMap.
   *
   * @param {string} key The key of the element to remove.
   */
  delete(e) {
    this.doc !== null ? Z(this.doc, (t) => {
      un(t, this, e);
    }) : this._prelimContent.delete(e);
  }
  /**
   * Adds or updates an element with a specified key and value.
   * @template {MapType} VAL
   *
   * @param {string} key The key of the element to add to this YMap
   * @param {VAL} value The value of the element to add
   * @return {VAL}
   */
  set(e, t) {
    return this.doc !== null ? Z(this.doc, (s) => {
      Es(
        s,
        this,
        e,
        /** @type {any} */
        t
      );
    }) : this._prelimContent.set(e, t), t;
  }
  /**
   * Returns a specified element from this YMap.
   *
   * @param {string} key
   * @return {MapType|undefined}
   */
  get(e) {
    return (
      /** @type {any} */
      Ds(this, e)
    );
  }
  /**
   * Returns a boolean indicating whether the specified key exists or not.
   *
   * @param {string} key The key to test.
   * @return {boolean}
   */
  has(e) {
    return lr(this, e);
  }
  /**
   * Removes all elements from this YMap.
   */
  clear() {
    this.doc !== null ? Z(this.doc, (e) => {
      this.forEach(function(t, s, i) {
        un(e, i, s);
      });
    }) : this._prelimContent.clear();
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   */
  _write(e) {
    e.writeTypeRef(oa);
  }
}
const Uc = (n) => new mt(), Pe = (n, e) => n === e || typeof n == "object" && typeof e == "object" && n && e && tl(n, e);
class rs {
  /**
   * @param {Item|null} left
   * @param {Item|null} right
   * @param {number} index
   * @param {Map<string,any>} currentAttributes
   */
  constructor(e, t, s, i) {
    this.left = e, this.right = t, this.index = s, this.currentAttributes = i;
  }
  /**
   * Only call this if you know that this.right is defined
   */
  forward() {
    switch (this.right === null && Ie(), this.right.content.constructor) {
      case ue:
        this.right.deleted || $t(
          this.currentAttributes,
          /** @type {ContentFormat} */
          this.right.content
        );
        break;
      default:
        this.right.deleted || (this.index += this.right.length);
        break;
    }
    this.left = this.right, this.right = this.right.right;
  }
}
const Zs = (n, e, t) => {
  for (; e.right !== null && t > 0; ) {
    switch (e.right.content.constructor) {
      case ue:
        e.right.deleted || $t(
          e.currentAttributes,
          /** @type {ContentFormat} */
          e.right.content
        );
        break;
      default:
        e.right.deleted || (t < e.right.length && Qe(n, H(e.right.id.client, e.right.id.clock + t)), e.index += e.right.length, t -= e.right.length);
        break;
    }
    e.left = e.right, e.right = e.right.right;
  }
  return e;
}, Ht = (n, e, t, s) => {
  const i = /* @__PURE__ */ new Map(), r = s ? An(e, t) : null;
  if (r) {
    const o = new rs(r.p.left, r.p, r.index, i);
    return Zs(n, o, t - r.index);
  } else {
    const o = new rs(null, e._start, 0, i);
    return Zs(n, o, t);
  }
}, cr = (n, e, t, s) => {
  for (; t.right !== null && (t.right.deleted === !0 || t.right.content.constructor === ue && Pe(
    s.get(
      /** @type {ContentFormat} */
      t.right.content.key
    ),
    /** @type {ContentFormat} */
    t.right.content.value
  )); )
    t.right.deleted || s.delete(
      /** @type {ContentFormat} */
      t.right.content.key
    ), t.forward();
  const i = n.doc, r = i.clientID;
  s.forEach((o, l) => {
    const c = t.left, u = t.right, a = new ae(H(r, ge(i.store, r)), c, c && c.lastId, u, u && u.id, e, null, new ue(l, o));
    a.integrate(n, 0), t.right = a, t.forward();
  });
}, $t = (n, e) => {
  const { key: t, value: s } = e;
  s === null ? n.delete(t) : n.set(t, s);
}, ar = (n, e) => {
  for (; n.right !== null; ) {
    if (!(n.right.deleted || n.right.content.constructor === ue && Pe(
      e[
        /** @type {ContentFormat} */
        n.right.content.key
      ] ?? null,
      /** @type {ContentFormat} */
      n.right.content.value
    ))) break;
    n.forward();
  }
}, ur = (n, e, t, s) => {
  const i = n.doc, r = i.clientID, o = /* @__PURE__ */ new Map();
  for (const l in s) {
    const c = s[l], u = t.currentAttributes.get(l) ?? null;
    if (!Pe(u, c)) {
      o.set(l, u);
      const { left: a, right: d } = t;
      t.right = new ae(H(r, ge(i.store, r)), a, a && a.lastId, d, d && d.id, e, null, new ue(l, c)), t.right.integrate(n, 0), t.forward();
    }
  }
  return o;
}, qn = (n, e, t, s, i) => {
  t.currentAttributes.forEach((f, h) => {
    i[h] === void 0 && (i[h] = null);
  });
  const r = n.doc, o = r.clientID;
  ar(t, i);
  const l = ur(n, e, t, i), c = s.constructor === String ? new je(
    /** @type {string} */
    s
  ) : s instanceof ke ? new We(s) : new rt(s);
  let { left: u, right: a, index: d } = t;
  e._searchMarker && Ut(e._searchMarker, t.index, c.getLength()), a = new ae(H(o, ge(r.store, o)), u, u && u.lastId, a, a && a.id, e, null, c), a.integrate(n, 0), t.right = a, t.index = d, t.forward(), cr(n, e, t, l);
}, ei = (n, e, t, s, i) => {
  const r = n.doc, o = r.clientID;
  ar(t, i);
  const l = ur(n, e, t, i);
  e: for (; t.right !== null && (s > 0 || l.size > 0 && (t.right.deleted || t.right.content.constructor === ue)); ) {
    if (!t.right.deleted)
      switch (t.right.content.constructor) {
        case ue: {
          const { key: c, value: u } = (
            /** @type {ContentFormat} */
            t.right.content
          ), a = i[c];
          if (a !== void 0) {
            if (Pe(a, u))
              l.delete(c);
            else {
              if (s === 0)
                break e;
              l.set(c, u);
            }
            t.right.delete(n);
          } else
            t.currentAttributes.set(c, u);
          break;
        }
        default:
          s < t.right.length && Qe(n, H(t.right.id.client, t.right.id.clock + s)), s -= t.right.length;
          break;
      }
    t.forward();
  }
  if (s > 0) {
    let c = "";
    for (; s > 0; s--)
      c += `
`;
    t.right = new ae(H(o, ge(r.store, o)), t.left, t.left && t.left.lastId, t.right, t.right && t.right.id, e, null, new je(c)), t.right.integrate(n, 0), t.forward();
  }
  cr(n, e, t, l);
}, dr = (n, e, t, s, i) => {
  let r = e;
  const o = Le();
  for (; r && (!r.countable || r.deleted); ) {
    if (!r.deleted && r.content.constructor === ue) {
      const u = (
        /** @type {ContentFormat} */
        r.content
      );
      o.set(u.key, u);
    }
    r = r.right;
  }
  let l = 0, c = !1;
  for (; e !== r; ) {
    if (t === e && (c = !0), !e.deleted) {
      const u = e.content;
      switch (u.constructor) {
        case ue: {
          const { key: a, value: d } = (
            /** @type {ContentFormat} */
            u
          ), f = s.get(a) ?? null;
          (o.get(a) !== u || f === d) && (e.delete(n), l++, !c && (i.get(a) ?? null) === d && f !== d && (f === null ? i.delete(a) : i.set(a, f))), !c && !e.deleted && $t(
            i,
            /** @type {ContentFormat} */
            u
          );
          break;
        }
      }
    }
    e = /** @type {Item} */
    e.right;
  }
  return l;
}, Vc = (n, e) => {
  for (; e && e.right && (e.right.deleted || !e.right.countable); )
    e = e.right;
  const t = /* @__PURE__ */ new Set();
  for (; e && (e.deleted || !e.countable); ) {
    if (!e.deleted && e.content.constructor === ue) {
      const s = (
        /** @type {ContentFormat} */
        e.content.key
      );
      t.has(s) ? e.delete(n) : t.add(s);
    }
    e = e.left;
  }
}, Fc = (n) => {
  let e = 0;
  return Z(
    /** @type {Doc} */
    n.doc,
    (t) => {
      let s = (
        /** @type {Item} */
        n._start
      ), i = n._start, r = Le();
      const o = Yn(r);
      for (; i; ) {
        if (i.deleted === !1)
          switch (i.content.constructor) {
            case ue:
              $t(
                o,
                /** @type {ContentFormat} */
                i.content
              );
              break;
            default:
              e += dr(t, s, i, r, o), r = Yn(o), s = i;
              break;
          }
        i = i.right;
      }
    }
  ), e;
}, jc = (n) => {
  const e = /* @__PURE__ */ new Set(), t = n.doc;
  for (const [s, i] of n.afterState.entries()) {
    const r = n.beforeState.get(s) || 0;
    i !== r && Ki(
      n,
      /** @type {Array<Item|GC>} */
      t.store.clients.get(s),
      r,
      i,
      (o) => {
        !o.deleted && /** @type {Item} */
        o.content.constructor === ue && o.constructor !== xe && e.add(
          /** @type {any} */
          o.parent
        );
      }
    );
  }
  Z(t, (s) => {
    Vi(n, n.deleteSet, (i) => {
      if (i instanceof xe || !/** @type {YText} */
      i.parent._hasFormatting || e.has(
        /** @type {YText} */
        i.parent
      ))
        return;
      const r = (
        /** @type {YText} */
        i.parent
      );
      i.content.constructor === ue ? e.add(r) : Vc(s, i);
    });
    for (const i of e)
      Fc(i);
  });
}, ti = (n, e, t) => {
  const s = t, i = Yn(e.currentAttributes), r = e.right;
  for (; t > 0 && e.right !== null; ) {
    if (e.right.deleted === !1)
      switch (e.right.content.constructor) {
        case We:
        case rt:
        case je:
          t < e.right.length && Qe(n, H(e.right.id.client, e.right.id.clock + t)), t -= e.right.length, e.right.delete(n);
          break;
      }
    e.forward();
  }
  r && dr(n, r, e.right, i, e.currentAttributes);
  const o = (
    /** @type {AbstractType<any>} */
    /** @type {Item} */
    (e.left || e.right).parent
  );
  return o._searchMarker && Ut(o._searchMarker, e.index, -s + t), e;
};
class Bc extends In {
  /**
   * @param {YText} ytext
   * @param {Transaction} transaction
   * @param {Set<any>} subs The keys that changed
   */
  constructor(e, t, s) {
    super(e, t), this.childListChanged = !1, this.keysChanged = /* @__PURE__ */ new Set(), s.forEach((i) => {
      i === null ? this.childListChanged = !0 : this.keysChanged.add(i);
    });
  }
  /**
   * @type {{added:Set<Item>,deleted:Set<Item>,keys:Map<string,{action:'add'|'update'|'delete',oldValue:any}>,delta:Array<{insert?:Array<any>|string, delete?:number, retain?:number}>}}
   */
  get changes() {
    if (this._changes === null) {
      const e = {
        keys: this.keys,
        delta: this.delta,
        added: /* @__PURE__ */ new Set(),
        deleted: /* @__PURE__ */ new Set()
      };
      this._changes = e;
    }
    return (
      /** @type {any} */
      this._changes
    );
  }
  /**
   * Compute the changes in the delta format.
   * A {@link https://quilljs.com/docs/delta/|Quill Delta}) that represents the changes on the document.
   *
   * @type {Array<{insert?:string|object|AbstractType<any>, delete?:number, retain?:number, attributes?: Object<string,any>}>}
   *
   * @public
   */
  get delta() {
    if (this._delta === null) {
      const e = (
        /** @type {Doc} */
        this.target.doc
      ), t = [];
      Z(e, (s) => {
        const i = /* @__PURE__ */ new Map(), r = /* @__PURE__ */ new Map();
        let o = this.target._start, l = null;
        const c = {};
        let u = "", a = 0, d = 0;
        const f = () => {
          if (l !== null) {
            let h = null;
            switch (l) {
              case "delete":
                d > 0 && (h = { delete: d }), d = 0;
                break;
              case "insert":
                (typeof u == "object" || u.length > 0) && (h = { insert: u }, i.size > 0 && (h.attributes = {}, i.forEach((v, w) => {
                  v !== null && (h.attributes[w] = v);
                }))), u = "";
                break;
              case "retain":
                a > 0 && (h = { retain: a }, el(c) || (h.attributes = Po({}, c))), a = 0;
                break;
            }
            h && t.push(h), l = null;
          }
        };
        for (; o !== null; ) {
          switch (o.content.constructor) {
            case We:
            case rt:
              this.adds(o) ? this.deletes(o) || (f(), l = "insert", u = o.content.getContent()[0], f()) : this.deletes(o) ? (l !== "delete" && (f(), l = "delete"), d += 1) : o.deleted || (l !== "retain" && (f(), l = "retain"), a += 1);
              break;
            case je:
              this.adds(o) ? this.deletes(o) || (l !== "insert" && (f(), l = "insert"), u += /** @type {ContentString} */
              o.content.str) : this.deletes(o) ? (l !== "delete" && (f(), l = "delete"), d += o.length) : o.deleted || (l !== "retain" && (f(), l = "retain"), a += o.length);
              break;
            case ue: {
              const { key: h, value: v } = (
                /** @type {ContentFormat} */
                o.content
              );
              if (this.adds(o)) {
                if (!this.deletes(o)) {
                  const w = i.get(h) ?? null;
                  Pe(w, v) ? v !== null && o.delete(s) : (l === "retain" && f(), Pe(v, r.get(h) ?? null) ? delete c[h] : c[h] = v);
                }
              } else if (this.deletes(o)) {
                r.set(h, v);
                const w = i.get(h) ?? null;
                Pe(w, v) || (l === "retain" && f(), c[h] = w);
              } else if (!o.deleted) {
                r.set(h, v);
                const w = c[h];
                w !== void 0 && (Pe(w, v) ? w !== null && o.delete(s) : (l === "retain" && f(), v === null ? delete c[h] : c[h] = v));
              }
              o.deleted || (l === "insert" && f(), $t(
                i,
                /** @type {ContentFormat} */
                o.content
              ));
              break;
            }
          }
          o = o.right;
        }
        for (f(); t.length > 0; ) {
          const h = t[t.length - 1];
          if (h.retain !== void 0 && h.attributes === void 0)
            t.pop();
          else
            break;
        }
      }), this._delta = t;
    }
    return (
      /** @type {any} */
      this._delta
    );
  }
}
class kt extends ke {
  /**
   * @param {String} [string] The initial value of the YText.
   */
  constructor(e) {
    super(), this._pending = e !== void 0 ? [() => this.insert(0, e)] : [], this._searchMarker = [], this._hasFormatting = !1;
  }
  /**
   * Number of characters of this text type.
   *
   * @type {number}
   */
  get length() {
    return this.doc ?? we(), this._length;
  }
  /**
   * @param {Doc} y
   * @param {Item} item
   */
  _integrate(e, t) {
    super._integrate(e, t);
    try {
      this._pending.forEach((s) => s());
    } catch (s) {
      console.error(s);
    }
    this._pending = null;
  }
  _copy() {
    return new kt();
  }
  /**
   * Makes a copy of this data type that can be included somewhere else.
   *
   * Note that the content is only readable _after_ it has been included somewhere in the Ydoc.
   *
   * @return {YText}
   */
  clone() {
    const e = new kt();
    return e.applyDelta(this.toDelta()), e;
  }
  /**
   * Creates YTextEvent and calls observers.
   *
   * @param {Transaction} transaction
   * @param {Set<null|string>} parentSubs Keys changed on this type. `null` if list was modified.
   */
  _callObserver(e, t) {
    super._callObserver(e, t);
    const s = new Bc(this, e, t);
    Tn(this, e, s), !e.local && this._hasFormatting && (e._needFormattingCleanup = !0);
  }
  /**
   * Returns the unformatted string representation of this YText type.
   *
   * @public
   */
  toString() {
    this.doc ?? we();
    let e = "", t = this._start;
    for (; t !== null; )
      !t.deleted && t.countable && t.content.constructor === je && (e += /** @type {ContentString} */
      t.content.str), t = t.right;
    return e;
  }
  /**
   * Returns the unformatted string representation of this YText type.
   *
   * @return {string}
   * @public
   */
  toJSON() {
    return this.toString();
  }
  /**
   * Apply a {@link Delta} on this shared YText type.
   *
   * @param {Array<any>} delta The changes to apply on this element.
   * @param {object}  opts
   * @param {boolean} [opts.sanitize] Sanitize input delta. Removes ending newlines if set to true.
   *
   *
   * @public
   */
  applyDelta(e, { sanitize: t = !0 } = {}) {
    this.doc !== null ? Z(this.doc, (s) => {
      const i = new rs(null, this._start, 0, /* @__PURE__ */ new Map());
      for (let r = 0; r < e.length; r++) {
        const o = e[r];
        if (o.insert !== void 0) {
          const l = !t && typeof o.insert == "string" && r === e.length - 1 && i.right === null && o.insert.slice(-1) === `
` ? o.insert.slice(0, -1) : o.insert;
          (typeof l != "string" || l.length > 0) && qn(s, this, i, l, o.attributes || {});
        } else o.retain !== void 0 ? ei(s, this, i, o.retain, o.attributes || {}) : o.delete !== void 0 && ti(s, i, o.delete);
      }
    }) : this._pending.push(() => this.applyDelta(e));
  }
  /**
   * Returns the Delta representation of this YText type.
   *
   * @param {Snapshot} [snapshot]
   * @param {Snapshot} [prevSnapshot]
   * @param {function('removed' | 'added', ID):any} [computeYChange]
   * @return {any} The Delta representation of this type.
   *
   * @public
   */
  toDelta(e, t, s) {
    this.doc ?? we();
    const i = [], r = /* @__PURE__ */ new Map(), o = (
      /** @type {Doc} */
      this.doc
    );
    let l = "", c = this._start;
    function u() {
      if (l.length > 0) {
        const d = {};
        let f = !1;
        r.forEach((v, w) => {
          f = !0, d[w] = v;
        });
        const h = { insert: l };
        f && (h.attributes = d), i.push(h), l = "";
      }
    }
    const a = () => {
      for (; c !== null; ) {
        if (lt(c, e) || t !== void 0 && lt(c, t))
          switch (c.content.constructor) {
            case je: {
              const d = r.get("ychange");
              e !== void 0 && !lt(c, e) ? (d === void 0 || d.user !== c.id.client || d.type !== "removed") && (u(), r.set("ychange", s ? s("removed", c.id) : { type: "removed" })) : t !== void 0 && !lt(c, t) ? (d === void 0 || d.user !== c.id.client || d.type !== "added") && (u(), r.set("ychange", s ? s("added", c.id) : { type: "added" })) : d !== void 0 && (u(), r.delete("ychange")), l += /** @type {ContentString} */
              c.content.str;
              break;
            }
            case We:
            case rt: {
              u();
              const d = {
                insert: c.content.getContent()[0]
              };
              if (r.size > 0) {
                const f = (
                  /** @type {Object<string,any>} */
                  {}
                );
                d.attributes = f, r.forEach((h, v) => {
                  f[v] = h;
                });
              }
              i.push(d);
              break;
            }
            case ue:
              lt(c, e) && (u(), $t(
                r,
                /** @type {ContentFormat} */
                c.content
              ));
              break;
          }
        c = c.right;
      }
      u();
    };
    return e || t ? Z(o, (d) => {
      e && ns(d, e), t && ns(d, t), a();
    }, "cleanup") : a(), i;
  }
  /**
   * Insert text at a given index.
   *
   * @param {number} index The index at which to start inserting.
   * @param {String} text The text to insert at the specified position.
   * @param {TextAttributes} [attributes] Optionally define some formatting
   *                                    information to apply on the inserted
   *                                    Text.
   * @public
   */
  insert(e, t, s) {
    if (t.length <= 0)
      return;
    const i = this.doc;
    i !== null ? Z(i, (r) => {
      const o = Ht(r, this, e, !s);
      s || (s = {}, o.currentAttributes.forEach((l, c) => {
        s[c] = l;
      })), qn(r, this, o, t, s);
    }) : this._pending.push(() => this.insert(e, t, s));
  }
  /**
   * Inserts an embed at a index.
   *
   * @param {number} index The index to insert the embed at.
   * @param {Object | AbstractType<any>} embed The Object that represents the embed.
   * @param {TextAttributes} [attributes] Attribute information to apply on the
   *                                    embed
   *
   * @public
   */
  insertEmbed(e, t, s) {
    const i = this.doc;
    i !== null ? Z(i, (r) => {
      const o = Ht(r, this, e, !s);
      qn(r, this, o, t, s || {});
    }) : this._pending.push(() => this.insertEmbed(e, t, s || {}));
  }
  /**
   * Deletes text starting from an index.
   *
   * @param {number} index Index at which to start deleting.
   * @param {number} length The number of characters to remove. Defaults to 1.
   *
   * @public
   */
  delete(e, t) {
    if (t === 0)
      return;
    const s = this.doc;
    s !== null ? Z(s, (i) => {
      ti(i, Ht(i, this, e, !0), t);
    }) : this._pending.push(() => this.delete(e, t));
  }
  /**
   * Assigns properties to a range of text.
   *
   * @param {number} index The position where to start formatting.
   * @param {number} length The amount of characters to assign properties to.
   * @param {TextAttributes} attributes Attribute information to apply on the
   *                                    text.
   *
   * @public
   */
  format(e, t, s) {
    if (t === 0)
      return;
    const i = this.doc;
    i !== null ? Z(i, (r) => {
      const o = Ht(r, this, e, !1);
      o.right !== null && ei(r, this, o, t, s);
    }) : this._pending.push(() => this.format(e, t, s));
  }
  /**
   * Removes an attribute.
   *
   * @note Xml-Text nodes don't have attributes. You can use this feature to assign properties to complete text-blocks.
   *
   * @param {String} attributeName The attribute name that is to be removed.
   *
   * @public
   */
  removeAttribute(e) {
    this.doc !== null ? Z(this.doc, (t) => {
      un(t, this, e);
    }) : this._pending.push(() => this.removeAttribute(e));
  }
  /**
   * Sets or updates an attribute.
   *
   * @note Xml-Text nodes don't have attributes. You can use this feature to assign properties to complete text-blocks.
   *
   * @param {String} attributeName The attribute name that is to be set.
   * @param {any} attributeValue The attribute value that is to be set.
   *
   * @public
   */
  setAttribute(e, t) {
    this.doc !== null ? Z(this.doc, (s) => {
      Es(s, this, e, t);
    }) : this._pending.push(() => this.setAttribute(e, t));
  }
  /**
   * Returns an attribute value that belongs to the attribute name.
   *
   * @note Xml-Text nodes don't have attributes. You can use this feature to assign properties to complete text-blocks.
   *
   * @param {String} attributeName The attribute name that identifies the
   *                               queried value.
   * @return {any} The queried attribute value.
   *
   * @public
   */
  getAttribute(e) {
    return (
      /** @type {any} */
      Ds(this, e)
    );
  }
  /**
   * Returns all attribute name/value pairs in a JSON Object.
   *
   * @note Xml-Text nodes don't have attributes. You can use this feature to assign properties to complete text-blocks.
   *
   * @return {Object<string, any>} A JSON Object that describes the attributes.
   *
   * @public
   */
  getAttributes() {
    return or(this);
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   */
  _write(e) {
    e.writeTypeRef(la);
  }
}
const qc = (n) => new kt();
class zn {
  /**
   * @param {YXmlFragment | YXmlElement} root
   * @param {function(AbstractType<any>):boolean} [f]
   */
  constructor(e, t = () => !0) {
    this._filter = t, this._root = e, this._currentNode = /** @type {Item} */
    e._start, this._firstCall = !0, e.doc ?? we();
  }
  [Symbol.iterator]() {
    return this;
  }
  /**
   * Get the next node.
   *
   * @return {IteratorResult<YXmlElement|YXmlText|YXmlHook>} The next node.
   *
   * @public
   */
  next() {
    let e = this._currentNode, t = e && e.content && /** @type {any} */
    e.content.type;
    if (e !== null && (!this._firstCall || e.deleted || !this._filter(t)))
      do
        if (t = /** @type {any} */
        e.content.type, !e.deleted && (t.constructor === yt || t.constructor === st) && t._start !== null)
          e = t._start;
        else
          for (; e !== null; ) {
            const s = e.next;
            if (s !== null) {
              e = s;
              break;
            } else e.parent === this._root ? e = null : e = /** @type {AbstractType<any>} */
            e.parent._item;
          }
      while (e !== null && (e.deleted || !this._filter(
        /** @type {ContentType} */
        e.content.type
      )));
    return this._firstCall = !1, e === null ? { value: void 0, done: !0 } : (this._currentNode = e, { value: (
      /** @type {any} */
      e.content.type
    ), done: !1 });
  }
}
class st extends ke {
  constructor() {
    super(), this._prelimContent = [];
  }
  /**
   * @type {YXmlElement|YXmlText|null}
   */
  get firstChild() {
    const e = this._first;
    return e ? e.content.getContent()[0] : null;
  }
  /**
   * Integrate this type into the Yjs instance.
   *
   * * Save this struct in the os
   * * This type is sent to other client
   * * Observer functions are fired
   *
   * @param {Doc} y The Yjs instance
   * @param {Item} item
   */
  _integrate(e, t) {
    super._integrate(e, t), this.insert(
      0,
      /** @type {Array<any>} */
      this._prelimContent
    ), this._prelimContent = null;
  }
  _copy() {
    return new st();
  }
  /**
   * Makes a copy of this data type that can be included somewhere else.
   *
   * Note that the content is only readable _after_ it has been included somewhere in the Ydoc.
   *
   * @return {YXmlFragment}
   */
  clone() {
    const e = new st();
    return e.insert(0, this.toArray().map((t) => t instanceof ke ? t.clone() : t)), e;
  }
  get length() {
    return this.doc ?? we(), this._prelimContent === null ? this._length : this._prelimContent.length;
  }
  /**
   * Create a subtree of childNodes.
   *
   * @example
   * const walker = elem.createTreeWalker(dom => dom.nodeName === 'div')
   * for (let node in walker) {
   *   // `node` is a div node
   *   nop(node)
   * }
   *
   * @param {function(AbstractType<any>):boolean} filter Function that is called on each child element and
   *                          returns a Boolean indicating whether the child
   *                          is to be included in the subtree.
   * @return {YXmlTreeWalker} A subtree and a position within it.
   *
   * @public
   */
  createTreeWalker(e) {
    return new zn(this, e);
  }
  /**
   * Returns the first YXmlElement that matches the query.
   * Similar to DOM's {@link querySelector}.
   *
   * Query support:
   *   - tagname
   * TODO:
   *   - id
   *   - attribute
   *
   * @param {CSS_Selector} query The query on the children.
   * @return {YXmlElement|YXmlText|YXmlHook|null} The first element that matches the query or null.
   *
   * @public
   */
  querySelector(e) {
    e = e.toUpperCase();
    const s = new zn(this, (i) => i.nodeName && i.nodeName.toUpperCase() === e).next();
    return s.done ? null : s.value;
  }
  /**
   * Returns all YXmlElements that match the query.
   * Similar to Dom's {@link querySelectorAll}.
   *
   * @todo Does not yet support all queries. Currently only query by tagName.
   *
   * @param {CSS_Selector} query The query on the children
   * @return {Array<YXmlElement|YXmlText|YXmlHook|null>} The elements that match this query.
   *
   * @public
   */
  querySelectorAll(e) {
    return e = e.toUpperCase(), nt(new zn(this, (t) => t.nodeName && t.nodeName.toUpperCase() === e));
  }
  /**
   * Creates YXmlEvent and calls observers.
   *
   * @param {Transaction} transaction
   * @param {Set<null|string>} parentSubs Keys changed on this type. `null` if list was modified.
   */
  _callObserver(e, t) {
    Tn(this, e, new Jc(this, t, e));
  }
  /**
   * Get the string representation of all the children of this YXmlFragment.
   *
   * @return {string} The string representation of all children.
   */
  toString() {
    return tr(this, (e) => e.toString()).join("");
  }
  /**
   * @return {string}
   */
  toJSON() {
    return this.toString();
  }
  /**
   * Creates a Dom Element that mirrors this YXmlElement.
   *
   * @param {Document} [_document=document] The document object (you must define
   *                                        this when calling this method in
   *                                        nodejs)
   * @param {Object<string, any>} [hooks={}] Optional property to customize how hooks
   *                                             are presented in the DOM
   * @param {any} [binding] You should not set this property. This is
   *                               used if DomBinding wants to create a
   *                               association to the created DOM type.
   * @return {Node} The {@link https://developer.mozilla.org/en-US/docs/Web/API/Element|Dom Element}
   *
   * @public
   */
  toDOM(e = document, t = {}, s) {
    const i = e.createDocumentFragment();
    return s !== void 0 && s._createAssociation(i, this), Vt(this, (r) => {
      i.insertBefore(r.toDOM(e, t, s), null);
    }), i;
  }
  /**
   * Inserts new content at an index.
   *
   * @example
   *  // Insert character 'a' at position 0
   *  xml.insert(0, [new Y.XmlText('text')])
   *
   * @param {number} index The index to insert content at
   * @param {Array<YXmlElement|YXmlText>} content The array of content
   */
  insert(e, t) {
    this.doc !== null ? Z(this.doc, (s) => {
      ir(s, this, e, t);
    }) : this._prelimContent.splice(e, 0, ...t);
  }
  /**
   * Inserts new content at an index.
   *
   * @example
   *  // Insert character 'a' at position 0
   *  xml.insert(0, [new Y.XmlText('text')])
   *
   * @param {null|Item|YXmlElement|YXmlText} ref The index to insert content at
   * @param {Array<YXmlElement|YXmlText>} content The array of content
   */
  insertAfter(e, t) {
    if (this.doc !== null)
      Z(this.doc, (s) => {
        const i = e && e instanceof ke ? e._item : e;
        an(s, this, i, t);
      });
    else {
      const s = (
        /** @type {Array<any>} */
        this._prelimContent
      ), i = e === null ? 0 : s.findIndex((r) => r === e) + 1;
      if (i === 0 && e !== null)
        throw Ve("Reference item not found");
      s.splice(i, 0, ...t);
    }
  }
  /**
   * Deletes elements starting from an index.
   *
   * @param {number} index Index at which to start deleting elements
   * @param {number} [length=1] The number of elements to remove. Defaults to 1.
   */
  delete(e, t = 1) {
    this.doc !== null ? Z(this.doc, (s) => {
      rr(s, this, e, t);
    }) : this._prelimContent.splice(e, t);
  }
  /**
   * Transforms this YArray to a JavaScript Array.
   *
   * @return {Array<YXmlElement|YXmlText|YXmlHook>}
   */
  toArray() {
    return er(this);
  }
  /**
   * Appends content to this YArray.
   *
   * @param {Array<YXmlElement|YXmlText>} content Array of content to append.
   */
  push(e) {
    this.insert(this.length, e);
  }
  /**
   * Prepends content to this YArray.
   *
   * @param {Array<YXmlElement|YXmlText>} content Array of content to prepend.
   */
  unshift(e) {
    this.insert(0, e);
  }
  /**
   * Returns the i-th element from a YArray.
   *
   * @param {number} index The index of the element to return from the YArray
   * @return {YXmlElement|YXmlText}
   */
  get(e) {
    return nr(this, e);
  }
  /**
   * Returns a portion of this YXmlFragment into a JavaScript Array selected
   * from start to end (end not included).
   *
   * @param {number} [start]
   * @param {number} [end]
   * @return {Array<YXmlElement|YXmlText>}
   */
  slice(e = 0, t = this.length) {
    return Zi(this, e, t);
  }
  /**
   * Executes a provided function on once on every child element.
   *
   * @param {function(YXmlElement|YXmlText,number, typeof self):void} f A function to execute on every element of this YArray.
   */
  forEach(e) {
    Vt(this, e);
  }
  /**
   * Transform the properties of this type to binary and write it to an
   * BinaryEncoder.
   *
   * This is called when this Item is sent to a remote peer.
   *
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder The encoder to write data to.
   */
  _write(e) {
    e.writeTypeRef(aa);
  }
}
const zc = (n) => new st();
class yt extends st {
  constructor(e = "UNDEFINED") {
    super(), this.nodeName = e, this._prelimAttrs = /* @__PURE__ */ new Map();
  }
  /**
   * @type {YXmlElement|YXmlText|null}
   */
  get nextSibling() {
    const e = this._item ? this._item.next : null;
    return e ? (
      /** @type {YXmlElement|YXmlText} */
      /** @type {ContentType} */
      e.content.type
    ) : null;
  }
  /**
   * @type {YXmlElement|YXmlText|null}
   */
  get prevSibling() {
    const e = this._item ? this._item.prev : null;
    return e ? (
      /** @type {YXmlElement|YXmlText} */
      /** @type {ContentType} */
      e.content.type
    ) : null;
  }
  /**
   * Integrate this type into the Yjs instance.
   *
   * * Save this struct in the os
   * * This type is sent to other client
   * * Observer functions are fired
   *
   * @param {Doc} y The Yjs instance
   * @param {Item} item
   */
  _integrate(e, t) {
    super._integrate(e, t), /** @type {Map<string, any>} */
    this._prelimAttrs.forEach((s, i) => {
      this.setAttribute(i, s);
    }), this._prelimAttrs = null;
  }
  /**
   * Creates an Item with the same effect as this Item (without position effect)
   *
   * @return {YXmlElement}
   */
  _copy() {
    return new yt(this.nodeName);
  }
  /**
   * Makes a copy of this data type that can be included somewhere else.
   *
   * Note that the content is only readable _after_ it has been included somewhere in the Ydoc.
   *
   * @return {YXmlElement<KV>}
   */
  clone() {
    const e = new yt(this.nodeName), t = this.getAttributes();
    return Zo(t, (s, i) => {
      e.setAttribute(
        i,
        /** @type {any} */
        s
      );
    }), e.insert(0, this.toArray().map((s) => s instanceof ke ? s.clone() : s)), e;
  }
  /**
   * Returns the XML serialization of this YXmlElement.
   * The attributes are ordered by attribute-name, so you can easily use this
   * method to compare YXmlElements
   *
   * @return {string} The string representation of this type.
   *
   * @public
   */
  toString() {
    const e = this.getAttributes(), t = [], s = [];
    for (const l in e)
      s.push(l);
    s.sort();
    const i = s.length;
    for (let l = 0; l < i; l++) {
      const c = s[l];
      t.push(c + '="' + e[c] + '"');
    }
    const r = this.nodeName.toLocaleLowerCase(), o = t.length > 0 ? " " + t.join(" ") : "";
    return `<${r}${o}>${super.toString()}</${r}>`;
  }
  /**
   * Removes an attribute from this YXmlElement.
   *
   * @param {string} attributeName The attribute name that is to be removed.
   *
   * @public
   */
  removeAttribute(e) {
    this.doc !== null ? Z(this.doc, (t) => {
      un(t, this, e);
    }) : this._prelimAttrs.delete(e);
  }
  /**
   * Sets or updates an attribute.
   *
   * @template {keyof KV & string} KEY
   *
   * @param {KEY} attributeName The attribute name that is to be set.
   * @param {KV[KEY]} attributeValue The attribute value that is to be set.
   *
   * @public
   */
  setAttribute(e, t) {
    this.doc !== null ? Z(this.doc, (s) => {
      Es(s, this, e, t);
    }) : this._prelimAttrs.set(e, t);
  }
  /**
   * Returns an attribute value that belongs to the attribute name.
   *
   * @template {keyof KV & string} KEY
   *
   * @param {KEY} attributeName The attribute name that identifies the
   *                               queried value.
   * @return {KV[KEY]|undefined} The queried attribute value.
   *
   * @public
   */
  getAttribute(e) {
    return (
      /** @type {any} */
      Ds(this, e)
    );
  }
  /**
   * Returns whether an attribute exists
   *
   * @param {string} attributeName The attribute name to check for existence.
   * @return {boolean} whether the attribute exists.
   *
   * @public
   */
  hasAttribute(e) {
    return (
      /** @type {any} */
      lr(this, e)
    );
  }
  /**
   * Returns all attribute name/value pairs in a JSON Object.
   *
   * @param {Snapshot} [snapshot]
   * @return {{ [Key in Extract<keyof KV,string>]?: KV[Key]}} A JSON Object that describes the attributes.
   *
   * @public
   */
  getAttributes(e) {
    return (
      /** @type {any} */
      e ? Oc(this, e) : or(this)
    );
  }
  /**
   * Creates a Dom Element that mirrors this YXmlElement.
   *
   * @param {Document} [_document=document] The document object (you must define
   *                                        this when calling this method in
   *                                        nodejs)
   * @param {Object<string, any>} [hooks={}] Optional property to customize how hooks
   *                                             are presented in the DOM
   * @param {any} [binding] You should not set this property. This is
   *                               used if DomBinding wants to create a
   *                               association to the created DOM type.
   * @return {Node} The {@link https://developer.mozilla.org/en-US/docs/Web/API/Element|Dom Element}
   *
   * @public
   */
  toDOM(e = document, t = {}, s) {
    const i = e.createElement(this.nodeName), r = this.getAttributes();
    for (const o in r) {
      const l = r[o];
      typeof l == "string" && i.setAttribute(o, l);
    }
    return Vt(this, (o) => {
      i.appendChild(o.toDOM(e, t, s));
    }), s !== void 0 && s._createAssociation(i, this), i;
  }
  /**
   * Transform the properties of this type to binary and write it to an
   * BinaryEncoder.
   *
   * This is called when this Item is sent to a remote peer.
   *
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder The encoder to write data to.
   */
  _write(e) {
    e.writeTypeRef(ca), e.writeKey(this.nodeName);
  }
}
const Gc = (n) => new yt(n.readKey());
class Jc extends In {
  /**
   * @param {YXmlElement|YXmlText|YXmlFragment} target The target on which the event is created.
   * @param {Set<string|null>} subs The set of changed attributes. `null` is included if the
   *                   child list changed.
   * @param {Transaction} transaction The transaction instance with which the
   *                                  change was created.
   */
  constructor(e, t, s) {
    super(e, s), this.childListChanged = !1, this.attributesChanged = /* @__PURE__ */ new Set(), t.forEach((i) => {
      i === null ? this.childListChanged = !0 : this.attributesChanged.add(i);
    });
  }
}
class dn extends mt {
  /**
   * @param {string} hookName nodeName of the Dom Node.
   */
  constructor(e) {
    super(), this.hookName = e;
  }
  /**
   * Creates an Item with the same effect as this Item (without position effect)
   */
  _copy() {
    return new dn(this.hookName);
  }
  /**
   * Makes a copy of this data type that can be included somewhere else.
   *
   * Note that the content is only readable _after_ it has been included somewhere in the Ydoc.
   *
   * @return {YXmlHook}
   */
  clone() {
    const e = new dn(this.hookName);
    return this.forEach((t, s) => {
      e.set(s, t);
    }), e;
  }
  /**
   * Creates a Dom Element that mirrors this YXmlElement.
   *
   * @param {Document} [_document=document] The document object (you must define
   *                                        this when calling this method in
   *                                        nodejs)
   * @param {Object.<string, any>} [hooks] Optional property to customize how hooks
   *                                             are presented in the DOM
   * @param {any} [binding] You should not set this property. This is
   *                               used if DomBinding wants to create a
   *                               association to the created DOM type
   * @return {Element} The {@link https://developer.mozilla.org/en-US/docs/Web/API/Element|Dom Element}
   *
   * @public
   */
  toDOM(e = document, t = {}, s) {
    const i = t[this.hookName];
    let r;
    return i !== void 0 ? r = i.createDom(this) : r = document.createElement(this.hookName), r.setAttribute("data-yjs-hook", this.hookName), s !== void 0 && s._createAssociation(r, this), r;
  }
  /**
   * Transform the properties of this type to binary and write it to an
   * BinaryEncoder.
   *
   * This is called when this Item is sent to a remote peer.
   *
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder The encoder to write data to.
   */
  _write(e) {
    e.writeTypeRef(ua), e.writeKey(this.hookName);
  }
}
const Wc = (n) => new dn(n.readKey());
class hn extends kt {
  /**
   * @type {YXmlElement|YXmlText|null}
   */
  get nextSibling() {
    const e = this._item ? this._item.next : null;
    return e ? (
      /** @type {YXmlElement|YXmlText} */
      /** @type {ContentType} */
      e.content.type
    ) : null;
  }
  /**
   * @type {YXmlElement|YXmlText|null}
   */
  get prevSibling() {
    const e = this._item ? this._item.prev : null;
    return e ? (
      /** @type {YXmlElement|YXmlText} */
      /** @type {ContentType} */
      e.content.type
    ) : null;
  }
  _copy() {
    return new hn();
  }
  /**
   * Makes a copy of this data type that can be included somewhere else.
   *
   * Note that the content is only readable _after_ it has been included somewhere in the Ydoc.
   *
   * @return {YXmlText}
   */
  clone() {
    const e = new hn();
    return e.applyDelta(this.toDelta()), e;
  }
  /**
   * Creates a Dom Element that mirrors this YXmlText.
   *
   * @param {Document} [_document=document] The document object (you must define
   *                                        this when calling this method in
   *                                        nodejs)
   * @param {Object<string, any>} [hooks] Optional property to customize how hooks
   *                                             are presented in the DOM
   * @param {any} [binding] You should not set this property. This is
   *                               used if DomBinding wants to create a
   *                               association to the created DOM type.
   * @return {Text} The {@link https://developer.mozilla.org/en-US/docs/Web/API/Element|Dom Element}
   *
   * @public
   */
  toDOM(e = document, t, s) {
    const i = e.createTextNode(this.toString());
    return s !== void 0 && s._createAssociation(i, this), i;
  }
  toString() {
    return this.toDelta().map((e) => {
      const t = [];
      for (const i in e.attributes) {
        const r = [];
        for (const o in e.attributes[i])
          r.push({ key: o, value: e.attributes[i][o] });
        r.sort((o, l) => o.key < l.key ? -1 : 1), t.push({ nodeName: i, attrs: r });
      }
      t.sort((i, r) => i.nodeName < r.nodeName ? -1 : 1);
      let s = "";
      for (let i = 0; i < t.length; i++) {
        const r = t[i];
        s += `<${r.nodeName}`;
        for (let o = 0; o < r.attrs.length; o++) {
          const l = r.attrs[o];
          s += ` ${l.key}="${l.value}"`;
        }
        s += ">";
      }
      s += e.insert;
      for (let i = t.length - 1; i >= 0; i--)
        s += `</${t[i].nodeName}>`;
      return s;
    }).join("");
  }
  /**
   * @return {string}
   */
  toJSON() {
    return this.toString();
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   */
  _write(e) {
    e.writeTypeRef(da);
  }
}
const Hc = (n) => new hn();
class xs {
  /**
   * @param {ID} id
   * @param {number} length
   */
  constructor(e, t) {
    this.id = e, this.length = t;
  }
  /**
   * @type {boolean}
   */
  get deleted() {
    throw Oe();
  }
  /**
   * Merge this struct with the item to the right.
   * This method is already assuming that `this.id.clock + this.length === this.id.clock`.
   * Also this method does *not* remove right from StructStore!
   * @param {AbstractStruct} right
   * @return {boolean} whether this merged with right
   */
  mergeWith(e) {
    return !1;
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder The encoder to write data to.
   * @param {number} offset
   * @param {number} encodingRef
   */
  write(e, t, s) {
    throw Oe();
  }
  /**
   * @param {Transaction} transaction
   * @param {number} offset
   */
  integrate(e, t) {
    throw Oe();
  }
}
const Kc = 0;
class xe extends xs {
  get deleted() {
    return !0;
  }
  delete() {
  }
  /**
   * @param {GC} right
   * @return {boolean}
   */
  mergeWith(e) {
    return this.constructor !== e.constructor ? !1 : (this.length += e.length, !0);
  }
  /**
   * @param {Transaction} transaction
   * @param {number} offset
   */
  integrate(e, t) {
    t > 0 && (this.id.clock += t, this.length -= t), Hi(e.doc.store, this);
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    e.writeInfo(Kc), e.writeLen(this.length - t);
  }
  /**
   * @param {Transaction} transaction
   * @param {StructStore} store
   * @return {null | number}
   */
  getMissing(e, t) {
    return null;
  }
}
class qt {
  /**
   * @param {Uint8Array} content
   */
  constructor(e) {
    this.content = e;
  }
  /**
   * @return {number}
   */
  getLength() {
    return 1;
  }
  /**
   * @return {Array<any>}
   */
  getContent() {
    return [this.content];
  }
  /**
   * @return {boolean}
   */
  isCountable() {
    return !0;
  }
  /**
   * @return {ContentBinary}
   */
  copy() {
    return new qt(this.content);
  }
  /**
   * @param {number} offset
   * @return {ContentBinary}
   */
  splice(e) {
    throw Oe();
  }
  /**
   * @param {ContentBinary} right
   * @return {boolean}
   */
  mergeWith(e) {
    return !1;
  }
  /**
   * @param {Transaction} transaction
   * @param {Item} item
   */
  integrate(e, t) {
  }
  /**
   * @param {Transaction} transaction
   */
  delete(e) {
  }
  /**
   * @param {StructStore} store
   */
  gc(e) {
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    e.writeBuf(this.content);
  }
  /**
   * @return {number}
   */
  getRef() {
    return 3;
  }
}
const Xc = (n) => new qt(n.readBuf());
class Ft {
  /**
   * @param {number} len
   */
  constructor(e) {
    this.len = e;
  }
  /**
   * @return {number}
   */
  getLength() {
    return this.len;
  }
  /**
   * @return {Array<any>}
   */
  getContent() {
    return [];
  }
  /**
   * @return {boolean}
   */
  isCountable() {
    return !1;
  }
  /**
   * @return {ContentDeleted}
   */
  copy() {
    return new Ft(this.len);
  }
  /**
   * @param {number} offset
   * @return {ContentDeleted}
   */
  splice(e) {
    const t = new Ft(this.len - e);
    return this.len = e, t;
  }
  /**
   * @param {ContentDeleted} right
   * @return {boolean}
   */
  mergeWith(e) {
    return this.len += e.len, !0;
  }
  /**
   * @param {Transaction} transaction
   * @param {Item} item
   */
  integrate(e, t) {
    ln(e.deleteSet, t.id.client, t.id.clock, this.len), t.markDeleted();
  }
  /**
   * @param {Transaction} transaction
   */
  delete(e) {
  }
  /**
   * @param {StructStore} store
   */
  gc(e) {
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    e.writeLen(this.len - t);
  }
  /**
   * @return {number}
   */
  getRef() {
    return 1;
  }
}
const Yc = (n) => new Ft(n.readLen()), hr = (n, e) => new St({ guid: n, ...e, shouldLoad: e.shouldLoad || e.autoLoad || !1 });
class zt {
  /**
   * @param {Doc} doc
   */
  constructor(e) {
    e._item && console.error("This document was already integrated as a sub-document. You should create a second instance instead with the same guid."), this.doc = e;
    const t = {};
    this.opts = t, e.gc || (t.gc = !1), e.autoLoad && (t.autoLoad = !0), e.meta !== null && (t.meta = e.meta);
  }
  /**
   * @return {number}
   */
  getLength() {
    return 1;
  }
  /**
   * @return {Array<any>}
   */
  getContent() {
    return [this.doc];
  }
  /**
   * @return {boolean}
   */
  isCountable() {
    return !0;
  }
  /**
   * @return {ContentDoc}
   */
  copy() {
    return new zt(hr(this.doc.guid, this.opts));
  }
  /**
   * @param {number} offset
   * @return {ContentDoc}
   */
  splice(e) {
    throw Oe();
  }
  /**
   * @param {ContentDoc} right
   * @return {boolean}
   */
  mergeWith(e) {
    return !1;
  }
  /**
   * @param {Transaction} transaction
   * @param {Item} item
   */
  integrate(e, t) {
    this.doc._item = t, e.subdocsAdded.add(this.doc), this.doc.shouldLoad && e.subdocsLoaded.add(this.doc);
  }
  /**
   * @param {Transaction} transaction
   */
  delete(e) {
    e.subdocsAdded.has(this.doc) ? e.subdocsAdded.delete(this.doc) : e.subdocsRemoved.add(this.doc);
  }
  /**
   * @param {StructStore} store
   */
  gc(e) {
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    e.writeString(this.doc.guid), e.writeAny(this.opts);
  }
  /**
   * @return {number}
   */
  getRef() {
    return 9;
  }
}
const Pc = (n) => new zt(hr(n.readString(), n.readAny()));
class rt {
  /**
   * @param {Object} embed
   */
  constructor(e) {
    this.embed = e;
  }
  /**
   * @return {number}
   */
  getLength() {
    return 1;
  }
  /**
   * @return {Array<any>}
   */
  getContent() {
    return [this.embed];
  }
  /**
   * @return {boolean}
   */
  isCountable() {
    return !0;
  }
  /**
   * @return {ContentEmbed}
   */
  copy() {
    return new rt(this.embed);
  }
  /**
   * @param {number} offset
   * @return {ContentEmbed}
   */
  splice(e) {
    throw Oe();
  }
  /**
   * @param {ContentEmbed} right
   * @return {boolean}
   */
  mergeWith(e) {
    return !1;
  }
  /**
   * @param {Transaction} transaction
   * @param {Item} item
   */
  integrate(e, t) {
  }
  /**
   * @param {Transaction} transaction
   */
  delete(e) {
  }
  /**
   * @param {StructStore} store
   */
  gc(e) {
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    e.writeJSON(this.embed);
  }
  /**
   * @return {number}
   */
  getRef() {
    return 5;
  }
}
const Qc = (n) => new rt(n.readJSON());
class ue {
  /**
   * @param {string} key
   * @param {Object} value
   */
  constructor(e, t) {
    this.key = e, this.value = t;
  }
  /**
   * @return {number}
   */
  getLength() {
    return 1;
  }
  /**
   * @return {Array<any>}
   */
  getContent() {
    return [];
  }
  /**
   * @return {boolean}
   */
  isCountable() {
    return !1;
  }
  /**
   * @return {ContentFormat}
   */
  copy() {
    return new ue(this.key, this.value);
  }
  /**
   * @param {number} _offset
   * @return {ContentFormat}
   */
  splice(e) {
    throw Oe();
  }
  /**
   * @param {ContentFormat} _right
   * @return {boolean}
   */
  mergeWith(e) {
    return !1;
  }
  /**
   * @param {Transaction} _transaction
   * @param {Item} item
   */
  integrate(e, t) {
    const s = (
      /** @type {YText} */
      t.parent
    );
    s._searchMarker = null, s._hasFormatting = !0;
  }
  /**
   * @param {Transaction} transaction
   */
  delete(e) {
  }
  /**
   * @param {StructStore} store
   */
  gc(e) {
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    e.writeKey(this.key), e.writeJSON(this.value);
  }
  /**
   * @return {number}
   */
  getRef() {
    return 6;
  }
}
const Zc = (n) => new ue(n.readKey(), n.readJSON());
class fn {
  /**
   * @param {Array<any>} arr
   */
  constructor(e) {
    this.arr = e;
  }
  /**
   * @return {number}
   */
  getLength() {
    return this.arr.length;
  }
  /**
   * @return {Array<any>}
   */
  getContent() {
    return this.arr;
  }
  /**
   * @return {boolean}
   */
  isCountable() {
    return !0;
  }
  /**
   * @return {ContentJSON}
   */
  copy() {
    return new fn(this.arr);
  }
  /**
   * @param {number} offset
   * @return {ContentJSON}
   */
  splice(e) {
    const t = new fn(this.arr.slice(e));
    return this.arr = this.arr.slice(0, e), t;
  }
  /**
   * @param {ContentJSON} right
   * @return {boolean}
   */
  mergeWith(e) {
    return this.arr = this.arr.concat(e.arr), !0;
  }
  /**
   * @param {Transaction} transaction
   * @param {Item} item
   */
  integrate(e, t) {
  }
  /**
   * @param {Transaction} transaction
   */
  delete(e) {
  }
  /**
   * @param {StructStore} store
   */
  gc(e) {
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    const s = this.arr.length;
    e.writeLen(s - t);
    for (let i = t; i < s; i++) {
      const r = this.arr[i];
      e.writeString(r === void 0 ? "undefined" : JSON.stringify(r));
    }
  }
  /**
   * @return {number}
   */
  getRef() {
    return 2;
  }
}
const ea = (n) => {
  const e = n.readLen(), t = [];
  for (let s = 0; s < e; s++) {
    const i = n.readString();
    i === "undefined" ? t.push(void 0) : t.push(JSON.parse(i));
  }
  return new fn(t);
}, ta = sn("node_env") === "development";
class it {
  /**
   * @param {Array<any>} arr
   */
  constructor(e) {
    this.arr = e, ta && fi(e);
  }
  /**
   * @return {number}
   */
  getLength() {
    return this.arr.length;
  }
  /**
   * @return {Array<any>}
   */
  getContent() {
    return this.arr;
  }
  /**
   * @return {boolean}
   */
  isCountable() {
    return !0;
  }
  /**
   * @return {ContentAny}
   */
  copy() {
    return new it(this.arr);
  }
  /**
   * @param {number} offset
   * @return {ContentAny}
   */
  splice(e) {
    const t = new it(this.arr.slice(e));
    return this.arr = this.arr.slice(0, e), t;
  }
  /**
   * @param {ContentAny} right
   * @return {boolean}
   */
  mergeWith(e) {
    return this.arr = this.arr.concat(e.arr), !0;
  }
  /**
   * @param {Transaction} transaction
   * @param {Item} item
   */
  integrate(e, t) {
  }
  /**
   * @param {Transaction} transaction
   */
  delete(e) {
  }
  /**
   * @param {StructStore} store
   */
  gc(e) {
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    const s = this.arr.length;
    e.writeLen(s - t);
    for (let i = t; i < s; i++) {
      const r = this.arr[i];
      e.writeAny(r);
    }
  }
  /**
   * @return {number}
   */
  getRef() {
    return 8;
  }
}
const na = (n) => {
  const e = n.readLen(), t = [];
  for (let s = 0; s < e; s++)
    t.push(n.readAny());
  return new it(t);
};
class je {
  /**
   * @param {string} str
   */
  constructor(e) {
    this.str = e;
  }
  /**
   * @return {number}
   */
  getLength() {
    return this.str.length;
  }
  /**
   * @return {Array<any>}
   */
  getContent() {
    return this.str.split("");
  }
  /**
   * @return {boolean}
   */
  isCountable() {
    return !0;
  }
  /**
   * @return {ContentString}
   */
  copy() {
    return new je(this.str);
  }
  /**
   * @param {number} offset
   * @return {ContentString}
   */
  splice(e) {
    const t = new je(this.str.slice(e));
    this.str = this.str.slice(0, e);
    const s = this.str.charCodeAt(e - 1);
    return s >= 55296 && s <= 56319 && (this.str = this.str.slice(0, e - 1) + "�", t.str = "�" + t.str.slice(1)), t;
  }
  /**
   * @param {ContentString} right
   * @return {boolean}
   */
  mergeWith(e) {
    return this.str += e.str, !0;
  }
  /**
   * @param {Transaction} transaction
   * @param {Item} item
   */
  integrate(e, t) {
  }
  /**
   * @param {Transaction} transaction
   */
  delete(e) {
  }
  /**
   * @param {StructStore} store
   */
  gc(e) {
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    e.writeString(t === 0 ? this.str : this.str.slice(t));
  }
  /**
   * @return {number}
   */
  getRef() {
    return 4;
  }
}
const sa = (n) => new je(n.readString()), ia = [
  Nc,
  Uc,
  qc,
  Gc,
  zc,
  Wc,
  Hc
], ra = 0, oa = 1, la = 2, ca = 3, aa = 4, ua = 5, da = 6;
class We {
  /**
   * @param {AbstractType<any>} type
   */
  constructor(e) {
    this.type = e;
  }
  /**
   * @return {number}
   */
  getLength() {
    return 1;
  }
  /**
   * @return {Array<any>}
   */
  getContent() {
    return [this.type];
  }
  /**
   * @return {boolean}
   */
  isCountable() {
    return !0;
  }
  /**
   * @return {ContentType}
   */
  copy() {
    return new We(this.type._copy());
  }
  /**
   * @param {number} offset
   * @return {ContentType}
   */
  splice(e) {
    throw Oe();
  }
  /**
   * @param {ContentType} right
   * @return {boolean}
   */
  mergeWith(e) {
    return !1;
  }
  /**
   * @param {Transaction} transaction
   * @param {Item} item
   */
  integrate(e, t) {
    this.type._integrate(e.doc, t);
  }
  /**
   * @param {Transaction} transaction
   */
  delete(e) {
    let t = this.type._start;
    for (; t !== null; )
      t.deleted ? t.id.clock < (e.beforeState.get(t.id.client) || 0) && e._mergeStructs.push(t) : t.delete(e), t = t.right;
    this.type._map.forEach((s) => {
      s.deleted ? s.id.clock < (e.beforeState.get(s.id.client) || 0) && e._mergeStructs.push(s) : s.delete(e);
    }), e.changed.delete(this.type);
  }
  /**
   * @param {StructStore} store
   */
  gc(e) {
    let t = this.type._start;
    for (; t !== null; )
      t.gc(e, !0), t = t.right;
    this.type._start = null, this.type._map.forEach(
      /** @param {Item | null} item */
      (s) => {
        for (; s !== null; )
          s.gc(e, !0), s = s.left;
      }
    ), this.type._map = /* @__PURE__ */ new Map();
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    this.type._write(e);
  }
  /**
   * @return {number}
   */
  getRef() {
    return 7;
  }
}
const ha = (n) => new We(ia[n.readTypeRef()](n)), gn = (n, e, t) => {
  const { client: s, clock: i } = e.id, r = new ae(
    H(s, i + t),
    e,
    H(s, i + t - 1),
    e.right,
    e.rightOrigin,
    e.parent,
    e.parentSub,
    e.content.splice(t)
  );
  return e.deleted && r.markDeleted(), e.keep && (r.keep = !0), e.redone !== null && (r.redone = H(e.redone.client, e.redone.clock + t)), e.right = r, r.right !== null && (r.right.left = r), n._mergeStructs.push(r), r.parentSub !== null && r.right === null && r.parent._map.set(r.parentSub, r), e.length = t, r;
};
class ae extends xs {
  /**
   * @param {ID} id
   * @param {Item | null} left
   * @param {ID | null} origin
   * @param {Item | null} right
   * @param {ID | null} rightOrigin
   * @param {AbstractType<any>|ID|null} parent Is a type if integrated, is null if it is possible to copy parent from left or right, is ID before integration to search for it.
   * @param {string | null} parentSub
   * @param {AbstractContent} content
   */
  constructor(e, t, s, i, r, o, l, c) {
    super(e, c.getLength()), this.origin = s, this.left = t, this.right = i, this.rightOrigin = r, this.parent = o, this.parentSub = l, this.redone = null, this.content = c, this.info = this.content.isCountable() ? Os : 0;
  }
  /**
   * This is used to mark the item as an indexed fast-search marker
   *
   * @type {boolean}
   */
  set marker(e) {
    (this.info & Rn) > 0 !== e && (this.info ^= Rn);
  }
  get marker() {
    return (this.info & Rn) > 0;
  }
  /**
   * If true, do not garbage collect this Item.
   */
  get keep() {
    return (this.info & Ls) > 0;
  }
  set keep(e) {
    this.keep !== e && (this.info ^= Ls);
  }
  get countable() {
    return (this.info & Os) > 0;
  }
  /**
   * Whether this item was deleted or not.
   * @type {Boolean}
   */
  get deleted() {
    return (this.info & On) > 0;
  }
  set deleted(e) {
    this.deleted !== e && (this.info ^= On);
  }
  markDeleted() {
    this.info |= On;
  }
  /**
   * Return the creator clientID of the missing op or define missing items and return null.
   *
   * @param {Transaction} transaction
   * @param {StructStore} store
   * @return {null | number}
   */
  getMissing(e, t) {
    if (this.origin && this.origin.client !== this.id.client && this.origin.clock >= ge(t, this.origin.client))
      return this.origin.client;
    if (this.rightOrigin && this.rightOrigin.client !== this.id.client && this.rightOrigin.clock >= ge(t, this.rightOrigin.client))
      return this.rightOrigin.client;
    if (this.parent && this.parent.constructor === dt && this.id.client !== this.parent.client && this.parent.clock >= ge(t, this.parent.client))
      return this.parent.client;
    if (this.origin && (this.left = Xs(e, t, this.origin), this.origin = this.left.lastId), this.rightOrigin && (this.right = Qe(e, this.rightOrigin), this.rightOrigin = this.right.id), this.left && this.left.constructor === xe || this.right && this.right.constructor === xe)
      this.parent = null;
    else if (!this.parent)
      this.left && this.left.constructor === ae ? (this.parent = this.left.parent, this.parentSub = this.left.parentSub) : this.right && this.right.constructor === ae && (this.parent = this.right.parent, this.parentSub = this.right.parentSub);
    else if (this.parent.constructor === dt) {
      const s = Bn(t, this.parent);
      s.constructor === xe ? this.parent = null : this.parent = /** @type {ContentType} */
      s.content.type;
    }
    return null;
  }
  /**
   * @param {Transaction} transaction
   * @param {number} offset
   */
  integrate(e, t) {
    if (t > 0 && (this.id.clock += t, this.left = Xs(e, e.doc.store, H(this.id.client, this.id.clock - 1)), this.origin = this.left.lastId, this.content = this.content.splice(t), this.length -= t), this.parent) {
      if (!this.left && (!this.right || this.right.left !== null) || this.left && this.left.right !== this.right) {
        let s = this.left, i;
        if (s !== null)
          i = s.right;
        else if (this.parentSub !== null)
          for (i = /** @type {AbstractType<any>} */
          this.parent._map.get(this.parentSub) || null; i !== null && i.left !== null; )
            i = i.left;
        else
          i = /** @type {AbstractType<any>} */
          this.parent._start;
        const r = /* @__PURE__ */ new Set(), o = /* @__PURE__ */ new Set();
        for (; i !== null && i !== this.right; ) {
          if (o.add(i), r.add(i), Jt(this.origin, i.origin)) {
            if (i.id.client < this.id.client)
              s = i, r.clear();
            else if (Jt(this.rightOrigin, i.rightOrigin))
              break;
          } else if (i.origin !== null && o.has(Bn(e.doc.store, i.origin)))
            r.has(Bn(e.doc.store, i.origin)) || (s = i, r.clear());
          else
            break;
          i = i.right;
        }
        this.left = s;
      }
      if (this.left !== null) {
        const s = this.left.right;
        this.right = s, this.left.right = this;
      } else {
        let s;
        if (this.parentSub !== null)
          for (s = /** @type {AbstractType<any>} */
          this.parent._map.get(this.parentSub) || null; s !== null && s.left !== null; )
            s = s.left;
        else
          s = /** @type {AbstractType<any>} */
          this.parent._start, this.parent._start = this;
        this.right = s;
      }
      this.right !== null ? this.right.left = this : this.parentSub !== null && (this.parent._map.set(this.parentSub, this), this.left !== null && this.left.delete(e)), this.parentSub === null && this.countable && !this.deleted && (this.parent._length += this.length), Hi(e.doc.store, this), this.content.integrate(e, this), Ps(
        e,
        /** @type {AbstractType<any>} */
        this.parent,
        this.parentSub
      ), /** @type {AbstractType<any>} */
      (this.parent._item !== null && /** @type {AbstractType<any>} */
      this.parent._item.deleted || this.parentSub !== null && this.right !== null) && this.delete(e);
    } else
      new xe(this.id, this.length).integrate(e, 0);
  }
  /**
   * Returns the next non-deleted item
   */
  get next() {
    let e = this.right;
    for (; e !== null && e.deleted; )
      e = e.right;
    return e;
  }
  /**
   * Returns the previous non-deleted item
   */
  get prev() {
    let e = this.left;
    for (; e !== null && e.deleted; )
      e = e.left;
    return e;
  }
  /**
   * Computes the last content address of this Item.
   */
  get lastId() {
    return this.length === 1 ? this.id : H(this.id.client, this.id.clock + this.length - 1);
  }
  /**
   * Try to merge two items
   *
   * @param {Item} right
   * @return {boolean}
   */
  mergeWith(e) {
    if (this.constructor === e.constructor && Jt(e.origin, this.lastId) && this.right === e && Jt(this.rightOrigin, e.rightOrigin) && this.id.client === e.id.client && this.id.clock + this.length === e.id.clock && this.deleted === e.deleted && this.redone === null && e.redone === null && this.content.constructor === e.content.constructor && this.content.mergeWith(e.content)) {
      const t = (
        /** @type {AbstractType<any>} */
        this.parent._searchMarker
      );
      return t && t.forEach((s) => {
        s.p === e && (s.p = this, !this.deleted && this.countable && (s.index -= this.length));
      }), e.keep && (this.keep = !0), this.right = e.right, this.right !== null && (this.right.left = this), this.length += e.length, !0;
    }
    return !1;
  }
  /**
   * Mark this Item as deleted.
   *
   * @param {Transaction} transaction
   */
  delete(e) {
    if (!this.deleted) {
      const t = (
        /** @type {AbstractType<any>} */
        this.parent
      );
      this.countable && this.parentSub === null && (t._length -= this.length), this.markDeleted(), ln(e.deleteSet, this.id.client, this.id.clock, this.length), Ps(e, t, this.parentSub), this.content.delete(e);
    }
  }
  /**
   * @param {StructStore} store
   * @param {boolean} parentGCd
   */
  gc(e, t) {
    if (!this.deleted)
      throw Ie();
    this.content.gc(e), t ? mc(e, this, new xe(this.id, this.length)) : this.content = new Ft(this.length);
  }
  /**
   * Transform the properties of this type to binary and write it to an
   * BinaryEncoder.
   *
   * This is called when this Item is sent to a remote peer.
   *
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder The encoder to write data to.
   * @param {number} offset
   */
  write(e, t) {
    const s = t > 0 ? H(this.id.client, this.id.clock + t - 1) : this.origin, i = this.rightOrigin, r = this.parentSub, o = this.content.getRef() & vn | (s === null ? 0 : De) | // origin is defined
    (i === null ? 0 : Ge) | // right origin is defined
    (r === null ? 0 : At);
    if (e.writeInfo(o), s !== null && e.writeLeftID(s), i !== null && e.writeRightID(i), s === null && i === null) {
      const l = (
        /** @type {AbstractType<any>} */
        this.parent
      );
      if (l._item !== void 0) {
        const c = l._item;
        if (c === null) {
          const u = pc(l);
          e.writeParentInfo(!0), e.writeString(u);
        } else
          e.writeParentInfo(!1), e.writeLeftID(c.id);
      } else l.constructor === String ? (e.writeParentInfo(!0), e.writeString(l)) : l.constructor === dt ? (e.writeParentInfo(!1), e.writeLeftID(l)) : Ie();
      r !== null && e.writeString(r);
    }
    this.content.write(e, t);
  }
}
const fr = (n, e) => fa[e & vn](n), fa = [
  () => {
    Ie();
  },
  // GC is not ItemContent
  Yc,
  // 1
  ea,
  // 2
  Xc,
  // 3
  sa,
  // 4
  Qc,
  // 5
  Zc,
  // 6
  ha,
  // 7
  na,
  // 8
  Pc,
  // 9
  () => {
    Ie();
  }
  // 10 - Skip is not ItemContent
], ga = 10;
class Ae extends xs {
  get deleted() {
    return !0;
  }
  delete() {
  }
  /**
   * @param {Skip} right
   * @return {boolean}
   */
  mergeWith(e) {
    return this.constructor !== e.constructor ? !1 : (this.length += e.length, !0);
  }
  /**
   * @param {Transaction} transaction
   * @param {number} offset
   */
  integrate(e, t) {
    Ie();
  }
  /**
   * @param {UpdateEncoderV1 | UpdateEncoderV2} encoder
   * @param {number} offset
   */
  write(e, t) {
    e.writeInfo(ga), Y(e.restEncoder, this.length - t);
  }
  /**
   * @param {Transaction} transaction
   * @param {StructStore} store
   * @return {null | number}
   */
  getMissing(e, t) {
    return null;
  }
}
const gr = (
  /** @type {any} */
  typeof globalThis < "u" ? globalThis : typeof window < "u" ? window : typeof global < "u" ? global : {}
), pr = "__ $YJS$ __";
gr[pr] === !0 && console.error("Yjs was already imported. This breaks constructor checks and will lead to issues! - https://github.com/yjs/yjs/issues/438");
gr[pr] = !0;
const Gn = "kickside.kb10.engine.live.doc.update", Jn = "kickside.kb10.engine.live.doc.presence", Wn = "kickside.kb10.engine.live.doc.revoked";
function pa(n) {
  let e = "";
  for (let s = 0; s < n.length; s += 32768)
    e += String.fromCharCode(...n.subarray(s, s + 32768));
  return btoa(e);
}
function Hn(n) {
  const e = atob(n), t = new Uint8Array(e.length);
  for (let s = 0; s < e.length; s++) t[s] = e.charCodeAt(s);
  return t;
}
function vr(n, e) {
  if (n === e) return null;
  let t = 0;
  const s = Math.min(n.length, e.length);
  for (; t < s && n.charCodeAt(t) === e.charCodeAt(t); )
    t++;
  let i = 0;
  for (; i < s - t && n.charCodeAt(n.length - 1 - i) === e.charCodeAt(e.length - 1 - i); )
    i++;
  return {
    index: t,
    deleteCount: n.length - t - i,
    insertText: e.slice(t, e.length - i)
  };
}
function Kt(n) {
  return !!n && typeof n == "object" && !Array.isArray(n);
}
function va(n) {
  const e = Kt(n) ? n : {}, t = typeof e.topic == "string" ? e.topic : "", s = Kt(e.data) ? e.data : Kt(e.payload) ? e.payload : Kt(e.detail) ? e.detail : e;
  return { topic: t, data: s };
}
function ma(n) {
  const e = $("idle"), t = $(""), s = $(0), i = $(0), r = $(!1), o = $(null), l = $({}), c = z(() => {
    const _ = Date.now();
    return Object.values(l.value).filter((p) => _ - p.lastSeen < 2e4);
  }), u = z(() => c.value.length);
  let a = null, d = null, f = [], h = null, v = null, w = null, q = [];
  const oe = /* @__PURE__ */ new Set();
  let P = null, U = !1;
  function K(_, p = "human") {
    _ && (l.value = {
      ...l.value,
      [_]: { actorId: _, authorKind: p, lastSeen: Date.now() }
    });
  }
  function R(_, p, k, C) {
    if (!(!a || !d || !_)) {
      if (typeof p == "number" && p > 0) {
        if (oe.has(p)) return;
        oe.add(p), p > s.value && (s.value = p);
      }
      try {
        const S = Hn(_);
        if (!S.length) return;
        const V = d.toString();
        jn(a, S, "remote");
        const le = d.toString();
        if (k) {
          const ee = C === "agent" ? "agent" : "human";
          K(k, ee), o.value = { actorId: k, authorKind: ee };
        }
        le !== V && n.onRemoteText(le, { actorId: k, authorKind: C, seq: p });
      } catch {
      }
    }
  }
  function ve(_) {
    return !(String(_.node_id || "") !== n.nodeId() || t.value && _.store_id && String(_.store_id) !== t.value);
  }
  function be(_, p) {
    if (e.value !== "connected") return;
    const k = va(p), C = _ || k.topic, S = k.data;
    ve(S) && (C === Gn && typeof S.update_b64 == "string" ? R(
      S.update_b64,
      typeof S.seq == "number" ? S.seq : void 0,
      typeof S.actor_id == "string" ? S.actor_id : void 0,
      typeof S.author_kind == "string" ? S.author_kind : void 0
    ) : C === Jn && typeof S.actor_id == "string" ? K(S.actor_id, "human") : C === Wn && (e.value = "revoked", N(), n.onRevoked?.(String(S.reason || "access_revoked"))));
  }
  function Se() {
    j();
    const _ = [
      Gt(Gn, (p) => be(Gn, p)),
      Gt(Jn, (p) => be(Jn, p)),
      Gt(Wn, (p) => be(Wn, p)),
      Gt("@message", (p) => be(null, p))
    ];
    for (const p of _)
      typeof p == "function" && q.push(p);
  }
  async function Re() {
    if (e.value !== "connected" || U) return;
    const _ = n.kbId(), p = n.nodeId();
    if (!(!_ || !p))
      try {
        const { data: k } = await ie.get(
          `/api/v1/kb10/${encodeURIComponent(_)}/documents/${encodeURIComponent(p)}/live/updates?after=${s.value}`
        );
        if (!k?.success || e.value !== "connected") return;
        if (typeof k.snapshot_b64 == "string" && k.snapshot_b64 && R(k.snapshot_b64), Array.isArray(k.updates))
          for (const C of k.updates)
            C && typeof C.update_b64 == "string" && R(C.update_b64, C.seq, C.actor_id, C.author_kind);
      } catch {
      }
  }
  async function me(_ = 0) {
    if (e.value !== "connected" || U) return;
    const p = n.kbId(), k = n.nodeId();
    if (!(!p || !k))
      try {
        await ie.post(`/api/v1/kb10/${encodeURIComponent(p)}/documents/${encodeURIComponent(k)}/live/presence`, {
          payload: JSON.stringify({ cursor: _ })
        });
      } catch {
      }
  }
  async function se() {
    if (h !== null && (clearTimeout(h), h = null), P && await P, !f.length || e.value !== "connected") return;
    const _ = f.splice(0, f.length), p = _.length === 1 ? _[0] : Sc(_), k = n.kbId(), C = n.nodeId();
    if (!k || !C || !p.length) return;
    r.value = !0;
    const S = (async () => {
      try {
        const { data: V } = await ie.post(
          `/api/v1/kb10/${encodeURIComponent(k)}/documents/${encodeURIComponent(C)}/live/updates`,
          { update_b64: pa(p) }
        );
        V?.success && typeof V.seq == "number" && (oe.add(V.seq), V.seq > s.value && (s.value = V.seq));
      } catch {
        f.unshift(p);
      } finally {
        r.value = !1;
      }
    })();
    P = S, await S, P === S && (P = null);
  }
  function de(_) {
    if (e.value !== "connected" || !a || !d) return;
    const p = d.toString(), k = vr(p, _);
    k && a.transact(() => {
      k.deleteCount > 0 && d.delete(k.index, k.deleteCount), k.insertText.length > 0 && d.insert(k.index, k.insertText);
    }, "local");
  }
  function x() {
    h !== null && clearTimeout(h), h = setTimeout(() => {
      h = null, se();
    }, n.debounceMs ?? 100);
  }
  async function I(_) {
    const p = n.kbId(), k = n.nodeId();
    if (!p || !k) return null;
    N(), oe.clear(), f = [], l.value = {}, o.value = null;
    try {
      const { data: C } = await ie.post(
        `/api/v1/kb10/${encodeURIComponent(p)}/documents/${encodeURIComponent(k)}/live/join`,
        {}
      );
      if (!C?.success)
        return e.value = "offline", null;
      const S = new St(), V = S.getText("content");
      if (typeof C.snapshot_b64 == "string" && C.snapshot_b64 && jn(S, Hn(C.snapshot_b64), "remote"), Array.isArray(C.updates))
        for (const le of C.updates)
          le && typeof le.update_b64 == "string" && le.update_b64 && (jn(S, Hn(le.update_b64), "remote"), typeof le.seq == "number" && oe.add(le.seq));
      return V.length === 0 && _ && !C.snapshot_b64 && S.transact(() => {
        V.insert(0, _);
      }, "seed"), S.on("update", (le, ee) => {
        ee === "local" && (f.push(le), x());
      }), a = S, d = V, t.value = typeof C.store_id == "string" ? C.store_id : "", s.value = typeof C.head_seq == "number" ? C.head_seq : 0, i.value = typeof C.settled_version == "number" ? C.settled_version : 0, e.value = "connected", Se(), me(0), (n.catchupMs ?? 3e3) > 0 && (v = setInterval(() => {
        Re();
      }, n.catchupMs ?? 3e3)), w = setInterval(() => {
        const le = Date.now(), ee = {};
        for (const [Et, He] of Object.entries(l.value))
          le - He.lastSeen < 2e4 && (ee[Et] = He);
        l.value = ee, me(0);
      }, 8e3), { text: V.toString(), settledVersion: i.value };
    } catch {
      return e.value = "offline", null;
    }
  }
  async function F(_, p) {
    if (e.value !== "connected") return null;
    await se();
    const k = n.kbId(), C = n.nodeId();
    if (!k || !C) return null;
    const { data: S } = await ie.post(
      `/api/v1/kb10/${encodeURIComponent(k)}/documents/${encodeURIComponent(C)}/live/settle`,
      { title: _, markdown: p }
    );
    if (!S?.success) throw new Error(S?.error || "Could not settle live document");
    const V = Number(S.version || i.value + 1);
    return i.value = V, typeof S.head_seq == "number" && (s.value = S.head_seq), {
      id: C,
      title: typeof S.title == "string" ? S.title : _ || "",
      content: typeof S.content == "string" ? S.content : d?.toString() || p || "",
      version: V,
      headSeq: s.value
    };
  }
  function j() {
    for (const _ of q.splice(0))
      try {
        _();
      } catch {
      }
  }
  function N() {
    j(), h !== null && (clearTimeout(h), h = null), v !== null && (clearInterval(v), v = null), w !== null && (clearInterval(w), w = null);
  }
  async function L() {
    if (e.value === "connected") {
      await se().catch(() => {
      });
      const _ = n.kbId(), p = n.nodeId();
      if (N(), e.value = "idle", _ && p)
        try {
          await ie.post(`/api/v1/kb10/${encodeURIComponent(_)}/documents/${encodeURIComponent(p)}/live/leave`, {});
        } catch {
        }
    } else
      N();
    a?.destroy(), a = null, d = null;
  }
  function E() {
    return d ? d.toString() : "";
  }
  return wt(() => {
    U = !0, L();
  }), {
    status: e,
    storeId: t,
    headSeq: s,
    settledVersion: i,
    syncing: r,
    activePeers: c,
    peerCount: u,
    lastRemoteAuthor: o,
    join: I,
    leave: L,
    applyLocalText: de,
    flush: se,
    settle: F,
    sendPresence: me,
    pollCatchup: Re,
    currentText: E
  };
}
const ka = {
  class: "de",
  "aria-label": "Document editor"
}, ya = { class: "de-top" }, wa = ["disabled"], ba = { class: "de-top-meta" }, _a = {
  key: 0,
  class: "de-pill peers",
  role: "status"
}, Ca = {
  key: 1,
  class: "de-pill remote",
  role: "status"
}, Sa = {
  key: 2,
  class: "dr-chip"
}, $a = { class: "de-words" }, Ea = {
  key: 0,
  class: "de-conflict",
  role: "alert"
}, Da = { class: "de-conflict-head" }, xa = { class: "de-conflict-body" }, Ia = { class: "de-conflict-actions" }, Aa = {
  key: 1,
  class: "de-alert err",
  role: "alert"
}, Ta = {
  key: 2,
  class: "de-alert ok",
  role: "status"
}, La = {
  class: "de-toolbar",
  role: "toolbar",
  "aria-label": "Formatting"
}, Oa = { class: "de-toolbar-group" }, Ra = {
  class: "de-mode-switch",
  role: "tablist",
  "aria-label": "Editor layout"
}, Na = ["aria-selected"], Ma = ["aria-selected"], Ua = ["aria-selected"], Va = ["value", "readonly"], Fa = {
  key: 1,
  class: "de-preview",
  "aria-label": "Document preview"
}, ja = ["source"], Ba = { class: "de-foot" }, qa = { class: "de-hint" }, za = { class: "de-foot-actions" }, Ga = /* @__PURE__ */ bt({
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
  setup(n, { emit: e }) {
    const t = n, s = e, i = $(t.initialTitle), r = $(t.initialContent), o = $(t.initialVersion), l = $("write"), c = $(!1), u = $(""), a = $(""), d = $(""), f = $(null), h = $(null);
    let v = null;
    const w = ma({
      kbId: () => t.kbId,
      nodeId: () => t.nodeId,
      onRemoteText(x, I) {
        const F = h.value, j = r.value, N = F ? F.selectionStart : 0, L = F ? F.selectionEnd : 0, E = vr(j, x);
        if (r.value = x, I.authorKind === "agent" ? d.value = "Agent merged a live edit" : d.value = "Collaborator updated live", v !== null && clearTimeout(v), v = setTimeout(() => {
          d.value = "";
        }, 4e3), F && E && document.activeElement === F) {
          const _ = E.insertText.length - E.deleteCount, p = N > E.index ? Math.max(E.index, N + _) : N, k = L > E.index ? Math.max(E.index, L + _) : L;
          Kn(() => {
            h.value && h.value.setSelectionRange(p, k);
          });
        }
      },
      onRevoked() {
        u.value = "Your access to this document was revoked. Live editing has ended.";
      }
    }), q = z(() => w.status.value), oe = z(() => {
      const x = w.peerCount.value;
      return x <= 0 ? "" : `${x + 1} editing`;
    }), P = z(
      () => i.value !== t.initialTitle || r.value !== t.initialContent
    ), U = z(() => {
      const x = r.value.trim();
      return x ? x.split(/\s+/).length : 0;
    }), K = z(() => en(r.value));
    async function R() {
      const x = await w.join(r.value);
      x && (x.text && (r.value = x.text), x.settledVersion > o.value && (o.value = x.settledVersion));
    }
    Te(() => t.nodeId, () => {
      w.leave().then(() => (i.value = t.initialTitle, r.value = t.initialContent, o.value = t.initialVersion, f.value = null, u.value = "", a.value = "", d.value = "", R()));
    });
    function ve(x) {
      const I = x.target.value;
      r.value = I, w.status.value === "connected" && w.applyLocalText(I);
    }
    function be(x) {
      const I = h.value, F = r.value, j = I ? I.selectionStart : F.length, N = I ? I.selectionEnd : F.length, L = F.slice(j, N);
      let E = "", _ = 0;
      switch (x) {
        case "h1":
          E = `# ${L || "Heading"}`, _ = E.length;
          break;
        case "h2":
          E = `## ${L || "Section"}`, _ = E.length;
          break;
        case "bold":
          E = `**${L || "bold text"}**`, _ = E.length - 2;
          break;
        case "italic":
          E = `*${L || "italic text"}*`, _ = E.length - 1;
          break;
        case "code":
          E = `\`${L || "code"}\``, _ = E.length - 1;
          break;
        case "link": {
          const k = L || "link text", C = "https://example.com";
          E = Dr(C) ? `[${k}](${C})` : k, _ = E.length - 1;
          break;
        }
        case "ul":
          E = L ? L.split(`
`).map((k) => `- ${k}`).join(`
`) : "- List item", _ = E.length;
          break;
        case "ol":
          E = L ? L.split(`
`).map((k, C) => `${C + 1}. ${k}`).join(`
`) : "1. First item", _ = E.length;
          break;
        case "check":
          E = L ? L.split(`
`).map((k) => `- [ ] ${k}`).join(`
`) : "- [ ] Action item", _ = E.length;
          break;
        case "quote":
          E = L ? L.split(`
`).map((k) => `> ${k}`).join(`
`) : "> Quoted note", _ = E.length;
          break;
        case "table":
          E = `| Column | Value |
| --- | --- |
| Item | Detail |`, _ = E.length;
          break;
        case "codeblock":
          E = `\`\`\`
${L || "code"}
\`\`\``, _ = E.length - 4;
          break;
        default:
          return;
      }
      const p = F.slice(0, j) + E + F.slice(N);
      r.value = p, w.status.value === "connected" && w.applyLocalText(p), requestAnimationFrame(() => {
        if (!h.value) return;
        h.value.focus();
        const k = j + _;
        h.value.setSelectionRange(k, k);
      });
    }
    async function Se(x) {
      if (c.value || w.status.value === "revoked") return;
      const I = i.value.trim();
      if (!I) {
        u.value = "Document title is required.";
        return;
      }
      c.value = !0, u.value = "", a.value = "", f.value = null;
      const F = en(r.value);
      try {
        if (w.status.value === "connected" && x === void 0) {
          w.applyLocalText(F);
          const E = await w.settle(I);
          if (E) {
            o.value = E.version, r.value = E.content, i.value = E.title || I, a.value = `Saved v${E.version} — indexing changed sections…`, s("saved", {
              id: E.id,
              title: i.value,
              content: r.value,
              version: E.version,
              content_type: t.contentType
            });
            return;
          }
        }
        const j = x !== void 0 ? x : o.value, { data: N } = await ie.put(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}`, {
          title: I,
          content: F,
          expected_version: j
        });
        if (!N?.success || !N.document)
          throw new Error(N?.error || "Could not save document");
        const L = {
          id: N.document.id,
          title: N.document.title || I,
          content: N.document.content ?? F,
          version: Number(N.document.version ?? j + 1),
          content_type: N.document.content_type || t.contentType,
          updated_at: N.document.updated_at
        };
        o.value = L.version, r.value = L.content, i.value = L.title, a.value = `Saved v${L.version} — indexing changed sections…`, s("saved", L);
      } catch (j) {
        const N = j?.response?.status, L = j?.response?.data;
        if (N === 409) {
          f.value = {
            currentVersion: typeof L?.current_version == "number" ? L.current_version : void 0,
            message: L?.error || "This document was updated by another user or agent while you were editing."
          };
          return;
        }
        u.value = L?.error || j?.message || "Could not save document", N === 401 && ft.handleError("auth-expired", j);
      } finally {
        c.value = !1;
      }
    }
    async function Re() {
      c.value = !0, u.value = "";
      try {
        const { data: x } = await ie.get(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}`);
        if (!x?.success || !x.document) throw new Error(x?.error || "Could not load latest version");
        i.value = x.document.title || i.value, r.value = String(x.document.content || ""), o.value = Number(x.document.version || 0), f.value = null, a.value = `Loaded latest v${o.value}.`;
      } catch (x) {
        u.value = x?.response?.data?.error || x?.message || "Could not load latest version";
      } finally {
        c.value = !1;
      }
    }
    async function me() {
      try {
        const { data: x } = await ie.get(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}`), I = Number(x?.document?.version ?? f.value?.currentVersion ?? o.value);
        await Se(I);
      } catch (x) {
        u.value = x?.response?.data?.error || x?.message || "Could not resolve conflict";
      }
    }
    function se(x) {
      (x.metaKey || x.ctrlKey) && x.key.toLowerCase() === "s" && (x.preventDefault(), Se());
    }
    const de = [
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
    return si(() => {
      window.addEventListener("keydown", se), R();
    }), wt(() => {
      window.removeEventListener("keydown", se), v !== null && clearTimeout(v);
    }), (x, I) => (m(), b("section", ka, [
      y("div", ya, [
        yr(y("input", {
          "onUpdate:modelValue": I[0] || (I[0] = (F) => i.value = F),
          type: "text",
          class: "de-title",
          "aria-label": "Document title",
          placeholder: "Untitled document",
          maxlength: "240",
          disabled: q.value === "revoked"
        }, null, 8, wa), [
          [wr, i.value]
        ]),
        y("div", ba, [
          y("span", {
            class: _e(["de-pill", q.value])
          }, [
            I[6] || (I[6] = y("span", {
              class: "de-dot",
              "aria-hidden": "true"
            }, null, -1)),
            J(" " + D(q.value === "connected" ? "Live room" : q.value === "revoked" ? "Access revoked" : "Versioned"), 1)
          ], 2),
          oe.value ? (m(), b("span", _a, [
            B(g(te), {
              icon: "tabler:users",
              "aria-hidden": "true"
            }),
            J(" " + D(oe.value), 1)
          ])) : O("", !0),
          d.value ? (m(), b("span", Ca, D(d.value), 1)) : O("", !0),
          o.value > 0 ? (m(), b("span", Sa, "v" + D(o.value), 1)) : O("", !0),
          y("span", $a, D(U.value.toLocaleString()) + " words", 1)
        ])
      ]),
      f.value ? (m(), b("div", Ea, [
        y("div", Da, [
          B(g(te), {
            icon: "tabler:git-merge",
            "aria-hidden": "true"
          }),
          I[7] || (I[7] = y("strong", null, "Version conflict detected", -1))
        ]),
        y("p", xa, D(f.value.message), 1),
        y("div", Ia, [
          B(g(Ye), {
            variant: "ghost",
            small: "",
            onClick: Re
          }, {
            default: ce(() => [...I[8] || (I[8] = [
              J("Reload latest", -1)
            ])]),
            _: 1
          }),
          B(g(Ye), {
            variant: "primary",
            small: "",
            disabled: c.value,
            onClick: me
          }, {
            default: ce(() => [...I[9] || (I[9] = [
              J("Save mine as new version", -1)
            ])]),
            _: 1
          }, 8, ["disabled"])
        ])
      ])) : O("", !0),
      u.value ? (m(), b("div", Aa, [
        B(g(te), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        y("span", null, D(u.value), 1)
      ])) : O("", !0),
      a.value ? (m(), b("div", Ta, [
        B(g(te), {
          icon: "tabler:circle-check",
          "aria-hidden": "true"
        }),
        y("span", null, D(a.value), 1)
      ])) : O("", !0),
      y("div", La, [
        y("div", Oa, [
          (m(), b(ye, null, ze(de, (F) => B(g(Ke), {
            key: F.id,
            icon: F.icon,
            label: F.label,
            size: "sm",
            disabled: q.value === "revoked",
            onClick: (j) => be(F.id)
          }, null, 8, ["icon", "label", "disabled", "onClick"])), 64))
        ]),
        y("div", Ra, [
          y("button", {
            type: "button",
            class: _e(["de-mode-btn", { on: l.value === "write" }]),
            role: "tab",
            "aria-selected": l.value === "write",
            onClick: I[1] || (I[1] = (F) => l.value = "write")
          }, "Write", 10, Na),
          y("button", {
            type: "button",
            class: _e(["de-mode-btn", { on: l.value === "split" }]),
            role: "tab",
            "aria-selected": l.value === "split",
            onClick: I[2] || (I[2] = (F) => l.value = "split")
          }, "Split", 10, Ma),
          y("button", {
            type: "button",
            class: _e(["de-mode-btn", { on: l.value === "preview" }]),
            role: "tab",
            "aria-selected": l.value === "preview",
            onClick: I[3] || (I[3] = (F) => l.value = "preview")
          }, "Preview", 10, Ua)
        ])
      ]),
      y("div", {
        class: _e(["de-surface", l.value])
      }, [
        l.value !== "preview" ? (m(), b("textarea", {
          key: 0,
          ref_key: "textareaRef",
          ref: h,
          value: r.value,
          class: "de-input",
          "aria-label": "Document content",
          placeholder: "Write Markdown content…",
          spellcheck: "true",
          readonly: q.value === "revoked",
          onInput: ve
        }, null, 40, Va)) : O("", !0),
        l.value !== "write" ? (m(), b("div", Fa, [
          y("wc-resource-view", {
            class: "dr-rv",
            "content-type": "text/markdown",
            source: K.value
          }, null, 8, ja)
        ])) : O("", !0)
      ], 2),
      y("footer", Ba, [
        y("span", qa, [
          B(g(te), {
            icon: "tabler:sparkles",
            "aria-hidden": "true"
          }),
          I[10] || (I[10] = J(" Only modified sections are re-embedded on save. ", -1))
        ]),
        y("div", za, [
          B(g(Ye), {
            variant: "ghost",
            small: "",
            disabled: c.value,
            onClick: I[4] || (I[4] = (F) => s("cancel"))
          }, {
            default: ce(() => [...I[11] || (I[11] = [
              J("Cancel", -1)
            ])]),
            _: 1
          }, 8, ["disabled"]),
          B(g(Ye), {
            variant: "primary",
            small: "",
            icon: c.value ? void 0 : "tabler:device-floppy",
            loading: c.value,
            disabled: c.value || q.value === "revoked" || !i.value.trim(),
            onClick: I[5] || (I[5] = (F) => Se())
          }, {
            default: ce(() => [
              J(D(c.value ? "Saving…" : P.value ? "Save changes" : "Save"), 1)
            ]),
            _: 1
          }, 8, ["icon", "loading", "disabled"])
        ])
      ])
    ]));
  }
}), Ja = { class: "dv" }, Wa = {
  key: 0,
  class: "dr-skel"
}, Ha = {
  key: 1,
  class: "dr-state err"
}, Ka = {
  key: 2,
  class: "dr-state"
}, Xa = {
  key: 3,
  class: "dv-grid"
}, Ya = {
  class: "dv-list",
  "aria-label": "Version history"
}, Pa = ["onClick"], Qa = { class: "dv-item-main" }, Za = { class: "dv-item-top" }, eu = {
  key: 0,
  class: "dv-current"
}, tu = ["title"], nu = { class: "dv-item-sub" }, su = { class: "dv-item-meta" }, iu = { key: 0 }, ru = {
  key: 1,
  class: "mono"
}, ou = { class: "dv-pane" }, lu = {
  key: 0,
  class: "dr-skel"
}, cu = { class: "dv-pane-head" }, au = { class: "dv-pane-title" }, uu = {
  key: 0,
  class: "dv-pane-sub"
}, du = { class: "dv-pane-actions" }, hu = {
  class: "de-mode-switch",
  role: "tablist",
  "aria-label": "Version view"
}, fu = ["aria-selected"], gu = ["aria-selected"], pu = {
  key: 0,
  class: "dv-snapshot"
}, vu = ["content-type", "source"], mu = {
  key: 1,
  class: "dv-diff",
  "aria-label": "Diff against current version"
}, ku = {
  class: "dv-diff-sig",
  "aria-hidden": "true"
}, yu = { class: "dv-diff-text" }, wu = /* @__PURE__ */ bt({
  __name: "DocVersions",
  props: {
    kbId: {},
    nodeId: {},
    currentVersion: {},
    currentContent: {},
    canWrite: { type: Boolean }
  },
  emits: ["restored"],
  setup(n, { emit: e }) {
    const t = n, s = e, i = $(!1), r = $(!1), o = $(!1), l = $(""), c = $([]), u = $(null), a = $(null), d = $("snapshot"), f = z(
      () => u.value !== null && u.value !== t.currentVersion
    ), h = z(() => a.value ? xr(a.value.content, t.currentContent) : []), v = z(
      () => a.value ? en(a.value.content) : ""
    );
    async function w() {
      if (!(!t.kbId || !t.nodeId)) {
        i.value = !0, l.value = "";
        try {
          const { data: U } = await ie.get(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}/versions?limit=50`);
          if (!U?.success) throw new Error(U?.error || "Could not load version history");
          c.value = Array.isArray(U.versions) ? U.versions : [], c.value.length && u.value === null && await q(c.value[0].version);
        } catch (U) {
          l.value = U?.response?.data?.error || U?.message || "Could not load version history", U?.response?.status === 401 && ft.handleError("auth-expired", U);
        } finally {
          i.value = !1;
        }
      }
    }
    async function q(U) {
      u.value = U, r.value = !0, l.value = "";
      try {
        const { data: K } = await ie.get(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}/versions?version=${U}`);
        if (!K?.success || !K.version) throw new Error(K?.error || `Could not load v${U}`);
        a.value = K.version;
      } catch (K) {
        l.value = K?.response?.data?.error || K?.message || `Could not load v${U}`;
      } finally {
        r.value = !1;
      }
    }
    async function oe() {
      if (!(!t.canWrite || u.value === null || o.value)) {
        o.value = !0, l.value = "";
        try {
          const { data: U } = await ie.post(`/api/v1/kb10/${t.kbId}/documents/${t.nodeId}/restore`, {
            version: u.value,
            expected_version: t.currentVersion
          });
          if (!U?.success || !U.document) throw new Error(U?.error || "Could not restore version");
          s("restored", {
            id: U.document.id,
            title: U.document.title || "",
            content: U.document.content || "",
            version: Number(U.document.version || t.currentVersion + 1)
          }), await w();
        } catch (U) {
          l.value = U?.response?.data?.error || U?.message || "Could not restore version";
        } finally {
          o.value = !1;
        }
      }
    }
    function P(U) {
      return U === "agent" ? "tabler:robot" : U === "restore" ? "tabler:history" : "tabler:user";
    }
    return Te(() => [t.kbId, t.nodeId, t.currentVersion], () => {
      u.value = null, a.value = null, w();
    }, { immediate: !0 }), (U, K) => (m(), b("div", Ja, [
      i.value ? (m(), b("div", Wa, [
        (m(), b(ye, null, ze(4, (R) => y("div", {
          key: R,
          class: "dr-skel-line"
        })), 64))
      ])) : l.value ? (m(), b("div", Ha, [
        B(g(te), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        J(" " + D(l.value), 1)
      ])) : c.value.length ? (m(), b("div", Xa, [
        y("nav", Ya, [
          (m(!0), b(ye, null, ze(c.value, (R) => (m(), b("button", {
            key: R.version,
            type: "button",
            class: _e(["dv-item", { on: u.value === R.version }]),
            onClick: (ve) => q(R.version)
          }, [
            B(g(te), {
              icon: P(R.author_kind),
              class: "dv-item-ic",
              "aria-hidden": "true"
            }, null, 8, ["icon"]),
            y("span", Qa, [
              y("span", Za, [
                y("strong", null, "v" + D(R.version), 1),
                R.version === n.currentVersion ? (m(), b("span", eu, "Current")) : O("", !0),
                R.created_at ? (m(), b("span", {
                  key: 1,
                  class: "dv-time",
                  title: g(Xn)(R.created_at)
                }, D(g(os)(R.created_at)), 9, tu)) : O("", !0)
              ]),
              y("span", nu, D(R.title || "Untitled"), 1),
              y("span", su, [
                y("span", null, D(R.author_kind || "human"), 1),
                R.byte_size ? (m(), b("span", iu, D(R.byte_size.toLocaleString()) + " B", 1)) : O("", !0),
                R.content_hash ? (m(), b("span", ru, D(R.content_hash.slice(0, 7)), 1)) : O("", !0)
              ])
            ])
          ], 10, Pa))), 128))
        ]),
        y("div", ou, [
          r.value ? (m(), b("div", lu, [
            (m(), b(ye, null, ze(4, (R) => y("div", {
              key: R,
              class: "dr-skel-line"
            })), 64))
          ])) : a.value ? (m(), b(ye, { key: 1 }, [
            y("header", cu, [
              y("div", null, [
                y("h3", au, "v" + D(a.value.version) + " — " + D(a.value.title || "Untitled"), 1),
                a.value.created_at ? (m(), b("span", uu, D(g(Xn)(a.value.created_at)), 1)) : O("", !0)
              ]),
              y("div", du, [
                y("div", hu, [
                  y("button", {
                    type: "button",
                    class: _e(["de-mode-btn", { on: d.value === "snapshot" }]),
                    role: "tab",
                    "aria-selected": d.value === "snapshot",
                    onClick: K[0] || (K[0] = (R) => d.value = "snapshot")
                  }, "Snapshot", 10, fu),
                  y("button", {
                    type: "button",
                    class: _e(["de-mode-btn", { on: d.value === "diff" }]),
                    role: "tab",
                    "aria-selected": d.value === "diff",
                    onClick: K[1] || (K[1] = (R) => d.value = "diff")
                  }, "Diff vs current", 10, gu)
                ]),
                n.canWrite && f.value ? (m(), ne(g(Ye), {
                  key: 0,
                  variant: "primary",
                  small: "",
                  icon: o.value ? void 0 : "tabler:history",
                  loading: o.value,
                  disabled: o.value,
                  onClick: oe
                }, {
                  default: ce(() => [
                    J(D(o.value ? "Restoring…" : `Restore v${a.value.version}`), 1)
                  ]),
                  _: 1
                }, 8, ["icon", "loading", "disabled"])) : O("", !0)
              ])
            ]),
            d.value === "snapshot" ? (m(), b("div", pu, [
              y("wc-resource-view", {
                class: "dr-rv",
                "content-type": a.value.content_type || "text/markdown",
                source: v.value
              }, null, 8, vu)
            ])) : (m(), b("div", mu, [
              (m(!0), b(ye, null, ze(h.value, (R, ve) => (m(), b("div", {
                key: ve,
                class: _e(["dv-diff-line", R.kind])
              }, [
                y("span", ku, D(R.kind === "add" ? "+" : R.kind === "del" ? "−" : " "), 1),
                y("span", yu, D(R.text || " "), 1)
              ], 2))), 128))
            ]))
          ], 64)) : O("", !0)
        ])
      ])) : (m(), b("div", Ka, [
        B(g(te), {
          icon: "tabler:history",
          "aria-hidden": "true"
        }),
        K[2] || (K[2] = J(" No saved versions yet. Edit and save this document to start version history. ", -1))
      ]))
    ]));
  }
}), bu = { class: "dr" }, _u = { class: "dr-head" }, Cu = { class: "dr-badge" }, Su = { class: "dr-head-body" }, $u = { class: "dr-head-top" }, Eu = { class: "dr-title" }, Du = { class: "dr-head-actions" }, xu = ["title"], Iu = { class: "dr-facts" }, Au = {
  key: 0,
  class: "dr-fact"
}, Tu = {
  key: 1,
  class: "dr-fact"
}, Lu = ["title"], Ou = ["href"], Ru = {
  key: 0,
  class: "dr-state err",
  role: "status"
}, Nu = { key: 0 }, Mu = {
  key: 1,
  class: "dr-skel"
}, Uu = {
  key: 2,
  class: "dr-state err"
}, Vu = {
  key: 1,
  class: "dr-doc"
}, Fu = { class: "dr-doc-main" }, ju = ["content-type", "source", "filename"], Bu = {
  key: 0,
  class: "dr-clamp-fade",
  "aria-hidden": "true"
}, qu = ["aria-expanded"], zu = {
  key: 3,
  class: "dr-state"
}, Gu = {
  key: 3,
  class: "dr-chunks"
}, Ju = {
  key: 0,
  class: "dr-state"
}, Wu = ["aria-expanded", "onClick"], Hu = { class: "dr-chunk-n" }, Ku = { class: "dr-chunk-label" }, Xu = {
  key: 0,
  class: "dr-chunk-cx"
}, Yu = 720, Pu = /* @__PURE__ */ bt({
  __name: "DocReader",
  props: {
    kbId: {},
    node: {},
    canWrite: { type: Boolean }
  },
  emits: ["updated"],
  setup(n, { emit: e }) {
    const t = n, s = e, i = $(!1), r = $(""), o = $(""), l = $(""), c = $(""), u = $(0), a = $([]), d = $(0), f = $(""), h = $("read"), v = $(!1), w = $(!1), q = $({});
    function oe(G) {
      return String((G.metadata || {}).contextual_prefix || "");
    }
    const P = z(() => t.node.metadata || {}), U = z(() => P.value.status === "failed"), K = z(() => typeof P.value.error == "string" ? P.value.error.trim() : ""), R = z(() => P.value.source_url), ve = z(() => l.value || t.node.content_type || "text/markdown"), be = z(() => String(P.value.original_mime_type || P.value.source_mime || "")), Se = z(() => Ir(P.value) ? Ar(be.value || t.node.content_type || "") : !1), Re = z(() => `/api/v1/kb10/${t.kbId}/nodes/${t.node.id}/source`), me = z(() => String(P.value.filename || P.value.original_filename || "")), se = z(() => o.value ? o.value : a.value.map((G) => G.content).filter(Boolean).join(`

`)), de = z(() => c.value || Xe(t.node)), x = z(() => en(se.value)), I = z(() => {
      const G = se.value.trim();
      return G ? G.split(/\s+/).length : 0;
    });
    function F() {
      Se.value && (w.value = !w.value);
    }
    const j = $(null), N = $(!1), L = $(!1);
    function E() {
      const G = j.value;
      if (!G) {
        L.value = !1;
        return;
      }
      L.value = G.scrollHeight - Yu > 24;
    }
    let _ = null;
    function p() {
      _?.disconnect();
      const G = j.value;
      G && (_ = new ResizeObserver(() => E()), _.observe(G), Kn(E));
    }
    const k = z(() => L.value && !N.value);
    let C = 0;
    async function S() {
      if (!t.kbId || !t.node?.id) return;
      const G = ++C;
      i.value = !0, r.value = "", o.value = "", l.value = "", c.value = Xe(t.node), u.value = Number((t.node.metadata || {}).version || 0), v.value = !1, a.value = [], d.value = 0, f.value = "", h.value = "read", q.value = {}, N.value = !1, L.value = !1;
      try {
        const [{ data: X }, { data: Q }, { data: Be }] = await Promise.all([
          ie.get(`/api/v1/kb10/${t.kbId}/browse?node_id=${t.node.id}`),
          ie.get(`/api/v1/kb10/${t.kbId}/browse?parent_id=${t.node.id}&node_type=chunk&include_content=true&limit=200`),
          ie.get(`/api/v1/kb10/${t.kbId}/browse?parent_id=${t.node.id}&node_type=summary&include_content=true&limit=1`)
        ]);
        if (G !== C) return;
        if (X?.success && X.node) {
          o.value = String(X.node.content || ""), l.value = String(X.node.content_type || "");
          const M = X.node.metadata || {};
          (M.title || M.label) && (c.value = String(M.title || M.label)), typeof M.version == "number" && (u.value = M.version);
        }
        if (Q?.success) {
          if (!Number.isInteger(Q.total) || Q.total < 0) throw new Error("Invalid chunk total");
          d.value = Q.total;
          const M = Q.nodes;
          if (a.value = M.filter((A) => A.node_type === "chunk").sort((A, T) => Number((A.metadata || {}).index ?? (A.metadata || {}).chunk_index ?? 0) - Number((T.metadata || {}).index ?? (T.metadata || {}).chunk_index ?? 0)), !Be?.success) throw new Error(Be?.error || "could not load summary");
          f.value = Be.nodes[0]?.content || "", o.value || (o.value = f.value || t.node.content || "");
        }
        !X?.success && !Q?.success && (r.value = X?.error || Q?.error || "could not load document");
      } catch (X) {
        if (G !== C) return;
        r.value = X?.response?.data?.error || X?.message || "could not load document", ft.handleError(X?.response?.status === 401 ? "auth-expired" : "other", X);
      } finally {
        G === C && (i.value = !1);
      }
    }
    const V = z(() => [
      { id: "read", label: "Read", icon: "tabler:book-2" },
      { id: "chunks", label: "Chunks", icon: "tabler:layout-grid", count: d.value || void 0 },
      { id: "history", label: "History", icon: "tabler:history", count: u.value > 0 ? u.value : void 0 }
    ]);
    function le() {
      t.canWrite && (v.value = !0, h.value = "read");
    }
    function ee(G) {
      o.value = G.content, c.value = G.title, u.value = G.version, G.content_type && (l.value = G.content_type), v.value = !1, s("updated");
    }
    function Et(G) {
      o.value = G.content, G.title && (c.value = G.title), u.value = G.version, h.value = "read", s("updated");
    }
    function He(G) {
      q.value = { ...q.value, [G.id]: !q.value[G.id] };
    }
    return Te([se, h, i], () => {
      h.value === "read" && !i.value && Kn(p);
    }), Te(Se, (G) => {
      G || (w.value = !1);
    }), Te(() => t.node?.id, () => S(), { immediate: !0 }), wt(() => {
      _?.disconnect();
    }), (G, X) => (m(), b("div", bu, [
      y("header", _u, [
        y("span", Cu, [
          B(g(te), {
            icon: g(ri)(n.node),
            "aria-hidden": "true"
          }, null, 8, ["icon"])
        ]),
        y("div", Su, [
          y("div", $u, [
            y("h2", Eu, D(de.value), 1),
            y("div", Du, [
              u.value > 0 ? (m(), b("span", {
                key: 0,
                class: "dr-chip",
                title: `Version ${u.value}`
              }, "v" + D(u.value), 9, xu)) : O("", !0),
              n.canWrite && !v.value && !i.value ? (m(), ne(g(Ye), {
                key: 1,
                variant: "primary",
                small: "",
                icon: "tabler:pencil",
                class: "dr-edit-btn",
                onClick: le
              }, {
                default: ce(() => [...X[4] || (X[4] = [
                  J(" Edit ", -1)
                ])]),
                _: 1
              })) : O("", !0),
              Se.value ? (m(), ne(g(Tr), {
                key: 2,
                class: _e(["dr-orig-btn", { on: w.value }]),
                label: w.value ? "Hide original" : "View original",
                onOpen: F
              }, null, 8, ["class", "label"])) : O("", !0)
            ])
          ]),
          y("div", Iu, [
            d.value ? (m(), b("span", Au, [
              B(g(te), { icon: "tabler:layout-grid" }),
              J(D(d.value.toLocaleString()) + " chunks", 1)
            ])) : O("", !0),
            I.value ? (m(), b("span", Tu, [
              B(g(te), { icon: "tabler:align-left" }),
              J(D(I.value.toLocaleString()) + " words", 1)
            ])) : O("", !0),
            n.node.created_at ? (m(), b("span", {
              key: 2,
              class: "dr-fact",
              title: g(Xn)(n.node.created_at)
            }, [
              B(g(te), { icon: "tabler:clock" }),
              J(D(g(os)(n.node.created_at)), 1)
            ], 8, Lu)) : O("", !0),
            R.value ? (m(), b("a", {
              key: 3,
              class: "dr-fact link",
              href: R.value,
              target: "_blank",
              rel: "noopener"
            }, [
              B(g(te), { icon: "tabler:external-link" }),
              X[5] || (X[5] = J("Source", -1))
            ], 8, Ou)) : O("", !0)
          ])
        ])
      ]),
      U.value ? (m(), b("div", Ru, [
        B(g(te), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        y("span", null, [
          X[6] || (X[6] = J("Indexing failed", -1)),
          K.value ? (m(), b("span", Nu, ": " + D(K.value), 1)) : O("", !0)
        ])
      ])) : O("", !0),
      B(g(ii), {
        tabs: V.value,
        active: h.value,
        onSelect: X[0] || (X[0] = (Q) => h.value = Q)
      }, null, 8, ["tabs", "active"]),
      i.value ? (m(), b("div", Mu, [
        (m(), b(ye, null, ze(6, (Q) => y("div", {
          key: Q,
          class: "dr-skel-line"
        })), 64))
      ])) : r.value ? (m(), b("div", Uu, [
        B(g(te), {
          icon: "tabler:alert-circle",
          "aria-hidden": "true"
        }),
        J(" " + D(r.value), 1)
      ])) : (m(), b(ye, { key: 3 }, [
        v.value && n.canWrite ? (m(), ne(Ga, {
          key: 0,
          "kb-id": n.kbId,
          "node-id": n.node.id,
          "initial-title": de.value,
          "initial-content": se.value,
          "initial-version": u.value,
          "content-type": ve.value,
          onSaved: ee,
          onCancel: X[1] || (X[1] = (Q) => v.value = !1)
        }, null, 8, ["kb-id", "node-id", "initial-title", "initial-content", "initial-version", "content-type"])) : h.value === "read" ? (m(), b("div", Vu, [
          y("div", Fu, [
            f.value ? (m(), ne(g(Lr), {
              key: 0,
              text: f.value
            }, null, 8, ["text"])) : O("", !0),
            se.value ? (m(), b("div", {
              key: 1,
              class: _e(["dr-clamp", { clamped: k.value }])
            }, [
              y("div", {
                ref_key: "bodyRef",
                ref: j,
                class: "dr-clamp-inner"
              }, [
                y("wc-resource-view", {
                  class: "dr-rv",
                  "content-type": ve.value,
                  source: x.value,
                  filename: me.value
                }, null, 8, ju)
              ], 512),
              k.value ? (m(), b("div", Bu)) : O("", !0)
            ], 2)) : O("", !0),
            L.value ? (m(), b("button", {
              key: 2,
              type: "button",
              class: "dr-more",
              "aria-expanded": N.value,
              onClick: X[2] || (X[2] = (Q) => N.value = !N.value)
            }, [
              B(g(te), {
                icon: N.value ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              J(" " + D(N.value ? "Show less" : "Show more"), 1)
            ], 8, qu)) : O("", !0),
            !se.value && !U.value ? (m(), b("div", zu, [
              B(g(te), {
                icon: "tabler:file-off",
                "aria-hidden": "true"
              }),
              X[7] || (X[7] = J(" No readable content was indexed for this document.", -1))
            ])) : O("", !0)
          ])
        ])) : h.value === "history" ? (m(), ne(wu, {
          key: 2,
          "kb-id": n.kbId,
          "node-id": n.node.id,
          "current-version": u.value,
          "current-content": se.value,
          "can-write": !!n.canWrite,
          onRestored: Et
        }, null, 8, ["kb-id", "node-id", "current-version", "current-content", "can-write"])) : (m(), b("div", Gu, [
          a.value.length ? O("", !0) : (m(), b("div", Ju, [
            B(g(te), {
              icon: "tabler:layout-grid",
              "aria-hidden": "true"
            }),
            X[8] || (X[8] = J(" This document has no chunks.", -1))
          ])),
          (m(!0), b(ye, null, ze(a.value, (Q, Be) => (m(), b("div", {
            key: Q.id,
            class: _e(["dr-chunk", { open: q.value[Q.id] }])
          }, [
            y("button", {
              type: "button",
              class: "dr-chunk-h",
              "aria-expanded": !!q.value[Q.id],
              onClick: (M) => He(Q)
            }, [
              y("span", Hu, D(Be + 1), 1),
              y("span", Ku, "Chunk " + D(Be + 1), 1),
              B(g(te), {
                class: "dr-chunk-chev",
                icon: q.value[Q.id] ? "tabler:chevron-up" : "tabler:chevron-down",
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ], 8, Wu),
            oe(Q) ? (m(), b("p", Xu, [
              B(g(te), {
                icon: "tabler:sparkles",
                "aria-hidden": "true"
              }),
              y("span", null, D(oe(Q)), 1)
            ])) : O("", !0),
            y("p", {
              class: _e(["dr-chunk-body", { clamp: !q.value[Q.id] }])
            }, D(Q.content), 3)
          ], 2))), 128))
        ]))
      ], 64)),
      B(g(Or), {
        contained: "",
        open: w.value && Se.value,
        title: me.value || "Original",
        "content-type": be.value || n.node.content_type || "",
        "source-url": Re.value,
        filename: me.value,
        onClose: X[3] || (X[3] = (Q) => w.value = !1)
      }, null, 8, ["open", "title", "content-type", "source-url", "filename"])
    ]));
  }
}), Qu = { class: "kb-page kd" }, Zu = { class: "kd-filter" }, ed = ["aria-label"], td = {
  key: 0,
  class: "kd-list-skel"
}, nd = ["disabled", "onClick"], sd = { class: "kd-row-ic" }, id = { class: "kd-row-main" }, rd = { class: "kd-row-title" }, od = ["title"], ld = { class: "kd-row-sub" }, cd = {
  key: 1,
  class: "kd-row-sub kd-row-coverage"
}, ad = {
  key: 2,
  class: "kd-row-sub kd-row-coverage"
}, ud = {
  key: 1,
  class: "kd-list-empty"
}, dd = {
  key: 0,
  class: "kd-pager"
}, hd = { class: "kd-pager-label" }, fd = { class: "kx-main-scroll kd-reader" }, gd = /* @__PURE__ */ bt({
  __name: "KbDocument",
  setup(n) {
    const e = _r(), t = Cr(), s = z(() => e.value.config?.kb_id || ""), i = z(() => e.value.config?.route || "");
    let r = "", o = !1;
    const l = $("documents"), c = [
      { id: "documents", label: "Documents" },
      { id: "failures", label: "Indexing failures" }
    ], u = z(() => l.value === "documents" ? "Documents" : "Indexing failures"), {
      loading: a,
      notice: d,
      indexingNotice: f,
      indexingRetrying: h,
      documents: v,
      deleting: w,
      scheduleRefresh: q,
      remove: oe,
      findDoc: P,
      page: U,
      pageSize: K,
      total: R,
      hasPrev: ve,
      hasNext: be,
      next: Se,
      prev: Re
    } = zr(() => s.value, { includeIndexing: !0, scope: () => l.value }), { canWrite: me, error: se } = Jr(() => s.value), de = $(""), x = z(() => {
      const M = de.value.trim().toLowerCase();
      return M ? v.value.filter((A) => Xe(A).toLowerCase().includes(M)) : v.value;
    }), I = z(() => R.value === 0 ? 0 : U.value * K.value + 1), F = z(() => Math.min((U.value + 1) * K.value, R.value)), j = $(""), N = $(null), L = z(() => w.value[j.value] ? null : P(j.value) || (N.value?.id === j.value ? N.value : null));
    let E = 0;
    const _ = $(!1), p = $(!1), k = $(null), C = z(() => !!k.value && !!w.value[k.value.id]), S = $(""), V = $({});
    async function le(M) {
      const A = s.value, T = M.retry_source_event_id;
      if (!(!A || !T || V.value[T])) {
        V.value[T] = !0, S.value = "";
        try {
          const { data: he } = await ie.post(`/api/v1/knowledge/${encodeURIComponent(A)}/retry-source`, {
            node_id: M.id,
            failed_event_id: T
          });
          if (A !== s.value) return;
          if (!he?.success) throw new Error(he?.error || "Could not retry indexing");
          S.value = "Indexing retry requested.", q();
        } catch (he) {
          if (A !== s.value) return;
          S.value = he?.response?.data?.error || he?.message || "Could not retry indexing";
        } finally {
          A === s.value && delete V.value[T];
        }
      }
    }
    function ee(M) {
      if (w.value[M.id]) return;
      const A = j.value !== M.id;
      j.value = M.id, A && !o && (r = M.id, t("navigate", M.id));
    }
    function Et(M) {
      const A = P(M);
      A && (ee(A), p.value = !1);
    }
    function He(M) {
      return Br(M);
    }
    function G(M) {
      M !== l.value && (E++, p.value = !1, S.value = "", j.value = "", N.value = null, de.value = "", l.value = M === "failures" ? "failures" : "documents");
    }
    function X(M) {
      k.value = M;
    }
    async function Q() {
      const M = k.value;
      if (!M) return;
      await oe(M) && (j.value === M.id && (j.value = ""), N.value?.id === M.id && (N.value = null), r === M.id && (E++, r = "", t("navigate", "")), k.value = null);
    }
    function Be(M) {
      M.key === "Escape" && p.value && (p.value = !1);
    }
    return si(() => {
      window.addEventListener("keydown", Be), br("wc-resource-view", { timeoutMs: 1e4 }).catch(() => {
      });
    }), wt(() => {
      E++, window.removeEventListener("keydown", Be);
    }), Te(v, (M) => {
      if (N.value && P(N.value.id) && (N.value = null), L.value) return;
      const A = M.filter((et) => !w.value[et.id]), he = A.find((et) => et.id === r) || A[0];
      if (he) {
        o = !0;
        try {
          ee(he);
        } finally {
          o = !1;
        }
      } else P(j.value) || (j.value = "");
    }), Te(s, () => {
      j.value = "", S.value = "", V.value = {};
    }), Te([s, i], async ([M, A]) => {
      r = A;
      const T = ++E;
      if (N.value?.id !== A && (N.value = null), !M || !A || A === j.value) return;
      let he = P(A);
      if (!he)
        try {
          const { data: et } = await ie.get(`/api/v1/kb10/${M}/browse?node_id=${encodeURIComponent(A)}`);
          if (T !== E || et?.node?.node_type !== "document" || et.node.parent_id) return;
          he = et.node;
        } catch {
          return;
        }
      G(he.metadata?.status === "failed" ? "failures" : "documents"), N.value = P(he.id) ? null : he, o = !0;
      try {
        ee(he);
      } finally {
        o = !1;
      }
    }, { immediate: !0 }), (M, A) => (m(), b("div", Qu, [
      g(se) ? (m(), ne(g(Dt), {
        key: 0,
        class: "kd-notice"
      }, {
        default: ce(() => [
          J(D(g(se)), 1)
        ]),
        _: 1
      })) : O("", !0),
      g(d) ? (m(), ne(g(Dt), {
        key: 1,
        class: "kd-notice"
      }, {
        default: ce(() => [
          J(D(g(d)), 1)
        ]),
        _: 1
      })) : O("", !0),
      g(f) ? (m(), ne(g(Dt), {
        key: 2,
        class: "kd-notice",
        role: "status"
      }, {
        default: ce(() => [
          J(D(g(f)), 1)
        ]),
        _: 1
      })) : O("", !0),
      g(f) && g(h) ? (m(), ne(g(Dt), {
        key: 3,
        class: "kd-notice",
        role: "status"
      }, {
        default: ce(() => [...A[9] || (A[9] = [
          J("Work is delayed and will retry automatically.", -1)
        ])]),
        _: 1
      })) : O("", !0),
      S.value ? (m(), ne(g(Dt), {
        key: 4,
        class: "kd-notice",
        role: "status"
      }, {
        default: ce(() => [
          J(D(S.value), 1)
        ]),
        _: 1
      })) : O("", !0),
      B(g(Rr), null, {
        rail: ce(() => [
          B(g(Yr), {
            title: u.value,
            count: g(R)
          }, {
            actions: ce(() => [
              l.value === "documents" ? (m(), ne(g(Ke), {
                key: 0,
                icon: "tabler:search",
                label: "Search",
                active: p.value,
                onClick: A[0] || (A[0] = (T) => p.value = !p.value)
              }, null, 8, ["active"])) : O("", !0),
              g(me) ? (m(), ne(g(Ke), {
                key: 1,
                icon: "tabler:plus",
                label: "Add document",
                active: _.value,
                onClick: A[1] || (A[1] = (T) => _.value = !0)
              }, null, 8, ["active"])) : O("", !0)
            ]),
            _: 1
          }, 8, ["title", "count"]),
          B(g(ii), {
            tabs: c,
            active: l.value,
            onSelect: G
          }, null, 8, ["active"]),
          y("div", Zu, [
            B(g(Ur), {
              modelValue: de.value,
              "onUpdate:modelValue": A[2] || (A[2] = (T) => de.value = T),
              placeholder: l.value === "failures" ? "Filter indexing failures…" : "Filter documents…"
            }, null, 8, ["modelValue", "placeholder"])
          ]),
          y("nav", {
            class: "kd-list",
            "aria-label": u.value
          }, [
            g(a) && !g(v).length ? (m(), b("div", td, [
              (m(), b(ye, null, ze(6, (T) => y("div", {
                key: T,
                class: "kd-skel-row"
              })), 64))
            ])) : O("", !0),
            (m(!0), b(ye, null, ze(x.value, (T) => (m(), b("div", {
              key: T.id,
              class: _e(["kd-row", { on: j.value === T.id }])
            }, [
              y("button", {
                class: "kd-row-select",
                type: "button",
                disabled: !!g(w)[T.id],
                onClick: (he) => ee(T)
              }, [
                y("span", sd, [
                  B(g(te), {
                    icon: g(ri)(T),
                    "aria-hidden": "true"
                  }, null, 8, ["icon"])
                ]),
                y("span", id, [
                  y("span", rd, D(g(Xe)(T)), 1),
                  typeof T.metadata?.relative_path == "string" && T.metadata.relative_path ? (m(), b("span", {
                    key: 0,
                    class: "kd-row-sub",
                    title: T.metadata.relative_path
                  }, D(T.metadata.relative_path), 9, od)) : O("", !0),
                  y("span", ld, [
                    J(D(g(jr)(T)), 1),
                    T.created_at ? (m(), b(ye, { key: 0 }, [
                      J(" · " + D(g(os)(T.created_at)), 1)
                    ], 64)) : O("", !0)
                  ]),
                  He(T) ? (m(), b("span", cd, D(He(T).prefixed) + "/" + D(He(T).total) + " contextual ", 1)) : (m(), b("span", ad, "Context unknown"))
                ])
              ], 8, nd),
              T.retry_source_event_id ? (m(), ne(g(Ke), {
                key: 0,
                icon: "tabler:refresh",
                label: `Retry indexing ${g(Xe)(T)}`,
                size: "sm",
                spin: !!V.value[T.retry_source_event_id],
                disabled: !!V.value[T.retry_source_event_id] || !!g(w)[T.id],
                onClick: (he) => le(T)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : O("", !0),
              g(me) ? (m(), ne(g(Ke), {
                key: 1,
                class: "kd-row-del",
                icon: "tabler:trash",
                label: `Delete ${g(Xe)(T)}`,
                variant: "danger",
                size: "sm",
                spin: !!g(w)[T.id],
                disabled: !!g(w)[T.id],
                onClick: (he) => X(T)
              }, null, 8, ["label", "spin", "disabled", "onClick"])) : O("", !0)
            ], 2))), 128)),
            !g(a) && !g(d) && !x.value.length ? (m(), b("div", ud, [
              l.value === "failures" ? (m(), b(ye, { key: 0 }, [
                J(D(g(v).length ? "No indexing failures match." : "No indexing failures."), 1)
              ], 64)) : g(v).length ? (m(), b(ye, { key: 1 }, [
                J("No documents match.")
              ], 64)) : g(f) ? (m(), b(ye, { key: 2 }, [
                J("Documents appear here after indexing.")
              ], 64)) : (m(), b(ye, { key: 3 }, [
                J("No documents yet.")
              ], 64))
            ])) : O("", !0)
          ], 8, ed),
          g(R) > g(K) ? (m(), b("div", dd, [
            B(g(Ke), {
              icon: "tabler:chevron-left",
              label: "Previous page",
              size: "sm",
              disabled: !g(ve),
              onClick: g(Re)
            }, null, 8, ["disabled", "onClick"]),
            y("span", hd, D(I.value) + "–" + D(F.value) + " of " + D(g(R)), 1),
            B(g(Ke), {
              icon: "tabler:chevron-right",
              label: "Next page",
              size: "sm",
              disabled: !g(be),
              onClick: g(Se)
            }, null, 8, ["disabled", "onClick"])
          ])) : O("", !0)
        ]),
        default: ce(() => [
          y("div", fd, [
            p.value ? (m(), ne(g(Nr), {
              key: 0,
              "kb-id": s.value,
              layout: "panel",
              ask: "",
              onOpen: A[3] || (A[3] = (T) => T.parent_id && Et(T.parent_id)),
              onClose: A[4] || (A[4] = (T) => p.value = !1)
            }, null, 8, ["kb-id"])) : L.value ? (m(), ne(Pu, {
              key: 1,
              "kb-id": s.value,
              node: L.value,
              "can-write": g(me),
              onUpdated: A[5] || (A[5] = (T) => g(q)())
            }, null, 8, ["kb-id", "node", "can-write"])) : (m(), ne(Mr, {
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
      g(me) ? (m(), ne(g(Vr), {
        key: 5,
        open: _.value,
        title: "Add to library",
        icon: "tabler:plus",
        onClose: A[7] || (A[7] = (T) => _.value = !1)
      }, {
        default: ce(() => [
          B(Fr, {
            "kb-id": s.value,
            noun: "document",
            onChanged: A[6] || (A[6] = (T) => {
              T && (_.value = !1), g(q)();
            })
          }, null, 8, ["kb-id"])
        ]),
        _: 1
      }, 8, ["open"])) : O("", !0),
      g(me) ? (m(), ne(g(ro), {
        key: 6,
        open: !!k.value,
        danger: "",
        icon: "tabler:trash",
        title: "Delete document",
        subtitle: k.value ? g(Xe)(k.value) : "",
        "confirm-label": "Delete",
        busy: C.value,
        onCancel: A[8] || (A[8] = (T) => k.value = null),
        onConfirm: Q
      }, {
        default: ce(() => [
          A[10] || (A[10] = J(" Remove ", -1)),
          y("strong", null, D(k.value ? g(Xe)(k.value) : ""), 1),
          A[11] || (A[11] = J(" from this library? It and its indexed chunks are deleted; the change applies once indexing catches up. ", -1))
        ]),
        _: 1
      }, 8, ["open", "subtitle", "busy"])) : O("", !0)
    ]));
  }
}), bd = {
  rootComponent: gd
};
export {
  bd as mountConfig
};
