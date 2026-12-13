import { u as ye, a as ke, W as we } from "./index-R95R_fpu.js";
import { defineComponent as _e, useId as Ce, computed as F, ref as l, watch as O, onBeforeUnmount as De, openBlock as i, createElementBlock as a, normalizeClass as Ee, createVNode as m, unref as d, createElementVNode as n, toDisplayString as s, withKeys as L, withModifiers as le, createTextVNode as P, Fragment as I, renderList as se, createBlock as ze, createCommentVNode as S, withDirectives as Fe, vModelText as Le, nextTick as Me } from "vue";
import { api as de, define as $e } from "@wippy-fe/proxy";
import { Icon as v } from "@iconify/vue";
const Ie = { class: "dp" }, Se = {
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
}, We = ["aria-busy"], He = {
  key: 0,
  class: "dp-alert",
  role: "alert"
}, Oe = { class: "dp-alert-text" }, Ye = {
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
}, oo = { class: "dp-alert-text" }, to = { class: "dp-foot" }, no = ["disabled"], ro = ["disabled"], io = { class: "dp-body dp-link" }, ao = ["for"], lo = { class: "dp-link-row" }, so = ["id", "aria-describedby", "onKeydown"], po = ["disabled"], co = ["id"], uo = {
  key: 0,
  class: "dp-alert",
  role: "alert"
}, vo = { class: "dp-alert-text" }, fo = {
  key: 1,
  class: "dp-value dp-value-on",
  "aria-live": "polite"
}, bo = { class: "dp-value-main" }, go = { class: "dp-value-name" }, ho = { class: "dp-value-sub" }, xo = { class: "dp-foot" }, mo = ["disabled"], yo = /* @__PURE__ */ _e({
  __name: "DriveFolderPicker",
  setup(ce) {
    const Y = { action: "list_folders", label: "My Drive" }, ue = { action: "list_shared_drives", label: "Shared drives" }, J = ye(), ve = ke(), V = Ce(), w = F(() => J.value.config?.connection_id || void 0), f = F(() => {
      const { drive_selection: o, folder_id: e, file_id: t } = J.value.config ?? {};
      if (o !== void 0)
        return (o?.kind === "folder" || o?.kind === "file") && o.id ? o : void 0;
      const r = typeof e == "string" ? /^(folder|file):(.+)$/.exec(e) : null;
      if (r) return { id: r[2], kind: r[1] };
      if (typeof e == "string" && e) return { id: e, kind: "folder" };
      if (typeof t == "string" && t) return { id: t, kind: "file" };
    }), R = l(), j = l(!1), T = F(() => {
      const o = R.value, e = f.value;
      return o && e && o.connection === w.value && o.id === e.id && o.kind === e.kind ? o : void 0;
    }), U = l(!1), y = l("browse"), c = l([]), A = F(() => c.value.at(-1)), Q = F(() => c.value[0]?.action), M = l(), k = l([]), B = l(), b = l(!1), g = l(""), G = l(!1), _ = l(""), C = l(!1), p = l(), $ = l(""), q = l(), X = l(), Z = l();
    let D = 0, E = 0;
    const h = {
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
      const r = o?.response?.data?.error;
      return typeof r == "string" ? r : o instanceof Error ? o.message : e;
    }
    function te() {
      D += 1, M.value = void 0, k.value = [], B.value = void 0, b.value = !1, g.value = "";
    }
    function fe() {
      E += 1, p.value = void 0, C.value = !1, $.value = "";
    }
    function ne() {
      U.value = !1, y.value = "browse", c.value = [], te(), _.value = "";
    }
    O(w, ne, { flush: "sync" }), O(_, fe, { flush: "sync" }), De(() => {
      D += 1, E += 1;
    });
    function W(o) {
      Me(() => o()?.focus());
    }
    async function K(o = !1) {
      const e = A.value;
      if (!e || b.value) return;
      const t = ++D;
      b.value = !0, g.value = "";
      try {
        const { data: r } = await de.post("/api/v1/google/drive-items", {
          connection_id: w.value,
          action: e.action,
          drive_id: e.drive_id,
          parent_id: e.parent_id,
          cursor: o ? B.value : void 0
        });
        if (t !== D) return;
        if (!r.success) throw new Error(r.error || "Could not load Drive folders");
        M.value = r.parent;
        const u = new Map((o ? k.value : []).map((x) => [x.id, x]));
        for (const x of Array.isArray(r.items) ? r.items : []) u.set(x.id, x);
        k.value = [...u.values()], B.value = r.next_cursor;
      } catch (r) {
        t === D && (G.value = o, g.value = oe(r, "Could not load Drive folders"));
      } finally {
        t === D && (b.value = !1);
      }
    }
    function z(o) {
      y.value = "browse", te(), c.value = o, K(), W(() => q.value);
    }
    function be() {
      U.value = !0, z([Y]);
    }
    function H() {
      ne(), W(() => Z.value);
    }
    function ge(o) {
      const e = A.value;
      e?.action === "list_shared_drives" ? z([...c.value, { action: "list_folders", label: o.name, drive_id: o.id }]) : z([...c.value, { action: "list_folders", label: o.name, drive_id: e?.drive_id, parent_id: o.id }]);
    }
    function he() {
      y.value = "link", W(() => X.value);
    }
    function N(o) {
      const e = [...q.value?.querySelectorAll(".dp-row") ?? []];
      if (!e.length) return;
      const t = e.indexOf(o.target), r = o.key === "ArrowDown" ? 1 : -1, u = o.key === "Home" ? 0 : o.key === "End" ? e.length - 1 : Math.min(Math.max(t + r, 0), e.length - 1);
      o.preventDefault(), e[u].focus();
    }
    async function re(o, e) {
      const { data: t } = await de.post(
        "/api/v1/google/drive-items",
        { action: "resolve", connection_id: o, value: e }
      ), r = t.item;
      if (!t.success || !r || !r.id || !r.name || r.kind !== "folder" && r.kind !== "file")
        throw new Error(t.error || "Could not find that Drive item");
      return r;
    }
    O([w, f], async ([o, e], t, r) => {
      if (!e || T.value) return;
      let u = !0;
      r(() => {
        u = !1, j.value = !1;
      }), j.value = !0;
      try {
        const x = await re(o, e.id);
        u && x.id === e.id && (R.value = { ...x, connection: o, path: "" });
      } catch {
      }
      u && (j.value = !1);
    }, { immediate: !0 });
    async function ie() {
      const o = _.value.trim();
      if (C.value || !o) return;
      const e = ++E;
      C.value = !0, $.value = "", p.value = void 0;
      try {
        const t = await re(w.value, o);
        e === E && (p.value = t);
      } catch (t) {
        e === E && ($.value = oe(t, "Could not find that Drive item"));
      } finally {
        e === E && (C.value = !1);
      }
    }
    function ae(o, e = "") {
      R.value = { ...o, connection: w.value, path: e }, ve("config-changed", { drive_selection: { kind: o.kind, id: o.id } }), H();
    }
    function xe() {
      M.value && ae({ ...M.value, kind: "folder" }, c.value.slice(0, -1).map((o) => o.label).join(" / "));
    }
    const me = F(() => A.value?.action === "list_shared_drives" ? "No shared drives are available to this connection." : "This folder has no sub-folders. You can still use it.");
    return (o, e) => (i(), a("div", Ie, [
      U.value ? (i(), a("div", {
        key: 1,
        class: "dp-panel",
        role: "group",
        "aria-label": "Choose a Drive folder",
        onKeydown: L(le(H, ["stop"]), ["esc"])
      }, [
        n("div", Ke, [
          n("div", Ne, [
            n("button", {
              type: "button",
              class: "dp-seg-btn",
              "aria-pressed": y.value === "browse" && Q.value === "list_folders",
              onClick: e[0] || (e[0] = (t) => z([Y]))
            }, [
              m(d(v), {
                icon: h.drive,
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e[8] || (e[8] = P("My Drive ", -1))
            ], 8, Pe),
            n("button", {
              type: "button",
              class: "dp-seg-btn",
              "aria-pressed": y.value === "browse" && Q.value === "list_shared_drives",
              onClick: e[1] || (e[1] = (t) => z([ue]))
            }, [
              m(d(v), {
                icon: h.shared,
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e[9] || (e[9] = P("Shared drives ", -1))
            ], 8, Re),
            n("button", {
              type: "button",
              class: "dp-seg-btn",
              "aria-pressed": y.value === "link",
              onClick: he
            }, [
              m(d(v), {
                icon: h.link,
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e[10] || (e[10] = P("Paste a link ", -1))
            ], 8, Te)
          ]),
          n("button", {
            type: "button",
            class: "dp-text-btn",
            onClick: H
          }, "Cancel")
        ]),
        y.value === "browse" ? (i(), a(I, { key: 0 }, [
          n("nav", Ue, [
            (i(!0), a(I, null, se(c.value, (t, r) => (i(), a(I, { key: r }, [
              r ? (i(), ze(d(v), {
                key: 0,
                icon: h.chevron,
                "aria-hidden": "true",
                class: "dp-crumb-sep"
              }, null, 8, ["icon"])) : S("", !0),
              r < c.value.length - 1 ? (i(), a("button", {
                key: 1,
                type: "button",
                class: "dp-crumb",
                onClick: (u) => z(c.value.slice(0, r + 1))
              }, s(t.label), 9, Ge)) : (i(), a("span", qe, s(t.label), 1))
            ], 64))), 128))
          ]),
          n("div", {
            ref_key: "list",
            ref: q,
            class: "dp-body",
            tabindex: "-1",
            "aria-busy": b.value,
            "aria-label": "Folders",
            onKeydown: [
              L(N, ["down"]),
              L(N, ["up"]),
              L(N, ["home"]),
              L(N, ["end"])
            ]
          }, [
            g.value && !k.value.length ? (i(), a("div", He, [
              n("span", Oe, s(g.value), 1),
              n("button", {
                type: "button",
                class: "dp-text-btn",
                onClick: e[2] || (e[2] = (t) => K(G.value))
              }, "Retry")
            ])) : b.value && !k.value.length ? (i(), a("div", Ye, [
              m(d(v), {
                icon: "tabler:loader-2",
                class: "dp-spin",
                "aria-hidden": "true"
              }),
              e[11] || (e[11] = P("Loading folders…", -1))
            ])) : k.value.length ? (i(), a("ul", Qe, [
              (i(!0), a(I, null, se(k.value, (t) => (i(), a("li", {
                key: t.id
              }, [
                n("button", {
                  type: "button",
                  class: "dp-row",
                  onClick: (r) => ge(t)
                }, [
                  m(d(v), {
                    icon: h[A.value?.action === "list_shared_drives" ? "shared" : "folder"],
                    "aria-hidden": "true",
                    class: "dp-row-ico"
                  }, null, 8, ["icon"]),
                  n("span", Ze, s(t.name), 1),
                  m(d(v), {
                    icon: h.chevron,
                    "aria-hidden": "true",
                    class: "dp-row-go"
                  }, null, 8, ["icon"])
                ], 8, Xe)
              ]))), 128)),
              g.value ? (i(), a("li", eo, [
                n("span", oo, s(g.value), 1),
                n("button", {
                  type: "button",
                  class: "dp-text-btn",
                  onClick: e[3] || (e[3] = (t) => K(G.value))
                }, "Retry")
              ])) : S("", !0)
            ])) : (i(), a("p", Je, s(me.value), 1))
          ], 40, We),
          n("div", to, [
            B.value && !g.value ? (i(), a("button", {
              key: 0,
              type: "button",
              class: "dp-btn",
              disabled: b.value,
              onClick: e[4] || (e[4] = (t) => K(!0))
            }, "Load more", 8, no)) : S("", !0),
            n("button", {
              type: "button",
              class: "dp-btn dp-primary",
              disabled: b.value || !M.value,
              onClick: xe
            }, "Use this folder", 8, ro)
          ])
        ], 64)) : (i(), a(I, { key: 1 }, [
          n("div", io, [
            n("label", {
              for: d(V),
              class: "dp-label"
            }, "Drive link or ID", 8, ao),
            n("div", lo, [
              Fe(n("input", {
                id: d(V),
                ref_key: "linkInput",
                ref: X,
                "onUpdate:modelValue": e[5] || (e[5] = (t) => _.value = t),
                class: "dp-input",
                type: "text",
                spellcheck: "false",
                placeholder: "https://drive.google.com/drive/folders/…",
                "aria-describedby": d(V) + "-hint",
                onKeydown: L(le(ie, ["prevent"]), ["enter"])
              }, null, 40, so), [
                [Le, _.value]
              ]),
              n("button", {
                type: "button",
                class: "dp-btn",
                disabled: C.value || !_.value.trim(),
                onClick: ie
              }, s(C.value ? "Finding…" : "Find"), 9, po)
            ]),
            n("p", {
              id: d(V) + "-hint",
              class: "dp-hint"
            }, "A link to a folder syncs its files; a link to a file syncs that file.", 8, co),
            $.value ? (i(), a("p", uo, [
              n("span", vo, s($.value), 1)
            ])) : S("", !0),
            p.value ? (i(), a("div", fo, [
              m(d(v), {
                icon: h[p.value.kind],
                "aria-hidden": "true",
                class: "dp-value-ico"
              }, null, 8, ["icon"]),
              n("span", bo, [
                n("span", go, s(p.value.name), 1),
                n("span", ho, s(ee(p.value.kind)), 1)
              ])
            ])) : S("", !0)
          ]),
          n("div", xo, [
            n("button", {
              type: "button",
              class: "dp-btn dp-primary",
              disabled: !p.value,
              onClick: e[6] || (e[6] = (t) => p.value && ae(p.value))
            }, "Use this " + s(p.value?.kind ?? "item"), 9, mo)
          ])
        ], 64))
      ], 40, Be)) : (i(), a("div", {
        key: 0,
        class: Ee(["dp-value", f.value && "dp-value-on"]),
        "aria-live": "polite"
      }, [
        m(d(v), {
          icon: h[f.value?.kind ?? "folder"],
          "aria-hidden": "true",
          class: "dp-value-ico"
        }, null, 8, ["icon"]),
        f.value ? (i(), a("span", Se, [
          n("span", Ve, s(T.value?.name || (j.value ? "Loading name…" : f.value.id)), 1),
          n("span", je, s(T.value?.path || ee(f.value.kind)), 1)
        ])) : (i(), a("span", Ae, [...e[7] || (e[7] = [
          n("span", { class: "dp-value-name dp-muted" }, "No folder selected", -1),
          n("span", { class: "dp-value-sub" }, "Browse your Drive or paste a link.", -1)
        ])])),
        n("button", {
          ref_key: "changeButton",
          ref: Z,
          type: "button",
          class: "dp-btn",
          onClick: be
        }, s(f.value ? "Change" : "Choose folder"), 513)
      ], 2))
    ]));
  }
}), ko = ":host{display:block}*,*:before,*:after{box-sizing:border-box}.dp{font:inherit;font-size:13px;line-height:1.4;color:var(--p-text-color)}.dp p{margin:0}.dp svg{width:16px;height:16px;flex-shrink:0}.dp-value{display:flex;align-items:center;gap:10px;min-height:52px;padding:7px 7px 7px 12px;border:1px solid var(--p-content-border-color);border-radius:8px;background:var(--p-content-background)}.dp-value-on .dp-value-ico{color:var(--p-primary-color)}.dp-value-off{color:var(--p-text-muted-color)}.dp-value .dp-value-ico{width:20px;height:20px;color:var(--p-text-muted-color)}.dp-value-main{display:flex;flex-direction:column;gap:1px;flex:1;min-width:0}.dp-value-name,.dp-value-sub{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.dp-value-name{font-weight:600}.dp-value-sub{font-size:11.5px;color:var(--p-text-muted-color)}.dp-muted{color:var(--p-text-muted-color);font-weight:500}.dp-btn,.dp-text-btn,.dp-seg-btn,.dp-crumb,.dp-row{font:inherit;color:inherit;cursor:pointer}.dp-btn{display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;height:32px;padding:0 12px;border:1px solid var(--p-content-border-color);border-radius:8px;background:var(--p-content-background);font-size:12.5px;font-weight:600;white-space:nowrap;transition:background .1s,border-color .1s}.dp-btn:hover:not(:disabled){background:var(--p-content-hover-background)}.dp-primary{border-color:var(--p-primary-color);background:var(--p-primary-color);color:var(--p-primary-contrast-color)}.dp-primary:hover:not(:disabled){border-color:var(--p-primary-hover-color);background:var(--p-primary-hover-color)}.dp-btn:disabled{opacity:.5;cursor:not-allowed}.dp-text-btn{flex-shrink:0;padding:4px 8px;border:none;border-radius:8px;background:transparent;font-size:12.5px;font-weight:600;color:var(--p-text-muted-color)}.dp-text-btn:hover{background:var(--p-content-hover-background);color:var(--p-text-color)}.dp-btn:focus-visible,.dp-text-btn:focus-visible,.dp-seg-btn:focus-visible,.dp-crumb:focus-visible{outline:var(--p-focus-ring-width) var(--p-focus-ring-style) var(--p-focus-ring-color);outline-offset:var(--p-focus-ring-offset)}.dp-panel{display:flex;flex-direction:column;border:1px solid var(--p-content-border-color);border-radius:10px;background:var(--p-content-background);overflow:hidden}.dp-head{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:8px}.dp-seg{display:inline-flex;flex-wrap:wrap;gap:2px;padding:2px;border-radius:9px;background:color-mix(in srgb,var(--p-text-color) 6%,transparent);min-width:0}.dp-seg-btn{display:inline-flex;align-items:center;gap:6px;height:28px;padding:0 10px;border:none;border-radius:7px;background:transparent;font-size:12.5px;font-weight:500;color:var(--p-text-muted-color);white-space:nowrap}.dp-seg-btn svg{width:14px;height:14px}.dp-seg-btn:hover{color:var(--p-text-color)}.dp-seg-btn[aria-pressed=true]{background:var(--p-content-background);color:var(--p-text-color);font-weight:600;box-shadow:0 1px 2px color-mix(in srgb,var(--p-text-color) 14%,transparent)}.dp-seg-btn[aria-pressed=true] svg{color:var(--p-primary-color)}.dp-crumbs{display:flex;align-items:center;flex-wrap:wrap;gap:2px;min-height:33px;padding:0 8px 6px;border-bottom:1px solid var(--p-content-border-color);font-size:12px}.dp-crumb{max-width:180px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;padding:2px 6px;border:none;border-radius:8px;background:transparent;color:var(--p-primary-color)}.dp-crumb:hover{background:color-mix(in srgb,var(--p-primary-color) 10%,transparent)}.dp-crumb-here{color:var(--p-text-color);font-weight:600;cursor:default}.dp-crumbs .dp-crumb-sep{width:12px;height:12px;color:var(--p-text-muted-color)}.dp-body{height:184px;overflow-y:auto;padding:6px;outline:none}.dp-list{display:flex;flex-direction:column;gap:1px;margin:0;padding:0;list-style:none}.dp-row{display:flex;align-items:center;gap:10px;width:100%;padding:8px;border:none;border-radius:8px;background:transparent;text-align:left;transition:background .1s}.dp-row:hover{background:var(--p-select-option-focus-background)}.dp-row:focus-visible{background:var(--p-select-option-focus-background)}.dp-row .dp-row-ico{width:17px;height:17px;color:var(--p-text-muted-color)}.dp-row-name{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.dp-row .dp-row-go{color:var(--p-text-muted-color);opacity:.6}.dp-row:hover .dp-row-go,.dp-row:focus-visible .dp-row-go{opacity:1}.dp-state{display:flex;align-items:center;justify-content:center;gap:8px;height:100%;padding:18px;text-align:center;font-size:12.5px;color:var(--p-text-muted-color)}.dp-spin{animation:dp-spin .9s linear infinite}@keyframes dp-spin{to{transform:rotate(360deg)}}.dp-alert{display:flex;align-items:center;gap:8px;margin:4px 0;padding:8px 10px;border-radius:10px;border:1px solid color-mix(in srgb,var(--p-danger-500) 32%,transparent);background:color-mix(in srgb,var(--p-danger-500) 7%,transparent);color:color-mix(in srgb,var(--p-danger-500) 50%,var(--p-text-color));font-size:12px}.dp-alert-text{flex:1;min-width:0;overflow-wrap:anywhere}.dp-alert .dp-text-btn{color:inherit;text-decoration:underline}.dp-link{display:flex;flex-direction:column;gap:6px;padding:10px}.dp-label{font-size:12px;font-weight:600;color:var(--p-text-muted-color)}.dp-link-row{display:flex;gap:8px}.dp-input{flex:1;min-width:0;height:32px;padding:0 10px;border:1px solid var(--p-content-border-color);border-radius:8px;background:var(--p-content-background);color:var(--p-text-color);font:inherit;font-size:13px}.dp-input::placeholder{color:var(--p-text-muted-color)}.dp-input:focus-visible{border-color:var(--p-focus-ring-color);outline:none;box-shadow:0 0 0 3px color-mix(in srgb,var(--p-primary-color) 18%,transparent)}.dp-hint{font-size:11.5px;color:var(--p-text-muted-color)}.dp-link .dp-value{margin-top:4px}.dp-foot{display:flex;align-items:center;justify-content:flex-end;gap:8px;padding:8px;border-top:1px solid var(--p-content-border-color)}@media(prefers-reduced-motion:reduce){.dp-spin{animation:none}.dp-row,.dp-btn{transition:none}}";
class pe extends we {
  static get wippyConfig() {
    return {
      propsSchema: { type: "object", properties: { config: { type: "object", default: {} } } },
      hostCssKeys: ["themeConfigUrl"],
      inlineCss: ko
    };
  }
  static get vueConfig() {
    return { rootComponent: yo };
  }
}
async function Eo() {
  return pe;
}
$e(import.meta.url, pe);
export {
  Eo as webComponent
};
//# sourceMappingURL=drive_folder_picker.js.map
