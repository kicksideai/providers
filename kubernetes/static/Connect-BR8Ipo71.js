import { defineComponent as ce, computed as M, ref as m, watch as ne, openBlock as v, createElementBlock as p, withModifiers as J, createElementVNode as t, normalizeClass as q, createCommentVNode as C, createTextVNode as w, withDirectives as x, vModelText as I, toDisplayString as b, Fragment as W, renderList as ve, vModelSelect as pe, vModelDynamic as le, vModelCheckbox as fe } from "vue";
import { api as Y } from "@wippy-fe/proxy";
import { u as me, a as be } from "./wc-runtime-BSKB6yGs.js";
function se(g) {
  const i = g.trim();
  if (i.length >= 2 && (i.startsWith('"') && i.endsWith('"') || i.startsWith("'") && i.endsWith("'"))) {
    const s = i.slice(1, -1);
    return i.startsWith('"') ? s.replace(/\\n/g, `
`).replace(/\\"/g, '"').replace(/\\\\/g, "\\") : s.replace(/''/g, "'");
  }
  return i;
}
function ge(g) {
  let i = null;
  for (let s = 0; s < g.length; s++) {
    const o = g[s];
    if ((o === '"' || o === "'") && g[s - 1] !== "\\")
      i = i === o ? null : i === null ? o : i;
    else if (o === "#" && i === null && (s === 0 || /\s/.test(g[s - 1])))
      return g.slice(0, s);
  }
  return g;
}
function G(g) {
  const i = se(g);
  return i === "true" ? !0 : i === "false" ? !1 : i === "null" || i === "~" ? "" : i;
}
function ke(g) {
  const i = g.replace(/\r\n/g, `
`).split(`
`), s = [];
  for (const r of i) {
    const u = ge(r);
    if (!u.trim()) continue;
    const l = u.length - u.trimStart().length;
    s.push({ indent: l, text: u.trim() });
  }
  let o = 0;
  function N(r) {
    return o >= s.length ? {} : s[o].text.startsWith("- ") || s[o].text === "-" ? A(s[o].indent) : S(r);
  }
  function A(r) {
    const u = [];
    for (; o < s.length && s[o].indent === r && (s[o].text.startsWith("- ") || s[o].text === "-"); ) {
      const l = s[o].text.slice(1).trim();
      if (o++, !l)
        o < s.length && s[o].indent > r ? u.push(N(s[o].indent)) : u.push(null);
      else {
        const d = P(l);
        if (d) {
          const f = {};
          if (d.value === "" ? o < s.length && s[o].indent > r ? f[d.key] = N(s[o].indent) : f[d.key] = {} : d.value === "|" || d.value === "|-" ? f[d.key] = h(r) : f[d.key] = G(d.value), o < s.length && s[o].indent > r) {
            const B = S(s[o].indent);
            Object.assign(f, B);
          }
          u.push(f);
        } else
          u.push(G(l));
      }
    }
    return u;
  }
  function h(r) {
    const u = [];
    let l = -1;
    for (; o < s.length && s[o].indent > r; )
      l === -1 && (l = s[o].indent), u.push(s[o].text), o++;
    return u.join(`
`);
  }
  function P(r) {
    let u = null;
    for (let l = 0; l < r.length; l++) {
      const d = r[l];
      if ((d === '"' || d === "'") && r[l - 1] !== "\\")
        u = u === d ? null : u === null ? d : u;
      else if (d === ":" && u === null) {
        const f = r[l + 1];
        if (f === void 0 || f === " ")
          return {
            key: se(r.slice(0, l)),
            value: r.slice(l + 1).trim()
          };
      }
    }
    return null;
  }
  function S(r) {
    const u = {};
    for (; o < s.length && s[o].indent === r && !s[o].text.startsWith("- "); ) {
      const l = P(s[o].text);
      if (!l) {
        o++;
        continue;
      }
      o++, l.value === "|" || l.value === "|-" ? u[l.key] = h(r) : l.value === "" ? o < s.length && s[o].indent > r ? u[l.key] = N(s[o].indent) : u[l.key] = "" : l.value === "{}" ? u[l.key] = {} : l.value === "[]" ? u[l.key] = [] : u[l.key] = G(l.value);
    }
    return u;
  }
  const y = N(s.length > 0 ? s[0].indent : 0);
  return y && typeof y == "object" && !Array.isArray(y) ? y : {};
}
function ye(g) {
  const i = g.replace(/\s+/g, "");
  if (!i) return "";
  try {
    return globalThis.atob(i);
  } catch {
    return "";
  }
}
function Ce(g) {
  return g === !0 || g === "true";
}
function we(g) {
  const i = g.trim();
  if (!i)
    return { ok: !1, error: "Paste a kubeconfig YAML or JSON document to extract cluster details.", currentContext: "", contexts: [] };
  let s;
  try {
    s = i.startsWith("{") ? JSON.parse(i) : ke(i);
  } catch {
    return { ok: !1, error: "Could not parse kubeconfig. Check that it is valid YAML or JSON.", currentContext: "", contexts: [] };
  }
  const o = Array.isArray(s.clusters) ? s.clusters : [], N = Array.isArray(s.users) ? s.users : [], A = Array.isArray(s.contexts) ? s.contexts : [];
  if (o.length === 0)
    return { ok: !1, error: "No clusters found in this kubeconfig. Make sure it includes a clusters section with server URL.", currentContext: "", contexts: [] };
  const h = /* @__PURE__ */ new Map();
  for (const l of o)
    l?.name && l.cluster && h.set(String(l.name), l.cluster);
  const P = /* @__PURE__ */ new Map();
  for (const l of N)
    l?.name && l.user && P.set(String(l.name), l.user);
  const S = A.length > 0 ? A : [{ name: String(o[0].name || "default"), context: { cluster: String(o[0].name || ""), user: String(N[0]?.name || "") } }], y = [];
  for (const l of S) {
    const d = String(l?.name || "").trim(), f = String(l?.context?.cluster || "").trim(), B = String(l?.context?.user || "").trim(), U = h.get(f), $ = P.get(B);
    if (!U?.server) continue;
    const K = String(U.server).trim().replace(/\/+$/, ""), V = typeof U["certificate-authority-data"] == "string" ? ye(U["certificate-authority-data"]) : "", R = Ce(U["insecure-skip-tls-verify"]), E = typeof l?.context?.namespace == "string" && l.context.namespace.trim() ? l.context.namespace.trim() : "default", L = typeof $?.token == "string" ? $.token.trim() : "";
    let k, c;
    L || ($?.exec ? (k = "exec", c = "This context uses an external exec auth plugin (e.g. aws/gcloud/kubelogin), which cannot run inside KickSide. Paste a ServiceAccount bearer token below to finish connecting.") : $?.["client-certificate-data"] || $?.["client-certificate"] ? (k = "client-cert", c = "Client-certificate authentication is not supported yet. Cluster URL and CA were extracted — paste a ServiceAccount bearer token below to finish connecting.") : $?.["auth-provider"] ? (k = "auth-provider", c = "Legacy auth-provider credentials are not supported. Paste a ServiceAccount bearer token below to finish connecting.") : (k = "missing-token", c = "No bearer token was found for this user. Paste a ServiceAccount bearer token below to finish connecting.")), y.push({
      name: d || f,
      clusterName: f,
      userName: B,
      apiUrl: K,
      namespace: E,
      token: L,
      ca: V,
      insecureSkipVerify: R,
      unsupportedAuth: k,
      warning: c
    });
  }
  if (y.length === 0)
    return { ok: !1, error: "No context with a valid cluster server URL was found in this kubeconfig.", currentContext: "", contexts: [] };
  const r = typeof s["current-context"] == "string" ? s["current-context"].trim() : "";
  return { ok: !0, currentContext: y.some((l) => l.name === r) ? r : y[0].name, contexts: y };
}
const xe = {
  class: "mode-tabs",
  role: "tablist",
  "aria-label": "Setup mode"
}, Se = ["aria-selected"], Ae = ["aria-selected"], he = {
  key: 0,
  class: "section"
}, Ue = { class: "field" }, Ne = { class: "field-label" }, $e = { class: "label-actions" }, Ie = { class: "file-btn" }, Pe = {
  key: 0,
  class: "inline-err"
}, Re = {
  key: 0,
  class: "banner warn",
  role: "status"
}, Te = {
  key: 0,
  class: "field"
}, Le = { class: "field-label" }, Ke = ["value"], Ve = {
  class: "summary-pill",
  role: "status"
}, Ee = {
  key: 1,
  class: "banner warn",
  role: "status"
}, Me = { class: "grid-2" }, Be = { class: "field" }, De = { class: "field" }, Oe = { class: "field" }, Fe = {
  key: 2,
  class: "field"
}, qe = { class: "secret-wrap" }, We = ["type"], je = ["aria-label", "aria-pressed"], He = {
  key: 1,
  class: "section"
}, Je = { class: "grid-2" }, ze = { class: "field" }, Ye = { class: "field" }, Ge = { class: "field" }, Qe = { class: "field" }, Xe = { class: "secret-wrap" }, Ze = ["type"], _e = ["aria-label", "aria-pressed"], et = { class: "advanced-box" }, tt = ["aria-expanded"], nt = { class: "adv-left" }, lt = { class: "adv-title-row" }, st = { class: "field" }, at = { class: "field" }, ot = { class: "grid-2" }, ut = { class: "field" }, rt = { class: "field" }, it = { class: "toggle-row" }, dt = {
  key: 0,
  class: "banner warn",
  role: "status"
}, ct = {
  key: 2,
  class: "banner error",
  role: "alert"
}, vt = {
  key: 3,
  class: "banner success",
  role: "status"
}, pt = {
  key: 4,
  class: "banner success",
  role: "status"
}, ft = { class: "actions" }, mt = ["disabled"], bt = {
  key: 0,
  class: "spinner dark"
}, gt = ["disabled"], kt = {
  key: 0,
  class: "spinner"
}, xt = /* @__PURE__ */ ce({
  __name: "Connect",
  setup(g) {
    const i = me(), s = be(), o = M(() => String(i.value.componentId || "").trim()), N = M(() => o.value !== ""), A = m("kubeconfig"), h = m(""), P = m(!1), S = m(""), y = m(i.value.initialName || ""), r = m(""), u = m(""), l = m("default"), d = m(!1), f = m(!1), B = `k8s-adv-${Math.random().toString(36).slice(2, 9)}`, U = m(""), $ = m(""), K = m(30), V = m(200), R = m(!1), E = m(!1), L = m(!1), k = m(""), c = m(null), j = m(""), O = M(() => h.value.trim() ? we(h.value) : null), D = M(
      () => O.value?.ok ? O.value.contexts : []
    ), T = M(() => D.value.length ? D.value.find((a) => a.name === S.value) || D.value[0] : null);
    function Q(a) {
      r.value = a.apiUrl, l.value = a.namespace || "default", a.token && (u.value = a.token), U.value = a.ca || "", R.value = !!a.insecureSkipVerify, y.value.trim() || (y.value = a.name), c.value = null, k.value = "";
    }
    ne(O, (a) => {
      if (!a?.ok) return;
      (!S.value || !a.contexts.some((n) => n.name === S.value)) && (S.value = a.currentContext);
      const e = a.contexts.find((n) => n.name === S.value) || a.contexts[0];
      e && Q(e);
    }), ne(S, (a) => {
      const e = D.value.find((n) => n.name === a);
      e && Q(e);
    });
    const X = M(() => R.value), Z = M(() => {
      let a = 0;
      return U.value.trim() && (a += 1), $.value.trim() && (a += 1), R.value && (a += 1), Number(K.value) !== 30 && (a += 1), Number(V.value) !== 200 && (a += 1), a;
    }), ae = M(() => {
      const a = [`${K.value}s timeout`, `${V.value} log lines`];
      return U.value.trim() && a.push("Custom CA"), $.value.trim() && a.push("Scoped namespaces"), R.value || a.push("TLS verified"), a.join(" · ");
    }), F = m("");
    function _(a) {
      if (F.value = "", !a) return;
      if (a.size > 512 * 1024) {
        F.value = "Kubeconfig file is too large (max 512 KB).";
        return;
      }
      const e = new FileReader();
      e.onload = () => {
        h.value = String(e.result || "");
      }, e.onerror = () => {
        F.value = "Could not read the selected file.";
      }, e.readAsText(a);
    }
    function oe(a) {
      const e = a.target;
      _(e.files?.[0]), e.value = "";
    }
    function ue(a) {
      P.value = !1, _(a.dataTransfer?.files?.[0]);
    }
    function re() {
      h.value = "", S.value = "", F.value = "", c.value = null, k.value = "";
    }
    function ee(a, e) {
      const n = a?.response;
      return n?.data?.error ? n.data.error : a instanceof Error && a.message ? a.message : e;
    }
    function z() {
      return {
        api_url: r.value.trim().replace(/\/+$/, ""),
        token: u.value.trim(),
        namespace: l.value.trim() || "default",
        ca: U.value.trim() || void 0,
        allowed_namespaces: $.value.trim() || void 0,
        timeout_seconds: String(Number(K.value) || 30),
        default_tail_lines: String(Number(V.value) || 200),
        insecure_skip_verify: R.value
      };
    }
    function te() {
      const a = r.value.trim();
      if (!a)
        return A.value === "kubeconfig" ? "Paste a valid kubeconfig with a server URL, or switch to Manual setup." : "Enter the Kubernetes API server URL (for example https://10.0.0.1:6443).";
      try {
        if (new URL(a).protocol !== "https:") return "Kubernetes API server URL must use https://.";
      } catch {
        return "Enter a valid HTTPS Kubernetes API server URL.";
      }
      if (!u.value.trim())
        return "Enter a ServiceAccount bearer token. Client certificates and exec plugins are not supported yet.";
      const e = Number(K.value);
      if (!Number.isFinite(e) || e < 5 || e > 120)
        return f.value = !0, "Request timeout must be between 5 and 120 seconds.";
      const n = Number(V.value);
      return !Number.isFinite(n) || n < 1 || n > 2e3 ? (f.value = !0, "Default log tail lines must be between 1 and 2000.") : "";
    }
    async function ie() {
      k.value = "", j.value = "", c.value = null;
      const a = te();
      if (a) {
        k.value = a;
        return;
      }
      E.value = !0;
      try {
        const n = (await Y.post("/api/v1/kubernetes/test-connection", z())).data;
        if (!n?.success)
          throw new Error(n?.error || "Could not reach the Kubernetes cluster.");
        c.value = n;
      } catch (e) {
        k.value = ee(e, "Could not reach the Kubernetes cluster.");
      } finally {
        E.value = !1;
      }
    }
    async function de() {
      k.value = "", j.value = "";
      const a = te();
      if (a) {
        k.value = a;
        return;
      }
      L.value = !0;
      try {
        const e = y.value.trim() || T.value?.name || "Kubernetes Cluster", H = (N.value ? await Y.put(`/api/v1/kubernetes/connections/${encodeURIComponent(o.value)}`, {
          name: e,
          private_context: z()
        }) : await Y.post("/api/v1/connections", {
          impl_id: "kickside.kubernetes.connection:connection",
          name: e,
          private_context: z(),
          validate: !0
        })).data;
        if (!H?.success)
          throw new Error(H?.error || "Could not save and verify this Kubernetes connection.");
        j.value = N.value ? `Updated "${e}".` : `Connected "${e}".`, s("connection-saved", { success: !0, component_id: H.component_id || o.value });
      } catch (e) {
        k.value = ee(e, "Could not save and verify this Kubernetes connection."), s("connection-saved", { success: !1, error: k.value });
      } finally {
        L.value = !1;
      }
    }
    return (a, e) => (v(), p("form", {
      class: "k8s",
      "aria-label": "Kubernetes cluster connection",
      onSubmit: J(de, ["prevent"])
    }, [
      t("div", xe, [
        t("button", {
          type: "button",
          role: "tab",
          class: q(["mode-tab", { active: A.value === "kubeconfig" }]),
          "aria-selected": A.value === "kubeconfig",
          onClick: e[0] || (e[0] = (n) => {
            A.value = "kubeconfig", k.value = "";
          })
        }, " Kubeconfig ", 10, Se),
        t("button", {
          type: "button",
          role: "tab",
          class: q(["mode-tab", { active: A.value === "manual" }]),
          "aria-selected": A.value === "manual",
          onClick: e[1] || (e[1] = (n) => {
            A.value = "manual", k.value = "";
          })
        }, " Manual setup ", 10, Ae)
      ]),
      A.value === "kubeconfig" ? (v(), p("section", he, [
        t("div", Ue, [
          t("span", Ne, [
            e[34] || (e[34] = t("span", null, "Kubeconfig YAML or JSON", -1)),
            t("span", $e, [
              h.value ? (v(), p("button", {
                key: 0,
                type: "button",
                class: "text-btn",
                onClick: re
              }, "Clear")) : C("", !0),
              t("label", Ie, [
                e[33] || (e[33] = w(" Load file ", -1)),
                t("input", {
                  type: "file",
                  accept: ".yaml,.yml,.json,.conf,.kubeconfig,text/plain",
                  onChange: oe
                }, null, 32)
              ])
            ])
          ]),
          t("div", {
            class: q(["drop-wrap", { dragging: P.value }]),
            onDragover: e[3] || (e[3] = J((n) => P.value = !0, ["prevent"])),
            onDragleave: e[4] || (e[4] = J((n) => P.value = !1, ["prevent"])),
            onDrop: J(ue, ["prevent"])
          }, [
            x(t("textarea", {
              "onUpdate:modelValue": e[2] || (e[2] = (n) => h.value = n),
              class: "mono-area",
              rows: "5",
              spellcheck: "false",
              autocomplete: "off",
              placeholder: `Paste or drop a kubeconfig file…
apiVersion: v1
kind: Config
clusters:
  - name: prod`
            }, null, 512), [
              [I, h.value]
            ])
          ], 34),
          e[35] || (e[35] = t("small", null, "Parsed locally in your browser. Only the selected API server URL, CA, namespace, and bearer token are saved.", -1)),
          F.value ? (v(), p("small", Pe, b(F.value), 1)) : C("", !0)
        ]),
        O.value && !O.value.ok ? (v(), p("div", Re, [
          e[37] || (e[37] = t("span", { class: "banner-icon" }, "!", -1)),
          t("div", null, [
            e[36] || (e[36] = t("strong", null, "Could not extract cluster", -1)),
            t("small", null, b(O.value.error), 1)
          ])
        ])) : T.value ? (v(), p(W, { key: 1 }, [
          D.value.length > 1 ? (v(), p("label", Te, [
            t("span", Le, [
              e[38] || (e[38] = t("span", null, "Context", -1)),
              t("em", null, b(D.value.length) + " found", 1)
            ]),
            x(t("select", {
              "onUpdate:modelValue": e[5] || (e[5] = (n) => S.value = n),
              class: "select-input"
            }, [
              (v(!0), p(W, null, ve(D.value, (n) => (v(), p("option", {
                key: n.name,
                value: n.name
              }, b(n.name) + " — " + b(n.apiUrl), 9, Ke))), 128))
            ], 512), [
              [pe, S.value]
            ])
          ])) : C("", !0),
          t("div", Ve, [
            t("span", {
              class: q(["pill-dot", { warn: !!T.value.warning }])
            }, null, 2),
            t("span", null, [
              e[39] || (e[39] = w(" Extracted ", -1)),
              t("strong", null, b(T.value.clusterName || T.value.name), 1),
              e[40] || (e[40] = w(" · ", -1)),
              t("code", null, b(r.value || T.value.apiUrl), 1),
              e[41] || (e[41] = w(" · namespace ", -1)),
              t("code", null, b(l.value || T.value.namespace), 1),
              U.value.trim() ? (v(), p(W, { key: 0 }, [
                w(" · CA included")
              ], 64)) : C("", !0)
            ])
          ]),
          T.value.warning ? (v(), p("div", Ee, [
            e[43] || (e[43] = t("span", { class: "banner-icon" }, "!", -1)),
            t("div", null, [
              e[42] || (e[42] = t("strong", null, "Bearer token needed", -1)),
              t("small", null, b(T.value.warning), 1)
            ])
          ])) : C("", !0),
          t("div", Me, [
            t("label", Be, [
              e[44] || (e[44] = t("span", { class: "field-label" }, [
                t("span", null, "Connection name")
              ], -1)),
              x(t("input", {
                "onUpdate:modelValue": e[6] || (e[6] = (n) => y.value = n),
                autocomplete: "off",
                placeholder: "prod-k3s"
              }, null, 512), [
                [I, y.value]
              ])
            ]),
            t("label", De, [
              e[45] || (e[45] = t("span", { class: "field-label" }, [
                t("span", null, "Default namespace")
              ], -1)),
              x(t("input", {
                "onUpdate:modelValue": e[7] || (e[7] = (n) => l.value = n),
                autocomplete: "off",
                placeholder: "default",
                onInput: e[8] || (e[8] = (n) => c.value = null)
              }, null, 544), [
                [I, l.value]
              ])
            ])
          ]),
          t("label", Oe, [
            e[46] || (e[46] = t("span", { class: "field-label" }, [
              t("span", null, "API Server URL"),
              t("em", null, "Editable")
            ], -1)),
            x(t("input", {
              "onUpdate:modelValue": e[9] || (e[9] = (n) => r.value = n),
              type: "url",
              inputmode: "url",
              autocomplete: "url",
              placeholder: "https://10.0.0.1:6443",
              onInput: e[10] || (e[10] = (n) => c.value = null)
            }, null, 544), [
              [I, r.value]
            ]),
            e[47] || (e[47] = t("small", null, [
              w("Override if your kubeconfig points to localhost (e.g. "),
              t("code", null, "127.0.0.1:6443"),
              w(").")
            ], -1))
          ]),
          T.value.warning || !u.value ? (v(), p("label", Fe, [
            e[48] || (e[48] = t("span", { class: "field-label" }, [
              t("span", null, "Service Account Token"),
              t("em", null, "Required")
            ], -1)),
            t("span", qe, [
              x(t("input", {
                "onUpdate:modelValue": e[11] || (e[11] = (n) => u.value = n),
                type: d.value ? "text" : "password",
                autocomplete: "new-password",
                placeholder: "Paste a ServiceAccount bearer token",
                onInput: e[12] || (e[12] = (n) => c.value = null)
              }, null, 40, We), [
                [le, u.value]
              ]),
              t("button", {
                type: "button",
                class: "reveal",
                "aria-label": d.value ? "Hide token" : "Show token",
                "aria-pressed": d.value,
                onClick: e[13] || (e[13] = (n) => d.value = !d.value)
              }, b(d.value ? "Hide" : "Show"), 9, je)
            ])
          ])) : C("", !0)
        ], 64)) : C("", !0)
      ])) : (v(), p("section", He, [
        t("div", Je, [
          t("label", ze, [
            e[49] || (e[49] = t("span", { class: "field-label" }, [
              t("span", null, "Connection name")
            ], -1)),
            x(t("input", {
              "onUpdate:modelValue": e[14] || (e[14] = (n) => y.value = n),
              autocomplete: "off",
              placeholder: "Production k3s"
            }, null, 512), [
              [I, y.value]
            ])
          ]),
          t("label", Ye, [
            e[50] || (e[50] = t("span", { class: "field-label" }, [
              t("span", null, "Default namespace")
            ], -1)),
            x(t("input", {
              "onUpdate:modelValue": e[15] || (e[15] = (n) => l.value = n),
              autocomplete: "off",
              placeholder: "default",
              onInput: e[16] || (e[16] = (n) => c.value = null)
            }, null, 544), [
              [I, l.value]
            ])
          ])
        ]),
        t("label", Ge, [
          e[51] || (e[51] = t("span", { class: "field-label" }, [
            t("span", null, "API Server URL"),
            t("em", null, "Required")
          ], -1)),
          x(t("input", {
            "onUpdate:modelValue": e[17] || (e[17] = (n) => r.value = n),
            type: "url",
            inputmode: "url",
            autocomplete: "url",
            placeholder: "https://10.0.0.1:6443",
            onInput: e[18] || (e[18] = (n) => c.value = null)
          }, null, 544), [
            [I, r.value]
          ]),
          e[52] || (e[52] = t("small", null, "HTTPS endpoint of your Kubernetes API server (private cluster IPs supported).", -1))
        ]),
        t("label", Qe, [
          e[53] || (e[53] = t("span", { class: "field-label" }, [
            t("span", null, "Service Account Token"),
            t("em", null, "Required")
          ], -1)),
          t("span", Xe, [
            x(t("input", {
              "onUpdate:modelValue": e[19] || (e[19] = (n) => u.value = n),
              type: d.value ? "text" : "password",
              autocomplete: "new-password",
              placeholder: "eyJhbGciOiJSUzI1NiIs...",
              onInput: e[20] || (e[20] = (n) => c.value = null)
            }, null, 40, Ze), [
              [le, u.value]
            ]),
            t("button", {
              type: "button",
              class: "reveal",
              "aria-label": d.value ? "Hide token" : "Show token",
              "aria-pressed": d.value,
              onClick: e[21] || (e[21] = (n) => d.value = !d.value)
            }, b(d.value ? "Hide" : "Show"), 9, _e)
          ]),
          e[54] || (e[54] = t("small", null, "Encrypted in private component context; never exposed to callers or prompts.", -1))
        ])
      ])),
      t("div", et, [
        t("button", {
          type: "button",
          class: "advanced-toggle",
          "aria-expanded": f.value,
          "aria-controls": B,
          onClick: e[22] || (e[22] = (n) => f.value = !f.value)
        }, [
          t("span", nt, [
            t("span", lt, [
              e[55] || (e[55] = t("strong", null, "Advanced settings", -1)),
              Z.value ? (v(), p("span", {
                key: 0,
                class: q(["adv-badge", { warn: X.value }])
              }, b(X.value ? "TLS unverified" : `${Z.value} set`), 3)) : C("", !0)
            ]),
            t("small", null, b(ae.value), 1)
          ]),
          (v(), p("svg", {
            class: q(["adv-chevron", { open: f.value }]),
            viewBox: "0 0 16 16",
            fill: "none",
            stroke: "currentColor",
            "stroke-width": "1.8",
            "stroke-linecap": "round",
            "stroke-linejoin": "round",
            "aria-hidden": "true"
          }, [...e[56] || (e[56] = [
            t("path", { d: "M4 6l4 4 4-4" }, null, -1)
          ])], 2))
        ], 8, tt),
        f.value ? (v(), p("div", {
          key: 0,
          id: B,
          class: "advanced-body"
        }, [
          t("label", st, [
            e[57] || (e[57] = t("span", { class: "field-label" }, [
              t("span", null, "Cluster CA Certificate (PEM)"),
              t("em", null, "Optional")
            ], -1)),
            x(t("textarea", {
              "onUpdate:modelValue": e[23] || (e[23] = (n) => U.value = n),
              class: "mono-area",
              rows: "3",
              spellcheck: "false",
              placeholder: `-----BEGIN CERTIFICATE-----
...
-----END CERTIFICATE-----`,
              onInput: e[24] || (e[24] = (n) => c.value = null)
            }, null, 544), [
              [I, U.value]
            ]),
            e[58] || (e[58] = t("small", null, "Required only if your cluster uses a private CA not trusted by the host.", -1))
          ]),
          t("label", at, [
            e[59] || (e[59] = t("span", { class: "field-label" }, [
              t("span", null, "Allowed Namespaces"),
              t("em", null, "Optional")
            ], -1)),
            x(t("input", {
              "onUpdate:modelValue": e[25] || (e[25] = (n) => $.value = n),
              autocomplete: "off",
              placeholder: "default, staging, production",
              onInput: e[26] || (e[26] = (n) => c.value = null)
            }, null, 544), [
              [I, $.value]
            ]),
            e[60] || (e[60] = t("small", null, "Comma-separated allowlist restricting every read and write tool. Leave empty for all accessible namespaces.", -1))
          ]),
          t("div", ot, [
            t("label", ut, [
              e[61] || (e[61] = t("span", { class: "field-label" }, [
                t("span", null, "Request timeout (sec)")
              ], -1)),
              x(t("input", {
                "onUpdate:modelValue": e[27] || (e[27] = (n) => K.value = n),
                type: "number",
                min: "5",
                max: "120",
                onInput: e[28] || (e[28] = (n) => c.value = null)
              }, null, 544), [
                [
                  I,
                  K.value,
                  void 0,
                  { number: !0 }
                ]
              ])
            ]),
            t("label", rt, [
              e[62] || (e[62] = t("span", { class: "field-label" }, [
                t("span", null, "Default log tail lines")
              ], -1)),
              x(t("input", {
                "onUpdate:modelValue": e[29] || (e[29] = (n) => V.value = n),
                type: "number",
                min: "1",
                max: "2000",
                onInput: e[30] || (e[30] = (n) => c.value = null)
              }, null, 544), [
                [
                  I,
                  V.value,
                  void 0,
                  { number: !0 }
                ]
              ])
            ])
          ]),
          t("label", it, [
            x(t("input", {
              "onUpdate:modelValue": e[31] || (e[31] = (n) => R.value = n),
              type: "checkbox",
              onChange: e[32] || (e[32] = (n) => c.value = null)
            }, null, 544), [
              [fe, R.value]
            ]),
            e[63] || (e[63] = t("span", { class: "toggle-copy" }, [
              t("strong", null, "Skip TLS verification"),
              t("small", null, "Disable certificate verification for self-signed local dev or lab clusters.")
            ], -1))
          ]),
          R.value ? (v(), p("div", dt, [...e[64] || (e[64] = [
            t("span", { class: "banner-icon" }, "!", -1),
            t("div", null, [
              t("strong", null, "TLS verification disabled"),
              t("small", null, "Only use this for trusted internal dev clusters. Prefer pasting the Cluster CA Certificate for production.")
            ], -1)
          ])])) : C("", !0)
        ])) : C("", !0)
      ]),
      e[70] || (e[70] = t("p", { class: "security-note" }, [
        t("span", { "aria-hidden": "true" }, "◆"),
        t("span", null, [
          w("Token is encrypted at rest. Kubernetes "),
          t("code", null, "Secret"),
          w(" objects are permanently blocked, and scaling, restarts, or pod deletes always require human approval.")
        ])
      ], -1)),
      k.value ? (v(), p("div", ct, [
        e[66] || (e[66] = t("span", { class: "banner-icon" }, "!", -1)),
        t("div", null, [
          e[65] || (e[65] = t("strong", null, "Connection check failed", -1)),
          t("small", null, b(k.value), 1)
        ])
      ])) : C("", !0),
      c.value ? (v(), p("div", vt, [
        e[68] || (e[68] = t("span", { class: "banner-icon" }, "✓", -1)),
        t("div", null, [
          t("strong", null, "Cluster reachable · " + b(c.value.version || "Kubernetes"), 1),
          t("small", null, [
            c.value.namespace_count && c.value.namespace_count > 0 ? (v(), p(W, { key: 0 }, [
              w(b(c.value.namespace_count) + " accessible namespace" + b(c.value.namespace_count === 1 ? "" : "s"), 1),
              c.value.sample_namespaces?.length ? (v(), p(W, { key: 0 }, [
                w(": " + b(c.value.sample_namespaces.join(", ")), 1)
              ], 64)) : C("", !0),
              e[67] || (e[67] = w(". ", -1))
            ], 64)) : (v(), p(W, { key: 1 }, [
              w(" Connected to API server (namespace listing restricted by RBAC; default namespace still usable). ")
            ], 64))
          ])
        ])
      ])) : C("", !0),
      j.value ? (v(), p("div", pt, [
        e[69] || (e[69] = t("span", { class: "banner-icon" }, "✓", -1)),
        t("div", null, [
          t("strong", null, b(j.value), 1)
        ])
      ])) : C("", !0),
      t("footer", ft, [
        t("button", {
          type: "button",
          class: "secondary",
          disabled: E.value || L.value,
          onClick: ie
        }, [
          E.value ? (v(), p("span", bt)) : C("", !0),
          w(" " + b(E.value ? "Testing…" : "Test Connection"), 1)
        ], 8, mt),
        t("button", {
          type: "submit",
          class: "primary",
          disabled: L.value || E.value
        }, [
          L.value ? (v(), p("span", kt)) : C("", !0),
          w(" " + b(L.value ? N.value ? "Updating…" : "Connecting…" : N.value ? "Update & Reconnect" : "Save & Connect"), 1)
        ], 8, gt)
      ])
    ], 32));
  }
});
export {
  xt as default
};
