import { defineComponent as j, ref as u, onMounted as ne, nextTick as me, withDirectives as ze, openBlock as i, createElementBlock as b, unref as N, isRef as tt, normalizeStyle as Y, Fragment as U, renderList as ae, toDisplayString as C, vModelSelect as at, watch as Ue, onUnmounted as Ye, createElementVNode as x, createTextVNode as M, createCommentVNode as p, withKeys as Ae, withModifiers as I, vModelDynamic as nt, createVNode as K, withCtx as S, computed as F, normalizeClass as he, createBlock as O } from "vue";
import { c as lt } from "./wc-runtime-eiYJy6c2.js";
import { Icon as Le } from "@iconify/vue";
import { I as st, H as ot, e as E, J as it, o as Be, K as ut, L as rt, M as dt, d as Ne, b as ft, N as ct, O as vt, P as ht, Q as mt, R as Ke } from "./lazy-mount-D3k2vllC.js";
const pt = /* @__PURE__ */ new Set(["combobox", "searchbox", "spinbutton", "textbox"]), bt = {
  checkbox: "checkbox",
  combobox: "list",
  link: "link",
  listbox: "list",
  menuitem: "menu",
  menuitemcheckbox: "menu",
  menuitemradio: "menu",
  radio: "choice",
  searchbox: "field",
  slider: "slider",
  spinbutton: "field",
  switch: "switch",
  tab: "tab",
  textbox: "field"
}, yt = (l) => pt.has(l.role), Ve = (l) => l.name || "No name";
function Re(l) {
  const a = l.checked || l.selected, s = ["checkbox", "menuitemcheckbox", "menuitemradio", "radio", "switch"].includes(l.role);
  return [bt[l.role], a ? "on" : s && "off", l.expanded && "open", l.filled && "filled"].filter(Boolean).join(", ");
}
const kt = /^(Enter|Tab|Escape|Backspace|Delete|Insert|Home|End|PageUp|PageDown|Arrow(Up|Down|Left|Right)|F([1-57-9]|1[0-2]))$/;
function gt(l) {
  if (l.isComposing) return null;
  const a = l.ctrlKey || l.metaKey;
  return kt.test(l.key) ? `${a ? "ControlOrMeta+" : ""}${l.altKey ? "Alt+" : ""}${l.shiftKey ? "Shift+" : ""}${l.key}` : l.key === " " && !a && !l.altKey ? "Space" : a && !l.altKey && /^[a-z]$/i.test(l.key) && l.key.toLowerCase() !== "v" ? `ControlOrMeta+${l.shiftKey ? "Shift+" : ""}${l.key.toLowerCase()}` : null;
}
const wt = 250, xt = 6, $t = ["left", "middle", "right"];
function Ct(l, a, s) {
  if (!a.width || !a.height) return null;
  const c = (l.x - a.left) / a.width, e = (l.y - a.top) / a.height;
  return c < 0 || e < 0 || c > 1 || e > 1 ? null : { x: Math.min(Math.round(c * s.width), s.width - 1), y: Math.min(Math.round(e * s.height), s.height - 1) };
}
class Mt {
  constructor(a) {
    this.add = a;
  }
  from = null;
  last = { x: 0, y: 0 };
  state = "up";
  button = "left";
  timer;
  // The end of the press before can be lost, for example when the picture goes away under it. A new press ends it.
  down(a, s) {
    this.cancel(), this.from = a, this.last = a, this.button = $t[s] ?? "left", this.state = "pressed", this.timer = setTimeout(() => this.hold(), wt);
  }
  hold() {
    clearTimeout(this.timer), !(this.state !== "pressed" || !this.from) && (this.state = "held", this.add({ kind: "move", ...this.from }), this.add({ kind: "down", button: this.button }));
  }
  move(a, s) {
    if (this.state === "up") {
      s || this.add({ kind: "move", ...a });
      return;
    }
    if (this.state === "pressed") {
      if (Math.hypot(a.x - this.last.x, a.y - this.last.y) < xt) return;
      s ? (clearTimeout(this.timer), this.state = "scrolling") : this.hold();
    }
    this.state === "scrolling" ? this.add({ kind: "scroll", dx: this.last.x - a.x, dy: this.last.y - a.y }) : this.add({ kind: "move", ...a }), this.last = a;
  }
  up(a) {
    clearTimeout(this.timer), this.state === "pressed" && this.from && this.add({ kind: "click", ...this.from, button: this.button, count: Math.min(Math.max(a, 1), 3) }), this.state === "held" && this.add({ kind: "up", button: this.button }), this.state = "up";
  }
  // The browser of the person took the pointer over, for example to move the enlarged picture.
  cancel() {
    clearTimeout(this.timer), this.state === "held" && this.add({ kind: "up", button: this.button }), this.state = "up";
  }
}
const X = 4096, Tt = 1e4, St = 400, Ot = 2e3, Dt = 200;
function Et(l) {
  if (l.kind !== "move" || !l.path) return l;
  const a = l.path.at(-1).ms - Dt, s = l.path.filter((c) => c.ms >= a);
  return { ...l, path: s.map((c) => ({ ...c, ms: c.ms - s[0].ms })) };
}
const Fe = (l) => Math.abs(l) <= Tt;
class Pt {
  // send takes one input to the server. idle runs when the queue is empty. failed gets the error, and the inputs that wait are dropped:
  // they were meant for a page that did not get the one before them.
  constructor(a, s, c) {
    this.send = a, this.idle = s, this.failed = c;
  }
  // The time of the first point of the last move that waits.
  from = 0;
  waiting = [];
  running = !1;
  held = !1;
  ends = [];
  get busy() {
    return this.running;
  }
  add(a, s) {
    if (a.kind === "type" && a.text.length > X) {
      const r = /[\uD800-\uDBFF]/.test(a.text[X - 1]) ? X - 1 : X;
      this.add({ kind: "type", text: a.text.slice(0, r) }, s), this.add({ kind: "type", text: a.text.slice(r) }, s);
      return;
    }
    const c = this.waiting.at(-1), e = c?.tab === s ? c?.input : void 0, f = performance.now(), h = (r) => {
      this.waiting[this.waiting.length - 1] = { input: r, tab: s };
    };
    if (e?.kind === "move" && a.kind === "move" && (e.path?.length ?? 0) < St && f - this.from < Ot) {
      const r = e.path ?? [{ x: e.x, y: e.y, ms: 0 }];
      h({ ...a, path: [...r, { x: a.x, y: a.y, ms: Math.round(f - this.from) }] });
    } else e?.kind === "scroll" && a.kind === "scroll" && Fe(e.dx + a.dx) && Fe(e.dy + a.dy) ? h({ kind: "scroll", dx: e.dx + a.dx, dy: e.dy + a.dy }) : e?.kind === "type" && a.kind === "type" && e.text.length + a.text.length <= X ? h({ kind: "type", text: e.text + a.text }) : (a.kind === "down" && (this.held = !0), a.kind === "up" && (this.held = !1), a.kind === "move" ? this.from = f : e && !this.held && a.kind !== "up" && h(Et(e)), this.waiting.push({ input: a, tab: s }));
    this.running || this.run();
  }
  clear() {
    this.waiting = [];
  }
  // settled waits until no input is on its way. It is false when one of them did not arrive.
  settled() {
    return this.running ? new Promise((a) => this.ends.push(a)) : Promise.resolve(!0);
  }
  async run() {
    this.running = !0;
    let a = !0;
    try {
      for (let s = this.waiting.shift(); s; s = this.waiting.shift()) await this.send(s.input, s.tab);
    } catch (s) {
      a = !1, this.waiting = [], this.failed(s);
    }
    this.running = !1;
    for (const s of this.ends.splice(0)) s(a);
    this.idle();
  }
}
const Ie = 160;
function Lt({ data: l, width: a, height: s }, c) {
  const e = Math.round(a * c);
  if (e >= a) return 0;
  const f = new Array(a).fill(0);
  for (let v = 0; v < s; v++) for (let d = 0; d < a - 1; d++) {
    const T = (v * a + d) * 4;
    for (let g = 0; g < 3; g++) f[d] += Math.abs(l[T + g] - l[T + g + 4]);
  }
  const h = (v) => f.slice(v, v + e).reduce((d, T) => d + T, 0), r = Math.round((a - e) / 2), $ = f.slice(0, a - e + 1).map((v, d) => h(d)), m = Math.max(...$);
  if (m <= h(r) * 2) return r / a;
  const k = $.indexOf(m);
  let y = k;
  for (; $[y + 1] === m; ) y++;
  return (k + y) / 2 / a;
}
function Bt(l) {
  if (!l.naturalWidth) return null;
  const a = document.createElement("canvas");
  a.width = Ie, a.height = Math.max(1, Math.round(Ie * l.naturalHeight / l.naturalWidth));
  const s = a.getContext("2d");
  return s ? (s.drawImage(l, 0, 0, a.width, a.height), s.getImageData(0, 0, a.width, a.height)) : null;
}
function pe(l, a, s, c) {
  const e = l.getBoundingClientRect(), f = l.parentElement, h = s.clientWidth / c, r = ($, m, k) => `${Math.max(0, Math.min($, k - m))}px`;
  return {
    left: r(s.offsetLeft + a.x * h, e.width, f.clientWidth + f.scrollLeft),
    top: r(s.offsetTop + (a.y + a.height) * h, e.height, f.clientHeight + f.scrollTop)
  };
}
const Nt = ["size"], Kt = ["value", "disabled"], Vt = 12, Rt = /* @__PURE__ */ j({
  __name: "page-choice",
  props: {
    options: {},
    box: {},
    picture: {},
    width: {}
  },
  emits: ["choose"],
  setup(l, { emit: a }) {
    const s = l, c = a, e = u(null), f = u(s.options.find((y) => y.selected)?.index), h = u({ visibility: "hidden" });
    let r = !1, $ = !1;
    function m(y) {
      $ || ($ = !0, c("choose", y));
    }
    function k(y) {
      r = !0, !(y.key !== "Enter" && y.key !== "Escape" && y.key !== "Tab") && (y.preventDefault(), y.stopPropagation(), m(y.key === "Enter" ? f.value : void 0));
    }
    return ne(async () => {
      h.value = pe(e.value, s.box, s.picture, s.width), await me(), e.value?.focus({ preventScroll: !0 });
    }), (y, v) => ze((i(), b("select", {
      ref_key: "list",
      ref: e,
      "onUpdate:modelValue": v[0] || (v[0] = (d) => f.value = d),
      class: "bv-choice",
      "aria-label": "Choose",
      size: Math.max(2, Math.min(Vt, l.options.length)),
      style: Y(h.value),
      onPointerdown: v[1] || (v[1] = (d) => tt(r) ? r.value = !1 : r = !1),
      onKeydown: k,
      onChange: v[2] || (v[2] = (d) => N(r) || m(f.value)),
      onClick: v[3] || (v[3] = (d) => d.target.localName === "option" && m(f.value))
    }, [
      (i(!0), b(U, null, ae(l.options, (d) => (i(), b("option", {
        key: d.index,
        value: d.index,
        disabled: d.disabled
      }, C(d.name || "No name"), 9, Kt))), 128))
    ], 44, Nt)), [
      [at, f.value]
    ]);
  }
}), Ft = {
  class: "bv-list",
  "aria-label": "Buttons and fields of the page"
}, It = {
  class: "bs-muted",
  role: "status"
}, Wt = ["disabled", "title", "onClick"], _t = {
  key: 0,
  class: "bs-muted"
}, We = 1e3, zt = /* @__PURE__ */ j({
  __name: "page-controls",
  props: {
    handoff: {},
    tab: {},
    picture: {},
    taken: {}
  },
  emits: ["press"],
  setup(l, { emit: a }) {
    const s = l, c = a, e = u([]), f = u(!1), h = u(!1), r = u(""), $ = u(""), m = ot();
    let k, y = -We;
    function v(g) {
      const w = g.length;
      return w < 2 ? w ? "1 button or field" : "No buttons and no fields" : g.some((P) => P.role === "link") ? `${w} buttons, fields and links` : `${w} buttons and fields`;
    }
    const d = (g) => g.map((w) => `${w.role} ${w.name}`).join(`
`);
    async function T() {
      k = void 0, y = performance.now();
      const g = m();
      try {
        const w = await st(s.handoff, s.tab);
        if (!g()) return;
        (!h.value || d(w.controls) !== d(e.value)) && ($.value = v(w.controls)), e.value = w.controls, f.value = w.more, r.value = "";
      } catch (w) {
        g() && (r.value = w.message);
      }
      g() && (h.value = !0);
    }
    return Ue(() => [s.picture, s.taken, s.tab], () => {
      k ??= setTimeout(() => void T(), Math.max(0, y + We - performance.now()));
    }, { immediate: !0 }), Ye(() => {
      m(), clearTimeout(k);
    }), (g, w) => (i(), b("section", Ft, [
      x("p", It, C(r.value || (h.value ? `${$.value}${f.value ? ", and the page has more" : ""}` : "Reading the page…")), 1),
      x("ul", null, [
        (i(!0), b(U, null, ae(e.value, (P) => (i(), b("li", {
          key: P.ref
        }, [
          x("button", {
            type: "button",
            class: "bv-control",
            disabled: P.disabled,
            title: N(Ve)(P),
            onClick: (A) => c("press", P)
          }, [
            x("span", null, C(N(Ve)(P)), 1),
            w[0] || (w[0] = M(" ", -1)),
            N(Re)(P) ? (i(), b("span", _t, C(N(Re)(P)), 1)) : p("", !0)
          ], 8, Wt)
        ]))), 128))
      ])
    ]));
  }
}), Ut = ["type", "min", "max", "step", "aria-label"], Yt = /* @__PURE__ */ j({
  __name: "page-field",
  props: {
    field: {},
    box: {},
    picture: {},
    width: {}
  },
  emits: ["choose"],
  setup(l, { emit: a }) {
    const s = l, c = a, e = { date: "Date", time: "Time", month: "Month", week: "Week", "datetime-local": "Date and time", color: "Color" }, f = u(null), h = u(null), r = u(s.field.value), $ = u({ visibility: "hidden" });
    return ne(async () => {
      $.value = pe(f.value, s.box, s.picture, s.width), await me(), h.value?.focus({ preventScroll: !0 });
    }), (m, k) => (i(), b("form", {
      ref_key: "form",
      ref: f,
      class: "bv-choice bv-field",
      style: Y($.value),
      onSubmit: k[1] || (k[1] = I((y) => c("choose", r.value), ["prevent"])),
      onKeydown: k[2] || (k[2] = Ae(I((y) => c("choose"), ["prevent"]), ["esc"]))
    }, [
      ze(x("input", {
        ref_key: "input",
        ref: h,
        "onUpdate:modelValue": k[0] || (k[0] = (y) => r.value = y),
        type: l.field.type,
        min: l.field.min,
        max: l.field.max,
        step: l.field.step,
        "aria-label": e[l.field.type] ?? "Value"
      }, null, 8, Ut), [
        [nt, r.value]
      ]),
      K(E, {
        type: "submit",
        small: ""
      }, {
        default: S(() => [...k[3] || (k[3] = [
          M("OK", -1)
        ])]),
        _: 1
      })
    ], 36));
  }
}), At = ["multiple", "accept", "disabled"], Ht = {
  key: 0,
  class: "bv-warn",
  role: "alert"
}, qt = { class: "bv-buttons" }, Xt = 20 * 1024 * 1024, _e = 20, jt = /* @__PURE__ */ j({
  __name: "page-files",
  props: {
    file: {},
    handoff: {},
    box: {},
    picture: {},
    width: {}
  },
  emits: ["choose"],
  setup(l, { emit: a }) {
    const s = l, c = a, e = u(null), f = u([]), h = u(0), r = u(!1), $ = u(""), m = u({ visibility: "hidden" });
    function k(v) {
      f.value = [...v.target.files ?? []], h.value = 0;
      const d = f.value.reduce((T, g) => T + g.size, 0);
      $.value = f.value.length > _e ? `Choose at most ${_e} files.` : d > Xt ? "Choose files of at most 20 MB together." : "";
    }
    async function y() {
      r.value = !0, $.value = "";
      const v = f.value.reduce((g, w) => g + w.size, 0) || 1, d = `${Date.now()}`;
      let T = 0;
      try {
        for (const g of f.value)
          await it(s.handoff, g, d, (w) => {
            h.value = Math.floor((T + w) / v * 100);
          }), T += g.size;
        c("choose", !0);
      } catch (g) {
        $.value = g.message;
      }
      r.value = !1;
    }
    return ne(() => {
      m.value = pe(e.value, s.box ?? { x: s.width * 0.35, y: 80, height: 0 }, s.picture, s.width);
    }), (v, d) => (i(), b("form", {
      ref_key: "form",
      ref: e,
      class: "bv-choice bv-files",
      "aria-label": "The website asks for a file",
      style: Y(m.value),
      onSubmit: I(y, ["prevent"]),
      onKeydown: d[1] || (d[1] = Ae(I((T) => c("choose", !1), ["prevent"]), ["esc"]))
    }, [
      x("strong", null, C(l.file.multiple ? "The website asks for files" : "The website asks for a file"), 1),
      x("input", {
        type: "file",
        multiple: l.file.multiple,
        accept: l.file.accept,
        disabled: r.value,
        "aria-label": "From your device",
        onChange: k
      }, null, 40, At),
      $.value ? (i(), b("p", Ht, C($.value), 1)) : p("", !0),
      x("div", qt, [
        K(E, {
          variant: "ghost",
          small: "",
          disabled: r.value,
          onClick: d[0] || (d[0] = (T) => c("choose", !1))
        }, {
          default: S(() => [...d[2] || (d[2] = [
            M("Cancel", -1)
          ])]),
          _: 1
        }, 8, ["disabled"]),
        K(E, {
          type: "submit",
          small: "",
          disabled: !f.value.length || !!$.value && !h.value,
          loading: r.value
        }, {
          default: S(() => [
            M(C(r.value ? `Sending, ${h.value} %` : "Give to the website"), 1)
          ]),
          _: 1
        }, 8, ["disabled", "loading"])
      ])
    ], 36));
  }
}), Qt = { class: "bs-head" }, Gt = {
  key: 1,
  class: "kx-cut"
}, Jt = { class: "bs-time bs-end" }, Zt = {
  key: 0,
  class: "bv-step",
  "aria-label": "Confirm this step"
}, ea = { class: "bv-step-text" }, ta = { key: 0 }, aa = { key: 1 }, na = { class: "bs-muted" }, la = { class: "bv-buttons" }, sa = {
  key: 1,
  class: "bv-says bs-muted"
}, oa = {
  key: 2,
  class: "bv-says"
}, ia = {
  key: 1,
  class: "bv-warn"
}, ua = { class: "bv-note" }, ra = {
  key: 3,
  class: "bv-tabs"
}, da = ["aria-pressed", "title", "onClick"], fa = {
  key: 5,
  class: "kx-notice success",
  role: "status"
}, ca = ["aria-label"], va = ["src"], ha = { class: "bv-buttons" }, ma = {
  key: 7,
  class: "kx-notice error",
  role: "alert"
}, pa = { class: "kx-notice-text" }, ba = 500, ya = 200, ka = 3e3, Ca = /* @__PURE__ */ j({
  __name: "viewer",
  props: {
    handoff: {},
    card: { type: Boolean }
  },
  emits: ["over", "back"],
  setup(l, { emit: a }) {
    const s = l, c = a, e = u(null), f = u(void 0), h = u(""), r = u(""), $ = lt(), m = u(!1), k = u(""), y = u(!1), v = u(!1), d = u(!1), T = u(!1), g = u(0), w = u(""), P = u(!0), A = u(""), Q = u(Date.now()), G = u(s.handoff.expires_at), le = u(!1), L = u(null), R = u(null), be = u(!1);
    let ye = !1;
    const ke = u(!1);
    let ge = 0, we = 0;
    const se = matchMedia("(pointer: coarse)").matches, xe = u(null), $e = u(null), He = u(null), Ce = u(null);
    let oe, ie = !1, W = !1;
    const J = F(() => e.value?.tabs.find((n) => n.tab === e.value?.tab)?.url || ""), _ = F(() => d.value ? void 0 : e.value?.focus), ue = F(() => {
      const n = _.value;
      if (!n || !e.value?.width || !e.value.height) return null;
      const t = (o, D) => `${o / D * 100}%`;
      return {
        frame: { "--part-width": `${Math.round(n.width * 1.5)}px`, "--part-ratio": String(n.width / n.height), aspectRatio: `${n.width} / ${n.height}` },
        picture: { position: "absolute", maxWidth: "none", maxHeight: "none", width: t(e.value.width, n.width), left: t(-n.x, n.width), top: t(-n.y, n.height) }
      };
    }), B = F(() => e.value?.step ?? s.handoff.step), Me = F(() => !!s.handoff.session && (!B.value || ke.value)), Te = F(() => {
      const n = e.value?.message ?? s.handoff.message;
      return n && n !== B.value?.title ? n : "";
    }), re = F(() => J.value.startsWith("https://"));
    function de(n, t = !1) {
      const { code: o, reason: D } = n;
      return o !== "not_found" && o !== "page_failed" && D !== "session_over" ? !1 : (m.value && !t || (W || c("over", "ended"), W = !0), !0);
    }
    function fe(n, t = !1) {
      de(n, t) || (r.value = Ke(n));
    }
    const Se = () => document.visibilityState === "visible" && $.value !== !1, qe = F(() => be.value && !!e.value?.picture && !e.value.focus), Z = new Pt(async (n, t) => {
      await ct(s.handoff, n, t), r.value = "";
    }, () => {
      g.value += 1, ge = Date.now(), H();
    }, (n) => fe(n));
    function V(n) {
      m.value || (ke.value = !0, Z.add(n, e.value?.tab));
    }
    const z = new Mt(V);
    async function H() {
      if (clearTimeout(oe), !(W || ie)) {
        if (!Z.busy && !m.value && Se()) {
          ie = !0, Q.value = Date.now();
          const n = Q.value;
          try {
            e.value = await vt(s.handoff, f.value), G.value = e.value.expires_at || G.value, we >= n && (e.value.choice = void 0), e.value.focus && (be.value = !0), !ye && e.value.picture && (ye = !0, se && !B.value && !e.value.focus && De(!0)), R.value && R.value.at < n && (R.value = null), h.value = "";
          } catch (t) {
            f.value !== void 0 && t.code === "not_found" ? f.value = void 0 : de(t) || (h.value = t.message);
          }
          ie = !1;
        }
        W || (oe = setTimeout(() => void H(), Date.now() - ge < ka ? ya : ba));
      }
    }
    function Oe(n) {
      return !L.value || !e.value?.width || !e.value.height ? null : Ct({ x: n.clientX, y: n.clientY }, L.value.getBoundingClientRect(), { width: e.value.width, height: e.value.height });
    }
    const ee = () => xe.value?.focus({ preventScroll: !0 });
    async function De(n) {
      v.value = n, await me();
      const t = $e.value;
      if (!n || !t || !L.value) return;
      await L.value.decode?.().catch(() => {
      });
      const o = L.value && Bt(L.value), { clientWidth: D, scrollWidth: ve } = t;
      t.scrollLeft = o ? ve * Lt(o, D / ve) : (ve - D) / 2;
    }
    function Xe(n) {
      const t = Oe(n);
      if (!t || !n.isPrimary || m.value) return;
      if (e.value?.choice) return te();
      n.pointerType !== "touch" && ee(), (!v.value || _.value) && n.currentTarget.setPointerCapture(n.pointerId), w.value = "", z.down(t, n.button);
      const o = n.currentTarget.parentElement, D = o.getBoundingClientRect();
      R.value = { x: n.clientX - D.left + o.scrollLeft, y: n.clientY - D.top + o.scrollTop, at: Date.now() };
    }
    function je(n) {
      const t = Oe(n);
      t && n.isPrimary && z.move(t, n.pointerType === "touch");
    }
    function Qe(n) {
      const t = n.deltaMode === 1 ? 16 : 1;
      V({ kind: "scroll", dx: n.deltaX * t, dy: n.deltaY * t });
    }
    function Ge(n) {
      V({ kind: "press", ref: n.ref }), yt(n) && (w.value = n.name, ee());
    }
    function Je(n) {
      if (n.key === "F6") {
        n.preventDefault(), Ce.value?.querySelector("button")?.focus();
        return;
      }
      const t = gt(n);
      t && (n.preventDefault(), V({ kind: "key", key: t }));
    }
    function Ee(n) {
      const t = n.target;
      n.isComposing || (t.value && V({ kind: "type", text: t.value }), t.value = "");
    }
    function Ze(n) {
      n.inputType === "deleteContentBackward" && !n.isComposing && V({ kind: "key", key: "Backspace" });
    }
    function Pe(n) {
      e.value?.dialog && (V({ kind: "dialog", accept: n, ...n && e.value?.dialog?.type === "prompt" ? { text: A.value } : {} }), A.value = "", e.value = { ...e.value, dialog: void 0 });
    }
    function te(n = {}) {
      e.value?.choice && (we = Date.now(), V({ kind: "choose", ...n }), e.value = { ...e.value, choice: void 0 }, se || ee());
    }
    async function et() {
      le.value = !0;
      try {
        G.value = (await ht(s.handoff)).expires_at, Q.value = Date.now();
      } catch (n) {
        fe(n);
      }
      le.value = !1;
    }
    async function q(n, t = P.value && !!s.handoff.session) {
      const o = n === "done" && t && Me.value;
      if (m.value = !0, k.value = r.value = "", y.value = !1, n === "done" && !await Z.settled()) {
        m.value = !1;
        return;
      }
      try {
        await mt(s.handoff, n, o), W = !0, c("over", B.value ? n === "done" ? "confirmed" : "declined" : o ? "saved" : n);
      } catch (D) {
        o ? de(D, !0) || (k.value = Ke(D), y.value = D.reason === "stale_session") : fe(D, !0);
      }
      m.value = !1;
    }
    function ce() {
      Se() && H();
    }
    return Ue($, ce), ne(() => {
      document.addEventListener("visibilitychange", ce), H();
    }), Ye(() => {
      W = !0, clearTimeout(oe), Z.clear(), z.cancel(), document.removeEventListener("visibilitychange", ce);
    }), (n, t) => (i(), b("div", {
      ref_key: "root",
      ref: He,
      class: he(["bv", { "is-fit": !l.card && !v.value && !_.value }])
    }, [
      x("header", Qt, [
        l.card ? p("", !0) : (i(), O(Be, {
          key: 0,
          icon: "tabler:arrow-left",
          label: "Back",
          onClick: t[0] || (t[0] = (o) => c("back"))
        })),
        l.card ? p("", !0) : (i(), b("h1", Gt, C(B.value ? "Your agent asks you" : N(ut)(l.handoff)), 1)),
        x("span", Jt, C(N(rt)(G.value, Q.value)), 1),
        l.handoff.can_extend !== !1 ? (i(), O(E, {
          key: 2,
          variant: "ghost",
          disabled: le.value || m.value,
          onClick: et
        }, {
          default: S(() => [...t[23] || (t[23] = [
            M("More time", -1)
          ])]),
          _: 1
        }, 8, ["disabled"])) : p("", !0),
        B.value ? p("", !0) : (i(), b(U, { key: 3 }, [
          K(E, {
            variant: "ghost",
            disabled: m.value,
            onClick: t[1] || (t[1] = (o) => q("cancelled"))
          }, {
            default: S(() => [...t[24] || (t[24] = [
              M("Cancel", -1)
            ])]),
            _: 1
          }, 8, ["disabled"]),
          y.value ? p("", !0) : (i(), O(E, {
            key: 0,
            class: "bv-done",
            loading: m.value,
            onClick: t[2] || (t[2] = (o) => q("done"))
          }, {
            default: S(() => [
              M(C(k.value ? "Try again" : "Done"), 1)
            ]),
            _: 1
          }, 8, ["loading"]))
        ], 64))
      ]),
      B.value ? (i(), b("section", Zt, [
        x("div", ea, [
          x("strong", null, C(B.value.title), 1),
          Te.value ? (i(), b("span", ta, C(Te.value), 1)) : p("", !0),
          B.value.show.length ? (i(), b("dl", aa, [
            (i(!0), b(U, null, ae(B.value.show, (o) => (i(), b(U, {
              key: o.label + o.text
            }, [
              x("dt", null, C(o.label), 1),
              x("dd", null, C(o.text), 1)
            ], 64))), 128))
          ])) : p("", !0),
          x("span", na, C(B.value.control ? `The agent wants to press “${B.value.control}”. Nothing is pressed until you confirm.` : "The agent wants to send this. Nothing is sent until you confirm."), 1)
        ]),
        x("div", la, [
          K(E, {
            variant: "ghost",
            disabled: m.value,
            onClick: t[3] || (t[3] = (o) => q("cancelled"))
          }, {
            default: S(() => [...t[25] || (t[25] = [
              M("Decline", -1)
            ])]),
            _: 1
          }, 8, ["disabled"]),
          K(E, {
            class: "bv-done",
            loading: m.value,
            disabled: !e.value,
            onClick: t[4] || (t[4] = (o) => q("done"))
          }, {
            default: S(() => [...t[26] || (t[26] = [
              M("Confirm", -1)
            ])]),
            _: 1
          }, 8, ["loading", "disabled"])
        ])
      ])) : l.handoff.own ? (i(), b("p", sa, "Sign in as you always do, and press Done when the website knows you. A passkey does not work here.")) : l.handoff.message ? (i(), b("p", oa, [
        t[27] || (t[27] = x("span", { class: "bs-muted" }, "The agent says", -1)),
        M(" " + C(l.handoff.message), 1)
      ])) : p("", !0),
      x("div", {
        ref_key: "leave",
        ref: Ce,
        class: "bv-bar"
      }, [
        B.value ? p("", !0) : (i(), O(Be, {
          key: 0,
          size: "sm",
          icon: "tabler:arrow-back-up",
          label: "Page before",
          onClick: t[5] || (t[5] = (o) => V({ kind: "back" }))
        })),
        x("span", {
          class: he(["bv-site", { "is-plain": J.value && !re.value }])
        }, [
          K(N(Le), {
            icon: re.value ? "tabler:lock" : "tabler:lock-open",
            "aria-hidden": "true"
          }, null, 8, ["icon"]),
          M(C(J.value || "…"), 1)
        ], 2),
        J.value && !re.value ? (i(), b("span", ia, "Not encrypted")) : p("", !0),
        x("span", ua, C(l.handoff.own ? "" : "The agent goes on with this page, signed in as you."), 1),
        Me.value ? (i(), O(dt, {
          key: 2,
          modelValue: P.value,
          "onUpdate:modelValue": t[6] || (t[6] = (o) => P.value = o),
          label: `Save this sign-in${l.handoff.title ? "" : ` as ${l.handoff.session}`}`
        }, null, 8, ["modelValue", "label"])) : p("", !0),
        N(se) ? (i(), O(E, {
          key: 3,
          variant: "ghost",
          small: "",
          icon: "tabler:keyboard",
          onClick: ee
        }, {
          default: S(() => [...t[28] || (t[28] = [
            M("Keyboard", -1)
          ])]),
          _: 1
        })) : p("", !0),
        K(E, {
          variant: "ghost",
          small: "",
          "aria-expanded": T.value,
          onClick: t[7] || (t[7] = (o) => T.value = !T.value)
        }, {
          default: S(() => [...t[29] || (t[29] = [
            M("Buttons and fields", -1)
          ])]),
          _: 1
        }, 8, ["aria-expanded"]),
        _.value ? p("", !0) : (i(), O(E, {
          key: 4,
          variant: "ghost",
          small: "",
          "aria-pressed": v.value,
          onClick: t[8] || (t[8] = (o) => De(!v.value))
        }, {
          default: S(() => [
            M(C(v.value ? "Fit" : "Enlarge"), 1)
          ]),
          _: 1
        }, 8, ["aria-pressed"])),
        e.value?.focus ? (i(), O(E, {
          key: 5,
          variant: "ghost",
          small: "",
          onClick: t[9] || (t[9] = (o) => d.value = !d.value)
        }, {
          default: S(() => [
            M(C(d.value ? "Only the check" : "Whole page"), 1)
          ]),
          _: 1
        })) : p("", !0)
      ], 512),
      e.value && e.value.tabs.length > 1 ? (i(), b("div", ra, [
        (i(!0), b(U, null, ae(e.value.tabs, (o) => (i(), b("button", {
          key: o.tab,
          type: "button",
          class: "bv-tab",
          "aria-pressed": o.tab === e.value.tab,
          title: o.title,
          onClick: (D) => {
            f.value = o.tab, H();
          }
        }, C(o.title || o.url), 9, da))), 128))
      ])) : p("", !0),
      T.value && e.value && !e.value.dialog ? (i(), O(zt, {
        key: e.value.tab,
        handoff: l.handoff,
        tab: e.value.tab,
        picture: e.value.picture,
        taken: g.value,
        onPress: Ge
      }, null, 8, ["handoff", "tab", "picture", "taken"])) : p("", !0),
      qe.value ? (i(), b("p", fa, [
        K(N(Le), {
          icon: "tabler:circle-check",
          "aria-hidden": "true"
        }),
        t[30] || (t[30] = M("The check is gone. Press Done, and the agent goes on.", -1))
      ])) : p("", !0),
      x("div", {
        ref_key: "frame",
        ref: $e,
        class: he(["bv-frame", { "is-large": v.value && !_.value, "is-part": _.value }]),
        style: Y(ue.value?.frame)
      }, [
        x("textarea", {
          ref_key: "keys",
          ref: xe,
          class: "bv-keys",
          "aria-label": `${w.value || "The page"}. Type here. Press F6 to leave.`,
          autocapitalize: "off",
          autocomplete: "off",
          autocorrect: "off",
          spellcheck: "false",
          onKeydown: Je,
          onBeforeinput: t[10] || (t[10] = (o) => Ze(o)),
          onInput: Ee,
          onCompositionend: Ee
        }, null, 40, ca),
        e.value?.picture ? (i(), b("img", {
          key: 0,
          ref_key: "picture",
          ref: L,
          class: "bv-picture",
          src: `data:${e.value.mime};base64,${e.value.picture}`,
          style: Y(ue.value ? ue.value.picture : v.value ? { width: `${Math.max(e.value.width || 0, 900)}px` } : {}),
          alt: "Picture of the page",
          draggable: "false",
          onMousedown: t[11] || (t[11] = I(() => {
          }, ["prevent"])),
          onPointerdown: Xe,
          onPointermove: je,
          onPointerup: t[12] || (t[12] = (o) => o.isPrimary && N(z).up(o.detail || 1)),
          onPointercancel: t[13] || (t[13] = (o) => o.isPrimary && N(z).cancel()),
          onPointerleave: t[14] || (t[14] = (o) => o.isPrimary && N(z).cancel()),
          onWheel: I(Qe, ["prevent"]),
          onContextmenu: t[15] || (t[15] = I(() => {
          }, ["prevent"]))
        }, null, 44, va)) : p("", !0),
        !e.value?.picture && !e.value?.dialog ? (i(), O(Ne, { key: 1 }, {
          default: S(() => [...t[31] || (t[31] = [
            M("Loading the page…", -1)
          ])]),
          _: 1
        })) : p("", !0),
        R.value ? (i(), b("span", {
          key: R.value.at,
          class: "bv-mark",
          style: Y({ left: `${R.value.x}px`, top: `${R.value.y}px` }),
          "aria-hidden": "true"
        }, null, 4)) : p("", !0),
        e.value?.choice?.options && e.value.choice.box && L.value ? (i(), O(Rt, {
          key: e.value.choice.id,
          options: e.value.choice.options,
          box: e.value.choice.box,
          picture: L.value,
          width: e.value.width || 1,
          onChoose: t[16] || (t[16] = (o) => te({ index: o }))
        }, null, 8, ["options", "box", "picture", "width"])) : p("", !0),
        e.value?.choice?.field && e.value.choice.box && L.value ? (i(), O(Yt, {
          key: e.value.choice.id,
          field: e.value.choice.field,
          box: e.value.choice.box,
          picture: L.value,
          width: e.value.width || 1,
          onChoose: t[17] || (t[17] = (o) => te({ value: o }))
        }, null, 8, ["field", "box", "picture", "width"])) : p("", !0),
        e.value?.choice?.file && L.value ? (i(), O(jt, {
          key: e.value.choice.id,
          file: e.value.choice.file,
          handoff: l.handoff,
          box: e.value.choice.box,
          picture: L.value,
          width: e.value.width || 1,
          onChoose: t[18] || (t[18] = (o) => te(o ? { attached: !0 } : {}))
        }, null, 8, ["file", "handoff", "box", "picture", "width"])) : p("", !0),
        e.value?.dialog ? (i(), b("form", {
          key: 6,
          class: "bv-dialog",
          role: "alertdialog",
          "aria-label": "The page asks",
          onSubmit: t[21] || (t[21] = I((o) => Pe(!0), ["prevent"]))
        }, [
          x("p", null, C(e.value.dialog.message || "The page asks you to continue."), 1),
          e.value.dialog.type === "prompt" ? (i(), O(ft, {
            key: 0,
            "model-value": A.value,
            "aria-label": "Your answer",
            autocomplete: "off",
            "onUpdate:modelValue": t[19] || (t[19] = (o) => A.value = String(o))
          }, null, 8, ["model-value"])) : p("", !0),
          x("div", ha, [
            e.value.dialog.type !== "alert" ? (i(), O(E, {
              key: 0,
              variant: "ghost",
              onClick: t[20] || (t[20] = (o) => Pe(!1))
            }, {
              default: S(() => [...t[32] || (t[32] = [
                M("Cancel", -1)
              ])]),
              _: 1
            })) : p("", !0),
            K(E, { type: "submit" }, {
              default: S(() => [...t[33] || (t[33] = [
                M("OK", -1)
              ])]),
              _: 1
            })
          ])
        ], 32)) : p("", !0)
      ], 6),
      r.value || h.value ? (i(), O(Ne, {
        key: 6,
        tone: "error",
        role: "alert"
      }, {
        default: S(() => [
          M(C(r.value || h.value), 1)
        ]),
        _: 1
      })) : p("", !0),
      k.value ? (i(), b("div", ma, [
        x("span", pa, "The sign-in was not saved: " + C(k.value), 1),
        K(E, {
          variant: "ghost",
          small: "",
          disabled: m.value,
          onClick: t[22] || (t[22] = (o) => q("done", !1))
        }, {
          default: S(() => [...t[34] || (t[34] = [
            M("Finish without saving", -1)
          ])]),
          _: 1
        }, 8, ["disabled"])
      ])) : p("", !0)
    ], 2));
  }
});
export {
  Ca as default
};
