import { u as Q, a as X, W as Y } from "./index-B8yD5YV4.js";
import { defineComponent as Z, useId as ee, computed as L, ref as a, watch as V, onBeforeUnmount as te, openBlock as r, createElementBlock as n, createTextVNode as oe, createElementVNode as l, toDisplayString as v, createCommentVNode as s, Fragment as R, renderList as ie, unref as T, withDirectives as re, withKeys as ne, withModifiers as le, vModelText as ae } from "vue";
import { api as W, define as se } from "@wippy-fe/proxy";
const ue = { class: "drive-picker" }, de = {
  key: 0,
  class: "drive-selected",
  "aria-live": "polite"
}, ve = { key: 1 }, ce = { class: "drive-row" }, pe = ["aria-busy"], fe = { class: "drive-row" }, ye = {
  key: 0,
  role: "alert"
}, be = {
  key: 2,
  role: "status"
}, me = { key: 3 }, ke = { key: 4 }, _e = ["onClick"], ge = { class: "drive-row" }, he = ["disabled"], we = ["disabled"], Ce = ["for"], xe = { class: "drive-row" }, De = ["id", "onKeydown"], Ee = ["disabled"], $e = {
  key: 1,
  role: "alert"
}, Le = {
  key: 2,
  class: "drive-row",
  "aria-live": "polite"
}, Me = /* @__PURE__ */ Z({
  __name: "DriveFolderPicker",
  setup(H) {
    const M = Q(), J = X(), B = ee(), u = L(() => M.value.config?.connection_id || ""), x = L(() => {
      const { folder_id: e, file_id: t } = M.value.config ?? {};
      return typeof e == "string" && e.replace(/^(folder|file):/, "") || (typeof t == "string" ? t : "");
    }), N = a(), F = L(() => {
      const e = N.value;
      return e && e.connection === u.value && e.id === x.value ? e.name : "";
    }), f = a([]), D = L(() => f.value.at(-1)), h = a(), m = a([]), E = a(), d = a(!1), c = a(""), G = a(!1), y = a(""), k = a(!1), b = a(), w = a("");
    let _ = 0, g = 0;
    function K(e, t) {
      const i = e?.response?.data?.error;
      return typeof i == "string" ? i : e instanceof Error ? e.message : t;
    }
    function S() {
      _ += 1, h.value = void 0, m.value = [], E.value = void 0, d.value = !1, c.value = "";
    }
    function j() {
      g += 1, b.value = void 0, k.value = !1, w.value = "";
    }
    V(u, () => {
      f.value = [], S(), y.value = "", j();
    }, { flush: "sync" }), V(y, j, { flush: "sync" }), te(() => {
      _ += 1, g += 1;
    });
    async function P(e = !1) {
      const t = D.value;
      if (!t || !u.value || d.value) return;
      const o = ++_;
      d.value = !0, c.value = "";
      try {
        const { data: i } = await W.post("/api/v1/google/drive-folders", {
          connection_id: u.value,
          action: t.action,
          drive_id: t.drive_id,
          parent_id: t.parent_id,
          cursor: e ? E.value : void 0
        });
        if (o !== _) return;
        if (!i.success) throw new Error(i.error || "Could not load Drive folders");
        h.value = i.parent;
        const C = new Map((e ? m.value : []).map((p) => [p.id, p]));
        for (const p of Array.isArray(i.items) ? i.items : []) C.set(p.id, p);
        m.value = [...C.values()], E.value = i.next_cursor;
      } catch (i) {
        o === _ && (G.value = e, c.value = K(i, "Could not load Drive folders"));
      } finally {
        o === _ && (d.value = !1);
      }
    }
    function $(e) {
      S(), e ? f.value.push(e) : f.value.pop(), P();
    }
    function A(e) {
      f.value = [], $(e);
    }
    function O(e) {
      D.value?.action === "list_shared_drives" ? $({ action: "list_folders", label: e.name, drive_id: e.id }) : $({ action: "list_folders", label: e.name, drive_id: D.value?.drive_id, parent_id: e.id });
    }
    async function I(e, t) {
      const { data: o } = await W.post(
        "/api/v1/google/drive-items",
        { connection_id: e, value: t }
      ), i = o.item;
      if (!o.success || !i || !i.id || !i.name || i.kind !== "folder" && i.kind !== "file")
        throw new Error(o.error || "Could not find that Drive item");
      return i;
    }
    V([u, x], async ([e, t], o, i) => {
      if (!e || !t || F.value) return;
      let C = !0;
      i(() => {
        C = !1;
      });
      try {
        const p = await I(e, t);
        C && p.id === t && (N.value = { connection: e, id: t, name: p.name });
      } catch {
      }
    }, { immediate: !0 });
    async function U() {
      const e = y.value.trim();
      if (k.value || !u.value || !e) return;
      const t = ++g;
      k.value = !0, w.value = "", b.value = void 0;
      try {
        const o = await I(u.value, e);
        t === g && (b.value = o);
      } catch (o) {
        t === g && (w.value = K(o, "Could not find that Drive item"));
      } finally {
        t === g && (k.value = !1);
      }
    }
    function q(e) {
      N.value = { connection: u.value, id: e.id, name: e.name };
      const t = e.kind === "file" || M.value.config?.file_id ? `${e.kind}:${e.id}` : e.id;
      J("config-changed", { folder_id: t }), f.value = [], S(), y.value = "";
    }
    return (e, t) => (r(), n("div", ue, [
      x.value ? (r(), n("p", de, [
        t[8] || (t[8] = oe("Selected: ", -1)),
        l("strong", null, v(F.value || x.value), 1)
      ])) : s("", !0),
      u.value ? (r(), n(R, { key: 2 }, [
        l("div", ce, [
          l("button", {
            type: "button",
            onClick: t[0] || (t[0] = (o) => A({ action: "list_folders", label: "My Drive" }))
          }, "My Drive"),
          l("button", {
            type: "button",
            onClick: t[1] || (t[1] = (o) => A({ action: "list_shared_drives", label: "Shared drives" }))
          }, "Shared drives")
        ]),
        D.value ? (r(), n("div", {
          key: 0,
          class: "drive-browser",
          "aria-busy": d.value
        }, [
          l("div", fe, [
            l("button", {
              type: "button",
              onClick: t[2] || (t[2] = (o) => $())
            }, "Back"),
            l("span", null, v(f.value.map((o) => o.label).join(" / ")), 1)
          ]),
          c.value ? (r(), n("p", ye, v(c.value), 1)) : s("", !0),
          c.value ? (r(), n("button", {
            key: 1,
            type: "button",
            onClick: t[3] || (t[3] = (o) => P(G.value))
          }, "Retry")) : s("", !0),
          d.value ? (r(), n("p", be, "Loading Drive folders…")) : s("", !0),
          !m.value.length && !d.value && !c.value ? (r(), n("p", me, v(h.value ? "No subfolders" : "No shared drives"), 1)) : s("", !0),
          m.value.length ? (r(), n("ul", ke, [
            (r(!0), n(R, null, ie(m.value, (o) => (r(), n("li", {
              key: o.id
            }, [
              l("button", {
                type: "button",
                onClick: (i) => O(o)
              }, v(o.name), 9, _e)
            ]))), 128))
          ])) : s("", !0),
          l("div", ge, [
            h.value ? (r(), n("button", {
              key: 0,
              type: "button",
              disabled: d.value,
              onClick: t[4] || (t[4] = (o) => q({ ...h.value, kind: "folder" }))
            }, "Choose this folder", 8, he)) : s("", !0),
            E.value && !c.value ? (r(), n("button", {
              key: 1,
              type: "button",
              disabled: d.value,
              onClick: t[5] || (t[5] = (o) => P(!0))
            }, "Load more", 8, we)) : s("", !0)
          ])
        ], 8, pe)) : s("", !0),
        l("label", { for: T(B) }, "Google Drive link or ID", 8, Ce),
        l("div", xe, [
          re(l("input", {
            id: T(B),
            "onUpdate:modelValue": t[6] || (t[6] = (o) => y.value = o),
            type: "text",
            onKeydown: ne(le(U, ["prevent"]), ["enter"])
          }, null, 40, De), [
            [ae, y.value]
          ]),
          l("button", {
            type: "button",
            disabled: k.value || !y.value.trim(),
            onClick: U
          }, v(k.value ? "Looking up…" : "Look up"), 9, Ee)
        ]),
        w.value ? (r(), n("p", $e, v(w.value), 1)) : s("", !0),
        b.value ? (r(), n("div", Le, [
          l("strong", null, v(b.value.name), 1),
          l("button", {
            type: "button",
            onClick: t[7] || (t[7] = (o) => q(b.value))
          }, "Choose this " + v(b.value.kind), 1)
        ])) : s("", !0)
      ], 64)) : (r(), n("p", ve, "Select a Google Drive connection first."))
    ]));
  }
}), Ne = ".drive-picker,.drive-browser{display:grid;gap:8px}.drive-picker{font:inherit;color:var(--p-text-color)}.drive-browser{border:1px solid var(--p-content-border-color);border-radius:var(--p-content-border-radius);padding:8px}.drive-row{display:flex;flex-wrap:wrap;align-items:center;gap:8px;overflow-wrap:anywhere}.drive-picker p,.drive-picker ul{margin:0;overflow-wrap:anywhere}.drive-picker ul{display:grid;gap:4px;padding:0;list-style:none;max-height:15rem;overflow:auto}.drive-picker button,.drive-picker input{box-sizing:border-box;max-width:100%;padding:6px 10px;font:inherit;color:inherit;background:var(--p-content-background);border:1px solid var(--p-content-border-color);border-radius:var(--p-content-border-radius);overflow-wrap:anywhere}.drive-picker input{flex:1 1 12rem;min-width:0}.drive-picker button:not(:disabled){cursor:pointer}.drive-picker button:disabled{opacity:.55}.drive-picker button:focus-visible,.drive-picker input:focus-visible{outline:2px solid var(--p-primary-color);outline-offset:1px}";
class z extends Y {
  static get wippyConfig() {
    return {
      propsSchema: { type: "object", properties: { config: { type: "object", default: {} } } },
      hostCssKeys: ["themeConfigUrl"],
      inlineCss: Ne
    };
  }
  static get vueConfig() {
    return { rootComponent: Me };
  }
}
async function Be() {
  return z;
}
se(import.meta.url, z);
export {
  Be as webComponent
};
//# sourceMappingURL=drive_folder_picker.js.map
