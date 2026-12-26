import { api as y } from "@wippy-fe/proxy";
const D = 40, x = 80, w = 15e3, v = 2e4, f = /* @__PURE__ */ new Map(), h = /* @__PURE__ */ new Map(), m = /* @__PURE__ */ new Map(), p = /* @__PURE__ */ new Map();
function l(e, t) {
  return `${e}::${t}`;
}
function A(e, t, n, c) {
  for (e.has(t) && e.delete(t), e.set(t, n); e.size > c; ) {
    const s = e.keys().next().value;
    if (s === void 0) break;
    e.delete(s);
  }
}
function R(e, t, n = w) {
  if (!e || !t) return null;
  const c = l(e, t), s = f.get(c);
  return !s || n >= 0 && Date.now() - s.fetchedAt > n ? null : s;
}
function b(e, t, n) {
  if (!e || !t) return;
  const c = l(e, t), s = f.get(c);
  A(
    f,
    c,
    {
      document: n.document !== void 0 ? n.document : s?.document ?? null,
      suggestions: n.suggestions !== void 0 ? n.suggestions : s?.suggestions ?? [],
      comments: n.comments !== void 0 ? n.comments : s?.comments ?? [],
      fetchedAt: Date.now()
    },
    D
  );
}
async function N(e, t, n) {
  const c = l(e, t), s = n?.maxAgeMs ?? w;
  if (!n?.force) {
    const r = R(e, t, s);
    if (r && r.document) return r;
    const d = h.get(c);
    if (d) return d;
  }
  const u = encodeURIComponent(e), i = encodeURIComponent(t), o = (async () => {
    const [r, d, C] = await Promise.all([
      y.get(`/api/v1/kb10/${u}/documents/${i}`).catch(() => null),
      y.get(`/api/v1/kb10/${u}/documents/${i}/suggestions`).catch(() => null),
      y.get(`/api/v1/kb10/${u}/documents/${i}/comments`).catch(() => null)
    ]);
    let _ = null;
    if (r?.data?.success && r.data.document) {
      const a = r.data.document;
      _ = {
        id: a.id || t,
        title: a.title || void 0,
        content: typeof a.content == "string" ? a.content : "",
        content_type: a.content_type || "text/markdown",
        version: Number(a.version) || 0,
        metadata: a.metadata || {},
        folder_id: a.folder_id || null,
        is_template: !!a.is_template,
        trashed_at: a.trashed_at || null
      };
    } else if (n?.fallbackBrowse !== !1) {
      const a = await y.get(`/api/v1/kb10/${u}/browse?node_id=${i}`).catch(() => null);
      if (a?.data?.success && a.data.node) {
        const g = a.data.node;
        _ = {
          id: g.id || t,
          content: typeof g.content == "string" ? g.content : "",
          content_type: g.content_type || "text/markdown",
          version: Number(g.metadata?.version) || 0,
          metadata: g.metadata || {}
        };
      }
    }
    const $ = {
      document: _,
      suggestions: Array.isArray(d?.data?.suggestions) ? d.data.suggestions : [],
      comments: Array.isArray(C?.data?.comments) ? C.data.comments : [],
      fetchedAt: Date.now()
    };
    return _ && A(f, c, $, D), $;
  })();
  h.set(c, o);
  try {
    return await o;
  } finally {
    h.get(c) === o && h.delete(c);
  }
}
function O(e, t) {
  !e || !t || R(e, t, w) || h.has(l(e, t)) || N(e, t, { fallbackBrowse: !1 }).catch(() => {
  });
}
function M(e, t, n = v) {
  if (!e || !t) return null;
  const c = m.get(l(e, t));
  return !c || n >= 0 && Date.now() - c.fetchedAt > n ? null : c.data;
}
async function S(e, t, n) {
  const c = l(e, t), s = n?.maxAgeMs ?? v;
  if (!n?.force) {
    const i = M(e, t, s);
    if (i) return i;
    const o = p.get(c);
    if (o) return o;
  }
  const u = (async () => {
    try {
      const { data: o } = await y.get(
        `/api/v1/kb10/${encodeURIComponent(e)}/wiki/pages/${encodeURIComponent(t)}/connections`
      );
      if (o?.success) {
        const r = {
          incoming: Array.isArray(o.incoming) ? o.incoming : [],
          outgoing: Array.isArray(o.outgoing) ? o.outgoing : [],
          topics: Array.isArray(o.topics) ? o.topics : [],
          local_graph: o.local_graph || { center_id: t, neighbors: [] }
        };
        return A(m, c, { data: r, fetchedAt: Date.now() }, x), r;
      }
    } catch {
    }
    const i = m.get(c)?.data;
    return i || {
      incoming: [],
      outgoing: [],
      topics: n?.fallbackTopics || [],
      local_graph: { center_id: t, neighbors: [] }
    };
  })();
  p.set(c, u);
  try {
    return await u;
  } finally {
    p.get(c) === u && p.delete(c);
  }
}
function U(e, t) {
  !e || !t || M(e, t, v) || p.has(l(e, t)) || S(e, t).catch(() => {
  });
}
function B(e, t) {
  if (!e || !t) return;
  const n = l(e, t);
  f.delete(n), m.delete(n);
}
function K(e) {
  if (!e) return;
  const t = `${e}::`;
  for (const n of f.keys())
    n.startsWith(t) && f.delete(n);
  for (const n of m.keys())
    n.startsWith(t) && m.delete(n);
}
export {
  U as a,
  R as b,
  N as c,
  K as d,
  S as f,
  M as g,
  B as i,
  O as p,
  b as s
};
