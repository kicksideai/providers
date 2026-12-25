import { openBlock as p, createElementBlock as f, createStaticVNode as ne, defineComponent as le, ref as b, computed as B, watch as J, withModifiers as se, createElementVNode as t, createVNode as ae, normalizeClass as D, createTextVNode as L, withDirectives as w, vModelText as I, toDisplayString as g, createCommentVNode as S, Fragment as O, renderList as oe, vModelSelect as re, vModelDynamic as _, vModelCheckbox as ue } from "vue";
import { api as z } from "@wippy-fe/proxy";
import { u as ie, a as ce } from "./wc-runtime-BSKB6yGs.js";
const de = (c, o) => {
  const l = c.__vccOpts || c;
  for (const [a, C] of o)
    l[a] = C;
  return l;
}, ve = {}, pe = {
  viewBox: "0 0 24 24",
  fill: "none",
  stroke: "currentColor",
  "stroke-width": "1.75",
  "stroke-linecap": "round",
  "stroke-linejoin": "round",
  "aria-hidden": "true"
};
function fe(c, o) {
  return p(), f("svg", pe, [...o[0] || (o[0] = [
    ne('<path d="M12 2.4l7.6 3.7 1.9 8.2-5.3 6.6H7.8l-5.3-6.6 1.9-8.2z"></path><circle cx="12" cy="12" r="4.6"></circle><circle cx="12" cy="12" r="1.4"></circle><path d="M12 5.4v5.2"></path><path d="M12 13.4v5.2"></path><path d="M6.4 9.1l4.3 2.1"></path><path d="M17.6 9.1l-4.3 2.1"></path><path d="M7.8 16.9l3.1-3.8"></path><path d="M16.2 16.9l-3.1-3.8"></path>', 9)
  ])]);
}
const me = /* @__PURE__ */ de(ve, [["render", fe]]);
function Y(c) {
  const o = c.trim();
  if (o.length >= 2 && (o.startsWith('"') && o.endsWith('"') || o.startsWith("'") && o.endsWith("'"))) {
    const l = o.slice(1, -1);
    return o.startsWith('"') ? l.replace(/\\n/g, `
`).replace(/\\"/g, '"').replace(/\\\\/g, "\\") : l.replace(/''/g, "'");
  }
  return o;
}
function be(c) {
  let o = null;
  for (let l = 0; l < c.length; l++) {
    const a = c[l];
    if ((a === '"' || a === "'") && c[l - 1] !== "\\")
      o = o === a ? null : o === null ? a : o;
    else if (a === "#" && o === null && (l === 0 || /\s/.test(c[l - 1])))
      return c.slice(0, l);
  }
  return c;
}
function W(c) {
  const o = Y(c);
  return o === "true" ? !0 : o === "false" ? !1 : o === "null" || o === "~" ? "" : o;
}
function ge(c) {
  const o = c.replace(/\r\n/g, `
`).split(`
`), l = [];
  for (const u of o) {
    const r = be(u);
    if (!r.trim()) continue;
    const s = r.length - r.trimStart().length;
    l.push({ indent: s, text: r.trim() });
  }
  let a = 0;
  function C(u) {
    return a >= l.length ? {} : l[a].text.startsWith("- ") || l[a].text === "-" ? A(l[a].indent) : U(u);
  }
  function A(u) {
    const r = [];
    for (; a < l.length && l[a].indent === u && (l[a].text.startsWith("- ") || l[a].text === "-"); ) {
      const s = l[a].text.slice(1).trim();
      if (a++, !s)
        a < l.length && l[a].indent > u ? r.push(C(l[a].indent)) : r.push(null);
      else {
        const d = V(s);
        if (d) {
          const m = {};
          if (d.value === "" ? a < l.length && l[a].indent > u ? m[d.key] = C(l[a].indent) : m[d.key] = {} : d.value === "|" || d.value === "|-" ? m[d.key] = N(u) : m[d.key] = W(d.value), a < l.length && l[a].indent > u) {
            const R = U(l[a].indent);
            Object.assign(m, R);
          }
          r.push(m);
        } else
          r.push(W(s));
      }
    }
    return r;
  }
  function N(u) {
    const r = [];
    let s = -1;
    for (; a < l.length && l[a].indent > u; )
      s === -1 && (s = l[a].indent), r.push(l[a].text), a++;
    return r.join(`
`);
  }
  function V(u) {
    let r = null;
    for (let s = 0; s < u.length; s++) {
      const d = u[s];
      if ((d === '"' || d === "'") && u[s - 1] !== "\\")
        r = r === d ? null : r === null ? d : r;
      else if (d === ":" && r === null) {
        const m = u[s + 1];
        if (m === void 0 || m === " ")
          return {
            key: Y(u.slice(0, s)),
            value: u.slice(s + 1).trim()
          };
      }
    }
    return null;
  }
  function U(u) {
    const r = {};
    for (; a < l.length && l[a].indent === u && !l[a].text.startsWith("- "); ) {
      const s = V(l[a].text);
      if (!s) {
        a++;
        continue;
      }
      a++, s.value === "|" || s.value === "|-" ? r[s.key] = N(u) : s.value === "" ? a < l.length && l[a].indent > u ? r[s.key] = C(l[a].indent) : r[s.key] = "" : s.value === "{}" ? r[s.key] = {} : s.value === "[]" ? r[s.key] = [] : r[s.key] = W(s.value);
    }
    return r;
  }
  const k = C(l.length > 0 ? l[0].indent : 0);
  return k && typeof k == "object" && !Array.isArray(k) ? k : {};
}
function ke(c) {
  const o = c.replace(/\s+/g, "");
  if (!o) return "";
  try {
    return globalThis.atob(o);
  } catch {
    return "";
  }
}
function ye(c) {
  return c === !0 || c === "true";
}
function Ce(c) {
  const o = c.trim();
  if (!o)
    return { ok: !1, error: "Paste a kubeconfig YAML or JSON document to extract cluster details.", currentContext: "", contexts: [] };
  let l;
  try {
    l = o.startsWith("{") ? JSON.parse(o) : ge(o);
  } catch {
    return { ok: !1, error: "Could not parse kubeconfig. Check that it is valid YAML or JSON.", currentContext: "", contexts: [] };
  }
  const a = Array.isArray(l.clusters) ? l.clusters : [], C = Array.isArray(l.users) ? l.users : [], A = Array.isArray(l.contexts) ? l.contexts : [];
  if (a.length === 0)
    return { ok: !1, error: "No clusters found in this kubeconfig. Make sure it includes a clusters section with server URL.", currentContext: "", contexts: [] };
  const N = /* @__PURE__ */ new Map();
  for (const s of a)
    s?.name && s.cluster && N.set(String(s.name), s.cluster);
  const V = /* @__PURE__ */ new Map();
  for (const s of C)
    s?.name && s.user && V.set(String(s.name), s.user);
  const U = A.length > 0 ? A : [{ name: String(a[0].name || "default"), context: { cluster: String(a[0].name || ""), user: String(C[0]?.name || "") } }], k = [];
  for (const s of U) {
    const d = String(s?.name || "").trim(), m = String(s?.context?.cluster || "").trim(), R = String(s?.context?.user || "").trim(), x = N.get(m), M = V.get(R);
    if (!x?.server) continue;
    const K = String(x.server).trim().replace(/\/+$/, ""), h = typeof x["certificate-authority-data"] == "string" ? ke(x["certificate-authority-data"]) : "", v = ye(x["insecure-skip-tls-verify"]), P = typeof s?.context?.namespace == "string" && s.context.namespace.trim() ? s.context.namespace.trim() : "default", $ = typeof M?.token == "string" ? M.token.trim() : "";
    let T, y;
    $ || (M?.exec ? (T = "exec", y = "This context uses an external exec auth plugin (e.g. aws/gcloud/kubelogin), which cannot run inside KickSide. Create a ServiceAccount bearer token and paste it in the Manual tab.") : M?.["client-certificate-data"] || M?.["client-certificate"] ? (T = "client-cert", y = "Client-certificate authentication is not supported yet. Cluster URL and CA were extracted — paste a ServiceAccount bearer token in the Manual tab to finish connecting.") : M?.["auth-provider"] ? (T = "auth-provider", y = "Legacy auth-provider credentials are not supported. Create a ServiceAccount bearer token and paste it in the Manual tab.") : (T = "missing-token", y = "No bearer token was found for this user. Enter a ServiceAccount token below or switch to Manual setup.")), k.push({
      name: d || m,
      clusterName: m,
      userName: R,
      apiUrl: K,
      namespace: P,
      token: $,
      ca: h,
      insecureSkipVerify: v,
      unsupportedAuth: T,
      warning: y
    });
  }
  if (k.length === 0)
    return { ok: !1, error: "No context with a valid cluster server URL was found in this kubeconfig.", currentContext: "", contexts: [] };
  const u = typeof l["current-context"] == "string" ? l["current-context"].trim() : "";
  return { ok: !0, currentContext: k.some((s) => s.name === u) ? u : k[0].name, contexts: k };
}
const xe = { class: "k8s-head" }, he = {
  class: "k8s-badge",
  "aria-hidden": "true"
}, we = {
  class: "mode-tabs",
  role: "tablist",
  "aria-label": "Setup mode"
}, Se = ["aria-selected"], Ae = ["aria-selected"], Ne = {
  key: 0,
  class: "section"
}, Ue = { class: "field" }, Me = { class: "field-label" }, Te = { class: "file-btn" }, Le = {
  key: 0,
  class: "inline-err"
}, Ve = {
  key: 0,
  class: "banner warn",
  role: "status"
}, Re = {
  key: 0,
  class: "field"
}, Ie = { class: "field-label" }, $e = ["value"], Ee = {
  class: "summary-pill",
  role: "status"
}, Ke = {
  key: 1,
  class: "banner warn",
  role: "status"
}, Pe = { class: "grid-2" }, Be = { class: "field" }, Oe = { class: "field" }, qe = {
  key: 2,
  class: "field"
}, De = { class: "secret-wrap" }, We = ["type"], je = {
  key: 1,
  class: "section"
}, Fe = { class: "grid-2" }, He = { class: "field" }, Je = { class: "field" }, _e = { class: "field" }, ze = { class: "field" }, Ye = { class: "secret-wrap" }, Ge = ["type"], Qe = ["aria-label"], Xe = { class: "advanced-box" }, Ze = ["aria-expanded"], et = { class: "adv-left" }, tt = {
  key: 0,
  class: "advanced-body"
}, nt = { class: "field" }, lt = { class: "field" }, st = { class: "grid-2" }, at = { class: "field" }, ot = { class: "field" }, rt = { class: "toggle-row" }, ut = {
  key: 0,
  class: "banner warn",
  role: "status"
}, it = {
  key: 2,
  class: "banner error",
  role: "alert"
}, ct = {
  key: 3,
  class: "banner success",
  role: "status"
}, dt = {
  key: 4,
  class: "banner success",
  role: "status"
}, vt = { class: "actions" }, pt = ["disabled"], ft = {
  key: 0,
  class: "spinner dark"
}, mt = ["disabled"], bt = {
  key: 0,
  class: "spinner"
}, Ct = /* @__PURE__ */ le({
  __name: "Connect",
  setup(c) {
    const o = ie(), l = ce(), a = b("kubeconfig"), C = b(""), A = b(""), N = b(o.value.initialName || ""), V = b(""), U = b(""), k = b("default"), u = b(!1), r = b(!1), s = b(""), d = b(""), m = b(30), R = b(200), x = b(!1), M = b(!1), K = b(!1), h = b(""), v = b(null), P = b(""), $ = B(() => C.value.trim() ? Ce(C.value) : null), T = B(() => $.value?.ok ? $.value.contexts : []), y = B(() => T.value.length ? T.value.find((i) => i.name === A.value) || T.value[0] : null);
    function j(i) {
      V.value = i.apiUrl, k.value = i.namespace || "default", i.token && (U.value = i.token), s.value = i.ca || "", x.value = !!i.insecureSkipVerify, N.value.trim() || (N.value = i.name), v.value = null, h.value = "";
    }
    J($, (i) => {
      if (!i?.ok) return;
      (!A.value || !i.contexts.some((n) => n.name === A.value)) && (A.value = i.currentContext);
      const e = i.contexts.find((n) => n.name === A.value) || i.contexts[0];
      e && j(e);
    }), J(A, (i) => {
      const e = T.value.find((n) => n.name === i);
      e && j(e);
    });
    const G = B(() => x.value), Q = B(
      () => !x.value && (!!s.value.trim() || !!d.value.trim() || Number(m.value) !== 30 || Number(R.value) !== 200)
    ), X = B(() => {
      const i = [];
      return s.value.trim() && i.push("Custom CA"), d.value.trim() && i.push("Scoped namespaces"), x.value && i.push("TLS unverified"), i.length === 0 ? `${m.value}s timeout · ${R.value} log lines · TLS verified` : i.join(" · ");
    }), q = b("");
    function Z(i) {
      q.value = "";
      const e = i.target, n = e.files?.[0];
      if (!n) return;
      if (n.size > 512 * 1024) {
        q.value = "Kubeconfig file is too large (max 512 KB).";
        return;
      }
      const E = new FileReader();
      E.onload = () => {
        C.value = String(E.result || "");
      }, E.onerror = () => {
        q.value = "Could not read the selected file.";
      }, E.readAsText(n), e.value = "";
    }
    function F() {
      return {
        api_url: V.value.trim().replace(/\/+$/, ""),
        token: U.value.trim(),
        namespace: k.value.trim() || "default",
        ca: s.value.trim() || void 0,
        allowed_namespaces: d.value.trim() || void 0,
        timeout_seconds: Number(m.value) || 30,
        default_tail_lines: Number(R.value) || 200,
        insecure_skip_verify: x.value
      };
    }
    function H() {
      const i = V.value.trim();
      if (!i)
        return a.value === "kubeconfig" ? "Paste a valid kubeconfig with a server URL, or switch to Manual setup." : "Enter the Kubernetes API server URL (for example https://10.0.0.1:6443).";
      try {
        if (new URL(i).protocol !== "https:") return "Kubernetes API server URL must use https://.";
      } catch {
        return "Enter a valid HTTPS Kubernetes API server URL.";
      }
      if (!U.value.trim())
        return "Enter a ServiceAccount bearer token. Client certificates and exec plugins are not supported yet.";
      const e = Number(m.value);
      if (!Number.isFinite(e) || e < 5 || e > 120)
        return r.value = !0, "Request timeout must be between 5 and 120 seconds.";
      const n = Number(R.value);
      return !Number.isFinite(n) || n < 1 || n > 2e3 ? (r.value = !0, "Default log tail lines must be between 1 and 2000.") : "";
    }
    async function ee() {
      h.value = "", P.value = "", v.value = null;
      const i = H();
      if (i) {
        h.value = i;
        return;
      }
      M.value = !0;
      try {
        const n = (await z.post("/api/v1/kubernetes/test-connection", F())).data;
        if (!n?.success)
          throw new Error(n?.error || "Could not reach the Kubernetes cluster.");
        v.value = n;
      } catch (e) {
        h.value = e instanceof Error ? e.message : String(e);
      } finally {
        M.value = !1;
      }
    }
    async function te() {
      h.value = "", P.value = "";
      const i = H();
      if (i) {
        h.value = i;
        return;
      }
      K.value = !0;
      try {
        const e = N.value.trim() || y.value?.name || "Kubernetes Cluster", E = (await z.post("/api/v1/connections", {
          impl_id: "kickside.kubernetes.connection:connection",
          name: e,
          private_context: F(),
          validate: !0
        })).data;
        if (!E?.success)
          throw new Error(E?.error || "Could not save and verify this Kubernetes connection.");
        P.value = `Connected "${e}".`, l("connection-saved", { success: !0, component_id: E.component_id });
      } catch (e) {
        h.value = e instanceof Error ? e.message : String(e), l("connection-saved", { success: !1, error: h.value });
      } finally {
        K.value = !1;
      }
    }
    return (i, e) => (p(), f("form", {
      class: "k8s",
      "aria-label": "Kubernetes cluster connection",
      onSubmit: se(te, ["prevent"])
    }, [
      t("header", xe, [
        t("span", he, [
          ae(me)
        ]),
        e[29] || (e[29] = t("div", { class: "k8s-head-copy" }, [
          t("strong", null, "Kubernetes Cluster"),
          t("small", null, "Connect with a kubeconfig or ServiceAccount token for read-only inspection and approval-gated operations.")
        ], -1))
      ]),
      t("div", we, [
        t("button", {
          type: "button",
          role: "tab",
          class: D(["mode-tab", { active: a.value === "kubeconfig" }]),
          "aria-selected": a.value === "kubeconfig",
          onClick: e[0] || (e[0] = (n) => {
            a.value = "kubeconfig", h.value = "";
          })
        }, " Paste Kubeconfig ", 10, Se),
        t("button", {
          type: "button",
          role: "tab",
          class: D(["mode-tab", { active: a.value === "manual" }]),
          "aria-selected": a.value === "manual",
          onClick: e[1] || (e[1] = (n) => {
            a.value = "manual", h.value = "";
          })
        }, " Manual (API URL + Token) ", 10, Ae)
      ]),
      a.value === "kubeconfig" ? (p(), f("section", Ne, [
        t("div", Ue, [
          t("span", Me, [
            e[31] || (e[31] = t("span", null, "Kubeconfig YAML or JSON", -1)),
            t("label", Te, [
              e[30] || (e[30] = L(" Load file ", -1)),
              t("input", {
                type: "file",
                accept: ".yaml,.yml,.json,.conf,.kubeconfig,text/plain",
                onChange: Z
              }, null, 32)
            ])
          ]),
          w(t("textarea", {
            "onUpdate:modelValue": e[2] || (e[2] = (n) => C.value = n),
            class: "mono-area",
            rows: "6",
            spellcheck: "false",
            autocomplete: "off",
            placeholder: `apiVersion: v1
kind: Config
clusters:
  - name: prod
    cluster:
      server: https://10.0.0.1:6443`
          }, null, 512), [
            [I, C.value]
          ]),
          e[32] || (e[32] = t("small", null, "Parsed locally in your browser. Only the selected cluster URL, CA, namespace, and bearer token are saved.", -1)),
          q.value ? (p(), f("small", Le, g(q.value), 1)) : S("", !0)
        ]),
        $.value && !$.value.ok ? (p(), f("div", Ve, [
          e[34] || (e[34] = t("span", { class: "banner-icon" }, "!", -1)),
          t("div", null, [
            e[33] || (e[33] = t("strong", null, "Could not extract cluster", -1)),
            t("small", null, g($.value.error), 1)
          ])
        ])) : y.value ? (p(), f(O, { key: 1 }, [
          T.value.length > 1 ? (p(), f("label", Re, [
            t("span", Ie, [
              e[35] || (e[35] = t("span", null, "Context", -1)),
              t("em", null, g(T.value.length) + " found", 1)
            ]),
            w(t("select", {
              "onUpdate:modelValue": e[3] || (e[3] = (n) => A.value = n)
            }, [
              (p(!0), f(O, null, oe(T.value, (n) => (p(), f("option", {
                key: n.name,
                value: n.name
              }, g(n.name) + " — " + g(n.apiUrl), 9, $e))), 128))
            ], 512), [
              [re, A.value]
            ])
          ])) : S("", !0),
          t("div", Ee, [
            t("span", {
              class: D(["pill-dot", { warn: !!y.value.warning }])
            }, null, 2),
            t("span", null, [
              e[36] || (e[36] = L(" Extracted cluster ", -1)),
              t("strong", null, g(y.value.clusterName || y.value.name), 1),
              e[37] || (e[37] = L(" · ", -1)),
              t("code", null, g(y.value.apiUrl), 1),
              e[38] || (e[38] = L(" · namespace ", -1)),
              t("code", null, g(y.value.namespace), 1),
              y.value.ca ? (p(), f(O, { key: 0 }, [
                L(" · CA included")
              ], 64)) : S("", !0)
            ])
          ]),
          y.value.warning ? (p(), f("div", Ke, [
            e[40] || (e[40] = t("span", { class: "banner-icon" }, "!", -1)),
            t("div", null, [
              e[39] || (e[39] = t("strong", null, "Bearer token needed", -1)),
              t("small", null, g(y.value.warning), 1)
            ])
          ])) : S("", !0),
          t("div", Pe, [
            t("label", Be, [
              e[41] || (e[41] = t("span", { class: "field-label" }, [
                t("span", null, "Connection name")
              ], -1)),
              w(t("input", {
                "onUpdate:modelValue": e[4] || (e[4] = (n) => N.value = n),
                autocomplete: "off",
                placeholder: "prod-k3s"
              }, null, 512), [
                [I, N.value]
              ])
            ]),
            t("label", Oe, [
              e[42] || (e[42] = t("span", { class: "field-label" }, [
                t("span", null, "Default namespace")
              ], -1)),
              w(t("input", {
                "onUpdate:modelValue": e[5] || (e[5] = (n) => k.value = n),
                autocomplete: "off",
                placeholder: "default",
                onInput: e[6] || (e[6] = (n) => v.value = null)
              }, null, 544), [
                [I, k.value]
              ])
            ])
          ]),
          y.value.warning || !U.value ? (p(), f("label", qe, [
            e[43] || (e[43] = t("span", { class: "field-label" }, [
              t("span", null, "Service Account Token"),
              t("em", null, "Required")
            ], -1)),
            t("span", De, [
              w(t("input", {
                "onUpdate:modelValue": e[7] || (e[7] = (n) => U.value = n),
                type: u.value ? "text" : "password",
                autocomplete: "new-password",
                placeholder: "Paste a ServiceAccount bearer token",
                onInput: e[8] || (e[8] = (n) => v.value = null)
              }, null, 40, We), [
                [_, U.value]
              ]),
              t("button", {
                type: "button",
                class: "reveal",
                onClick: e[9] || (e[9] = (n) => u.value = !u.value)
              }, g(u.value ? "Hide" : "Show"), 1)
            ])
          ])) : S("", !0)
        ], 64)) : S("", !0)
      ])) : (p(), f("section", je, [
        t("div", Fe, [
          t("label", He, [
            e[44] || (e[44] = t("span", { class: "field-label" }, [
              t("span", null, "Connection name")
            ], -1)),
            w(t("input", {
              "onUpdate:modelValue": e[10] || (e[10] = (n) => N.value = n),
              autocomplete: "off",
              placeholder: "Production k3s"
            }, null, 512), [
              [I, N.value]
            ])
          ]),
          t("label", Je, [
            e[45] || (e[45] = t("span", { class: "field-label" }, [
              t("span", null, "Default namespace")
            ], -1)),
            w(t("input", {
              "onUpdate:modelValue": e[11] || (e[11] = (n) => k.value = n),
              autocomplete: "off",
              placeholder: "default",
              onInput: e[12] || (e[12] = (n) => v.value = null)
            }, null, 544), [
              [I, k.value]
            ])
          ])
        ]),
        t("label", _e, [
          e[46] || (e[46] = t("span", { class: "field-label" }, [
            t("span", null, "API Server URL"),
            t("em", null, "Required")
          ], -1)),
          w(t("input", {
            "onUpdate:modelValue": e[13] || (e[13] = (n) => V.value = n),
            type: "url",
            inputmode: "url",
            autocomplete: "url",
            placeholder: "https://10.0.0.1:6443",
            onInput: e[14] || (e[14] = (n) => v.value = null)
          }, null, 544), [
            [I, V.value]
          ]),
          e[47] || (e[47] = t("small", null, "HTTPS endpoint of your Kubernetes API server (private cluster IPs supported).", -1))
        ]),
        t("label", ze, [
          e[48] || (e[48] = t("span", { class: "field-label" }, [
            t("span", null, "Service Account Token"),
            t("em", null, "Required")
          ], -1)),
          t("span", Ye, [
            w(t("input", {
              "onUpdate:modelValue": e[15] || (e[15] = (n) => U.value = n),
              type: u.value ? "text" : "password",
              autocomplete: "new-password",
              placeholder: "eyJhbGciOiJSUzI1NiIs...",
              onInput: e[16] || (e[16] = (n) => v.value = null)
            }, null, 40, Ge), [
              [_, U.value]
            ]),
            t("button", {
              type: "button",
              class: "reveal",
              "aria-label": u.value ? "Hide token" : "Show token",
              onClick: e[17] || (e[17] = (n) => u.value = !u.value)
            }, g(u.value ? "Hide" : "Show"), 9, Qe)
          ]),
          e[49] || (e[49] = t("small", null, "Encrypted in private component context; never exposed to callers or prompts.", -1))
        ])
      ])),
      t("div", Xe, [
        t("button", {
          type: "button",
          class: "advanced-toggle",
          "aria-expanded": r.value,
          onClick: e[18] || (e[18] = (n) => r.value = !r.value)
        }, [
          t("span", et, [
            e[50] || (e[50] = t("strong", null, "Advanced settings", -1)),
            t("small", {
              class: D({ warn: G.value, accent: Q.value })
            }, g(X.value), 3)
          ]),
          t("span", {
            class: D(["adv-chevron", { open: r.value }]),
            "aria-hidden": "true"
          }, "▾", 2)
        ], 8, Ze),
        r.value ? (p(), f("div", tt, [
          t("label", nt, [
            e[51] || (e[51] = t("span", { class: "field-label" }, [
              t("span", null, "Cluster CA Certificate (PEM)"),
              t("em", null, "Optional")
            ], -1)),
            w(t("textarea", {
              "onUpdate:modelValue": e[19] || (e[19] = (n) => s.value = n),
              class: "mono-area",
              rows: "3",
              spellcheck: "false",
              placeholder: `-----BEGIN CERTIFICATE-----
...
-----END CERTIFICATE-----`,
              onInput: e[20] || (e[20] = (n) => v.value = null)
            }, null, 544), [
              [I, s.value]
            ]),
            e[52] || (e[52] = t("small", null, "Required only if your cluster uses a private CA not trusted by the host.", -1))
          ]),
          t("label", lt, [
            e[53] || (e[53] = t("span", { class: "field-label" }, [
              t("span", null, "Allowed Namespaces"),
              t("em", null, "Optional")
            ], -1)),
            w(t("input", {
              "onUpdate:modelValue": e[21] || (e[21] = (n) => d.value = n),
              autocomplete: "off",
              placeholder: "default, staging, production",
              onInput: e[22] || (e[22] = (n) => v.value = null)
            }, null, 544), [
              [I, d.value]
            ]),
            e[54] || (e[54] = t("small", null, "Comma-separated allowlist restricting every read and write tool. Leave empty for all accessible namespaces.", -1))
          ]),
          t("div", st, [
            t("label", at, [
              e[55] || (e[55] = t("span", { class: "field-label" }, [
                t("span", null, "Request timeout (sec)")
              ], -1)),
              w(t("input", {
                "onUpdate:modelValue": e[23] || (e[23] = (n) => m.value = n),
                type: "number",
                min: "5",
                max: "120",
                onInput: e[24] || (e[24] = (n) => v.value = null)
              }, null, 544), [
                [
                  I,
                  m.value,
                  void 0,
                  { number: !0 }
                ]
              ])
            ]),
            t("label", ot, [
              e[56] || (e[56] = t("span", { class: "field-label" }, [
                t("span", null, "Default log tail lines")
              ], -1)),
              w(t("input", {
                "onUpdate:modelValue": e[25] || (e[25] = (n) => R.value = n),
                type: "number",
                min: "1",
                max: "2000",
                onInput: e[26] || (e[26] = (n) => v.value = null)
              }, null, 544), [
                [
                  I,
                  R.value,
                  void 0,
                  { number: !0 }
                ]
              ])
            ])
          ]),
          t("label", rt, [
            w(t("input", {
              "onUpdate:modelValue": e[27] || (e[27] = (n) => x.value = n),
              type: "checkbox",
              onChange: e[28] || (e[28] = (n) => v.value = null)
            }, null, 544), [
              [ue, x.value]
            ]),
            e[57] || (e[57] = t("span", { class: "toggle-copy" }, [
              t("strong", null, "Skip TLS verification"),
              t("small", null, "Disable certificate verification for self-signed local dev or lab clusters.")
            ], -1))
          ]),
          x.value ? (p(), f("div", ut, [...e[58] || (e[58] = [
            t("span", { class: "banner-icon" }, "!", -1),
            t("div", null, [
              t("strong", null, "TLS verification disabled"),
              t("small", null, "Only use this for trusted internal dev clusters. Prefer pasting the Cluster CA Certificate for production.")
            ], -1)
          ])])) : S("", !0)
        ])) : S("", !0)
      ]),
      e[64] || (e[64] = t("p", { class: "security-note" }, [
        t("span", { "aria-hidden": "true" }, "◆"),
        t("span", null, [
          L("Token is encrypted at rest. Kubernetes "),
          t("code", null, "Secret"),
          L(" objects are permanently blocked, and scaling, restarts, or pod deletes always require human approval.")
        ])
      ], -1)),
      h.value ? (p(), f("div", it, [
        e[60] || (e[60] = t("span", { class: "banner-icon" }, "!", -1)),
        t("div", null, [
          e[59] || (e[59] = t("strong", null, "Connection check failed", -1)),
          t("small", null, g(h.value), 1)
        ])
      ])) : S("", !0),
      v.value ? (p(), f("div", ct, [
        e[62] || (e[62] = t("span", { class: "banner-icon" }, "✓", -1)),
        t("div", null, [
          t("strong", null, "Cluster reachable · " + g(v.value.version || "Kubernetes"), 1),
          t("small", null, [
            v.value.namespace_count && v.value.namespace_count > 0 ? (p(), f(O, { key: 0 }, [
              L(g(v.value.namespace_count) + " accessible namespace" + g(v.value.namespace_count === 1 ? "" : "s"), 1),
              v.value.sample_namespaces?.length ? (p(), f(O, { key: 0 }, [
                L(": " + g(v.value.sample_namespaces.join(", ")), 1)
              ], 64)) : S("", !0),
              e[61] || (e[61] = L(". ", -1))
            ], 64)) : (p(), f(O, { key: 1 }, [
              L(" Connected to API server (namespace listing restricted by RBAC; default namespace still usable). ")
            ], 64))
          ])
        ])
      ])) : S("", !0),
      P.value ? (p(), f("div", dt, [
        e[63] || (e[63] = t("span", { class: "banner-icon" }, "✓", -1)),
        t("div", null, [
          t("strong", null, g(P.value), 1)
        ])
      ])) : S("", !0),
      t("footer", vt, [
        t("button", {
          type: "button",
          class: "secondary",
          disabled: M.value || K.value,
          onClick: ee
        }, [
          M.value ? (p(), f("span", ft)) : S("", !0),
          L(" " + g(M.value ? "Testing…" : "Test Connection"), 1)
        ], 8, pt),
        t("button", {
          type: "submit",
          class: "primary",
          disabled: K.value || M.value
        }, [
          K.value ? (p(), f("span", bt)) : S("", !0),
          L(" " + g(K.value ? "Connecting…" : "Save & Connect"), 1)
        ], 8, mt)
      ])
    ], 32));
  }
});
export {
  Ct as default
};
