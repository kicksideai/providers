import Mt from "primevue/config";
import Pt from "primevue/contextmenu";
import qt from "primevue/menu";
import Dt from "primevue/portal";
import { renderSlot as I, createCommentVNode as V, h as Ut, Teleport as zt, defineComponent as B, openBlock as l, createElementBlock as g, createElementVNode as h, normalizeClass as W, createVNode as b, unref as r, toDisplayString as _, createTextVNode as M, createBlock as x, createSlots as It, withCtx as T, ref as S, watch as F, onBeforeUnmount as bt, Transition as Kt, withModifiers as ne, nextTick as se, computed as D, onUnmounted as ke, shallowRef as be, Fragment as K, renderList as ee, withKeys as fe, onMounted as de, normalizeStyle as Wt, getCurrentInstance as jt, withDirectives as Ht, useModel as yt, mergeModels as gt, defineAsyncComponent as ve } from "vue";
import { u as Ft, a as Gt, b as Yt } from "./wc-runtime-eiYJy6c2.js";
import { Icon as P } from "@iconify/vue";
import Ue from "primevue/button";
import { api as ae, on as Xe, loadByTagName as Jt } from "@wippy-fe/proxy";
import H from "primevue/select";
import Xt from "primevue/tag";
import ye from "primevue/textarea";
const Qt = "data-wippy-overlay-layer";
function wt() {
  return typeof window < "u" && typeof window.document < "u";
}
function kt() {
  return wt() && typeof HTMLElement < "u" && "popover" in HTMLElement.prototype;
}
function Zt() {
  return kt() && typeof CSS < "u" && typeof CSS.supports == "function" && CSS.supports("anchor-name: --a") && CSS.supports("position-area", "bottom span-right") && CSS.supports("position-try-fallbacks", "flip-block") && CSS.supports("min-width", "min(anchor-size(width), 100vw)") && CSS.supports("max-width", "stretch");
}
const en = /\bp-(?:select|multiselect|treeselect|cascadeselect)-overlay\b/;
let tn = 0;
const ge = /* @__PURE__ */ new WeakMap();
function Qe(e, t) {
  const n = e.style;
  n.setProperty("position", "fixed", "important"), n.setProperty("inset", "auto", "important"), n.setProperty("margin", "0", "important"), n.setProperty("position-anchor", t), n.setProperty("position-area", "bottom span-right"), n.setProperty("position-try-fallbacks", "flip-block, flip-inline, flip-block flip-inline"), n.setProperty("min-width", "min(anchor-size(width), 100vw)", "important"), n.setProperty("max-width", "stretch", "important");
}
function nn(e, t) {
  if (!en.test(e.className))
    return;
  const n = e.style.cssText;
  Qe(e, t), e.getAttribute("popover") !== "manual" && e.setAttribute("popover", "manual");
  try {
    e.matches(":popover-open") || e.showPopover();
  } catch {
  }
  if (!e.matches(":popover-open")) {
    e.removeAttribute("popover"), e.style.cssText = n;
    return;
  }
  if (!ge.has(e)) {
    const o = new MutationObserver(() => {
      const s = e.style;
      (s.top !== "auto" || s.left !== "auto" || s.margin !== "0px" || s.getPropertyPriority("top") !== "important" || s.getPropertyPriority("left") !== "important" || s.getPropertyPriority("margin") !== "important" || s.getPropertyPriority("min-width") !== "important" || s.maxWidth !== "stretch" || s.getPropertyPriority("max-width") !== "important") && Qe(e, t);
    });
    o.observe(e, { attributes: !0, attributeFilter: ["style"] }), ge.set(e, o);
  }
}
function ze(e) {
  const t = ge.get(e);
  t && (t.disconnect(), ge.delete(e));
}
function sn(e) {
  const t = e && typeof e.getRootNode == "function" ? e.getRootNode() : null;
  return t instanceof ShadowRoot ? t : null;
}
function Le(e) {
  e.style.top = "0px", e.style.left = "0px";
  const t = e.getBoundingClientRect();
  e.style.top = `${-window.scrollY - t.top}px`, e.style.left = `${-window.scrollX - t.left}px`;
}
const we = /* @__PURE__ */ new Set(), Ie = /* @__PURE__ */ new WeakMap();
let Ze = !1, Ne = !1;
const et = ["w-theme-dark", "w-theme-light"], me = "data-wippy-theme-root", Re = /* @__PURE__ */ new WeakMap();
function on(e) {
  const t = [];
  let n = e ? e.parentNode : null;
  for (; n && n.nodeType === 1; )
    t.push(n), n = n.parentNode;
  return t;
}
function an(e, t, n) {
  const o = [...on(t), n.host], s = () => {
    let f;
    for (const a of o) {
      if (et.some((c) => a.classList.contains(c))) {
        f = a;
        break;
      }
      if (a.hasAttribute(me))
        break;
    }
    for (const a of et)
      e.classList.toggle(a, !!(f && f.classList.contains(a)));
    f ? e.setAttribute(me, "") : e.removeAttribute(me);
  };
  s();
  const u = new MutationObserver(s);
  for (const f of o)
    u.observe(f, { attributes: !0, attributeFilter: ["class", me] });
  Re.set(e, u);
}
function $t(e) {
  Re.get(e)?.disconnect(), Re.delete(e);
}
function ln() {
  Ne = !1;
  for (const e of we) {
    if (!e.isConnected) {
      for (const t of Array.from(e.children))
        t instanceof HTMLElement && ze(t);
      we.delete(e), Ie.get(e)?.disconnect(), $t(e);
      continue;
    }
    e.childElementCount > 0 && Le(e);
  }
}
function tt() {
  Ne || (Ne = !0, requestAnimationFrame(ln));
}
function rn(e) {
  const t = document.createElement("div");
  t.setAttribute(Qt, "");
  const n = kt();
  if (t.style.cssText = n ? "position:fixed;width:0 !important;height:0 !important;margin:0 !important;border:0 !important;padding:0 !important;background:transparent !important;color:inherit !important;overflow:visible !important;" : "position:fixed;top:0;left:0;width:0;height:0;", n && t.setAttribute("popover", "manual"), e.appendChild(t), n) {
    try {
      t.showPopover();
    } catch {
    }
    t.matches(":popover-open") || (t.removeAttribute("popover"), t.style.cssText = "position:fixed;top:0;left:0;width:0;height:0;");
  }
  Le(t);
  const o = new MutationObserver((s) => {
    const u = t.__wippyAnchorName;
    for (const f of s) {
      if (u)
        for (const a of Array.from(f.addedNodes))
          a instanceof HTMLElement && nn(a, u);
      for (const a of Array.from(f.removedNodes))
        a instanceof HTMLElement && ze(a);
    }
    t.isConnected && t.childElementCount > 0 && Le(t);
  });
  return o.observe(t, { childList: !0 }), Ie.set(t, o), we.add(t), Ze || (Ze = !0, window.addEventListener("scroll", tt, { capture: !0, passive: !0 }), window.addEventListener("resize", tt, { passive: !0 })), t;
}
function nt(e) {
  if (!(!e.hostRoot || e.layer) && (e.layer = rn(e.hostRoot), an(e.layer, e.$el, e.hostRoot), Zt())) {
    const t = e.$el ? e.$el.parentElement : null;
    t && (e.anchorName = `--wippy-a-${++tn}`, e.anchorTrigger = t, t.style.setProperty("anchor-name", e.anchorName), e.layer.__wippyAnchorName = e.anchorName);
  }
}
function st(e) {
  if (e.anchorTrigger && (e.anchorTrigger.style.removeProperty("anchor-name"), e.anchorTrigger = null), e.anchorName = null, e.layer) {
    for (const t of Array.from(e.layer.children))
      t instanceof HTMLElement && ze(t);
    we.delete(e.layer), Ie.get(e.layer)?.disconnect(), $t(e.layer), e.layer.remove(), e.layer = null;
  }
}
let ot = !1;
function un() {
  if (ot)
    return;
  const e = qt;
  !e.methods || typeof e.methods.bindOutsideClickListener != "function" || (e.methods.bindOutsideClickListener = function() {
    this.outsideClickListener || (this.outsideClickListener = (t) => {
      const n = t.composedPath(), o = this.container && !n.includes(this.container), s = !(this.target && n.includes(this.target));
      this.overlayVisible && o && s ? this.hide() : !this.popup && o && s && (this.focusedOptionIndex = -1);
    }, document.addEventListener("click", this.outsideClickListener, !0));
  }, ot = !0);
}
let at = !1;
function dn() {
  if (at)
    return;
  const e = Pt;
  !e.methods || typeof e.methods.bindOutsideClickListener != "function" || (e.methods.bindOutsideClickListener = function() {
    this.outsideClickListener || (this.outsideClickListener = (t) => {
      const n = t.composedPath(), o = this.container && !n.includes(this.container), s = this.visible ? !(this.target && n.includes(this.target)) : !0;
      o && s && this.hide();
    }, document.addEventListener("click", this.outsideClickListener, !0));
  }, at = !0);
}
let lt = !1;
function cn() {
  if (lt)
    return;
  lt = !0;
  const e = Dt;
  e.computed = e.computed || {}, e.computed.inline = function() {
    return !!this.disabled || this.appendTo === "self";
  }, e.computed.resolvedTarget = function() {
    return this.appendTo == null || this.appendTo === "body" ? this.hostRoot ? this.layer : document.body : this.appendTo;
  }, e.data = function() {
    return { mounted: !1, hostRoot: null, layer: null, anchorName: null, anchorTrigger: null };
  }, e.mounted = function() {
    wt() && (this.hostRoot = sn(this.$el), this.mounted = !0, this.hostRoot && (this.inline || nt(this), this.$watch("inline", (t) => {
      t ? st(this) : nt(this);
    })));
  }, e.render = function() {
    return this.inline ? I(this.$slots, "default", { key: 0 }) : this.mounted ? Ut(zt, { key: 1, to: this.resolvedTarget || document.body }, [
      I(this.$slots, "default")
    ]) : V("", !0);
  }, e.unmounted = function() {
    st(this);
  };
}
const pn = {
  install: (e) => {
    un(), dn(), cn(), e.use(Mt, { theme: "none" });
  }
}, fn = ["role"], mn = { class: "kx-empty-title" }, vn = {
  key: 0,
  class: "kx-empty-sub"
}, X = /* @__PURE__ */ B({
  __name: "EmptyState",
  props: {
    icon: {},
    title: {},
    hint: {},
    cta: {},
    ctaIcon: {},
    tone: {}
  },
  emits: ["cta"],
  setup(e) {
    return (t, n) => (l(), g("div", {
      class: "kx-empty",
      role: e.tone === "error" ? "alert" : void 0
    }, [
      h("div", {
        class: W(["kx-empty-ico", e.tone])
      }, [
        b(r(P), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ], 2),
      h("div", mn, _(e.title), 1),
      e.hint || t.$slots.hint ? (l(), g("p", vn, [
        I(t.$slots, "hint", {}, () => [
          M(_(e.hint), 1)
        ])
      ])) : V("", !0),
      e.cta ? (l(), x(r(Ue), {
        key: 1,
        label: e.cta,
        onClick: n[0] || (n[0] = (o) => t.$emit("cta"))
      }, It({ _: 2 }, [
        e.ctaIcon ? {
          name: "icon",
          fn: T(({ class: o }) => [
            b(r(P), {
              icon: e.ctaIcon,
              class: W(o),
              "aria-hidden": "true"
            }, null, 8, ["icon", "class"])
          ]),
          key: "0"
        } : void 0
      ]), 1032, ["label"])) : V("", !0)
    ], 8, fn));
  }
}), xt = /* @__PURE__ */ B({
  __name: "KxOverlay",
  props: {
    open: { type: Boolean },
    kind: {},
    dismissible: { type: Boolean, default: !0 }
  },
  emits: ["close"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = S(null);
    let u = null;
    const f = /* @__PURE__ */ new Map();
    function a(w) {
      const m = w.getRootNode(), i = m instanceof ShadowRoot ? m.activeElement : document.activeElement;
      return i instanceof HTMLElement ? i : null;
    }
    function c(w) {
      let m = w;
      for (; m; ) {
        const i = m.parentNode;
        if (!(i instanceof HTMLElement || i instanceof ShadowRoot)) break;
        for (const d of Array.from(i.children))
          d instanceof HTMLElement && d !== m && !f.has(d) && (f.set(d, d.inert), d.inert = !0);
        m = i instanceof ShadowRoot ? i.host : i;
      }
    }
    function y() {
      for (const [w, m] of f) w.inert = m;
      f.clear();
    }
    function A() {
      return s.value ? Array.from(s.value.querySelectorAll('button:not([disabled]), [href], input:not([disabled]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])')) : [];
    }
    function R(w) {
      if (w.key !== "Escape" && w.key !== "Tab") return;
      if (w.stopPropagation(), w.key === "Escape") {
        n.dismissible && (w.preventDefault(), o("close"));
        return;
      }
      const m = A();
      if (!m.length) {
        w.preventDefault();
        return;
      }
      const i = s.value ? a(s.value) : null, d = m.indexOf(i || m[0]);
      w.preventDefault();
      const p = w.shiftKey ? (d > 0 ? d : m.length) - 1 : (d + 1) % m.length;
      m[p].focus();
    }
    async function L(w) {
      if (w) {
        if (await se(), !s.value) return;
        u = a(s.value), c(s.value), (s.value.querySelector("[data-overlay-initial]") || A()[0] || s.value).focus();
        return;
      }
      y();
      const m = u;
      u = null, await se(), m?.focus();
    }
    return F(() => n.open, (w) => {
      L(w);
    }, { immediate: !0 }), bt(() => {
      y(), u?.focus(), u = null;
    }), (w, m) => (l(), x(Kt, {
      name: e.kind === "drawer" ? "kx-drawer" : "kx-modal"
    }, {
      default: T(() => [
        e.open ? (l(), g("div", {
          key: 0,
          ref_key: "overlay",
          ref: s,
          class: W(e.kind === "drawer" ? "kx-drawer-mask" : "kx-modal-mask"),
          tabindex: "-1",
          onKeydown: R,
          onClick: m[0] || (m[0] = ne((i) => e.dismissible && o("close"), ["self"]))
        }, [
          I(w.$slots, "default")
        ], 34)) : V("", !0)
      ]),
      _: 3
    }, 8, ["name"]));
  }
}), hn = ["aria-label"], bn = { class: "kx-modal-h" }, yn = { class: "kx-modal-h-ico" }, gn = { class: "kx-modal-h-text" }, wn = { class: "kx-modal-h-title" }, kn = {
  key: 0,
  class: "kx-modal-h-sub"
}, $n = ["disabled"], xn = { class: "kx-modal-body" }, Cn = { class: "kx-modal-foot" }, _n = ["disabled"], Sn = ["disabled"], Tn = /* @__PURE__ */ B({
  __name: "KxConfirm",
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
  setup(e, { emit: t }) {
    const n = t;
    return (o, s) => (l(), x(xt, {
      open: e.open,
      kind: "dialog",
      dismissible: !e.busy,
      onClose: s[3] || (s[3] = (u) => n("cancel"))
    }, {
      default: T(() => [
        h("div", {
          class: W(["kx-modal", { danger: e.danger }]),
          role: "alertdialog",
          "aria-modal": "true",
          "aria-label": e.title
        }, [
          h("div", bn, [
            h("span", yn, [
              b(r(P), {
                icon: e.icon,
                "aria-hidden": "true"
              }, null, 8, ["icon"])
            ]),
            h("span", gn, [
              h("span", wn, _(e.title), 1),
              e.subtitle ? (l(), g("span", kn, _(e.subtitle), 1)) : V("", !0)
            ]),
            h("button", {
              type: "button",
              class: "kx-iconbtn",
              "data-overlay-initial": "",
              "aria-label": "Close",
              title: "Close",
              disabled: e.busy,
              onClick: s[0] || (s[0] = (u) => n("cancel"))
            }, [
              b(r(P), {
                icon: "tabler:x",
                "aria-hidden": "true"
              })
            ], 8, $n)
          ]),
          h("div", xn, [
            I(o.$slots, "default")
          ]),
          h("div", Cn, [
            h("button", {
              type: "button",
              class: "kx-btn kx-btn-ghost",
              disabled: e.busy,
              onClick: s[1] || (s[1] = (u) => n("cancel"))
            }, _(e.cancelLabel), 9, _n),
            h("button", {
              type: "button",
              class: W(["kx-btn", e.danger ? "kx-btn-danger" : "kx-btn-primary"]),
              disabled: e.busy,
              onClick: s[2] || (s[2] = (u) => n("confirm"))
            }, [
              e.busy ? (l(), x(r(P), {
                key: 0,
                icon: "tabler:loader-2",
                class: "spin",
                "aria-hidden": "true"
              })) : V("", !0),
              M(_(e.confirmLabel), 1)
            ], 10, Sn)
          ])
        ], 10, hn)
      ]),
      _: 3
    }, 8, ["open", "dismissible"]));
  }
}), Vn = { class: "kx-notice-text" }, he = /* @__PURE__ */ B({
  __name: "KxNotice",
  props: {
    severity: { default: "info" }
  },
  emits: ["dismiss"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = D(() => n.severity === "danger" ? "error" : n.severity), u = D(
      () => n.severity === "danger" ? "tabler:alert-triangle" : n.severity === "success" ? "tabler:circle-check" : "tabler:info-circle"
    );
    return (f, a) => (l(), g("div", {
      class: W(["kx-notice", s.value]),
      role: "status"
    }, [
      b(r(P), {
        icon: u.value,
        "aria-hidden": "true"
      }, null, 8, ["icon"]),
      h("span", Vn, [
        I(f.$slots, "default")
      ]),
      h("button", {
        type: "button",
        class: "kx-iconbtn sm",
        "aria-label": "Dismiss",
        onClick: a[0] || (a[0] = (c) => o("dismiss"))
      }, [
        b(r(P), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])
    ], 2));
  }
}), An = {
  class: "kx-loading kx-loading-centered",
  role: "status"
}, On = { class: "kx-loading-inner" }, En = { key: 0 }, Ct = /* @__PURE__ */ B({
  __name: "KxSpinner",
  props: {
    label: {}
  },
  setup(e) {
    return (t, n) => (l(), g("div", An, [
      h("div", On, [
        b(r(P), {
          icon: "tabler:loader-2",
          class: "spin",
          "aria-label": e.label || "Loading"
        }, null, 8, ["aria-label"]),
        e.label ? (l(), g("span", En, _(e.label), 1)) : V("", !0)
      ])
    ]));
  }
});
function Ln(e, t) {
  if (e && typeof e == "object") {
    const n = e, o = n.response?.data?.error;
    if (typeof o == "string") return o;
    if (o && typeof o == "object" && typeof o.message == "string")
      return o.message;
    if (typeof n.message == "string" && n.message) return n.message;
  }
  return t;
}
const le = "/api/v1/browsers", $e = "/api/v1/browser-runs", ce = "/api/v1/browser-requests";
class Nn extends Error {
  constructor(t, n, o, s = "") {
    super(t), this.code = n, this.reason = o, this.limit = s;
  }
}
async function xe(e) {
  try {
    return (await e).data;
  } catch (t) {
    const n = t?.response, o = n?.data;
    throw new Nn(n ? Ln(t, "The server did not answer.") : "The server did not answer.", o?.code || "offline", o?.reason || "", o?.limit || "");
  }
}
const Y = (e, t) => xe(ae.get(e, { params: t })), Ke = (e, t) => xe(ae.post(e, t)), We = (e) => xe(ae.delete(e)), pe = (e, t, n = {}) => Ke(`${ce}/${e.handoff_id}/${t}`, { page_id: e.page_id, ...n }), Rn = async () => (await Y(le)).browsers, ba = async (e) => (await Y(`${le}/${e}`)).browser, _t = async () => (await Y("/api/v1/browser-defaults")).defaults, Bn = async (e) => (await Ke(le, e)).browser, ya = async (e, t) => (await xe(ae.patch(`${le}/${e}`, t))).browser, Mn = (e) => We(`${le}/${e}`), Pn = (e) => We(`${le}/${e}/sign-in`), qn = async () => (await Y(ce)).requests, Dn = async (e, t = !1) => (await Ke(ce, { browser_id: e, fresh: t || void 0 })).request, ga = (e, t) => Y(`${ce}/${e.handoff_id}/view`, { page_id: e.page_id, tab: t }), wa = (e, t) => Y(`${ce}/${e.handoff_id}/controls`, { page_id: e.page_id, tab: t }), ka = (e, t, n) => pe(e, "input", { tab: n, ...t }), it = 1024 * 1024, Un = (e) => new Promise((t, n) => {
  const o = new FileReader();
  o.onload = () => t(String(o.result).replace(/^[^,]*,?/, "")), o.onerror = () => n(new Error("The file cannot be read.")), o.readAsDataURL(e);
});
async function $a(e, t, n, o) {
  for (let s = 0; s === 0 || s < t.size; s += it) {
    const u = await Un(t.slice(s, s + it));
    o((await pe(e, "attach", { file: t.name, mime: t.type.split(";")[0] || void 0, data: u, offset: s, selection: n })).bytes);
  }
}
const xa = (e) => pe(e, "extend"), Ca = (e, t, n) => pe(e, "finish", { outcome: t, save_session: n }), zn = (e) => pe(e, "tidy", { person: e.person, browser_id: e.browser_id }), In = 200, Kn = (e, t) => Y($e, { browser_id: e, limit: In, before: t }), _a = (e) => Y(`${$e}/${e}`), Wn = async (e, t) => {
  const n = await Y(`${$e}/${e}/pictures/${t}`);
  return `data:${n.mime};base64,${n.picture}`;
}, jn = (e) => We(`${$e}/${e}`);
async function Sa(e) {
  try {
    const { data: t } = await ae.get(`/api/v1/component-access/grants/${e}`);
    return (t.access || []).filter((n) => !n.owner && n.subject_id !== t.owner).length;
  } catch {
    return 0;
  }
}
async function Hn(e) {
  try {
    const { data: t } = await ae.post("/api/v1/principals/resolve", { refs: e.map((n) => ({ type: "user", id: n })) });
    return Object.fromEntries((t.principals || []).map((n) => [n.id, n.label]));
  } catch {
    return {};
  }
}
function rt(e) {
  const [t, n] = (e ?? "").split(/[?#]/)[0].split("/").filter(Boolean);
  return t ? t === "history" ? { at: "history" } : (t === "run" || t === "request") && n ? { at: t, id: n } : { at: "browser", id: t, ...n === "settings" ? { settings: !0 } : {} } : { at: "browsers" };
}
function ut(e) {
  return e.at === "browsers" ? "" : e.at === "history" ? "history" : e.at === "browser" ? e.settings ? `${e.id}/settings` : e.id : `${e.at}/${e.id}`;
}
const dt = {
  challenge: "A website asks for a person",
  sign_in: "Sign in",
  approval: "Your approval is needed",
  other: "An agent needs you"
}, Fn = (e) => e.text.toLowerCase().includes(e.label.toLowerCase()) ? e.text : `${e.label}: ${e.text}`;
function ct(e) {
  if (!e.step) return e.message;
  const t = e.step.control ? `The agent wants to press “${e.step.control}”` : "The agent wants to send a request";
  return e.step.show.map(Fn).join(", ") || t;
}
const Gn = (e) => e.step ? `Confirm: ${e.step.title}` : e.own ? `Sign in to ${e.title || e.session || "a website"}` : dt[e.reason] ?? dt.other;
function Be(e, t = !1) {
  return e === "confirmed" ? "Confirmed. The agent goes on." : e === "declined" ? "Declined. Nothing was done." : e === "saved" ? t ? "The sign-in is saved. Ask for what you need in a chat, and an agent uses this browser." : "The sign-in is saved, and the agent goes on." : e === "done" ? t ? "The page is closed. No sign-in was saved." : "Thank you. The agent goes on." : e === "cancelled" ? t ? "The page is closed. No sign-in was saved." : "Cancelled. The agent was told that you did not do it." : "This page has ended. Open the browser again if you still need it.";
}
const Yn = { done: "You answered this already.", cancelled: "You declined this already.", expired: "The time for this is over. The agent was told that nobody answered.", page_ended: "The page was closed before anybody answered." }, Jn = (e) => Yn[e || ""] ?? "This page no longer waits for you.", Xn = {
  failed: { severity: "danger", label: "Ended with a problem" },
  refused: { severity: "warn", label: "Not confirmed" },
  cancelled: { severity: "warn", label: "Cancelled" },
  expired: { severity: "warn", label: "Nobody answered" }
}, Te = (e) => Xn[e.result || ""];
function Qn(e, t) {
  const n = Math.max(0, Math.round((Date.parse(e) - t) / 1e3));
  return n < 60 ? `${n} s left` : `${Math.ceil(n / 60)} min left`;
}
const Zn = (e) => new Date(e).toLocaleDateString(void 0, { day: "numeric", month: "short", year: "numeric" }), es = (e) => new Date(e).toLocaleString(void 0, { day: "numeric", month: "short", hour: "numeric", minute: "2-digit" }), Q = (e) => (e || "").replace(/^https?:\/\/(www\.)?/, "").replace(/[?#].*$/, "").replace(/\/$/, ""), ts = (e) => Q(e).split("/")[0], ns = {
  browser_snapshot: () => "Read the page",
  browser_navigate: (e) => `Went to ${Q(String(e.url || ""))}`,
  browser_navigate_back: () => "Went back",
  browser_click: (e) => `Clicked ${ft(e)}`,
  browser_type: (e) => `Typed “${String(e.text ?? "")}”`,
  browser_press_key: (e) => `Pressed ${String(e.key ?? "a key")}`,
  browser_select_option: (e) => `Chose ${[e.values].flat().join(", ") || "an option"}`,
  browser_hover: (e) => `Pointed at ${ft(e)}`,
  browser_wait_for: () => "Waited for the page",
  browser_take_screenshot: () => "Took a picture"
}, pt = (e) => `“${String(e[0] ?? "")}”`, ss = {
  goto: (e) => `Went to ${Q(String(e[0] ?? ""))}`,
  click: (e) => e.length && typeof e[0] == "string" ? `Clicked ${pt(e)}` : "Clicked on the page",
  fill: (e) => `Filled in ${pt(e)}`,
  press: (e) => `Pressed ${String(e[1] ?? e[0] ?? "a key")}`,
  title: () => "Read the title",
  url: () => "Read the address",
  innerText: () => "Read the text",
  textContent: () => "Read the text",
  content: () => "Read the page",
  screenshot: () => "Took a picture",
  reload: () => "Loaded the page again",
  goBack: () => "Went back"
};
function St(e, t) {
  return e.includes(".") ? ss[e.split(".").at(-1) ?? ""]?.(Array.isArray(t) ? t : []) ?? e : ns[e]?.(t ?? {}) ?? (e || "A step").replace(/^browser_/, "").replace(/_/g, " ");
}
function Tt(e) {
  try {
    return JSON.parse(e || "null");
  } catch {
    return null;
  }
}
function os(e) {
  const t = e.kind === "steps" ? Tt(e.detail) : null;
  return Array.isArray(t) ? t.map((n) => St(n.tool || n.fn || "", n.args)) : [];
}
function ft(e) {
  const t = [e.selectors].flat()[0], n = e.element || t?.text || t?.role;
  return n ? `“${String(n)}”` : "on the page";
}
const mt = { pressed: (e) => `${e} confirmed, and it was done`, allowed: (e) => `${e} confirmed it for one time`, by_person: (e) => `${e} did it by hand`, refused: (e) => `${e} did not confirm`, gone: (e) => `${e} confirmed, but the button was gone` }, as = { done: (e) => `${e} gave the page back`, cancelled: (e) => `${e} cancelled`, expired: () => "Nobody took the page in time" }, ls = { idle: "Closed after a time without use", time_limit: "Closed at the end of its time", service_stop: "Ended with a stop of the app", lost: "Ended with a sudden stop of the app", closed: "Closed the page" };
function Ta(e, t = "") {
  const n = t || "You";
  if (e.kind === "open") return `Opened ${Q(e.url || e.detail)}`;
  if (e.kind === "close") return ls[e.name || ""] ?? (e.name ? "The page ended" : "Closed the page");
  if (e.kind === "handoff_ended" && e.detail && mt[e.detail]) return mt[e.detail](n);
  if (e.kind === "handoff") return `Asked ${t || "you"}${e.detail ? `: ${e.detail}` : " for help"}`;
  if (e.kind === "handoff_ended") return as[e.name || ""]?.(n) ?? "The page ended";
  if (e.kind === "steps") {
    const s = os(e);
    return s.length ? `${s[0]}${s.length > 1 ? `, and ${s.length - 1} more` : ""}` : "Did several steps";
  }
  const o = Tt(e.detail);
  return St(e.name || "", e.kind === "call" ? o?.args : o);
}
function is(e) {
  return e.waiting ? { severity: "warn", label: "Waits for you" } : e.signed_in ? { severity: "success", label: "Signed in" } : { severity: "secondary", label: "Not signed in" };
}
const rs = 10 * 6e4, us = (e, t = !1) => !e.ended && (t || Date.now() - Date.parse(e.last_at) < rs), Ve = new Intl.RelativeTimeFormat(void 0, { numeric: "auto" });
function ds(e, t) {
  const n = Math.min(0, Math.round((Date.parse(e) - t) / 1e3));
  return n > -60 ? "just now" : n > -3600 ? Ve.format(Math.round(n / 60), "minute") : n > -86400 ? Ve.format(Math.round(n / 3600), "hour") : Ve.format(Math.round(n / 86400), "day");
}
function cs(e) {
  if (!e) return null;
  try {
    const t = JSON.parse(e);
    return typeof t.page_id != "string" || typeof t.handoff_id != "string" || typeof t.expires_at != "string" ? null : { page_id: t.page_id, handoff_id: t.handoff_id, expires_at: t.expires_at, reason: "other", message: "", own: !1, person: t.person, browser_id: t.browser_id };
  } catch {
    return null;
  }
}
const ps = /* @__PURE__ */ new Set(["total", "browser", "containers"]);
function fs(e) {
  return e.reason === "installing" ? "The browser is being installed. This takes a few minutes the first time. Try again soon." : e.reason === "stale_session" ? "The sign-in of this browser was changed or deleted after this page opened. Finish without saving, and sign in again if you need to." : e.reason === "session_in_use" ? "This sign-in is in use now, by an agent or by a person who shares it. Try again when they are done." : e.limit === "user" ? "You already have a page open. Give it back or wait until your agent is done, then try again." : ps.has(e.limit) ? "All browser pages are in use. Try again in a few minutes." : e.code === "host_not_allowed" ? "This website is not allowed yet. An administrator adds it under System, Settings, Browsers, in Allowed pages." : e.code === "turned_off" ? "No browser is turned on. An administrator turns one on under System, Settings, Browsers." : e.code === "load_failed" ? `The website did not open. Check the address, or try again later. (${e.message})` : e.message;
}
function je() {
  let e = 0;
  return () => {
    const t = ++e;
    return () => t === e;
  };
}
const ms = "kickside.browser_sessions.changed", vs = 300, hs = 3e3;
function Vt(e, t = hs) {
  let n, o = -t;
  const s = () => {
    n ??= setTimeout(() => {
      n = void 0, o = performance.now(), e();
    }, Math.max(vs, o + t - performance.now()));
  }, u = [Xe(ms, s), Xe("welcome", s)];
  Ft(e), ke(() => {
    clearTimeout(n);
    for (const f of u) f();
  });
}
const bs = 15e3;
function ys() {
  const e = be([]), t = be([]), n = S(!1), o = S(""), s = S(Date.now()), u = je();
  async function f() {
    const c = u();
    try {
      const [y, A] = await Promise.all([qn(), Rn()]);
      if (!c()) return;
      const R = new Set(y.map((L) => L.browser_id));
      t.value = y, e.value = A.map((L) => ({ ...L, waiting: R.has(L.browser_id) })), o.value = "";
    } catch (y) {
      c() && (o.value = y.message);
    }
    s.value = Date.now(), c() && (n.value = !0);
  }
  const a = setInterval(() => {
    s.value = Date.now();
  }, bs);
  return Vt(f), f(), ke(() => {
    u(), clearInterval(a);
  }), { browsers: e, requests: t, loaded: n, error: o, now: s, refresh: f };
}
const Z = /* @__PURE__ */ B({
  __name: "KxButton",
  props: {
    icon: {},
    variant: { default: "primary" },
    type: { default: "button" },
    loading: { type: Boolean },
    disabled: { type: Boolean },
    small: { type: Boolean }
  },
  emits: ["click"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = D(
      () => n.variant === "danger" ? "danger" : n.variant === "primary" ? void 0 : "secondary"
    );
    return (u, f) => (l(), x(r(Ue), {
      type: e.type,
      severity: s.value,
      outlined: e.variant === "ghost",
      loading: e.loading,
      disabled: e.disabled || e.loading,
      size: e.small ? "small" : void 0,
      onClick: f[0] || (f[0] = (a) => o("click"))
    }, {
      default: T(() => [
        e.icon && !e.loading ? (l(), x(r(P), {
          key: 0,
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : V("", !0),
        I(u.$slots, "default")
      ]),
      _: 3
    }, 8, ["type", "severity", "outlined", "loading", "disabled", "size"]));
  }
}), gs = { class: "kx-search" }, ws = ["aria-label", "value", "placeholder"], ks = /* @__PURE__ */ B({
  __name: "KxSearchField",
  props: {
    modelValue: {},
    placeholder: {}
  },
  emits: ["update:modelValue"],
  setup(e, { emit: t }) {
    const n = t;
    return (o, s) => (l(), g("div", gs, [
      b(r(P), {
        icon: "tabler:search",
        class: "kx-search-ico",
        "aria-hidden": "true"
      }),
      h("input", {
        class: "kx-search-input",
        type: "search",
        "aria-label": e.placeholder || "Search",
        value: e.modelValue,
        placeholder: e.placeholder || "Search",
        onInput: s[0] || (s[0] = (u) => n("update:modelValue", u.target.value))
      }, null, 40, ws),
      e.modelValue ? (l(), g("button", {
        key: 0,
        type: "button",
        class: "kx-search-clear",
        "aria-label": "Clear search",
        onClick: s[1] || (s[1] = (u) => n("update:modelValue", ""))
      }, [
        b(r(P), {
          icon: "tabler:x",
          "aria-hidden": "true"
        })
      ])) : V("", !0)
    ]));
  }
}), $s = ["aria-label"], xs = ["aria-checked", "tabindex", "onClick"], Cs = {
  key: 1,
  class: "kx-seg-count"
}, At = /* @__PURE__ */ B({
  __name: "KxSegmented",
  props: {
    modelValue: {},
    label: {},
    options: {}
  },
  emits: ["update:modelValue"],
  setup(e, { emit: t }) {
    const n = e, o = t;
    function s(u, f) {
      const a = n.options.findIndex((y) => y.value === n.modelValue), c = n.options[(a + u + n.options.length) % n.options.length];
      c && (f.preventDefault(), o("update:modelValue", c.value), Promise.resolve().then(() => f.currentTarget?.parentElement?.querySelector('[aria-checked="true"]')?.focus()));
    }
    return (u, f) => (l(), g("div", {
      class: "kx-seg",
      role: "radiogroup",
      "aria-label": e.label
    }, [
      (l(!0), g(K, null, ee(e.options, (a) => (l(), g("button", {
        key: a.value,
        type: "button",
        role: "radio",
        class: W(["kx-seg-opt", { on: a.value === e.modelValue }]),
        "aria-checked": a.value === e.modelValue,
        tabindex: a.value === e.modelValue ? 0 : -1,
        onClick: (c) => o("update:modelValue", a.value),
        onKeydown: [
          f[0] || (f[0] = fe((c) => s(1, c), ["right"])),
          f[1] || (f[1] = fe((c) => s(1, c), ["down"])),
          f[2] || (f[2] = fe((c) => s(-1, c), ["left"])),
          f[3] || (f[3] = fe((c) => s(-1, c), ["up"]))
        ]
      }, [
        a.icon ? (l(), x(r(P), {
          key: 0,
          icon: a.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : V("", !0),
        M(_(a.label), 1),
        a.count ? (l(), g("span", Cs, _(a.count), 1)) : V("", !0)
      ], 42, xs))), 128))
    ], 8, $s));
  }
}), _s = ["disabled", "onClick"], Ss = /* @__PURE__ */ B({
  __name: "KxContextMenu",
  props: {
    x: {},
    y: {},
    items: {}
  },
  emits: ["close"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = S(null), u = S(null), f = S({ left: "0px", top: "0px", visibility: "hidden" });
    let a = null;
    function c() {
      const i = s.value?.getBoundingClientRect(), d = u.value?.getBoundingClientRect();
      if (!i || !d) return;
      const p = Math.max(0, Math.min(n.x - i.left, i.width - d.width)), v = Math.max(0, Math.min(n.y - i.top, i.height - d.height));
      f.value = { left: `${p}px`, top: `${v}px`, visibility: "visible" };
    }
    function y() {
      const i = s.value?.getRootNode();
      return i instanceof ShadowRoot ? i.activeElement ?? (document.activeElement !== i.host ? document.activeElement : null) : i instanceof Document ? i.activeElement : document.activeElement;
    }
    function A() {
      return Array.from(u.value?.querySelectorAll("button:not(:disabled)") ?? []);
    }
    function R(i) {
      const d = A();
      if (!d.length) {
        u.value?.focus();
        return;
      }
      const p = d.indexOf(y()), v = i === "first" ? 0 : i === "last" ? d.length - 1 : p < 0 ? i > 0 ? 0 : d.length - 1 : (p + i + d.length) % d.length;
      d[v]?.focus();
    }
    function L(i) {
      i.key === "ArrowDown" ? (i.preventDefault(), R(1)) : i.key === "ArrowUp" ? (i.preventDefault(), R(-1)) : i.key === "Home" ? (i.preventDefault(), R("first")) : i.key === "End" ? (i.preventDefault(), R("last")) : i.key === "Escape" ? (i.preventDefault(), i.stopPropagation(), o("close")) : i.key === "Tab" && (i.preventDefault(), R(i.shiftKey ? -1 : 1));
    }
    function w(i) {
      i.key !== "Escape" || i.defaultPrevented || (i.preventDefault(), i.stopPropagation(), o("close"));
    }
    function m(i) {
      i.action(), o("close");
    }
    return F(() => [n.x, n.y], () => {
      se(c);
    }), de(() => {
      const i = y();
      a = i instanceof HTMLElement ? i : null, se(async () => {
        c(), await se(), R("first");
      }), window.addEventListener("resize", c), window.addEventListener("keydown", w, !0);
    }), bt(() => {
      window.removeEventListener("resize", c), window.removeEventListener("keydown", w, !0);
      const i = y();
      (i == null || i === document.body || i === document.documentElement || u.value && u.value.contains(i)) && a?.focus?.();
    }), (i, d) => (l(), g("div", {
      ref_key: "layer",
      ref: s,
      class: "kx-ctx-overlay",
      onClick: d[2] || (d[2] = (p) => o("close")),
      onContextmenu: d[3] || (d[3] = ne((p) => o("close"), ["prevent"]))
    }, [
      h("div", {
        ref_key: "panel",
        ref: u,
        class: "kx-ctx",
        role: "menu",
        tabindex: "-1",
        style: Wt(f.value),
        onClick: d[0] || (d[0] = ne(() => {
        }, ["stop"])),
        onContextmenu: d[1] || (d[1] = ne(() => {
        }, ["prevent", "stop"])),
        onKeydown: L
      }, [
        (l(!0), g(K, null, ee(e.items, (p, v) => (l(), g("button", {
          key: v,
          type: "button",
          role: "menuitem",
          class: W(["kx-ctx-item", { danger: p.danger }]),
          disabled: p.disabled,
          onClick: (q) => m(p)
        }, _(p.label), 11, _s))), 128))
      ], 36)
    ], 544));
  }
}), Me = /* @__PURE__ */ B({
  __name: "KxIconButton",
  props: {
    icon: {},
    label: {},
    active: { type: Boolean },
    disabled: { type: Boolean },
    variant: { default: "plain" },
    severity: {},
    size: { default: "md" },
    spin: { type: Boolean }
  },
  emits: ["click"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = jt(), u = D(
      () => Object.prototype.hasOwnProperty.call(s?.vnode.props ?? {}, "active")
    ), f = D(() => {
      if (n.severity) return n.severity;
      if (n.variant === "danger") return "danger";
      if (n.variant === "bordered") return "secondary";
    }), a = D(
      () => n.size === "sm" ? "small" : n.size === "lg" ? "large" : void 0
    );
    return (c, y) => (l(), x(r(Ue), {
      severity: f.value,
      text: e.variant !== "bordered" && !e.active,
      outlined: e.variant === "bordered",
      size: a.value,
      loading: e.spin,
      disabled: e.disabled || e.spin,
      pt: {
        root: {
          "aria-label": e.label,
          "aria-pressed": u.value ? String(e.active) : void 0,
          title: e.label
        }
      },
      onClick: y[0] || (y[0] = (A) => o("click"))
    }, {
      icon: T(() => [
        b(r(P), {
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])
      ]),
      _: 1
    }, 8, ["severity", "text", "outlined", "size", "loading", "disabled", "pt"]));
  }
});
function vt(e, t) {
  const n = (o, s, u = !1) => ({ label: s, danger: u, action: () => t(o) });
  return [
    ...e.can_use && !e.waiting && e.site ? [n("open", e.signed_in ? "Open" : "Sign in")] : [],
    ...e.can_use && !e.waiting && e.site && e.signed_in ? [n("sign-in-again", "Sign in again")] : [],
    ...e.can_manage ? [n("share", "Share"), n("settings", "Settings")] : [],
    ...e.can_manage && e.signed_in ? [n("sign-out", "Delete sign-in", !0)] : [],
    ...e.can_delete ? [n("delete", "Delete browser", !0)] : []
  ];
}
const Ts = 80, te = /* @__PURE__ */ new Map();
function Vs(e, t) {
  const n = `${e}/${t}`, o = te.get(n);
  if (o) return o;
  const s = Wn(e, t);
  return te.set(n, s), s.catch(() => te.delete(n)), te.size > Ts && te.delete(te.keys().next().value), s;
}
const As = ["src"], Ot = /* @__PURE__ */ B({
  __name: "preview",
  props: {
    run: {},
    step: {}
  },
  setup(e) {
    const t = e, n = S(null), o = S("");
    let s = !1;
    async function u() {
      const { run: a, step: c } = t;
      if (!s) return;
      if (!a || !c) {
        o.value = "";
        return;
      }
      const y = await Vs(a, c).catch(() => "");
      a === t.run && c === t.step && (o.value = y);
    }
    const f = new IntersectionObserver((a) => {
      a.some((c) => c.isIntersecting) && (s = !0, f.disconnect(), u());
    });
    return de(() => f.observe(n.value)), ke(() => f.disconnect()), F(() => [t.run, t.step], u), (a, c) => (l(), g("span", {
      ref_key: "box",
      ref: n,
      class: "bs-preview",
      "aria-hidden": "true"
    }, [
      o.value ? (l(), g("img", {
        key: 0,
        src: o.value,
        alt: ""
      }, null, 8, As)) : (l(), x(r(P), {
        key: 1,
        icon: "tabler:browser"
      }))
    ], 512));
  }
}), Os = {
  class: "bs-icon",
  "aria-hidden": "true"
}, Es = ["src"], He = /* @__PURE__ */ B({
  __name: "site-icon",
  props: {
    icon: {},
    name: {}
  },
  setup(e) {
    const t = e, n = S(!1);
    return F(() => t.icon, () => {
      n.value = !1;
    }), (o, s) => (l(), g("span", Os, [
      e.icon && !n.value ? (l(), g("img", {
        key: 0,
        src: e.icon,
        alt: "",
        onError: s[0] || (s[0] = (u) => n.value = !0)
      }, null, 40, Es)) : e.name ? (l(), g(K, { key: 1 }, [
        M(_([...e.name][0].toUpperCase()), 1)
      ], 64)) : (l(), x(r(P), {
        key: 2,
        icon: "tabler:world"
      }))
    ]));
  }
}), ie = "data-kx-cut-title";
function Ls(e) {
  return e.scrollWidth > e.clientWidth + 1 ? !0 : e.scrollHeight > e.clientHeight + 1;
}
function Ae(e, t) {
  const n = (t ?? e.textContent ?? "").replace(/\s+/g, " ").trim();
  if (n && Ls(e))
    e.hasAttribute(ie) || e.setAttribute(ie, e.getAttribute("title") ?? ""), e.setAttribute("title", n);
  else if (e.hasAttribute(ie)) {
    const o = e.getAttribute(ie) ?? "";
    o ? e.setAttribute("title", o) : e.removeAttribute("title"), e.removeAttribute(ie);
  }
}
const Ns = {
  mounted(e, t) {
    const n = { observer: null, text: t.value };
    e.__kxCut = n, typeof ResizeObserver < "u" && (n.observer = new ResizeObserver(() => Ae(e, n.text)), n.observer.observe(e)), Ae(e, n.text);
  },
  updated(e, t) {
    const n = e.__kxCut;
    n && (n.text = t.value), Ae(e, t.value);
  },
  unmounted(e) {
    e.__kxCut?.observer?.disconnect(), delete e.__kxCut;
  }
}, Rs = {
  key: 0,
  class: "kx-pill-dot",
  "aria-hidden": "true"
}, Pe = /* @__PURE__ */ B({
  __name: "KxPill",
  props: {
    severity: { default: "secondary" },
    dot: { type: Boolean },
    icon: {}
  },
  setup(e) {
    return (t, n) => Ht((l(), x(r(Xt), {
      severity: e.severity || void 0,
      class: "kx-pill kx-tag-sm kx-cut"
    }, {
      default: T(() => [
        e.dot ? (l(), g("span", Rs)) : e.icon ? (l(), x(r(P), {
          key: 1,
          icon: e.icon,
          "aria-hidden": "true"
        }, null, 8, ["icon"])) : V("", !0),
        I(t.$slots, "default")
      ]),
      _: 3
    }, 8, ["severity"])), [
      [r(Ns)]
    ]);
  }
}), Bs = /* @__PURE__ */ B({
  __name: "state-tag",
  props: {
    browser: {}
  },
  setup(e) {
    const t = e, n = D(() => is(t.browser));
    return (o, s) => (l(), x(Pe, {
      severity: n.value.severity,
      dot: "",
      class: "bs-state"
    }, {
      default: T(() => [
        M(_(n.value.label), 1)
      ]),
      _: 1
    }, 8, ["severity"]));
  }
}), Ms = {
  key: 2,
  class: "bs-table"
}, Ps = ["onContextmenu"], qs = ["onClick"], Ds = { class: "bs-name" }, Us = ["title"], zs = { class: "bs-last" }, Is = ["title"], Ks = { class: "bs-muted" }, Ws = { class: "bs-muted" }, js = ["onClick"], Hs = /* @__PURE__ */ B({
  __name: "browser-list",
  props: {
    browsers: {},
    filtered: { type: Boolean },
    now: {},
    opening: {}
  },
  emits: ["show", "act", "new", "clear"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = S(null), u = D(() => {
      const a = n.browsers.find((c) => c.browser_id === s.value?.id);
      return a ? vt(a, (c) => o("act", c, a)) : [];
    });
    function f(a, c) {
      const y = c.currentTarget.getBoundingClientRect();
      s.value = { id: a.browser_id, x: c.type === "contextmenu" ? c.clientX : y.left, y: c.type === "contextmenu" ? c.clientY : y.bottom };
    }
    return (a, c) => !e.browsers.length && e.filtered ? (l(), x(X, {
      key: 0,
      icon: "tabler:search-off",
      title: "No browser matches",
      cta: "Clear filters",
      onCta: c[0] || (c[0] = (y) => o("clear"))
    })) : e.browsers.length ? (l(), g("div", Ms, [
      c[3] || (c[3] = h("div", {
        class: "bs-cols bs-row-head",
        "aria-hidden": "true"
      }, [
        h("span", null, "Name"),
        h("span", null, "Last page"),
        h("span", null, "State"),
        h("span", null, "Kept until"),
        h("span", null, "Last used")
      ], -1)),
      h("ul", null, [
        (l(!0), g(K, null, ee(e.browsers, (y) => (l(), g("li", {
          key: y.browser_id,
          class: "bs-item",
          onContextmenu: ne((A) => f(y, A), ["prevent"])
        }, [
          h("button", {
            type: "button",
            class: "bs-cols bs-row",
            onClick: (A) => o("show", y.browser_id)
          }, [
            h("span", Ds, [
              b(He, {
                icon: y.icon,
                name: y.title
              }, null, 8, ["icon", "name"]),
              h("strong", {
                class: "kx-cut",
                title: y.title
              }, _(y.title), 9, Us),
              y.owner ? V("", !0) : (l(), x(r(P), {
                key: 0,
                icon: "tabler:users",
                "aria-label": "Shared with you"
              }))
            ]),
            h("span", zs, [
              b(Ot, {
                run: y.preview?.run_id,
                step: y.preview?.step
              }, null, 8, ["run", "step"]),
              h("span", {
                class: "bs-muted kx-cut",
                title: y.preview?.title || void 0
              }, _(r(Q)(y.preview?.url) || y.site || "No start page"), 9, Is)
            ]),
            h("span", null, [
              b(Bs, { browser: y }, null, 8, ["browser"])
            ]),
            h("span", Ks, _(y.expires_at ? r(Zn)(y.expires_at) : "–"), 1),
            h("span", Ws, _(y.last_used_at ? r(ds)(y.last_used_at, e.now) : "Never"), 1)
          ], 8, qs),
          r(vt)(y, () => {
          }).length ? (l(), g("span", {
            key: 0,
            class: "bs-dots",
            onClick: (A) => f(y, A)
          }, [
            b(Me, {
              icon: "tabler:dots-vertical",
              size: "sm",
              label: `Actions for ${y.title}`,
              spin: e.opening === y.browser_id
            }, null, 8, ["label", "spin"])
          ], 8, js)) : V("", !0)
        ], 40, Ps))), 128))
      ]),
      s.value && u.value.length ? (l(), x(Ss, {
        key: 0,
        x: s.value.x,
        y: s.value.y,
        items: u.value,
        onClose: c[2] || (c[2] = (y) => s.value = null)
      }, null, 8, ["x", "y", "items"])) : V("", !0)
    ])) : (l(), x(X, {
      key: 1,
      icon: "tabler:browser",
      title: "Make your first browser",
      hint: "It opens a website, you sign in, and it keeps the sign-in for your agents.",
      cta: "New browser",
      "cta-icon": "tabler:plus",
      onCta: c[1] || (c[1] = (y) => o("new"))
    }));
  }
}), Fs = { class: "kx-count" }, Gs = /* @__PURE__ */ B({
  __name: "KxCountPill",
  props: {
    value: {}
  },
  setup(e) {
    return (t, n) => (l(), g("span", Fs, _(e.value), 1));
  }
}), Ys = ["role"], Fe = /* @__PURE__ */ B({
  __name: "KxNote",
  props: {
    tone: {}
  },
  setup(e) {
    return (t, n) => (l(), g("div", {
      class: W(["kx-note", e.tone]),
      role: e.tone === "error" ? "alert" : "status"
    }, [
      I(t.$slots, "default")
    ], 10, Ys));
  }
});
function Js(e) {
  const t = be([]), n = be({}), o = S({}), s = S(!1), u = S(!1), f = S(""), a = je();
  let c = 1;
  async function y() {
    const R = a();
    try {
      const L = [], w = {};
      let m;
      for (let d = 0; d < c && (d === 0 || m); d += 1) {
        const p = await Kn(e(), m);
        if (!R()) return;
        L.push(...p.runs), Object.assign(w, p.icons), m = p.next;
      }
      t.value = L, s.value = !!m, n.value = w, f.value = "";
      const i = [...new Set(L.map((d) => d.actor).filter((d) => !!d && !(d in o.value)))];
      i.length && (o.value = { ...o.value, ...Object.fromEntries(i.map((d) => [d, ""])), ...await Hn(i) });
    } catch (L) {
      R() && (f.value = L.message);
    }
    R() && (u.value = !0);
  }
  function A() {
    return c += 1, y();
  }
  return F(e, () => {
    c = 1, y();
  }), Vt(y), y(), ke(a), { runs: t, icons: n, people: o, cut: s, loaded: u, error: f, refresh: y, older: A };
}
const Xs = ["onClick"], Qs = { class: "bs-name" }, Zs = { class: "bs-line" }, eo = ["title"], to = {
  key: 0,
  class: "bs-sub"
}, no = { class: "bs-muted kx-cut" }, so = { class: "bs-muted" }, oo = { class: "bs-when" }, ao = { class: "bs-muted" }, lo = /* @__PURE__ */ B({
  __name: "run-list",
  props: {
    runs: {},
    icons: {},
    people: {},
    requests: {}
  },
  emits: ["run"],
  setup(e, { emit: t }) {
    const n = (u) => u.replace(/^https?:\/\//, "").split(/[/?#]/)[0], o = { chat: "Chat", workflow: "Workflow" }, s = t;
    return (u, f) => (l(), g("ul", null, [
      (l(!0), g(K, null, ee(e.runs, (a) => (l(), g("li", {
        key: a.page_id
      }, [
        h("button", {
          class: "bs-run bs-row",
          type: "button",
          onClick: (c) => s("run", a.page_id)
        }, [
          b(Ot, {
            run: a.page_id,
            step: a.picture
          }, null, 8, ["run", "step"]),
          h("span", Qs, [
            b(He, {
              icon: e.icons[n(a.url)],
              name: r(ts)(a.url)
            }, null, 8, ["icon", "name"]),
            h("span", Zs, [
              h("strong", {
                class: "kx-cut",
                title: a.title || a.url
              }, _(a.title || r(Q)(a.url) || "A page"), 9, eo),
              a.title && a.title !== r(Q)(a.url) ? (l(), g("span", to, _(r(Q)(a.url)), 1)) : V("", !0)
            ])
          ]),
          h("span", no, _([a.actor && (e.people[a.actor] || "Another person"), a.source && o[a.source]].filter(Boolean).join(", ")), 1),
          h("span", so, _(a.steps) + " " + _(a.steps === 1 ? "step" : "steps"), 1),
          h("span", oo, [
            r(us)(a, e.requests.some((c) => c.page_id === a.page_id)) ? (l(), x(Pe, {
              key: 0,
              severity: "info",
              dot: ""
            }, {
              default: T(() => [...f[0] || (f[0] = [
                M("Going on now", -1)
              ])]),
              _: 1
            })) : (l(), g(K, { key: 1 }, [
              h("span", ao, _(r(es)(a.started_at)), 1),
              r(Te)(a) ? (l(), x(Pe, {
                key: 0,
                severity: r(Te)(a).severity
              }, {
                default: T(() => [
                  M(_(r(Te)(a).label), 1)
                ]),
                _: 2
              }, 1032, ["severity"])) : V("", !0)
            ], 64))
          ]),
          b(r(P), {
            icon: "tabler:chevron-right",
            "aria-hidden": "true"
          })
        ], 8, Xs)
      ]))), 128))
    ]));
  }
}), io = { class: "kx-cut" }, ro = ["onClick"], uo = {
  key: 2,
  class: "bs-muted bs-kept"
}, co = 6, po = /* @__PURE__ */ B({
  __name: "history",
  props: {
    browsers: {},
    requests: {},
    query: {},
    session: {}
  },
  emits: ["run"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = S(/* @__PURE__ */ new Set()), { runs: u, icons: f, people: a, cut: c, loaded: y, error: A, refresh: R, older: L } = Js(() => n.browsers.find((d) => d.session === n.session)?.browser_id), w = S();
    de(async () => {
      w.value = (await _t().catch(() => {
      }))?.history_days;
    });
    const m = D(() => {
      const d = n.query.trim().toLowerCase(), p = /* @__PURE__ */ new Map();
      for (const v of u.value) {
        const q = v.session || "", O = n.browsers.find((E) => E.session === q), k = O?.title || (q ? "A deleted browser" : "Without a browser");
        n.session && q !== n.session || !`${k} ${v.title} ${v.url}`.toLowerCase().includes(d) || (p.has(q) || p.set(q, { icon: O?.icon, title: k, runs: [] }), p.get(q).runs.push(v));
      }
      return [...p.entries()].map(([v, q]) => ({ key: v, ...q }));
    }), i = (d, p) => n.query.trim() || n.session || s.value.has(d) ? p : p.slice(0, co);
    return (d, p) => r(y) ? r(A) && !r(u).length ? (l(), x(X, {
      key: 1,
      icon: "tabler:plug-connected-x",
      tone: "error",
      title: "The history could not be loaded",
      hint: r(A),
      cta: "Try again",
      onCta: r(R)
    }, null, 8, ["hint", "onCta"])) : r(u).length ? m.value.length ? (l(), g(K, { key: 4 }, [
      r(A) ? (l(), x(Fe, {
        key: 0,
        tone: "error"
      }, {
        default: T(() => [
          M(_(r(A)), 1)
        ]),
        _: 1
      })) : V("", !0),
      (l(!0), g(K, null, ee(m.value, (v) => (l(), g("section", {
        key: v.key,
        class: "bs-group"
      }, [
        h("h2", null, [
          b(He, {
            icon: v.icon,
            name: v.key && v.title
          }, null, 8, ["icon", "name"]),
          h("span", io, _(v.title), 1),
          b(Gs, {
            value: v.runs.length
          }, null, 8, ["value"])
        ]),
        b(lo, {
          runs: i(v.key, v.runs),
          icons: r(f),
          people: r(a),
          requests: e.requests,
          onRun: p[0] || (p[0] = (q) => o("run", q))
        }, null, 8, ["runs", "icons", "people", "requests"]),
        i(v.key, v.runs).length < v.runs.length ? (l(), g("button", {
          key: 0,
          type: "button",
          class: "bs-more",
          onClick: (q) => s.value = /* @__PURE__ */ new Set([...s.value, v.key])
        }, "Show all " + _(v.runs.length), 9, ro)) : V("", !0)
      ]))), 128)),
      r(c) ? (l(), g("button", {
        key: 1,
        type: "button",
        class: "bs-more",
        onClick: p[1] || (p[1] = //@ts-ignore
        (...v) => r(L) && r(L)(...v))
      }, "Show older pages")) : w.value ? (l(), g("p", uo, "Kept for " + _(w.value) + " " + _(w.value === 1 ? "day" : "days") + ", or as long as the settings of a browser say.", 1)) : V("", !0)
    ], 64)) : (l(), x(X, {
      key: 3,
      icon: "tabler:search-off",
      title: "Nothing matches",
      hint: r(c) ? `Only the newest ${r(u).length} pages are searched.` : "",
      cta: r(c) ? "Search older pages" : void 0,
      onCta: r(L)
    }, null, 8, ["hint", "cta", "onCta"])) : (l(), x(X, {
      key: 2,
      icon: "tabler:history",
      title: "No history yet",
      hint: "Each page that an agent opens is kept here for some days, with a picture of each step."
    })) : (l(), x(Ct, {
      key: 0,
      label: "Loading history"
    }));
  }
}), fo = ["aria-label"], mo = { class: "kx-drawer-h" }, vo = { class: "kx-drawer-title" }, ho = { class: "kx-drawer-b" }, bo = {
  key: 0,
  class: "kx-drawer-f"
}, yo = /* @__PURE__ */ B({
  __name: "KxDrawer",
  props: {
    open: { type: Boolean },
    title: {},
    icon: {},
    wide: { type: Boolean },
    back: { type: Boolean }
  },
  emits: ["close", "back"],
  setup(e, { emit: t }) {
    const n = t;
    return (o, s) => (l(), x(xt, {
      open: e.open,
      kind: "drawer",
      onClose: s[2] || (s[2] = (u) => n("close"))
    }, {
      default: T(() => [
        h("aside", {
          class: W(["kx-drawer", { wide: e.wide }]),
          role: "dialog",
          "aria-modal": "true",
          "aria-label": e.title
        }, [
          h("div", mo, [
            h("span", vo, [
              e.back ? (l(), g("button", {
                key: 0,
                type: "button",
                class: "kx-iconbtn",
                "aria-label": "Back",
                title: "Back",
                onClick: s[0] || (s[0] = (u) => n("back"))
              }, [
                b(r(P), {
                  icon: "tabler:chevron-left",
                  "aria-hidden": "true"
                })
              ])) : V("", !0),
              e.icon ? (l(), x(r(P), {
                key: 1,
                icon: e.icon,
                "aria-hidden": "true"
              }, null, 8, ["icon"])) : V("", !0),
              M(_(e.title), 1)
            ]),
            h("button", {
              type: "button",
              class: "kx-iconbtn",
              "data-overlay-initial": "",
              "aria-label": "Close",
              title: "Close",
              onClick: s[1] || (s[1] = (u) => n("close"))
            }, [
              b(r(P), {
                icon: "tabler:x",
                "aria-hidden": "true"
              })
            ])
          ]),
          h("div", ho, [
            I(o.$slots, "default")
          ]),
          o.$slots.footer ? (l(), g("div", bo, [
            I(o.$slots, "footer")
          ])) : V("", !0)
        ], 10, fo)
      ]),
      _: 3
    }, 8, ["open"]));
  }
}), qe = -1, j = "usual", oe = (e) => e.map((t) => t.trim()).filter(Boolean);
function re(e) {
  return {
    title: e.title ?? "",
    start_url: e.start_url ?? "",
    limited: !!e.sites?.length,
    sites: e.sites ?? [],
    steps: e.steps ?? [],
    note: e.note ?? "",
    sign_in_days: e.sign_in_days ?? qe,
    keep_sign_in: e.keep_sign_in || j,
    history_days: e.history_days ?? qe,
    ask_in_inbox: e.ask_in_inbox !== !1,
    screen: e.screen || j,
    theme: e.theme || j,
    locale: e.locale || j,
    timezone: e.timezone || j
  };
}
const ue = (e) => e === j ? "" : e;
function ht({ limited: e, ...t }) {
  return {
    ...t,
    title: t.title.trim(),
    start_url: t.start_url.trim(),
    note: t.note.trim(),
    sites: e ? oe(t.sites) : [],
    keep_sign_in: ue(t.keep_sign_in),
    screen: ue(t.screen),
    theme: ue(t.theme),
    locale: ue(t.locale),
    timezone: ue(t.timezone),
    steps: t.steps.map((n) => ({ ...n, pages: oe(n.pages), buttons: oe(n.buttons) }))
  };
}
function go(e, t) {
  const n = ht(e);
  return Object.fromEntries(Object.entries(ht(t)).filter(([o, s]) => JSON.stringify(s) !== JSON.stringify(n[o])));
}
const wo = (e) => !e.limited || oe(e.sites).length > 0;
function ko(e, t = !1) {
  if (t && !e.start_url.trim()) return "";
  if (!t && !e.title.trim()) return "Give the browser a name.";
  if (!wo(e)) return "Add a website, or let agents open any website.";
  if (e.steps.some((o) => !o.title.trim())) return "Give each step a name.";
  const n = e.steps.find((o) => !oe(o.pages).length && !oe(o.buttons).length);
  return n ? `Name the buttons or the pages of “${n.title.trim()}”.` : "";
}
function Oe(e) {
  const t = e.trim();
  if (!t) return "";
  try {
    return new URL(/^[a-z][\w+.-]*:\/\//i.test(t) ? t : `https://${t}`).host.replace(/^www\./, "");
  } catch {
    return "";
  }
}
const $o = { class: "kx-formfield" }, xo = { class: "kx-formfield-label" }, Co = {
  key: 0,
  class: "kx-formfield-help"
}, z = /* @__PURE__ */ B({
  __name: "KxFormField",
  props: {
    label: {},
    help: {}
  },
  setup(e) {
    return (t, n) => (l(), g("label", $o, [
      h("span", xo, _(e.label), 1),
      I(t.$slots, "default"),
      e.help ? (l(), g("small", Co, _(e.help), 1)) : V("", !0)
    ]));
  }
}), _o = ["type", "value", "placeholder", "readonly", "disabled", "autocomplete", "min", "max", "step"], De = /* @__PURE__ */ B({
  __name: "KxTextInput",
  props: {
    modelValue: {},
    type: { default: "text" },
    placeholder: {},
    readonly: { type: Boolean },
    disabled: { type: Boolean },
    autocomplete: {},
    min: {},
    max: {},
    step: {},
    mono: { type: Boolean }
  },
  emits: ["update:modelValue"],
  setup(e, { emit: t }) {
    const n = t;
    function o(s) {
      n("update:modelValue", s.target.value);
    }
    return (s, u) => (l(), g("input", {
      class: W(["kx-textinput", e.mono && "mono"]),
      type: e.type,
      value: e.modelValue,
      placeholder: e.placeholder,
      readonly: e.readonly,
      disabled: e.disabled,
      autocomplete: e.autocomplete,
      min: e.min,
      max: e.max,
      step: e.step,
      onInput: o
    }, null, 42, _o));
  }
}), So = ["aria-checked", "aria-label", "disabled"], To = {
  key: 0,
  class: "kx-switch-label"
}, Et = /* @__PURE__ */ B({
  __name: "KxToggle",
  props: {
    modelValue: { type: Boolean },
    label: {},
    disabled: { type: Boolean }
  },
  emits: ["update:modelValue"],
  setup(e, { emit: t }) {
    const n = t;
    return (o, s) => (l(), g("label", {
      class: W(["kx-switch", { disabled: e.disabled }])
    }, [
      h("button", {
        type: "button",
        role: "switch",
        class: "kx-switch-track",
        "aria-checked": e.modelValue,
        "aria-label": e.label,
        disabled: e.disabled,
        onClick: s[0] || (s[0] = (u) => n("update:modelValue", !e.modelValue))
      }, [...s[1] || (s[1] = [
        h("span", { class: "kx-switch-thumb" }, null, -1)
      ])], 8, So),
      e.label ? (l(), g("span", To, _(e.label), 1)) : V("", !0)
    ], 2));
  }
});
function Lt() {
  const e = S(null), t = S("self");
  return de(() => {
    t.value = e.value?.closest(".kx-drawer-mask") ?? "self";
  }), { root: e, place: t };
}
const Vo = { class: "bs-step-head" }, Ao = { class: "bs-line" }, Oo = ["title"], Eo = {
  key: 0,
  class: "bs-step-form"
}, Lo = { class: "bs-add" }, Ee = "none", No = /* @__PURE__ */ B({
  __name: "steps",
  props: /* @__PURE__ */ gt({
    checks: {},
    usual: {}
  }, {
    modelValue: { required: !0 },
    modelModifiers: {}
  }),
  emits: ["update:modelValue"],
  setup(e) {
    const t = yt(e, "modelValue"), n = e, o = S(-1), { root: s, place: u } = Lt(), f = (m) => String(m).split(`
`), a = (m) => m.map((i) => i.trim()).filter(Boolean).join(", "), c = (m) => [
      a(m.buttons) ? `Buttons: ${a(m.buttons)}` : "Each button and link",
      a(m.pages) ? `on pages with ${a(m.pages)}` : "on each page"
    ].join(" "), y = (m) => [
      { value: Ee, label: "Nothing, ask me" },
      ...n.checks.map((i) => ({ value: i.id, label: i.title })),
      ...m.check && !n.checks.some((i) => i.id === m.check) ? [{ value: m.check, label: "A check that is no longer installed" }] : []
    ];
    function A(m, i) {
      t.value = t.value.map((d, p) => p === m ? { ...d, ...i } : d);
    }
    function R() {
      o.value = t.value.length, t.value = [...t.value, { id: "", title: "", on: !0, pages: [], buttons: [] }];
    }
    const L = D(() => n.usual.filter((m) => !t.value.some((i) => i.id === m.id)));
    function w(m) {
      o.value = -1, t.value = t.value.filter((i, d) => d !== m);
    }
    return (m, i) => (l(), g(K, null, [
      h("div", {
        ref_key: "root",
        ref: s,
        class: "bs-steps"
      }, [
        (l(!0), g(K, null, ee(t.value, (d, p) => (l(), g("article", {
          key: d.id || p,
          class: "bs-step"
        }, [
          h("div", Vo, [
            b(Et, {
              "model-value": d.on,
              "aria-label": `Ask before: ${d.title || "new step"}`,
              "onUpdate:modelValue": (v) => A(p, { on: v })
            }, null, 8, ["model-value", "aria-label", "onUpdate:modelValue"]),
            h("span", Ao, [
              h("strong", null, _(d.title || "New step"), 1),
              h("span", {
                class: "bs-sub",
                title: c(d)
              }, _(c(d)), 9, Oo)
            ]),
            b(Me, {
              size: "sm",
              icon: o.value === p ? "tabler:chevron-up" : "tabler:pencil",
              label: o.value === p ? "Close" : `Change ${d.title || "new step"}`,
              onClick: (v) => o.value = o.value === p ? -1 : p
            }, null, 8, ["icon", "label", "onClick"]),
            b(Me, {
              size: "sm",
              variant: "danger",
              icon: "tabler:trash",
              label: `Remove ${d.title || "new step"}`,
              onClick: (v) => w(p)
            }, null, 8, ["label", "onClick"])
          ]),
          o.value === p ? (l(), g("div", Eo, [
            b(z, { label: "Name" }, {
              default: T(() => [
                b(De, {
                  "model-value": d.title,
                  placeholder: "Send money",
                  "onUpdate:modelValue": (v) => A(p, { title: String(v) })
                }, null, 8, ["model-value", "onUpdate:modelValue"])
              ]),
              _: 2
            }, 1024),
            b(z, {
              label: "Buttons with these words",
              help: "One in each line"
            }, {
              default: T(() => [
                b(r(ye), {
                  rows: "3",
                  "model-value": d.buttons.join(`
`),
                  placeholder: "Send",
                  "onUpdate:modelValue": (v) => A(p, { buttons: f(v) })
                }, null, 8, ["model-value", "onUpdate:modelValue"])
              ]),
              _: 2
            }, 1024),
            b(z, {
              label: "Pages with this in the address",
              help: "One in each line"
            }, {
              default: T(() => [
                b(r(ye), {
                  rows: "3",
                  "model-value": d.pages.join(`
`),
                  placeholder: "/transfer",
                  "onUpdate:modelValue": (v) => A(p, { pages: f(v) })
                }, null, 8, ["model-value", "onUpdate:modelValue"])
              ]),
              _: 2
            }, 1024),
            e.checks.length || d.check ? (l(), x(z, {
              key: 0,
              label: "Check first with"
            }, {
              default: T(() => [
                b(r(H), {
                  "append-to": r(u),
                  "option-label": "label",
                  "option-value": "value",
                  "model-value": d.check || Ee,
                  options: y(d),
                  "onUpdate:modelValue": (v) => A(p, { check: v === Ee ? void 0 : v })
                }, null, 8, ["append-to", "model-value", "options", "onUpdate:modelValue"])
              ]),
              _: 2
            }, 1024)) : V("", !0)
          ])) : V("", !0)
        ]))), 128)),
        h("div", Lo, [
          b(Z, {
            variant: "ghost",
            small: "",
            icon: "tabler:plus",
            onClick: R
          }, {
            default: T(() => [...i[1] || (i[1] = [
              M("Add a step", -1)
            ])]),
            _: 1
          }),
          L.value.length ? (l(), x(Z, {
            key: 0,
            variant: "ghost",
            small: "",
            icon: "tabler:restore",
            onClick: i[0] || (i[0] = (d) => t.value = [...L.value, ...t.value])
          }, {
            default: T(() => [
              M("Bring back " + _(L.value.map((d) => `“${d.title}”`).join(" and ")), 1)
            ]),
            _: 1
          })) : V("", !0)
        ])
      ], 512),
      i[2] || (i[2] = h("p", { class: "bs-muted" }, "The words are English. For a website in another language, add its own words, such as “Jetzt kaufen”.", -1))
    ], 64));
  }
}), Ro = { key: 0 }, Bo = {
  key: 0,
  class: "bs-muted"
}, Mo = { key: 0 }, Po = { class: "bs-choice" }, qo = { class: "bs-pair" }, Do = { class: "bs-pair" }, Uo = /* @__PURE__ */ B({
  __name: "browser-form",
  props: /* @__PURE__ */ gt({
    usual: {},
    adding: { type: Boolean }
  }, {
    modelValue: { required: !0 },
    modelModifiers: {}
  }),
  emits: ["update:modelValue"],
  setup(e) {
    const t = yt(e, "modelValue"), n = e, o = S(!n.adding), { root: s, place: u } = Lt(), f = (O, k, E) => O.some((G) => G.value === k) ? O : [...O, { value: k, label: E(k) }], a = (O) => O === 0 ? "Keep none" : O === 1 ? "1 day" : O === 365 ? "1 year" : `${O} days`, c = (O, k, E) => f([{ value: qe, label: E === void 0 ? "App default" : `App default (${a(E)})` }, ...O.map((G) => ({ value: G, label: a(G) }))], k, a), y = D(() => [{ value: j, label: n.usual ? `App default (${n.usual.keep_sign_ins ? "Keep up to date" : "Only when saved"})` : "App default" }, { value: "on", label: "Keep up to date" }, { value: "off", label: "Only when saved" }]), A = [{ value: "any", label: "Any website" }, { value: "only", label: "Only these" }], R = [{ value: j, label: "Laptop, 1280 × 800" }, { value: "large", label: "Large, 1920 × 1080" }, { value: "tablet", label: "Tablet, 820 × 1180" }, { value: "phone", label: "Phone, 390 × 844" }], L = [{ value: j, label: "Website default" }, { value: "light", label: "Light" }, { value: "dark", label: "Dark" }], w = ["en-US", "en-GB", "ar-EG", "cs-CZ", "da-DK", "de-DE", "el-GR", "es-ES", "es-MX", "fi-FI", "fr-FR", "he-IL", "hi-IN", "hu-HU", "id-ID", "it-IT", "ja-JP", "ko-KR", "nl-NL", "nb-NO", "pl-PL", "pt-BR", "pt-PT", "ro-RO", "ru-RU", "sv-SE", "th-TH", "tr-TR", "uk-UA", "vi-VN", "zh-CN", "zh-TW"], m = new Intl.DisplayNames(["en"], { type: "language" }), i = (O) => {
      try {
        return m.of(O) ?? O;
      } catch {
        return O;
      }
    }, d = D(() => f([{ value: j, label: "App default" }, ...w.map((O) => ({ value: O, label: i(O) }))], t.value.locale, i)), p = (O) => O.replaceAll("_", " "), v = D(() => f([{ value: j, label: "App default" }, ...["UTC", ...Intl.supportedValuesOf("timeZone")].map((O) => ({ value: O, label: p(O) }))], t.value.timezone, p));
    function q(O) {
      const k = Oe(t.value.start_url);
      t.value.limited = O === "only", !t.value.sites.length && k && (t.value.sites = [k]);
    }
    return F(() => t.value.start_url, (O, k) => {
      n.adding && t.value.sites.length === 1 && t.value.sites[0] === Oe(k) && (t.value.sites = [Oe(O)].filter(Boolean));
    }), (O, k) => (l(), g(K, null, [
      h("section", {
        ref_key: "root",
        ref: s
      }, [
        b(z, { label: "Website" }, {
          default: T(() => [
            b(De, {
              modelValue: t.value.start_url,
              "onUpdate:modelValue": k[0] || (k[0] = (E) => t.value.start_url = E),
              autocomplete: "off",
              placeholder: "shop.example"
            }, null, 8, ["modelValue"])
          ]),
          _: 1
        }),
        b(z, {
          label: e.adding ? "Name (optional)" : "Name"
        }, {
          default: T(() => [
            b(De, {
              modelValue: t.value.title,
              "onUpdate:modelValue": k[1] || (k[1] = (E) => t.value.title = E),
              autocomplete: "off",
              placeholder: e.adding ? "The name of the website" : ""
            }, null, 8, ["modelValue", "placeholder"])
          ]),
          _: 1
        }, 8, ["label"]),
        I(O.$slots, "default")
      ], 512),
      e.adding ? (l(), g("section", Ro, [
        !o.value && e.usual?.steps.length ? (l(), g("p", Bo, "Agents ask you before they order or pay. You can change each setting later.")) : V("", !0),
        b(Z, {
          variant: "ghost",
          small: "",
          class: "bs-all",
          icon: o.value ? "tabler:chevron-up" : "tabler:chevron-down",
          "aria-expanded": o.value,
          onClick: k[2] || (k[2] = (E) => o.value = !o.value)
        }, {
          default: T(() => [
            M(_(o.value ? "Fewer settings" : "More settings"), 1)
          ]),
          _: 1
        }, 8, ["icon", "aria-expanded"])
      ])) : V("", !0),
      o.value ? (l(), g(K, { key: 1 }, [
        e.usual ? (l(), g("section", Mo, [
          k[14] || (k[14] = h("h2", null, "Ask me before", -1)),
          b(No, {
            modelValue: t.value.steps,
            "onUpdate:modelValue": k[3] || (k[3] = (E) => t.value.steps = E),
            checks: e.usual.checks,
            usual: e.usual.steps
          }, null, 8, ["modelValue", "checks", "usual"])
        ])) : V("", !0),
        h("section", null, [
          k[16] || (k[16] = h("h2", null, "Agents", -1)),
          h("div", Po, [
            k[15] || (k[15] = h("span", null, "Websites they may open", -1)),
            b(At, {
              label: "Websites that agents may open",
              "model-value": t.value.limited ? "only" : "any",
              options: A,
              "onUpdate:modelValue": q
            }, null, 8, ["model-value"])
          ]),
          t.value.limited ? (l(), x(z, {
            key: 0,
            label: "Websites",
            help: "One in each line, with its subdomains. Add the one that you sign in with, such as google.com, when it is another. A change counts for the next page that opens."
          }, {
            default: T(() => [
              b(r(ye), {
                rows: "3",
                "model-value": t.value.sites.join(`
`),
                placeholder: "shop.example",
                "onUpdate:modelValue": k[4] || (k[4] = (E) => t.value.sites = String(E).split(`
`))
              }, null, 8, ["model-value"])
            ]),
            _: 1
          })) : V("", !0),
          b(z, { label: "Notes for agents" }, {
            default: T(() => [
              b(r(ye), {
                rows: "3",
                maxlength: "4000",
                modelValue: t.value.note,
                "onUpdate:modelValue": k[5] || (k[5] = (E) => t.value.note = E),
                placeholder: "My size is M. Deliver to the office. Never pick used items."
              }, null, 8, ["modelValue"])
            ]),
            _: 1
          }),
          b(Et, {
            modelValue: t.value.ask_in_inbox,
            "onUpdate:modelValue": k[6] || (k[6] = (E) => t.value.ask_in_inbox = E),
            label: "Send a card to the inbox when a page needs me"
          }, null, 8, ["modelValue"])
        ]),
        h("section", null, [
          k[17] || (k[17] = h("h2", null, "What is kept", -1)),
          h("div", qo, [
            b(z, {
              label: "Changes of the sign-in",
              help: "A website often changes its sign-in while it is used. Kept up to date, it lasts longer."
            }, {
              default: T(() => [
                b(r(H), {
                  modelValue: t.value.keep_sign_in,
                  "onUpdate:modelValue": k[7] || (k[7] = (E) => t.value.keep_sign_in = E),
                  "append-to": r(u),
                  "option-label": "label",
                  "option-value": "value",
                  "aria-label": "Changes of the sign-in",
                  options: y.value
                }, null, 8, ["modelValue", "append-to", "options"])
              ]),
              _: 1
            }),
            b(z, { label: "Days to stay signed in" }, {
              default: T(() => [
                b(r(H), {
                  modelValue: t.value.sign_in_days,
                  "onUpdate:modelValue": k[8] || (k[8] = (E) => t.value.sign_in_days = E),
                  "append-to": r(u),
                  "option-label": "label",
                  "option-value": "value",
                  "aria-label": "Keep the sign-in",
                  options: c([1, 7, 30, 90, 365], t.value.sign_in_days, e.usual?.sign_in_days)
                }, null, 8, ["modelValue", "append-to", "options"])
              ]),
              _: 1
            }),
            b(z, {
              label: "History and screenshots",
              help: !e.adding && t.value.history_days === 0 ? "Deletes the history that is there, too." : void 0
            }, {
              default: T(() => [
                b(r(H), {
                  modelValue: t.value.history_days,
                  "onUpdate:modelValue": k[9] || (k[9] = (E) => t.value.history_days = E),
                  "append-to": r(u),
                  "option-label": "label",
                  "option-value": "value",
                  "aria-label": "Keep the history",
                  options: c([0, 1, 7, 30, 90], t.value.history_days, e.usual?.history_days)
                }, null, 8, ["modelValue", "append-to", "options"])
              ]),
              _: 1
            }, 8, ["help"])
          ])
        ]),
        h("section", null, [
          k[18] || (k[18] = h("h2", null, "How pages look", -1)),
          h("div", Do, [
            b(z, { label: "Screen" }, {
              default: T(() => [
                b(r(H), {
                  modelValue: t.value.screen,
                  "onUpdate:modelValue": k[10] || (k[10] = (E) => t.value.screen = E),
                  "append-to": r(u),
                  "option-label": "label",
                  "option-value": "value",
                  "aria-label": "Screen",
                  options: R
                }, null, 8, ["modelValue", "append-to"])
              ]),
              _: 1
            }),
            b(z, { label: "Colours" }, {
              default: T(() => [
                b(r(H), {
                  modelValue: t.value.theme,
                  "onUpdate:modelValue": k[11] || (k[11] = (E) => t.value.theme = E),
                  "append-to": r(u),
                  "option-label": "label",
                  "option-value": "value",
                  "aria-label": "Colours",
                  options: L
                }, null, 8, ["modelValue", "append-to"])
              ]),
              _: 1
            }),
            b(z, { label: "Language" }, {
              default: T(() => [
                b(r(H), {
                  modelValue: t.value.locale,
                  "onUpdate:modelValue": k[12] || (k[12] = (E) => t.value.locale = E),
                  "append-to": r(u),
                  filter: "",
                  "option-label": "label",
                  "option-value": "value",
                  "aria-label": "Language",
                  options: d.value
                }, null, 8, ["modelValue", "append-to", "options"])
              ]),
              _: 1
            }),
            b(z, { label: "Time zone" }, {
              default: T(() => [
                b(r(H), {
                  modelValue: t.value.timezone,
                  "onUpdate:modelValue": k[13] || (k[13] = (E) => t.value.timezone = E),
                  "append-to": r(u),
                  filter: "",
                  "option-label": "label",
                  "option-value": "value",
                  "aria-label": "Time zone",
                  options: v.value
                }, null, 8, ["modelValue", "append-to", "options"])
              ]),
              _: 1
            })
          ])
        ])
      ], 64)) : V("", !0)
    ], 64));
  }
}), zo = /* @__PURE__ */ B({
  __name: "new-browser",
  props: {
    open: { type: Boolean }
  },
  emits: ["close", "created"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = S(re({})), u = S(re({})), f = S(), a = S(""), c = S(""), y = je();
    F(() => n.open, async (w) => {
      const m = y();
      if (w) {
        s.value = re({}), u.value = re({}), c.value = "", f.value = void 0;
        try {
          const i = await _t();
          if (!m()) return;
          u.value = re({ steps: i.steps }), s.value = { ...s.value, steps: i.steps }, f.value = i;
        } catch (i) {
          m() && (c.value = i.message);
        }
      }
    }, { immediate: !0 });
    const A = D(() => ko(s.value, !0)), R = () => !!s.value.start_url.trim() && !A.value;
    async function L(w) {
      if (!(a.value || !R())) {
        a.value = w ? "sign-in" : "create", c.value = "";
        try {
          o("created", await Bn(go(u.value, s.value)), w);
        } catch (m) {
          c.value = m.message;
        }
        a.value = "";
      }
    }
    return (w, m) => (l(), x(yo, {
      open: e.open,
      title: "New browser",
      icon: "tabler:browser-plus",
      onClose: m[3] || (m[3] = (i) => o("close"))
    }, {
      footer: T(() => [
        c.value || A.value ? (l(), x(Fe, {
          key: 0,
          tone: "error",
          class: "bs-problem"
        }, {
          default: T(() => [
            M(_(c.value || A.value), 1)
          ]),
          _: 1
        })) : V("", !0),
        b(Z, {
          variant: "ghost",
          loading: a.value === "create",
          disabled: !R() || a.value === "sign-in",
          onClick: m[2] || (m[2] = (i) => L(!1))
        }, {
          default: T(() => [...m[4] || (m[4] = [
            M("Create only", -1)
          ])]),
          _: 1
        }, 8, ["loading", "disabled"]),
        b(Z, {
          loading: a.value === "sign-in",
          disabled: !R() || a.value === "create",
          type: "submit",
          form: "bs-new"
        }, {
          default: T(() => [...m[5] || (m[5] = [
            M("Create and sign in", -1)
          ])]),
          _: 1
        }, 8, ["loading", "disabled"])
      ]),
      default: T(() => [
        h("form", {
          id: "bs-new",
          class: "bs-form",
          onSubmit: m[1] || (m[1] = ne((i) => L(!0), ["prevent"]))
        }, [
          b(Uo, {
            modelValue: s.value,
            "onUpdate:modelValue": m[0] || (m[0] = (i) => s.value = i),
            adding: "",
            usual: f.value
          }, null, 8, ["modelValue", "usual"])
        ], 32)
      ]),
      _: 1
    }, 8, ["open"]));
  }
}), Io = {
  class: "bs-needs",
  "aria-label": "Needs you"
}, Ko = { class: "bs-line" }, Wo = ["title"], jo = { class: "bs-time" }, Ho = /* @__PURE__ */ B({
  __name: "requests",
  props: {
    requests: {},
    now: {},
    named: { type: Boolean }
  },
  emits: ["take"],
  setup(e, { emit: t }) {
    const n = t;
    return (o, s) => (l(), g("section", Io, [
      h("ul", null, [
        (l(!0), g(K, null, ee(e.requests, (u) => (l(), g("li", {
          key: u.handoff_id,
          class: "bs-need"
        }, [
          b(r(P), {
            icon: "tabler:user-question",
            "aria-hidden": "true"
          }),
          h("span", Ko, [
            h("strong", null, _(r(Gn)(u)), 1),
            h("span", {
              class: "bs-sub",
              title: r(ct)(u)
            }, _([e.named && u.title, r(ct)(u)].filter(Boolean).join(": ")), 9, Wo)
          ]),
          h("span", jo, _(r(Qn)(u.expires_at, e.now)), 1),
          b(Z, {
            small: "",
            onClick: (f) => n("take", u)
          }, {
            default: T(() => [...s[0] || (s[0] = [
              M("Open", -1)
            ])]),
            _: 1
          }, 8, ["onClick"])
        ]))), 128))
      ])
    ]));
  }
}), Fo = { class: "bs-page" }, Go = { class: "bs-head" }, Yo = { class: "bs-head-id" }, Jo = { class: "bs-head-ico" }, Xo = { class: "bs-scroll" }, J = "*", Qo = /* @__PURE__ */ B({
  __name: "home",
  props: {
    browsers: {},
    requests: {},
    now: {},
    opening: {},
    history: { type: Boolean }
  },
  emits: ["tab", "show", "take", "run", "act", "created"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = S(""), u = S(J), f = S(J), a = S(!1), c = D(() => [{ value: "browsers", label: "Browsers", count: n.browsers.length }, { value: "history", label: "History" }]), y = [
      { value: J, label: "All browsers" },
      { value: "in", label: "Signed in" },
      { value: "out", label: "Not signed in" },
      { value: "mine", label: "My browsers" },
      { value: "shared", label: "Shared with me" }
    ], A = D(() => [{ value: J, label: "All browsers" }, ...n.browsers.map((d) => ({ value: d.session, label: d.title }))]), R = D({ get: () => n.browsers.some((d) => d.session === f.value) ? f.value : J, set: (d) => {
      f.value = d;
    } }), L = { in: (d) => d.signed_in, out: (d) => !d.signed_in, mine: (d) => d.owner, shared: (d) => !d.owner }, w = D(() => {
      const d = s.value.trim().toLowerCase();
      return n.browsers.filter((p) => (L[u.value]?.(p) ?? !0) && `${p.title} ${p.site}`.toLowerCase().includes(d)).sort((p, v) => +!!v.waiting - +!!p.waiting);
    }), m = D(() => !!(s.value.trim() || u.value !== J));
    function i() {
      s.value = "", u.value = J;
    }
    return (d, p) => (l(), g("div", Fo, [
      h("header", Go, [
        h("span", Yo, [
          h("span", Jo, [
            b(r(P), {
              icon: "tabler:browser",
              "aria-hidden": "true"
            })
          ]),
          p[12] || (p[12] = h("h1", null, "Browser", -1))
        ]),
        b(At, {
          "model-value": e.history ? "history" : "browsers",
          label: "Show",
          options: c.value,
          "onUpdate:modelValue": p[0] || (p[0] = (v) => o("tab", v))
        }, null, 8, ["model-value", "options"]),
        b(ks, {
          modelValue: s.value,
          "onUpdate:modelValue": p[1] || (p[1] = (v) => s.value = v),
          class: "bs-search",
          placeholder: e.history ? "Search history" : "Search browsers"
        }, null, 8, ["modelValue", "placeholder"]),
        e.history ? (l(), x(r(H), {
          key: 0,
          modelValue: R.value,
          "onUpdate:modelValue": p[2] || (p[2] = (v) => R.value = v),
          "append-to": "self",
          "option-label": "label",
          "option-value": "value",
          "aria-label": "Browser",
          options: A.value
        }, null, 8, ["modelValue", "options"])) : (l(), x(r(H), {
          key: 1,
          modelValue: u.value,
          "onUpdate:modelValue": p[3] || (p[3] = (v) => u.value = v),
          "append-to": "self",
          "option-label": "label",
          "option-value": "value",
          "aria-label": "Filter",
          options: y
        }, null, 8, ["modelValue"])),
        b(Z, {
          icon: "tabler:plus",
          class: "bs-end",
          onClick: p[4] || (p[4] = (v) => a.value = !0)
        }, {
          default: T(() => [...p[13] || (p[13] = [
            M("New browser", -1)
          ])]),
          _: 1
        })
      ]),
      h("div", Xo, [
        e.requests.length ? (l(), x(Ho, {
          key: 0,
          requests: e.requests,
          now: e.now,
          named: "",
          onTake: p[5] || (p[5] = (v) => o("take", v))
        }, null, 8, ["requests", "now"])) : V("", !0),
        e.history ? (l(), x(po, {
          key: 1,
          browsers: e.browsers,
          requests: e.requests,
          query: s.value,
          session: R.value === J ? "" : R.value,
          onRun: p[6] || (p[6] = (v) => o("run", v))
        }, null, 8, ["browsers", "requests", "query", "session"])) : (l(), x(Hs, {
          key: 2,
          browsers: w.value,
          filtered: m.value,
          now: e.now,
          opening: e.opening,
          onShow: p[7] || (p[7] = (v) => o("show", v)),
          onAct: p[8] || (p[8] = (v, q) => o("act", v, q)),
          onNew: p[9] || (p[9] = (v) => a.value = !0),
          onClear: i
        }, null, 8, ["browsers", "filtered", "now", "opening"]))
      ]),
      b(zo, {
        open: a.value,
        onClose: p[10] || (p[10] = (v) => a.value = !1),
        onCreated: p[11] || (p[11] = (v, q) => {
          a.value = !1, o("created", v, q);
        })
      }, null, 8, ["open"])
    ]));
  }
}), Zo = { class: "bs is-card" }, ea = /* @__PURE__ */ B({
  __name: "card",
  props: {
    card: {},
    requests: {},
    loaded: { type: Boolean },
    error: {}
  },
  setup(e) {
    const t = ve(() => import("./viewer-B-8AAzUH.js")), n = e, o = S(null), s = S(""), u = S("");
    let f = !1;
    F(() => [n.loaded, n.requests], async () => {
      if (!(!n.loaded || n.error || o.value || f) && (o.value = n.requests.find((c) => c.handoff_id === n.card.handoff_id) ?? null, !o.value)) {
        f = !0;
        try {
          const c = await zn(n.card);
          s.value = c.other ? "This page waits for another person." : Jn(c.outcome);
        } catch (c) {
          f = !1, u.value = c.message;
        }
      }
    }, { immediate: !0 });
    function a(c) {
      f = !0, s.value = Be(c, o.value?.own), o.value = null;
    }
    return (c, y) => (l(), g("div", Zo, [
      o.value ? (l(), x(r(t), {
        key: 0,
        handoff: o.value,
        card: "",
        onOver: a
      }, null, 8, ["handoff"])) : (l(), x(Fe, {
        key: 1,
        tone: !s.value && (u.value || e.error) ? "error" : void 0
      }, {
        default: T(() => [
          M(_(s.value || u.value || e.error || "Loading…"), 1)
        ]),
        _: 1
      }, 8, ["tone"]))
    ]));
  }
}), ta = /* @__PURE__ */ B({
  __name: "share",
  props: {
    id: {},
    title: {}
  },
  emits: ["close"],
  setup(e, { emit: t }) {
    const n = e, o = t, s = S(null), u = S("");
    return de(async () => {
      try {
        await Jt("kickside-share", { timeoutMs: 8e3 });
      } catch {
        u.value = "The Share window did not load. Try again later.";
        return;
      }
      const f = encodeURIComponent(n.id), a = document.createElement("kickside-share");
      a.setAttribute("config", JSON.stringify({ resource_id: n.id, title: n.title, access_url: `/api/v1/component-access/grants/${f}`, share_url: `/api/v1/component-access/share/${f}` })), a.style.display = "block", a.addEventListener("close", () => o("close")), s.value?.appendChild(a);
    }), (f, a) => (l(), g("div", {
      ref_key: "place",
      ref: s
    }, [
      u.value ? (l(), x(he, {
        key: 0,
        severity: "danger",
        class: "bs-notice",
        onDismiss: a[0] || (a[0] = (c) => o("close"))
      }, {
        default: T(() => [
          M(_(u.value), 1)
        ]),
        _: 1
      })) : V("", !0)
    ], 512));
  }
}), na = {
  key: 1,
  class: "bs"
}, sa = /* @__PURE__ */ B({
  __name: "browser",
  setup(e) {
    const t = ve(() => import("./detail-D_j2calH.js")), n = ve(() => import("./run-IBy4quEg.js")), o = ve(() => import("./viewer-B-8AAzUH.js")), s = Gt(), u = Yt(), f = cs(s.value.dataMeta), { browsers: a, requests: c, loaded: y, error: A, now: R, refresh: L } = ys(), w = S(rt(s.value.route || s.value.componentId)), m = S(""), i = S(""), d = S(""), p = S(null), v = S(null), q = S(!1), O = D(() => {
      const $ = w.value;
      return $.at === "browser" ? a.value.find((C) => C.browser_id === $.id) : void 0;
    }), k = D(() => {
      const $ = w.value;
      return $.at === "request" ? c.value.find((C) => C.handoff_id === $.id) : void 0;
    });
    F(() => s.value.route, ($) => {
      w.value = rt($);
    }), F(() => ut(w.value), () => {
      m.value = i.value = "";
    });
    const E = S({ at: "history" }), G = S(!1);
    function U($) {
      if (G.value) {
        v.value = { title: "Leave without saving?", label: "Leave", icon: "tabler:alert-triangle", danger: !0, text: "What you changed in the settings is not saved.", run: () => {
          G.value = !1, U($);
        } };
        return;
      }
      $.at === "run" && w.value.at !== "run" && (E.value = w.value), w.value = $, u("navigate", { path: ut($) });
    }
    const Ge = ($) => U({ at: "browser", id: $ }), Ce = ($) => U({ at: "request", id: $.handoff_id });
    async function _e($, C = !1) {
      if (!d.value) {
        d.value = $.browser_id, m.value = "";
        try {
          const N = { ...await Dn($.browser_id, C), browser_id: $.browser_id, title: $.title };
          c.value = [...c.value.filter((Se) => Se.handoff_id !== N.handoff_id), N], Ce(N), L();
        } catch (N) {
          m.value = fs(N);
        }
        d.value = "";
      }
    }
    function Nt($, C) {
      a.value = [...a.value, $], Ge($.browser_id), C && $.start_url && _e($);
    }
    const Ye = {
      open: ($) => void _e($),
      "sign-in-again": ($) => void _e($, !0),
      settings: ($) => U({ at: "browser", id: $.browser_id, settings: !0 }),
      share: ($) => {
        v.value = {
          title: `Share ${$.title}?`,
          label: "Choose people",
          icon: "tabler:share",
          danger: !1,
          run: () => {
            p.value = $;
          },
          text: `Read shows its history, with pictures. Write lets them and their agents use it, signed in as ${$.owner ? "you" : "its owner"}${$.site ? ` on ${$.site}` : ""}. Admin lets them change its settings, also what it asks you before, and share it with others. Give Read together with each of the others. Nobody sees your password.`
        };
      },
      "sign-out": ($) => {
        v.value = {
          title: "Delete this sign-in?",
          label: "Delete sign-in",
          icon: "tabler:logout",
          danger: !0,
          run: async () => {
            await Pn($.browser_id);
          },
          text: "Agents can no longer go on as you. To end it on the website too, sign out there."
        };
      },
      delete: ($) => {
        v.value = {
          title: `Delete ${$.title}?`,
          label: "Delete browser",
          icon: "tabler:trash",
          danger: !0,
          text: "Its sign-in and its history are deleted, for each person who uses it.",
          run: async () => {
            await Mn($.browser_id), G.value = !1, a.value = a.value.filter((C) => C.browser_id !== $.browser_id), U({ at: "browsers" });
          }
        };
      }
    };
    function Rt($) {
      v.value = {
        title: "Delete this history?",
        label: "Delete",
        icon: "tabler:trash",
        danger: !0,
        text: "Its steps and pictures are deleted.",
        run: async () => {
          await jn($), U(E.value);
        }
      };
    }
    async function Bt() {
      q.value = !0, m.value = "";
      try {
        await v.value?.run(), L();
      } catch ($) {
        m.value = $.message;
      }
      q.value = !1, v.value = null;
    }
    async function Je($) {
      const { browser_id: C, own: N } = k.value ?? {};
      U(C ? { at: "browser", id: C } : { at: "browsers" }), L(), await se(), $ === "ended" ? m.value = Be($) : $ && (i.value = Be($, N));
    }
    return ($, C) => r(f) ? (l(), x(ea, {
      key: 0,
      card: r(f),
      requests: r(c),
      loaded: r(y),
      error: r(A)
    }, null, 8, ["card", "requests", "loaded", "error"])) : (l(), g("div", na, [
      i.value ? (l(), x(he, {
        key: 0,
        severity: "success",
        class: "bs-notice",
        onDismiss: C[0] || (C[0] = (N) => i.value = "")
      }, {
        default: T(() => [
          M(_(i.value), 1)
        ]),
        _: 1
      })) : V("", !0),
      m.value ? (l(), x(he, {
        key: 1,
        severity: "danger",
        class: "bs-notice",
        onDismiss: C[1] || (C[1] = (N) => m.value = "")
      }, {
        default: T(() => [
          M(_(m.value), 1)
        ]),
        _: 1
      })) : V("", !0),
      r(A) && r(a).length ? (l(), x(he, {
        key: 2,
        severity: "danger",
        class: "bs-notice"
      }, {
        default: T(() => [
          M("The list could not be brought up to date. " + _(r(A)), 1)
        ]),
        _: 1
      })) : V("", !0),
      r(y) ? r(A) && !r(a).length ? (l(), x(X, {
        key: 4,
        icon: "tabler:plug-connected-x",
        tone: "error",
        title: "The browsers could not be loaded",
        hint: r(A),
        cta: "Try again",
        onCta: r(L)
      }, null, 8, ["hint", "onCta"])) : k.value ? (l(), x(r(o), {
        key: k.value.handoff_id,
        handoff: k.value,
        card: !1,
        onOver: Je,
        onBack: C[2] || (C[2] = (N) => Je())
      }, null, 8, ["handoff"])) : w.value.at === "request" ? (l(), x(X, {
        key: 6,
        icon: "tabler:circle-check",
        title: "This page no longer waits for you",
        cta: "All browsers",
        onCta: C[3] || (C[3] = (N) => U({ at: "browsers" }))
      })) : w.value.at === "run" ? (l(), x(r(n), {
        id: w.value.id,
        key: w.value.id,
        onBack: C[4] || (C[4] = (N) => U(E.value)),
        onRemove: C[5] || (C[5] = (N) => Rt(w.value.id))
      }, null, 8, ["id"])) : w.value.at === "browser" && O.value ? (l(), x(r(t), {
        key: O.value.browser_id,
        browser: O.value,
        requests: r(c).filter((N) => N.browser_id === O.value.browser_id),
        now: r(R),
        opening: d.value === O.value.browser_id,
        settings: !!w.value.settings,
        onBack: C[6] || (C[6] = (N) => U({ at: "browsers" })),
        onTab: C[7] || (C[7] = (N) => U({ at: "browser", id: O.value.browser_id, settings: N })),
        onAct: C[8] || (C[8] = (N) => Ye[N](O.value)),
        onTake: Ce,
        onRun: C[9] || (C[9] = (N) => U({ at: "run", id: N })),
        onChanged: r(L),
        onUnsaved: C[10] || (C[10] = (N) => G.value = N)
      }, null, 8, ["browser", "requests", "now", "opening", "settings", "onChanged"])) : w.value.at === "browser" ? (l(), x(X, {
        key: 9,
        icon: "tabler:browser-x",
        title: "This browser is not there",
        hint: "It was deleted, or nobody shares it with you.",
        cta: "All browsers",
        onCta: C[11] || (C[11] = (N) => U({ at: "browsers" }))
      })) : (l(), x(Qo, {
        key: 10,
        browsers: r(a),
        requests: r(c),
        now: r(R),
        opening: d.value,
        history: w.value.at === "history",
        onTab: C[12] || (C[12] = (N) => U({ at: N })),
        onShow: Ge,
        onTake: Ce,
        onRun: C[13] || (C[13] = (N) => U({ at: "run", id: N })),
        onAct: C[14] || (C[14] = (N, Se) => Ye[N](Se)),
        onCreated: Nt
      }, null, 8, ["browsers", "requests", "now", "opening", "history"])) : (l(), x(Ct, {
        key: 3,
        label: "Loading browsers"
      })),
      v.value ? (l(), x(Tn, {
        key: 11,
        open: "",
        title: v.value.title,
        icon: v.value.icon,
        danger: v.value.danger,
        busy: q.value,
        "confirm-label": v.value.label,
        onConfirm: Bt,
        onCancel: C[15] || (C[15] = (N) => v.value = null)
      }, {
        default: T(() => [
          M(_(v.value.text), 1)
        ]),
        _: 1
      }, 8, ["title", "icon", "danger", "busy", "confirm-label"])) : V("", !0),
      p.value ? (l(), x(ta, {
        key: 12,
        id: p.value.browser_id,
        title: p.value.title,
        onClose: C[16] || (C[16] = (N) => {
          p.value = null, r(L)();
        })
      }, null, 8, ["id", "title"])) : V("", !0)
    ]));
  }
}), oa = { rootComponent: sa, plugins: [pn] }, Va = /* @__PURE__ */ Object.freeze(/* @__PURE__ */ Object.defineProperty({
  __proto__: null,
  mountConfig: oa
}, Symbol.toStringTag, { value: "Module" }));
export {
  us as A,
  Vt as B,
  Pe as C,
  es as D,
  Ta as E,
  _a as F,
  Vs as G,
  je as H,
  wa as I,
  $a as J,
  Gn as K,
  Qn as L,
  Et as M,
  ka as N,
  ga as O,
  xa as P,
  Ca as Q,
  fs as R,
  Va as S,
  Uo as _,
  z as a,
  De as b,
  go as c,
  Fe as d,
  Z as e,
  re as f,
  ba as g,
  _t as h,
  Js as i,
  vt as j,
  Zn as k,
  ds as l,
  ko as m,
  Hn as n,
  Me as o,
  Q as p,
  He as q,
  Bs as r,
  Sa as s,
  Ho as t,
  ya as u,
  Ct as v,
  X as w,
  lo as x,
  Ss as y,
  os as z
};
