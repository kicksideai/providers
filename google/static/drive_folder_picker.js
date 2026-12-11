import { u as ye, a as ke, W as we } from "./index-R95R_fpu.js";
import { defineComponent as _e, useId as Ce, computed as $, ref as l, watch as Y, onBeforeUnmount as De, openBlock as a, createElementBlock as i, createVNode as g, unref as s, createElementVNode as n, normalizeClass as Ee, toDisplayString as d, withKeys as F, withModifiers as le, createTextVNode as P, Fragment as S, renderList as se, createBlock as ze, createCommentVNode as V, withDirectives as $e, vModelText as Fe, nextTick as Le } from "vue";
import { api as de, define as Me } from "@wippy-fe/proxy";
import { Icon as u } from "@iconify/vue";
const Se = { class: "dp" }, Ve = {
  key: 0,
  class: "dp-value dp-value-off"
}, je = {
  key: 0,
  class: "dp-value-main"
}, Ae = {
  class: "dp-value-name",
  "data-test": "selected-name"
}, Be = { class: "dp-value-sub" }, Ie = {
  key: 1,
  class: "dp-value-main"
}, Ke = ["onKeydown"], Ne = { class: "dp-head" }, Pe = {
  class: "dp-seg",
  role: "group",
  "aria-label": "Location"
}, Ge = ["aria-pressed"], Re = ["aria-pressed"], Te = ["aria-pressed"], Ue = {
  class: "dp-crumbs",
  "aria-label": "Folder path"
}, qe = ["onClick"], We = {
  key: 2,
  class: "dp-crumb dp-crumb-here",
  "aria-current": "location"
}, He = ["aria-busy"], Oe = {
  key: 0,
  class: "dp-alert",
  role: "alert"
}, Ye = { class: "dp-alert-text" }, Je = {
  key: 1,
  class: "dp-state",
  role: "status"
}, Qe = {
  key: 2,
  class: "dp-state"
}, Xe = {
  key: 3,
  class: "dp-list"
}, Ze = ["onClick"], eo = { class: "dp-row-name" }, oo = {
  key: 0,
  class: "dp-alert",
  role: "alert"
}, to = { class: "dp-alert-text" }, no = { class: "dp-foot" }, ro = ["disabled"], ao = ["disabled"], io = { class: "dp-body dp-link" }, lo = ["for"], so = { class: "dp-link-row" }, po = ["id", "aria-describedby", "onKeydown"], co = ["disabled"], uo = ["id"], vo = {
  key: 0,
  class: "dp-alert",
  role: "alert"
}, fo = { class: "dp-alert-text" }, bo = {
  key: 1,
  class: "dp-value dp-value-on",
  "aria-live": "polite"
}, go = { class: "dp-value-main" }, ho = { class: "dp-value-name" }, xo = { class: "dp-value-sub" }, mo = { class: "dp-foot" }, yo = ["disabled"], ko = /* @__PURE__ */ _e({
  __name: "DriveFolderPicker",
  setup(ce) {
    const J = { action: "list_folders", label: "My Drive" }, ue = { action: "list_shared_drives", label: "Shared drives" }, G = ye(), ve = ke(), j = Ce(), v = $(() => G.value.config?.connection_id || ""), h = $(() => {
      const { folder_id: o, file_id: e } = G.value.config ?? {}, t = typeof o == "string" ? /^(folder|file):(.+)$/.exec(o) : null;
      if (t) return { id: t[2], kind: t[1] };
      if (typeof o == "string" && o) return { id: o, kind: "folder" };
      if (typeof e == "string" && e) return { id: e, kind: "file" };
    }), R = l(), A = l(!1), T = $(() => {
      const o = R.value, e = h.value;
      return o && e && o.connection === v.value && o.id === e.id ? o : void 0;
    }), U = l(!1), k = l("browse"), c = l([]), B = $(() => c.value.at(-1)), Q = $(() => c.value[0]?.action), L = l(), w = l([]), I = l(), x = l(!1), m = l(""), q = l(!1), _ = l(""), C = l(!1), p = l(), M = l(""), W = l(), X = l(), Z = l();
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
      const r = o?.response?.data?.error;
      return typeof r == "string" ? r : o instanceof Error ? o.message : e;
    }
    function te() {
      D += 1, L.value = void 0, w.value = [], I.value = void 0, x.value = !1, m.value = "";
    }
    function fe() {
      E += 1, p.value = void 0, C.value = !1, M.value = "";
    }
    function ne() {
      U.value = !1, k.value = "browse", c.value = [], te(), _.value = "";
    }
    Y(v, ne, { flush: "sync" }), Y(_, fe, { flush: "sync" }), De(() => {
      D += 1, E += 1;
    });
    function H(o) {
      Le(() => o()?.focus());
    }
    async function K(o = !1) {
      const e = B.value;
      if (!e || !v.value || x.value) return;
      const t = ++D;
      x.value = !0, m.value = "";
      try {
        const { data: r } = await de.post("/api/v1/google/drive-folders", {
          connection_id: v.value,
          action: e.action,
          drive_id: e.drive_id,
          parent_id: e.parent_id,
          cursor: o ? I.value : void 0
        });
        if (t !== D) return;
        if (!r.success) throw new Error(r.error || "Could not load Drive folders");
        L.value = r.parent;
        const b = new Map((o ? w.value : []).map((y) => [y.id, y]));
        for (const y of Array.isArray(r.items) ? r.items : []) b.set(y.id, y);
        w.value = [...b.values()], I.value = r.next_cursor;
      } catch (r) {
        t === D && (q.value = o, m.value = oe(r, "Could not load Drive folders"));
      } finally {
        t === D && (x.value = !1);
      }
    }
    function z(o) {
      k.value = "browse", te(), c.value = o, K(), H(() => W.value);
    }
    function be() {
      U.value = !0, z([J]);
    }
    function O() {
      ne(), H(() => Z.value);
    }
    function ge(o) {
      const e = B.value;
      e?.action === "list_shared_drives" ? z([...c.value, { action: "list_folders", label: o.name, drive_id: o.id }]) : z([...c.value, { action: "list_folders", label: o.name, drive_id: e?.drive_id, parent_id: o.id }]);
    }
    function he() {
      k.value = "link", H(() => X.value);
    }
    function N(o) {
      const e = [...W.value?.querySelectorAll(".dp-row") ?? []];
      if (!e.length) return;
      const t = e.indexOf(o.target), r = o.key === "ArrowDown" ? 1 : -1, b = o.key === "Home" ? 0 : o.key === "End" ? e.length - 1 : Math.min(Math.max(t + r, 0), e.length - 1);
      o.preventDefault(), e[b].focus();
    }
    async function re(o, e) {
      const { data: t } = await de.post(
        "/api/v1/google/drive-items",
        { connection_id: o, value: e }
      ), r = t.item;
      if (!t.success || !r || !r.id || !r.name || r.kind !== "folder" && r.kind !== "file")
        throw new Error(t.error || "Could not find that Drive item");
      return r;
    }
    Y([v, h], async ([o, e], t, r) => {
      if (!o || !e || T.value) return;
      let b = !0;
      r(() => {
        b = !1, A.value = !1;
      }), A.value = !0;
      try {
        const y = await re(o, e.id);
        b && y.id === e.id && (R.value = { ...y, connection: o, path: "" });
      } catch {
      }
      b && (A.value = !1);
    }, { immediate: !0 });
    async function ae() {
      const o = _.value.trim();
      if (C.value || !v.value || !o) return;
      const e = ++E;
      C.value = !0, M.value = "", p.value = void 0;
      try {
        const t = await re(v.value, o);
        e === E && (p.value = t);
      } catch (t) {
        e === E && (M.value = oe(t, "Could not find that Drive item"));
      } finally {
        e === E && (C.value = !1);
      }
    }
    function ie(o, e = "") {
      R.value = { ...o, connection: v.value, path: e };
      const t = o.kind === "file" || G.value.config?.file_id ? `${o.kind}:${o.id}` : o.id;
      ve("config-changed", { folder_id: t }), O();
    }
    function xe() {
      L.value && ie({ ...L.value, kind: "folder" }, c.value.slice(0, -1).map((o) => o.label).join(" / "));
    }
    const me = $(() => B.value?.action === "list_shared_drives" ? "No shared drives are available to this connection." : "This folder has no sub-folders. You can still use it.");
    return (o, e) => (a(), i("div", Se, [
      v.value ? U.value ? (a(), i("div", {
        key: 2,
        class: "dp-panel",
        role: "group",
        "aria-label": "Choose a Drive folder",
        onKeydown: F(le(O, ["stop"]), ["esc"])
      }, [
        n("div", Ne, [
          n("div", Pe, [
            n("button", {
              type: "button",
              class: "dp-seg-btn",
              "aria-pressed": k.value === "browse" && Q.value === "list_folders",
              onClick: e[0] || (e[0] = (t) => z([J]))
            }, [
              g(s(u), {
                icon: f.drive,
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e[9] || (e[9] = P("My Drive ", -1))
            ], 8, Ge),
            n("button", {
              type: "button",
              class: "dp-seg-btn",
              "aria-pressed": k.value === "browse" && Q.value === "list_shared_drives",
              onClick: e[1] || (e[1] = (t) => z([ue]))
            }, [
              g(s(u), {
                icon: f.shared,
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e[10] || (e[10] = P("Shared drives ", -1))
            ], 8, Re),
            n("button", {
              type: "button",
              class: "dp-seg-btn",
              "aria-pressed": k.value === "link",
              onClick: he
            }, [
              g(s(u), {
                icon: f.link,
                "aria-hidden": "true"
              }, null, 8, ["icon"]),
              e[11] || (e[11] = P("Paste a link ", -1))
            ], 8, Te)
          ]),
          n("button", {
            type: "button",
            class: "dp-text-btn",
            onClick: O
          }, "Cancel")
        ]),
        k.value === "browse" ? (a(), i(S, { key: 0 }, [
          n("nav", Ue, [
            (a(!0), i(S, null, se(c.value, (t, r) => (a(), i(S, { key: r }, [
              r ? (a(), ze(s(u), {
                key: 0,
                icon: f.chevron,
                "aria-hidden": "true",
                class: "dp-crumb-sep"
              }, null, 8, ["icon"])) : V("", !0),
              r < c.value.length - 1 ? (a(), i("button", {
                key: 1,
                type: "button",
                class: "dp-crumb",
                onClick: (b) => z(c.value.slice(0, r + 1))
              }, d(t.label), 9, qe)) : (a(), i("span", We, d(t.label), 1))
            ], 64))), 128))
          ]),
          n("div", {
            ref_key: "list",
            ref: W,
            class: "dp-body",
            tabindex: "-1",
            "aria-busy": x.value,
            "aria-label": "Folders",
            onKeydown: [
              F(N, ["down"]),
              F(N, ["up"]),
              F(N, ["home"]),
              F(N, ["end"])
            ]
          }, [
            m.value && !w.value.length ? (a(), i("div", Oe, [
              n("span", Ye, d(m.value), 1),
              n("button", {
                type: "button",
                class: "dp-text-btn",
                onClick: e[2] || (e[2] = (t) => K(q.value))
              }, "Retry")
            ])) : x.value && !w.value.length ? (a(), i("div", Je, [
              g(s(u), {
                icon: "tabler:loader-2",
                class: "dp-spin",
                "aria-hidden": "true"
              }),
              e[12] || (e[12] = P("Loading folders…", -1))
            ])) : w.value.length ? (a(), i("ul", Xe, [
              (a(!0), i(S, null, se(w.value, (t) => (a(), i("li", {
                key: t.id
              }, [
                n("button", {
                  type: "button",
                  class: "dp-row",
                  onClick: (r) => ge(t)
                }, [
                  g(s(u), {
                    icon: f[B.value?.action === "list_shared_drives" ? "shared" : "folder"],
                    "aria-hidden": "true",
                    class: "dp-row-ico"
                  }, null, 8, ["icon"]),
                  n("span", eo, d(t.name), 1),
                  g(s(u), {
                    icon: f.chevron,
                    "aria-hidden": "true",
                    class: "dp-row-go"
                  }, null, 8, ["icon"])
                ], 8, Ze)
              ]))), 128)),
              m.value ? (a(), i("li", oo, [
                n("span", to, d(m.value), 1),
                n("button", {
                  type: "button",
                  class: "dp-text-btn",
                  onClick: e[3] || (e[3] = (t) => K(q.value))
                }, "Retry")
              ])) : V("", !0)
            ])) : (a(), i("p", Qe, d(me.value), 1))
          ], 40, He),
          n("div", no, [
            I.value && !m.value ? (a(), i("button", {
              key: 0,
              type: "button",
              class: "dp-btn",
              disabled: x.value,
              onClick: e[4] || (e[4] = (t) => K(!0))
            }, "Load more", 8, ro)) : V("", !0),
            n("button", {
              type: "button",
              class: "dp-btn dp-primary",
              disabled: x.value || !L.value,
              onClick: xe
            }, "Use this folder", 8, ao)
          ])
        ], 64)) : (a(), i(S, { key: 1 }, [
          n("div", io, [
            n("label", {
              for: s(j),
              class: "dp-label"
            }, "Drive link or ID", 8, lo),
            n("div", so, [
              $e(n("input", {
                id: s(j),
                ref_key: "linkInput",
                ref: X,
                "onUpdate:modelValue": e[5] || (e[5] = (t) => _.value = t),
                class: "dp-input",
                type: "text",
                spellcheck: "false",
                placeholder: "https://drive.google.com/drive/folders/…",
                "aria-describedby": s(j) + "-hint",
                onKeydown: F(le(ae, ["prevent"]), ["enter"])
              }, null, 40, po), [
                [Fe, _.value]
              ]),
              n("button", {
                type: "button",
                class: "dp-btn",
                disabled: C.value || !_.value.trim(),
                onClick: ae
              }, d(C.value ? "Finding…" : "Find"), 9, co)
            ]),
            n("p", {
              id: s(j) + "-hint",
              class: "dp-hint"
            }, "A link to a folder syncs its files; a link to a file syncs that file.", 8, uo),
            M.value ? (a(), i("p", vo, [
              n("span", fo, d(M.value), 1)
            ])) : V("", !0),
            p.value ? (a(), i("div", bo, [
              g(s(u), {
                icon: f[p.value.kind],
                "aria-hidden": "true",
                class: "dp-value-ico"
              }, null, 8, ["icon"]),
              n("span", go, [
                n("span", ho, d(p.value.name), 1),
                n("span", xo, d(ee(p.value.kind)), 1)
              ])
            ])) : V("", !0)
          ]),
          n("div", mo, [
            n("button", {
              type: "button",
              class: "dp-btn dp-primary",
              disabled: !p.value,
              onClick: e[6] || (e[6] = (t) => p.value && ie(p.value))
            }, "Use this " + d(p.value?.kind ?? "item"), 9, yo)
          ])
        ], 64))
      ], 40, Ke)) : (a(), i("div", {
        key: 1,
        class: Ee(["dp-value", h.value && "dp-value-on"]),
        "aria-live": "polite"
      }, [
        g(s(u), {
          icon: f[h.value?.kind ?? "folder"],
          "aria-hidden": "true",
          class: "dp-value-ico"
        }, null, 8, ["icon"]),
        h.value ? (a(), i("span", je, [
          n("span", Ae, d(T.value?.name || (A.value ? "Loading name…" : h.value.id)), 1),
          n("span", Be, d(T.value?.path || ee(h.value.kind)), 1)
        ])) : (a(), i("span", Ie, [...e[8] || (e[8] = [
          n("span", { class: "dp-value-name dp-muted" }, "No folder selected", -1),
          n("span", { class: "dp-value-sub" }, "Browse your Drive or paste a link.", -1)
        ])])),
        n("button", {
          ref_key: "changeButton",
          ref: Z,
          type: "button",
          class: "dp-btn",
          onClick: be
        }, d(h.value ? "Change" : "Choose folder"), 513)
      ], 2)) : (a(), i("div", Ve, [
        g(s(u), {
          icon: f.folder,
          "aria-hidden": "true",
          class: "dp-value-ico"
        }, null, 8, ["icon"]),
        e[7] || (e[7] = n("span", { class: "dp-value-main" }, [
          n("span", { class: "dp-value-sub" }, "Select a Google Drive connection first.")
        ], -1))
      ]))
    ]));
  }
}), wo = ":host{display:block}*,*:before,*:after{box-sizing:border-box}.dp{font:inherit;font-size:13px;line-height:1.4;color:var(--p-text-color)}.dp p{margin:0}.dp svg{width:16px;height:16px;flex-shrink:0}.dp-value{display:flex;align-items:center;gap:10px;min-height:52px;padding:7px 7px 7px 12px;border:1px solid var(--p-content-border-color);border-radius:8px;background:var(--p-content-background)}.dp-value-on .dp-value-ico{color:var(--p-primary-color)}.dp-value-off{color:var(--p-text-muted-color)}.dp-value .dp-value-ico{width:20px;height:20px;color:var(--p-text-muted-color)}.dp-value-main{display:flex;flex-direction:column;gap:1px;flex:1;min-width:0}.dp-value-name,.dp-value-sub{overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.dp-value-name{font-weight:600}.dp-value-sub{font-size:11.5px;color:var(--p-text-muted-color)}.dp-muted{color:var(--p-text-muted-color);font-weight:500}.dp-btn,.dp-text-btn,.dp-seg-btn,.dp-crumb,.dp-row{font:inherit;color:inherit;cursor:pointer}.dp-btn{display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;height:32px;padding:0 12px;border:1px solid var(--p-content-border-color);border-radius:8px;background:var(--p-content-background);font-size:12.5px;font-weight:600;white-space:nowrap;transition:background .1s,border-color .1s}.dp-btn:hover:not(:disabled){background:var(--p-content-hover-background)}.dp-primary{border-color:var(--p-primary-color);background:var(--p-primary-color);color:var(--p-primary-contrast-color)}.dp-primary:hover:not(:disabled){border-color:var(--p-primary-hover-color);background:var(--p-primary-hover-color)}.dp-btn:disabled{opacity:.5;cursor:not-allowed}.dp-text-btn{flex-shrink:0;padding:4px 8px;border:none;border-radius:8px;background:transparent;font-size:12.5px;font-weight:600;color:var(--p-text-muted-color)}.dp-text-btn:hover{background:var(--p-content-hover-background);color:var(--p-text-color)}.dp-btn:focus-visible,.dp-text-btn:focus-visible,.dp-seg-btn:focus-visible,.dp-crumb:focus-visible{outline:var(--p-focus-ring-width) var(--p-focus-ring-style) var(--p-focus-ring-color);outline-offset:var(--p-focus-ring-offset)}.dp-panel{display:flex;flex-direction:column;border:1px solid var(--p-content-border-color);border-radius:10px;background:var(--p-content-background);overflow:hidden}.dp-head{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:8px}.dp-seg{display:inline-flex;flex-wrap:wrap;gap:2px;padding:2px;border-radius:9px;background:color-mix(in srgb,var(--p-text-color) 6%,transparent);min-width:0}.dp-seg-btn{display:inline-flex;align-items:center;gap:6px;height:28px;padding:0 10px;border:none;border-radius:7px;background:transparent;font-size:12.5px;font-weight:500;color:var(--p-text-muted-color);white-space:nowrap}.dp-seg-btn svg{width:14px;height:14px}.dp-seg-btn:hover{color:var(--p-text-color)}.dp-seg-btn[aria-pressed=true]{background:var(--p-content-background);color:var(--p-text-color);font-weight:600;box-shadow:0 1px 2px color-mix(in srgb,var(--p-text-color) 14%,transparent)}.dp-seg-btn[aria-pressed=true] svg{color:var(--p-primary-color)}.dp-crumbs{display:flex;align-items:center;flex-wrap:wrap;gap:2px;min-height:33px;padding:0 8px 6px;border-bottom:1px solid var(--p-content-border-color);font-size:12px}.dp-crumb{max-width:180px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;padding:2px 6px;border:none;border-radius:8px;background:transparent;color:var(--p-primary-color)}.dp-crumb:hover{background:color-mix(in srgb,var(--p-primary-color) 10%,transparent)}.dp-crumb-here{color:var(--p-text-color);font-weight:600;cursor:default}.dp-crumbs .dp-crumb-sep{width:12px;height:12px;color:var(--p-text-muted-color)}.dp-body{height:184px;overflow-y:auto;padding:6px;outline:none}.dp-list{display:flex;flex-direction:column;gap:1px;margin:0;padding:0;list-style:none}.dp-row{display:flex;align-items:center;gap:10px;width:100%;padding:8px;border:none;border-radius:8px;background:transparent;text-align:left;transition:background .1s}.dp-row:hover{background:var(--p-select-option-focus-background)}.dp-row:focus-visible{background:var(--p-select-option-focus-background)}.dp-row .dp-row-ico{width:17px;height:17px;color:var(--p-text-muted-color)}.dp-row-name{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.dp-row .dp-row-go{color:var(--p-text-muted-color);opacity:.6}.dp-row:hover .dp-row-go,.dp-row:focus-visible .dp-row-go{opacity:1}.dp-state{display:flex;align-items:center;justify-content:center;gap:8px;height:100%;padding:18px;text-align:center;font-size:12.5px;color:var(--p-text-muted-color)}.dp-spin{animation:dp-spin .9s linear infinite}@keyframes dp-spin{to{transform:rotate(360deg)}}.dp-alert{display:flex;align-items:center;gap:8px;margin:4px 0;padding:8px 10px;border-radius:10px;border:1px solid color-mix(in srgb,var(--p-danger-500) 32%,transparent);background:color-mix(in srgb,var(--p-danger-500) 7%,transparent);color:color-mix(in srgb,var(--p-danger-500) 50%,var(--p-text-color));font-size:12px}.dp-alert-text{flex:1;min-width:0;overflow-wrap:anywhere}.dp-alert .dp-text-btn{color:inherit;text-decoration:underline}.dp-link{display:flex;flex-direction:column;gap:6px;padding:10px}.dp-label{font-size:12px;font-weight:600;color:var(--p-text-muted-color)}.dp-link-row{display:flex;gap:8px}.dp-input{flex:1;min-width:0;height:32px;padding:0 10px;border:1px solid var(--p-content-border-color);border-radius:8px;background:var(--p-content-background);color:var(--p-text-color);font:inherit;font-size:13px}.dp-input::placeholder{color:var(--p-text-muted-color)}.dp-input:focus-visible{border-color:var(--p-focus-ring-color);outline:none;box-shadow:0 0 0 3px color-mix(in srgb,var(--p-primary-color) 18%,transparent)}.dp-hint{font-size:11.5px;color:var(--p-text-muted-color)}.dp-link .dp-value{margin-top:4px}.dp-foot{display:flex;align-items:center;justify-content:flex-end;gap:8px;padding:8px;border-top:1px solid var(--p-content-border-color)}@media(prefers-reduced-motion:reduce){.dp-spin{animation:none}.dp-row,.dp-btn{transition:none}}";
class pe extends we {
  static get wippyConfig() {
    return {
      propsSchema: { type: "object", properties: { config: { type: "object", default: {} } } },
      hostCssKeys: ["themeConfigUrl"],
      inlineCss: wo
    };
  }
  static get vueConfig() {
    return { rootComponent: ko };
  }
}
async function zo() {
  return pe;
}
Me(import.meta.url, pe);
export {
  zo as webComponent
};
//# sourceMappingURL=drive_folder_picker.js.map
