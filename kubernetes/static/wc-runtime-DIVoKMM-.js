import { defineComponent as Mt, ref as I, shallowRef as Dt, onMounted as $t, watch as Ht, onUnmounted as Ut, h as Z, nextTick as Bt, hasInjectionContext as Wt, inject as G, effectScope as qt, markRaw as Kt, createApp as Qt } from "vue";
import { config as tt, addIcons as Gt, on as Yt, applyThemeMode as V, host as Jt, hostCss as Xt, loadCss as Zt } from "@wippy-fe/proxy";
const bt = /^[a-z0-9]+(-[a-z0-9]+)*$/, M = (t, e, n, s = "") => {
  const i = t.split(":");
  if (t.slice(0, 1) === "@") {
    if (i.length < 2 || i.length > 3) return null;
    s = i.shift().slice(1);
  }
  if (i.length > 3 || !i.length) return null;
  if (i.length > 1) {
    const l = i.pop(), a = i.pop(), c = {
      provider: i.length > 0 ? i[0] : s,
      prefix: a,
      name: l
    };
    return e && !F(c) ? null : c;
  }
  const r = i[0], o = r.split("-");
  if (o.length > 1) {
    const l = {
      provider: s,
      prefix: o.shift(),
      name: o.join("-")
    };
    return e && !F(l) ? null : l;
  }
  if (n && s === "") {
    const l = {
      provider: s,
      prefix: "",
      name: r
    };
    return e && !F(l, n) ? null : l;
  }
  return null;
}, F = (t, e) => t ? !!((e && t.prefix === "" || t.prefix) && t.name) : !1, _t = Object.freeze({
  left: 0,
  top: 0,
  width: 16,
  height: 16
}), N = Object.freeze({
  rotate: 0,
  vFlip: !1,
  hFlip: !1
}), D = Object.freeze({
  ..._t,
  ...N
}), B = Object.freeze({
  ...D,
  body: "",
  hidden: !1
});
function te(t, e) {
  const n = {};
  !t.hFlip != !e.hFlip && (n.hFlip = !0), !t.vFlip != !e.vFlip && (n.vFlip = !0);
  const s = ((t.rotate || 0) + (e.rotate || 0)) % 4;
  return s && (n.rotate = s), n;
}
function et(t, e) {
  const n = te(t, e);
  for (const s in B) s in N ? s in t && !(s in n) && (n[s] = N[s]) : s in e ? n[s] = e[s] : s in t && (n[s] = t[s]);
  return n;
}
function ee(t, e) {
  const n = t.icons, s = t.aliases || /* @__PURE__ */ Object.create(null), i = /* @__PURE__ */ Object.create(null);
  function r(o) {
    if (n[o]) return i[o] = [];
    if (!(o in i)) {
      i[o] = null;
      const l = s[o] && s[o].parent, a = l && r(l);
      a && (i[o] = [l].concat(a));
    }
    return i[o];
  }
  return Object.keys(n).concat(Object.keys(s)).forEach(r), i;
}
function ne(t, e, n) {
  const s = t.icons, i = t.aliases || /* @__PURE__ */ Object.create(null);
  let r = {};
  function o(l) {
    r = et(s[l] || i[l], r);
  }
  return o(e), n.forEach(o), et(t, r);
}
function vt(t, e) {
  const n = [];
  if (typeof t != "object" || typeof t.icons != "object") return n;
  t.not_found instanceof Array && t.not_found.forEach((i) => {
    e(i, null), n.push(i);
  });
  const s = ee(t);
  for (const i in s) {
    const r = s[i];
    r && (e(i, ne(t, i, r)), n.push(i));
  }
  return n;
}
const ie = {
  provider: "",
  aliases: {},
  not_found: {},
  ..._t
};
function $(t, e) {
  for (const n in e) if (n in t && typeof t[n] != typeof e[n]) return !1;
  return !0;
}
function wt(t) {
  if (typeof t != "object" || t === null) return null;
  const e = t;
  if (typeof e.prefix != "string" || !t.icons || typeof t.icons != "object" || !$(t, ie)) return null;
  const n = e.icons;
  for (const i in n) {
    const r = n[i];
    if (!i || typeof r.body != "string" || !$(r, B)) return null;
  }
  const s = e.aliases || /* @__PURE__ */ Object.create(null);
  for (const i in s) {
    const r = s[i], o = r.parent;
    if (!i || typeof o != "string" || !n[o] && !s[o] || !$(r, B)) return null;
  }
  return e;
}
const nt = /* @__PURE__ */ Object.create(null);
function se(t, e) {
  return {
    provider: t,
    prefix: e,
    icons: /* @__PURE__ */ Object.create(null),
    missing: /* @__PURE__ */ new Set()
  };
}
function T(t, e) {
  const n = nt[t] || (nt[t] = /* @__PURE__ */ Object.create(null));
  return n[e] || (n[e] = se(t, e));
}
function Ct(t, e) {
  return wt(e) ? vt(e, (n, s) => {
    s ? t.icons[n] = s : t.missing.add(n);
  }) : [];
}
function re(t, e, n) {
  try {
    if (typeof n.body == "string")
      return t.icons[e] = { ...n }, !0;
  } catch {
  }
  return !1;
}
let L = !1;
function St(t) {
  return typeof t == "boolean" && (L = t), L;
}
function oe(t) {
  const e = typeof t == "string" ? M(t, !0, L) : t;
  if (e) {
    const n = T(e.provider, e.prefix), s = e.name;
    return n.icons[s] || (n.missing.has(s) ? null : void 0);
  }
  return null;
}
function ce(t, e) {
  const n = M(t, !0, L);
  if (!n) return !1;
  const s = T(n.provider, n.prefix);
  return e ? re(s, n.name, e) : (s.missing.add(n.name), !0);
}
function xt(t, e) {
  if (typeof t != "object") return !1;
  if (typeof e != "string" && (e = t.provider || ""), L && !e && !t.prefix) {
    let i = !1;
    return wt(t) && (t.prefix = "", vt(t, (r, o) => {
      ce(r, o) && (i = !0);
    })), i;
  }
  const n = t.prefix;
  if (!F({
    prefix: n,
    name: "a"
  })) return !1;
  const s = T(e, n);
  return !!Ct(s, t);
}
const Et = Object.freeze({
  width: null,
  height: null
}), It = Object.freeze({
  ...Et,
  ...N
}), le = /(-?[0-9.]*[0-9]+[0-9.]*)/g, ae = /^-?[0-9.]*[0-9]+[0-9.]*$/g;
function it(t, e, n) {
  if (e === 1) return t;
  if (n = n || 100, typeof t == "number") return Math.ceil(t * e * n) / n;
  if (typeof t != "string") return t;
  const s = t.split(le);
  if (s === null || !s.length) return t;
  const i = [];
  let r = s.shift(), o = ae.test(r);
  for (; ; ) {
    if (o) {
      const l = parseFloat(r);
      isNaN(l) ? i.push(r) : i.push(Math.ceil(l * e * n) / n);
    } else i.push(r);
    if (r = s.shift(), r === void 0) return i.join("");
    o = !o;
  }
}
function ue(t, e = "defs") {
  let n = "";
  const s = t.indexOf("<" + e);
  for (; s >= 0; ) {
    const i = t.indexOf(">", s), r = t.indexOf("</" + e);
    if (i === -1 || r === -1) break;
    const o = t.indexOf(">", r);
    if (o === -1) break;
    n += t.slice(i + 1, r).trim(), t = t.slice(0, s).trim() + t.slice(o + 1);
  }
  return {
    defs: n,
    content: t
  };
}
function fe(t, e) {
  return t ? "<defs>" + t + "</defs>" + e : e;
}
function he(t, e, n) {
  const s = ue(t);
  return fe(s.defs, e + s.content + n);
}
const pe = (t) => t === "unset" || t === "undefined" || t === "none";
function de(t, e) {
  const n = {
    ...D,
    ...t
  }, s = {
    ...It,
    ...e
  }, i = {
    left: n.left,
    top: n.top,
    width: n.width,
    height: n.height
  };
  let r = n.body;
  [n, s].forEach((g) => {
    const d = [], x = g.hFlip, S = g.vFlip;
    let _ = g.rotate;
    x ? S ? _ += 2 : (d.push("translate(" + (i.width + i.left).toString() + " " + (0 - i.top).toString() + ")"), d.push("scale(-1 1)"), i.top = i.left = 0) : S && (d.push("translate(" + (0 - i.left).toString() + " " + (i.height + i.top).toString() + ")"), d.push("scale(1 -1)"), i.top = i.left = 0);
    let C;
    switch (_ < 0 && (_ -= Math.floor(_ / 4) * 4), _ = _ % 4, _) {
      case 1:
        C = i.height / 2 + i.top, d.unshift("rotate(90 " + C.toString() + " " + C.toString() + ")");
        break;
      case 2:
        d.unshift("rotate(180 " + (i.width / 2 + i.left).toString() + " " + (i.height / 2 + i.top).toString() + ")");
        break;
      case 3:
        C = i.width / 2 + i.left, d.unshift("rotate(-90 " + C.toString() + " " + C.toString() + ")");
    }
    _ % 2 === 1 && (i.left !== i.top && (C = i.left, i.left = i.top, i.top = C), i.width !== i.height && (C = i.width, i.width = i.height, i.height = C)), d.length && (r = he(r, '<g transform="' + d.join(" ") + '">', "</g>"));
  });
  const o = s.width, l = s.height, a = i.width, c = i.height;
  let f, u;
  o === null ? (u = l === null ? "1em" : l === "auto" ? c : l, f = it(u, a / c)) : (f = o === "auto" ? a : o, u = l === null ? it(f, c / a) : l === "auto" ? c : l);
  const p = {}, h = (g, d) => {
    pe(d) || (p[g] = d.toString());
  };
  h("width", f), h("height", u);
  const b = [
    i.left,
    i.top,
    a,
    c
  ];
  return p.viewBox = b.join(" "), {
    attributes: p,
    viewBox: b,
    body: r
  };
}
const me = /\sid="(\S+)"/g, st = /* @__PURE__ */ new Map();
function ge(t) {
  t = t.replace(/[0-9]+$/, "") || "a";
  const e = st.get(t) || 0;
  return st.set(t, e + 1), e ? `${t}${e}` : t;
}
function ye(t) {
  const e = [];
  let n;
  for (; n = me.exec(t); ) e.push(n[1]);
  if (!e.length) return t;
  const s = "suffix" + (Math.random() * 16777216 | Date.now()).toString(16);
  return e.forEach((i) => {
    const r = ge(i), o = i.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    t = t.replace(new RegExp('([#;"])(' + o + ')([")]|\\.[a-z])', "g"), "$1" + r + s + "$3");
  }), t = t.replace(new RegExp(s, "g"), ""), t;
}
const W = /* @__PURE__ */ Object.create(null);
function be(t, e) {
  W[t] = e;
}
function q(t) {
  return W[t] || W[""];
}
function Y(t) {
  let e;
  if (typeof t.resources == "string") e = [t.resources];
  else if (e = t.resources, !(e instanceof Array) || !e.length) return null;
  return {
    resources: e,
    path: t.path || "/",
    maxURL: t.maxURL || 500,
    rotate: t.rotate || 2e3,
    timeout: t.timeout || 1e4,
    random: t.random === !0,
    index: t.index || 0,
    dataAfterTimeout: t.dataAfterTimeout !== !1
  };
}
const J = /* @__PURE__ */ Object.create(null);
J[""] = Y({ resources: ["https://api.iconify.design", "https://api2.iconify.design"] });
function _e(t, e) {
  const n = Y(e);
  return n === null ? !1 : (J[t] = n, !0);
}
function X(t) {
  return J[t];
}
const ve = () => {
  let t;
  try {
    if (t = fetch, typeof t == "function") return t;
  } catch {
  }
};
let rt = ve();
function we(t, e) {
  const n = X(t);
  if (!n) return 0;
  let s;
  if (!n.maxURL) s = 0;
  else {
    let i = 0;
    n.resources.forEach((o) => {
      i = Math.max(i, o.length);
    });
    const r = e + ".json?icons=";
    s = n.maxURL - i - n.path.length - r.length;
  }
  return s;
}
function Ce(t) {
  return t === 404;
}
const Se = (t, e, n) => {
  const s = [], i = we(t, e), r = "icons";
  let o = {
    type: r,
    provider: t,
    prefix: e,
    icons: []
  }, l = 0;
  return n.forEach((a, c) => {
    l += a.length + 1, l >= i && c > 0 && (s.push(o), o = {
      type: r,
      provider: t,
      prefix: e,
      icons: []
    }, l = a.length), o.icons.push(a);
  }), s.push(o), s;
};
function xe(t) {
  if (typeof t == "string") {
    const e = X(t);
    if (e) return e.path;
  }
  return "/";
}
const Ee = (t, e, n) => {
  if (!rt) {
    n("abort", 424);
    return;
  }
  let s = xe(e.provider);
  switch (e.type) {
    case "icons": {
      const r = e.prefix, o = e.icons.join(","), l = new URLSearchParams({ icons: o });
      s += r + ".json?" + l.toString();
      break;
    }
    case "custom": {
      const r = e.uri;
      s += r.slice(0, 1) === "/" ? r.slice(1) : r;
      break;
    }
    default:
      n("abort", 400);
      return;
  }
  let i = 503;
  rt(t + s).then((r) => {
    const o = r.status;
    if (o !== 200) {
      setTimeout(() => {
        n(Ce(o) ? "abort" : "next", o);
      });
      return;
    }
    return i = 501, r.json();
  }).then((r) => {
    if (typeof r != "object" || r === null) {
      setTimeout(() => {
        r === 404 ? n("abort", r) : n("next", i);
      });
      return;
    }
    setTimeout(() => {
      n("success", r);
    });
  }).catch(() => {
    n("next", i);
  });
}, Ie = {
  prepare: Se,
  send: Ee
};
function Pe(t) {
  const e = {
    loaded: [],
    missing: [],
    pending: []
  }, n = /* @__PURE__ */ Object.create(null);
  t.sort((i, r) => i.provider !== r.provider ? i.provider.localeCompare(r.provider) : i.prefix !== r.prefix ? i.prefix.localeCompare(r.prefix) : i.name.localeCompare(r.name));
  let s = {
    provider: "",
    prefix: "",
    name: ""
  };
  return t.forEach((i) => {
    if (s.name === i.name && s.prefix === i.prefix && s.provider === i.provider) return;
    s = i;
    const r = i.provider, o = i.prefix, l = i.name, a = n[r] || (n[r] = /* @__PURE__ */ Object.create(null)), c = a[o] || (a[o] = T(r, o));
    let f;
    l in c.icons ? f = e.loaded : o === "" || c.missing.has(l) ? f = e.missing : f = e.pending;
    const u = {
      provider: r,
      prefix: o,
      name: l
    };
    f.push(u);
  }), e;
}
function Pt(t, e) {
  t.forEach((n) => {
    const s = n.loaderCallbacks;
    s && (n.loaderCallbacks = s.filter((i) => i.id !== e));
  });
}
function Te(t) {
  t.pendingCallbacksFlag || (t.pendingCallbacksFlag = !0, setTimeout(() => {
    t.pendingCallbacksFlag = !1;
    const e = t.loaderCallbacks ? t.loaderCallbacks.slice(0) : [];
    if (!e.length) return;
    let n = !1;
    const s = t.provider, i = t.prefix;
    e.forEach((r) => {
      const o = r.icons, l = o.pending.length;
      o.pending = o.pending.filter((a) => {
        if (a.prefix !== i) return !0;
        const c = a.name;
        if (t.icons[c]) o.loaded.push({
          provider: s,
          prefix: i,
          name: c
        });
        else if (t.missing.has(c)) o.missing.push({
          provider: s,
          prefix: i,
          name: c
        });
        else
          return n = !0, !0;
        return !1;
      }), o.pending.length !== l && (n || Pt([t], r.id), r.callback(o.loaded.slice(0), o.missing.slice(0), o.pending.slice(0), r.abort));
    });
  }));
}
let Ae = 0;
function Oe(t, e, n) {
  const s = Ae++, i = Pt.bind(null, n, s);
  if (!e.pending.length) return i;
  const r = {
    id: s,
    icons: e,
    callback: t,
    abort: i
  };
  return n.forEach((o) => {
    (o.loaderCallbacks || (o.loaderCallbacks = [])).push(r);
  }), i;
}
function Le(t, e = !0, n = !1) {
  const s = [];
  return t.forEach((i) => {
    const r = typeof i == "string" ? M(i, e, n) : i;
    r && s.push(r);
  }), s;
}
const ke = {
  resources: [],
  index: 0,
  timeout: 2e3,
  rotate: 750,
  random: !1,
  dataAfterTimeout: !1
};
function Ve(t, e, n, s) {
  const i = t.resources.length, r = t.random ? Math.floor(Math.random() * i) : t.index;
  let o;
  if (t.random) {
    let m = t.resources.slice(0);
    for (o = []; m.length > 1; ) {
      const w = Math.floor(Math.random() * m.length);
      o.push(m[w]), m = m.slice(0, w).concat(m.slice(w + 1));
    }
    o = o.concat(m);
  } else o = t.resources.slice(r).concat(t.resources.slice(0, r));
  const l = Date.now();
  let a = "pending", c = 0, f, u = null, p = [], h = [];
  typeof s == "function" && h.push(s);
  function b() {
    u && (clearTimeout(u), u = null);
  }
  function g() {
    a === "pending" && (a = "aborted"), b(), p.forEach((m) => {
      m.status === "pending" && (m.status = "aborted");
    }), p = [];
  }
  function d(m, w) {
    w && (h = []), typeof m == "function" && h.push(m);
  }
  function x() {
    return {
      startTime: l,
      payload: e,
      status: a,
      queriesSent: c,
      queriesPending: p.length,
      subscribe: d,
      abort: g
    };
  }
  function S() {
    a = "failed", h.forEach((m) => {
      m(void 0, f);
    });
  }
  function _() {
    p.forEach((m) => {
      m.status === "pending" && (m.status = "aborted");
    }), p = [];
  }
  function C(m, w, A) {
    const k = w !== "success";
    switch (p = p.filter((P) => P !== m), a) {
      case "pending":
        break;
      case "failed":
        if (k || !t.dataAfterTimeout) return;
        break;
      default:
        return;
    }
    if (w === "abort") {
      f = A, S();
      return;
    }
    if (k) {
      f = A, p.length || (o.length ? v() : S());
      return;
    }
    if (b(), _(), !t.random) {
      const P = t.resources.indexOf(m.resource);
      P !== -1 && P !== t.index && (t.index = P);
    }
    a = "completed", h.forEach((P) => {
      P(A);
    });
  }
  function v() {
    if (a !== "pending") return;
    b();
    const m = o.shift();
    if (m === void 0) {
      if (p.length) {
        u = setTimeout(() => {
          b(), a === "pending" && (_(), S());
        }, t.timeout);
        return;
      }
      S();
      return;
    }
    const w = {
      status: "pending",
      resource: m,
      callback: (A, k) => {
        C(w, A, k);
      }
    };
    p.push(w), c++, u = setTimeout(v, t.rotate), n(m, e, w.callback);
  }
  return setTimeout(v), x;
}
function Tt(t) {
  const e = {
    ...ke,
    ...t
  };
  let n = [];
  function s() {
    n = n.filter((o) => o().status === "pending");
  }
  function i(o, l, a) {
    const c = Ve(e, o, l, (f, u) => {
      s(), a && a(f, u);
    });
    return n.push(c), c;
  }
  function r(o) {
    return n.find((l) => o(l)) || null;
  }
  return {
    query: i,
    find: r,
    setIndex: (o) => {
      e.index = o;
    },
    getIndex: () => e.index,
    cleanup: s
  };
}
function ot() {
}
const H = /* @__PURE__ */ Object.create(null);
function Re(t) {
  if (!H[t]) {
    const e = X(t);
    if (!e) return;
    const n = {
      config: e,
      redundancy: Tt(e)
    };
    H[t] = n;
  }
  return H[t];
}
function Fe(t, e, n) {
  let s, i;
  if (typeof t == "string") {
    const r = q(t);
    if (!r)
      return n(void 0, 424), ot;
    i = r.send;
    const o = Re(t);
    o && (s = o.redundancy);
  } else {
    const r = Y(t);
    if (r) {
      s = Tt(r);
      const o = t.resources ? t.resources[0] : "", l = q(o);
      l && (i = l.send);
    }
  }
  return !s || !i ? (n(void 0, 424), ot) : s.query(e, i, n)().abort;
}
function ct() {
}
function je(t) {
  t.iconsLoaderFlag || (t.iconsLoaderFlag = !0, setTimeout(() => {
    t.iconsLoaderFlag = !1, Te(t);
  }));
}
function ze(t) {
  const e = [], n = [];
  return t.forEach((s) => {
    (s.match(bt) ? e : n).push(s);
  }), {
    valid: e,
    invalid: n
  };
}
function O(t, e, n) {
  function s() {
    const i = t.pendingIcons;
    e.forEach((r) => {
      i && i.delete(r), t.icons[r] || t.missing.add(r);
    });
  }
  if (n && typeof n == "object") try {
    if (!Ct(t, n).length) {
      s();
      return;
    }
  } catch (i) {
    console.error(i);
  }
  s(), je(t);
}
function lt(t, e) {
  t instanceof Promise ? t.then((n) => {
    e(n);
  }).catch(() => {
    e(null);
  }) : e(t);
}
function Ne(t, e) {
  t.iconsToLoad ? t.iconsToLoad = t.iconsToLoad.concat(e).sort() : t.iconsToLoad = e, t.iconsQueueFlag || (t.iconsQueueFlag = !0, setTimeout(() => {
    t.iconsQueueFlag = !1;
    const { provider: n, prefix: s } = t, i = t.iconsToLoad;
    if (delete t.iconsToLoad, !i || !i.length) return;
    const r = t.loadIcon;
    if (t.loadIcons && (i.length > 1 || !r)) {
      lt(t.loadIcons(i, s, n), (c) => {
        O(t, i, c);
      });
      return;
    }
    if (r) {
      i.forEach((c) => {
        lt(r(c, s, n), (f) => {
          O(t, [c], f ? {
            prefix: s,
            icons: { [c]: f }
          } : null);
        });
      });
      return;
    }
    const { valid: o, invalid: l } = ze(i);
    if (l.length && O(t, l, null), !o.length) return;
    const a = s.match(bt) ? q(n) : null;
    if (!a) {
      O(t, o, null);
      return;
    }
    a.prepare(n, s, o).forEach((c) => {
      Fe(n, c, (f) => {
        O(t, c.icons, f);
      });
    });
  }));
}
const Me = (t, e) => {
  const n = Le(t, !0, St()), s = Pe(n);
  if (!s.pending.length) {
    let a = !0;
    return e && setTimeout(() => {
      a && e(s.loaded, s.missing, s.pending, ct);
    }), () => {
      a = !1;
    };
  }
  const i = /* @__PURE__ */ Object.create(null), r = [];
  let o, l;
  return s.pending.forEach((a) => {
    const { provider: c, prefix: f } = a;
    if (f === l && c === o) return;
    o = c, l = f, r.push(T(c, f));
    const u = i[c] || (i[c] = /* @__PURE__ */ Object.create(null));
    u[f] || (u[f] = []);
  }), s.pending.forEach((a) => {
    const { provider: c, prefix: f, name: u } = a, p = T(c, f), h = p.pendingIcons || (p.pendingIcons = /* @__PURE__ */ new Set());
    h.has(u) || (h.add(u), i[c][f].push(u));
  }), r.forEach((a) => {
    const c = i[a.provider][a.prefix];
    c.length && Ne(a, c);
  }), e ? Oe(e, s, r) : ct;
};
function De(t, e) {
  const n = { ...t };
  for (const s in e) {
    const i = e[s], r = typeof i;
    s in Et ? (i === null || i && (r === "string" || r === "number")) && (n[s] = i) : r === typeof n[s] && (n[s] = s === "rotate" ? i % 4 : i);
  }
  return n;
}
const $e = /[\s,]+/;
function He(t, e) {
  e.split($e).forEach((n) => {
    switch (n.trim()) {
      case "horizontal":
        t.hFlip = !0;
        break;
      case "vertical":
        t.vFlip = !0;
    }
  });
}
function Ue(t, e = 0) {
  const n = t.replace(/^-?[0-9.]*/, "");
  function s(i) {
    for (; i < 0; ) i += 4;
    return i % 4;
  }
  if (n === "") {
    const i = parseInt(t);
    return isNaN(i) ? 0 : s(i);
  } else if (n !== t) {
    let i = 0;
    switch (n) {
      case "%":
        i = 25;
        break;
      case "deg":
        i = 90;
    }
    if (i) {
      let r = parseFloat(t.slice(0, t.length - n.length));
      return isNaN(r) ? 0 : (r = r / i, r % 1 === 0 ? s(r) : 0);
    }
  }
  return e;
}
function Be(t, e) {
  let n = t.indexOf("xlink:") === -1 ? "" : ' xmlns:xlink="http://www.w3.org/1999/xlink"';
  for (const s in e) n += " " + s + '="' + e[s] + '"';
  return '<svg xmlns="http://www.w3.org/2000/svg"' + n + ">" + t + "</svg>";
}
function We(t) {
  return t.replace(/"/g, "'").replace(/%/g, "%25").replace(/#/g, "%23").replace(/</g, "%3C").replace(/>/g, "%3E").replace(/\s+/g, " ").replace(/:/g, "%3A").replace(/\//g, "%2F");
}
function qe(t) {
  return "data:image/svg+xml," + We(t);
}
function Ke(t) {
  return 'url("' + qe(t) + '")';
}
const at = {
  ...It,
  inline: !1
}, Qe = {
  xmlns: "http://www.w3.org/2000/svg",
  "xmlns:xlink": "http://www.w3.org/1999/xlink",
  "aria-hidden": !0,
  role: "img"
}, Ge = {
  display: "inline-block"
}, K = {
  backgroundColor: "currentColor"
}, At = {
  backgroundColor: "transparent"
}, ut = {
  Image: "var(--svg)",
  Repeat: "no-repeat",
  Size: "100% 100%"
}, ft = {
  webkitMask: K,
  mask: K,
  background: At
};
for (const t in ft) {
  const e = ft[t];
  for (const n in ut)
    e[t + n] = ut[n];
}
const j = {};
["horizontal", "vertical"].forEach((t) => {
  const e = t.slice(0, 1) + "Flip";
  j[t + "-flip"] = e, j[t.slice(0, 1) + "-flip"] = e, j[t + "Flip"] = e;
});
function ht(t) {
  return t + (t.match(/^[-0-9.]+$/) ? "px" : "");
}
const pt = (t, e) => {
  const n = De(at, e), s = { ...Qe }, i = e.mode || "svg", r = {}, o = e.style, l = typeof o == "object" && !(o instanceof Array) ? o : {};
  for (let g in e) {
    const d = e[g];
    if (d !== void 0)
      switch (g) {
        // Properties to ignore
        case "icon":
        case "style":
        case "onLoad":
        case "mode":
        case "ssr":
        case "customise":
          break;
        // Boolean attributes
        case "inline":
        case "hFlip":
        case "vFlip":
          n[g] = d === !0 || d === "true" || d === 1;
          break;
        // Flip as string: 'horizontal,vertical'
        // Handled after this loop, see below.
        case "flip":
          break;
        // Color: override style
        case "color":
          r.color = d;
          break;
        // Rotation as string
        case "rotate":
          typeof d == "string" ? n[g] = Ue(d) : typeof d == "number" && (n[g] = d);
          break;
        // Remove aria-hidden
        case "ariaHidden":
        case "aria-hidden":
          d !== !0 && d !== "true" && delete s["aria-hidden"];
          break;
        default: {
          const x = j[g];
          x ? (d === !0 || d === "true" || d === 1) && (n[x] = !0) : at[g] === void 0 && (s[g] = d);
        }
      }
  }
  typeof e.flip == "string" && He(n, e.flip);
  const a = de(t, n), c = a.attributes;
  if (n.inline && (r.verticalAlign = "-0.125em"), i === "svg")
    return s.style = {
      ...r,
      ...l
    }, Object.assign(s, c), s.innerHTML = ye(a.body), Z("svg", s);
  const { body: f, width: u, height: p } = t, h = i === "mask" || (i === "bg" ? !1 : f.indexOf("currentColor") !== -1), b = Be(f, {
    ...c,
    width: u + "",
    height: p + ""
  });
  return s.style = {
    ...r,
    "--svg": Ke(b),
    width: ht(c.width),
    height: ht(c.height),
    ...Ge,
    ...h ? K : At,
    ...l
  }, Z("span", s);
};
St(!0);
be("", Ie);
if (typeof document < "u" && typeof window < "u") {
  const t = window;
  if (t.IconifyPreload !== void 0) {
    const e = t.IconifyPreload, n = "Invalid IconifyPreload syntax.";
    typeof e == "object" && e !== null && (e instanceof Array ? e : [e]).forEach((s) => {
      try {
        // Check if item is an object and not null/array
        (typeof s != "object" || s === null || s instanceof Array || // Check for 'icons' and 'prefix'
        typeof s.icons != "object" || typeof s.prefix != "string" || // Add icon set
        !xt(s)) && console.error(n);
      } catch {
        console.error(n);
      }
    });
  }
  if (t.IconifyProviders !== void 0) {
    const e = t.IconifyProviders;
    if (typeof e == "object" && e !== null)
      for (let n in e) {
        const s = "IconifyProviders[" + n + "] is invalid.";
        try {
          const i = e[n];
          if (typeof i != "object" || !i || i.resources === void 0)
            continue;
          _e(n, i) || console.error(s);
        } catch {
          console.error(s);
        }
      }
  }
}
const Ye = {
  ...D,
  body: ""
};
Mt((t, { emit: e }) => {
  const n = I(null);
  function s() {
    n.value && (n.value.abort?.(), n.value = null);
  }
  const i = I(!!t.ssr), r = I(""), o = Dt(null);
  function l() {
    const c = t.icon;
    if (typeof c == "object" && c !== null && typeof c.body == "string")
      return r.value = "", {
        data: c
      };
    let f;
    if (typeof c != "string" || (f = M(c, !1, !0)) === null)
      return null;
    let u = oe(f);
    if (!u) {
      const b = n.value;
      return (!b || b.name !== c) && (u === null ? n.value = {
        name: c
      } : n.value = {
        name: c,
        abort: Me([f], a)
      }), null;
    }
    s(), r.value !== c && (r.value = c, Bt(() => {
      e("load", c);
    }));
    const p = t.customise;
    if (p) {
      u = Object.assign({}, u);
      const b = p(u.body, f.name, f.prefix, f.provider);
      typeof b == "string" && (u.body = b);
    }
    const h = ["iconify"];
    return f.prefix !== "" && h.push("iconify--" + f.prefix), f.provider !== "" && h.push("iconify--" + f.provider), { data: u, classes: h };
  }
  function a() {
    const c = l();
    c ? c.data !== o.value?.data && (o.value = c) : o.value = null;
  }
  return i.value ? a() : $t(() => {
    i.value = !0, a();
  }), Ht(() => t.icon, a), Ut(s), () => {
    const c = o.value;
    if (!c)
      return pt(Ye, t);
    let f = t;
    return c.classes && (f = {
      ...t,
      class: c.classes.join(" ")
    }), pt({
      ...D,
      ...c.data
    }, f);
  };
}, {
  props: {
    // Icon and render mode
    icon: { type: [String, Object], required: !0 },
    mode: { type: String },
    ssr: { type: Boolean },
    // Layout and style
    width: { type: [String, Number] },
    height: { type: [String, Number] },
    style: { type: [String, Object] },
    color: { type: String },
    inline: { type: Boolean },
    // Transformations
    rotate: { type: [Number, String] },
    hFlip: { type: Boolean },
    horizontalFlip: { type: Boolean },
    vFlip: { type: Boolean },
    verticalFlip: { type: Boolean },
    flip: { type: String },
    // Misc
    id: { type: String },
    ariaHidden: { type: [Boolean, String], default: void 0 },
    customise: { type: Function },
    title: { type: String }
  },
  emits: ["load"]
});
var Q = "data-wippy-visible";
function dt(t) {
  const e = t.getAttribute(Q);
  return e === "true" ? !0 : e === "false" ? !1 : null;
}
var Je = Object.defineProperty, Ot = (t) => {
  throw TypeError(t);
}, Xe = (t, e, n) => e in t ? Je(t, e, { enumerable: !0, configurable: !0, writable: !0, value: n }) : t[e] = n, y = (t, e, n) => Xe(t, typeof e != "symbol" ? e + "" : e, n), Lt = (t, e, n) => e.has(t) || Ot("Cannot " + n), Ze = (t, e, n) => (Lt(t, e, "read from private field"), n ? n.call(t) : e.get(t)), tn = (t, e, n) => e.has(t) ? Ot("Cannot add the same private member more than once") : e instanceof WeakSet ? e.add(t) : e.set(t, n), en = (t, e, n, s) => (Lt(t, e, "write to private field"), e.set(t, n), n), nn = [
  "themeConfigUrl",
  "primeVueCssUrl",
  "markdownCssUrl",
  "iframeCssUrl"
], sn = [
  ":where([data-wippy-theme-root]).w-theme-light",
  ":where([data-wippy-theme-root]).w-theme-dark"
].join(`,
`);
function mt(t) {
  const e = t.startsWith("--") ? t : `--${t}`;
  return /^--[-\w\u0080-\uFFFF]+$/.test(e) ? e : null;
}
function rn(...t) {
  const e = /* @__PURE__ */ new Set();
  for (const n of t)
    if (n)
      for (const [s, i] of Object.entries(n)) {
        if ((s === "@light" || s === "@dark") && i && typeof i == "object") {
          for (const [o, l] of Object.entries(i)) {
            const a = typeof l == "string" ? mt(o) : null;
            a && e.add(a);
          }
          continue;
        }
        const r = typeof i == "string" ? mt(s) : null;
        r && e.add(r);
      }
  return [...e].sort();
}
function on(t) {
  if (t.length === 0)
    return "";
  const e = t.map((n) => `  ${n}: inherit;`).join(`
`);
  return `${sn} {
${e}
}`;
}
function cn(t, e) {
  const n = on(e);
  n && kt(t, n, "@wippy-fe/css-variables-bridge");
}
function ln(t, e) {
  const s = (e ?? nn).map(async (i) => {
    const r = Xt[i];
    if (!r)
      return console.warn(`[wippy-fe/webcomponent-core] hostCss key "${i}" is undefined — skipping. Remove it from hostCssKeys if the CSS was removed.`), null;
    try {
      return await Zt(r);
    } catch (o) {
      return console.warn(`[wippy-fe/webcomponent-core] Failed to load hostCss "${i}" (${r}):`, o), null;
    }
  });
  return Promise.all(s).then((i) => {
    for (const r of i) {
      if (!r)
        continue;
      const o = document.createElement("style");
      o.textContent = r, o.setAttribute("role", "@wippy-fe/host-css"), t.appendChild(o);
    }
  });
}
function an(t, e) {
  const n = document.createElement("style");
  n.textContent = e, t.appendChild(n);
}
function kt(t, e, n) {
  if (typeof CSSStyleSheet < "u" && "replaceSync" in CSSStyleSheet.prototype) {
    const i = new CSSStyleSheet();
    i.replaceSync(e), t.adoptedStyleSheets = [...t.adoptedStyleSheets, i];
    return;
  }
  const s = document.createElement("style");
  s.setAttribute("role", n), s.textContent = e, t.appendChild(s);
}
function un(t, e) {
  kt(t, e, "@wippy-fe/custom-css");
}
function Vt(t) {
  return t.__wippyHost ?? null;
}
function fn(t) {
  return t.replace(/-([a-z])/g, (e, n) => n.toUpperCase());
}
function hn(t, e, n) {
  switch (n.type) {
    case "string":
      return { value: e };
    case "number": {
      const s = Number.parseFloat(e);
      return Number.isNaN(s) ? { value: void 0, error: `Invalid ${t}: expected a number` } : { value: s };
    }
    case "integer": {
      const s = Number.parseInt(e, 10);
      return Number.isNaN(s) ? { value: void 0, error: `Invalid ${t}: expected an integer` } : { value: s };
    }
    case "boolean":
      return { value: e !== "false" };
    case "array":
    case "object":
      try {
        const s = JSON.parse(e);
        return n.type === "array" && !Array.isArray(s) ? { value: void 0, error: `Invalid ${t}: expected a JSON array` } : { value: s };
      } catch {
        return { value: void 0, error: `Invalid ${t}: must be valid JSON` };
      }
    default:
      return { value: e };
  }
}
function U(t, e) {
  const n = {}, s = [];
  for (const [i, r] of Object.entries(e.properties)) {
    const o = t.getAttribute(i), l = fn(i);
    if (o === null) {
      r.default !== void 0 && (n[l] = r.default);
      continue;
    }
    const a = hn(i, o, r);
    a.error ? s.push(a.error) : n[l] = a.value;
  }
  return { props: n, errors: s };
}
var pn = class {
  constructor(t, e) {
    y(this, "_props"), y(this, "_errors"), y(this, "_content"), y(this, "_hostVisibility"), y(this, "_propsListeners", /* @__PURE__ */ new Set()), y(this, "_contentListeners", /* @__PURE__ */ new Set()), y(this, "_hostVisibilityListeners", /* @__PURE__ */ new Set()), y(this, "_disposed", !1), y(this, "_emitToDom"), y(this, "props"), y(this, "events"), y(this, "content"), y(this, "hostVisibility"), this._props = t.props, this._errors = t.errors, this._content = t.content, this._hostVisibility = t.hostVisibility, this._emitToDom = e;
    const n = this;
    this.props = {
      get value() {
        return n._props;
      },
      get errors() {
        return n._errors;
      },
      subscribe(s, i) {
        return n._subscribeProps(s, i);
      }
    }, this.events = {
      emit(s, i) {
        n._disposed || n._emitToDom(s, i);
      }
    }, this.content = t.hasContent ? {
      get value() {
        return n._content;
      },
      subscribe(s, i) {
        return n._subscribeContent(s, i);
      }
    } : null, this.hostVisibility = {
      get value() {
        return n._hostVisibility;
      },
      subscribe(s, i) {
        return n._subscribeHostVisibility(s, i);
      }
    };
  }
  /** @internal */
  notifyProps(t, e) {
    if (!this._disposed) {
      this._props = t, this._errors = e;
      for (const n of this._propsListeners)
        n(t, e);
    }
  }
  /** @internal */
  notifyContent(t) {
    if (!this._disposed) {
      this._content = t;
      for (const e of this._contentListeners)
        e(t);
    }
  }
  /** @internal */
  notifyHostVisibility(t, e) {
    if (!(this._disposed || t === e)) {
      this._hostVisibility = t;
      for (const n of this._hostVisibilityListeners)
        n(t, e);
    }
  }
  /** @internal */
  dispose() {
    this._disposed || (this._disposed = !0, this._propsListeners.clear(), this._contentListeners.clear(), this._hostVisibilityListeners.clear());
  }
  _subscribeProps(t, e) {
    if (this._disposed || e?.signal?.aborted)
      return () => {
      };
    this._propsListeners.add(t), e?.immediate && t(this._props, this._errors);
    const n = () => {
      this._propsListeners.delete(t), e?.signal?.removeEventListener("abort", n);
    };
    return e?.signal?.addEventListener("abort", n, { once: !0 }), n;
  }
  _subscribeContent(t, e) {
    if (this._disposed || e?.signal?.aborted)
      return () => {
      };
    this._contentListeners.add(t), e?.immediate && t(this._content);
    const n = () => {
      this._contentListeners.delete(t), e?.signal?.removeEventListener("abort", n);
    };
    return e?.signal?.addEventListener("abort", n, { once: !0 }), n;
  }
  _subscribeHostVisibility(t, e) {
    if (this._disposed || e?.signal?.aborted)
      return () => {
      };
    this._hostVisibilityListeners.add(t), e?.immediate && t(this._hostVisibility, this._hostVisibility);
    const n = () => {
      this._hostVisibilityListeners.delete(t), e?.signal?.removeEventListener("abort", n);
    };
    return e?.signal?.addEventListener("abort", n, { once: !0 }), n;
  }
}, z, dn = class extends HTMLElement {
  constructor() {
    super(), y(this, "_internals"), y(this, "_contentObserver", null), y(this, "_initialized", !1), y(this, "_container", null), tn(this, z, null), y(this, "_attachment", 0), y(this, "_reactive", null), y(this, "_lastProps", null), y(this, "_lastErrors", []), y(this, "_lastContent", null), y(this, "_themeUnsub", null), y(this, "_hostVisible", null), this._internals = this.attachInternals(), this._hostVisible = dt(this);
  }
  /**
   * Override to provide the component's configuration.
   * Must be static because `observedAttributes` reads it before construction.
   *
   * Specify the generic to get typed `validateProps`:
   * ```ts
   * static get wippyConfig(): WippyElementConfig<MyProps> { ... }
   * ```
   */
  static get wippyConfig() {
    return { propsSchema: { properties: {} } };
  }
  /**
   * Derived from the props schema + any `extraObservedAttributes`.
   */
  static get observedAttributes() {
    const t = this.wippyConfig, e = Object.keys(t.propsSchema.properties), n = t.extraObservedAttributes ?? [];
    return [.../* @__PURE__ */ new Set([...e, ...n, Q])];
  }
  /**
   * Host-owned logical activity. `null` means no host manages this element.
   * It is not CSS visibility or viewport intersection.
   */
  get hostVisible() {
    return this._hostVisible;
  }
  /**
   * Panel-scoped `host` wrapper attached by the managed-layout shell's
   * content resolvers (`ComponentResolver` / `WebComponentPackageLoader`).
   *
   * Inside a managed-layout panel, this is a wrapper around the universal
   * `host` API where context-aware calls (`layout.broadcast / send / on`)
   * are routed through the panel-bound bus — so `sourcePanelId` is
   * attributed correctly without postMessage indirection. Layout
   * mutations and other host methods pass through unchanged.
   *
   * `null` outside a managed-layout context (compat shell, chat sidebar,
   * standalone playground). Subclass code that needs a host in those
   * cases can fall back to `import { host } from '@wippy-fe/proxy'`.
   */
  get host() {
    return Vt(this);
  }
  /**
   * Emit a CustomEvent that bubbles and crosses shadow DOM boundaries.
   */
  emitEvent(t, e) {
    this.dispatchEvent(new CustomEvent(t, {
      bubbles: !0,
      composed: !0,
      detail: e
    }));
  }
  /**
   * Opt-in reactive adapter — framework-agnostic. Subscribe to prop
   * changes, content changes, or emit typed events from a non-Vue
   * consumer without re-rolling reactivity.
   *
   * ```ts
   * class MyEl extends WippyElement<{ count: number }, { tick: { n: number } }> {
   *   protected onMount() {
   *     const ctrl = new AbortController()
   *     this.reactive.props.subscribe(({ count }) => {
   *       this.shadowRoot!.querySelector('.n')!.textContent = String(count)
   *     }, { signal: ctrl.signal, immediate: true })
   *   }
   *   tick(n: number) { this.reactive.events.emit('tick', { n }) }
   * }
   * ```
   *
   * Allocation cost is zero unless this getter is touched. Disposed on
   * `disconnectedCallback`; a fresh adapter is allocated on the next
   * access after reconnect.
   */
  get reactive() {
    if (!this._reactive) {
      const t = this.constructor.wippyConfig, e = !!t.contentTemplate;
      let n, s;
      if (this._lastProps !== null)
        n = this._lastProps, s = this._lastErrors;
      else {
        const r = U(this, t.propsSchema);
        t.validateProps && r.errors.push(...t.validateProps(r.props)), n = r.props, s = r.errors, this._lastProps = n, this._lastErrors = s;
      }
      const i = e ? this._lastContent ?? this._extractContent(t.contentTemplate) : null;
      e && this._lastContent === null && (this._lastContent = i), this._reactive = new pn(
        { props: n, errors: s, content: i, hasContent: e, hostVisibility: this._hostVisible },
        this.emitEvent.bind(this)
      );
    }
    return this._reactive;
  }
  // ── Lifecycle ──────────────────────────────────────────────
  connectedCallback() {
    const t = ++this._attachment;
    this._internals.states.add("loading");
    try {
      const e = this.constructor.wippyConfig, n = this._initialized, s = Ze(this, z) ?? en(this, z, this.shadowRoot ?? this.attachShadow({ mode: e.shadowMode ?? "open" }));
      let i;
      if (this._container)
        i = this._container;
      else {
        if (this.onInit(s), t !== this._attachment)
          return;
        e.inlineCss && an(s, e.inlineCss);
        try {
          const f = tt?.theming, u = rn(
            f?.global?.cssVariables,
            f?.children?.cssVariables
          );
          cn(s, u);
        } catch {
        }
        if (e.customCss !== !1)
          try {
            const f = tt?.theming, u = [f?.global?.customCSS, f?.children?.customCSS].filter(Boolean).join(`
`);
            u && un(s, u);
          } catch {
          }
        (e.hostCssKeys === void 0 || e.hostCssKeys.length > 0) && ln(s, e.hostCssKeys), i = document.createElement("div"), i.setAttribute("data-wippy-theme-root", "");
        const c = e.containerClasses ?? [];
        c.length > 0 && i.classList.add(...c), s.appendChild(i), this._container = i, Gt(xt);
      }
      this._applyTheme(), this._themeUnsub || (this._themeUnsub = Yt("@theme", (c) => this._applyTheme(c)));
      const { props: r, errors: o } = U(this, e.propsSchema);
      e.validateProps && o.push(...e.validateProps(r));
      const l = r;
      this._lastProps = l, this._lastErrors = o;
      let a = null;
      if (e.contentTemplate && (a = this._extractContent(e.contentTemplate), this._lastContent = a, this._contentObserver = new MutationObserver(() => {
        const c = this._extractContent(e.contentTemplate);
        this._lastContent = c, this._reactive?.notifyContent(c), this.onContentChanged(c);
      }), this._contentObserver.observe(this, {
        childList: !0,
        characterData: !0,
        subtree: !0
      })), this.onMount(s, i, l, o, a, n), t !== this._attachment)
        return;
      this._internals.states.delete("loading"), this._internals.states.add("ready"), n || (this._initialized = !0), this.onReady(), t === this._attachment && this.emitEvent("load");
    } catch (e) {
      if (t !== this._attachment || (this.onError(e), t !== this._attachment))
        return;
      this._internals.states.delete("loading"), this._internals.states.add("error"), this.emitEvent("error", {
        message: e instanceof Error ? e.message : String(e),
        error: e
      });
    }
  }
  /**
   * Applies a forced theme mode to this host element AND the shadow container.
   * The container class drives in-shadow selectors (Tailwind `dark:` utilities,
   * `.w-theme-dark &`); the host-element class drives `:host(.w-theme-*)`
   * selectors. On `@theme` broadcasts the resolved `mode` is passed in directly
   * (don't re-read `getThemeMode()` — the proxy's config-vs-emit order isn't a
   * contract); on the initial connect it defaults to the host's current mode.
   * No-op for an older proxy without `getThemeMode` — `applyThemeMode` clamps
   * `undefined` to 'auto'.
   */
  _applyTheme(t = Jt.getThemeMode?.()) {
    V(t, this), this._container && V(t, this._container);
  }
  disconnectedCallback() {
    const t = ++this._attachment;
    this._themeUnsub && (this._themeUnsub(), this._themeUnsub = null), V("auto", this), this._container && V("auto", this._container), this._contentObserver && (this._contentObserver.disconnect(), this._contentObserver = null), this.onUnmount(), t === this._attachment && (this.emitEvent("unload"), t === this._attachment && (this._internals.states.clear(), this._reactive?.dispose(), this._reactive = null, this._lastProps = null, this._lastErrors = [], this._lastContent = null, delete this.__wippyHost, delete this.__wippyHostBus));
  }
  attributeChangedCallback(t, e, n) {
    if (e === n)
      return;
    if (t === Q) {
      const l = this._hostVisible, a = dt(this);
      if (a === l)
        return;
      this._hostVisible = a, this.isConnected && this._initialized && (this._reactive?.notifyHostVisibility(a, l), this.onHostVisibilityChanged(a, l));
      return;
    }
    const s = this.constructor.wippyConfig, { props: i, errors: r } = U(this, s.propsSchema);
    s.validateProps && r.push(...s.validateProps(i));
    const o = i;
    this._lastProps = o, this._lastErrors = r, this._reactive?.notifyProps(o, r), this.onPropsChanged(o, r);
  }
  // ── Hooks ──────────────────────────────────────────────────
  /** Called right after shadow DOM is attached, before CSS or container. */
  onInit(t) {
  }
  /** Called after internals state is set to ready, before the `load` event. */
  onReady() {
  }
  /** Called when connectedCallback throws. Default logs to console. */
  onError(t) {
    console.error(`${this.constructor.name} initialization failed:`, t);
  }
  /** Called when observed attributes change. Override to update framework state. */
  onPropsChanged(t, e) {
  }
  /**
   * Called when the host changes logical activity. `null` means unmanaged.
   * This does not imply a DOM remount or a CSS/viewport visibility change.
   */
  onHostVisibilityChanged(t, e) {
  }
  /**
   * Extract text from a child `<template data-type="...">` element.
   *
   * A template keeps its children in one of two places. Parsed HTML (page
   * markup, `innerHTML`) puts them in `template.content`, a DocumentFragment.
   * DOM APIs add them as the template element's own child nodes and leave
   * `template.content` empty: that is how a Vue SFC sets
   * `<template data-type="...">{{ text }}</template>`. The content fragment is
   * read first, then the element's own children. Only text is returned, never
   * markup, in both cases.
   */
  _extractContent(t) {
    const e = this.querySelector(`template[data-type="${t}"]`);
    return e ? e.content.textContent?.trim() || e.textContent?.trim() || "" : null;
  }
  /** Called when child `<template>` content changes. Override to update framework state. */
  onContentChanged(t) {
  }
};
z = /* @__PURE__ */ new WeakMap();
function mn(t) {
  return t.__wippyHostBus ?? null;
}
function gn(t) {
  return t.dataset.wippyPanelId ?? null;
}
/*!
 * pinia v4.1.1
 * (c) 2026 Eduardo San Martin Morote
 * @license MIT
 */
let Rt;
const Ft = (t) => Rt = t, yn = () => Wt() && G(jt) || Rt, jt = (
  /* istanbul ignore next */
  Symbol()
);
function bn() {
  const t = qt(!0), e = t.run(() => I({}));
  let n = [], s = [];
  const i = Kt({
    install(r) {
      Ft(i), i._a = r, r.provide(jt, i), r.config.globalProperties.$pinia = i, s.forEach((o) => n.push(o)), s = [];
    },
    use(r) {
      return this._a ? n.push(r) : s.push(r), this;
    },
    _p: n,
    _a: null,
    _e: t,
    _s: /* @__PURE__ */ new Map(),
    state: e
  });
  return i;
}
var _n = Object.defineProperty, vn = (t, e, n) => e in t ? _n(t, e, { enumerable: !0, configurable: !0, writable: !0, value: n }) : t[e] = n, E = (t, e, n) => vn(t, typeof e != "symbol" ? e + "" : e, n);
function An(t, e) {
  return { lazyConfig: t, mountLifecycle: !0, lazyUi: e };
}
function gt(t, e, n) {
  const s = t.createElement("div"), i = n ? e.failed : e.loading;
  s.dataset.lazyState = n ? "failed" : "loading", s.setAttribute("role", n ? "alert" : "status"), s.setAttribute("aria-label", i), s.style.cssText = "display:grid;place-items:center;text-align:center;";
  const r = e.surface === "page";
  if (s.style.cssText += r ? "block-size:100%;min-block-size:0;" : "min-block-size:2rem;font-size:.875rem;", n)
    s.style.color = "var(--p-danger-500, currentColor)", s.textContent = !r && e.iconOnly ? "⚠" : i, !r && e.iconOnly && (s.title = i);
  else {
    const o = t.createElement("style");
    o.textContent = '@media (prefers-reduced-motion: no-preference) { [data-lazy-state="loading"] > [data-wippy-spinner] { animation: wippy-lazy-spin 1s linear infinite; } } @keyframes wippy-lazy-spin { to { transform: rotate(1turn); } }';
    const l = t.createElement("span");
    l.dataset.wippySpinner = "", l.setAttribute("aria-hidden", "true"), l.style.cssText = "display:block;box-sizing:border-box;inline-size:1em;block-size:1em;border:2px solid var(--p-surface-300, currentColor);border-top-color:var(--p-primary-color, currentColor);border-radius:50%;", l.style.fontSize = r ? "2rem" : "1em", s.append(o, l);
  }
  return s;
}
var zt = /* @__PURE__ */ Symbol("wippy:emit"), Nt = /* @__PURE__ */ Symbol("wippy:props"), wn = /* @__PURE__ */ Symbol("wippy:props_error"), Cn = /* @__PURE__ */ Symbol("wippy:content"), Sn = /* @__PURE__ */ Symbol("wippy:panel-id"), xn = /* @__PURE__ */ Symbol("wippy:layout-bus"), En = /* @__PURE__ */ Symbol("wippy:host"), In = /* @__PURE__ */ Symbol("wippy:host-visibility");
function On() {
  const t = G(Nt);
  if (!t)
    throw new Error("useProps() must be called inside a WippyVueElement");
  return t;
}
function Ln() {
  const t = G(zt);
  if (!t)
    throw new Error("useEvents() must be called inside a WippyVueElement");
  return t;
}
var R = /* @__PURE__ */ new WeakMap();
function yt(t, e) {
  const n = R.get(t);
  if (n)
    return n;
  const s = Promise.resolve().then(e);
  return R.set(t, s), s.catch(() => {
    R.get(t) === s && R.delete(t);
  }), s;
}
var kn = class extends dn {
  constructor() {
    super(...arguments), E(this, "_vueApp", null), E(this, "_mountingApp", !1), E(this, "_mountState", "idle"), E(this, "_feedback", null), E(this, "_propsRef", I({})), E(this, "_errorsRef", I([])), E(this, "_contentRef", I(null)), E(this, "_hostVisibilityRef", I(null)), E(this, "_bridgeAbort", null);
  }
  /**
   * Override to provide Vue-specific configuration.
   */
  static get vueConfig() {
    throw new Error("WippyVueElement subclass must override static get vueConfig()");
  }
  /** Prepare the implementation without creating a Vue or Pinia instance. */
  static async preloadImplementation() {
    const t = this.vueConfig;
    t.mountLifecycle && !t.rootComponent && t.lazyConfig && await yt(this, t.lazyConfig);
  }
  /** Undefined on configurations that use only the legacy load event. */
  get wippyMountState() {
    return this.constructor.vueConfig.mountLifecycle ? this._mountState : void 0;
  }
  onMount(t, e, n, s, i, r) {
    const o = this.constructor, l = o.vueConfig, a = new AbortController();
    this._bridgeAbort = a;
    const c = () => !a.signal.aborted && this._bridgeAbort === a;
    this._mountState = "mounting", this._propsRef.value = n, this._errorsRef.value = s, this._contentRef.value = i ?? null, this._hostVisibilityRef.value = this.hostVisible;
    for (const u of s)
      if (this.emitEvent("invalid", { message: u }), !c())
        return;
    this.reactive.props.subscribe((u, p) => {
      this._propsRef.value = u, this._errorsRef.value = [...p];
      for (const h of p)
        this.emitEvent("invalid", { message: h });
    }, { signal: a.signal }), this.reactive.content && this.reactive.content.subscribe((u) => {
      this._contentRef.value = u;
    }, { signal: a.signal }), this.reactive.hostVisibility.subscribe((u) => {
      this._hostVisibilityRef.value = u;
    }, { signal: a.signal });
    const f = (u) => {
      if (!c())
        return;
      const p = yn(), h = Qt(u.rootComponent);
      let b = !1, g = !1, d, x;
      this._mountingApp = !0;
      try {
        const S = bn();
        if (u.piniaPlugins)
          for (const _ of u.piniaPlugins)
            S.use(_);
        h.use(S);
        for (const _ of u.plugins ?? [])
          h.use(_);
        if (h.provide(Nt, this._propsRef), h.provide(wn, this._errorsRef), h.provide(zt, this.emitEvent.bind(this)), h.provide(Cn, this._contentRef), h.provide(In, this._hostVisibilityRef), h.provide(Sn, gn(this)), h.provide(xn, mn(this)), h.provide(En, Vt(this)), u.providers?.(h, this), !c())
          return;
        if (x = h.config.errorHandler, l.mountLifecycle && (h.config.errorHandler = (_, C, v) => {
          g || (d = _), g = !0, x?.(_, C, v);
        }), h.mount(e), b = !0, g)
          throw d;
        c() && (this._vueApp = h);
      } finally {
        l.mountLifecycle && b && (h.config.errorHandler = x);
        try {
          b && (g || !c()) && h.unmount();
        } finally {
          Ft(p), this._mountingApp = !1;
        }
      }
      l.mountLifecycle && queueMicrotask(() => {
        c() && this.isConnected && (this._mountState = "mounted", this.dispatchEvent(new Event("wippy-mounted")));
      });
    };
    if (l.rootComponent) {
      if (this._mountingApp && l.mountLifecycle) {
        queueMicrotask(() => {
          try {
            f(l);
          } catch (u) {
            c() && (this._mountState = "failed", this.emitEvent("error", { message: u instanceof Error ? u.message : String(u), error: u }));
          }
        });
        return;
      }
      try {
        f(l);
      } catch (u) {
        if (c())
          throw this._mountState = "failed", u;
      }
    } else if (l.lazyConfig) {
      const u = e.ownerDocument, p = l.lazyUi;
      p?.surface === "page" && (e.style.blockSize = "100%", e.style.minBlockSize = "0");
      let h = !1, b, g;
      const d = () => {
        clearTimeout(b), clearTimeout(g), this._feedback?.remove(), this._feedback = null;
      };
      a.signal.addEventListener("abort", d, { once: !0 });
      const x = () => {
        if (!c() || h)
          return;
        const v = p ? gt(u, p, !1) : u.createElement("wippy-loading");
        v.setAttribute("no-bg", ""), this._feedback = v, e.appendChild(v);
      }, S = (v) => {
        if (!c())
          return;
        h = !0, d(), this._mountState = "failed";
        const m = p?.failed ?? (v instanceof Error ? v.message : String(v)), w = p ? gt(u, p, !0) : u.createElement("wippy-error");
        p || (w.setAttribute("title", "Failed to load"), w.setAttribute("message", m)), this._feedback = w, e.appendChild(w), this.emitEvent("error", p ? { message: m, error: v } : { message: m });
      }, _ = p?.delay ?? (p?.surface === "compact" ? 200 : 0);
      _ > 0 ? b = setTimeout(x, _) : x(), p && (g = setTimeout(() => S(new Error("The component did not load in time.")), p.timeout ?? 3e4)), (l.mountLifecycle ? yt(o, l.lazyConfig) : l.lazyConfig()).then((v) => {
        !c() || h || (h = !0, d(), f(v));
      }, (v) => {
        h || S(v);
      }).catch(S);
    } else
      throw this._mountState = "failed", new Error("WippyVueElement vueConfig must provide rootComponent or lazyConfig");
  }
  onUnmount() {
    this._bridgeAbort?.abort(), this._bridgeAbort = null, this._mountState = "idle", this._feedback?.remove(), this._feedback = null;
    const t = this._vueApp;
    this._vueApp = null, t?.unmount();
  }
};
export {
  kn as W,
  Ln as a,
  An as l,
  On as u
};
