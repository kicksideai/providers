import { defineComponent as Fe, openBlock as a, createElementBlock as l, normalizeClass as K, createElementVNode as n, ref as d, computed as r, watch as ce, onUnmounted as tt, onMounted as nt, createVNode as k, unref as w, toDisplayString as g, Fragment as T, renderList as Ee, createCommentVNode as c, createTextVNode as h, createBlock as st, withDirectives as at, vModelText as lt, withCtx as Me } from "vue";
import { Icon as j } from "@iconify/vue";
import { api as Ne, host as ot, loadByTagName as Re } from "@wippy-fe/proxy";
import { u as ut, a as rt } from "./wc-runtime-CuuaQDIp.js";
import { _ as Ve } from "./KbButton.vue_vue_type_script_setup_true_lang-tUNGjhRC.js";
const it = ["disabled", "aria-checked"], H = /* @__PURE__ */ Fe({
  __name: "ToggleSwitch",
  props: {
    modelValue: { type: Boolean },
    disabled: { type: Boolean }
  },
  emits: ["update:modelValue"],
  setup(i, { emit: v }) {
    const C = v;
    return (p, y) => (a(), l("button", {
      type: "button",
      class: K(["cx-switch", { on: i.modelValue }]),
      disabled: i.disabled,
      role: "switch",
      "aria-checked": i.modelValue,
      onClick: y[0] || (y[0] = (V) => C("update:modelValue", !i.modelValue))
    }, [...y[1] || (y[1] = [
      n("span", { class: "cx-switch-knob" }, null, -1)
    ])], 10, it));
  }
}), Q = "class:fast";
function Ie(i, v = Q) {
  return i == null || i === "" ? v : typeof i == "string" && i.trim() ? i : "";
}
const dt = 24, ct = 60;
function $e(i, v) {
  return i.trim().length <= dt && (v || "").trim().length <= ct;
}
const qe = 3e3, mt = 3e4, vt = { resummarize: "documents", reembed: "nodes" };
function Le(i, v) {
  return i?.response?.data?.error || i?.message || v;
}
function De(i) {
  ot.handleError(i?.response?.status === 401 ? "auth-expired" : "other", i);
}
function pt(i) {
  const v = d({ resummarize: null, reembed: null }), C = d({ resummarize: !1, reembed: !1 }), p = d({ resummarize: "", reembed: "" }), y = d("");
  function V(o) {
    return C.value[o] || v.value[o]?.in_flight === !0;
  }
  const U = r(() => V("resummarize") || V("reembed"));
  let q = !1, S = 0, _ = null;
  function x(o) {
    return !q && o === S;
  }
  function A() {
    _ !== null && (clearTimeout(_), _ = null);
  }
  function I(o, f) {
    A(), x(o) && (_ = setTimeout(() => {
      M(o, f);
    }, f));
  }
  async function M(o, f = qe) {
    A();
    const u = i();
    if (!(!u || !x(o))) {
      try {
        const { data: m } = await Ne.get(`/api/v1/kb10/${encodeURIComponent(u)}/maintenance`);
        if (!x(o)) return;
        if (!m?.success) throw new Error(m?.error || "could not read maintenance status");
        v.value = {
          resummarize: m.resummarize ?? null,
          reembed: m.reembed ?? null
        }, y.value = "";
      } catch (m) {
        if (!x(o)) return;
        y.value = Le(m, "could not read maintenance status"), De(m), I(o, Math.min(f * 2, mt));
        return;
      }
      U.value && I(o, qe);
    }
  }
  function $() {
    const o = ++S;
    A(), v.value = { resummarize: null, reembed: null }, p.value = { resummarize: "", reembed: "" }, y.value = "", i() && M(o);
  }
  async function L(o) {
    const f = i();
    if (!f || U.value) return;
    const u = S;
    C.value = { ...C.value, [o]: !0 }, p.value = { ...p.value, [o]: "" };
    try {
      const { data: m } = await Ne.post(`/api/v1/kb10/${encodeURIComponent(f)}/${encodeURIComponent(o)}`);
      if (!x(u)) return;
      if (!m?.success) throw new Error(m?.error || "could not start the run");
      m.run && (v.value = { ...v.value, [o]: m.run });
    } catch (m) {
      if (!x(u)) return;
      p.value = { ...p.value, [o]: Le(m, "could not start the run") }, De(m);
      return;
    } finally {
      x(u) && (C.value = { ...C.value, [o]: !1 });
    }
    M(u);
  }
  function N(o) {
    const f = p.value[o];
    if (f) return { text: f, tone: "err" };
    if (C.value[o]) return { text: "Starting…", tone: "" };
    const u = v.value[o];
    return u ? u.in_flight ? u.status === "scheduled" ? { text: "Scheduled — the run starts shortly", tone: "" } : u.total > 0 ? { text: `${u.scanned} of ${u.total} ${vt[o]}…`, tone: "" } : { text: "Running…", tone: "" } : u.stale ? { text: "This run stopped reporting — start it again.", tone: "err" } : u.status === "failed" ? { text: u.last_error || "The run failed.", tone: "err" } : u.status === "succeeded" ? o === "reembed" ? { text: `${u.embedded} vectors re-embedded, ${u.scanned} scanned`, tone: "ok" } : {
      text: `${u.resummarized} summaries regenerated, ${u.chunks_reenriched} chunks re-situated, ${u.documents_skipped} documents skipped, ${u.chunks_failed} chunks failed`,
      tone: "ok"
    } : { text: "", tone: "" } : { text: "", tone: "" };
  }
  return ce(i, $, { immediate: !0 }), tt(() => {
    q = !0, A();
  }), { runs: v, statusError: y, running: V, anyBusy: U, start: L, statusLine: N };
}
const gt = { class: "cx" }, ft = { class: "cx-group" }, bt = { class: "cx-group-h" }, yt = { class: "cx-field" }, xt = {
  key: 0,
  class: "cx-fixed"
}, ht = { class: "cx-fixed-v" }, _t = ["value"], kt = {
  key: 0,
  class: "cx-row"
}, wt = { class: "cx-label" }, Ct = ["type", "min", "max", "step", "value", "onInput"], St = {
  key: 0,
  class: "st-hint"
}, At = { class: "cx-label" }, Et = ["value", "onInput"], Mt = {
  key: 0,
  class: "st-hint"
}, Nt = { class: "cx-sub" }, Rt = { class: "cx-sub-h" }, Vt = { class: "cx-sub-t" }, It = { class: "st-hint" }, $t = {
  key: 1,
  class: "cx-req"
}, qt = { class: "cx-row" }, Lt = { class: "cx-field" }, Dt = ["value"], Ut = { class: "cx-field" }, Bt = ["value"], Ft = {
  key: 0,
  class: "cx-field"
}, Pt = { class: "cx-label" }, zt = ["value"], Ot = {
  key: 0,
  class: "st-hint"
}, Tt = {
  key: 1,
  class: "cx-row"
}, jt = { class: "cx-label" }, Ht = ["min", "max", "placeholder", "value"], Kt = {
  key: 0,
  class: "cx-err"
}, Qt = {
  key: 1,
  class: "st-hint"
}, Xt = {
  key: 1,
  class: "cx-hint"
}, Jt = { class: "cx-sub" }, Wt = { class: "cx-sub-h" }, Yt = {
  key: 0,
  class: "cx-field"
}, Gt = ["value"], Zt = { class: "cx-group" }, en = { class: "cx-group-h" }, tn = { class: "cx-field" }, nn = ["value"], sn = {
  key: 0,
  class: "st-hint"
}, an = {
  key: 1,
  class: "st-hint"
}, ln = { class: "cx-toggle" }, on = { class: "cx-toggle" }, un = {
  key: 0,
  class: "st-hint"
}, rn = {
  key: 1,
  class: "st-hint"
}, dn = {
  key: 2,
  class: "cx-field"
}, cn = { class: "cx-row" }, mn = { class: "cx-field" }, vn = ["value"], pn = {
  key: 0,
  class: "cx-field"
}, gn = ["value"], fn = {
  key: 3,
  class: "cx-field"
}, bn = ["selected"], yn = {
  key: 4,
  class: "cx-toggle"
}, xn = {
  key: 5,
  class: "cx-field"
}, hn = ["value"], _n = { class: "cx-field" }, kn = ["value"], wn = {
  key: 0,
  class: "cx-group"
}, Cn = { class: "cx-group-h" }, Sn = { class: "cx-lead" }, An = {
  key: 0,
  class: "cx-err"
}, En = { class: "cx-maint-row" }, Ue = 40, Be = 100, Mn = "class:embed", qn = /* @__PURE__ */ Fe({
  __name: "KbCreateConfig",
  setup(i) {
    const v = ut(), C = rt(), p = r(() => v.value.config || {}), y = r(() => !!p.value.edit), V = r(() => y.value && p.value.id || ""), U = r(() => p.value.kb_type || ""), q = r(() => U.value !== "document"), S = d(""), _ = d(!0), x = d(), A = d(), I = d(""), M = d(""), $ = d(!1), L = d(Q), N = d({}), o = d(), f = r(() => Ie(o.value, "")), u = d(!1), m = d(Ue), B = d(!1), D = d(!1), X = d(25), ee = r(() => p.value.config?.tuning), J = d(""), F = d(null), R = d("built-in"), P = d("");
    function Pe(t) {
      const e = t.detail, s = e && Array.isArray(e.selected) ? e.selected.map(String) : [];
      P.value = s[0] || "";
    }
    const W = r(() => {
      const e = p.value.config?.config_schema?.properties;
      return e ? Object.entries(e).map(([s, b]) => ({ key: s, ...b })).sort((s, b) => (s.order ?? 100) - (b.order ?? 100) || s.key.localeCompare(b.key)) : [];
    }), ze = [
      "summary_model",
      "chunk_enrichment_model",
      "summary_prompt",
      "summary_max_chars",
      "analysis_model",
      "query_strategy",
      "self_tuning",
      "self_tuning_query_interval",
      "enable_reranking",
      "rerank_candidate_count",
      "extra_prompt"
    ], te = r(() => W.value.filter((t) => !ze.includes(t.key)));
    function me(t, e) {
      const s = W.value.find((b) => b.key === t)?.default;
      return Ie(e, typeof s == "string" ? s : Q);
    }
    const ne = r(() => me("summary_model", x.value)), se = r(() => me("chunk_enrichment_model", A.value));
    function ae(t) {
      if (typeof t == "string" || t === !1) return t;
    }
    const Oe = r(() => te.value.filter((t) => t.format === "textarea")), ve = r(() => te.value.filter((t) => t.format !== "textarea")), z = r(() => W.value.find((t) => t.key === "summary_prompt")), E = r(() => W.value.find((t) => t.key === "summary_max_chars")), Te = r(() => {
      const t = E.value;
      return t ? `${t.label || t.key} characters` : "";
    }), Y = r(() => E.value?.minimum ?? 0), le = r(() => E.value?.maximum), je = r(() => {
      const t = E.value?.default;
      return typeof t == "number" ? String(t) : "";
    }), oe = r(() => {
      const t = M.value.trim();
      if (t === "") return null;
      const e = Number(t);
      if (!Number.isInteger(e)) return null;
      const s = le.value;
      return e < Y.value || s !== void 0 && e > s ? null : e;
    }), pe = r(() => {
      if (M.value.trim() === "" || oe.value !== null) return "";
      const e = le.value;
      return e === void 0 ? `Summary length must be a whole number of ${Y.value} characters or more.` : `Summary length must be a whole number between ${Y.value} and ${e} characters.`;
    });
    function He() {
      const t = p.value.config || {};
      S.value = p.value.embedding_model || Mn, x.value = ae(t.summary_model), A.value = ae(t.chunk_enrichment_model), _.value = q.value || !!(ne.value || se.value), I.value = typeof t.summary_prompt == "string" ? t.summary_prompt : "", M.value = y.value && typeof t.summary_max_chars == "number" ? String(t.summary_max_chars) : "", $.value = t.embed_images === !0, L.value = typeof t.image_caption_model == "string" && t.image_caption_model ? t.image_caption_model : Q;
      const e = {};
      for (const de of te.value) {
        const Ae = t[de.key];
        e[de.key] = Ae !== void 0 ? Ae : de.default;
      }
      N.value = e, o.value = ae(t.analysis_model), u.value = t.enable_reranking === !0;
      const s = Number(t.rerank_candidate_count);
      m.value = ge(s) ? s : Ue, B.value = t.query_strategy === "hyde", D.value = t.self_tuning === !0, X.value = typeof t.self_tuning_query_interval == "number" ? t.self_tuning_query_interval : 25, J.value = typeof t.extra_prompt == "string" ? t.extra_prompt : "";
      const b = Number(t.max_retrieval_iterations);
      F.value = Number.isFinite(b) && b > 0 ? b : null, R.value = t.query_driver === "agentic" ? "agentic" : "built-in", P.value = typeof t.query_agent == "string" ? t.query_agent : "";
    }
    function Ke() {
      const t = { ...N.value };
      return t.summary_model = _.value ? x.value : !1, t.chunk_enrichment_model = _.value ? A.value : !1, t.summary_prompt = I.value.trim(), oe.value !== null && (t.summary_max_chars = oe.value), t.embed_images = $.value, t.image_caption_model = L.value || Q, t.analysis_model = o.value, t.query_strategy = B.value ? "hyde" : "plain", t.self_tuning = D.value, t.self_tuning_query_interval = X.value, t.enable_reranking = u.value, t.rerank_candidate_count = m.value, t.extra_prompt = J.value.trim(), F.value && (t.max_retrieval_iterations = F.value), t.query_driver = R.value, t.query_agent = P.value, t;
    }
    function O(t) {
      const e = t.detail;
      return typeof e == "string" ? e : e && typeof e == "object" && "value" in e ? String(e.value) : "";
    }
    function Qe(t) {
      S.value = O(t);
    }
    function Xe(t) {
      x.value = O(t);
    }
    function Je(t) {
      A.value = O(t);
    }
    function We(t) {
      t && !ne.value && !se.value && (x.value = "", A.value = ""), _.value = t;
    }
    function ge(t) {
      return Number.isInteger(t) && t >= 1 && t <= Be;
    }
    function Ye(t) {
      const s = t.target.valueAsNumber;
      ge(s) && (m.value = s);
    }
    function fe(t, e) {
      if (t.type === "integer") {
        const s = Number.parseInt(e, 10);
        N.value[t.key] = Number.isNaN(s) ? void 0 : s;
      } else if (t.type === "number") {
        const s = Number.parseFloat(e);
        N.value[t.key] = Number.isNaN(s) ? void 0 : s;
      } else
        N.value[t.key] = e;
    }
    function be(t) {
      const e = N.value[t];
      return e == null ? "" : String(e);
    }
    const G = r(Ke), Z = d({}), ye = r(() => Object.fromEntries(Object.entries(G.value).filter(
      ([t, e]) => e !== void 0 && !Object.is(e, Z.value[t])
    ))), xe = r(() => Object.keys(ye.value).length > 0 || Object.keys(Z.value).some((t) => !(t in G.value)));
    function he() {
      C("config-changed", { embedding_model: S.value, config: ye.value });
    }
    const {
      statusError: _e,
      running: ke,
      anyBusy: Ge,
      start: Ze,
      statusLine: we
    } = pt(() => V.value), et = r(() => !!V.value), ue = r(() => Ge.value || xe.value), re = r(() => we("resummarize")), ie = r(() => we("reembed"));
    function Ce(t) {
      ue.value || Ze(t);
    }
    function Se() {
      He(), Z.value = G.value, he();
    }
    return ce(() => v.value.config, Se), ce([S, G], he), nt(() => {
      Re("wc-model-picker", { timeoutMs: 8e3 }).catch(() => {
      }), Re("wc-agent-picker", { timeoutMs: 8e3 }).catch(() => {
      }), Se();
    }), (t, e) => (a(), l("div", gt, [
      n("div", ft, [
        n("div", bt, [
          k(w(j), {
            icon: "tabler:vector",
            "aria-hidden": "true"
          }),
          e[14] || (e[14] = n("span", null, "Indexing", -1))
        ]),
        e[30] || (e[30] = n("p", { class: "cx-lead" }, "How documents are turned into vectors when they enter this knowledge base.", -1)),
        n("div", yt, [
          e[16] || (e[16] = n("span", { class: "cx-label" }, "Embedding model", -1)),
          y.value ? (a(), l("div", xt, [
            k(w(j), {
              icon: "tabler:lock",
              "aria-hidden": "true"
            }),
            n("span", ht, g(S.value || "—"), 1),
            e[15] || (e[15] = n("span", { class: "st-hint" }, "fixed after creation", -1))
          ])) : (a(), l("wc-model-picker", {
            key: 1,
            value: S.value,
            capability: "embed",
            onSelect: Qe
          }, null, 40, _t)),
          e[17] || (e[17] = n("p", { class: "st-hint" }, "Documents are embedded with this model so they can be retrieved by meaning.", -1))
        ]),
        ve.value.length ? (a(), l("div", kt, [
          (a(!0), l(T, null, Ee(ve.value, (s) => (a(), l("label", {
            key: s.key,
            class: K(["cx-field", { "cx-span": !w($e)(s.label || s.key, s.description) }])
          }, [
            n("span", wt, g(s.label || s.key), 1),
            n("input", {
              class: "cx-input",
              type: s.type === "integer" || s.type === "number" ? "number" : "text",
              min: s.minimum,
              max: s.maximum,
              step: s.type === "integer" ? 1 : void 0,
              value: be(s.key),
              onInput: (b) => fe(s, b.target.value)
            }, null, 40, Ct),
            s.description ? (a(), l("p", St, g(s.description), 1)) : c("", !0)
          ], 2))), 128))
        ])) : c("", !0),
        (a(!0), l(T, null, Ee(Oe.value, (s) => (a(), l("label", {
          key: s.key,
          class: "cx-field"
        }, [
          n("span", At, g(s.label || s.key), 1),
          n("textarea", {
            class: "cx-input cx-textarea",
            rows: "3",
            value: String(be(s.key) ?? ""),
            onInput: (b) => fe(s, b.target.value)
          }, null, 40, Et),
          s.description ? (a(), l("p", Mt, g(s.description), 1)) : c("", !0)
        ]))), 128)),
        n("div", Nt, [
          n("div", Rt, [
            n("span", Vt, [
              e[19] || (e[19] = n("span", { class: "cx-label" }, "Contextual embedding", -1)),
              n("span", It, [
                e[18] || (e[18] = h(" Adds a short document summary and per-chunk context before embedding, so retrieval understands each chunk in the context of its whole document. ", -1)),
                q.value ? (a(), l(T, { key: 0 }, [
                  h(" Required — the concept graph is built from these models.")
                ], 64)) : c("", !0)
              ])
            ]),
            q.value ? (a(), l("span", $t, "Required")) : (a(), st(H, {
              key: 0,
              "model-value": _.value,
              "onUpdate:modelValue": We,
              "aria-label": "Contextual embedding"
            }, null, 8, ["model-value"]))
          ]),
          _.value ? (a(), l(T, { key: 0 }, [
            n("div", qt, [
              n("div", Lt, [
                e[20] || (e[20] = n("span", { class: "cx-label" }, "Summary model", -1)),
                n("wc-model-picker", {
                  value: ne.value,
                  capability: "generate",
                  onSelect: Xe
                }, null, 40, Dt),
                e[21] || (e[21] = n("p", { class: "st-hint" }, "Summarises each document before chunking.", -1))
              ]),
              n("div", Ut, [
                e[22] || (e[22] = n("span", { class: "cx-label" }, "Chunk enrichment model", -1)),
                n("wc-model-picker", {
                  value: se.value,
                  capability: "generate",
                  onSelect: Je
                }, null, 40, Bt),
                e[23] || (e[23] = n("p", { class: "st-hint" }, "Adds context to each chunk.", -1))
              ])
            ]),
            z.value ? (a(), l("label", Ft, [
              n("span", Pt, [
                h(g(z.value.label || z.value.key) + " ", 1),
                e[24] || (e[24] = n("span", { class: "cx-opt" }, "optional", -1))
              ]),
              n("textarea", {
                class: "cx-input cx-textarea",
                rows: "3",
                value: I.value,
                placeholder: "e.g. Lead with the customer's stated goal, then the decisions and dates.",
                onInput: e[0] || (e[0] = (s) => I.value = s.target.value)
              }, null, 40, zt),
              z.value.description ? (a(), l("p", Ot, g(z.value.description), 1)) : c("", !0)
            ])) : c("", !0),
            E.value ? (a(), l("div", Tt, [
              n("label", {
                class: K(["cx-field", { "cx-span": !w($e)(Te.value, E.value.description) }])
              }, [
                n("span", jt, [
                  h(g(E.value.label || E.value.key) + " ", 1),
                  e[25] || (e[25] = n("span", { class: "cx-opt" }, "characters", -1))
                ]),
                n("input", {
                  class: "cx-input",
                  type: "number",
                  min: Y.value,
                  max: le.value,
                  placeholder: je.value,
                  value: M.value,
                  onInput: e[1] || (e[1] = (s) => M.value = s.target.value)
                }, null, 40, Ht),
                pe.value ? (a(), l("p", Kt, g(pe.value), 1)) : E.value.description ? (a(), l("p", Qt, g(E.value.description), 1)) : c("", !0)
              ], 2)
            ])) : c("", !0)
          ], 64)) : (a(), l("p", Xt, [
            k(w(j), {
              icon: "tabler:circle-dot",
              "aria-hidden": "true"
            }),
            e[26] || (e[26] = h("Plain embedding — chunks are embedded as-is.", -1))
          ]))
        ]),
        n("div", Jt, [
          n("div", Wt, [
            e[27] || (e[27] = n("span", { class: "cx-sub-t" }, [
              n("span", { class: "cx-label" }, "Embed images"),
              n("span", { class: "st-hint" }, " Captions diagrams and figures from your documents and embeds them alongside the text, so a search returns the relevant image as well as the prose around it. ")
            ], -1)),
            k(H, {
              modelValue: $.value,
              "onUpdate:modelValue": e[2] || (e[2] = (s) => $.value = s),
              "aria-label": "Embed images"
            }, null, 8, ["modelValue"])
          ]),
          $.value ? (a(), l("div", Yt, [
            e[28] || (e[28] = n("span", { class: "cx-label" }, "Caption model", -1)),
            n("wc-model-picker", {
              value: L.value,
              capability: "vision",
              onSelect: e[3] || (e[3] = (s) => L.value = O(s))
            }, null, 40, Gt),
            e[29] || (e[29] = n("p", { class: "st-hint" }, "Describes each image in the context of its section.", -1))
          ])) : c("", !0)
        ])
      ]),
      n("div", Zt, [
        n("div", en, [
          k(w(j), {
            icon: "tabler:message-2",
            "aria-hidden": "true"
          }),
          e[31] || (e[31] = n("span", null, "Search and Ask", -1))
        ]),
        n("div", tn, [
          e[32] || (e[32] = n("span", { class: "cx-label" }, "Search analysis model", -1)),
          n("wc-model-picker", {
            value: f.value,
            capability: "generate",
            onSelect: e[4] || (e[4] = (s) => o.value = O(s).trim() || !1)
          }, null, 40, nn),
          o.value === !1 ? (a(), l("p", sn, "Answers are disabled. Ask returns matching passages.")) : f.value ? c("", !0) : (a(), l("p", an, "Search returns direct matches. Ask uses Fast when available."))
        ]),
        n("label", ln, [
          k(H, {
            modelValue: B.value,
            "onUpdate:modelValue": e[5] || (e[5] = (s) => B.value = s),
            "aria-label": "Hypothetical answer retrieval"
          }, null, 8, ["modelValue"]),
          e[33] || (e[33] = n("span", null, [
            n("span", { class: "cx-label" }, "Hypothetical answer retrieval"),
            n("span", { class: "st-hint" }, "Uses the Search analysis model to generate a short hypothetical answer before embedding each question.")
          ], -1))
        ]),
        n("label", on, [
          k(H, {
            modelValue: D.value,
            "onUpdate:modelValue": e[6] || (e[6] = (s) => D.value = s),
            "aria-label": "Autonomous retrieval tuning"
          }, null, 8, ["modelValue"]),
          e[34] || (e[34] = n("span", null, [
            n("span", { class: "cx-label" }, "Autonomous retrieval tuning"),
            n("span", { class: "st-hint" }, "Learns standing instructions from document summaries and retrieval outcomes. Applies changes when a caller has write access.")
          ], -1))
        ]),
        ee.value?.applied_at ? (a(), l("p", un, "Last tuning: " + g(ee.value.applied_at) + ". " + g(ee.value.rationale), 1)) : c("", !0),
        (B.value || D.value) && !f.value ? (a(), l("p", rn, "HyDE and tuning stay off until a Search analysis model is available.")) : c("", !0),
        D.value ? (a(), l("label", dn, [
          e[35] || (e[35] = n("span", { class: "cx-label" }, "Tuning interval", -1)),
          at(n("input", {
            class: "cx-input",
            type: "number",
            min: "5",
            max: "500",
            step: "1",
            "onUpdate:modelValue": e[7] || (e[7] = (s) => X.value = s)
          }, null, 512), [
            [
              lt,
              X.value,
              void 0,
              { number: !0 }
            ]
          ]),
          e[36] || (e[36] = n("p", { class: "st-hint" }, "Queries between tuning attempts, from 5 to 500. Each attempt uses one bounded model call.", -1))
        ])) : c("", !0),
        n("div", cn, [
          n("label", mn, [
            e[38] || (e[38] = n("span", { class: "cx-label" }, "Mode", -1)),
            n("select", {
              class: "cx-input",
              value: R.value,
              onChange: e[8] || (e[8] = (s) => R.value = s.target.value)
            }, [...e[37] || (e[37] = [
              n("option", { value: "built-in" }, "Single-shot", -1),
              n("option", { value: "agentic" }, "Agentic", -1)
            ])], 40, vn),
            e[39] || (e[39] = n("p", { class: "st-hint" }, "Single-shot answers in one pass. Agentic works in rounds.", -1))
          ]),
          R.value === "agentic" ? (a(), l("label", pn, [
            e[40] || (e[40] = n("span", { class: "cx-label" }, "Max rounds", -1)),
            n("input", {
              class: "cx-input",
              type: "number",
              min: "1",
              max: "40",
              placeholder: "20",
              value: F.value ?? "",
              onInput: e[9] || (e[9] = (s) => F.value = Number(s.target.value) || null)
            }, null, 40, gn),
            e[41] || (e[41] = n("p", { class: "st-hint" }, "Retrieve-and-reason rounds before answering. Default 20.", -1))
          ])) : c("", !0)
        ]),
        R.value === "agentic" ? (a(), l("div", fn, [
          e[42] || (e[42] = n("span", { class: "cx-label" }, [
            h("Query agent "),
            n("span", { class: "cx-opt" }, "optional")
          ], -1)),
          n("wc-agent-picker", {
            multi: "false",
            placeholder: "Built-in Q&A agent",
            selected: P.value ? JSON.stringify([P.value]) : "[]",
            onChange: Pe
          }, null, 40, bn),
          e[43] || (e[43] = n("p", { class: "st-hint" }, "Answer with a specific agent — it gets a retrieval tool over this KB — instead of the built-in Q&A agent.", -1))
        ])) : c("", !0),
        R.value !== "agentic" ? (a(), l("label", yn, [
          k(H, {
            modelValue: u.value,
            "onUpdate:modelValue": e[10] || (e[10] = (s) => u.value = s),
            "aria-label": "Rerank results"
          }, null, 8, ["modelValue"]),
          e[44] || (e[44] = n("span", null, [
            n("span", { class: "cx-label" }, "Rerank results"),
            n("span", { class: "st-hint" }, "A second LLM pass re-orders retrieved passages by relevance before answering.")
          ], -1))
        ])) : c("", !0),
        R.value !== "agentic" && u.value ? (a(), l("label", xn, [
          e[45] || (e[45] = n("span", { class: "cx-label" }, "Rerank candidates", -1)),
          n("input", {
            class: "cx-input",
            type: "number",
            min: "1",
            max: Be,
            "aria-label": "Rerank candidates",
            value: m.value,
            onInput: Ye
          }, null, 40, hn),
          e[46] || (e[46] = n("p", { class: "st-hint" }, "Maximum passages sent to the reranker. Smaller model budgets may reduce this count.", -1))
        ])) : c("", !0),
        n("label", _n, [
          e[47] || (e[47] = n("span", { class: "cx-label" }, [
            h("Instructions "),
            n("span", { class: "cx-opt" }, "optional")
          ], -1)),
          n("textarea", {
            class: "cx-input cx-textarea",
            rows: "3",
            value: J.value,
            placeholder: "e.g. Always check the Architecture Overview doc before answering.",
            onInput: e[11] || (e[11] = (s) => J.value = s.target.value)
          }, null, 40, kn),
          e[48] || (e[48] = n("p", { class: "st-hint" }, "Standing guidance applied to retrieval and answering on every question.", -1))
        ])
      ]),
      et.value ? (a(), l("div", wn, [
        n("div", Cn, [
          k(w(j), {
            icon: "tabler:refresh",
            "aria-hidden": "true"
          }),
          e[49] || (e[49] = n("span", null, "Maintenance", -1))
        ]),
        n("p", Sn, [
          e[50] || (e[50] = h(" Rewrite the summaries or vectors this knowledge base already holds, under its saved settings. ", -1)),
          xe.value ? (a(), l(T, { key: 0 }, [
            h("Save your changes first — a run uses the saved settings, not the ones in this form.")
          ], 64)) : c("", !0)
        ]),
        w(_e) ? (a(), l("p", An, g(w(_e)), 1)) : c("", !0),
        n("div", En, [
          k(Ve, {
            variant: "soft",
            small: "",
            disabled: ue.value || !Z.value.summary_model,
            loading: w(ke)("resummarize"),
            onClick: e[12] || (e[12] = (s) => Ce("resummarize"))
          }, {
            default: Me(() => [...e[51] || (e[51] = [
              h("Regenerate summaries", -1)
            ])]),
            _: 1
          }, 8, ["disabled", "loading"]),
          k(Ve, {
            variant: "soft",
            small: "",
            disabled: ue.value,
            loading: w(ke)("reembed"),
            onClick: e[13] || (e[13] = (s) => Ce("reembed"))
          }, {
            default: Me(() => [...e[52] || (e[52] = [
              h("Re-embed vectors", -1)
            ])]),
            _: 1
          }, 8, ["disabled", "loading"])
        ]),
        re.value.text ? (a(), l("p", {
          key: 1,
          class: K(["cx-maint-status", re.value.tone])
        }, [
          e[53] || (e[53] = n("span", { class: "cx-maint-what" }, "Summaries", -1)),
          h(g(re.value.text), 1)
        ], 2)) : c("", !0),
        ie.value.text ? (a(), l("p", {
          key: 2,
          class: K(["cx-maint-status", ie.value.tone])
        }, [
          e[54] || (e[54] = n("span", { class: "cx-maint-what" }, "Vectors", -1)),
          h(g(ie.value.text), 1)
        ], 2)) : c("", !0)
      ])) : c("", !0)
    ]));
  }
});
export {
  qn as default
};
