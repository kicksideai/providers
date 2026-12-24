import { defineComponent as Et, ref as S, shallowRef as Jt, onMounted as It, watch as Pt, onUnmounted as Xt, h as ot, nextTick as Zt, hasInjectionContext as te, inject as nt, effectScope as ee, markRaw as ne, createApp as ie, computed as at, openBlock as A, createElementBlock as O, createElementVNode as q, normalizeClass as se, toDisplayString as K, createCommentVNode as F } from "vue";
import { config as ct, addIcons as re, on as oe, applyThemeMode as N, host as ae, hostCss as ce, loadCss as le, loadByTagName as ue, api as pe, define as fe } from "@wippy-fe/proxy";
const Tt = /^[a-z0-9]+(-[a-z0-9]+)*$/, U = (t, e, n, s = "") => {
  const i = t.split(":");
  if (t.slice(0, 1) === "@") {
    if (i.length < 2 || i.length > 3) return null;
    s = i.shift().slice(1);
  }
  if (i.length > 3 || !i.length) return null;
  if (i.length > 1) {
    const c = i.pop(), l = i.pop(), a = {
      provider: i.length > 0 ? i[0] : s,
      prefix: l,
      name: c
    };
    return e && !M(a) ? null : a;
  }
  const r = i[0], o = r.split("-");
  if (o.length > 1) {
    const c = {
      provider: s,
      prefix: o.shift(),
      name: o.join("-")
    };
    return e && !M(c) ? null : c;
  }
  if (n && s === "") {
    const c = {
      provider: s,
      prefix: "",
      name: r
    };
    return e && !M(c, n) ? null : c;
  }
  return null;
}, M = (t, e) => t ? !!((e && t.prefix === "" || t.prefix) && t.name) : !1;
function he(t, e) {
  const n = t.icons, s = t.aliases || /* @__PURE__ */ Object.create(null), i = /* @__PURE__ */ Object.create(null);
  function r(o) {
    if (n[o]) return i[o] = [];
    if (!(o in i)) {
      i[o] = null;
      const c = s[o] && s[o].parent, l = c && r(c);
      l && (i[o] = [c].concat(l));
    }
    return i[o];
  }
  return Object.keys(n).concat(Object.keys(s)).forEach(r), i;
}
const At = Object.freeze({
  left: 0,
  top: 0,
  width: 16,
  height: 16
}), H = Object.freeze({
  rotate: 0,
  vFlip: !1,
  hFlip: !1
}), W = Object.freeze({
  ...At,
  ...H
}), J = Object.freeze({
  ...W,
  body: "",
  hidden: !1
});
function de(t, e) {
  const n = {};
  !t.hFlip != !e.hFlip && (n.hFlip = !0), !t.vFlip != !e.vFlip && (n.vFlip = !0);
  const s = ((t.rotate || 0) + (e.rotate || 0)) % 4;
  return s && (n.rotate = s), n;
}
function lt(t, e) {
  const n = de(t, e);
  for (const s in J) s in H ? s in t && !(s in n) && (n[s] = H[s]) : s in e ? n[s] = e[s] : s in t && (n[s] = t[s]);
  return n;
}
function me(t, e, n) {
  const s = t.icons, i = t.aliases || /* @__PURE__ */ Object.create(null);
  let r = {};
  function o(c) {
    r = lt(s[c] || i[c], r);
  }
  return o(e), n.forEach(o), lt(t, r);
}
function Ot(t, e) {
  const n = [];
  if (typeof t != "object" || typeof t.icons != "object") return n;
  t.not_found instanceof Array && t.not_found.forEach((i) => {
    e(i, null), n.push(i);
  });
  const s = he(t);
  for (const i in s) {
    const r = s[i];
    r && (e(i, me(t, i, r)), n.push(i));
  }
  return n;
}
const ge = {
  provider: "",
  aliases: {},
  not_found: {},
  ...At
};
function Q(t, e) {
  for (const n in e) if (n in t && typeof t[n] != typeof e[n]) return !1;
  return !0;
}
function Vt(t) {
  if (typeof t != "object" || t === null) return null;
  const e = t;
  if (typeof e.prefix != "string" || !t.icons || typeof t.icons != "object" || !Q(t, ge)) return null;
  const n = e.icons;
  for (const i in n) {
    const r = n[i];
    if (!i || typeof r.body != "string" || !Q(r, J)) return null;
  }
  const s = e.aliases || /* @__PURE__ */ Object.create(null);
  for (const i in s) {
    const r = s[i], o = r.parent;
    if (!i || typeof o != "string" || !n[o] && !s[o] || !Q(r, J)) return null;
  }
  return e;
}
const ut = /* @__PURE__ */ Object.create(null);
function be(t, e) {
  return {
    provider: t,
    prefix: e,
    icons: /* @__PURE__ */ Object.create(null),
    missing: /* @__PURE__ */ new Set()
  };
}
function P(t, e) {
  const n = ut[t] || (ut[t] = /* @__PURE__ */ Object.create(null));
  return n[e] || (n[e] = be(t, e));
}
function Lt(t, e) {
  return Vt(e) ? Ot(e, (n, s) => {
    s ? t.icons[n] = s : t.missing.add(n);
  }) : [];
}
function ve(t, e, n) {
  try {
    if (typeof n.body == "string")
      return t.icons[e] = { ...n }, !0;
  } catch {
  }
  return !1;
}
let R = !1;
function Rt(t) {
  return typeof t == "boolean" && (R = t), R;
}
function ye(t) {
  const e = typeof t == "string" ? U(t, !0, R) : t;
  if (e) {
    const n = P(e.provider, e.prefix), s = e.name;
    return n.icons[s] || (n.missing.has(s) ? null : void 0);
  }
}
function _e(t, e) {
  const n = U(t, !0, R);
  if (!n) return !1;
  const s = P(n.provider, n.prefix);
  return e ? ve(s, n.name, e) : (s.missing.add(n.name), !0);
}
function jt(t, e) {
  if (typeof t != "object") return !1;
  if (typeof e != "string" && (e = t.provider || ""), R && !e && !t.prefix) {
    let i = !1;
    return Vt(t) && (t.prefix = "", Ot(t, (r, o) => {
      _e(r, o) && (i = !0);
    })), i;
  }
  const n = t.prefix;
  if (!M({
    prefix: n,
    name: "a"
  })) return !1;
  const s = P(e, n);
  return !!Lt(s, t);
}
const Ft = Object.freeze({
  width: null,
  height: null
}), Nt = Object.freeze({
  ...Ft,
  ...H
}), xe = /(-?[0-9.]*[0-9]+[0-9.]*)/g, ke = /^-?[0-9.]*[0-9]+[0-9.]*$/g;
function pt(t, e, n) {
  if (e === 1) return t;
  if (n = n || 100, typeof t == "number") return Math.ceil(t * e * n) / n;
  if (typeof t != "string") return t;
  const s = t.split(xe);
  if (s === null || !s.length) return t;
  const i = [];
  let r = s.shift(), o = ke.test(r);
  for (; ; ) {
    if (o) {
      const c = parseFloat(r);
      isNaN(c) ? i.push(r) : i.push(Math.ceil(c * e * n) / n);
    } else i.push(r);
    if (r = s.shift(), r === void 0) return i.join("");
    o = !o;
  }
}
function we(t, e = "defs") {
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
function Ce(t, e) {
  return t ? "<defs>" + t + "</defs>" + e : e;
}
function Se(t, e, n) {
  const s = we(t);
  return Ce(s.defs, e + s.content + n);
}
const Ee = (t) => t === "unset" || t === "undefined" || t === "none";
function Ie(t, e) {
  const n = {
    ...W,
    ...t
  }, s = {
    ...Nt,
    ...e
  }, i = {
    left: n.left,
    top: n.top,
    width: n.width,
    height: n.height
  };
  let r = n.body;
  [n, s].forEach((b) => {
    const p = [], m = b.hFlip, k = b.vFlip;
    let _ = b.rotate;
    m ? k ? _ += 2 : (p.push("translate(" + (i.width + i.left).toString() + " " + (0 - i.top).toString() + ")"), p.push("scale(-1 1)"), i.top = i.left = 0) : k && (p.push("translate(" + (0 - i.left).toString() + " " + (i.height + i.top).toString() + ")"), p.push("scale(1 -1)"), i.top = i.left = 0);
    let C;
    switch (_ < 0 && (_ -= Math.floor(_ / 4) * 4), _ = _ % 4, _) {
      case 1:
        C = i.height / 2 + i.top, p.unshift("rotate(90 " + C.toString() + " " + C.toString() + ")");
        break;
      case 2:
        p.unshift("rotate(180 " + (i.width / 2 + i.left).toString() + " " + (i.height / 2 + i.top).toString() + ")");
        break;
      case 3:
        C = i.width / 2 + i.left, p.unshift("rotate(-90 " + C.toString() + " " + C.toString() + ")");
    }
    _ % 2 === 1 && (i.left !== i.top && (C = i.left, i.left = i.top, i.top = C), i.width !== i.height && (C = i.width, i.width = i.height, i.height = C)), p.length && (r = Se(r, '<g transform="' + p.join(" ") + '">', "</g>"));
  });
  const o = s.width, c = s.height, l = i.width, a = i.height;
  let f, u;
  o === null ? (u = c === null ? "1em" : c === "auto" ? a : c, f = pt(u, l / a)) : (f = o === "auto" ? l : o, u = c === null ? pt(f, a / l) : c === "auto" ? a : c);
  const d = {}, h = (b, p) => {
    Ee(p) || (d[b] = p.toString());
  };
  h("width", f), h("height", u);
  const v = [
    i.left,
    i.top,
    l,
    a
  ];
  return d.viewBox = v.join(" "), {
    attributes: d,
    viewBox: v,
    body: r
  };
}
const Pe = /\sid="(\S+)"/g, ft = /* @__PURE__ */ new Map();
function Te(t) {
  t = t.replace(/[0-9]+$/, "") || "a";
  const e = ft.get(t) || 0;
  return ft.set(t, e + 1), e ? `${t}${e}` : t;
}
function Ae(t) {
  const e = [];
  let n;
  for (; n = Pe.exec(t); ) e.push(n[1]);
  if (!e.length) return t;
  const s = "suffix" + (Math.random() * 16777216 | Date.now()).toString(16);
  return e.forEach((i) => {
    const r = Te(i), o = i.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    t = t.replace(new RegExp('([#;"])(' + o + ')([")]|\\.[a-z])', "g"), "$1" + r + s + "$3");
  }), t = t.replace(new RegExp(s, "g"), ""), t;
}
const X = /* @__PURE__ */ Object.create(null);
function Oe(t, e) {
  X[t] = e;
}
function Z(t) {
  return X[t] || X[""];
}
function it(t) {
  let e;
  if (typeof t.resources == "string") e = [t.resources];
  else if (e = t.resources, !(e instanceof Array) || !e.length) return null;
  return {
    resources: e,
    path: t.path || "/",
    maxURL: t.maxURL || 500,
    rotate: t.rotate || 750,
    timeout: t.timeout || 5e3,
    random: t.random === !0,
    index: t.index || 0,
    dataAfterTimeout: t.dataAfterTimeout !== !1
  };
}
const st = /* @__PURE__ */ Object.create(null), V = ["https://api.simplesvg.com", "https://api.unisvg.com"], D = [];
for (; V.length > 0; ) V.length === 1 || Math.random() > 0.5 ? D.push(V.shift()) : D.push(V.pop());
st[""] = it({ resources: ["https://api.iconify.design"].concat(D) });
function Ve(t, e) {
  const n = it(e);
  return n === null ? !1 : (st[t] = n, !0);
}
function rt(t) {
  return st[t];
}
const Le = () => {
  let t;
  try {
    if (t = fetch, typeof t == "function") return t;
  } catch {
  }
};
let ht = Le();
function Re(t, e) {
  const n = rt(t);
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
function je(t) {
  return t === 404;
}
const Fe = (t, e, n) => {
  const s = [], i = Re(t, e), r = "icons";
  let o = {
    type: r,
    provider: t,
    prefix: e,
    icons: []
  }, c = 0;
  return n.forEach((l, a) => {
    c += l.length + 1, c >= i && a > 0 && (s.push(o), o = {
      type: r,
      provider: t,
      prefix: e,
      icons: []
    }, c = l.length), o.icons.push(l);
  }), s.push(o), s;
};
function Ne(t) {
  if (typeof t == "string") {
    const e = rt(t);
    if (e) return e.path;
  }
  return "/";
}
const ze = (t, e, n) => {
  if (!ht) {
    n("abort", 424);
    return;
  }
  let s = Ne(e.provider);
  switch (e.type) {
    case "icons": {
      const r = e.prefix, o = e.icons.join(","), c = new URLSearchParams({ icons: o });
      s += r + ".json?" + c.toString();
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
  ht(t + s).then((r) => {
    const o = r.status;
    if (o !== 200) {
      setTimeout(() => {
        n(je(o) ? "abort" : "next", o);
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
}, Me = {
  prepare: Fe,
  send: ze
};
function zt(t, e) {
  t.forEach((n) => {
    const s = n.loaderCallbacks;
    s && (n.loaderCallbacks = s.filter((i) => i.id !== e));
  });
}
function De(t) {
  t.pendingCallbacksFlag || (t.pendingCallbacksFlag = !0, setTimeout(() => {
    t.pendingCallbacksFlag = !1;
    const e = t.loaderCallbacks ? t.loaderCallbacks.slice(0) : [];
    if (!e.length) return;
    let n = !1;
    const s = t.provider, i = t.prefix;
    e.forEach((r) => {
      const o = r.icons, c = o.pending.length;
      o.pending = o.pending.filter((l) => {
        if (l.prefix !== i) return !0;
        const a = l.name;
        if (t.icons[a]) o.loaded.push({
          provider: s,
          prefix: i,
          name: a
        });
        else if (t.missing.has(a)) o.missing.push({
          provider: s,
          prefix: i,
          name: a
        });
        else
          return n = !0, !0;
        return !1;
      }), o.pending.length !== c && (n || zt([t], r.id), r.callback(o.loaded.slice(0), o.missing.slice(0), o.pending.slice(0), r.abort));
    });
  }));
}
let Be = 0;
function $e(t, e, n) {
  const s = Be++, i = zt.bind(null, n, s);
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
function He(t) {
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
    const r = i.provider, o = i.prefix, c = i.name, l = n[r] || (n[r] = /* @__PURE__ */ Object.create(null)), a = l[o] || (l[o] = P(r, o));
    let f;
    c in a.icons ? f = e.loaded : o === "" || a.missing.has(c) ? f = e.missing : f = e.pending;
    const u = {
      provider: r,
      prefix: o,
      name: c
    };
    f.push(u);
  }), e;
}
function Ue(t, e = !0, n = !1) {
  const s = [];
  return t.forEach((i) => {
    const r = typeof i == "string" ? U(i, e, n) : i;
    r && s.push(r);
  }), s;
}
const We = {
  resources: [],
  index: 0,
  timeout: 2e3,
  rotate: 750,
  random: !1,
  dataAfterTimeout: !1
};
function qe(t, e, n, s) {
  const i = t.resources.length, r = t.random ? Math.floor(Math.random() * i) : t.index;
  let o;
  if (t.random) {
    let g = t.resources.slice(0);
    for (o = []; g.length > 1; ) {
      const w = Math.floor(Math.random() * g.length);
      o.push(g[w]), g = g.slice(0, w).concat(g.slice(w + 1));
    }
    o = o.concat(g);
  } else o = t.resources.slice(r).concat(t.resources.slice(0, r));
  const c = Date.now();
  let l = "pending", a = 0, f, u = null, d = [], h = [];
  typeof s == "function" && h.push(s);
  function v() {
    u && (clearTimeout(u), u = null);
  }
  function b() {
    l === "pending" && (l = "aborted"), v(), d.forEach((g) => {
      g.status === "pending" && (g.status = "aborted");
    }), d = [];
  }
  function p(g, w) {
    w && (h = []), typeof g == "function" && h.push(g);
  }
  function m() {
    return {
      startTime: c,
      payload: e,
      status: l,
      queriesSent: a,
      queriesPending: d.length,
      subscribe: p,
      abort: b
    };
  }
  function k() {
    l = "failed", h.forEach((g) => {
      g(void 0, f);
    });
  }
  function _() {
    d.forEach((g) => {
      g.status === "pending" && (g.status = "aborted");
    }), d = [];
  }
  function C(g, w, T) {
    const j = w !== "success";
    switch (d = d.filter((I) => I !== g), l) {
      case "pending":
        break;
      case "failed":
        if (j || !t.dataAfterTimeout) return;
        break;
      default:
        return;
    }
    if (w === "abort") {
      f = T, k();
      return;
    }
    if (j) {
      f = T, d.length || (o.length ? x() : k());
      return;
    }
    if (v(), _(), !t.random) {
      const I = t.resources.indexOf(g.resource);
      I !== -1 && I !== t.index && (t.index = I);
    }
    l = "completed", h.forEach((I) => {
      I(T);
    });
  }
  function x() {
    if (l !== "pending") return;
    v();
    const g = o.shift();
    if (g === void 0) {
      if (d.length) {
        u = setTimeout(() => {
          v(), l === "pending" && (_(), k());
        }, t.timeout);
        return;
      }
      k();
      return;
    }
    const w = {
      status: "pending",
      resource: g,
      callback: (T, j) => {
        C(w, T, j);
      }
    };
    d.push(w), a++, u = setTimeout(x, t.rotate), n(g, e, w.callback);
  }
  return setTimeout(x), m;
}
function Mt(t) {
  const e = {
    ...We,
    ...t
  };
  let n = [];
  function s() {
    n = n.filter((o) => o().status === "pending");
  }
  function i(o, c, l) {
    const a = qe(e, o, c, (f, u) => {
      s(), l && l(f, u);
    });
    return n.push(a), a;
  }
  function r(o) {
    return n.find((c) => o(c)) || null;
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
function dt() {
}
const G = /* @__PURE__ */ Object.create(null);
function Ke(t) {
  if (!G[t]) {
    const e = rt(t);
    if (!e) return;
    const n = {
      config: e,
      redundancy: Mt(e)
    };
    G[t] = n;
  }
  return G[t];
}
function Qe(t, e, n) {
  let s, i;
  if (typeof t == "string") {
    const r = Z(t);
    if (!r)
      return n(void 0, 424), dt;
    i = r.send;
    const o = Ke(t);
    o && (s = o.redundancy);
  } else {
    const r = it(t);
    if (r) {
      s = Mt(r);
      const o = t.resources ? t.resources[0] : "", c = Z(o);
      c && (i = c.send);
    }
  }
  return !s || !i ? (n(void 0, 424), dt) : s.query(e, i, n)().abort;
}
function mt() {
}
function Ge(t) {
  t.iconsLoaderFlag || (t.iconsLoaderFlag = !0, setTimeout(() => {
    t.iconsLoaderFlag = !1, De(t);
  }));
}
function Ye(t) {
  const e = [], n = [];
  return t.forEach((s) => {
    (s.match(Tt) ? e : n).push(s);
  }), {
    valid: e,
    invalid: n
  };
}
function L(t, e, n) {
  function s() {
    const i = t.pendingIcons;
    e.forEach((r) => {
      i && i.delete(r), t.icons[r] || t.missing.add(r);
    });
  }
  if (n && typeof n == "object") try {
    if (!Lt(t, n).length) {
      s();
      return;
    }
  } catch (i) {
    console.error(i);
  }
  s(), Ge(t);
}
function gt(t, e) {
  t instanceof Promise ? t.then((n) => {
    e(n);
  }).catch(() => {
    e(null);
  }) : e(t);
}
function Je(t, e) {
  t.iconsToLoad ? t.iconsToLoad = t.iconsToLoad.concat(e).sort() : t.iconsToLoad = e, t.iconsQueueFlag || (t.iconsQueueFlag = !0, setTimeout(() => {
    t.iconsQueueFlag = !1;
    const { provider: n, prefix: s } = t, i = t.iconsToLoad;
    if (delete t.iconsToLoad, !i || !i.length) return;
    const r = t.loadIcon;
    if (t.loadIcons && (i.length > 1 || !r)) {
      gt(t.loadIcons(i, s, n), (a) => {
        L(t, i, a);
      });
      return;
    }
    if (r) {
      i.forEach((a) => {
        gt(r(a, s, n), (f) => {
          L(t, [a], f ? {
            prefix: s,
            icons: { [a]: f }
          } : null);
        });
      });
      return;
    }
    const { valid: o, invalid: c } = Ye(i);
    if (c.length && L(t, c, null), !o.length) return;
    const l = s.match(Tt) ? Z(n) : null;
    if (!l) {
      L(t, o, null);
      return;
    }
    l.prepare(n, s, o).forEach((a) => {
      Qe(n, a, (f) => {
        L(t, a.icons, f);
      });
    });
  }));
}
const Xe = (t, e) => {
  const n = Ue(t, !0, Rt()), s = He(n);
  if (!s.pending.length) {
    let l = !0;
    return e && setTimeout(() => {
      l && e(s.loaded, s.missing, s.pending, mt);
    }), () => {
      l = !1;
    };
  }
  const i = /* @__PURE__ */ Object.create(null), r = [];
  let o, c;
  return s.pending.forEach((l) => {
    const { provider: a, prefix: f } = l;
    if (f === c && a === o) return;
    o = a, c = f, r.push(P(a, f));
    const u = i[a] || (i[a] = /* @__PURE__ */ Object.create(null));
    u[f] || (u[f] = []);
  }), s.pending.forEach((l) => {
    const { provider: a, prefix: f, name: u } = l, d = P(a, f), h = d.pendingIcons || (d.pendingIcons = /* @__PURE__ */ new Set());
    h.has(u) || (h.add(u), i[a][f].push(u));
  }), r.forEach((l) => {
    const a = i[l.provider][l.prefix];
    a.length && Je(l, a);
  }), e ? $e(e, s, r) : mt;
};
function Ze(t, e) {
  const n = { ...t };
  for (const s in e) {
    const i = e[s], r = typeof i;
    s in Ft ? (i === null || i && (r === "string" || r === "number")) && (n[s] = i) : r === typeof n[s] && (n[s] = s === "rotate" ? i % 4 : i);
  }
  return n;
}
const tn = /[\s,]+/;
function en(t, e) {
  e.split(tn).forEach((n) => {
    switch (n.trim()) {
      case "horizontal":
        t.hFlip = !0;
        break;
      case "vertical":
        t.vFlip = !0;
    }
  });
}
function nn(t, e = 0) {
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
function sn(t, e) {
  let n = t.indexOf("xlink:") === -1 ? "" : ' xmlns:xlink="http://www.w3.org/1999/xlink"';
  for (const s in e) n += " " + s + '="' + e[s] + '"';
  return '<svg xmlns="http://www.w3.org/2000/svg"' + n + ">" + t + "</svg>";
}
function rn(t) {
  return t.replace(/"/g, "'").replace(/%/g, "%25").replace(/#/g, "%23").replace(/</g, "%3C").replace(/>/g, "%3E").replace(/\s+/g, " ").replace(/:/g, "%3A").replace(/\//g, "%2F");
}
function on(t) {
  return "data:image/svg+xml," + rn(t);
}
function an(t) {
  return 'url("' + on(t) + '")';
}
const bt = {
  ...Nt,
  inline: !1
}, cn = {
  xmlns: "http://www.w3.org/2000/svg",
  "xmlns:xlink": "http://www.w3.org/1999/xlink",
  "aria-hidden": !0,
  role: "img"
}, ln = {
  display: "inline-block"
}, tt = {
  backgroundColor: "currentColor"
}, Dt = {
  backgroundColor: "transparent"
}, vt = {
  Image: "var(--svg)",
  Repeat: "no-repeat",
  Size: "100% 100%"
}, yt = {
  webkitMask: tt,
  mask: tt,
  background: Dt
};
for (const t in yt) {
  const e = yt[t];
  for (const n in vt)
    e[t + n] = vt[n];
}
const B = {};
["horizontal", "vertical"].forEach((t) => {
  const e = t.slice(0, 1) + "Flip";
  B[t + "-flip"] = e, B[t.slice(0, 1) + "-flip"] = e, B[t + "Flip"] = e;
});
function _t(t) {
  return t + (t.match(/^[-0-9.]+$/) ? "px" : "");
}
const xt = (t, e) => {
  const n = Ze(bt, e), s = { ...cn }, i = e.mode || "svg", r = {}, o = e.style, c = typeof o == "object" && !(o instanceof Array) ? o : {};
  for (let b in e) {
    const p = e[b];
    if (p !== void 0)
      switch (b) {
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
          n[b] = p === !0 || p === "true" || p === 1;
          break;
        // Flip as string: 'horizontal,vertical'
        // Handled after this loop, see below.
        case "flip":
          break;
        // Color: override style
        case "color":
          r.color = p;
          break;
        // Rotation as string
        case "rotate":
          typeof p == "string" ? n[b] = nn(p) : typeof p == "number" && (n[b] = p);
          break;
        // Remove aria-hidden
        case "ariaHidden":
        case "aria-hidden":
          p !== !0 && p !== "true" && delete s["aria-hidden"];
          break;
        default: {
          const m = B[b];
          m ? (p === !0 || p === "true" || p === 1) && (n[m] = !0) : bt[b] === void 0 && (s[b] = p);
        }
      }
  }
  typeof e.flip == "string" && en(n, e.flip);
  const l = Ie(t, n), a = l.attributes;
  if (n.inline && (r.verticalAlign = "-0.125em"), i === "svg")
    return s.style = {
      ...r,
      ...c
    }, Object.assign(s, a), s.innerHTML = Ae(l.body), ot("svg", s);
  const { body: f, width: u, height: d } = t, h = i === "mask" || (i === "bg" ? !1 : f.indexOf("currentColor") !== -1), v = sn(f, {
    ...a,
    width: u + "",
    height: d + ""
  });
  return s.style = {
    ...r,
    "--svg": an(v),
    width: _t(a.width),
    height: _t(a.height),
    ...ln,
    ...h ? tt : Dt,
    ...c
  }, ot("span", s);
};
Rt(!0);
Oe("", Me);
if (typeof document < "u" && typeof window < "u") {
  const t = window;
  if (t.IconifyPreload !== void 0) {
    const e = t.IconifyPreload, n = "Invalid IconifyPreload syntax.";
    typeof e == "object" && e !== null && (e instanceof Array ? e : [e]).forEach((s) => {
      try {
        // Check if item is an object and not null/array
        (typeof s != "object" || s === null || s instanceof Array || // Check for 'icons' and 'prefix'
        typeof s.icons != "object" || typeof s.prefix != "string" || // Add icon set
        !jt(s)) && console.error(n);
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
          Ve(n, i) || console.error(s);
        } catch {
          console.error(s);
        }
      }
  }
}
const un = {
  ...W,
  body: ""
};
Et((t, { emit: e }) => {
  const n = S(null);
  function s() {
    n.value && (n.value.abort?.(), n.value = null);
  }
  const i = S(!!t.ssr), r = S(""), o = Jt(null);
  function c() {
    const a = t.icon;
    if (typeof a == "object" && a !== null && typeof a.body == "string")
      return r.value = "", {
        data: a
      };
    let f;
    if (typeof a != "string" || (f = U(a, !1, !0)) === null)
      return null;
    let u = ye(f);
    if (!u) {
      const v = n.value;
      return (!v || v.name !== a) && (u === null ? n.value = {
        name: a
      } : n.value = {
        name: a,
        abort: Xe([f], l)
      }), null;
    }
    s(), r.value !== a && (r.value = a, Zt(() => {
      e("load", a);
    }));
    const d = t.customise;
    if (d) {
      u = Object.assign({}, u);
      const v = d(u.body, f.name, f.prefix, f.provider);
      typeof v == "string" && (u.body = v);
    }
    const h = ["iconify"];
    return f.prefix !== "" && h.push("iconify--" + f.prefix), f.provider !== "" && h.push("iconify--" + f.provider), { data: u, classes: h };
  }
  function l() {
    const a = c();
    a ? a.data !== o.value?.data && (o.value = a) : o.value = null;
  }
  return i.value ? l() : It(() => {
    i.value = !0, l();
  }), Pt(() => t.icon, l), Xt(s), () => {
    const a = o.value;
    if (!a)
      return xt(un, t);
    let f = t;
    return a.classes && (f = {
      ...t,
      class: a.classes.join(" ")
    }), xt({
      ...W,
      ...a.data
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
var et = "data-wippy-visible";
function kt(t) {
  const e = t.getAttribute(et);
  return e === "true" ? !0 : e === "false" ? !1 : null;
}
var pn = Object.defineProperty, Bt = (t) => {
  throw TypeError(t);
}, fn = (t, e, n) => e in t ? pn(t, e, { enumerable: !0, configurable: !0, writable: !0, value: n }) : t[e] = n, y = (t, e, n) => fn(t, typeof e != "symbol" ? e + "" : e, n), $t = (t, e, n) => e.has(t) || Bt("Cannot " + n), hn = (t, e, n) => ($t(t, e, "read from private field"), n ? n.call(t) : e.get(t)), dn = (t, e, n) => e.has(t) ? Bt("Cannot add the same private member more than once") : e instanceof WeakSet ? e.add(t) : e.set(t, n), mn = (t, e, n, s) => ($t(t, e, "write to private field"), e.set(t, n), n), gn = [
  "themeConfigUrl",
  "primeVueCssUrl",
  "markdownCssUrl",
  "iframeCssUrl"
], bn = [
  ":where([data-wippy-theme-root]).w-theme-light",
  ":where([data-wippy-theme-root]).w-theme-dark"
].join(`,
`);
function wt(t) {
  const e = t.startsWith("--") ? t : `--${t}`;
  return /^--[-\w\u0080-\uFFFF]+$/.test(e) ? e : null;
}
function vn(...t) {
  const e = /* @__PURE__ */ new Set();
  for (const n of t)
    if (n)
      for (const [s, i] of Object.entries(n)) {
        if ((s === "@light" || s === "@dark") && i && typeof i == "object") {
          for (const [o, c] of Object.entries(i)) {
            const l = typeof c == "string" ? wt(o) : null;
            l && e.add(l);
          }
          continue;
        }
        const r = typeof i == "string" ? wt(s) : null;
        r && e.add(r);
      }
  return [...e].sort();
}
function yn(t) {
  if (t.length === 0)
    return "";
  const e = t.map((n) => `  ${n}: inherit;`).join(`
`);
  return `${bn} {
${e}
}`;
}
function _n(t, e) {
  const n = yn(e);
  n && Ht(t, n, "@wippy-fe/css-variables-bridge");
}
function xn(t, e) {
  const s = (e ?? gn).map(async (i) => {
    const r = ce[i];
    if (!r)
      return console.warn(`[wippy-fe/webcomponent-core] hostCss key "${i}" is undefined — skipping. Remove it from hostCssKeys if the CSS was removed.`), null;
    try {
      return await le(r);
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
function kn(t, e) {
  const n = document.createElement("style");
  n.textContent = e, t.appendChild(n);
}
function Ht(t, e, n) {
  if (typeof CSSStyleSheet < "u" && "replaceSync" in CSSStyleSheet.prototype) {
    const i = new CSSStyleSheet();
    i.replaceSync(e), t.adoptedStyleSheets = [...t.adoptedStyleSheets, i];
    return;
  }
  const s = document.createElement("style");
  s.setAttribute("role", n), s.textContent = e, t.appendChild(s);
}
function wn(t, e) {
  Ht(t, e, "@wippy-fe/custom-css");
}
function Ut(t) {
  return t.__wippyHost ?? null;
}
function Cn(t) {
  return t.replace(/-([a-z])/g, (e, n) => n.toUpperCase());
}
function Sn(t, e, n) {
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
function Y(t, e) {
  const n = {}, s = [];
  for (const [i, r] of Object.entries(e.properties)) {
    const o = t.getAttribute(i), c = Cn(i);
    if (o === null) {
      r.default !== void 0 && (n[c] = r.default);
      continue;
    }
    const l = Sn(i, o, r);
    l.error ? s.push(l.error) : n[c] = l.value;
  }
  return { props: n, errors: s };
}
var En = class {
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
}, $, In = class extends HTMLElement {
  constructor() {
    super(), y(this, "_internals"), y(this, "_contentObserver", null), y(this, "_initialized", !1), y(this, "_container", null), dn(this, $, null), y(this, "_attachment", 0), y(this, "_reactive", null), y(this, "_lastProps", null), y(this, "_lastErrors", []), y(this, "_lastContent", null), y(this, "_themeUnsub", null), y(this, "_hostVisible", null), this._internals = this.attachInternals(), this._hostVisible = kt(this);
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
    return [.../* @__PURE__ */ new Set([...e, ...n, et])];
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
    return Ut(this);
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
        const r = Y(this, t.propsSchema);
        t.validateProps && r.errors.push(...t.validateProps(r.props)), n = r.props, s = r.errors, this._lastProps = n, this._lastErrors = s;
      }
      const i = e ? this._lastContent ?? this._extractContent(t.contentTemplate) : null;
      e && this._lastContent === null && (this._lastContent = i), this._reactive = new En(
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
      const e = this.constructor.wippyConfig, n = this._initialized, s = hn(this, $) ?? mn(this, $, this.shadowRoot ?? this.attachShadow({ mode: e.shadowMode ?? "open" }));
      let i;
      if (this._container)
        i = this._container;
      else {
        if (this.onInit(s), t !== this._attachment)
          return;
        e.inlineCss && kn(s, e.inlineCss);
        try {
          const f = ct?.theming, u = vn(
            f?.global?.cssVariables,
            f?.children?.cssVariables
          );
          _n(s, u);
        } catch {
        }
        if (e.customCss !== !1)
          try {
            const f = ct?.theming, u = [f?.global?.customCSS, f?.children?.customCSS].filter(Boolean).join(`
`);
            u && wn(s, u);
          } catch {
          }
        (e.hostCssKeys === void 0 || e.hostCssKeys.length > 0) && xn(s, e.hostCssKeys), i = document.createElement("div"), i.setAttribute("data-wippy-theme-root", "");
        const a = e.containerClasses ?? [];
        a.length > 0 && i.classList.add(...a), s.appendChild(i), this._container = i, re(jt);
      }
      this._applyTheme(), this._themeUnsub || (this._themeUnsub = oe("@theme", (a) => this._applyTheme(a)));
      const { props: r, errors: o } = Y(this, e.propsSchema);
      e.validateProps && o.push(...e.validateProps(r));
      const c = r;
      this._lastProps = c, this._lastErrors = o;
      let l = null;
      if (e.contentTemplate && (l = this._extractContent(e.contentTemplate), this._lastContent = l, this._contentObserver = new MutationObserver(() => {
        const a = this._extractContent(e.contentTemplate);
        this._lastContent = a, this._reactive?.notifyContent(a), this.onContentChanged(a);
      }), this._contentObserver.observe(this, {
        childList: !0,
        characterData: !0,
        subtree: !0
      })), this.onMount(s, i, c, o, l, n), t !== this._attachment)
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
  _applyTheme(t = ae.getThemeMode?.()) {
    N(t, this), this._container && N(t, this._container);
  }
  disconnectedCallback() {
    const t = ++this._attachment;
    this._themeUnsub && (this._themeUnsub(), this._themeUnsub = null), N("auto", this), this._container && N("auto", this._container), this._contentObserver && (this._contentObserver.disconnect(), this._contentObserver = null), this.onUnmount(), t === this._attachment && (this.emitEvent("unload"), t === this._attachment && (this._internals.states.clear(), this._reactive?.dispose(), this._reactive = null, this._lastProps = null, this._lastErrors = [], this._lastContent = null, delete this.__wippyHost, delete this.__wippyHostBus));
  }
  attributeChangedCallback(t, e, n) {
    if (e === n)
      return;
    if (t === et) {
      const c = this._hostVisible, l = kt(this);
      if (l === c)
        return;
      this._hostVisible = l, this.isConnected && this._initialized && (this._reactive?.notifyHostVisibility(l, c), this.onHostVisibilityChanged(l, c));
      return;
    }
    const s = this.constructor.wippyConfig, { props: i, errors: r } = Y(this, s.propsSchema);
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
$ = /* @__PURE__ */ new WeakMap();
function Pn(t) {
  return t.__wippyHostBus ?? null;
}
function Tn(t) {
  return t.dataset.wippyPanelId ?? null;
}
let Wt;
const qt = (t) => Wt = t, An = () => te() && nt(Kt) || Wt, Kt = (
  /* istanbul ignore next */
  Symbol()
);
function On() {
  const t = ee(!0), e = t.run(() => S({}));
  let n = [], s = [];
  const i = ne({
    install(r) {
      qt(i), i._a = r, r.provide(Kt, i), r.config.globalProperties.$pinia = i, s.forEach((o) => n.push(o)), s = [];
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
var Vn = Object.defineProperty, Ln = (t, e, n) => e in t ? Vn(t, e, { enumerable: !0, configurable: !0, writable: !0, value: n }) : t[e] = n, E = (t, e, n) => Ln(t, typeof e != "symbol" ? e + "" : e, n);
function Ct(t, e, n) {
  const s = t.createElement("div"), i = n ? e.failed : e.loading;
  s.dataset.lazyState = n ? "failed" : "loading", s.setAttribute("role", n ? "alert" : "status"), s.setAttribute("aria-label", i), s.style.cssText = "display:grid;place-items:center;text-align:center;";
  const r = e.surface === "page";
  if (s.style.cssText += r ? "block-size:100%;min-block-size:0;" : "min-block-size:2rem;font-size:.875rem;", n)
    s.style.color = "var(--p-danger-500, currentColor)", s.textContent = !r && e.iconOnly ? "⚠" : i, !r && e.iconOnly && (s.title = i);
  else {
    const o = t.createElement("style");
    o.textContent = '@media (prefers-reduced-motion: no-preference) { [data-lazy-state="loading"] > [data-wippy-spinner] { animation: wippy-lazy-spin 1s linear infinite; } } @keyframes wippy-lazy-spin { to { transform: rotate(1turn); } }';
    const c = t.createElement("span");
    c.dataset.wippySpinner = "", c.setAttribute("aria-hidden", "true"), c.style.cssText = "display:block;box-sizing:border-box;inline-size:1em;block-size:1em;border:2px solid var(--p-surface-300, currentColor);border-top-color:var(--p-primary-color, currentColor);border-radius:50%;", c.style.fontSize = r ? "2rem" : "1em", s.append(o, c);
  }
  return s;
}
var Qt = /* @__PURE__ */ Symbol("wippy:emit"), Gt = /* @__PURE__ */ Symbol("wippy:props"), Rn = /* @__PURE__ */ Symbol("wippy:props_error"), jn = /* @__PURE__ */ Symbol("wippy:content"), Fn = /* @__PURE__ */ Symbol("wippy:panel-id"), Nn = /* @__PURE__ */ Symbol("wippy:layout-bus"), zn = /* @__PURE__ */ Symbol("wippy:host"), Mn = /* @__PURE__ */ Symbol("wippy:host-visibility");
function Dn() {
  const t = nt(Gt);
  if (!t)
    throw new Error("useProps() must be called inside a WippyVueElement");
  return t;
}
function Bn() {
  const t = nt(Qt);
  if (!t)
    throw new Error("useEvents() must be called inside a WippyVueElement");
  return t;
}
var z = /* @__PURE__ */ new WeakMap();
function St(t, e) {
  const n = z.get(t);
  if (n)
    return n;
  const s = Promise.resolve().then(e);
  return z.set(t, s), s.catch(() => {
    z.get(t) === s && z.delete(t);
  }), s;
}
var $n = class extends In {
  constructor() {
    super(...arguments), E(this, "_vueApp", null), E(this, "_mountingApp", !1), E(this, "_mountState", "idle"), E(this, "_feedback", null), E(this, "_propsRef", S({})), E(this, "_errorsRef", S([])), E(this, "_contentRef", S(null)), E(this, "_hostVisibilityRef", S(null)), E(this, "_bridgeAbort", null);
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
    t.mountLifecycle && !t.rootComponent && t.lazyConfig && await St(this, t.lazyConfig);
  }
  /** Undefined on configurations that use only the legacy load event. */
  get wippyMountState() {
    return this.constructor.vueConfig.mountLifecycle ? this._mountState : void 0;
  }
  onMount(t, e, n, s, i, r) {
    const o = this.constructor, c = o.vueConfig, l = new AbortController();
    this._bridgeAbort = l;
    const a = () => !l.signal.aborted && this._bridgeAbort === l;
    this._mountState = "mounting", this._propsRef.value = n, this._errorsRef.value = s, this._contentRef.value = i ?? null, this._hostVisibilityRef.value = this.hostVisible;
    for (const u of s)
      if (this.emitEvent("invalid", { message: u }), !a())
        return;
    this.reactive.props.subscribe((u, d) => {
      this._propsRef.value = u, this._errorsRef.value = [...d];
      for (const h of d)
        this.emitEvent("invalid", { message: h });
    }, { signal: l.signal }), this.reactive.content && this.reactive.content.subscribe((u) => {
      this._contentRef.value = u;
    }, { signal: l.signal }), this.reactive.hostVisibility.subscribe((u) => {
      this._hostVisibilityRef.value = u;
    }, { signal: l.signal });
    const f = (u) => {
      if (!a())
        return;
      const d = An(), h = ie(u.rootComponent);
      let v = !1, b = !1, p, m;
      this._mountingApp = !0;
      try {
        const k = On();
        if (u.piniaPlugins)
          for (const _ of u.piniaPlugins)
            k.use(_);
        h.use(k);
        for (const _ of u.plugins ?? [])
          h.use(_);
        if (h.provide(Gt, this._propsRef), h.provide(Rn, this._errorsRef), h.provide(Qt, this.emitEvent.bind(this)), h.provide(jn, this._contentRef), h.provide(Mn, this._hostVisibilityRef), h.provide(Fn, Tn(this)), h.provide(Nn, Pn(this)), h.provide(zn, Ut(this)), u.providers?.(h, this), !a())
          return;
        if (m = h.config.errorHandler, c.mountLifecycle && (h.config.errorHandler = (_, C, x) => {
          b || (p = _), b = !0, m?.(_, C, x);
        }), h.mount(e), v = !0, b)
          throw p;
        a() && (this._vueApp = h);
      } finally {
        c.mountLifecycle && v && (h.config.errorHandler = m);
        try {
          v && (b || !a()) && h.unmount();
        } finally {
          qt(d), this._mountingApp = !1;
        }
      }
      c.mountLifecycle && queueMicrotask(() => {
        a() && this.isConnected && (this._mountState = "mounted", this.dispatchEvent(new Event("wippy-mounted")));
      });
    };
    if (c.rootComponent) {
      if (this._mountingApp && c.mountLifecycle) {
        queueMicrotask(() => {
          try {
            f(c);
          } catch (u) {
            a() && (this._mountState = "failed", this.emitEvent("error", { message: u instanceof Error ? u.message : String(u), error: u }));
          }
        });
        return;
      }
      try {
        f(c);
      } catch (u) {
        if (a())
          throw this._mountState = "failed", u;
      }
    } else if (c.lazyConfig) {
      const u = e.ownerDocument, d = c.lazyUi;
      d?.surface === "page" && (e.style.blockSize = "100%", e.style.minBlockSize = "0");
      let h = !1, v, b;
      const p = () => {
        clearTimeout(v), clearTimeout(b), this._feedback?.remove(), this._feedback = null;
      };
      l.signal.addEventListener("abort", p, { once: !0 });
      const m = () => {
        if (!a() || h)
          return;
        const x = d ? Ct(u, d, !1) : u.createElement("wippy-loading");
        x.setAttribute("no-bg", ""), this._feedback = x, e.appendChild(x);
      }, k = (x) => {
        if (!a())
          return;
        h = !0, p(), this._mountState = "failed";
        const g = d?.failed ?? (x instanceof Error ? x.message : String(x)), w = d ? Ct(u, d, !0) : u.createElement("wippy-error");
        d || (w.setAttribute("title", "Failed to load"), w.setAttribute("message", g)), this._feedback = w, e.appendChild(w), this.emitEvent("error", d ? { message: g, error: x } : { message: g });
      }, _ = d?.delay ?? (d?.surface === "compact" ? 200 : 0);
      _ > 0 ? v = setTimeout(m, _) : m(), d && (b = setTimeout(() => k(new Error("The component did not load in time.")), d.timeout ?? 3e4)), (c.mountLifecycle ? St(o, c.lazyConfig) : c.lazyConfig()).then((x) => {
        !a() || h || (h = !0, p(), f(x));
      }, (x) => {
        h || k(x);
      }).catch(k);
    } else
      throw this._mountState = "failed", new Error("WippyVueElement vueConfig must provide rootComponent or lazyConfig");
  }
  onUnmount() {
    this._bridgeAbort?.abort(), this._bridgeAbort = null, this._mountState = "idle", this._feedback?.remove(), this._feedback = null;
    const t = this._vueApp;
    this._vueApp = null, t?.unmount();
  }
};
const Hn = { class: "pbpick" }, Un = { class: "pbpick-field" }, Wn = ["value"], qn = {
  key: 1,
  class: "pbpick-hint"
}, Kn = {
  key: 2,
  class: "pbpick-error",
  role: "alert"
}, Qn = {
  key: 3,
  class: "pbpick-error"
}, Gn = /* @__PURE__ */ Et({
  __name: "PhantomBusterPicker",
  setup(t) {
    const e = Dn(), n = Bn(), s = S([]), i = S(""), r = S(!1), o = S(""), c = S(""), l = at(
      () => s.value.find((p) => f(p) === i.value)
    ), a = at(
      () => JSON.stringify({ connection_id: i.value })
    );
    function f(p) {
      return p.component_id;
    }
    Pt(
      () => e.value.config,
      (p) => {
        i.value = p?.connection_id || "";
      },
      { immediate: !0 }
    );
    function u(p) {
      if (!p) return "";
      const m = String(p.connection_state || p.status || "").toLowerCase(), k = Number(p.expires_at || 0);
      return k > 0 && k <= Math.floor(Date.now() / 1e3) ? "expired" : m === "authenticated" || m === "active" || m === "connected" ? "connected" : m || "unknown";
    }
    function d(p) {
      const m = u(p);
      return m ? m === "connected" ? "Connected" : m === "expired" ? "Expired" : m === "needs_reauth" || m === "reauth_required" ? "Reconnect required" : m === "disabled" ? "Disabled" : m === "unknown" ? "Unknown" : m.replace(/_/g, " ") : "";
    }
    function h() {
      n("config-changed", { connection_id: i.value || void 0 });
    }
    function v(p) {
      const m = p.detail;
      i.value = m?.connection_id || "", h();
    }
    async function b() {
      r.value = !0, o.value = "";
      try {
        const { data: p } = await pe.get(
          "/api/v1/connections?provider=phantombuster&limit=100"
        );
        s.value = p?.connections ?? [];
      } catch (p) {
        o.value = p instanceof Error ? p.message : String(p);
      } finally {
        r.value = !1;
      }
    }
    return It(async () => {
      try {
        await ue("wc-connection-picker", { timeoutMs: 8e3 });
      } catch (p) {
        c.value = p instanceof Error ? p.message : "Connection picker unavailable";
      }
      await b();
    }), (p, m) => (A(), O("div", Hn, [
      q("label", Un, [
        m[0] || (m[0] = q("span", null, "PhantomBuster connection", -1)),
        q("wc-connection-picker", {
          source: "/api/v1/connections",
          providers: "phantombuster",
          "reply-only": "false",
          placeholder: "Auto-select default",
          value: a.value,
          onChange: v
        }, null, 40, Wn)
      ]),
      l.value ? (A(), O("div", {
        key: 0,
        class: se(["pbpick-meta", `state-${u(l.value)}`])
      }, K(d(l.value)), 3)) : F("", !0),
      !s.value.length && !r.value ? (A(), O("p", qn, " No PhantomBuster connection yet. ")) : F("", !0),
      c.value ? (A(), O("p", Kn, " Connection picker unavailable: " + K(c.value), 1)) : F("", !0),
      o.value ? (A(), O("p", Qn, K(o.value), 1)) : F("", !0)
    ]));
  }
}), Yn = ':host,:root{--kx-surface-1: color-mix(in srgb, var(--p-content-background) 96%, var(--p-text-color) 4%);--kx-surface-2: color-mix(in srgb, var(--p-content-background) 92%, var(--p-text-color) 8%);--kx-surface-3: color-mix(in srgb, var(--p-content-background) 86%, var(--p-text-color) 14%);--kx-surface-4: color-mix(in srgb, var(--p-content-background) 78%, var(--p-text-color) 22%);--kx-border-strong: color-mix(in srgb, var(--p-content-border-color) 60%, var(--p-text-color) 40%);--kx-border-stronger: color-mix(in srgb, var(--p-content-border-color) 30%, var(--p-text-color) 70%);--kx-text-faint: color-mix(in srgb, var(--p-text-muted-color) 70%, var(--p-content-background) 30%);--kx-text-fainter: color-mix(in srgb, var(--p-text-muted-color) 45%, var(--p-content-background) 55%);--kx-wash-primary: color-mix(in srgb, var(--p-primary-color) 12%, var(--p-content-background) 88%);--kx-wash-success: color-mix(in srgb, var(--p-success-500) 12%, var(--p-content-background) 88%);--kx-wash-info: color-mix(in srgb, var(--p-info-500) 12%, var(--p-content-background) 88%);--kx-wash-warn: color-mix(in srgb, var(--p-warn-500) 12%, var(--p-content-background) 88%);--kx-wash-danger: color-mix(in srgb, var(--p-danger-500) 12%, var(--p-content-background) 88%);--kx-wash-help: color-mix(in srgb, var(--p-help-500) 12%, var(--p-content-background) 88%);--kx-ink-end: black;--kx-ink-darkest: 0;--kx-ink-lightest: .43;--kx-ink-danger: color-mix(in srgb, var(--p-danger-500) 40%, var(--kx-ink-end));--kx-ink-warn: color-mix(in srgb, var(--p-warn-500) 40%, var(--kx-ink-end));--kx-ink-success: color-mix(in srgb, var(--p-success-500) 40%, var(--kx-ink-end));--kx-ink-info: color-mix(in srgb, var(--p-info-500) 40%, var(--kx-ink-end));--kx-ink-help: color-mix(in srgb, var(--p-help-500) 40%, var(--kx-ink-end));--kx-font-heading: "Outfit", system-ui, sans-serif;--kx-font-body: "Inter", system-ui, sans-serif;--kx-radius-4: 4px;--kx-radius-6: 6px;--kx-radius-8: 8px;--kx-radius-10: 10px;--kx-radius-14: 14px;--kx-radius-16: 16px;--kx-radius-tag: var(--p-content-border-radius, 6px);--kx-control-height: 34px;--kx-control-height-sm: 30px;--kx-rail-width: 264px;--kx-reading-measure: 880px;--kx-row-height: 32px;--kx-shadow-sm: 0 1px 2px rgba(0, 0, 0, .08);--kx-shadow-md: 0 4px 24px rgba(0, 0, 0, .12);--kx-shadow-lg: 0 16px 60px rgba(0, 0, 0, .18);--kx-overlay-hover: color-mix(in srgb, var(--p-text-color) 7%, transparent);--kx-overlay-subtle: color-mix(in srgb, var(--p-text-color) 4%, transparent)}@supports (color: oklch(from red clamp(0,l,1) c h)){:host,:root{--kx-ink-danger: oklch(from var(--p-danger-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-warn: oklch(from var(--p-warn-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-success: oklch(from var(--p-success-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-info: oklch(from var(--p-info-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-help: oklch(from var(--p-help-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h)}}@media(prefers-color-scheme:dark){:host(:not(.w-theme-light)),:root:not(.w-theme-light){--kx-shadow-sm: 0 1px 2px rgba(0, 0, 0, .35);--kx-shadow-md: 0 4px 24px rgba(0, 0, 0, .45);--kx-shadow-lg: 0 16px 60px rgba(0, 0, 0, .6);--kx-ink-end: white;--kx-ink-darkest: .76;--kx-ink-lightest: 1}}:host(.w-theme-dark),:root.w-theme-dark{--kx-shadow-sm: 0 1px 2px rgba(0, 0, 0, .35);--kx-shadow-md: 0 4px 24px rgba(0, 0, 0, .45);--kx-shadow-lg: 0 16px 60px rgba(0, 0, 0, .6);--kx-ink-end: white;--kx-ink-darkest: .76;--kx-ink-lightest: 1}.pbpick{display:grid;gap:8px;color:var(--p-text-color);background:var(--p-content-background);font:inherit}.pbpick-field{display:grid;gap:6px}.pbpick-field span{color:var(--p-text-muted-color);font-size:12px;font-weight:600}.pbpick wc-connection-picker{display:block;width:100%;min-height:36px}.pbpick-meta,.pbpick-hint,.pbpick-error{font-size:12px}.pbpick-meta{color:var(--kx-ink-success)}.pbpick-meta.state-expired,.pbpick-meta.state-needs_reauth,.pbpick-meta.state-reauth_required{color:var(--kx-ink-warn)}.pbpick-hint{color:var(--p-text-muted-color)}.pbpick-error{color:var(--kx-ink-danger)}', Jn = { props: { type: "object", properties: { config: { type: "object", default: {}, description: "Trait context with optional connection_id.", properties: { connection_id: { type: "string" } }, additionalProperties: !1 } } } }, Xn = {
  wippy: Jn
};
class Yt extends $n {
  static get wippyConfig() {
    return {
      propsSchema: Xn.wippy.props,
      hostCssKeys: ["themeConfigUrl"],
      inlineCss: Yn
    };
  }
  static get vueConfig() {
    return { rootComponent: Gn };
  }
}
async function ei() {
  return Yt;
}
fe(import.meta.url, Yt);
export {
  ei as webComponent
};
//# sourceMappingURL=phantombuster_picker.js.map
