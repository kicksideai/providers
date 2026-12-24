import { u as me, a as we, W as ye } from "./index-R95R_fpu.js";
import { defineComponent as _e, useId as Ce, computed as F, ref as s, watch as H, onBeforeUnmount as De, openBlock as a, createElementBlock as i, normalizeClass as Ee, createVNode as h, unref as d, createElementVNode as t, toDisplayString as l, withKeys as I, withModifiers as se, createTextVNode as P, Fragment as $, renderList as le, createBlock as ze, createCommentVNode as S, withDirectives as Fe, vModelText as Ie, nextTick as Le } from "vue";
import { api as de, define as Me } from "@wippy-fe/proxy";
import { Icon as v } from "@iconify/vue";
const $e = { class: "dp" }, Se = {
  key: 0,
  class: "dp-value-main"
}, Ve = {
  class: "dp-value-name",
  "data-test": "selected-name"
}, je = { class: "dp-value-sub" }, Ae = {
  key: 1,
  class: "dp-value-main"
}, Be = ["onKeydown"], Ke = { class: "dp-head" }, Ne = {
  class: "dp-seg",
  role: "group",
  "aria-label": "Location"
}, Pe = ["aria-pressed"], Re = ["aria-pressed"], Te = ["aria-pressed"], Ue = {
  class: "dp-crumbs",
  "aria-label": "Folder path"
}, Ge = ["onClick"], qe = {
  key: 2,
  class: "dp-crumb dp-crumb-here",
  "aria-current": "location"
}, Oe = ["aria-busy"], We = {
  key: 0,
  class: "dp-alert",
  role: "alert"
}, He = { class: "dp-alert-text" }, Ye = {
  key: 1,
  class: "dp-state",
  role: "status"
}, Je = {
  key: 2,
  class: "dp-state"
}, Qe = {
  key: 3,
  class: "dp-list"
}, Xe = ["onClick"], Ze = { class: "dp-row-name" }, eo = {
  key: 0,
  class: "dp-alert",
  role: "alert"
}, oo = { class: "dp-alert-text" }, ro = { class: "dp-foot" }, to = ["disabled"], no = ["disabled"], ao = { class: "dp-body dp-link" }, io = ["for"], so = { class: "dp-link-row" }, lo = ["id", "aria-describedby", "onKeydown"], po = ["disabled"], co = ["id"], uo = {
  key: 0,
  class: "dp-alert",
  role: "alert"
}, vo = { class: "dp-alert-text" }, xo = {
  key: 1,
  class: "dp-value dp-value-on",
  "aria-live": "polite"
}, bo = { class: "dp-value-main" }, ko = { class: "dp-value-name" }, fo = { class: "dp-value-sub" }, go = { class: "dp-foot" }, ho = ["disabled"], mo = /* @__PURE__ */ _e({
  __name: "DriveFolderPicker",
  setup(ce) {
    const Y = { action: "list_folders", label: "My Drive" }, ue = { action: "list_shared_drives", label: "Shared drives" }, J = me(), ve = we(), V = Ce(), y = F(() => J.value.config?.connection_id || void 0), x = F(() => {
      const { drive_selection: o, folder_id: e, file_id: r } = J.value.config ?? {};
      if (o !== void 0)
        return (o?.kind === "folder" || o?.kind === "file") && o.id ? o : void 0;
      const n = typeof e == "string" ? /^(folder|file):(.+)$/.exec(e) : null;
      if (n) return { id: n[2], kind: n[1] };
      if (typeof e == "string" && e) return { id: e, kind: "folder" };
      if (typeof r == "string" && r) return { id: r, kind: "file" };
    }), R = s(), j = s(!1), T = F(() => {
      const o = R.value, e = x.value;
      return o && e && o.connection === y.value && o.id === e.id && o.kind === e.kind ? o : void 0;
    }), U = s(!1), m = s("browse"), c = s([]), A = F(() => c.value.at(-1)), Q = F(() => c.value[0]?.action), L = s(), w = s([]), B = s(), b = s(!1), k = s(""), G = s(!1), _ = s(""), C = s(!1), p = s(), M = s(""), q = s(), X = s(), Z = s();
    let D = 0, E = 0;
    const f = {
      folder: "tabler:folder",
      file: "tabler:file-text",
      drive: "tabler:brand-google-drive",
      shared: "tabler:folders",
      link: "tabler:link",
      chevron: "tabler:chevron-right"
    };
    function ee(o) {
      return o === "file" ? "Google Drive file" : "Google Drive folder";
    }
    function oe(o, e) {
      const n = o?.response?.data?.error;
      return typeof n == "string" ? n : o instanceof Error ? o.message : e;
    }
    function re() {
      D += 1, L.value = void 0, w.value = [], B.value = void 0, b.value = !1, k.value = "";
    }
    function xe() {
      E += 1, p.value = void 0, C.value = !1, M.value = "";
    }
    function te() {
      U.value = !1, m.value = "browse", c.value = [], re(), _.value = "";
    }
    H(y, te, { flush: "sync" }), H(_, xe, { flush: "sync" }), De(() => {
      D += 1, E += 1;
    });
    function O(o) {
      Le(() => o()?.focus());
    }
    async function K(o = !1) {
      const e = A.value;
      if (!e || b.value) return;
      const r = ++D;
      b.value = !0, k.value = "";
      try {
        const { data: n } = await de.post("/api/v1/google/drive-items", {
          connection_id: y.value,
          action: e.action,
          drive_id: e.drive_id,
          parent_id: e.parent_id,
          cursor: o ? B.value : void 0
        });
        if (r !== D) return;
        if (!n.success) throw new Error(n.error || "Could not load Drive folders");
        L.value = n.parent;
        const u = new Map((o ? w.value : []).map((g) => [g.id, g]));
        for (const g of Array.isArray(n.items) ? n.items : []) u.set(g.id, g);
        w.value = [...u.values()], B.value = n.next_cursor;
      } catch (n) {
        r === D && (G.value = o, k.value = oe(n, "Could not load Drive folders"));
      } finally {
        r === D && (b.value = !1);
      }
    }
    function z(o) {
      m.value = "browse", re(), c.value = o, K(), O(() => q.value);
    }
    function be() {
      U.value = !0, z([Y]);
    }
    function W() {
      te(), O(() => Z.value);
    }
    function ke(o) {
      const e = A.value;
      e?.action === "list_shared_drives" ? z([...c.value, { action: "list_folders", label: o.name, drive_id: o.id }]) : z([...c.value, { action: "list_folders", label: o.name, drive_id: e?.drive_id, parent_id: o.id }]);
    }
    function fe() {
      m.value = "link", O(() => X.value);
    }
    function N(o) {
      const e = [...q.value?.querySelectorAll(".dp-row") ?? []];
      if (!e.length) return;
      const r = e.indexOf(o.target), n = o.key === "ArrowDown" ? 1 : -1, u = o.key === "Home" ? 0 : o.key === "End" ? e.length - 1 : Math.min(Math.max(r + n, 0), e.length - 1);
      o.preventDefault(), e[u].focus();
    }
    async function ne(o, e) {
      const { data: r } = await de.post(
        "/api/v1/google/drive-items",
        { action: "resolve", connection_id: o, value: e }
      ), n = r.item;
      if (!r.success || !n || !n.id || !n.name || n.kind !== "folder" && n.kind !== "file")
        throw new Error(r.error || "Could not find that Drive item");
      return n;
    }
    H([y, x], async ([o, e], r, n) => {
      if (!e || T.value) return;
      let u = !0;
      n(() => {
        u = !1, j.value = !1;
      }), j.value = !0;
      try {
        const g = await ne(o, e.id);
        u && g.id === e.id && (R.value = { ...g, connection: o, path: "" });
      } catch {
      }
      u && (j.value = !1);
    }, { immediate: !0 });
    async function ae() {
      const o = _.value.trim();
      if (C.value || !o) return;
      const e = ++E;
      C.value = !0, M.value = "", p.value = void 0;
      try {
        const r = await ne(y.value, o);
        e === E && (p.value = r);
      } catch (r) {
        e === E && (M.value = oe(r, "Could not find that Drive item"));
      } finally {
        e === E && (C.value = !1);
      }
    }
    function ie(o, e = "") {
      R.value = { ...o, connection: y.value, path: e }, ve("config-changed", { drive_selection: { kind: o.kind, id: o.id } }), W();
    }
    function ge() {
      L.value && ie({ ...L.value, kind: "folder" }, c.value.slice(0, -1).map((o) => o.label).join(" / "));
    }
    const he = F(() => A.value?.action === "list_shared_drives" ? "No shared drives are available to this connection." : "This folder has no sub-folders. You can still use it.");
    return (o, e) => (a(), i("div", $e, [
      U.value ? (a(), i("div", {
        key: 1,
        class: "dp-panel",
        role: "group",
        "aria-label": "Choose a Drive folder",
        onKeydown: I(se(W, ["stop"]), ["esc"])
      }, [
        t("div", Ke, [
          t("div", Ne, [
            t("button", {
              type: "button",
              class: "dp-seg-btn",
              "aria-pressed": m.value === "browse" && Q.value === "list_folders",
              onClick: e[0] || (e[0] = (r) => z([Y]))
            }, [
              h(d(v), {
                icon: f.drive,
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e[8] || (e[8] = P("My Drive ", -1))
            ], 8, Pe),
            t("button", {
              type: "button",
              class: "dp-seg-btn",
              "aria-pressed": m.value === "browse" && Q.value === "list_shared_drives",
              onClick: e[1] || (e[1] = (r) => z([ue]))
            }, [
              h(d(v), {
                icon: f.shared,
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e[9] || (e[9] = P("Shared drives ", -1))
            ], 8, Re),
            t("button", {
              type: "button",
              class: "dp-seg-btn",
              "aria-pressed": m.value === "link",
              onClick: fe
            }, [
              h(d(v), {
                icon: f.link,
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e[10] || (e[10] = P("Paste a link ", -1))
            ], 8, Te)
          ]),
          t("button", {
            type: "button",
            class: "dp-text-btn",
            onClick: W
          }, "Cancel")
        ]),
        m.value === "browse" ? (a(), i($, { key: 0 }, [
          t("nav", Ue, [
            (a(!0), i($, null, le(c.value, (r, n) => (a(), i($, { key: n }, [
              n ? (a(), ze(d(v), {
                key: 0,
                icon: f.chevron,
                "aria-hidden": "true",
                class: "dp-crumb-sep"
              }, null, 8, ["icon"])) : S("", !0),
              n < c.value.length - 1 ? (a(), i("button", {
                key: 1,
                type: "button",
                class: "dp-crumb",
                onClick: (u) => z(c.value.slice(0, n + 1))
              }, l(r.label), 9, Ge)) : (a(), i("span", qe, l(r.label), 1))
            ], 64))), 128))
          ]),
          t("div", {
            ref_key: "list",
            ref: q,
            class: "dp-body",
            tabindex: "-1",
            "aria-busy": b.value,
            "aria-label": "Folders",
            onKeydown: [
              I(N, ["down"]),
              I(N, ["up"]),
              I(N, ["home"]),
              I(N, ["end"])
            ]
          }, [
            k.value && !w.value.length ? (a(), i("div", We, [
              t("span", He, l(k.value), 1),
              t("button", {
                type: "button",
                class: "dp-text-btn",
                onClick: e[2] || (e[2] = (r) => K(G.value))
              }, "Retry")
            ])) : b.value && !w.value.length ? (a(), i("div", Ye, [
              h(d(v), {
                icon: "tabler:loader-2",
                class: "dp-spin",
                "aria-hidden": "true"
              }),
              e[11] || (e[11] = P("Loading folders…", -1))
            ])) : w.value.length ? (a(), i("ul", Qe, [
              (a(!0), i($, null, le(w.value, (r) => (a(), i("li", {
                key: r.id
              }, [
                t("button", {
                  type: "button",
                  class: "dp-row",
                  onClick: (n) => ke(r)
                }, [
                  h(d(v), {
                    icon: f[A.value?.action === "list_shared_drives" ? "shared" : "folder"],
                    "aria-hidden": "true",
                    class: "dp-row-ico"
                  }, null, 8, ["icon"]),
                  t("span", Ze, l(r.name), 1),
                  h(d(v), {
                    icon: f.chevron,
                    "aria-hidden": "true",
                    class: "dp-row-go"
                  }, null, 8, ["icon"])
                ], 8, Xe)
              ]))), 128)),
              k.value ? (a(), i("li", eo, [
                t("span", oo, l(k.value), 1),
                t("button", {
                  type: "button",
                  class: "dp-text-btn",
                  onClick: e[3] || (e[3] = (r) => K(G.value))
                }, "Retry")
              ])) : S("", !0)
            ])) : (a(), i("p", Je, l(he.value), 1))
          ], 40, Oe),
          t("div", ro, [
            B.value && !k.value ? (a(), i("button", {
              key: 0,
              type: "button",
              class: "dp-btn",
              disabled: b.value,
              onClick: e[4] || (e[4] = (r) => K(!0))
            }, "Load more", 8, to)) : S("", !0),
            t("button", {
              type: "button",
              class: "dp-btn dp-primary",
              disabled: b.value || !L.value,
              onClick: ge
            }, "Use this folder", 8, no)
          ])
        ], 64)) : (a(), i($, { key: 1 }, [
          t("div", ao, [
            t("label", {
              for: d(V),
              class: "dp-label"
            }, "Drive link or ID", 8, io),
            t("div", so, [
              Fe(t("input", {
                id: d(V),
                ref_key: "linkInput",
                ref: X,
                "onUpdate:modelValue": e[5] || (e[5] = (r) => _.value = r),
                class: "dp-input",
                type: "text",
                spellcheck: "false",
                placeholder: "https://drive.google.com/drive/folders/…",
                "aria-describedby": d(V) + "-hint",
                onKeydown: I(se(ae, ["prevent"]), ["enter"])
              }, null, 40, lo), [
                [Ie, _.value]
              ]),
              t("button", {
                type: "button",
                class: "dp-btn",
                disabled: C.value || !_.value.trim(),
                onClick: ae
              }, l(C.value ? "Finding…" : "Find"), 9, po)
            ]),
            t("p", {
              id: d(V) + "-hint",
              class: "dp-hint"
            }, "A link to a folder syncs its files; a link to a file syncs that file.", 8, co),
            M.value ? (a(), i("p", uo, [
              t("span", vo, l(M.value), 1)
            ])) : S("", !0),
            p.value ? (a(), i("div", xo, [
              h(d(v), {
                icon: f[p.value.kind],
                "aria-hidden": "true",
                class: "dp-value-ico"
              }, null, 8, ["icon"]),
              t("span", bo, [
                t("span", ko, l(p.value.name), 1),
                t("span", fo, l(ee(p.value.kind)), 1)
              ])
            ])) : S("", !0)
          ]),
          t("div", go, [
            t("button", {
              type: "button",
              class: "dp-btn dp-primary",
              disabled: !p.value,
              onClick: e[6] || (e[6] = (r) => p.value && ie(p.value))
            }, "Use this " + l(p.value?.kind ?? "item"), 9, ho)
          ])
        ], 64))
      ], 40, Be)) : (a(), i("div", {
        key: 0,
        class: Ee(["dp-value", x.value && "dp-value-on"]),
        "aria-live": "polite"
      }, [
        h(d(v), {
          icon: f[x.value?.kind ?? "folder"],
          "aria-hidden": "true",
          class: "dp-value-ico"
        }, null, 8, ["icon"]),
        x.value ? (a(), i("span", Se, [
          t("span", Ve, l(T.value?.name || (j.value ? "Loading name…" : x.value.id)), 1),
          t("span", je, l(T.value?.path || ee(x.value.kind)), 1)
        ])) : (a(), i("span", Ae, [...e[7] || (e[7] = [
          t("span", { class: "dp-value-name dp-muted" }, "No folder selected", -1),
          t("span", { class: "dp-value-sub" }, "Browse your Drive or paste a link.", -1)
        ])])),
        t("button", {
          ref_key: "changeButton",
          ref: Z,
          type: "button",
          class: "dp-btn",
          onClick: be
        }, l(x.value ? "Change" : "Choose folder"), 513)
      ], 2))
    ]));
  }
}), wo = ':host,:root{--kx-surface-1: color-mix(in srgb, var(--p-content-background) 96%, var(--p-text-color) 4%);--kx-surface-2: color-mix(in srgb, var(--p-content-background) 92%, var(--p-text-color) 8%);--kx-surface-3: color-mix(in srgb, var(--p-content-background) 86%, var(--p-text-color) 14%);--kx-surface-4: color-mix(in srgb, var(--p-content-background) 78%, var(--p-text-color) 22%);--kx-border-strong: color-mix(in srgb, var(--p-content-border-color) 60%, var(--p-text-color) 40%);--kx-border-stronger: color-mix(in srgb, var(--p-content-border-color) 30%, var(--p-text-color) 70%);--kx-text-faint: color-mix(in srgb, var(--p-text-muted-color) 70%, var(--p-content-background) 30%);--kx-text-fainter: color-mix(in srgb, var(--p-text-muted-color) 45%, var(--p-content-background) 55%);--kx-wash-primary: color-mix(in srgb, var(--p-primary-color) 12%, var(--p-content-background) 88%);--kx-wash-success: color-mix(in srgb, var(--p-success-500) 12%, var(--p-content-background) 88%);--kx-wash-info: color-mix(in srgb, var(--p-info-500) 12%, var(--p-content-background) 88%);--kx-wash-warn: color-mix(in srgb, var(--p-warn-500) 12%, var(--p-content-background) 88%);--kx-wash-danger: color-mix(in srgb, var(--p-danger-500) 12%, var(--p-content-background) 88%);--kx-wash-help: color-mix(in srgb, var(--p-help-500) 12%, var(--p-content-background) 88%);--kx-ink-end: black;--kx-ink-darkest: 0;--kx-ink-lightest: .43;--kx-ink-danger: color-mix(in srgb, var(--p-danger-500) 40%, var(--kx-ink-end));--kx-ink-warn: color-mix(in srgb, var(--p-warn-500) 40%, var(--kx-ink-end));--kx-ink-success: color-mix(in srgb, var(--p-success-500) 40%, var(--kx-ink-end));--kx-ink-info: color-mix(in srgb, var(--p-info-500) 40%, var(--kx-ink-end));--kx-ink-help: color-mix(in srgb, var(--p-help-500) 40%, var(--kx-ink-end));--kx-font-heading: "Outfit", system-ui, sans-serif;--kx-font-body: "Inter", system-ui, sans-serif;--kx-radius-4: 4px;--kx-radius-6: 6px;--kx-radius-8: 8px;--kx-radius-10: 10px;--kx-radius-14: 14px;--kx-radius-16: 16px;--kx-radius-tag: var(--p-content-border-radius, 6px);--kx-control-height: 34px;--kx-control-height-sm: 30px;--kx-rail-width: 264px;--kx-reading-measure: 880px;--kx-row-height: 32px;--kx-shadow-sm: 0 1px 2px rgba(0, 0, 0, .08);--kx-shadow-md: 0 4px 24px rgba(0, 0, 0, .12);--kx-shadow-lg: 0 16px 60px rgba(0, 0, 0, .18);--kx-overlay-hover: color-mix(in srgb, var(--p-text-color) 7%, transparent);--kx-overlay-subtle: color-mix(in srgb, var(--p-text-color) 4%, transparent)}@supports (color: oklch(from red clamp(0,l,1) c h)){:host,:root{--kx-ink-danger: oklch(from var(--p-danger-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-warn: oklch(from var(--p-warn-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-success: oklch(from var(--p-success-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-info: oklch(from var(--p-info-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h);--kx-ink-help: oklch(from var(--p-help-500) clamp(var(--kx-ink-darkest), l, var(--kx-ink-lightest)) c h)}}@media(prefers-color-scheme:dark){:host(:not(.w-theme-light)),:root:not(.w-theme-light){--kx-shadow-sm: 0 1px 2px rgba(0, 0, 0, .35);--kx-shadow-md: 0 4px 24px rgba(0, 0, 0, .45);--kx-shadow-lg: 0 16px 60px rgba(0, 0, 0, .6);--kx-ink-end: white;--kx-ink-darkest: .76;--kx-ink-lightest: 1}}:host(.w-theme-dark),:root.w-theme-dark{--kx-shadow-sm: 0 1px 2px rgba(0, 0, 0, .35);--kx-shadow-md: 0 4px 24px rgba(0, 0, 0, .45);--kx-shadow-lg: 0 16px 60px rgba(0, 0, 0, .6);--kx-ink-end: white;--kx-ink-darkest: .76;--kx-ink-lightest: 1}:host{display:block}*,*:before,*:after{box-sizing:border-box}.dp{font:inherit;font-size:13px;line-height:1.4;color:var(--p-text-color)}.dp p{margin:0}.dp svg{width:16px;height:16px;flex-shrink:0}.dp-value{display:flex;align-items:center;gap:10px;min-height:52px;padding:7px 7px 7px 12px;border:1px solid var(--p-content-border-color);border-radius:8px;background:var(--p-content-background)}.dp-value-on .dp-value-ico{color:var(--p-primary-color)}.dp-value-off{color:var(--p-text-muted-color)}.dp-value .dp-value-ico{width:20px;height:20px;color:var(--p-text-muted-color)}.dp-value-main{display:flex;flex-direction:column;gap:1px;flex:1;min-width:0}.dp-value-name,.dp-value-sub{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.dp-value-name{font-weight:600}.dp-value-sub{font-size:11.5px;color:var(--p-text-muted-color)}.dp-muted{color:var(--p-text-muted-color);font-weight:500}.dp-btn,.dp-text-btn,.dp-seg-btn,.dp-crumb,.dp-row{font:inherit;color:inherit;cursor:pointer}.dp-btn{display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;height:32px;padding:0 12px;border:1px solid var(--p-content-border-color);border-radius:8px;background:var(--p-content-background);font-size:12.5px;font-weight:600;white-space:nowrap;transition:background .1s,border-color .1s}.dp-btn:hover:not(:disabled){background:var(--p-content-hover-background)}.dp-primary{border-color:var(--p-primary-color);background:var(--p-primary-color);color:var(--p-primary-contrast-color)}.dp-primary:hover:not(:disabled){border-color:var(--p-primary-hover-color);background:var(--p-primary-hover-color)}.dp-btn:disabled{opacity:.5;cursor:not-allowed}.dp-text-btn{flex-shrink:0;padding:4px 8px;border:none;border-radius:8px;background:transparent;font-size:12.5px;font-weight:600;color:var(--p-text-muted-color)}.dp-text-btn:hover{background:var(--p-content-hover-background);color:var(--p-text-color)}.dp-btn:focus-visible,.dp-text-btn:focus-visible,.dp-seg-btn:focus-visible,.dp-crumb:focus-visible{outline:var(--p-focus-ring-width) var(--p-focus-ring-style) var(--p-focus-ring-color);outline-offset:var(--p-focus-ring-offset)}.dp-panel{display:flex;flex-direction:column;border:1px solid var(--p-content-border-color);border-radius:10px;background:var(--p-content-background);overflow:hidden}.dp-head{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:8px}.dp-seg{display:inline-flex;flex-wrap:wrap;gap:2px;padding:2px;border-radius:9px;background:color-mix(in srgb,var(--p-text-color) 6%,transparent);min-width:0}.dp-seg-btn{display:inline-flex;align-items:center;gap:6px;height:28px;padding:0 10px;border:none;border-radius:7px;background:transparent;font-size:12.5px;font-weight:500;color:var(--p-text-muted-color);white-space:nowrap}.dp-seg-btn svg{width:14px;height:14px}.dp-seg-btn:hover{color:var(--p-text-color)}.dp-seg-btn[aria-pressed=true]{background:var(--p-content-background);color:var(--p-text-color);font-weight:600;box-shadow:0 1px 2px color-mix(in srgb,var(--p-text-color) 14%,transparent)}.dp-seg-btn[aria-pressed=true] svg{color:var(--p-primary-color)}.dp-crumbs{display:flex;align-items:center;flex-wrap:wrap;gap:2px;min-height:33px;padding:0 8px 6px;border-bottom:1px solid var(--p-content-border-color);font-size:12px}.dp-crumb{max-width:180px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;padding:2px 6px;border:none;border-radius:8px;background:transparent;color:var(--p-primary-color)}.dp-crumb:hover{background:color-mix(in srgb,var(--p-primary-color) 10%,transparent)}.dp-crumb-here{color:var(--p-text-color);font-weight:600;cursor:default}.dp-crumbs .dp-crumb-sep{width:12px;height:12px;color:var(--p-text-muted-color)}.dp-body{height:184px;overflow-y:auto;padding:6px;outline:none}.dp-list{display:flex;flex-direction:column;gap:1px;margin:0;padding:0;list-style:none}.dp-row{display:flex;align-items:center;gap:10px;width:100%;padding:8px;border:none;border-radius:8px;background:transparent;text-align:left;transition:background .1s}.dp-row:hover{background:var(--p-select-option-focus-background)}.dp-row:focus-visible{background:var(--p-select-option-focus-background)}.dp-row .dp-row-ico{width:17px;height:17px;color:var(--p-text-muted-color)}.dp-row-name{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.dp-row .dp-row-go{color:var(--p-text-muted-color);opacity:.6}.dp-row:hover .dp-row-go,.dp-row:focus-visible .dp-row-go{opacity:1}.dp-state{display:flex;align-items:center;justify-content:center;gap:8px;height:100%;padding:18px;text-align:center;font-size:12.5px;color:var(--p-text-muted-color)}.dp-spin{animation:dp-spin .9s linear infinite}@keyframes dp-spin{to{transform:rotate(360deg)}}.dp-alert{display:flex;align-items:center;gap:8px;margin:4px 0;padding:8px 10px;border-radius:10px;border:1px solid color-mix(in srgb,var(--p-danger-500) 32%,transparent);background:color-mix(in srgb,var(--p-danger-500) 7%,transparent);color:var(--kx-ink-danger);font-size:12px}.dp-alert-text{flex:1;min-width:0;overflow-wrap:anywhere}.dp-alert .dp-text-btn{color:inherit;text-decoration:underline}.dp-link{display:flex;flex-direction:column;gap:6px;padding:10px}.dp-label{font-size:12px;font-weight:600;color:var(--p-text-muted-color)}.dp-link-row{display:flex;gap:8px}.dp-input{flex:1;min-width:0;height:32px;padding:0 10px;border:1px solid var(--p-content-border-color);border-radius:8px;background:var(--p-content-background);color:var(--p-text-color);font:inherit;font-size:13px}.dp-input::placeholder{color:var(--p-text-muted-color)}.dp-input:focus-visible{border-color:var(--p-focus-ring-color);outline:none;box-shadow:0 0 0 3px color-mix(in srgb,var(--p-primary-color) 18%,transparent)}.dp-hint{font-size:11.5px;color:var(--p-text-muted-color)}.dp-link .dp-value{margin-top:4px}.dp-foot{display:flex;align-items:center;justify-content:flex-end;gap:8px;padding:8px;border-top:1px solid var(--p-content-border-color)}@media(prefers-reduced-motion:reduce){.dp-spin{animation:none}.dp-row,.dp-btn{transition:none}}';
class pe extends ye {
  static get wippyConfig() {
    return {
      propsSchema: { type: "object", properties: { config: { type: "object", default: {} } } },
      hostCssKeys: ["themeConfigUrl"],
      inlineCss: wo
    };
  }
  static get vueConfig() {
    return { rootComponent: mo };
  }
}
async function Eo() {
  return pe;
}
Me(import.meta.url, pe);
export {
  Eo as webComponent
};
//# sourceMappingURL=drive_folder_picker.js.map
